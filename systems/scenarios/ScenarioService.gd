class_name ScenarioService
extends Node
## The scenario lane's service: loads the JSON catalog, starts a scenario or the
## sandbox, applies the starting layout and the seeded terrain preset, and tracks the
## objectives over the running district.
##
## Registers as ServiceLocator &"scenarios" and as the SaveService provider of the
## same id in _ready(); both are released in _exit_tree(). Every cross-system read is
## duck-typed through a facade or ServiceLocator and tolerates null: a test, or a
## build without the zoning lane, still starts a scenario with no lots instead of
## crashing (contract §1).
##
## Objective updates reach the HUD on the frozen EventBus.objective_updated signal.
## A completed objective also raises one info toast, and the last objective raises
## the scenario-complete toast, so the player is never told nothing. The modal and
## the progress panel live in ui/scenario/ScenarioHud.tscn, mounted by HUDRoot
## (CR-044, resolved in lane H).
##
## Layout discipline: starting layouts are applied only by start_scenario(). A load
## restores objective state and nothing else: terrain, roads, parcels and buildings
## arrive through their own save sections.

signal scenario_started(scenario_id: StringName)
signal scenario_completed(scenario_id: StringName)
signal objectives_changed()

const SERVICE_KEY := &"scenarios"
const SAVE_VERSION := 2
const SANDBOX_ID := ScenarioDef.SANDBOX_ID
## At most one evaluation per this many milliseconds while the world is live; the
## pending flag makes the last change land even if it arrives inside the window.
const EVALUATE_INTERVAL_MSEC := 100
## The observation a metric objective gets when there is nothing to measure: no metrics
## service yet, or a field with no cells. NAN is "no data", never 0.0, because
## ScenarioObjective.predicate_met() rejects a non-finite value: a missing overlay holds
## the objective instead of completing an AT_MOST threshold with a fake zero.
const NO_DATA := NAN
## The weighted district mean is a plain average over the metric field, which is
## already the per-cell model the overlay shows.
const PROFILES := {
	&"street": {
		"id": "street", "kind": 0, "lane_fwd": 1, "lane_back": 1,
		"lane_width": 3.4, "sidewalk_l": 2.0, "sidewalk_r": 2.0,
		"parking_l": 1, "parking_r": 1, "median_type": 0,
	},
	&"avenue": {
		"id": "avenue", "kind": 0, "lane_fwd": 2, "lane_back": 2,
		"lane_width": 3.0, "sidewalk_l": 1.8, "sidewalk_r": 1.8,
		"parking_l": 0, "parking_r": 0, "median_type": 1, "median_width": 0.6,
	},
	&"lane": {
		"id": "lane", "kind": 0, "lane_fwd": 1, "lane_back": 1,
		"lane_width": 3.0, "sidewalk_l": 0.0, "sidewalk_r": 0.0,
		"parking_l": 0, "parking_r": 0, "median_type": 0,
	},
	&"walkway": {
		"id": "walkway", "kind": 1, "lane_fwd": 0, "lane_back": 0,
		"lane_width": 3.4, "sidewalk_l": 1.6, "sidewalk_r": 1.6,
		"parking_l": 0, "parking_r": 0, "median_type": 0,
	},
}

var _library := ScenarioLibrary.new()
var _catalog_loaded := false
var _active: ScenarioDef = null
var _sandbox := false
var _tracker: ScenarioObjectiveTracker = null
var _baselines: Dictionary = {} ## StringName -> {"zone": int, "polygon": PackedVector2Array}
var _completed_fired := false
var _completed_announced: Dictionary = {} ## StringName -> true
var _eval_pending := false
var _last_eval_msec := 0
var _warned_profiles: Dictionary = {} ## StringName -> true, so a typo warns once
## Wave 8: workshop/challenge records isolated by scenario id and content version.
var _challenge_records: Dictionary = {} ## StringName -> {version, best, attempts}
var _challenge_drafts: Dictionary = {} ## StringName -> {version, plan, summary}
var _last_workshop_source: StringName = &""


func _ready() -> void:
	# CR-046: &"scenarios" is additive to contract §9; every reader tolerates null.
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SERVICE_KEY, self)
	EventBus.hour_changed.connect(_on_hour_changed)
	EventBus.funds_changed.connect(_on_funds_changed)
	EventBus.parcel_changed.connect(_on_parcel_changed)
	EventBus.parcel_removed.connect(_on_parcel_removed)
	EventBus.building_placed.connect(_on_building_changed)
	EventBus.building_removed.connect(_on_building_changed)


func _exit_tree() -> void:
	ServiceLocator.unregister(SERVICE_KEY, self)
	# Guarded form (CR-030): a stale instance must not erase a newer provider.
	SaveService.unregister_provider(SERVICE_KEY, self)
	_lock_auto_fill(null)
	_forget(EventBus.hour_changed, _on_hour_changed)
	_forget(EventBus.funds_changed, _on_funds_changed)
	_forget(EventBus.parcel_changed, _on_parcel_changed)
	_forget(EventBus.parcel_removed, _on_parcel_removed)
	_forget(EventBus.building_placed, _on_building_changed)
	_forget(EventBus.building_removed, _on_building_changed)


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


# --- catalog ----------------------------------------------------------------


func get_catalog() -> Array[ScenarioDef]:
	_ensure_catalog()
	return _library.get_all()


func get_scenario(scenario_id: StringName) -> ScenarioDef:
	_ensure_catalog()
	return _library.get_def(scenario_id)


func has_scenario(scenario_id: StringName) -> bool:
	_ensure_catalog()
	return _library.has_scenario(scenario_id)


# --- start ------------------------------------------------------------------


