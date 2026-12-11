extends Node
## Scratch probe for the independent Wave 6 growth/compatibility review.
## Read-only against production code: it builds districts in memory, drives the
## real ParcelManager / BuildingRegistry / DistrictBuildingGrowth / LiveLotQuote /
## ApplyLotEditCommand / StudioLotContext / SaveService, and prints PASS/FAIL.
##
## The growth placement facade is a scratch stand-in for the BC7.1 mount. It has
## two modes:
##   naive     - the documented BC6.2 seam: transform origin = request anchor,
##               rotation = Basis(UP, deg_to_rad(rotation_deg)).
##   corrected - the same seam plus the envelope/floor centroid offset and the
##               policy-to-Godot rotation sign. Used to show the defect is fixable.
##
## Exit code 0 when every probe check passed, 1 otherwise. Findings are explicit
## FAIL lines; the report records them as review findings.

const SEED := 4242
const DISTRICT_BOUNDS := Rect2(-200.0, -200.0, 400.0, 400.0)
const TOWER_TEMPLATE := &"tmpl_highstreet_tower"
const TOWER_BLUEPRINT := &"stock_highstreet_tower"
const STOREFRONT_TEMPLATE := &"tmpl_corner_storefront"
const STOREFRONT_BLUEPRINT := &"stock_corner_storefront"
const TERRACE_TEMPLATE := &"tmpl_terrace_porch"
const PROTECTED_LOT := &"lot_review_protected"
const MIXED_LOT := &"lot_review_mixed"
const TIGHT_LOT := &"lot_review_tight"
const TIGHT_UI_LOT := &"lot_review_ui"


class FakePadTerrain extends Node:
	var gradient := 0.0
	var pad_rect := Rect2()
	var pad_y := 0.0
	var leveled := false
	var applied: Array = []
	var undone: Array = []

	func get_height_at(x: float, z: float) -> float:
		if leveled and pad_rect.has_point(Vector2(x, z)):
			return pad_y
		return x * gradient

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		applied.append({"footprint": footprint.duplicate(), "target_y": target_y})
		var token := {"rect": pad_rect, "y": pad_y, "leveled": leveled}
		pad_rect = _bounds(footprint)
		pad_y = target_y
		leveled = true
		return token

	func undo_grading(token: Variant) -> void:
		undone.append(token)
		if token is Dictionary:
			var value: Dictionary = token
			pad_rect = value.get("rect", Rect2())
			pad_y = float(value.get("y", 0.0))
			leveled = bool(value.get("leveled", false))

	static func _bounds(points: PackedVector2Array) -> Rect2:
		if points.is_empty():
			return Rect2()
		var low := points[0]
		var high := points[0]
		for point in points:
			low.x = minf(low.x, point.x)
			low.y = minf(low.y, point.y)
			high.x = maxf(high.x, point.x)
			high.y = maxf(high.y, point.y)
		return Rect2(low, high - low)


class LibraryAdapter extends RefCounted:
	func list_templates() -> Array[Dictionary]:
		return BlueprintLibrary.list_templates()

	func resolve_template(
		template_id: StringName,
		variant_id: StringName,
		colorway_id: StringName
	) -> Dictionary:
		return BlueprintLibrary.resolve_template(template_id, variant_id, colorway_id)


