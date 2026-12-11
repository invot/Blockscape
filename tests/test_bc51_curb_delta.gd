extends "res://tests/TestCase.gd"
## BC5.1 curb-delta repair, proven on the real CR-057 RoadService.
##
## Revert is a delta: it removes only the plan the adapter owns, so a second
## driveway on the same street survives an undo. A plan under our id that is not
## the one we cut is refused, never deleted. A curb that already exists (same id
## or an equal driveway on the same target) is pre-existing work: zero new cents,
## apply writes nothing and revert leaves it in place.

var _library: RoadProfileLibrary = null


func _begin() -> void:
	_library = RoadProfileLibrary.new(false)
	RoadService.clear_curb_plans()
	RoadService.set_network(null)


func _end(net: RoadNetwork) -> void:
	RoadService.clear_curb_plans()
	RoadService.set_network(null)
	if net != null and is_instance_valid(net):
		var parent := net.get_parent()
		if parent != null:
			parent.remove_child(net)
		net.free()
	_library = null


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _network() -> RoadNetwork:
	var net := RoadNetwork.new()
	get_tree_root().add_child(net)
	return net


func _street(net: RoadNetwork) -> RoadSegment:
	var profile := _library.get_profile(&"street")
	var start := net.add_node(Vector3(0.0, 0.0, 0.0))
	var end := net.add_node(Vector3(140.0, 0.0, 0.0))
	return net.add_segment(start.id, end.id, profile)


## A request whose point sits on the outer edge of side +1 at arc distance `s`.
func _request(segment: RoadSegment, s: float, width: float, plan_id: StringName) -> Dictionary:
	var center := segment.sample_point(s)
	var tangent3 := segment.sample_tangent(s)
	var tangent := Vector2(tangent3.x, tangent3.z).normalized()
	var right := Vector2(-tangent.y, tangent.x)
	var outer := segment.profile.get_total_width() * 0.5
	var point := Vector2(center.x, center.z) + right * outer
	return {
		"point": point,
		"approach": right,
		"width_m": width,
		"side": 1,
		"curb_plan_id": plan_id,
	}


## The exact coordinator regression: two non-overlapping cuts on one street,
## both applied, then the first reverts. The second must survive.
func test_reverting_one_cut_keeps_the_other_cut() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var first := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	var second := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 55.0, 4.0, &"probe_other"))
	check_true(first.is_ready(), "the first cut stages")
	check_true(second.is_ready(), "the second cut stages")
	check_true(first.apply(), "the first cut applies")
	check_true(second.apply(), "the second cut applies")
	check_eq(RoadService.get_curb_plan_count(), 2, "two curbs are active")

	check_true(first.revert(), "the first cut reverts")
	check_false(RoadService.has_curb_plan(&"probe_first"), "only the owned cut is gone")
	check_true(RoadService.has_curb_plan(&"probe_other"), "the other driveway survives")
	check_eq(RoadService.get_curb_plan_count(), 1, "one curb remains")
	_end(net)


## A curb that already exists under this id is pre-existing work: zero cents,
## apply writes nothing, and an undo must not delete it.
func test_a_pre_existing_curb_charges_zero_and_survives_revert() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var prepared := RoadService.prepare_driveway_connection(_request(segment, 20.0, 4.0, &"probe_first"))
	check_true(bool(prepared.get("ok", false)), "the road plans the cut")
	check_true(bool(RoadService.apply_curb_plan(prepared["plan"]).get("ok", false)), "the road cuts it")

	var adapter := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	check_true(adapter.is_ready(), "the existing curb is recognised")
	check_true(adapter.is_pre_existing(), "as pre-existing work")
	check_eq(int(adapter.get_quote()["total_cents"]), 0, "no new work is charged")
	check_eq((adapter.get_quote()["items"] as Array).size(), 0, "and there are no lines")
	check_false(adapter.is_stale(), "the existing curb is fresh")
	check_true(adapter.apply(), "apply is a no-op")
	check_eq(RoadService.get_curb_plan_count(), 1, "one cut stays")
	check_true(adapter.revert(), "revert leaves it")
	check_true(RoadService.has_curb_plan(&"probe_first"), "the pre-existing curb survives")
	_end(net)