## Load a scenario by id: budget, seeded terrain, starting layouts, heritage
## baselines, objectives, then the first evaluation. False for an unknown or invalid
## id, or for a scenario whose content file was refused.
func start_scenario(scenario_id: StringName) -> bool:
	# The sandbox is code-made, not a catalog file, but --scenario=sandbox and a
	# chrome row can still name it.
	if scenario_id == SANDBOX_ID:
		return start_sandbox(false, true)
	var def := get_scenario(scenario_id)
	if def == null:
		push_warning("ScenarioService.start_scenario(): scenario '%s' is not in the catalog." % scenario_id)
		return false
	if def.id == SANDBOX_ID:
		return start_sandbox(def.budget_mode == ScenarioDef.BudgetMode.INFINITE, false)

	_active = def
	_sandbox = false
	_completed_fired = false
	_completed_announced.clear()
	GameState.set_scenario(def.id)
	GameState.set_district_name(def.name)
	_clear_district()
	_apply_budget(def)
	apply_terrain_preset(def)
	_apply_starting_layouts(def)
	_seed_growth()
	_lock_auto_fill(def)
	_snapshot_heritage(def)
	_tracker = ScenarioObjectiveTracker.new()
	_tracker.setup(def.objectives)
	_configure_sim(def)
	_seed_challenge_traffic(def)
	for objective in def.objectives:
		EventBus.objective_updated.emit(objective.id, 0.0)
	scenario_started.emit(def.id)
	objectives_changed.emit()
	evaluate_now()
	_check_constraints(def)
	return true


## Sandbox: no objectives, the chosen funds mode and the chosen terrain preset.
## `generated_terrain = false` flattens the district through the same preset path.
func start_sandbox(infinite_funds: bool = false, generated_terrain: bool = true) -> bool:
	var def := ScenarioDef.make_sandbox(
		infinite_funds, generated_terrain, EconomyManager.STARTING_BALANCE_CENTS
	)
	_active = def
	_sandbox = true
	_lock_auto_fill(null)
	_completed_fired = false
	_completed_announced.clear()
	_tracker = null
	_baselines.clear()
	# A sandbox start is a new run too, and the budget mode may have flipped: an old
	# command's undo would refund into a different economy (B1).
	CommandStack.clear()
	GameState.set_scenario(SANDBOX_ID)
	GameState.set_district_name("Sandbox")
	_apply_budget(def)
	apply_terrain_preset(def)
	scenario_started.emit(SANDBOX_ID)
	objectives_changed.emit()
	return true


## A road counts as the edge avenue when it is at least this wide and both ends sit
## this close to the same district edge.
const EDGE_AVENUE_MIN_WIDTH := 15.0
const EDGE_AVENUE_REACH := 30.0


## Every playable map has an avenue along at least one edge (the player's link to
## the wider city). True when one is already there or one was laid now. It is free
## and not an undo step: it is part of the map, like the terrain preset.
func ensure_edge_avenue() -> bool:
	var network: RoadNetwork = RoadService.get_network()
	if network == null:
		return false
	if has_edge_avenue(network):
		return true
	var profile := _profile_for(&"avenue")
	if profile == null:
		return false
	profile.sanitise()
	profile.recompute_cost()
	var bounds := GridManager.get_bounds()
	var inset := profile.get_total_width() * 0.5 + 1.0
	var far := bounds.end
	var near := bounds.position
	# South first (the default camera looks north over it), then the other three.
	var edges := [
		[Vector2(near.x + 1.0, far.y - inset), Vector2(far.x - 1.0, far.y - inset)],
		[Vector2(near.x + 1.0, near.y + inset), Vector2(far.x - 1.0, near.y + inset)],
		[Vector2(near.x + inset, near.y + 1.0), Vector2(near.x + inset, far.y - 1.0)],
		[Vector2(far.x - inset, near.y + 1.0), Vector2(far.x - inset, far.y - 1.0)],
	]
	for edge in edges:
		var a: Vector2 = edge[0]
		var b: Vector2 = edge[1]
		var start := Vector3(a.x, TerrainService.get_height_at(a.x, a.y), a.y)
		var end := Vector3(b.x, TerrainService.get_height_at(b.x, b.y), b.y)
		var plan := network.plan_placement(&"", start, end, profile, false, 0.0, &"")
		if not bool(plan.get("ok", false)):
			continue
		if network.apply_plan(plan):
			return true
	return false


static func has_edge_avenue(network: RoadNetwork) -> bool:
	if network == null:
		return false
	var bounds := GridManager.get_bounds()
	for segment in network.get_segments():
		if segment.profile == null or segment.profile.get_total_width() < EDGE_AVENUE_MIN_WIDTH:
			continue
		var a := network.get_road_node(segment.start_node_id)
		var b := network.get_road_node(segment.end_node_id)
		if a == null or b == null:
			continue
		var pa := a.get_position_2d()
		var pb := b.get_position_2d()
		var reach := EDGE_AVENUE_REACH
		if absf(pa.y - bounds.end.y) < reach and absf(pb.y - bounds.end.y) < reach:
			return true
		if absf(pa.y - bounds.position.y) < reach and absf(pb.y - bounds.position.y) < reach:
			return true
		if absf(pa.x - bounds.position.x) < reach and absf(pb.x - bounds.position.x) < reach:
			return true
		if absf(pa.x - bounds.end.x) < reach and absf(pb.x - bounds.end.x) < reach:
			return true
	return false


func get_active_def() -> ScenarioDef:
	return _active


func is_sandbox() -> bool:
	return _sandbox


# --- objectives -------------------------------------------------------------


func get_objective_rows() -> Array[Dictionary]:
	if _tracker == null:
		return []
	return _tracker.get_rows()