class GrowthFacade extends RefCounted:
	var manager: ParcelManager = null
	var registry: BuildingRegistry = null
	var mode: StringName = &"naive"
	var link_instance := true
	var recheck_roads := false
	var drop_roads_on_first_call := false
	var touch_other_lot := false
	var calls: Array[Dictionary] = []
	var placed: Array[Dictionary] = []
	var first_call_done := false

	func place_growth(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		if not first_call_done:
			first_call_done = true
			if drop_roads_on_first_call:
				RoadService.clear_curb_plans()
				RoadService.set_network(null)
			if touch_other_lot and manager != null:
				var current := StringName(str(request.get("parcel_id", "")))
				for parcel in manager.get_parcels():
					if parcel.id != current:
						manager.touch(parcel.id)
						break
		var parcel_id := StringName(str(request.get("parcel_id", "")))
		var parcel := manager.get_parcel(parcel_id) if manager != null else null
		if parcel == null:
			return _fail(&"parcel_missing", "The lot is gone.")
		if parcel.is_locked() or not parcel.get_protected_building_ids().is_empty():
			return _fail(&"protected", "The lot is locked.")
		if not parcel.get_building_ids().is_empty():
			return _fail(&"occupied", "The lot is occupied.")
		if manager.get_parcel_revision(parcel_id) != int(request.get("parcel_revision", -1)):
			return _fail(&"stale_target", "The lot changed.")
		var blueprint: BuildingBlueprint = request.get("blueprint", null)
		if blueprint == null:
			return _fail(&"no_blueprint", "No blueprint.")
		var shell := PackedVector2Array()
		var shells: Variant = request.get("shell_polygons", [])
		if shells is Array and not (shells as Array).is_empty() and (shells as Array)[0] is PackedVector2Array:
			shell = (shells as Array)[0] as PackedVector2Array
		var site := PackedVector2Array()
		var site_value: Variant = request.get("site_polygon", PackedVector2Array())
		if site_value is PackedVector2Array:
			site = site_value as PackedVector2Array
		if recheck_roads:
			var roads: Array = []
			if RoadService != null and RoadService.has_method("is_ready") and bool(RoadService.call("is_ready")):
				var edges: Variant = RoadService.call("query_edges_in_rect", DISTRICT_BOUNDS)
				if edges is Array:
					roads = edges as Array
			var verdict := BuildingLotPolicy.evaluate_for_growth([shell], site, parcel, {
				"roads": roads,
				"use_tag": request.get("use_tag", &""),
				"height_m": float(request.get("height_m", 0.0)),
				"rules": DistrictBuildingGrowthPolicy.default_growth_rules(),
			})
			if not bool(verdict.get("eligible", false)):
				return _fail(&"road_stale", "Road access changed since the plan.")
		var xform := _transform_for(request, blueprint)
		var instance := BuildingInstance.new()
		instance.blueprint = blueprint
		instance.blueprint_id = blueprint.id
		instance.transform = xform
		if link_instance:
			instance.parcel_id = parcel_id
		instance.variation_seed = 0
		instance.id = Ids.next(&"bld")
		if not registry.add(instance):
			return _fail(&"registry_refused", "The registry refused the shell.")
		if not manager.assign_building(parcel_id, instance.id, false):
			registry.remove(instance.id)
			return _fail(&"assign_failed", "The lot refused the building.")
		placed.append({
			"parcel_id": parcel_id,
			"building_id": instance.id,
			"request": request.duplicate(true),
		})
		return {"ok": true, "building_id": instance.id, "reason_code": &"", "reason": ""}

	func _transform_for(request: Dictionary, blueprint: BuildingBlueprint) -> Transform3D:
		var anchor: Vector2 = request.get("anchor", Vector2.ZERO)
		var rotation_deg := float(request.get("rotation_deg", 0.0))
		if mode == &"naive":
			return Transform3D(Basis(Vector3.UP, deg_to_rad(rotation_deg)), Vector3(anchor.x, 0.0, anchor.y))
		var c_env := ZoneGeom.centroid(DistrictBuildingGrowthPolicy.body_envelope(blueprint))
		var c_floor := blueprint.footprint_centroid()
		var basis := Basis(Vector3.UP, -deg_to_rad(rotation_deg))
		var offset: Vector3 = basis * Vector3(c_floor.x - c_env.x, 0.0, c_floor.y - c_env.y)
		return Transform3D(basis, Vector3(anchor.x + offset.x, 0.0, anchor.y + offset.z))

	func _fail(code: StringName, text: String) -> Dictionary:
		return {"ok": false, "building_id": &"", "reason_code": code, "reason": text}


var _checks := 0
var _fails := 0
var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _terrain: FakePadTerrain = null
var _road_net: RoadNetwork = null
var _profile_library: RoadProfileLibrary = null
var _toasts: Array[String] = []


# --- assertions -------------------------------------------------------------

func _check(condition: bool, what: String) -> void:
	_checks += 1
	if condition:
		print("PASS  ", what)
	else:
		_fails += 1
		print("FAIL  ", what)


func _eq(got: Variant, want: Variant, what: String) -> void:
	_check(got == want, "%s (got %s, want %s)" % [what, str(got), str(want)])


func _note(text: String) -> void:
	print("NOTE  ", text)


# --- probe ------------------------------------------------------------------

func run_probe() -> int:
	_ids_snapshot = Ids.snapshot()
	EventBus.toast.connect(_on_toast)
	print("=== BC6 growth / compatibility review probe ===")
	_section_main_growth()
	_section_stale_lot()
	_section_stale_road()
	_section_orientation()
	_section_live_observer()
	_section_multi_lot_quote()
	_section_ui_save_load_and_g1()
	print("=== RESULT: %d checks, %d failures ===" % [_checks, _fails])
	if EventBus.toast.is_connected(_on_toast):
		EventBus.toast.disconnect(_on_toast)
	_cleanup_city()
	CommandStack.clear()
	EconomyManager.reset()
	GameClock.reset()
	Ids.restore(_ids_snapshot)
	return 0 if _fails == 0 else 1


var _ids_snapshot: Dictionary = {}


func _on_toast(_severity: int, message: String) -> void:
	_toasts.append(String(message))


func _reset_toasts() -> void:
	_toasts.clear()


# --- city harness -----------------------------------------------------------

func _cleanup_city() -> void:
	if _registry != null:
		_registry.shutdown()
		if is_instance_valid(_registry):
			_registry.free()
		_registry = null
	if _parcels != null and is_instance_valid(_parcels):
		var parent := _parcels.get_parent()
		if parent != null:
			parent.remove_child(_parcels)
		_parcels.free()
		_parcels = null
	if _terrain != null and is_instance_valid(_terrain):
		var parent := _terrain.get_parent()
		if parent != null:
			parent.remove_child(_terrain)
		_terrain.free()
		_terrain = null
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	if _road_net != null and is_instance_valid(_road_net):
		var parent := _road_net.get_parent()
		if parent != null:
			parent.remove_child(_road_net)
		_road_net.free()
		_road_net = null
	_profile_library = null
	CommandStack.clear()
	EconomyManager.reset()
	EconomyManager.set_balance_cents(50_000_000)
	GameClock.reset()
	_reset_toasts()


func _new_city(lots: Array, with_road: bool) -> void:
	_cleanup_city()
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	add_child(_parcels)
	_terrain = FakePadTerrain.new()
	add_child(_terrain)
	for raw in lots:
		var row: Array = raw
		var parcel := ZoneParcel.new()
		parcel.id = StringName(str(row[0]))
		parcel.zone = int(row[1]) as ZoneParcel.Zone
		if not parcel.assign_polygon(row[2] as PackedVector2Array, 0.0):
			_check(false, "lot %s polygon" % str(row[0]))
			continue
		if not _parcels.add_parcel(parcel):
			_check(false, "lot %s register" % str(row[0]))
	if with_road:
		_add_street()


func _add_street() -> void:
	_road_net = RoadNetwork.new()
	_road_net.name = "BC6ReviewStreet"
	add_child(_road_net)
	var start := _road_net.add_node(Vector3(-200.0, 0.0, 60.0))
	var end := _road_net.add_node(Vector3(160.0, 0.0, 60.0))
	_profile_library = RoadProfileLibrary.new(false)
	var profile := _profile_library.get_profile(&"street")
	if profile == null:
		_check(false, "street profile exists")
		return
	_road_net.add_segment(start.id, end.id, profile)
	RoadService.set_network(_road_net)


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z),
		Vector2(x + width, z + depth), Vector2(x, z + depth),
	])


func _pool(pins: Array) -> DistrictBuildingPool:
	var pool := DistrictBuildingPool.new()
	pool.set_seed(SEED)
	for raw in pins:
		var pin: Array = raw
		var result := pool.add_entry(
			StringName(str(pin[0])),
			StringName(str(pin[1])) if pin.size() > 1 else &"",
			StringName(str(pin[2])) if pin.size() > 2 else &""
		)
		_check(bool(result.get("ok", false)), "pool pin %s" % str(pin))
	return pool


func _make_runner(facade: GrowthFacade) -> DistrictBuildingGrowth:
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	ServiceLocator.register(DistrictBuildingGrowth.LIBRARY_KEY, LibraryAdapter.new())
	ServiceLocator.register(DistrictBuildingGrowth.PLACEMENT_KEY, facade)
	var runner := DistrictBuildingGrowth.new()
	add_child(runner)
	runner.setup(_parcels)
	return runner


func _dispose_runner(runner: DistrictBuildingGrowth) -> void:
	if runner == null or not is_instance_valid(runner):
		return
	runner.teardown()
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	var parent := runner.get_parent()
	if parent != null:
		parent.remove_child(runner)
	runner.free()