## A different cut that asks for an id already in use is refused before any write.
func test_a_same_id_conflict_is_refused() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var first := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	check_true(first.apply(), "the first cut applies")

	var conflict := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 55.0, 4.0, &"probe_first"))
	check_false(conflict.is_ready(), "a different cut under the same id is refused")
	check_eq(conflict.get_code(), &"curb_plan_exists", "the code names the id")
	check_true(conflict.get_reason().contains("id"), "the reason explains it")
	check_eq(RoadService.get_curb_plan_count(), 1, "nothing was written")
	check_true(RoadService.has_curb_plan(&"probe_first"), "the original cut is untouched")
	_end(net)


## If the plan under our id is replaced, revert refuses instead of deleting it.
func test_a_changed_owned_plan_refuses_revert() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var first := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	check_true(first.apply(), "the first cut applies")
	check_true(RoadService.remove_curb_plan(&"probe_first"), "the cut is removed outside the adapter")

	var other := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 70.0, 4.0, &"probe_first"))
	check_true(other.is_ready(), "a new cut reuses the free id")
	check_true(other.apply(), "and applies")

	check_false(first.revert(), "the old adapter refuses to undo somebody else's cut")
	check_eq(first.get_code(), &"curb_plan_changed", "with the changed code")
	check_true(RoadService.has_curb_plan(&"probe_first"), "the new cut survives")
	_end(net)


## A plan that somebody else already removed needs no second removal: the undo is
## a clean success with nothing left behind.
func test_a_curb_removed_by_someone_else_undoes_cleanly() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var adapter := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	check_true(adapter.apply(), "the cut applies")
	check_true(RoadService.remove_curb_plan(&"probe_first"), "the plan is removed outside the adapter")
	check_true(adapter.revert(), "the adapter reports nothing to reverse")
	check_eq(RoadService.get_curb_plan_count(), 0, "no plan remains")
	_end(net)


## A plan that is ours but no longer fits the moved road must name the road, not
## pretend the id belongs to somebody else.
func test_a_moved_road_keeps_the_road_reason() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var request := _request(segment, 20.0, 4.0, &"probe_first")
	check_true(CurbSitePlanAdapter.prepare(RoadService, request).apply(), "the cut applies")
	segment.control_points = PackedVector3Array([
		Vector3(0.0, 0.0, 2.0),
		Vector3(140.0, 0.0, 2.0),
	])
	var stale := CurbSitePlanAdapter.prepare(RoadService, request)
	check_false(stale.is_ready(), "the stale plan is refused")
	check_eq(stale.get_code(), &"stale_target", "with the road's own code")
	check_true(stale.get_reason().contains("road"), "and the road's own words")
	_end(net)


## An equal driveway under a new id is the same work: reuse the curb, charge zero.
func test_an_equal_driveway_under_a_new_id_reuses_the_curb() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var first := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_first"))
	check_true(first.apply(), "the first cut applies")

	var equal := CurbSitePlanAdapter.prepare(RoadService, _request(segment, 20.0, 4.0, &"probe_equal"))
	check_true(equal.is_ready(), "the equal driveway is accepted")
	check_true(equal.is_pre_existing(), "as the same work")
	check_eq(int(equal.get_quote()["total_cents"]), 0, "a revision charges zero new work")
	check_true(equal.apply(), "apply writes nothing")
	check_eq(RoadService.get_curb_plan_count(), 1, "still one cut")
	check_true(equal.revert(), "revert leaves it")
	check_eq(RoadService.get_curb_plan_count(), 1, "the original cut survives")
	check_true(RoadService.has_curb_plan(&"probe_first"), "under the original id")
	_end(net)


# --- command level, real RoadService ---------------------------------------

## A small piece of ground with a gentle slope, the same rule as the BC5.1 tests.
class PadTerrain extends Node:
	var gradient := 0.002
	var pad_rect := Rect2()
	var pad_y := 0.0
	var leveled := false

	func get_height_at(x: float, z: float) -> float:
		if leveled and pad_rect.has_point(Vector2(x, z)):
			return pad_y
		return x * gradient

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		var token := {"rect": pad_rect, "y": pad_y, "leveled": leveled}
		pad_rect = _bounds(footprint)
		pad_y = target_y
		leveled = true
		return token

	func undo_grading(token: Variant) -> void:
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


func _rect(x: float, z: float, width: float, depth: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + depth),
		Vector2(x, z + depth),
	])


func _box(width := 10.0, depth := 8.0) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bc51_delta_box"
	blueprint.name = "BC51 Delta Box"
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


func _lot(parcels: ParcelManager, lot_id: StringName, x: float, z: float) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = lot_id
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	if not parcel.assign_polygon(_rect(x, z, 20.0, 30.0), 0.0):
		return null
	if not parcels.add_parcel(parcel):
		return null
	return parcel