func get_objective_progress(objective_id: StringName) -> float:
	if _tracker == null:
		return 0.0
	return _tracker.progress_of(objective_id)


func is_objective_complete(objective_id: StringName) -> bool:
	if _tracker == null:
		return false
	return _tracker.is_complete(objective_id)


## False when the last evaluation had no measurement for this objective (a metrics
## service that is absent, or a field with no cells). Measured kinds only.
func has_data(objective_id: StringName) -> bool:
	if _tracker == null:
		return false
	return _tracker.has_data(objective_id)


## Short display form for one objective: "50%", or "done" once it is complete.
## Chrome that does not read the row dictionaries can use this instead.
func get_progress_label(objective_id: StringName) -> String:
	if _tracker == null:
		return ""
	if _tracker.is_complete(objective_id):
		return "done"
	return "%d%%" % int(round(_tracker.progress_of(objective_id) * 100.0))


func get_completed_count() -> int:
	if _tracker == null:
		return 0
	return _tracker.completed_count()


func get_objective_count() -> int:
	if _tracker == null:
		return 0
	return _tracker.objective_count()


## A scenario with no objectives (a stub, or sandbox) is never complete.
func is_scenario_complete() -> bool:
	if _tracker == null:
		return false
	return _tracker.all_complete()


## District-overview lines for the HUD chip's modal (CR-044 hook).
func get_summary_lines() -> Array[String]:
	var lines: Array[String] = []
	if _active == null:
		lines.append("Scenario: none")
		return lines
	lines.append("Scenario: %s" % _active.name)
	if _active.objectives.is_empty():
		lines.append(
			"Goals: none (stub scenario)" if _active.stub else "Goals: none (sandbox)"
		)
		return lines
	lines.append(
		"Goals: %d / %d complete" % [get_completed_count(), get_objective_count()]
	)
	for row in get_objective_rows():
		lines.append(
			"  %s - %d%%%s" % [
				str(row.get("label", "")),
				int(round(float(row.get("progress", 0.0)) * 100.0)),
				" (done)" if bool(row.get("completed", false)) else "",
			]
		)
	return lines


## Evaluate now, regardless of the debounce. Tests and the hourly tick use it.
func evaluate_now() -> void:
	_eval_pending = false
	_last_eval_msec = Time.get_ticks_msec()
	if _tracker == null or _active == null:
		return
	var values: Dictionary = {}
	for objective in _active.objectives:
		values[objective.id] = _observe(objective)
	var changed := _tracker.evaluate(values, GameClock.get_day_index())
	for row in changed:
		var id := StringName(str(row.get("id", "")))
		EventBus.objective_updated.emit(id, float(row.get("progress", 0.0)))
		if bool(row.get("completed", false)) and not _completed_announced.has(id):
			_completed_announced[id] = true
			var objective := _active.get_objective(id)
			var label := objective.label if objective != null else String(id)
			EventBus.toast.emit(0, "Goal complete: %s." % label)
	if not changed.is_empty():
		objectives_changed.emit()
	if not _completed_fired and _tracker.all_complete():
		_completed_fired = true
		scenario_completed.emit(_active.id)
		EventBus.toast.emit(0, "Scenario complete: %s." % _active.name)


## Deferred evaluation for world signals that can arrive in a burst.
func request_evaluation() -> void:
	_eval_pending = true


func _process(_delta: float) -> void:
	if not _eval_pending:
		return
	if Time.get_ticks_msec() - _last_eval_msec < EVALUATE_INTERVAL_MSEC:
		return
	evaluate_now()


# --- terrain and layouts ----------------------------------------------------


## Write the scenario's preset into the live terrain, when there is one. Returns
## false (no error) in a headless world or before TerrainRoot lands. CR-045 asks the
## facade for a first-class heightmap write; until then the canvas is the documented
## seam TerrainService itself uses.
func apply_terrain_preset(def: ScenarioDef) -> bool:
	if def == null:
		return false
	var canvas := TerrainService.get_canvas()
	if canvas == null:
		return false
	var resolution := canvas.get_resolution()
	if resolution < 2:
		return false
	var values := TerrainPresetGenerator.build(
		def.terrain_preset,
		def.seed,
		resolution,
		canvas.get_min_height(),
		canvas.get_max_height()
	)
	if def.id == SANDBOX_ID:
		# Keep the approach level across the entire road. Water slopes down
		# towards the near edge with a gently meandering shoreline.
		var spacing := float(GridManager.district_size) / (resolution - 1)
		for row in range(maxi(0, resolution - ceili(50.0 / spacing)), resolution):
			var distance := (resolution - 1 - row) * spacing
			for x in resolution:
				var i := row * resolution + x
				if GridManager.border == "water":
					var bank := 24.0 + sin(x * spacing * 0.045) * 5.0
					values[i] = lerpf(-3.0, values[i], smoothstep(bank - 12, bank + 6, distance))
				elif GridManager.border == "road":
					values[i] *= smoothstep(19.0, 45.0, distance)
	canvas.set_height_region(Rect2i(0, 0, resolution, resolution), values)
	if def.id == SANDBOX_ID and canvas.has_dirty_chunks():
		canvas.flush_all()
	return true


## Starting a scenario replaces the map. Without this, a second start doubles the
## lots (add_parcel refuses duplicates) and leaves the previous scenario's roads and
## buildings in place. The sandbox deliberately keeps the district.
func _clear_district() -> void:
	# The district is replaced wholesale, not by commands: a history entry from the old
	# district would replay into the new one and charge its cost a second time (B1).
	CommandStack.clear()
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry != null and registry.has_method("get_all") and registry.has_method("remove"):
		var instances: Array = registry.call("get_all")
		for raw in instances:
			var instance: Object = raw
			if instance != null:
				registry.call("remove", StringName(str(instance.get("id"))))
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("clear"):
		parcels.call("clear")
	var network: Object = RoadService.get_network()
	if network != null:
		network.call("clear")