func _place_protected(lot_id: StringName) -> StringName:
	var resolved := BlueprintLibrary.resolve_template(
		STOREFRONT_TEMPLATE, &"var_store_render", &"cw_store_brick"
	)
	var blueprint: BuildingBlueprint = resolved.get("blueprint", null)
	if blueprint == null:
		return &""
	var request := {
		"kind": LiveLotQuote.KIND_NEW,
		"blueprint": blueprint,
		"parcel_id": lot_id,
		"anchor": _parcels.get_parcel(lot_id).get_centroid(),
		"rotation": 0.0,
		"snap": false,
		"registry": _registry,
		"parcels": _parcels,
		"terrain": _terrain,
		"road_service": RoadService,
	}
	var command := ApplyLotEditCommand.prepare(request)
	if not CommandStack.commit(command):
		return &""
	return command.get_building_id()


func _step_for(summary: Dictionary, parcel_id: StringName) -> Dictionary:
	for raw in summary.get("steps", []) as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("parcel_id", ""))) == parcel_id:
			return raw as Dictionary
	return {}


func _result_for(summary: Dictionary, parcel_id: StringName) -> Dictionary:
	for raw in summary.get("results", []) as Array:
		if raw is Dictionary and StringName(str((raw as Dictionary).get("parcel_id", ""))) == parcel_id:
			return raw as Dictionary
	return {}


