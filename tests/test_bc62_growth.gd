extends "res://tests/TestCase.gd"
## BC6.2 - district-owned automatic growth execution.
##
## The checklist from the prompt, one test each:
##   * two equivalent runs compose identical candidate requests;
##   * occupied, protected and stale lots stay unchanged;
##   * one failing candidate does not repeat indefinitely;
##   * teardown leaves no clock work behind;
##   * a missing template provider loads as a readable idle;
##   * the public cycle API works with a fake Building provider and facade;
##   * the player treasury and undo stack are untouched;
##   * ParcelRoot mounts the runner.
##
## The fakes are the BC7.1 seam: a library provider with list_templates() and
## resolve_template(), and a placement facade with place_growth(request).

const SEED := 4242
const LOT_SIZE := 30.0
const TOWER_TEMPLATE := &"tmpl_highstreet_tower"
const TERRACE_TEMPLATE := &"tmpl_terrace_porch"
const TOWER_COLORWAY := &"cw_tower_slate"
const TERRACE_COLORWAY := &"cw_terrace_cream"

var _ids_before: Dictionary = {}
var _previous_library: Object = null
var _previous_placement: Object = null
var _previous_lot_policy: Object = null


class FakeLibrary extends RefCounted:
	var rows: Array[Dictionary] = []
	var designs: Dictionary = {} ## "template:variant:colorway" -> BuildingBlueprint
	var fail_resolve := false

	func list_templates() -> Array[Dictionary]:
		return rows

	func resolve_template(
		template_id: StringName,
		variant_id: StringName,
		colorway_id: StringName
	) -> Dictionary:
		if fail_resolve:
			return {"ok": false, "reason_code": &"template_missing", "blueprint": null}
		var key := "%s:%s:%s" % [String(template_id), String(variant_id), String(colorway_id)]
		var blueprint: BuildingBlueprint = designs.get(key, null)
		if blueprint == null:
			var fallback := "%s:%s:" % [String(template_id), String(variant_id)]
			blueprint = designs.get(fallback, null)
		if blueprint == null:
			return {"ok": false, "reason_code": &"template_missing", "blueprint": null}
		return {
			"ok": true,
			"blueprint": blueprint,
			"template_id": template_id,
			"variant_id": variant_id,
			"colorway_id": colorway_id,
			"shell_cents": 1_250_000,
		}