## Apply the starting road/parcel/building rows. Returns the counts that landed; a
## missing owning service is warned about once and its rows skipped, never fatal.
## One evaluation is enough: start_scenario() runs it after the tracker exists.
func _apply_starting_layouts(def: ScenarioDef) -> void:
	_apply_roads(def.roads)
	_apply_parcels(def.parcels)
	# Level the starting lots the way player-laid lots are levelled, or a hilly preset
	# leaves them too steep to build on. It comes before the buildings, which sit on it.
	_grade_starting_lots()
	_apply_buildings(def.buildings)


func _grade_starting_lots() -> void:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if parcels == null:
		return
	var polygons: Array = []
	var ids: Array = []
	for parcel in parcels.get_parcels():
		polygons.append(parcel.get_polygon())
		ids.append(parcel.id)
	SiteGrading.apply_to_terrain(SiteGrading.lot_site(polygons, ids))


## Vacant lots only fill from the district's pool, and clearing the district emptied it.
func _seed_growth() -> void:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("seed_growth_library"):
		parcels.call("seed_growth_library")


## A scenario fixes which lot types fill themselves (`no_auto_fill`, zone names);
## only the sandbox leaves that to the player. Null releases the lock.
func _lock_auto_fill(def: ScenarioDef) -> void:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if parcels == null:
		return
	if def == null or def.id == SANDBOX_ID:
		parcels.unlock_auto_fill()
		return
	var off: Array[int] = []
	for zone_name in def.constraints.get("no_auto_fill", []):
		off.append(ScenarioObjective.zone_from_name(str(zone_name)))
	parcels.lock_auto_fill(off)


func _apply_roads(rows: Array) -> int:
	if rows.is_empty():
		return 0
	var network: Object = RoadService.get_network()
	if network == null:
		push_warning("ScenarioService: no road network; %d starting roads skipped." % rows.size())
		return 0
	var applied := 0
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var points_value: Variant = row.get("points", [])
		if not (points_value is Array) or (points_value as Array).size() < 2:
			push_warning("ScenarioService: a starting road has fewer than two points; skipped.")
			continue
		var profile := _profile_for(StringName(str(row.get("profile", "street"))))
		if profile == null:
			continue
		var node_ids: Array[StringName] = []
		var control := PackedVector3Array()
		var points: Array = points_value
		var valid := true
		for index in points.size():
			var point: Variant = points[index]
			if not (point is Array) or (point as Array).size() < 2:
				valid = false
				break
			var xz := Vector2(float((point as Array)[0]), float((point as Array)[1]))
			var position := Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y)
			if index == 0 or index == points.size() - 1:
				var shared: Variant = _nearby_node(network, xz)
				var node: Variant = shared
				if node == null:
					node = network.call("add_node", position, &"")
				if node == null:
					valid = false
					break
				var node_id := StringName(str(node.get("id")))
				if node_id == &"":
					valid = false
					break
				node_ids.append(node_id)
				Ids.observe(node_id)
			else:
				control.append(position)
		if not valid or node_ids.size() < 2:
			continue
		var segment_value: Variant = network.call(
			"add_segment",
			node_ids[0],
			node_ids[node_ids.size() - 1],
			profile,
			control,
			StringName(str(row.get("id", "")))
		)
		if segment_value == null:
			continue
		Ids.observe(StringName(str(segment_value.get("id"))))
		applied += 1
	return applied


func _nearby_node(network: Object, xz: Vector2) -> Variant:
	if network == null or not network.has_method("get_nodes"):
		return null
	var best: Variant = null
	var best_d := 0.5
	for raw in network.call("get_nodes") as Array:
		if raw == null:
			continue
		var pos: Vector3 = raw.position
		var d := Vector2(pos.x - xz.x, pos.z - xz.y).length()
		if d <= best_d:
			best_d = d
			best = raw
	return best


func _apply_parcels(rows: Array) -> int:
	if rows.is_empty():
		return 0
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("add_parcel"):
		push_warning("ScenarioService: no parcel registry; %d starting lots skipped." % rows.size())
		return 0
	# The scenario authors the initial district before its first parcel.
	var owner := &""
	if parcels is ParcelManager and parcels.enforce_communities:
		var sites := PackedVector2Array()
		for site in rows:
			if site is Dictionary and site.get("polygon", null) is Array:
				for point in site.polygon:
					if point is Array and point.size() >= 2:
						sites.append(Vector2(float(point[0]), float(point[1])))
		if sites.size() >= 3:
			var bounds := ZoneGeom.bounds(sites).grow(2.0)
			owner = parcels.add_community(PackedVector2Array([bounds.position,
				Vector2(bounds.end.x, bounds.position.y), bounds.end,
				Vector2(bounds.position.x, bounds.end.y)]), "Starting community")
		if owner == &"":
			return 0
	var applied := 0
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var polygon_value: Variant = row.get("polygon", [])
		if not (polygon_value is Array) or (polygon_value as Array).size() < 3:
			push_warning("ScenarioService: a starting lot has fewer than three points; skipped.")
			continue
		var polygon := PackedVector2Array()
		var point_rows: Array = polygon_value
		for point in point_rows:
			if not (point is Array) or (point as Array).size() < 2:
				polygon.clear()
				break
			polygon.append(Vector2(float((point as Array)[0]), float((point as Array)[1])))
		if polygon.size() < 3:
			continue
		var parcel := ZoneParcel.new()
		parcel.community_id = owner
		parcel.id = StringName(str(row.get("id", "")))
		if parcel.id == &"":
			parcel.id = Ids.next(&"parcel")
		var zone_value := ScenarioObjective.zone_from_name(str(row.get("zone", "residential")))
		if zone_value < 0:
			zone_value = int(ZoneParcel.Zone.RESIDENTIAL)
		parcel.zone = zone_value as ZoneParcel.Zone
		parcel.density = clampi(int(row.get("density", 0)), 0, 2)
		# add_parcel() re-reads get_polygon(); assign the authored outline first or it
		# sees an empty polygon and rejects the lot.
		if not parcel.assign_polygon(polygon, 0.0):
			push_warning("ScenarioService: starting lot '%s' has an invalid outline." % parcel.id)
			continue
		if not bool(parcels.call("add_parcel", parcel)):
			push_warning("ScenarioService: starting lot '%s' was refused." % parcel.id)
			continue
		Ids.observe(parcel.id)
		applied += 1
	return applied