func _variant_identity(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null:
		return {"ok": false, "variant_id": &"", "colorway_id": &""}
	var resolved := TemplateLibrary.resolve_blueprint(blueprint)
	return {
		"ok": bool(resolved.get("ok", false)),
		"variant_id": StringName(str(resolved.get("variant_id", ""))),
		"colorway_id": StringName(str(resolved.get("colorway_id", ""))),
	}


func _authoring_selected(blueprint: BuildingBlueprint) -> Dictionary:
	if blueprint == null or not (blueprint.authoring is Dictionary):
		return {}
	var authoring: Dictionary = blueprint.authoring
	var template_value: Variant = authoring.get("template", {})
	if not (template_value is Dictionary):
		return {}
	var selected_value: Variant = (template_value as Dictionary).get("selected", {})
	return selected_value if selected_value is Dictionary else {}


# --- geometry helpers -------------------------------------------------------

func _rotate_point_policy(point: Vector2, degrees: float) -> Vector2:
	var radians := deg_to_rad(degrees)
	var cos_value := cos(radians)
	var sin_value := sin(radians)
	return Vector2(
		point.x * cos_value - point.y * sin_value,
		point.x * sin_value + point.y * cos_value
	)


func _expected_shell(blueprint: BuildingBlueprint, anchor: Vector2, rotation_deg: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var c_env := ZoneGeom.centroid(body)
	for point in body:
		out.append(_rotate_point_policy(point - c_env, rotation_deg) + anchor)
	return out


func _same_polygon(a: PackedVector2Array, b: PackedVector2Array, tolerance: float) -> bool:
	if a.size() != b.size():
		return false
	for index in a.size():
		if a[index].distance_to(b[index]) > tolerance:
			return false
	return true


func _all_inside(points: PackedVector2Array, outer: PackedVector2Array) -> bool:
	for point in points:
		if not Geom2D.point_in_polygon(point, outer):
			return false
	return true


func _body_outside_count(blueprint: BuildingBlueprint, xform: Transform3D, shell: PackedVector2Array) -> int:
	var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var c_floor := blueprint.footprint_centroid()
	var count := 0
	for point in body:
		var rotated := xform.basis * Vector3(point.x - c_floor.x, 0.0, point.y - c_floor.y)
		var world := Vector2(xform.origin.x + rotated.x, xform.origin.z + rotated.z)
		if not _point_in_polygon_tolerant(world, shell, 0.01):
			count += 1
	return count


func _point_in_polygon_tolerant(point: Vector2, polygon: PackedVector2Array, tolerance: float) -> bool:
	if Geom2D.point_in_polygon(point, polygon):
		return true
	var best := INF
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		best = minf(best, point.distance_to(closest))
	return best <= tolerance


func _world_site_polygons(instance: BuildingInstance) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if instance == null or instance.blueprint == null:
		return out
	var blueprint := instance.blueprint
	var c_floor := blueprint.footprint_centroid()
	for site in DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(blueprint):
		var world := PackedVector2Array()
		for point in site:
			var rotated := instance.transform.basis * Vector3(point.x - c_floor.x, 0.0, point.y - c_floor.y)
			world.append(Vector2(instance.transform.origin.x + rotated.x, instance.transform.origin.z + rotated.z))
		out.append(world)
	return out


func _any_point_inside(points: PackedVector2Array, polygon: PackedVector2Array) -> bool:
	for point in points:
		if Geom2D.point_in_polygon(point, polygon):
			return true
	return false


# --- 1. main growth cycle ---------------------------------------------------

func _section_main_growth() -> void:
	print("--- 1. seeded district: protected, mixed-use, tight driveway ---")
	_new_city([
		[String(PROTECTED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(-130.0, 10.0, 40.0, 40.0)],
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
		[String(TIGHT_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(100.0, 0.0, 40.0, 34.0)],
	], true)
	_check(_road_net != null and RoadService.query_edges_in_rect(DISTRICT_BOUNDS).size() > 0,
		"the seeded district has a road snapshot")
	var protected_id := _place_protected(PROTECTED_LOT)
	_check(protected_id != &"", "the protected lot starts occupied")
	var protected_building := _registry.get_instance(protected_id)
	_check(protected_building != null and protected_building.parcel_id == PROTECTED_LOT,
		"the protected building carries its lot")
	_check(_parcels.get_parcel(PROTECTED_LOT).is_locked(), "the manual lot is protected")

	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var selector := BlueprintLibrary.template_row(TOWER_TEMPLATE)
	var selected: Dictionary = selector.get("selected", {})
	_eq(StringName(str(selected.get("variant_id", ""))), &"var_tower_curtain",
		"the real tower template selects var_tower_curtain")
	_eq(StringName(str(selected.get("colorway_id", ""))), &"cw_tower_slate",
		"the real tower template selects cw_tower_slate")

	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()
	var redo_before := CommandStack.get_redo_count()
	_reset_toasts()
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)

	_eq(str(summary.get("status", "")), "planned", "the cycle plans the mixed-use lot")
	_eq(int(summary.get("planned", 0)), 1, "one request is composed")
	_eq(int(summary.get("placed", 0)), 1, "one building is placed")
	_eq(int(summary.get("failed", 0)), 0, "no request fails")
	_eq(int(summary.get("pool_size", 0)), 1, "the summary reports the real pool size")
	_eq(int(summary.get("seed", 0)), SEED, "the summary reports the district seed")
	_eq(str(_step_for(summary, PROTECTED_LOT).get("reason", "")), "protected",
		"the occupied protected lot is skipped as protected")
	_eq(str(_step_for(summary, TIGHT_LOT).get("reason", "")), "hardscape_fit",
		"the tight lot is refused because the real driveway does not fit")
	_eq(int(_parcels.get_parcel(TIGHT_LOT).get_building_ids().size()), 0,
		"the tight lot stays vacant")
	_eq(StringName(str(_parcels.get_parcel(PROTECTED_LOT).get_building_ids()[0])), protected_id,
		"the protected lot keeps its original building")
	_eq(EconomyManager.get_balance_cents(), balance_before, "growth spends zero treasury cents")
	_eq(CommandStack.get_undo_count(), undo_before, "growth pushes zero undo entries")
	_eq(CommandStack.get_redo_count(), redo_before, "growth changes no redo entry")
	_eq(_toasts.size(), 0, "growth emits no toast")

	var requests: Array = summary.get("requests", [])
	_check(requests.size() == 1, "the summary carries one request")
	if requests.size() != 1:
		runner.teardown()
		_dispose_runner(runner)
		return
	var request: Dictionary = requests[0]
	var placed_result := _result_for(summary, MIXED_LOT)
	var placed_id := StringName(str(placed_result.get("building_id", "")))
	var instance := _registry.get_instance(placed_id)
	_check(instance != null, "the placed building exists in the registry")
	_eq(StringName(str(request.get("parcel_id", ""))), MIXED_LOT, "the request targets the mixed-use lot")
	_eq(StringName(str(request.get("template_id", ""))), TOWER_TEMPLATE, "the request names the real template")
	_eq(StringName(str(request.get("variant_id", ""))), &"var_tower_curtain",
		"the request uses the exact selected variant")
	_eq(StringName(str(request.get("colorway_id", ""))), &"cw_tower_slate",
		"the request uses the exact selected colorway")
	_eq(str(request.get("design_key", "")), "tmpl_highstreet_tower:var_tower_curtain:cw_tower_slate",
		"the design key is exact")
	var request_blueprint: BuildingBlueprint = request.get("blueprint", null)
	_check(request_blueprint != null, "the request carries the real blueprint")
	if request_blueprint != null:
		_eq(StringName(str(request_blueprint.id)), TOWER_BLUEPRINT, "the blueprint is the shipped tower")
		var authoring_selected := _authoring_selected(request_blueprint)
		_eq(StringName(str(authoring_selected.get("variant_id", ""))), &"var_tower_curtain",
			"the blueprint authoring records the selected variant")
		_eq(StringName(str(authoring_selected.get("colorway_id", ""))), &"cw_tower_slate",
			"the blueprint authoring records the selected colorway")

	var lot_polygon := _parcels.get_parcel(MIXED_LOT).get_polygon()
	var shell := PackedVector2Array()
	var shells: Variant = request.get("shell_polygons", [])
	if shells is Array and not (shells as Array).is_empty() and (shells as Array)[0] is PackedVector2Array:
		shell = (shells as Array)[0] as PackedVector2Array
	_check(shell.size() >= 3, "the request carries a world shell outline")
	var expected_shell := _expected_shell(
		request_blueprint, request.get("anchor", Vector2.ZERO), float(request.get("rotation_deg", 0.0))
	)
	_check(_same_polygon(shell, expected_shell, 0.001),
		"the request outline is the policy's body envelope at the request anchor/rotation")
	_check(_all_inside(shell, lot_polygon), "the request shell lies inside the lot")
	_check(absf(absf(ZoneGeom.area(shell)) - float(request.get("footprint_area_m2", 0.0))) < 0.01,
		"the request footprint area matches the shell")
	var sites: Variant = request.get("site_polygons", [])
	var sites_inside := true
	var site_points := PackedVector2Array()
	if sites is Array:
		for raw in sites as Array:
			if raw is PackedVector2Array:
				var piece: PackedVector2Array = raw
				site_points.append_array(piece)
				if not _all_inside(piece, lot_polygon):
					sites_inside = false
	_check(sites_inside and not site_points.is_empty(), "the request site outline lies inside the lot")

	# The request is self-consistent. Now measure the documented facade convention.
	if instance != null and request_blueprint != null:
		var outside := _body_outside_count(request_blueprint, instance.transform, shell)
		_note("naive facade: %d/%d body-envelope points fall outside the request shell" % [
			outside, DistrictBuildingGrowthPolicy.body_envelope(request_blueprint).size(),
		])
		_check(outside == 0,
			"the documented facade convention keeps the placed body inside the request outline")
		_eq(instance.parcel_id, MIXED_LOT, "the growth placement is associated with the lot")
		_check(not _parcels.get_parcel(MIXED_LOT).is_locked(), "automatic growth does not protect the lot")
		_check(_parcels.get_parcel(MIXED_LOT).get_protected_building_ids().is_empty(),
			"automatic growth adds no protected id")

	# Determinism: an equivalent district, same seed and pool, same request order.
	var first_keys := _request_keys(summary)
	var first_steps := _step_keys(summary)
	_eq(int(CommandStack.get_undo_count()), undo_before, "the run pushes no command")
	_check_teardown(runner, facade)
	var grew_ok := _deterministic_repeat(first_keys, first_steps)
	_check(grew_ok, "two equivalent districts plan identical requests in identical order")
	_dispose_runner(runner)

	# Corrected facade proves the seam is fixable without a Wave 6 change.
	var corrected_outside := _corrected_outside()
	_eq(corrected_outside, 0, "the corrected facade keeps every body-envelope point inside the request outline")

	# The written seam lists registry.add + assign_building but not instance.parcel_id.
	var literal := _contract_literal_link()
	_eq(int(literal.get("placed", 0)), 1, "the contract-literal facade still places a building")
	_check(bool(literal.get("lot_has", false)), "the contract-literal facade occupies the lot")
	_eq(StringName(str(literal.get("parcel_id", &""))), &"",
		"a facade that follows the written steps leaves BuildingInstance.parcel_id empty")
	_cleanup_city()


func _clock_connections_to(target: Object) -> int:
	var count := 0
	for connection in EventBus.hour_changed.get_connections():
		var callable: Callable = connection["callable"]
		if callable.get_object() == target:
			count += 1
	return count


func _check_teardown(runner: DistrictBuildingGrowth, facade: GrowthFacade) -> void:
	_eq(_clock_connections_to(runner), 1, "the growth runner listens to the clock")
	runner.teardown()
	_eq(_clock_connections_to(runner), 0, "teardown disconnects the clock")
	var calls_before := facade.calls.size()
	EventBus.hour_changed.emit(6, 2, 1, 1)
	_eq(facade.calls.size(), calls_before, "no growth call runs after teardown")
	var summary := runner.run_cycle(true)
	_eq(str(summary.get("status", "")), "idle", "a torn-down runner is idle")
	_eq(str(summary.get("reason", "")), "no_district", "the torn-down reason is no_district")
	_check(not runner.is_ready(), "teardown clears readiness")


func _request_keys(summary: Dictionary) -> Array:
	var out: Array = []
	for raw in summary.get("requests", []) as Array:
		if raw is Dictionary:
			var row: Dictionary = raw
			out.append({
				"parcel_id": StringName(str(row.get("parcel_id", ""))),
				"signature": str(row.get("signature", "")),
				"design_key": str(row.get("design_key", "")),
				"variant_id": StringName(str(row.get("variant_id", ""))),
				"colorway_id": StringName(str(row.get("colorway_id", ""))),
				"rotation_deg": snappedf(float(row.get("rotation_deg", 0.0)), 0.001),
				"anchor": row.get("anchor", Vector2.ZERO),
				"footprint_area_m2": snappedf(float(row.get("footprint_area_m2", 0.0)), 0.01),
			})
	return out


func _step_keys(summary: Dictionary) -> Array:
	var out: Array = []
	for raw in summary.get("steps", []) as Array:
		if raw is Dictionary:
			var row: Dictionary = raw
			out.append({
				"parcel_id": StringName(str(row.get("parcel_id", ""))),
				"reason": StringName(str(row.get("reason", ""))),
				"design_key": str(row.get("design_key", "")),
			})
	return out


func _deterministic_repeat(first_keys: Array, first_steps: Array) -> bool:
	_new_city([
		[String(PROTECTED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(-130.0, 10.0, 40.0, 40.0)],
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
		[String(TIGHT_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(100.0, 0.0, 40.0, 34.0)],
	], true)
	_place_protected(PROTECTED_LOT)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	var same := _request_keys(summary) == first_keys and _step_keys(summary) == first_steps
	var same_calls := _request_keys({"requests": facade.calls}) == first_keys
	runner.teardown()
	_dispose_runner(runner)
	return same and same_calls


func _contract_literal_link() -> Dictionary:
	_new_city([
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	facade.link_instance = false
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	var out := {"placed": int(summary.get("placed", 0))}
	var result := _result_for(summary, MIXED_LOT)
	var instance := _registry.get_instance(StringName(str(result.get("building_id", ""))))
	if instance != null:
		out["parcel_id"] = instance.parcel_id
		out["lot_has"] = _parcels.get_parcel(MIXED_LOT).get_building_ids().has(instance.id)
	runner.teardown()
	_dispose_runner(runner)
	return out


func _corrected_outside() -> int:
	_new_city([
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"corrected"
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	var out := -1
	var requests: Array = summary.get("requests", [])
	if requests.size() == 1:
		var request: Dictionary = requests[0]
		var result := _result_for(summary, MIXED_LOT)
		var instance := _registry.get_instance(StringName(str(result.get("building_id", ""))))
		var blueprint: BuildingBlueprint = request.get("blueprint", null)
		var shells: Variant = request.get("shell_polygons", [])
		if instance != null and blueprint != null and shells is Array and not (shells as Array).is_empty():
			out = _body_outside_count(blueprint, instance.transform, (shells as Array)[0] as PackedVector2Array)
	runner.teardown()
	_dispose_runner(runner)
	return out


# --- 2. stale lot -----------------------------------------------------------

func _section_stale_lot() -> void:
	print("--- 2. stale lot inside a cycle ---")
	_new_city([
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
		[String(TIGHT_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(60.0, 0.0, 50.0, 50.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	facade.touch_other_lot = true
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	_eq(int(summary.get("placed", 0)), 1, "the first vacant lot is placed")
	_eq(int(summary.get("skipped", 0)), 1, "the lot touched during the cycle is skipped")
	_eq(facade.calls.size(), 1, "the facade is not called for the stale lot")
	var stale_result := {}
	for raw in summary.get("results", []) as Array:
		if raw is Dictionary and bool((raw as Dictionary).get("skipped", false)):
			stale_result = raw as Dictionary
	_eq(StringName(str(stale_result.get("reason_code", ""))), &"stale_target",
		"the skip names the stale target")
	var stale_lot := _parcels.get_parcel(StringName(str(stale_result.get("parcel_id", ""))))
	_check(stale_lot != null and stale_lot.get_building_ids().is_empty(), "the stale lot stays vacant")
	runner.teardown()
	_dispose_runner(runner)
	_cleanup_city()


# --- 3. stale road ----------------------------------------------------------

func _section_stale_road() -> void:
	print("--- 3. stale road between plan and execution ---")
	_new_city([
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	facade.drop_roads_on_first_call = true
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	_eq(int(summary.get("placed", 0)), 1,
		"the documented facade places even though the road moved after the plan")
	_check(not RoadService.is_ready(), "the road network is gone after the placement")
	_note("stale road: the Wave 6 runner does not re-read roads; only a facade that re-checks access can refuse")
	runner.teardown()
	_dispose_runner(runner)

	_new_city([
		[String(MIXED_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 0.0, 50.0, 50.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", "cw_tower_slate"]]))
	var strict := GrowthFacade.new()
	strict.manager = _parcels
	strict.registry = _registry
	strict.mode = &"naive"
	strict.recheck_roads = true
	strict.drop_roads_on_first_call = true
	var strict_runner := _make_runner(strict)
	var strict_summary := strict_runner.run_cycle(true)
	_eq(int(strict_summary.get("placed", 0)), 0, "a strict facade refuses the stale road")
	_eq(int(strict_summary.get("failed", 0)), 1, "the refusal is a failed candidate")
	_eq(StringName(str(_result_for(strict_summary, MIXED_LOT).get("reason_code", ""))), &"road_stale",
		"the refusal names the road")
	_eq(_parcels.get_parcel(MIXED_LOT).get_building_ids().size(), 0, "the lot stays vacant")
	strict_runner.teardown()
	_dispose_runner(strict_runner)
	_cleanup_city()


# --- 4. orientation fixture -------------------------------------------------

func _section_orientation() -> void:
	print("--- 4. exact orientation on a real rotated placement ---")
	_new_city([
		["lot_review_orientation", int(ZoneParcel.Zone.RESIDENTIAL), _rect(0.0, 100.0, 24.0, 16.0)],
	], false)
	_parcels.set_building_pool(_pool([[String(TERRACE_TEMPLATE), "", "cw_terrace_cream"]]))
	var facade := GrowthFacade.new()
	facade.manager = _parcels
	facade.registry = _registry
	facade.mode = &"naive"
	var runner := _make_runner(facade)
	var summary := runner.run_cycle(true)
	_eq(int(summary.get("placed", 0)), 1, "the terrace places on the 24 x 16 lot")
	var requests: Array = summary.get("requests", [])
	if requests.size() != 1:
		runner.teardown()
		_dispose_runner(runner)
		return
	var request: Dictionary = requests[0]
	_eq(float(request.get("rotation_deg", 0.0)), 90.0, "the request carries a 90 degree rotation")
	var blueprint: BuildingBlueprint = request.get("blueprint", null)
	var shells: Variant = request.get("shell_polygons", [])
	var shell: PackedVector2Array = (shells as Array)[0] if shells is Array and not (shells as Array).is_empty() else PackedVector2Array()
	var expected := _expected_shell(blueprint, request.get("anchor", Vector2.ZERO), float(request.get("rotation_deg", 0.0)))
	_check(_same_polygon(shell, expected, 0.001), "the rotated request outline matches the policy convention")
	var result := _result_for(summary, &"lot_review_orientation")
	var instance := _registry.get_instance(StringName(str(result.get("building_id", ""))))
	if instance != null and blueprint != null:
		var outside := _body_outside_count(blueprint, instance.transform, shell)
		_note("rotated naive facade: %d body-envelope points outside the request shell" % outside)
		_check(outside == 0, "the documented 90 degree convention matches the request outline")
	runner.teardown()
	_dispose_runner(runner)

	_new_city([
		["lot_review_orientation", int(ZoneParcel.Zone.RESIDENTIAL), _rect(0.0, 100.0, 24.0, 16.0)],
	], false)
	_parcels.set_building_pool(_pool([[String(TERRACE_TEMPLATE), "", "cw_terrace_cream"]]))
	var corrected := GrowthFacade.new()
	corrected.manager = _parcels
	corrected.registry = _registry
	corrected.mode = &"corrected"
	var corrected_runner := _make_runner(corrected)
	var corrected_summary := corrected_runner.run_cycle(true)
	var corrected_out := -1
	var corrected_requests: Array = corrected_summary.get("requests", [])
	if corrected_requests.size() == 1:
		var corrected_request: Dictionary = corrected_requests[0]
		var corrected_result := _result_for(corrected_summary, &"lot_review_orientation")
		var corrected_instance := _registry.get_instance(StringName(str(corrected_result.get("building_id", ""))))
		var corrected_shells: Variant = corrected_request.get("shell_polygons", [])
		if corrected_instance != null and corrected_shells is Array and not (corrected_shells as Array).is_empty():
			corrected_out = _body_outside_count(
				corrected_request.get("blueprint", null), corrected_instance.transform,
				(corrected_shells as Array)[0] as PackedVector2Array
			)
	_eq(corrected_out, 0, "the corrected 90 degree placement stays inside the request outline")
	corrected_runner.teardown()
	_dispose_runner(corrected_runner)
	_cleanup_city()


# --- 5. live observer -------------------------------------------------------

func _section_live_observer() -> void:
	print("--- 5. live lot observer ---")
	_new_city([
		[String(TIGHT_UI_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(120.0, 20.0, 24.0, 24.0)],
	], true)
	_parcels.set_building_pool(_pool([[String(STOREFRONT_TEMPLATE), "var_store_render", "cw_store_brick"]]))
	var growth_plan := DistrictBuildingGrowthPolicy.plan(
		_parcels.get_building_pool(), _parcels.get_parcels(),
		{"seed": SEED, "library": LibraryAdapter.new(), "resolver": LibraryAdapter.new()}
	)
	_eq(String(_step_for(growth_plan, TIGHT_UI_LOT).get("reason", "")), "hardscape_fit",
		"growth refuses the same storefront on the same 24 x 24 lot")
	var context := StudioLotContext.open(
		_registry, _parcels, _terrain, _parcels.get_parcel(TIGHT_UI_LOT), RoadService
	)
	_check(context != null, "the live lot session opens with road access")
	if context == null:
		return
	_check(context.session.open_template(STOREFRONT_TEMPLATE), "the real storefront template opens")
	_check(context.session.select_variant(&"var_store_render"), "the exact storefront variant is selected")
	_check(context.session.select_colorway(&"cw_store_brick"), "the exact storefront colorway is selected")
	_check(context.can_apply(), "the live quote can apply before the external change")
	var before_revision := int(context.quote.get("revision", 0))
	var before_can := context.can_apply()
	_parcels.touch(TIGHT_UI_LOT)
	_eq(int(context.quote.get("revision", 0)), before_revision,
		"the stored quote revision does not follow an external lot change")
	_check(context.can_apply() == before_can,
		"the stored quote still reports can_apply after the lot changed")
	_eq(bool(context.quote.get("stale", false)), false,
		"the stored quote does not know it is stale")
	_note("live observer: the UI shows a stale can_apply until the player presses Apply")
	var balance := EconomyManager.get_balance_cents()
	var undo := CommandStack.get_undo_count()
	_check(not context.apply_lot({"quote_revision": before_revision}),
		"Apply refuses the stale quote and asks for a review")
	_check(_toast_contains("apply again") or _toast_contains("Review"),
		"the refusal explains the stale quote")
	_eq(_registry.get_count(), 0, "the refused apply builds nothing")
	_eq(EconomyManager.get_balance_cents(), balance, "the refused apply spends nothing")
	_eq(CommandStack.get_undo_count(), undo, "the refused apply pushes no undo")
	_check(context.can_apply(), "the refused apply restages a fresh applicable quote")
	context.close()
	_cleanup_city()


## The ordinary UI in a district with more than one lot: the gate compares the
## expected LOT revision with the manager-wide revision.
func _section_multi_lot_quote() -> void:
	print("--- 6. one live quote in a two-lot district ---")
	_new_city([
		["lot_review_a", int(ZoneParcel.Zone.COMMERCIAL), _rect(0.0, 20.0, 24.0, 24.0)],
		["lot_review_b", int(ZoneParcel.Zone.COMMERCIAL), _rect(40.0, 20.0, 24.0, 24.0)],
	], true)
	var context := StudioLotContext.open(
		_registry, _parcels, _terrain, _parcels.get_parcel(&"lot_review_a"), RoadService
	)
	if context == null:
		_check(false, "the two-lot session opens")
		_cleanup_city()
		return
	context.session.open_template(STOREFRONT_TEMPLATE)
	context.session.select_variant(&"var_store_render")
	context.session.select_colorway(&"cw_store_brick")
	var lot_revision := _parcels.get_parcel_revision(&"lot_review_a")
	var manager_revision := int(_parcels.get_revision())
	_note("two-lot quote: lot_rev=%d manager_rev=%d stale=%s can_apply=%s reason=%s" % [
		lot_revision, manager_revision, str(context.quote.get("stale", false)),
		str(context.can_apply()), str(context.quote.get("reason", "")),
	])
	_check(bool(context.quote.get("ok", false)), "the two-lot quote is legal")
	_check(context.can_apply(), "a legal live quote can apply when another lot exists")
	context.close()
	_cleanup_city()


func _toast_contains(text: String) -> bool:
	for message in _toasts:
		if message.contains(text):
			return true
	return false


# --- 6. UI save/load and G1 ------------------------------------------------

func _section_ui_save_load_and_g1() -> void:
	print("--- 6. ordinary UI save/load on a just-placed record ---")
	_new_city([
		[String(TIGHT_UI_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(120.0, 20.0, 24.0, 24.0)],
	], true)
	_reset_toasts()
	var context := StudioLotContext.open(
		_registry, _parcels, _terrain, _parcels.get_parcel(TIGHT_UI_LOT), RoadService
	)
	_check(context != null, "the tight UI lot opens in the ordinary live session")
	if context == null:
		return
	_check(context.session.open_template(STOREFRONT_TEMPLATE), "the storefront opens for the UI placement")
	_check(context.session.select_variant(&"var_store_render"), "the UI picks the exact variant")
	_check(context.session.select_colorway(&"cw_store_brick"), "the UI picks the exact colorway")
	var quote := context.quote.duplicate(true)
	_check(bool(quote.get("ok", false)), "the ordinary UI quote is legal")
	_check(bool(quote.get("can_apply", false)), "the ordinary UI quote can apply")
	_eq((quote.get("issues", []) as Array).size(), 0,
		"the ordinary UI quote does not flag the authored driveway")
	_check(int(quote.get("charge_cents", 0)) > 0, "the ordinary UI quote charges a shell price")
	_check(context.apply_lot({}),
		"the ordinary UI applies the just-placed record")
	var building_id := context.building_id
	var live := _registry.get_instance(building_id)
	_check(live != null, "the UI-placed building is registered")
	if live == null:
		_note("UI apply did not produce a building; remaining UI/G1 checks need it")
		context.close()
		_cleanup_city()
		return
	_eq(live.parcel_id, TIGHT_UI_LOT, "the UI-placed building is linked to its lot")
	_check(_parcels.get_parcel(TIGHT_UI_LOT).get_protected_building_ids().has(building_id),
		"the manual UI placement is protected")
	var lot_polygon := _parcels.get_parcel(TIGHT_UI_LOT).get_polygon()
	var site_outside := false
	for site in _world_site_polygons(live):
		for point in site:
			if not Geom2D.point_in_polygon(point, lot_polygon):
				site_outside = true
	_check(site_outside,
		"the ordinary UI accepts a real authored driveway that lies outside the 24 x 24 lot")
	_note("growth refuses this same storefront as hardscape_fit; the ordinary UI places it")

	var live_identity := _variant_identity(live.blueprint)
	_note("UI shell authoring: template_keys=%s selected=%s" % [
		str(((live.blueprint.authoring.get("template", {}) as Dictionary).keys())),
		str(_authoring_selected(live.blueprint)),
	])
	_note("UI shell identity: ok=%s variant=%s colorway=%s" % [
		str(live_identity.get("ok", false)), str(live_identity.get("variant_id", &"")),
		str(live_identity.get("colorway_id", &"")),
	])
	var saved_record := {
		"id": String(live.id),
		"blueprint_id": String(live.blueprint_id),
		"signature": live.blueprint.get_signature(),
		"transform": live.transform,
		"parcel_id": String(live.parcel_id),
		"revision": live.revision,
		"selected": _authoring_selected(live.blueprint).duplicate(true),
	}
	var slot := StringName("bc6_review_%d" % OS.get_process_id())
	_eq(SaveService.save_slot(slot), OK, "the just-placed UI record saves")
	_registry.remove(building_id)
	_parcels.release_building(TIGHT_UI_LOT, building_id)
	_eq(_registry.get_count(), 0, "the city is empty before the load")
	_eq(_parcels.get_parcel(TIGHT_UI_LOT).get_building_ids().size(), 0, "the lot is vacant before the load")
	_eq(SaveService.load_slot(slot), OK, "the saved city loads")
	var restored := _registry.get_instance(StringName(str(saved_record["id"])))
	_check(restored != null, "the just-placed record is restored after load")
	if restored == null:
		context.close()
		_cleanup_city()
		return
	_eq(String(restored.blueprint_id), str(saved_record["blueprint_id"]), "the blueprint id survives save/load")
	_eq(restored.blueprint.get_signature(), int(saved_record["signature"]), "the shell signature survives save/load")
	_eq(restored.parcel_id, StringName(str(saved_record["parcel_id"])), "the lot association survives save/load")
	_check(restored.transform.is_equal_approx(saved_record["transform"] as Transform3D),
		"the placement transform survives save/load")
	_eq(restored.revision, int(saved_record["revision"]), "the building revision survives save/load")
	var restored_identity := _variant_identity(restored.blueprint)
	_note("restored shell identity: ok=%s variant=%s colorway=%s" % [
		str(restored_identity.get("ok", false)), str(restored_identity.get("variant_id", &"")),
		str(restored_identity.get("colorway_id", &"")),
	])
	if bool(live_identity.get("ok", false)):
		_check(bool(restored_identity.get("ok", false)), "the restored UI shell resolves its design")
		_eq(restored_identity.get("variant_id", &""), live_identity.get("variant_id", &""),
			"the selected UI variant survives save/load")
		_eq(restored_identity.get("colorway_id", &""), live_identity.get("colorway_id", &""),
			"the selected UI colorway survives save/load")
	else:
		_note("the live UI shell carries no template record; its design is pinned by the shell signature")
	_check(_parcels.get_parcel(TIGHT_UI_LOT).get_protected_building_ids().has(restored.id),
		"the protected association survives save/load")
	var restored_lot := _parcels.get_parcel(TIGHT_UI_LOT).get_polygon()
	var restored_site_outside := false
	for site in _world_site_polygons(restored):
		for point in site:
			if not Geom2D.point_in_polygon(point, restored_lot):
				restored_site_outside = true
	_check(restored_site_outside, "the out-of-lot authored driveway also survives save/load")

	context.close()
	_cleanup_city()
	_section_g1_fault()


## BC6.4-G1 needs one lot so the manager revision and the lot revision agree;
## after a multi-lot save/load the two counters legitimately differ, and the
## gate compares the expected lot revision with the manager revision.
func _section_g1_fault() -> void:
	print("--- 7. BC6.4-G1 rollback revision and original-revision retry ---")
	_new_city([
		[String(TIGHT_UI_LOT), int(ZoneParcel.Zone.COMMERCIAL), _rect(120.0, 20.0, 24.0, 24.0)],
	], true)
	_reset_toasts()
	var context := StudioLotContext.open(
		_registry, _parcels, _terrain, _parcels.get_parcel(TIGHT_UI_LOT), RoadService
	)
	if context == null:
		_check(false, "the G1 single-lot session opens")
		_cleanup_city()
		return
	if not context.session.open_template(STOREFRONT_TEMPLATE):
		_check(false, "the G1 storefront opens")
		context.close()
		_cleanup_city()
		return
	context.session.select_variant(&"var_store_render")
	context.session.select_colorway(&"cw_store_brick")
	_check(context.apply_lot({}), "the G1 baseline shell applies")
	var instance := _registry.get_instance(context.building_id)
	if instance == null:
		_check(false, "the G1 baseline shell exists")
		context.close()
		_cleanup_city()
		return
	var lot_revision := _parcels.get_parcel_revision(TIGHT_UI_LOT)
	var manager_revision := int(_parcels.get_revision())
	_note("G1 single-lot revisions: lot=%d manager=%d" % [lot_revision, manager_revision])
	_eq(manager_revision, lot_revision, "the single-lot manager revision matches the lot revision")
	var revision_before := instance.revision
	var registry_revision_before := int(_registry.save_state().get("revision", 0))
	var signature_before := instance.blueprint.get_signature()
	var transform_before := instance.transform
	var original_roof := int(instance.blueprint.roof_type)
	var changed_roof := int(BuildingBlueprint.RoofType.GABLE)
	if original_roof == changed_roof:
		changed_roof = int(BuildingBlueprint.RoofType.HIP)
	var changed := instance.blueprint.duplicate_blueprint()
	changed.roof_type = changed_roof as BuildingBlueprint.RoofType
	changed.id = instance.blueprint.id
	_note("G1 signatures: old=%d new=%d roof=%d->%d" % [
		instance.blueprint.get_signature(), changed.get_signature(), original_roof, changed_roof,
	])
	var revision_request := {
		"kind": LiveLotQuote.KIND_REVISION,
		"blueprint": changed,
		"building_id": instance.id,
		"parcel_id": TIGHT_UI_LOT,
		"expected_building_revision": revision_before,
		"expected_parcel_revision": lot_revision,
		"snap": false,
		"registry": _registry,
		"parcels": _parcels,
		"terrain": _terrain,
		"road_service": RoadService,
	}
	var faulted := ApplyLotEditCommand.prepare(revision_request)
	_note("G1 prepare: can_apply=%s noop=%s charge=%d reason=%s" % [
		str(faulted.get_quote().get("can_apply", false)), str(faulted.get_quote().get("is_noop", false)),
		int(faulted.get_quote().get("charge_cents", 0)), str(faulted.get_quote().get("reason", "")),
	])
	_check(bool(faulted.get_quote().get("can_apply", false)),
		"the revision is legal before the injected parcel failure: %s" % str(faulted.get_quote().get("reason", "")))
	faulted.fault_injection = ApplyLotEditCommand.FAULT_PARCEL
	var balance_before_fault := EconomyManager.get_balance_cents()
	var undo_before_fault := CommandStack.get_undo_count()
	_reset_toasts()
	var faulted_ok := CommandStack.commit(faulted)
	_note("G1 faulted commit=%s toasts=%s" % [str(faulted_ok), str(_toasts)])
	_check(not faulted_ok, "the injected parcel failure refuses the revision")
	var revision_after := _registry.get_instance(instance.id).revision
	var registry_revision_after := int(_registry.save_state().get("revision", 0))
	_note("G1 deltas: building revision +%d, registry revision +%d" % [
		revision_after - revision_before, registry_revision_after - registry_revision_before,
	])
	_check(revision_after > revision_before, "the rollback still raises the building revision (BC6.4-G1)")
	_check(registry_revision_after > registry_revision_before,
		"the rollback still raises the registry revision (BC6.4-G1)")
	_eq(EconomyManager.get_balance_cents(), balance_before_fault, "the failed revision refunds the charge")
	_eq(CommandStack.get_undo_count(), undo_before_fault, "the failed revision pushes no undo")
	var after_fault := _registry.get_instance(instance.id)
	_eq(after_fault.blueprint.get_signature(), signature_before, "the failed revision restores the shell content")
	_check(after_fault.transform.is_equal_approx(transform_before), "the failed revision restores the transform")
	_eq(after_fault.parcel_id, TIGHT_UI_LOT, "the failed revision restores the lot association")

	var original_retry := ApplyLotEditCommand.prepare(revision_request.duplicate(true))
	_check(bool(original_retry.get_quote().get("stale", false)),
		"a retry with the original expected revision is stale after the rollback")
	_check(not bool(original_retry.get_quote().get("can_apply", false)),
		"the original-revision retry cannot apply")
	_reset_toasts()
	var original_ok := CommandStack.commit(original_retry)
	_note("G1 original retry commit=%s toasts=%s" % [str(original_ok), str(_toasts)])
	_check(not original_ok, "the original-revision retry is refused")
	_check(_toast_contains("Review") or _toast_contains("apply again"),
		"the stale retry asks the player to review the quote")

	var refreshed_request := revision_request.duplicate(true)
	var current := _registry.get_instance(instance.id)
	refreshed_request["expected_building_revision"] = current.revision
	refreshed_request["expected_parcel_revision"] = _parcels.get_parcel_revision(TIGHT_UI_LOT)
	var refreshed_retry := ApplyLotEditCommand.prepare(refreshed_request)
	_check(bool(refreshed_retry.get_quote().get("can_apply", false)),
		"the refreshed revision is legal: %s" % str(refreshed_retry.get_quote().get("reason", "")))
	_reset_toasts()
	var refreshed_ok := CommandStack.commit(refreshed_retry)
	_note("G1 refreshed commit=%s toasts=%s undo=%d" % [
		str(refreshed_ok), str(_toasts), CommandStack.get_undo_count(),
	])
	_check(refreshed_ok, "a retry with the refreshed revisions commits")
	var after_apply := _registry.get_instance(instance.id)
	_check(after_apply != null, "the refreshed retry keeps the shell in the registry")
	if after_apply == null:
		context.close()
		_cleanup_city()
		return
	_eq(int(after_apply.blueprint.roof_type), changed_roof,
		"the refreshed retry applies the changed roof")
	var revision_after_apply := after_apply.revision
	_check(revision_after_apply > revision_after, "the successful retry raises the revision again")
	_check(CommandStack.undo(), "the refreshed retry undoes")
	var after_undo := _registry.get_instance(instance.id)
	_check(after_undo != null, "the undo keeps the shell in the registry")
	if after_undo != null:
		_eq(int(after_undo.blueprint.roof_type), original_roof,
			"the undo restores the original roof")
		_check(after_undo.revision > revision_after_apply,
			"the undo raises the revision again, so an original-revision quote stays stale")
	context.close()
	_cleanup_city()