class FakePlacement extends RefCounted:
	var manager: ParcelManager = null
	var calls: Array[Dictionary] = []
	var placed: Array[Dictionary] = []
	var fail_remaining := 0
	var fail_reason := &"endpoint_refused"
	var touch_parcel := &""
	var touch_done := false

	func place_growth(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		if touch_parcel != &"" and not touch_done:
			touch_done = true
			if manager != null and manager.get_parcel(touch_parcel) != null:
				manager.touch(touch_parcel)
		if fail_remaining > 0:
			fail_remaining -= 1
			return {
				"ok": false,
				"reason_code": fail_reason,
				"reason": "The endpoint refused this candidate.",
			}
		if manager == null:
			return {"ok": false, "reason_code": &"no_manager", "reason": "No district."}
		var parcel_id := StringName(str(request.get("parcel_id", "")))
		var parcel := manager.get_parcel(parcel_id)
		if parcel == null:
			return {"ok": false, "reason_code": &"parcel_missing", "reason": "The lot is gone."}
		if parcel.is_locked():
			return {"ok": false, "reason_code": &"protected", "reason": "The lot is locked."}
		if not parcel.get_building_ids().is_empty():
			return {"ok": false, "reason_code": &"occupied", "reason": "The lot is occupied."}
		if manager.get_parcel_revision(parcel_id) != int(request.get("parcel_revision", -1)):
			return {"ok": false, "reason_code": &"stale_target", "reason": "The lot changed."}
		var building_id := Ids.next(&"bld")
		if not manager.assign_building(parcel_id, building_id, false):
			return {"ok": false, "reason_code": &"assign_failed", "reason": "The lot refused the building."}
		placed.append({"parcel_id": parcel_id, "building_id": building_id})
		return {"ok": true, "building_id": building_id, "reason_code": &"", "reason": ""}


class ListOnlyProvider extends RefCounted:
	func list_templates() -> Array[Dictionary]:
		return []


class ResolveOnlyProvider extends RefCounted:
	func resolve_template(
		_template_id: StringName,
		_variant_id: StringName,
		_colorway_id: StringName
	) -> Dictionary:
		return {}


class BadPlacement extends RefCounted:
	func place_growth(_request: Dictionary) -> Variant:
		return "not a dictionary"


class LyingPlacement extends RefCounted:
	func place_growth(_request: Dictionary) -> Dictionary:
		return {"ok": true, "building_id": &"bld_lying", "reason_code": &"", "reason": ""}


## The BC7.1 library seam, backed by the shipped template library.
class RealLibrary extends RefCounted:
	func list_templates() -> Array[Dictionary]:
		return BlueprintLibrary.list_templates()

	func resolve_template(
		template_id: StringName,
		variant_id: StringName,
		colorway_id: StringName
	) -> Dictionary:
		return BlueprintLibrary.resolve_template(template_id, variant_id, colorway_id)


## An exercising facade for the real shipped designs. It uses the request's
## placement_transform, refuses a body outside the request shell, links both the
## lot and the instance (F6), and can drop the road network on its first call.
class RealPlacement extends RefCounted:
	var manager: ParcelManager = null
	var calls: Array[Dictionary] = []
	var placed: Array[Dictionary] = []
	var instances: Array[BuildingInstance] = []
	var drop_roads_on_first_call := false
	var first_call_done := false

	func place_growth(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		if not first_call_done:
			first_call_done = true
			if drop_roads_on_first_call:
				RoadService.clear_curb_plans()
				RoadService.set_network(null)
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
		var transform_value: Variant = request.get("placement_transform", null)
		if not (transform_value is Transform3D):
			return _fail(&"no_transform", "No placement transform.")
		var transform: Transform3D = transform_value
		var shell := _first_shell(request)
		var outside := _outside_count(blueprint, transform, shell)
		if outside > 0:
			return _fail(&"outline_outside", "The body leaves the request outline.")
		var instance := BuildingInstance.new()
		instance.id = Ids.next(&"bld")
		instance.blueprint = blueprint
		instance.blueprint_id = blueprint.id
		instance.transform = transform
		instance.parcel_id = parcel_id
		instance.variation_seed = 0
		if not manager.assign_building(parcel_id, instance.id, false):
			return _fail(&"assign_failed", "The lot refused the building.")
		instances.append(instance)
		placed.append({
			"parcel_id": parcel_id,
			"building_id": instance.id,
			"outside": outside,
			"instance_parcel_id": instance.parcel_id,
		})
		return {"ok": true, "building_id": instance.id, "reason_code": &"", "reason": ""}

	static func _first_shell(request: Dictionary) -> PackedVector2Array:
		var shells: Variant = request.get("shell_polygons", [])
		if shells is Array and not (shells as Array).is_empty() and (shells as Array)[0] is PackedVector2Array:
			return (shells as Array)[0] as PackedVector2Array
		return PackedVector2Array()

	static func _outside_count(
		blueprint: BuildingBlueprint,
		transform: Transform3D,
		shell: PackedVector2Array
	) -> int:
		var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
		var floor_centroid := blueprint.footprint_centroid()
		var count := 0
		for point in body:
			var rotated := transform.basis * Vector3(
				point.x - floor_centroid.x, 0.0, point.y - floor_centroid.y
			)
			var world := Vector2(transform.origin.x + rotated.x, transform.origin.z + rotated.z)
			if not _point_inside(world, shell):
				count += 1
		return count

	static func _point_inside(point: Vector2, polygon: PackedVector2Array) -> bool:
		if polygon.size() < 3:
			return false
		if Geom2D.point_in_polygon(point, polygon):
			return true
		for index in polygon.size():
			var a := polygon[index]
			var b := polygon[(index + 1) % polygon.size()]
			var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
			if point.distance_to(closest) <= 0.01:
				return true
		return false

	func _fail(code: StringName, text: String) -> Dictionary:
		return {"ok": false, "building_id": &"", "reason_code": code, "reason": text}


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_ids_before = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	GameClock.reset()
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	_previous_library = ServiceLocator.get_service(DistrictBuildingGrowth.LIBRARY_KEY)
	_previous_placement = ServiceLocator.get_service(DistrictBuildingGrowth.PLACEMENT_KEY)
	_previous_lot_policy = ServiceLocator.get_service(&"lot_policy")
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)


func _finish(nodes: Array = []) -> void:
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	for node in nodes:
		if node is Node:
			_dispose(node as Node)
	ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	if _previous_library != null and is_instance_valid(_previous_library):
		ServiceLocator.register(DistrictBuildingGrowth.LIBRARY_KEY, _previous_library)
	if _previous_placement != null and is_instance_valid(_previous_placement):
		ServiceLocator.register(DistrictBuildingGrowth.PLACEMENT_KEY, _previous_placement)
	if _previous_lot_policy != null and is_instance_valid(_previous_lot_policy):
		ServiceLocator.register(&"lot_policy", _previous_lot_policy)
	_previous_library = null
	_previous_placement = null
	_previous_lot_policy = null
	Ids.restore(_ids_before)
	GameClock.reset()


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _make_runner(manager: ParcelManager) -> DistrictBuildingGrowth:
	var runner := DistrictBuildingGrowth.new()
	get_tree_root().add_child(runner)
	runner.setup(manager)
	return runner


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _parcel(
	manager: ParcelManager,
	polygon: PackedVector2Array,
	zone_value: int,
	parcel_id: String
) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	if not parcel.assign_polygon(polygon, 0.0):
		return null
	if not manager.add_parcel(parcel):
		return null
	return parcel


func _box(width := 10.0, depth := 8.0) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bp_growth"
	blueprint.name = "Growth Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _pool(entries: Array, seed: int = SEED) -> DistrictBuildingPool:
	var pool := DistrictBuildingPool.new()
	pool.set_seed(seed)
	for row in entries:
		var triple: Array = row
		var result := pool.add_entry(
			StringName(str(triple[0])),
			StringName(str(triple[1])) if triple.size() > 1 else &"",
			StringName(str(triple[2])) if triple.size() > 2 else &""
		)
		if not bool(result.get("ok", false)):
			push_error("test pool entry refused: %s" % str(result))
	return pool


func _library(blueprint: BuildingBlueprint, selected_variant := "var_a") -> FakeLibrary:
	var library := FakeLibrary.new()
	library.rows = []
	library.rows.append({
		"template_id": "tmpl_growth",
		"blueprint_id": "bp_growth",
		"name": "Growth Test",
		"variants": [{"variant_id": "var_a"}, {"variant_id": "var_b"}],
		"colorways": [{"colorway_id": "cw_a"}],
		"selected": {"variant_id": selected_variant, "colorway_id": "cw_a"},
	})
	for variant in ["var_a", "var_b"]:
		for colorway in ["cw_a", ""]:
			library.designs["tmpl_growth:%s:%s" % [variant, colorway]] = blueprint
	return library


func _register(library: Object, placement: Object) -> void:
	if library != null:
		ServiceLocator.unregister(DistrictBuildingGrowth.LIBRARY_KEY)
		ServiceLocator.register(DistrictBuildingGrowth.LIBRARY_KEY, library)
	if placement != null:
		ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
		ServiceLocator.register(DistrictBuildingGrowth.PLACEMENT_KEY, placement)


func _signatures(requests: Array) -> Array[String]:
	var out: Array[String] = []
	for raw in requests:
		if raw is Dictionary:
			out.append(str((raw as Dictionary).get("signature", "")))
	return out


func _step_for(plan: Dictionary, parcel_id: String) -> Dictionary:
	var steps: Variant = plan.get("steps", [])
	if steps is Array:
		for raw in steps as Array:
			if raw is Dictionary and str((raw as Dictionary).get("parcel_id", "")) == parcel_id:
				return raw as Dictionary
	return {}


func _result_for(summary: Dictionary, parcel_id: String) -> Dictionary:
	var results: Variant = summary.get("results", [])
	if results is Array:
		for raw in results as Array:
			if raw is Dictionary and str((raw as Dictionary).get("parcel_id", "")) == parcel_id:
				return raw as Dictionary
	return {}


func _make_real_street() -> RoadNetwork:
	var net := RoadNetwork.new()
	net.name = "BC62GrowthStreet"
	get_tree_root().add_child(net)
	var start := net.add_node(Vector3(-200.0, 0.0, 60.0))
	var end := net.add_node(Vector3(160.0, 0.0, 60.0))
	var profiles := RoadProfileLibrary.new(false)
	var profile := profiles.get_profile(&"street")
	if profile != null:
		net.add_segment(start.id, end.id, profile)
	RoadService.set_network(net)
	return net


func _real_blueprint(template_id: StringName, colorway_id: StringName) -> BuildingBlueprint:
	var resolved := BlueprintLibrary.resolve_template(template_id, &"", colorway_id)
	var blueprint: BuildingBlueprint = resolved.get("blueprint", null)
	return blueprint


func _request_transform(request: Dictionary) -> Transform3D:
	var value: Variant = request.get("placement_transform", null)
	if value is Transform3D:
		return value as Transform3D
	return Transform3D.IDENTITY


func _first_shell(request: Dictionary) -> PackedVector2Array:
	var shells: Variant = request.get("shell_polygons", [])
	if shells is Array and not (shells as Array).is_empty() and (shells as Array)[0] is PackedVector2Array:
		return (shells as Array)[0] as PackedVector2Array
	return PackedVector2Array()


func _expected_shell(
	blueprint: BuildingBlueprint,
	anchor: Vector2,
	rotation_deg: float
) -> PackedVector2Array:
	var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var centroid := ZoneGeom.centroid(body)
	var radians := deg_to_rad(rotation_deg)
	var cosine := cos(radians)
	var sine := sin(radians)
	var out := PackedVector2Array()
	for point in body:
		var local := point - centroid
		out.append(Vector2(
			local.x * cosine - local.y * sine,
			local.x * sine + local.y * cosine
		) + anchor)
	return out


func _body_outside_count(
	blueprint: BuildingBlueprint,
	transform: Transform3D,
	shell: PackedVector2Array
) -> int:
	var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var floor_centroid := blueprint.footprint_centroid()
	var count := 0
	for point in body:
		var rotated := transform.basis * Vector3(
			point.x - floor_centroid.x, 0.0, point.y - floor_centroid.y
		)
		var world := Vector2(transform.origin.x + rotated.x, transform.origin.z + rotated.z)
		if not _point_inside(world, shell):
			count += 1
	return count


func _point_inside(point: Vector2, polygon: PackedVector2Array) -> bool:
	if polygon.size() < 3:
		return false
	if Geom2D.point_in_polygon(point, polygon):
		return true
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		if point.distance_to(closest) <= 0.01:
			return true
	return false


# --- tests ------------------------------------------------------------------

func test_a_cycle_places_on_vacant_lots_with_stable_requests() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager_a := _make_manager()
	var manager_b := _make_manager()
	_parcel(manager_a, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	_parcel(manager_a, _rect(40, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_b")
	_parcel(manager_b, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	_parcel(manager_b, _rect(40, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_b")
	manager_a.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	manager_b.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement_a := FakePlacement.new()
	placement_a.manager = manager_a
	var placement_b := FakePlacement.new()
	placement_b.manager = manager_b
	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()
	var revisions_before: Dictionary = {}
	for parcel in manager_a.get_parcels():
		revisions_before[parcel.id] = manager_a.get_parcel_revision(parcel.id)

	_register(library, placement_a)
	var runner_a := _make_runner(manager_a)
	var summary_a := runner_a.run_cycle(true)
	_register(library, placement_b)
	var runner_b := _make_runner(manager_b)
	var summary_b := runner_b.run_cycle(true)

	check_eq(summary_a["status"], DistrictBuildingGrowth.STATUS_PLANNED, "the first district plans growth")
	check_eq(int(summary_a["placed"]), 2, "both vacant lots take a building")
	check_eq(_signatures(summary_a["requests"]), _signatures(summary_b["requests"]),
		"two equivalent runs produce identical candidate requests")
	check_eq(_signatures(placement_a.calls), _signatures(placement_b.calls),
		"and the facade sees the same requests in the same order")
	check_eq(int(summary_a["planned"]), 2, "the plan covers the two lots")
	check_eq(int(summary_a["failed"]), 0, "no request fails")
	check_eq(int(summary_a["skipped"]), 0, "no request is skipped")
	check_true(bool(summary_a["mutated"]), "the cycle reports placements")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "growth spends no treasury cents")
	check_eq(CommandStack.get_undo_count(), undo_before, "growth pushes no undo entry")
	var requests: Array = summary_a["requests"]
	if requests.size() == 2:
		var first: Dictionary = requests[0]
		check_eq(String(first["variant_id"]), "var_a", "the colorway pin uses the selected variant")
		check_eq(String(first["colorway_id"]), "cw_a", "and the pinned colorway")
		check_eq(int(first["parcel_revision"]),
			int(revisions_before.get(StringName(str(first["parcel_id"])), -1)),
			"the request carries the current lot revision")
		check_eq(int(first["seed"]), SEED, "the request carries the deterministic seed")
		check_true(not str(first["signature"]).is_empty(), "the request has a stable signature")
	_finish([runner_a, runner_b, manager_a, manager_b])


func test_occupied_protected_and_stale_lots_stay_unchanged() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_vacant")
	var locked := _parcel(manager, _rect(40, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_locked")
	var occupied := _parcel(manager, _rect(80, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_occupied")
	_parcel(manager, _rect(120, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_second")
	locked.set_locked(true)
	occupied.assign_building(&"bld_existing", false)
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var dry := FakePlacement.new()
	dry.manager = manager
	_register(library, dry)
	var dry_runner := _make_runner(manager)
	var dry_summary := dry_runner.run_cycle(true)
	check_eq(int(dry_summary["placed"]), 2, "the dry run plans the two vacant lots")
	for row in dry.placed:
		manager.release_building(StringName(str(row["parcel_id"])), StringName(str(row["building_id"])))
	var requests: Array = dry_summary["requests"]
	check_eq(requests.size(), 2, "two requests")
	if requests.size() != 2:
		_finish([dry_runner, manager])
		return
	var first_id := StringName(str(requests[0]["parcel_id"]))
	var stale_id := StringName(str(requests[1]["parcel_id"]))
	check_ne(first_id, stale_id, "the two requests target different lots")
	var placement := FakePlacement.new()
	placement.manager = manager
	placement.touch_parcel = stale_id
	_register(library, placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(int(summary["placed"]), 1, "only the first vacant lot is placed")
	check_eq(int(summary["skipped"]), 1, "the lot touched during the cycle is skipped")
	var stale_result := _result_for(summary, String(stale_id))
	check_eq(String(stale_result.get("reason_code", "")), "stale_target", "the skip names the stale revision")
	check_eq(manager.get_parcel(stale_id).get_building_ids().size(), 0, "the stale lot stays vacant")
	check_eq(manager.get_parcel(first_id).get_building_ids().size(), 1, "the first lot takes the building")
	check_true(locked.is_locked(), "the locked lot stays locked")
	check_eq(locked.get_building_ids().size(), 0, "and gains no building")
	var occupied_ids := occupied.get_building_ids()
	check_eq(occupied_ids.size(), 1, "the occupied lot keeps one building")
	if occupied_ids.size() == 1:
		check_eq(String(occupied_ids[0]), "bld_existing", "and it is the original building")
	check_eq(String(_step_for(dry_summary, "lot_locked").get("reason", "")), "protected",
		"the plan marks the locked lot protected")
	check_eq(String(_step_for(dry_summary, "lot_occupied").get("reason", "")), "occupied",
		"the plan marks the occupied lot occupied")
	_finish([dry_runner, runner, manager])


func test_a_failing_candidate_does_not_repeat() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	var lot := _parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	placement.fail_remaining = 1
	_register(library, placement)
	var runner := _make_runner(manager)
	var first := runner.run_cycle(true)
	check_eq(int(first["failed"]), 1, "the first cycle records the refusal")
	check_eq(placement.calls.size(), 1, "the facade is called once")
	var second := runner.run_cycle(true)
	check_eq(int(second["failed"]), 0, "the second cycle does not retry the failed candidate")
	check_eq(int(second["skipped"]), 1, "it skips the remembered failure")
	check_eq(placement.calls.size(), 1, "the facade is not called again")
	var second_result := _result_for(second, "lot_a")
	check_eq(String(second_result.get("reason_code", "")), "repeat_failure",
		"the skip names the remembered failure")
	manager.touch(lot.id)
	var third := runner.run_cycle(true)
	check_eq(int(third["placed"]), 1, "a lot revision change allows a retry")
	check_eq(placement.calls.size(), 2, "the facade is called again after the change")
	check_eq(lot.get_building_ids().size(), 1, "the retry places the building")
	_finish([runner, manager])


func test_absent_services_and_empty_pool_are_readable_idle() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	var toasts := [0]
	var on_toast := func(_severity: int, _message: String) -> void: toasts[0] += 1
	EventBus.toast.connect(on_toast)
	var revision_before := manager.get_revision()
	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()

	var runner := _make_runner(manager)
	var no_provider := runner.run_cycle(true)
	check_eq(no_provider["status"], DistrictBuildingGrowth.STATUS_IDLE, "no provider is idle")
	check_eq(String(no_provider["reason"]), "provider_missing", "and names the missing provider")
	check_true(not str(no_provider["reason_text"]).is_empty(), "with a readable reason")
	check_eq((no_provider["requests"] as Array).size(), 0, "no request is composed")
	check_false(bool(no_provider["mutated"]), "nothing is mutated")

	_register(ListOnlyProvider.new(), placement)
	var list_only := runner.run_cycle(true)
	check_eq(String(list_only["reason"]), "provider_missing",
		"a provider without resolve_template is missing")

	_register(ResolveOnlyProvider.new(), placement)
	var resolve_only := runner.run_cycle(true)
	check_eq(String(resolve_only["reason"]), "provider_missing",
		"a provider without list_templates is missing")

	_register(library, null)
	ServiceLocator.unregister(DistrictBuildingGrowth.PLACEMENT_KEY)
	var no_facade := runner.run_cycle(true)
	check_eq(String(no_facade["reason"]), "placement_missing", "a missing placement facade is idle")

	manager.set_building_pool(DistrictBuildingPool.new())
	_register(library, placement)
	var empty := runner.run_cycle(true)
	check_eq(String(empty["reason"]), "empty_pool", "an empty pool is idle")
	check_true(not str(empty["reason_text"]).is_empty(), "with a readable reason")

	check_eq(manager.get_revision(), revision_before, "idle cycles do not change the district revision")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "idle cycles do not spend")
	check_eq(CommandStack.get_undo_count(), undo_before, "idle cycles push no undo entry")
	check_eq(toasts[0], 0, "idle cycles never emit a toast")
	EventBus.toast.disconnect(on_toast)
	_finish([runner, manager])


func test_daily_cadence_and_teardown() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	_register(library, placement)
	var runner := _make_runner(manager)
	EventBus.hour_changed.emit(5, 1, 1, 1)
	check_eq(placement.calls.size(), 0, "growth does not run before its hour")
	EventBus.hour_changed.emit(6, 1, 1, 1)
	check_eq(placement.calls.size(), 1, "growth runs at the daily hour")
	for row in placement.placed:
		manager.release_building(StringName(str(row["parcel_id"])), StringName(str(row["building_id"])))
	EventBus.hour_changed.emit(6, 1, 1, 1)
	check_eq(placement.calls.size(), 1, "a second hour in the same day does not run again")
	GameClock.advance(300.0)
	check_eq(placement.calls.size(), 2, "the next game day runs again")
	runner.teardown()
	GameClock.advance(300.0)
	check_eq(placement.calls.size(), 2, "teardown stops all clock work")
	var after := runner.run_cycle(true)
	check_eq(String(after["reason"]), "no_district", "a torn-down runner has no district")
	_finish([runner, manager])


func test_missing_template_provider_on_load() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	_register(null, placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(summary["status"], DistrictBuildingGrowth.STATUS_IDLE, "a load with no template provider is idle")
	check_eq(String(summary["reason"]), "provider_missing", "and names the missing provider")
	check_true(str(summary["reason_text"]).contains("provider"), "the reason is readable")
	check_eq((summary["requests"] as Array).size(), 0, "no request is composed")
	check_eq(manager.get_parcel(&"lot_a").get_building_ids().size(), 0, "the lot stays vacant")
	check_false(runner.is_ready(), "the runner is not ready without a provider")
	_finish([runner, manager])


func test_no_vacant_lots_is_a_readable_idle() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	var lot := _parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	lot.set_locked(true)
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	_register(library, placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(summary["status"], DistrictBuildingGrowth.STATUS_IDLE, "a locked district is idle")
	check_eq(String(summary["reason"]), "no_vacant_lots", "and names the vacancy")
	check_eq(placement.calls.size(), 0, "the facade is never called")
	_finish([runner, manager])


func test_a_refused_plan_is_readable() -> void:
	_begin()
	var blueprint := _box(20.0, 20.0)
	var library := _library(blueprint)
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 12, 12), int(ZoneParcel.Zone.RESIDENTIAL), "lot_small")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	_register(library, placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(summary["status"], DistrictBuildingGrowth.STATUS_REFUSED, "a lot that cannot fit is refused")
	var reason := String(summary["reason"])
	check_true(reason == "setback" or reason == "no_fit", "and names the fit refusal")
	check_true(not str(summary["reason_text"]).is_empty(), "with a readable reason")
	check_eq(placement.calls.size(), 0, "the facade is never called")
	_finish([runner, manager])


func test_requests_are_bounded_per_cycle() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	for index in 6:
		_parcel(manager, _rect(index * 40.0, 0, LOT_SIZE, LOT_SIZE),
			int(ZoneParcel.Zone.RESIDENTIAL), "lot_%d" % index)
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	var placement := FakePlacement.new()
	placement.manager = manager
	_register(library, placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(int(summary["planned"]), DistrictBuildingGrowth.MAX_PLACEMENTS_PER_CYCLE,
		"one cycle is bounded")
	check_eq(int(summary["placed"]), DistrictBuildingGrowth.MAX_PLACEMENTS_PER_CYCLE,
		"and places the bounded set")
	check_eq(placement.calls.size(), DistrictBuildingGrowth.MAX_PLACEMENTS_PER_CYCLE,
		"the facade sees the bounded set")
	_finish([runner, manager])


func test_a_facade_that_does_not_assign_is_unconfirmed() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	var lot := _parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	_register(library, LyingPlacement.new())
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(int(summary["failed"]), 1, "a facade that does not assign is a failure")
	var result := _result_for(summary, "lot_a")
	check_eq(String(result.get("reason_code", "")), "unconfirmed", "and names the unconfirmed placement")
	check_eq(lot.get_building_ids().size(), 0, "the lot stays vacant")
	_finish([runner, manager])


func test_a_malformed_facade_result_is_a_failure() -> void:
	_begin()
	var blueprint := _box()
	var library := _library(blueprint)
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, LOT_SIZE, LOT_SIZE), int(ZoneParcel.Zone.RESIDENTIAL), "lot_a")
	manager.set_building_pool(_pool([["tmpl_growth", "", "cw_a"]]))
	_register(library, BadPlacement.new())
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(int(summary["failed"]), 1, "a malformed facade result is a failure")
	var result := _result_for(summary, "lot_a")
	check_eq(String(result.get("reason_code", "")), "bad_result", "and names the bad result")
	_finish([runner, manager])


func test_a_real_tower_uses_the_explicit_placement_transform() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 50, 50), int(ZoneParcel.Zone.COMMERCIAL), "lot_tower")
	manager.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", String(TOWER_COLORWAY)]]))
	var street := _make_real_street()
	check_true(RoadService.is_ready(), "the real street is mounted")
	check_true(RoadService.query_edges_in_rect(DistrictBuildingGrowth.DISTRICT_BOUNDS).size() > 0,
		"the real street supplies an edge")
	var placement := RealPlacement.new()
	placement.manager = manager
	_register(RealLibrary.new(), placement)
	var runner := _make_runner(manager)
	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()
	var summary := runner.run_cycle(true)
	check_eq(summary["status"], DistrictBuildingGrowth.STATUS_PLANNED, "the real tower plans")
	check_eq(int(summary["planned"]), 1, "one real tower request")
	check_eq(int(summary["placed"]), 1, "the real tower places")
	check_eq(int(summary["failed"]), 0, "no real tower request fails")
	var requests: Array = summary["requests"]
	if requests.size() == 1:
		var request: Dictionary = requests[0]
		var blueprint: BuildingBlueprint = request.get("blueprint", null)
		check_true(blueprint != null, "the request carries the real tower blueprint")
		if blueprint != null:
			check_eq(StringName(str(blueprint.id)), &"stock_highstreet_tower", "the blueprint is the shipped tower")
			check_eq(StringName(str(request.get("template_id", ""))), TOWER_TEMPLATE, "the request names the tower template")
			check_eq(float(request.get("rotation_deg", 0.0)), 0.0, "the tower uses the unrotated policy frame")
			check_eq(float(request.get("placement_yaw_deg", 0.0)), 0.0, "the Godot yaw is the policy rotation")
			var transform := _request_transform(request)
			var expected := DistrictBuildingGrowth.placement_transform_for(
				blueprint, request.get("anchor", Vector2.ZERO), float(request.get("rotation_deg", 0.0))
			)
			check_true(transform.is_equal_approx(expected), "the request carries the explicit placement transform")
			check_eq(_body_outside_count(blueprint, transform, _first_shell(request)), 0,
				"every tower body-envelope point is inside the request shell")
			var floor_centroid := blueprint.footprint_centroid()
			var envelope_centroid := ZoneGeom.centroid(DistrictBuildingGrowthPolicy.body_envelope(blueprint))
			var anchor: Vector2 = request.get("anchor", Vector2.ZERO)
			var expected_origin := anchor + floor_centroid - envelope_centroid
			check_true(Vector2(transform.origin.x, transform.origin.z).distance_to(expected_origin) < 0.001,
				"the floor centroid lands at the policy envelope's world point")
	else:
		check_true(false, "the summary carries one tower request")
	check_eq(placement.placed.size(), 1, "the facade places one real body")
	if placement.placed.size() == 1:
		var row: Dictionary = placement.placed[0]
		check_eq(int(row.get("outside", -1)), 0, "the facade refused no body point")
		var instance: BuildingInstance = placement.instances[0]
		check_eq(instance.parcel_id, &"lot_tower", "the instance carries its lot (F6)")
		check_true(manager.get_parcel(&"lot_tower").get_building_ids().has(instance.id),
			"the lot carries the instance (F6, both sides)")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "the real tower spends zero cents")
	check_eq(CommandStack.get_undo_count(), undo_before, "the real tower pushes no undo entry")
	_finish([runner, manager, street])


func test_a_real_terrace_at_90_degrees_stays_inside_its_outline() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 100, 24, 16), int(ZoneParcel.Zone.RESIDENTIAL), "lot_terrace")
	manager.set_building_pool(_pool([[String(TERRACE_TEMPLATE), "", String(TERRACE_COLORWAY)]]))
	var placement := RealPlacement.new()
	placement.manager = manager
	_register(RealLibrary.new(), placement)
	var runner := _make_runner(manager)
	var summary := runner.run_cycle(true)
	check_eq(int(summary["planned"]), 1, "one real terrace request")
	check_eq(int(summary["placed"]), 1, "the real terrace places")
	check_eq(int(summary["failed"]), 0, "no real terrace request fails")
	var requests: Array = summary["requests"]
	if requests.size() == 1:
		var request: Dictionary = requests[0]
		var blueprint: BuildingBlueprint = request.get("blueprint", null)
		check_true(blueprint != null, "the request carries the real terrace blueprint")
		check_eq(StringName(str(request.get("template_id", ""))), TERRACE_TEMPLATE, "the request names the terrace template")
		check_eq(float(request.get("rotation_deg", 0.0)), 90.0, "the terrace uses the 90 degree policy frame")
		check_eq(float(request.get("placement_yaw_deg", 0.0)), -90.0, "the Godot yaw negates the policy rotation")
		if blueprint != null:
			var transform := _request_transform(request)
			var expected := DistrictBuildingGrowth.placement_transform_for(
				blueprint, request.get("anchor", Vector2.ZERO), 90.0
			)
			check_true(transform.is_equal_approx(expected), "the request carries the corrected 90 degree transform")
			check_eq(_body_outside_count(blueprint, transform, _first_shell(request)), 0,
				"every rotated terrace body-envelope point is inside the request shell")
	else:
		check_true(false, "the summary carries one terrace request")
	check_eq(placement.placed.size(), 1, "the facade places the terrace")
	if placement.placed.size() == 1:
		var instance: BuildingInstance = placement.instances[0]
		check_eq(instance.parcel_id, &"lot_terrace", "the terrace instance carries its lot")
		check_eq(int(placement.placed[0].get("outside", -1)), 0, "the facade refused no rotated body point")
	_finish([runner, manager])


func test_real_designs_keep_stable_order() -> void:
	_begin()
	var manager_a := _make_manager()
	var manager_b := _make_manager()
	for manager in [manager_a, manager_b]:
		_parcel(manager, _rect(0, 0, 50, 50), int(ZoneParcel.Zone.COMMERCIAL), "lot_tower")
		_parcel(manager, _rect(60, 0, 24, 16), int(ZoneParcel.Zone.RESIDENTIAL), "lot_terrace")
	var pins := [
		[String(TOWER_TEMPLATE), "", String(TOWER_COLORWAY)],
		[String(TERRACE_TEMPLATE), "", String(TERRACE_COLORWAY)],
	]
	manager_a.set_building_pool(_pool(pins))
	manager_b.set_building_pool(_pool(pins))
	var placement_a := RealPlacement.new()
	placement_a.manager = manager_a
	var placement_b := RealPlacement.new()
	placement_b.manager = manager_b
	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()
	_register(RealLibrary.new(), placement_a)
	var runner_a := _make_runner(manager_a)
	var summary_a := runner_a.run_cycle(true)
	_register(RealLibrary.new(), placement_b)
	var runner_b := _make_runner(manager_b)
	var summary_b := runner_b.run_cycle(true)
	check_eq(int(summary_a["planned"]), 2, "both real designs plan")
	check_eq(int(summary_a["placed"]), 2, "both real designs place")
	check_eq(_signatures(summary_a["requests"]), _signatures(summary_b["requests"]),
		"two equivalent districts produce identical real requests")
	check_eq(_signatures(placement_a.calls), _signatures(placement_b.calls),
		"and the facade sees the same real requests in the same order")
	check_eq(placement_a.placed.size(), 2, "both real bodies reach the facade")
	for row in placement_a.placed:
		check_eq(int(row.get("outside", -1)), 0, "every real body stays inside its outline")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "real growth spends zero cents")
	check_eq(CommandStack.get_undo_count(), undo_before, "real growth pushes no undo entry")
	_finish([runner_a, runner_b, manager_a, manager_b])


func test_a_road_changed_by_an_earlier_candidate_skips_the_rest() -> void:
	_begin()
	var manager := _make_manager()
	_parcel(manager, _rect(0, 0, 50, 50), int(ZoneParcel.Zone.COMMERCIAL), "lot_a")
	_parcel(manager, _rect(60, 0, 50, 50), int(ZoneParcel.Zone.COMMERCIAL), "lot_b")
	manager.set_building_pool(_pool([[String(TOWER_TEMPLATE), "", String(TOWER_COLORWAY)]]))
	var street := _make_real_street()
	check_true(RoadService.is_ready(), "the real street is mounted for the road test")
	var placement := RealPlacement.new()
	placement.manager = manager
	placement.drop_roads_on_first_call = true
	_register(RealLibrary.new(), placement)
	var runner := _make_runner(manager)
	var balance_before := EconomyManager.get_balance_cents()
	var undo_before := CommandStack.get_undo_count()
	var summary := runner.run_cycle(true)
	check_eq(int(summary["planned"]), 2, "two real towers plan against the street")
	check_eq(int(summary["placed"]), 1, "the first tower places before the road change")
	check_eq(int(summary["skipped"]), 1, "the second tower is skipped")
	check_eq(int(summary["failed"]), 0, "the road skip is not a remembered failure")
	check_eq(placement.calls.size(), 1, "the facade is not called for the stale road")
	var requests: Array = summary["requests"]
	if requests.size() == 2:
		var first_id := StringName(str(requests[0].get("parcel_id", "")))
		var second_id := StringName(str(requests[1].get("parcel_id", "")))
		check_eq(manager.get_parcel(first_id).get_building_ids().size(), 1,
			"the first lot takes the tower")
		check_eq(manager.get_parcel(second_id).get_building_ids().size(), 0,
			"the second lot stays vacant")
		var result := _result_for(summary, String(second_id))
		check_eq(String(result.get("reason_code", "")), "road_stale", "the skip names the road")
	else:
		check_true(false, "the road test carries two requests")
	check_false(RoadService.is_ready(), "the first placement dropped the road")
	check_eq(EconomyManager.get_balance_cents(), balance_before, "the road test spends zero cents")
	check_eq(CommandStack.get_undo_count(), undo_before, "the road test pushes no undo entry")
	_finish([runner, manager, street])


func test_the_naive_anchor_convention_would_miss_the_outline() -> void:
	_begin()
	var tower := _real_blueprint(TOWER_TEMPLATE, TOWER_COLORWAY)
	var terrace := _real_blueprint(TERRACE_TEMPLATE, TERRACE_COLORWAY)
	check_true(tower != null, "the real tower resolves")
	check_true(terrace != null, "the real terrace resolves")
	if tower != null:
		var anchor := Vector2(25, 25)
		var shell := _expected_shell(tower, anchor, 0.0)
		var naive := Transform3D(Basis(Vector3.UP, 0.0), Vector3(anchor.x, 0.0, anchor.y))
		var fixed := DistrictBuildingGrowth.placement_transform_for(tower, anchor, 0.0)
		check_true(_body_outside_count(tower, naive, shell) > 0,
			"the naive anchor convention leaves tower body points outside")
		check_eq(_body_outside_count(tower, fixed, shell), 0,
			"the explicit transform keeps every tower body point inside")
	if terrace != null:
		var anchor := Vector2(12, 8)
		var shell := _expected_shell(terrace, anchor, 90.0)
		var naive := Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(anchor.x, 0.0, anchor.y))
		var fixed := DistrictBuildingGrowth.placement_transform_for(terrace, anchor, 90.0)
		check_true(_body_outside_count(terrace, naive, shell) > 0,
			"the naive 90 degree basis leaves terrace body points outside")
		check_eq(_body_outside_count(terrace, fixed, shell), 0,
			"the explicit 90 degree transform keeps every terrace body point inside")
	_finish()


func test_parcel_root_mounts_the_growth_runner() -> void:
	_begin()
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	if packed == null:
		check_true(false, "ParcelRoot.tscn loads")
		_finish()
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	check_true(root.growth != null, "ParcelRoot mounts the growth runner")
	if root.growth != null:
		check_eq(root.growth.get_manager(), root.parcels, "the runner is bound to the district manager")
		check_eq(root.growth.get_parent(), root, "the runner is a child of the district root")
		check_false(root.growth.is_ready(), "it idles until BC7.1 mounts the provider and facade")
	_dispose(root)
	_finish()