func _apply_buildings(rows: Array) -> int:
	if rows.is_empty():
		return 0
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method("add"):
		push_warning("ScenarioService: no building registry; %d starting buildings skipped." % rows.size())
		return 0
	var applied := 0
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var instance := _make_instance(raw as Dictionary)
		if instance == null:
			continue
		# A building belongs to the lot it stands on (the community rule), and the lot
		# has to name it back or a save of this district would not load.
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels != null:
			var centre := instance.get_aabb().get_center()
			var lot := parcels.parcel_at(centre)
			if lot != null:
				instance.parcel_id = lot.id
		if not bool(registry.call("add", instance)):
			push_warning("ScenarioService: starting building '%s' was refused." % instance.id)
			continue
		if parcels != null and instance.parcel_id != &"":
			parcels.assign_building(instance.parcel_id, instance.id, true)
		Ids.observe(instance.id)
		applied += 1
	return applied


## A simple rectangular shell from a layout row. Built from the data classes the
## studio itself uses, so a scenario has no dependency on a stock blueprint id.
func _make_instance(row: Dictionary) -> BuildingInstance:
	var center_value: Variant = row.get("center", [])
	var size_value: Variant = row.get("size", [12, 9])
	if not (center_value is Array) or (center_value as Array).size() < 2:
		return null
	if not (size_value is Array) or (size_value as Array).size() < 2:
		return null
	var width := clampf(float((size_value as Array)[0]), 4.0, 60.0)
	var depth := clampf(float((size_value as Array)[1]), 4.0, 60.0)
	var storeys := clampi(int(row.get("storeys", 1)), 1, 8)
	var use_tag := StringName(str(row.get("use_tag", "residential")))
	var instance_id := StringName(str(row.get("id", "")))
	if instance_id == &"":
		instance_id = Ids.next(&"bld")

	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("scenario_%s" % String(instance_id))
	blueprint.name = str(row.get("name", "Scenario building"))
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = use_tag
	for storey in storeys:
		var floor := FloorData.new()
		floor.floor_index = storey
		floor.ceiling_height = 3.2
		# Centred on the instance origin, so the row's "center" is the middle of the shell.
		floor.rect_walls(Rect2(-width * 0.5, -depth * 0.5, width, depth), &"brick", 0.2)
		floor.rebuild_slab()
		blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	if not blueprint.validate():
		return null

	var instance := BuildingInstance.new()
	instance.id = instance_id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	var center_x := float((center_value as Array)[0])
	var center_z := float((center_value as Array)[1])
	# A preset is written before the layout, so the shell sits on its new ground.
	instance.transform = Transform3D(
		Basis.IDENTITY,
		Vector3(center_x, TerrainService.get_height_at(center_x, center_z), center_z)
	)
	return instance


## RoadProfile is a data class, so a scenario can build a cross-section without
## importing lane R's profile library. CR-044's chrome hook has no road dependency.
func _profile_for(profile_id: StringName) -> RoadProfile:
	var row: Variant = PROFILES.get(profile_id)
	if row == null:
		if not _warned_profiles.has(profile_id):
			_warned_profiles[profile_id] = true
			push_warning(
				"ScenarioService: unknown road profile '%s'; using the street cross-section."
				% profile_id
			)
		row = PROFILES[&"street"]
	return RoadProfile.from_dict((row as Dictionary).duplicate(true))


# --- budget, agents, constraints -------------------------------------------


func _apply_budget(def: ScenarioDef) -> void:
	EconomyManager.is_infinite_funds = def.budget_mode == ScenarioDef.BudgetMode.INFINITE
	EconomyManager.set_balance_cents(
		clampi(def.starting_balance_cents, 0, ScenarioDef.MAX_BALANCE_CENTS),
		"scenario: %s" % def.id
	)


## CR-034's seam: SimService reads the budget duck-typed, so a build without the sim
## lane simply keeps its defaults.
func _configure_sim(def: ScenarioDef) -> void:
	var sim: Object = ServiceLocator.get_service(&"sim")
	if sim == null or not sim.has_method("configure_from_scenario"):
		return
	sim.call("configure_from_scenario", def)


func _check_constraints(def: ScenarioDef) -> void:
	if not bool(def.constraints.get("no_industrial", false)):
		return
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcels"):
		return
	var industrial := 0
	var rows: Array = parcels.call("get_parcels")
	for raw in rows:
		var parcel: Object = raw
		if parcel != null and int(parcel.get("zone")) == ZoneParcel.Zone.INDUSTRIAL:
			industrial += 1
	if industrial > 0:
		EventBus.toast.emit(1, "This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules.")