func _driveway_at(segment: RoadSegment, s: float, plan_id: StringName) -> CurbSitePlanAdapter:
	var request := _request(segment, s, 4.0, plan_id)
	request["driveway"] = _rect(0.0, 1.0, 4.0, 6.0)
	return CurbSitePlanAdapter.prepare(RoadService, request)


func _build_request(
	blueprint: BuildingBlueprint,
	anchor: Vector2,
	lot_id: StringName,
	registry: BuildingRegistry,
	parcels: ParcelManager,
	terrain: Node,
	site: CurbSitePlanAdapter
) -> Dictionary:
	return {
		"kind": LiveLotQuote.KIND_NEW,
		"blueprint": blueprint,
		"anchor": anchor,
		"rotation": 0.0,
		"snap": false,
		"registry": registry,
		"parcels": parcels,
		"terrain": terrain,
		"parcel_id": lot_id,
		"site_plan": site,
	}


## The coordinator's case through the whole command, on the real RoadService: two
## lots cut two driveways, undo reverses only the last lot's curb, redo puts it
## back, and the money follows exactly.
func test_a_command_undo_removes_only_its_own_driveway() -> void:
	_begin()
	var net := _network()
	var segment := _street(net)
	RoadService.set_network(net)
	var ids := Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var parcels := ParcelManager.new()
	get_tree_root().add_child(parcels)
	var terrain := PadTerrain.new()
	get_tree_root().add_child(terrain)
	var lot_a := _lot(parcels, &"lot_a", -20.0, -45.0)
	var lot_b := _lot(parcels, &"lot_b", 20.0, -45.0)
	check_true(lot_a != null and lot_b != null, "two lots are registered")
	var blueprint := _box()
	var a_site := _driveway_at(segment, 20.0, &"curb_a")
	var b_site := _driveway_at(segment, 55.0, &"curb_b")
	check_true(a_site.is_ready() and b_site.is_ready(), "both driveways stage")
	var a_command := ApplyLotEditCommand.prepare(
		_build_request(blueprint, Vector2(-10.0, -30.0), &"lot_a", registry, parcels, terrain, a_site)
	)
	var b_command := ApplyLotEditCommand.prepare(
		_build_request(blueprint, Vector2(30.0, -30.0), &"lot_b", registry, parcels, terrain, b_site)
	)
	check_eq(int(a_command.get_quote()["site_delta_cents"]), 340_800, "a driveway is priced in the lot quote")
	check_true(CommandStack.commit(a_command), "lot A builds")
	check_true(CommandStack.commit(b_command), "lot B builds")
	check_eq(RoadService.get_curb_plan_count(), 2, "two driveways are cut")
	var balance_two := EconomyManager.get_balance_cents()
	var b_charge := b_command.charge_cents
	var b_building := b_command.get_building_id()
	var a_building := a_command.get_building_id()

	check_true(CommandStack.undo(), "undo the last lot")
	check_eq(RoadService.get_curb_plan_count(), 1, "one driveway remains")
	check_true(RoadService.has_curb_plan(&"curb_a"), "lot A keeps its driveway")
	check_false(RoadService.has_curb_plan(&"curb_b"), "only lot B's is gone")
	check_eq(EconomyManager.get_balance_cents(), balance_two + b_charge, "only lot B's charge is refunded")
	check_false(registry.has(b_building), "lot B's shell is gone")
	check_true(registry.has(a_building), "lot A's shell stays")

	check_true(CommandStack.redo(), "redo")
	check_eq(RoadService.get_curb_plan_count(), 2, "both driveways are back")
	check_eq(EconomyManager.get_balance_cents(), balance_two, "at the saved price")
	check_true(CommandStack.undo(), "undo again")
	check_eq(RoadService.get_curb_plan_count(), 1, "the delta undo repeats")
	check_true(RoadService.has_curb_plan(&"curb_a"), "and lot A is still there")

	CommandStack.clear()
	EconomyManager.reset()
	Ids.restore(ids)
	_dispose_city(registry, parcels, terrain)
	_end(net)


func _dispose_city(registry: BuildingRegistry, parcels: ParcelManager, terrain: Node) -> void:
	if terrain != null and is_instance_valid(terrain):
		_dispose(terrain)
	if parcels != null and is_instance_valid(parcels):
		_dispose(parcels)
	if registry != null:
		registry.shutdown()
		registry.free()