# --- observation ------------------------------------------------------------


func _observe(objective: ScenarioObjective) -> float:
	match objective.kind:
		ScenarioObjective.Kind.METRIC:
			return _metric_mean(objective.metric)
		ScenarioObjective.Kind.BUDGET:
			return float(EconomyManager.get_balance_cents())
		ScenarioObjective.Kind.COUNT:
			return float(_count_for(objective))
		ScenarioObjective.Kind.PRESERVE:
			return _preserve_value(objective)
	return 0.0


## Mean of the metric field over the whole district. NO_DATA (NAN) with no metrics
## service or an empty field: a missing overlay must hold an objective, never complete
## it, and 0.0 would satisfy every "at most" threshold.
const WORKSHOP_IDS: Array[StringName] = [&"road_workshop", &"market_street_turn", &"mill_gate", &"two_schools_one_hill"]


## Wave 8: traffic challenge ids come from one list; the old six stay unchanged.
func is_workshop_id(scenario_id: StringName) -> bool:
	return WORKSHOP_IDS.has(scenario_id)


func is_workshop() -> bool:
	return _active != null and is_workshop_id(_active.id)


## Wave 8: traffic metrics read the live mobility graph without touching it.
func _traffic_metric(metric_id: StringName) -> float:
	var mobility: Object = ServiceLocator.get_service(&"mobility")
	if mobility == null or not mobility.has_method("get_traffic") or not mobility.has_method("get_lane_graph"):
		return NO_DATA
	var traffic: Variant = mobility.call("get_traffic")
	var lanes: Variant = mobility.call("get_lane_graph")
	if traffic == null or lanes == null:
		return NO_DATA
	if metric_id == &"traffic_saturation":
		return float(traffic.call("get_average_saturation"))
	var total := 0.0
	var nodes: Array = lanes.call("get_node_ids")
	for node_id in nodes:
		total += float(traffic.call("get_intersection_delay", node_id))
	return total


func _metric_mean(metric_id: StringName) -> float:
	if metric_id == &"traffic_delay" or metric_id == &"traffic_saturation":
		return _traffic_metric(metric_id)
	var metrics: Object = ServiceLocator.get_service(&"metrics")
	if metrics == null or not metrics.has_method("get_field"):
		return NO_DATA
	var field: Variant = metrics.call("get_field", metric_id)
	if not (field is PackedFloat32Array):
		return NO_DATA
	var values: PackedFloat32Array = field
	if values.is_empty():
		return NO_DATA
	var total := 0.0
	for value in values:
		total += value
	return total / float(values.size())


func _count_for(objective: ScenarioObjective) -> int:
	if objective.use_tag != &"":
		return _count_buildings(objective)
	return _count_lots(objective)


func _count_lots(objective: ScenarioObjective) -> int:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcels"):
		return 0
	var count := 0
	var rows: Array = parcels.call("get_parcels")
	for raw in rows:
		var parcel: Object = raw
		if parcel == null:
			continue
		if int(parcel.get("zone")) != objective.zone:
			continue
		if objective.min_area_m2 > 0.0 and float(parcel.call("get_area")) < objective.min_area_m2:
			continue
		count += 1
	return count


func _count_buildings(objective: ScenarioObjective) -> int:
	var registry: Object = ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method("get_all"):
		return 0
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	var count := 0
	var rows: Array = registry.call("get_all")
	for raw in rows:
		var instance: BuildingInstance = raw as BuildingInstance
		if instance == null or instance.blueprint == null:
			continue
		if instance.blueprint.use_tag != objective.use_tag:
			continue
		# A garage or shed is part of its home, not one more of them (CR-094).
		if BuildingLotPolicy.is_accessory(instance):
			continue
		if objective.zone >= 0:
			if parcels == null or not parcels.has_method("parcel_at"):
				continue
			var bounds := instance.get_aabb()
			var parcel: Variant = parcels.call("parcel_at", bounds.get_center())
			if parcel == null or int((parcel as Object).get("zone")) != objective.zone:
				continue
		count += 1
	return count


func _preserve_value(objective: ScenarioObjective) -> float:
	if objective.parcel_id == &"":
		return 0.0
	var baseline: Variant = _baselines.get(objective.parcel_id)
	if not (baseline is Dictionary) or (baseline as Dictionary).is_empty():
		return 0.0
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcel"):
		return 0.0
	var parcel: Variant = parcels.call("get_parcel", objective.parcel_id)
	if parcel == null:
		return 0.0
	var parcel_object: Object = parcel
	var polygon: Variant = parcel_object.call("get_polygon")
	if not (polygon is PackedVector2Array):
		return 0.0
	var base: Dictionary = baseline
	if int(parcel_object.get("zone")) != int(base.get("zone", -1)):
		return 0.0
	var current_polygon: PackedVector2Array = polygon
	var base_polygon: PackedVector2Array = base.get("polygon", PackedVector2Array())
	if current_polygon != base_polygon:
		return 0.0
	return 1.0


func _snapshot_heritage(def: ScenarioDef) -> void:
	_baselines.clear()
	if def == null:
		return
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method("get_parcel"):
		return
	for objective in def.objectives:
		if objective.kind != ScenarioObjective.Kind.PRESERVE:
			continue
		if _baselines.has(objective.parcel_id):
			continue
		var parcel: Variant = parcels.call("get_parcel", objective.parcel_id)
		if parcel == null:
			push_warning(
				"ScenarioService: heritage parcel '%s' is not in the district." % objective.parcel_id
			)
			continue
		var parcel_object: Object = parcel
		var polygon: Variant = parcel_object.call("get_polygon")
		if not (polygon is PackedVector2Array):
			continue
		_baselines[objective.parcel_id] = {
			"zone": int(parcel_object.get("zone")),
			"polygon": (polygon as PackedVector2Array).duplicate(),
		}


# --- signals ----------------------------------------------------------------


func _on_hour_changed(_hour: int, _day: int, _month: int, _year: int) -> void:
	evaluate_now()


func _on_funds_changed(_balance_cents: int, _delta_cents: int) -> void:
	request_evaluation()


func _on_parcel_changed(_parcel_id: StringName) -> void:
	request_evaluation()


func _on_parcel_removed(_parcel_id: StringName) -> void:
	request_evaluation()


func _on_building_changed(_instance_id: StringName) -> void:
	request_evaluation()


# --- Wave 8 workshop and challenge records --------------------------------


## Content version of a workshop/challenge definition; 0 for anything unknown.
func get_content_version(scenario_id: StringName) -> int:
	_ensure_catalog()
	var def := _library.get_def(scenario_id)
	return def.content_version if def != null else 0


## Traffic fixture for a challenge, or {} for the workshop and old scenarios.
func get_challenge(scenario_id: StringName) -> Dictionary:
	_ensure_catalog()
	var def := _library.get_def(scenario_id)
	return def.challenge.duplicate(true) if def != null else {}


## Resolve a challenge's coordinate pairs to live road node ids, nearest first.
func resolve_challenge_pairs(scenario_id: StringName, network: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if network == null or not network.has_method("get_nodes"):
		return out
	var nodes: Array = network.call("get_nodes")
	for raw in get_challenge(scenario_id).get("pairs", []):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var from_pos: Variant = row.get("from", null)
		var to_pos: Variant = row.get("to", null)
		if not (from_pos is Array) or not (to_pos is Array):
			continue
		var from_node := _nearest_node_id(nodes, from_pos)
		var to_node := _nearest_node_id(nodes, to_pos)
		if from_node == &"" or to_node == &"" or from_node == to_node:
			continue
		var resolved := row.duplicate(true)
		resolved["from_node"] = from_node
		resolved["to_node"] = to_node
		out.append(resolved)
	return out


func _nearest_node_id(nodes: Array, point: Array) -> StringName:
	if point.size() < 2:
		return &""
	var tx := float(point[0])
	var tz := float(point[1])
	var best := &""
	var best_d := INF
	for raw in nodes:
		var node: Variant = raw
		if node == null:
			continue
		var pos: Vector3 = node.position
		var d := Vector2(pos.x - tx, pos.z - tz).length()
		if d < best_d:
			best_d = d
			best = node.id
	return best


## Resumable draft, isolated per challenge id and content version.
func save_challenge_draft(scenario_id: StringName, plan: Dictionary, summary: Dictionary = {}) -> bool:
	if not is_workshop_id(scenario_id) or plan.is_empty():
		return false
	var version := get_content_version(scenario_id)
	if version <= 0:
		return false
	_challenge_drafts[scenario_id] = {
		"version": version, "plan": plan.duplicate(true), "summary": summary.duplicate(true),
	}
	return true


func get_challenge_draft(scenario_id: StringName) -> Dictionary:
	if not _challenge_drafts.has(scenario_id):
		return {}
	var entry: Dictionary = _challenge_drafts[scenario_id]
	if int(entry.get("version", -1)) != get_content_version(scenario_id):
		return {}
	return entry.duplicate(true)


## Publish a win only when the plan was accepted and a matching measurement passed.
func publish_challenge_result(scenario_id: StringName, result: Dictionary) -> bool:
	if not is_workshop_id(scenario_id):
		return false
	if not bool(result.get("plan_accepted", false)):
		return false
	if not bool(result.get("measured", false)):
		return false
	if str(result.get("demand_id", "")).is_empty():
		return false
	var version := get_content_version(scenario_id)
	if version <= 0 or int(result.get("content_version", -1)) != version:
		return false
	var value_value: Variant = result.get("measured_value", null)
	if not (value_value is float or value_value is int):
		return false
	var value := float(value_value)
	if not is_finite(value):
		return false
	var passed := bool(result.get("passed", false))
	var entry: Dictionary = _challenge_records.get(scenario_id, {})
	if entry.is_empty() or int(entry.get("version", -1)) != version:
		entry = {"version": version, "best": {}, "attempts": 0}
	entry["attempts"] = int(entry.get("attempts", 0)) + 1
	if passed:
		var old_best: Dictionary = entry.get("best", {})
		if old_best.is_empty() or value < float(old_best.get("measured_value", INF)):
			var best := result.duplicate(true)
			best["scenario_id"] = String(scenario_id)
			best["content_version"] = version
			best["measured_value"] = value
			entry["best"] = best
	_challenge_records[scenario_id] = entry
	return passed


func get_challenge_record(scenario_id: StringName) -> Dictionary:
	if not _challenge_records.has(scenario_id):
		return {}
	var entry: Dictionary = _challenge_records[scenario_id]
	if int(entry.get("version", -1)) != get_content_version(scenario_id):
		return {}
	return entry.duplicate(true)


## Retry the active challenge without deleting its best record or draft.
func retry_active() -> bool:
	if _active == null or not is_workshop_id(_active.id):
		return false
	return start_scenario(_active.id)


## Continue in free build; the source challenge record stays in the ledger.
func continue_in_free_build() -> bool:
	if not is_workshop():
		return false
	_last_workshop_source = _active.id
	return start_sandbox(false, false)


func get_last_workshop_source() -> StringName:
	return _last_workshop_source


func _seed_challenge_traffic(def: ScenarioDef) -> void:
	if def.challenge.is_empty():
		return
	var mobility: Object = ServiceLocator.get_service(&"mobility")
	var network: Object = RoadService.get_network()
	if mobility == null or network == null:
		return
	if mobility.has_method("rebuild_now"):
		mobility.call("rebuild_now")
	if not mobility.has_method("get_traffic"):
		return
	var traffic: Variant = mobility.call("get_traffic")
	if traffic == null or not traffic.has_method("add_trip"):
		return
	if traffic.has_method("clear_load"):
		traffic.call("clear_load")
	for row in resolve_challenge_pairs(def.id, network):
		traffic.call("add_trip", row.get("from_node"), row.get("to_node"), float(row.get("vph", 0.0)))


## Version 1 saves predate the workshop ledger; they load with empty records.
func migrate_state(_from_version: int, section: Dictionary) -> Dictionary:
	return section


# --- save contract §5b ------------------------------------------------------


func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var heritage: Array = []
	for parcel_id in _baselines.keys():
		var baseline: Dictionary = _baselines[parcel_id]
		heritage.append({
			"id": String(parcel_id),
			"zone": int(baseline.get("zone", -1)),
			"polygon": (baseline.get("polygon", PackedVector2Array()) as PackedVector2Array).duplicate(),
		})
	return {
		"scenario_id": String(_active.id) if _active != null else "",
		"started": _active != null,
		"sandbox": _sandbox,
		"infinite_funds": (
			_active != null and _active.budget_mode == ScenarioDef.BudgetMode.INFINITE
		),
		"terrain_preset": String(_active.terrain_preset) if _active != null else "flat",
		"completed_fired": _completed_fired,
		"objectives": _tracker.save_state() if _tracker != null else {},
		"heritage": heritage,
		"workshop_records": _challenge_records.duplicate(true),
		"workshop_drafts": _challenge_drafts.duplicate(true),
		"workshop_source": String(_last_workshop_source),
	}


## Restore objective state only. Terrain, roads, lots and buildings have their own
## save sections; a load must never re-run start_scenario().
func load_state(state: Dictionary) -> Error:
	var scenario_id := StringName(str(state.get("scenario_id", "")))
	var started := bool(state.get("started", false))
	_completed_fired = bool(state.get("completed_fired", false))
	_baselines.clear()
	var heritage: Variant = state.get("heritage", [])
	if heritage is Array:
		for raw in heritage as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var parcel_id := StringName(str(row.get("id", "")))
			var polygon: Variant = row.get("polygon")
			if parcel_id == &"" or not (polygon is PackedVector2Array):
				continue
			_baselines[parcel_id] = {
				"zone": int(row.get("zone", -1)),
				"polygon": (polygon as PackedVector2Array).duplicate(),
			}

	_ensure_catalog()
	_challenge_records.clear()
	_challenge_drafts.clear()
	_last_workshop_source = &""
	var saved_records: Variant = state.get("workshop_records", {})
	if saved_records is Dictionary:
		for raw_id in (saved_records as Dictionary).keys():
			var rid := StringName(str(raw_id))
			var raw_entry: Variant = (saved_records as Dictionary)[raw_id]
			if not is_workshop_id(rid) or not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry
			if int(entry.get("version", -1)) != get_content_version(rid):
				continue
			if not (entry.get("best", {}) is Dictionary):
				continue
			_challenge_records[rid] = entry.duplicate(true)
	var saved_drafts: Variant = state.get("workshop_drafts", {})
	if saved_drafts is Dictionary:
		for raw_id in (saved_drafts as Dictionary).keys():
			var did := StringName(str(raw_id))
			var raw_draft: Variant = (saved_drafts as Dictionary)[raw_id]
			if not is_workshop_id(did) or not (raw_draft is Dictionary):
				continue
			var draft: Dictionary = raw_draft
			if int(draft.get("version", -1)) == get_content_version(did):
				_challenge_drafts[did] = draft.duplicate(true)
	var saved_source := StringName(str(state.get("workshop_source", "")))
	if is_workshop_id(saved_source):
		_last_workshop_source = saved_source

	if not started or scenario_id == &"":
		_active = null
		_sandbox = false
		_tracker = null
		_lock_auto_fill(null)
		_completed_announced.clear()
		objectives_changed.emit()
		return OK

	_ensure_catalog()
	var def := _library.get_def(scenario_id)
	if def == null and scenario_id == SANDBOX_ID:
		def = ScenarioDef.make_sandbox(
			bool(state.get("infinite_funds", false)),
			StringName(str(state.get("terrain_preset", "flat"))) != &"flat",
			EconomyManager.get_balance_cents()
		)
	if def == null:
		# A save from a build with a content pack this one does not have: keep the
		# session alive with no active scenario rather than fail the whole load.
		push_warning("ScenarioService: scenario '%s' is not in this build; state cleared." % scenario_id)
		_active = null
		_sandbox = false
		_tracker = null
		_lock_auto_fill(null)
		_completed_announced.clear()
		objectives_changed.emit()
		return OK

	_active = def
	_lock_auto_fill(def)
	_sandbox = bool(state.get("sandbox", false))
	_tracker = ScenarioObjectiveTracker.new()
	_tracker.setup(def.objectives)
	var tracker_state: Variant = state.get("objectives", {})
	if tracker_state is Dictionary:
		_tracker.load_state(tracker_state as Dictionary)
	_completed_announced.clear()
	for objective in def.objectives:
		if _tracker.is_complete(objective.id):
			_completed_announced[objective.id] = true
		EventBus.objective_updated.emit(objective.id, _tracker.progress_of(objective.id))
	objectives_changed.emit()
	return OK


func _ensure_catalog() -> void:
	if _catalog_loaded:
		return
	_library.load_all()
	_catalog_loaded = true
