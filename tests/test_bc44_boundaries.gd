extends "res://tests/TestCase.gd"
## BC4.4 — move and reshape drawn parcel lines.
##
## Everything here is deterministic and zoning-only: literal polygons, a fake road
## facade, a fake building registry and the real services. No Building system is
## imported (skills/01 §1). The assertions fail if the staging, the blocking checks,
## the undo, the association/protection data or the save defaults are removed.

const TOOL_ACTION := &"tool:parcel"
const PIXELS_PER_METRE := 4.0

const KIND_MOVE := ParcelBoundaryEdit.KIND_MOVE
const KIND_VERTEX := ParcelBoundaryEdit.KIND_VERTEX
const KIND_EDGE := ParcelBoundaryEdit.KIND_EDGE


## Road facade double: the plan only calls query_edges_in_rect().
class FakeRoads extends RefCounted:
	var edges: Array = []

	func query_edges_in_rect(_rect: Rect2) -> Array:
		return edges

	func get_segment(_segment_id: StringName) -> Resource:
		return null


## One placed building, duck-typed exactly as ParcelBoundaryEdit reads it.
class FakeInstance extends RefCounted:
	var id: StringName = &""
	var footprint: PackedVector2Array = PackedVector2Array()
	var transform := Transform3D.IDENTITY

	func get_footprint_world() -> PackedVector2Array:
		return footprint


## Building registry double. move() counts calls, so "a building keeps its
## transform unless it is independently moved" is observable.
class FakeBuildings extends RefCounted:
	var instances: Dictionary = {}
	var move_calls := 0

	func get_instance(building_id: StringName) -> Object:
		return instances.get(building_id, null)

	func move(_id: StringName, _transform: Transform3D) -> bool:
		move_calls += 1
		return true

	func overlaps_polygon(polygon: PackedVector2Array, _ignore_id: StringName = &"") -> Array:
		var out: Array = []
		for instance in instances.values():
			if ZoneGeom.overlaps(polygon, instance.footprint):
				out.append(instance)
		return out


## Lot-policy facade double for the approved ServiceLocator seam.
class FakePolicy extends RefCounted:
	var calls := 0
	var issues: Array = []

	func evaluate_boundary(_polygon: PackedVector2Array, _parcel: ZoneParcel, _request: Dictionary) -> Dictionary:
		calls += 1
		return {"issues": issues}


var _toasts: Array = []
var _previous_buildings: Object = null
var _previous_policy: Object = null


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	_toasts.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)
	_previous_buildings = ServiceLocator.get_service(&"buildings")
	_previous_policy = ServiceLocator.get_service(&"lot_policy")


## Put the late-bound services back exactly as this file found them, so a fake can
## never leak into another test file in the same process.
func _restore_services() -> void:
	ServiceLocator.unregister(&"buildings")
	if _previous_buildings != null and is_instance_valid(_previous_buildings):
		ServiceLocator.register(&"buildings", _previous_buildings)
	ServiceLocator.unregister(&"lot_policy")
	if _previous_policy != null and is_instance_valid(_previous_policy):
		ServiceLocator.register(&"lot_policy", _previous_policy)
	_previous_buildings = null
	_previous_policy = null


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _record_notice(notice: Dictionary) -> void:
	_toasts.append([int(notice.get("severity", 0)), str(notice.get("text", ""))])


func _toast_contains(text: String) -> bool:
	for entry in _toasts:
		if String(entry[1]).contains(text):
			return true
	return false


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _make_tool(manager: ParcelManager) -> ParcelTool:
	var tool := ParcelTool.new()
	get_tree_root().add_child(tool)
	tool.manager = manager
	return tool


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


# --- geometry and pointer helpers ------------------------------------------

func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _moved(points: PackedVector2Array, delta: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in points:
		out.append(point + delta)
	return out


func _parcel(points: PackedVector2Array, parcel_id: String = "lot_a", zone_value: int = 0, density_value: int = 0) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(parcel_id)
	parcel.zone = zone_value as ZoneParcel.Zone
	parcel.density = density_value
	check_true(parcel.assign_polygon(points, 0.0), "fixture lot '%s' is valid" % parcel_id)
	return parcel


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(pressed: bool, at: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at * PIXELS_PER_METRE
	event.global_position = event.position
	return event


func _press(tool: ParcelTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(true, Vector2(x, z)), _hit(x, z))


func _move(tool: ParcelTool, x: float, z: float) -> bool:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(x, z) * PIXELS_PER_METRE
	event.global_position = event.position
	return tool.handle_pointer(event, _hit(x, z))


func _release(tool: ParcelTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(false, Vector2(x, z)), _hit(x, z))


func _drag(tool: ParcelTool, from: Vector2, to: Vector2) -> bool:
	var consumed := _press(tool, from.x, from.y)
	_move(tool, to.x, to.y)
	return _release(tool, to.x, to.y) or consumed


# --- move, identity and index ----------------------------------------------

func test_plan_move_keeps_identity_zone_and_index() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a", int(ZoneParcel.Zone.COMMERCIAL), 2)
	lot.subdivision_id = &"sub_1"
	lot.set_provenance(ZoneParcel.PROVENANCE_FRONTAGE)
	check_true(manager.add_parcel(lot), "fixture lot registered")
	check_eq(String(manager.parcel_at(Vector2(5, 5)).id), "lot_a", "the index finds the lot first")

	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(30, 0, 20, 20), {"allow_advisories": true})
	check_true(plan != null, "a plan is prepared")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.is_valid(), "the staged move is valid (reason: %s)" % plan.get_reason())
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "staging leaves the polygon intact")
	check_eq(manager.get_revision(), plan.expected_revision, "the plan records the live revision")

	check_true(CommandStack.commit(plan.to_command()), "the move commits")
	var moved := manager.get_parcel(&"lot_a")
	check_eq(moved.get_polygon(), _rect(30, 0, 20, 20), "the polygon moved")
	check_eq(String(moved.id), "lot_a", "the id is preserved")
	check_eq(int(moved.zone), int(ZoneParcel.Zone.COMMERCIAL), "the zone is preserved")
	check_eq(moved.density, 2, "the density is preserved")
	check_eq(String(moved.subdivision_id), "sub_1", "the subdivision is preserved")
	check_eq(String(moved.provenance), "frontage", "the provenance is preserved")
	check_almost(moved.get_area(), 400.0, 0.001, "the cached area follows the polygon")
	check_eq(manager.parcel_at(Vector2(5, 5)), null, "the old centre leaves the index")
	check_eq(String(manager.parcel_at(Vector2(35, 5)).id), "lot_a", "the new centre enters the index")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one undo entry")

	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "undo restores the polygon")
	check_almost(manager.get_parcel(&"lot_a").get_area(), 400.0, 0.001, "and the area")
	check_eq(String(manager.parcel_at(Vector2(5, 5)).id), "lot_a", "undo restores the index")
	check_eq(manager.parcel_at(Vector2(25, 5)), null, "and drops the moved cell")
	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(30, 0, 20, 20), "redo re-applies the move")

	_dispose(manager)
	_restore_services()


func test_tool_stages_a_move_then_one_undo_restores_polygon_and_index() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	manager.add_parcel(lot)
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MOVE
	var selected: Array[StringName] = []
	tool.selection_requested.connect(func(parcel_id: StringName) -> void: selected.append(parcel_id))
	var before := lot.get_polygon()

	check_true(_press(tool, 5, 5), "a press inside the lot is consumed")
	check_eq(selected.size(), 1, "the press selects the lot")
	if selected.size() == 1:
		check_eq(String(selected[0]), "lot_a", "and names it")
	_move(tool, 15, 5)
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the move is staged, not applied")
	check_eq(tool.get_preview_polygon(), _moved(before, Vector2(10, 0)), "the preview shows the staged outline")
	check_true(tool.is_preview_valid(), "the staged outline is valid")
	check_true(tool.is_armed(), "the stroke is armed")
	var preview := tool.get_cost_preview()
	check_eq(int(preview.get("total_cents", -1)), 0, "a boundary edit costs nothing")
	check_true(bool(preview.get("valid", false)), "the preview reports validity")

	var commands: Array = []
	var capture := func(cmd: EditorCommand) -> void: commands.append(cmd)
	EventBus.command_committed.connect(capture)
	check_true(_release(tool, 15, 5), "the release is consumed")
	EventBus.command_committed.disconnect(capture)
	check_eq(commands.size(), 1, "the move commits one command")
	if commands.size() == 1:
		var data: Dictionary = (commands[0] as EditorCommand).to_dict()
		check_eq(String(data.get("edit", "")), "move", "a whole-lot drag serializes as move")
		check_true(
			(commands[0] as EditorCommand).get_description().begins_with("Move lot"),
			"the undo row names the move"
		)
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _moved(before, Vector2(10, 0)), "the release commits the move")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one undo entry")
	check_eq(String(manager.parcel_at(Vector2(15, 5)).id), "lot_a", "the index moved with the polygon")
	check_eq(manager.parcel_at(Vector2(5, 5)), null, "the old cell is free")
	check_false(tool.is_armed(), "the stroke is over")

	check_true(CommandStack.undo(), "one undo")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "undo restores the polygon")
	check_eq(String(manager.parcel_at(Vector2(5, 5)).id), "lot_a", "undo restores the index")

	_dispose(tool)
	_dispose(manager)
	_restore_services()


func test_cancel_leaves_the_polygon_intact() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	manager.add_parcel(lot)
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MOVE
	var before := lot.get_polygon()

	_press(tool, 5, 5)
	_move(tool, 15, 5)
	check_ne(tool.get_preview_polygon(), before, "the preview is staged")
	tool.cancel()
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "cancel leaves the live polygon intact")
	check_eq(tool.get_preview_polygon(), PackedVector2Array(), "cancel drops the preview")
	check_false(tool.is_armed(), "nothing stays armed")
	check_eq(CommandStack.get_undo_count(), 0, "cancel commits nothing")

	_dispose(tool)
	_dispose(manager)
	_restore_services()


# --- vertex and edge reshape ------------------------------------------------

func test_tool_reshapes_a_corner_and_an_edge() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	manager.add_parcel(lot)
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.RESHAPE
	var before := lot.get_polygon()

	# A corner handle sits on a vertex. The pointer snaps to the grid, so land on it.
	_press(tool, 0.4, 0.4)
	_move(tool, -4, -4)
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the corner drag is staged")
	check_eq(tool.get_preview_polygon(), PackedVector2Array([
		Vector2(-4, -4), Vector2(20, 0), Vector2(20, 20), Vector2(0, 20)
	]), "the preview moves exactly one corner")
	_release(tool, -4, -4)
	var reshaped := manager.get_parcel(&"lot_a").get_polygon()
	check_true(reshaped.has(Vector2(-4, -4)), "the corner moved to the pointer")
	check_eq(String(manager.get_parcel(&"lot_a").id), "lot_a", "the id is still stable")
	check_true(manager.get_parcel(&"lot_a").get_area() > 400.0, "the lot grew")

	check_true(CommandStack.undo(), "undo the corner")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the corner undo restores the outline")

	# An edge handle sits at an edge midpoint and slides both endpoints, keeping the
	# edge vector. Top edge: (20,20) -> (0,20), midpoint (10,20).
	_press(tool, 10, 20)
	_move(tool, 10, 26)
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the edge drag is staged")
	_release(tool, 10, 26)
	var slid := manager.get_parcel(&"lot_a").get_polygon()
	check_true(slid.has(Vector2(20, 26)) and slid.has(Vector2(0, 26)), "both edge endpoints moved")
	check_false(slid.has(Vector2(20, 20)), "the old edge is gone")
	check_almost(manager.get_parcel(&"lot_a").get_area(), 520.0, 0.001, "the edge kept its length")
	check_true(CommandStack.undo(), "undo the edge")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the edge undo restores the outline")

	_dispose(tool)
	_dispose(manager)
	_restore_services()


# --- topology, neighbours and roads ----------------------------------------

func test_invalid_topology_and_span_are_blocking() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), "lot_a"))
	manager.add_parcel(_parcel(_rect(40, 0, 20, 20), "lot_b"))

	var bow_tie := PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])
	var broken := ParcelBoundaryEdit.prepare(manager, &"lot_a", bow_tie, {"allow_advisories": true})
	check_true(broken != null, "a plan is built for invalid geometry")
	if broken != null:
		check_true(broken.has_code(BuildingLotPolicy.CODE_INVALID_GEOMETRY), "a bow-tie is invalid geometry")
		check_false(broken.is_valid(), "invalid topology blocks")
		check_false(CommandStack.commit(broken.to_command()), "the command refuses")
		check_eq(CommandStack.get_undo_count(), 0, "a refused command is not pushed")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "the lot is untouched")
		check_true(_toast_contains("valid closed shape"), "the refusal explains itself")

	var tiny := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(0, 0, 4, 4), {"allow_advisories": true})
	check_true(tiny != null, "a plan is built for a tiny lot")
	if tiny != null:
		check_true(tiny.has_code(BuildingLotPolicy.CODE_LOT_TOO_SMALL), "under 20 m² is refused")
		check_false(tiny.is_valid(), "the lot floor blocks")

	var beyond := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(190, 0, 20, 20), {"allow_advisories": true})
	check_true(beyond != null, "a plan is built outside the district")
	if beyond != null:
		check_true(beyond.has_code(BuildingLotPolicy.CODE_OUTSIDE_DISTRICT), "past x = 200 is outside")
		check_false(beyond.is_valid(), "the district edge blocks")

	var overlap := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(35, 0, 20, 20), {"allow_advisories": true})
	check_true(overlap != null, "a plan is built over the neighbour")
	if overlap != null:
		check_true(overlap.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL), "overlapping lot_b is reported")
		check_false(overlap.is_valid(), "a neighbour overlap blocks")
		check_false(CommandStack.commit(overlap.to_command()), "the overlap command refuses")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "the lot survives the refusal")
		check_true(_toast_contains("neighboring lot"), "the refusal names the neighbour")

	# Sharing an edge is a normal neighbour, not an overlap.
	var touching := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(20, 0, 20, 20), {"allow_advisories": true})
	check_true(touching != null, "a plan is built on the shared edge")
	if touching != null:
		check_false(touching.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL), "a shared edge is not an overlap")
		check_true(touching.is_valid(), "the touching move is valid")
		check_true(CommandStack.commit(touching.to_command()), "and it commits")
		check_eq(String(manager.parcel_at(Vector2(25, 5)).id), "lot_a", "the index follows the edge move")

	_dispose(manager)
	_restore_services()


func test_road_body_blocks_and_access_is_advisory() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(10, 10, 20, 20), "lot_a"))
	var roads := FakeRoads.new()
	roads.edges = [
		{"segment_id": &"seg_1", "a": Vector2(0, 0), "b": Vector2(60, 0), "side": 1, "half_width": 5.0},
	]
	var options := {"allow_advisories": true, "road_service": roads}

	var on_road := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, -4, 20, 20), options)
	check_true(on_road != null, "a plan is built on the road")
	if on_road != null:
		check_true(on_road.has_code(BuildingLotPolicy.CODE_OVERLAPS_ROAD), "covering asphalt is reported")
		check_false(on_road.is_valid(), "the road body blocks")
		check_false(CommandStack.commit(on_road.to_command()), "and the commit refuses")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(10, 10, 20, 20), "the lot is untouched")

	var clear := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 1, 20, 20), options)
	check_true(clear != null, "a plan is built clear of the curb")
	if clear != null:
		check_false(clear.has_code(BuildingLotPolicy.CODE_OVERLAPS_ROAD), "1 m clear of the curb is legal")
		check_true(clear.is_valid(), "the clear move is valid")
		check_false(clear.has_code(BuildingLotPolicy.CODE_NO_SITE_ACCESS), "and it keeps its frontage")

	# A lot drawn far from the only street: access is a warning, never a block.
	var far := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 60, 20, 20), {
		"allow_advisories": true,
		"road_service": roads,
	})
	check_true(far != null, "a plan is built far from the street")
	if far != null:
		check_true(far.has_code(BuildingLotPolicy.CODE_NO_SITE_ACCESS), "lost frontage is an advisory")
		check_true(far.is_valid(), "an advisory never blocks the direct drag")
		check_true(far.has_code(BuildingLotPolicy.CODE_NO_SITE_ACCESS), "the code is the policy's stable one")
		check_eq(StringName(far.advisory[0].get("severity", &"")), BuildingLotPolicy.SEVERITY_ADVISORY, "and its severity is advisory")

	_dispose(manager)
	_restore_services()


func test_overridable_advisories_gate_the_composite_caller() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(10, 10, 20, 20), "lot_a"))
	var roads := FakeRoads.new()
	roads.edges = [
		{"segment_id": &"seg_far", "a": Vector2(-50, -50), "b": Vector2(-50, 50), "side": 1, "half_width": 5.0},
	]

	# No allow_advisories: the future composite lot command must acknowledge first.
	var strict := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 30, 20, 20), {"road_service": roads})
	check_true(strict != null, "a strict plan is prepared")
	if strict == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(strict.is_valid(), "the geometry is usable")
	check_false(strict.can_apply(), "an unacknowledged advisory stops can_apply")
	check_eq(strict.unacknowledged.size(), 1, "one advisory waits for the player")
	check_false(strict.apply(), "and apply() refuses")
	strict.acknowledge([BuildingLotPolicy.CODE_NO_SITE_ACCESS])
	check_true(strict.can_apply(), "acknowledging opens the gate")
	check_true(strict.apply(), "and apply() now changes the lot")
	check_true(strict.revert(), "revert puts it back")

	# A different code acknowledges nothing.
	var other := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 30, 20, 20), {"road_service": roads})
	check_true(other != null, "a second strict plan is prepared")
	if other != null:
		other.acknowledge([BuildingLotPolicy.CODE_HEIGHT_LIMIT])
		check_false(other.can_apply(), "acknowledging a code that was not raised changes nothing")

	_dispose(manager)
	_restore_services()


# --- stale plans ------------------------------------------------------------

func test_stale_plan_fails_cleanly() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), "lot_a"))
	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 0, 20, 20), {"allow_advisories": true})
	check_true(plan != null, "a staged plan exists")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.is_valid(), "the staged plan is valid")

	# Somebody else moves the lot between staging and apply.
	check_true(manager.apply_boundary_polygon(&"lot_a", _rect(0, 5, 20, 20)), "a newer edit lands")
	check_false(plan.apply(), "the stale plan refuses")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 5, 20, 20), "the newer outline survives")
	check_false(plan.to_command().execute(), "a stale command refuses without pushing")
	check_eq(CommandStack.get_undo_count(), 0, "nothing entered the stack")

	# A stale expected revision is caught by the shared policy before apply.
	var stale_revision := ParcelBoundaryEdit.prepare(
		manager,
		&"lot_a",
		_rect(0, 15, 20, 20),
		{"allow_advisories": true, "expected_revision": manager.get_revision() - 5}
	)
	check_true(stale_revision != null, "a plan with an old revision exists")
	if stale_revision != null:
		check_true(stale_revision.has_code(BuildingLotPolicy.CODE_STALE_TARGET), "the policy reports stale_target")
		check_false(stale_revision.is_valid(), "and it blocks")

	# A removed target is stale too, and returns a plan rather than null.
	manager.remove_parcel(&"lot_a")
	var gone := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(0, 0, 20, 20), {"allow_advisories": true})
	check_true(gone != null, "a plan for a removed lot still comes back")
	if gone != null:
		check_true(gone.has_code(BuildingLotPolicy.CODE_STALE_TARGET), "a removed lot is a stale target")
		check_false(gone.apply(), "and cannot apply")

	_dispose(manager)
	_restore_services()


# --- occupancy, protection and building transforms -------------------------

func test_association_protection_and_transform_survive_a_move() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a", int(ZoneParcel.Zone.COMMERCIAL), 1)
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	check_true(lot.assign_building(&"bld_b", false), "second building associated")
	manager.add_parcel(lot)
	check_true(lot.is_locked(), "a manual building locks the lot")
	check_eq(lot.get_building_ids().size(), 2, "both buildings are associated")

	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(4, 4, 6, 6)
	first.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(5, 3, 5))
	var second := FakeInstance.new()
	second.id = &"bld_b"
	second.footprint = _rect(12, 12, 4, 4)
	second.transform = Transform3D(Basis.IDENTITY, Vector3(13, 1, 13))
	buildings.instances[&"bld_a"] = first
	buildings.instances[&"bld_b"] = second
	ServiceLocator.register(&"buildings", buildings)
	var first_transform := first.transform
	var second_transform := second.transform

	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(10, 0, 20, 20), {"allow_advisories": true})
	check_true(plan != null, "the occupied lot stages")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.has_code(BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "a building left outside the lot warns")
	check_true(plan.is_valid(), "the warning is not blocking")
	check_false(plan.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL), "the buildings stay in free land")
	check_true(CommandStack.commit(plan.to_command()), "the direct drag commits with the warning")
	check_eq(buildings.move_calls, 0, "no building was moved")
	check_eq(first.transform, first_transform, "building A keeps its transform")
	check_eq(second.transform, second_transform, "building B keeps its transform")
	check_eq(lot.get_building_ids(), [&"bld_a", &"bld_b"], "associations survive the boundary edit")
	check_true(lot.is_locked(), "the lock survives the boundary edit")

	# Releasing the last protected manual building unlocks; another keeps it.
	check_true(manager.release_building(&"lot_a", &"bld_a"), "release the manual building")
	check_false(lot.is_locked(), "no protected building remains, so the lot unlocks")
	check_true(manager.assign_building(&"lot_a", &"bld_a", true), "re-associate A as manual")
	check_true(manager.assign_building(&"lot_a", &"bld_b", true), "B becomes manual too")
	check_true(lot.is_locked(), "two protected buildings lock the lot")
	check_true(manager.release_building(&"lot_a", &"bld_a"), "release A only")
	check_true(lot.is_locked(), "B still protects the lot")
	check_true(manager.release_building(&"lot_a", &"bld_b"), "release B")
	check_false(lot.is_locked(), "the last protected building releases the lock")
	check_eq(manager.get_parcels_for_building(&"bld_b").size(), 0, "a released building names no lot")

	_dispose(manager)
	_restore_services()


# --- save and load ----------------------------------------------------------

func test_protection_and_provenance_load_on_new_and_old_saves() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_new")
	lot.set_provenance(ZoneParcel.PROVENANCE_FRONTAGE)
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	check_true(lot.assign_building(&"bld_b", false), "second building associated")
	manager.add_parcel(lot)
	var state := manager.save_state()
	check_eq(int(state.get("save_version", 0)), 2, "the new section is v2")
	var row: Dictionary = (state.get("parcels", []) as Array)[0]
	check_true(bool(row.get("locked", false)), "the row carries the lock")
	check_eq(String(row.get("provenance", "")), "frontage", "and the provenance")
	_dispose(manager)

	var loaded := _make_manager()
	check_eq(loaded.load_state(state), OK, "the new save loads")
	var copy := loaded.get_parcel(&"lot_new")
	check_true(copy != null, "the lot is back")
	if copy != null:
		check_true(copy.is_locked(), "the lock survives")
		check_eq(String(copy.provenance), "frontage", "the provenance survives")
		check_eq(copy.get_building_ids(), [&"bld_a", &"bld_b"], "the association survives")
		check_eq(copy.get_protected_building_ids(), [&"bld_a"], "the protected subset survives")
		check_eq(copy.get_polygon(), _rect(0, 0, 20, 20), "the polygon survives")
	check_eq(loaded.save_state(), state, "save -> load -> save is unchanged")
	_dispose(loaded)

	# A v1 section: no version, no association keys. Defaults, not guesses.
	var legacy_manager := _make_manager()
	var legacy_state := {
		"parcels": [
			{
				"id": "lot_old",
				"polygon": _rect(0, 0, 20, 20),
				"zone": int(ZoneParcel.Zone.RESIDENTIAL),
				"subdivision_id": "",
				"density": 1,
			},
		],
	}
	check_eq(legacy_manager.load_state(legacy_state), OK, "a v1 section loads")
	var legacy := legacy_manager.get_parcel(&"lot_old")
	check_true(legacy != null, "the old lot is back")
	if legacy != null:
		check_false(legacy.is_locked(), "an old lot is unprotected")
		check_eq(String(legacy.provenance), "legacy", "its origin is unknown, not drawn")
		check_true(legacy.get_building_ids().is_empty(), "no association is invented")
		check_eq(legacy.density, 1, "the old fields still load")
	check_eq(int(legacy_manager.save_state().get("save_version", 0)), 2, "the next save is v2")
	_dispose(legacy_manager)

	# A hand-edited or future section: a protected id without an association is
	# dropped, and a protected list keeps the lock honest.
	var repair := _make_manager()
	repair.load_state({
		"save_version": 2,
		"parcels": [
			{
				"id": "lot_r",
				"polygon": _rect(0, 0, 20, 20),
				"locked": false,
				"protected_building_ids": ["bld_x"],
			},
		],
	})
	var repaired := repair.get_parcel(&"lot_r")
	check_true(repaired != null, "the repaired lot loads")
	if repaired != null:
		check_true(repaired.get_building_ids().is_empty(), "a stray protected id is dropped")
		check_false(repaired.is_locked(), "and it does not lock the lot")
	_dispose(repair)
	_restore_services()


# --- command discipline and the policy seam --------------------------------

func test_boundary_command_commits_once_and_apply_never_pushes() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), "lot_a"))
	var committed: Array = []
	var receive := func(cmd: EditorCommand) -> void: committed.append(cmd)
	EventBus.command_committed.connect(receive)

	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(0, 10, 20, 20), {"allow_advisories": true})
	check_true(plan != null, "the plan is prepared")
	if plan == null:
		EventBus.command_committed.disconnect(receive)
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.apply(), "apply() changes the lot without the stack")
	check_eq(CommandStack.get_undo_count(), 0, "a direct apply never pushes")
	check_true(plan.revert(), "revert() restores without the stack")
	check_eq(CommandStack.get_undo_count(), 0, "a direct revert never pushes")

	check_true(CommandStack.commit(plan.to_command()), "the command commits")
	check_eq(committed.size(), 1, "exactly one command_committed for one gesture")
	check_eq(CommandStack.get_undo_count(), 1, "exactly one undo entry")
	check_false(CommandStack.is_executing, "the stack is idle after the commit")
	check_eq((plan.to_dict() as Dictionary).get("kind", ""), "parcel_boundary", "the command serializes a stable kind")
	check_eq((plan.to_dict() as Dictionary).get("cost_cents", -1), 0, "and costs nothing")
	EventBus.command_committed.disconnect(receive)
	_dispose(manager)
	_restore_services()


func test_lot_policy_seam_is_used_and_tolerates_absence() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), "lot_a"))
	var facade := BuildingLotPolicy.LotPolicyService.new()
	ServiceLocator.register(&"lot_policy", facade)
	var real := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(5, 0, 20, 20), {"allow_advisories": true})
	check_true(real != null, "the registered facade answers a plan")
	if real != null:
		check_true(real.is_valid(), "the real facade accepts a clean move")

	ServiceLocator.unregister(&"lot_policy", facade)
	var fake := FakePolicy.new()
	fake.issues = [BuildingLotPolicy.make_issue(&"probe_code", BuildingLotPolicy.SEVERITY_BLOCKING, "probe", &"lot_a", &"parcel")]
	ServiceLocator.register(&"lot_policy", fake)
	var probed := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(2, 2, 16, 16), {"allow_advisories": true})
	check_true(probed != null, "the fake facade answers a plan")
	check_eq(fake.calls, 1, "the plan called the registered facade once")
	if probed != null:
		check_true(probed.has_code(&"probe_code"), "the facade's issues reach the plan")
		check_false(probed.is_valid(), "and a blocking probe refuses")

	ServiceLocator.unregister(&"lot_policy", fake)
	var fallback := ParcelBoundaryEdit.prepare(manager, &"lot_a", _rect(2, 2, 16, 16), {"allow_advisories": true})
	check_true(fallback != null, "with no facade the plan still prepares")
	if fallback != null:
		check_true(fallback.is_valid(), "the pure statics answer the same way")

	_dispose(manager)
	_restore_services()


# --- the ordinary Lots entry -----------------------------------------------

func test_lots_entry_still_arms_the_parcel_tool_with_edit_modes() -> void:
	_begin()
	check_eq(String(ParcelRoot.TOOL_ACTION), "tool:parcel", "the Build sheet's Lots action reaches ParcelRoot")
	check_eq(String(TOOL_ACTION), "tool:parcel", "the action id the HUD composes")
	var tool := ParcelTool.new()
	check_eq(String(tool.tool_id), "parcel", "the tool id the HUD derives the action from")
	check_eq(String(tool.display_name), "Lots", "the tile label matches the tool")
	var specs := tool.get_option_specs()
	check_true(not specs.is_empty(), "the tool publishes options for the generic bar")
	if not specs.is_empty():
		check_eq(StringName(specs[0].id), &"mode", "mode is the first option")
		check_eq(specs[0].options.size(), ParcelTool.MODE_OPTIONS.size(), "every mode is offered")
		check_true(specs[0].options.has("Move"), "Move is offered")
		check_true(specs[0].options.has("Reshape"), "Reshape is offered")
	tool.free()
	_restore_services()


func test_click_in_move_selects_without_an_undo() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	manager.add_parcel(lot)
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MOVE
	var selected: Array[StringName] = []
	tool.selection_requested.connect(func(parcel_id: StringName) -> void: selected.append(parcel_id))
	var revision := manager.get_revision()

	check_true(_press(tool, 5, 5), "a click on the lot is consumed")
	check_true(_release(tool, 5, 5), "and the release is consumed")
	check_eq(CommandStack.get_undo_count(), 0, "a click writes no undo entry")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "and leaves the outline intact")
	check_eq(manager.get_revision(), revision, "and does not bump the revision")
	check_false(tool.is_armed(), "no stroke is left armed")
	check_eq(selected.size(), 1, "the click still selects the lot")

	# The same press point still starts a real drag after the click.
	check_true(_drag(tool, Vector2(5, 5), Vector2(15, 5)), "the click did not break dragging")
	check_eq(CommandStack.get_undo_count(), 1, "a real drag is one undo entry")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _moved(_rect(0, 0, 20, 20), Vector2(10, 0)), "and it moves")

	_dispose(tool)
	_dispose(manager)
	_restore_services()


func test_neighbour_building_blocks_the_new_outline() -> void:
	_begin()
	var manager := _make_manager()
	manager.add_parcel(_parcel(_rect(0, 0, 20, 20), "lot_a"))
	var buildings := FakeBuildings.new()
	var neighbour := FakeInstance.new()
	neighbour.id = &"bld_n"
	neighbour.footprint = _rect(20, 4, 6, 6)
	buildings.instances[&"bld_n"] = neighbour
	ServiceLocator.register(&"buildings", buildings)

	var plan := ParcelBoundaryEdit.prepare(
		manager, &"lot_a", _rect(6, 0, 20, 20), {"allow_advisories": true}
	)
	check_true(plan != null, "the overlapping move stages")
	if plan != null:
		check_true(
			plan.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_BUILDING),
			"a neighbour building blocks the outline"
		)
		check_false(
			plan.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL),
			"no neighbour lot is involved"
		)
		check_false(plan.is_valid(), "the plan is refused")
		check_false(plan.apply(), "and cannot apply")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), _rect(0, 0, 20, 20), "the live outline is intact")

	_dispose(manager)
	_restore_services()
# --- canonical staging (BC4 review D3) --------------------------------------

func test_clockwise_and_cleaned_proposals_commit_and_undo() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	manager.add_parcel(lot)
	var before := lot.get_polygon()

	var clockwise := PackedVector2Array([
		Vector2(10, 10), Vector2(10, 30), Vector2(30, 30), Vector2(30, 10),
	])
	check_true(Geom2D.signed_area(clockwise) < 0.0, "the fixture proposal runs clockwise")
	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", clockwise, {"allow_advisories": true})
	check_true(plan != null, "a clockwise plan is prepared")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.is_valid(), "the clockwise square is a valid lot (reason: %s)" % plan.get_reason())
	var staged := plan.get_after_polygon()
	check_true(Geom2D.signed_area(staged) > 0.0, "the staged outline is normalised to CCW")
	check_almost(ZoneGeom.area(staged), 400.0, 0.001, "the staged outline is the same square")
	check_eq(manager.get_revision(), plan.expected_revision, "staging writes nothing")
	check_true(CommandStack.commit(plan.to_command()), "the clockwise move commits")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), staged, "the stored array equals the staged array")
	check_true(CommandStack.undo(), "the clockwise move undoes")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "undo restores the outline exactly")
	check_true(CommandStack.redo(), "redo re-applies it")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), staged, "redo stores the same array")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one undo entry")

	# A vertex inside the 0.05 m keep-out is cleaned before staging, never recorded raw.
	var sliver := PackedVector2Array([
		Vector2(30, 0), Vector2(30.01, 0), Vector2(50, 0), Vector2(50, 20), Vector2(30, 20),
	])
	var cleaned := ParcelBoundaryEdit.prepare(manager, &"lot_a", sliver, {"allow_advisories": true})
	check_true(cleaned != null, "a plan for the sliver proposal is prepared")
	if cleaned != null:
		check_eq(cleaned.get_after_polygon(), _rect(30, 0, 20, 20), "the sliver vertex is cleaned before staging")
		check_true(cleaned.is_valid(), "the cleaned outline is valid (reason: %s)" % cleaned.get_reason())
		check_true(CommandStack.commit(cleaned.to_command()), "the cleaned proposal commits")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), cleaned.get_after_polygon(), "and stores the cleaned array")
		check_true(CommandStack.undo(), "and undoes")
		check_eq(manager.get_parcel(&"lot_a").get_polygon(), staged, "the previous outline returns exactly")
		check_eq(CommandStack.get_undo_count(), 1, "the undo left the first entry in place")

	_dispose(manager)
	_restore_services()


# --- refused manager writes (BC4 review D5) ---------------------------------

func test_refused_manager_apply_changes_nothing() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	manager.add_parcel(lot)
	var revision := manager.get_revision()

	var changes: Array = []
	var capture := func(parcel_id: StringName) -> void: changes.append(parcel_id)
	EventBus.parcel_changed.connect(capture)

	# The review's repro: 0.005 m², under the manager's own floor.
	var triangle := PackedVector2Array([Vector2(0, 0), Vector2(0.1, 0), Vector2(0, 0.1)])
	check_false(manager.apply_boundary_polygon(&"lot_a", triangle), "a sub-floor outline is refused")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "the refused write leaves the outline intact")
	check_eq(manager.get_revision(), revision, "and bumps no revision")
	check_eq(changes.size(), 0, "and emits no parcel_changed")
	check_eq(String(manager.parcel_at(Vector2(5, 5)).id), "lot_a", "the index still finds the old outline")
	check_true(lot.is_locked(), "the protection survives the refusal")
	check_eq(lot.get_building_ids(), [&"bld_a"], "so does the association")

	var bow_tie := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10),
	])
	check_false(manager.apply_boundary_polygon(&"lot_a", bow_tie), "a self-intersecting outline is refused")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "the outline is still intact")
	check_eq(manager.get_revision(), revision, "still no revision")
	check_eq(changes.size(), 0, "still no signal")

	# A legal write still lands, and the clockwise form is stored canonical.
	check_true(manager.apply_boundary_polygon(&"lot_a", PackedVector2Array([
		Vector2(10, 10), Vector2(10, 30), Vector2(30, 30), Vector2(30, 10),
	])), "a legal clockwise write lands")
	check_true(Geom2D.signed_area(lot.get_polygon()) > 0.0, "the manager stores a CCW outline")
	check_eq(manager.get_revision(), revision + 1, "one successful write is one revision step")
	check_eq(changes.size(), 1, "and one signal")

	EventBus.parcel_changed.disconnect(capture)
	_dispose(manager)
	_restore_services()


# --- live dependency re-check (BC4 review D4) -------------------------------

func test_a_building_moved_after_staging_invalidates_the_edit() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	manager.add_parcel(lot)
	manager.add_parcel(_parcel(_rect(40, 0, 20, 20), "lot_b"))
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(8, 4, 6, 6)
	first.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(5, 3, 5))
	buildings.instances[&"bld_a"] = first
	ServiceLocator.register(&"buildings", buildings)
	var transform := first.transform
	var before := lot.get_polygon()
	var proposal := _moved(_rect(0, 0, 20, 20), Vector2(5, 0))

	var plan := ParcelBoundaryEdit.prepare(manager, &"lot_a", proposal, {"allow_advisories": true})
	check_true(plan != null, "the occupied move stages")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.is_valid(), "the staged move is legal while the building sits inside it")
	var staged_revision := manager.get_revision()

	# BC5.1's composite moves the building after staging. No parcel revision changes.
	first.footprint = _rect(38, 2, 6, 6)
	check_eq(manager.get_revision(), staged_revision, "moving a building bumps no parcel revision")
	var fresh := ParcelBoundaryEdit.prepare(manager, &"lot_a", proposal, {"allow_advisories": true})
	check_true(fresh != null, "a fresh plan is prepared for the same outline")
	if fresh != null:
		check_true(
			fresh.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL),
			"a fresh plan sees the building on the neighbour lot"
		)
		check_false(fresh.is_valid(), "and blocks")

	check_false(plan.apply(), "the plan staged before the move refuses instead of writing")
	check_eq(lot.get_polygon(), before, "the lot outline is untouched")
	check_eq(manager.get_revision(), staged_revision, "the refusal changes no revision")
	check_eq(buildings.move_calls, 0, "the edit never moves a building")
	check_eq(first.transform, transform, "the building keeps the transform the composite gave it")
	check_true(
		plan.has_code(BuildingLotPolicy.CODE_OVERLAPS_NEIGHBOR_PARCEL),
		"the refusal names the fresh obstruction"
	)
	check_true(plan.get_reason().contains("neighboring lot"), "and explains it to the caller")
	check_false(plan.is_applied(), "a refused plan is not applied")

	# The re-check follows the live world: moving the building back reopens the gate.
	first.footprint = _rect(8, 4, 6, 6)
	check_true(plan.apply(), "the same plan applies once the obstruction is gone")
	check_eq(lot.get_polygon(), plan.get_after_polygon(), "and writes the staged outline")
	check_true(lot.is_locked(), "the protection survives the stale round trip")
	check_eq(lot.get_building_ids(), [&"bld_a"], "so does the association")
	check_true(plan.revert(), "revert puts the old outline back")

	_dispose(manager)
	_restore_services()


# --- strict advisories after a refresh --------------------------------------

func test_strict_acknowledgement_is_exact_after_a_live_refresh() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", false), "the occupied lot is associated")
	manager.add_parcel(lot)
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(12, 12, 4, 4)
	buildings.instances[&"bld_a"] = first
	ServiceLocator.register(&"buildings", buildings)
	var roads := FakeRoads.new()
	roads.edges = [
		{"segment_id": &"seg_near", "a": Vector2(-5, -5), "b": Vector2(-5, 25), "side": 1, "half_width": 3.0},
	]

	var plan := ParcelBoundaryEdit.prepare(
		manager, &"lot_a", _rect(10, 0, 20, 20), {"road_service": roads}
	)
	check_true(plan != null, "a strict plan is prepared")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.is_valid(), "the staged outline is legal")
	check_true(plan.can_apply(), "nothing needs an acknowledgement yet")
	check_true(plan.get_acknowledged().is_empty(), "the plan starts with no acknowledgements")

	# The building leaves the new outline after staging: a fresh advisory appears.
	first.footprint = _rect(2, 12, 4, 4)
	check_false(plan.apply(), "apply re-evaluates and refuses the new advisory")
	check_true(plan.has_code(BuildingLotPolicy.CODE_OUTSIDE_PARCEL), "the new advisory is recorded")
	check_eq(plan.advisory.size(), 1, "exactly one advisory is pending")
	check_eq(plan.unacknowledged.size(), 1, "and it is unacknowledged")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "the refusal writes nothing")

	plan.acknowledge([BuildingLotPolicy.CODE_OUTSIDE_PARCEL])
	check_eq(plan.unacknowledged.size(), 0, "acknowledging the raised code clears it")
	check_true(plan.can_apply(), "and opens the gate")
	check_true(plan.apply(), "the acknowledged plan applies")
	check_eq(lot.get_polygon(), plan.get_after_polygon(), "and writes the staged outline")
	check_true(plan.revert(), "revert restores the old outline")

	_dispose(manager)
	_restore_services()


# --- the real Lots path -----------------------------------------------------

func test_tool_move_and_reshape_keep_building_identity_and_transforms() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a", int(ZoneParcel.Zone.COMMERCIAL), 2)
	lot.subdivision_id = &"sub_1"
	lot.set_provenance(ZoneParcel.PROVENANCE_FRONTAGE)
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	manager.add_parcel(lot)
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(4, 4, 6, 6)
	first.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3(5, 3, 5))
	buildings.instances[&"bld_a"] = first
	ServiceLocator.register(&"buildings", buildings)
	var transform := first.transform
	var tool := _make_tool(manager)
	var before := lot.get_polygon()

	tool.mode = ParcelTool.Mode.MOVE
	check_true(_drag(tool, Vector2(5, 5), Vector2(7, 5)), "a real Lots move drag commits")
	var moved := manager.get_parcel(&"lot_a")
	check_eq(moved.get_polygon(), _moved(before, Vector2(2, 0)), "the move writes the dragged outline")
	check_eq(first.transform, transform, "the move leaves the building transform alone")
	check_eq(buildings.move_calls, 0, "the tool never moves a building")
	check_eq(String(moved.id), "lot_a", "the id survives the move")
	check_eq(int(moved.zone), int(ZoneParcel.Zone.COMMERCIAL), "the zone survives")
	check_eq(moved.density, 2, "the density survives")
	check_eq(String(moved.subdivision_id), "sub_1", "the subdivision survives")
	check_eq(String(moved.provenance), "frontage", "the provenance survives")
	check_eq(moved.get_building_ids(), [&"bld_a"], "the association survives")
	check_true(moved.is_locked(), "the protection survives")
	check_eq(manager.get_parcels_for_building(&"bld_a").size(), 1, "BC5.3 still finds the lot by building")
	check_eq(String(manager.parcel_at(Vector2(12, 12)).id), "lot_a", "the index follows the move")

	tool.mode = ParcelTool.Mode.RESHAPE
	check_true(_drag(tool, Vector2(2.4, 0.4), Vector2(-2, -4)), "a real Lots corner drag commits")
	var reshaped := manager.get_parcel(&"lot_a")
	check_true(reshaped.get_polygon().has(Vector2(-2, -4)), "the corner moved to the pointer")
	check_almost(reshaped.get_area(), 480.0, 0.001, "the reshaped lot has the expected area")
	check_eq(first.transform, transform, "the reshape leaves the building transform alone")
	check_eq(buildings.move_calls, 0, "and still moves no building")
	check_eq(String(reshaped.id), "lot_a", "the id survives the reshape")
	check_eq(reshaped.get_building_ids(), [&"bld_a"], "the association survives the reshape")
	check_true(reshaped.is_locked(), "the protection survives the reshape")
	check_eq(CommandStack.get_undo_count(), 2, "two gestures are two undo entries")

	check_true(CommandStack.undo(), "undo the reshape")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), _moved(before, Vector2(2, 0)), "the move outline is back")
	check_true(CommandStack.undo(), "undo the move")
	check_eq(manager.get_parcel(&"lot_a").get_polygon(), before, "the original outline is back")
	check_eq(first.transform, transform, "both undos leave the building transform alone")
	check_eq(manager.get_parcel(&"lot_a").get_building_ids(), [&"bld_a"], "and the association")
	check_true(manager.get_parcel(&"lot_a").is_locked(), "and the protection")

	_dispose(tool)
	_dispose(manager)
	_restore_services()


func test_tool_release_refuses_a_building_moved_onto_a_neighbour() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	manager.add_parcel(lot)
	manager.add_parcel(_parcel(_rect(40, 0, 20, 20), "lot_b"))
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(4, 4, 6, 6)
	buildings.instances[&"bld_a"] = first
	ServiceLocator.register(&"buildings", buildings)
	var tool := _make_tool(manager)
	tool.mode = ParcelTool.Mode.MOVE
	var revision := manager.get_revision()

	check_true(_press(tool, 5, 5), "the lot is pressed")
	_move(tool, 7, 5)
	check_true(tool.is_preview_valid(), "the staged preview is legal")
	# Another system moves the building onto lot_b between press and release. No
	# parcel revision changes, so only a fresh fit check can see it.
	first.footprint = _rect(38, 2, 6, 6)
	check_true(_release(tool, 7, 5), "the release is consumed")
	check_eq(CommandStack.get_undo_count(), 0, "the stale gesture pushes no undo entry")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "and writes no outline")
	check_eq(manager.get_revision(), revision, "and bumps no revision")
	check_true(_toast_contains("neighboring lot"), "the refusal names the neighbour")
	check_false(tool.is_armed(), "the stroke is dropped")
	check_eq(first.transform, Transform3D.IDENTITY, "the obstruction is never fixed by moving a building")

	_dispose(tool)
	_dispose(manager)
	_restore_services()
# --- acknowledgement exactness and the composite seam -----------------------

## One composite-group member. `refuse` makes execute() fail; the hooks move a fake
## building so the group's rollback is observable.
class FakeMember extends EditorCommand:
	var refuse := false
	var on_execute: Callable = Callable()
	var on_undo: Callable = Callable()

	func _init(p_refuse: bool = false) -> void:
		super(&"fake_member", 0)
		refuse = p_refuse

	func execute() -> bool:
		if refuse:
			return false
		if on_execute.is_valid():
			on_execute.call()
		return true

	func undo() -> bool:
		if on_undo.is_valid():
			on_undo.call()
		return true


func test_an_acknowledgement_covers_its_target_not_the_whole_code() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", false), "first building associated")
	check_true(lot.assign_building(&"bld_b", false), "second building associated")
	manager.add_parcel(lot)
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(12, 4, 4, 4)
	var second := FakeInstance.new()
	second.id = &"bld_b"
	second.footprint = _rect(20, 4, 4, 4)
	buildings.instances[&"bld_a"] = first
	buildings.instances[&"bld_b"] = second
	ServiceLocator.register(&"buildings", buildings)
	var roads := FakeRoads.new()
	roads.edges = [
		{"segment_id": &"seg_near", "a": Vector2(-5, -5), "b": Vector2(-5, 25), "side": 1, "half_width": 3.0},
	]
	var plan := ParcelBoundaryEdit.prepare(
		manager, &"lot_a", _rect(10, 0, 20, 20), {"road_service": roads}
	)
	check_true(plan != null, "a strict plan is prepared")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	check_true(plan.can_apply(), "both buildings start inside the new outline")
	check_eq(plan.advisory.size(), 0, "no advisory is staged")

	# The first building leaves the outline after staging.
	first.footprint = _rect(2, 4, 4, 4)
	check_false(plan.apply(), "the first building leaving the outline is refused")
	check_eq(plan.unacknowledged.size(), 1, "one warning waits for the player")
	plan.acknowledge([BuildingLotPolicy.CODE_OUTSIDE_PARCEL])
	check_true(plan.can_apply(), "acknowledging that building opens the gate")

	# The second building leaves the same outline: same code, different target.
	second.footprint = _rect(34, 4, 4, 4)
	check_false(plan.apply(), "the same code for a second building still refuses")
	check_eq(plan.unacknowledged.size(), 1, "the unseen target is unacknowledged")
	check_eq(String(plan.unacknowledged[0].get("target", "")), "bld_b", "and it names the second building")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "nothing was written")

	plan.acknowledge([BuildingLotPolicy.CODE_OUTSIDE_PARCEL])
	check_eq(plan.unacknowledged.size(), 0, "the second acknowledgement covers both targets")
	check_true(plan.apply(), "the plan applies once both targets are acknowledged")
	check_eq(lot.get_polygon(), plan.get_after_polygon(), "and writes the staged outline")
	check_true(plan.revert(), "revert restores the old outline")

	_dispose(manager)
	_restore_services()


func test_composite_group_rolls_back_around_the_boundary_command() -> void:
	_begin()
	var manager := _make_manager()
	var lot := _parcel(_rect(0, 0, 20, 20), "lot_a")
	check_true(lot.assign_building(&"bld_a", true), "manual building associated")
	manager.add_parcel(lot)
	manager.add_parcel(_parcel(_rect(40, 0, 20, 20), "lot_b"))
	var buildings := FakeBuildings.new()
	var first := FakeInstance.new()
	first.id = &"bld_a"
	first.footprint = _rect(8, 4, 6, 6)
	buildings.instances[&"bld_a"] = first
	ServiceLocator.register(&"buildings", buildings)
	var revision := manager.get_revision()

	# Case A: an earlier member moves the building; the boundary member then refuses
	# and the group rolls the earlier member back.
	var plan := ParcelBoundaryEdit.prepare(
		manager, &"lot_a", _moved(_rect(0, 0, 20, 20), Vector2(5, 0)), {"allow_advisories": true}
	)
	check_true(plan != null and plan.is_valid(), "the boundary member stages")
	if plan == null:
		_dispose(manager)
		_restore_services()
		return
	CommandStack.begin_group(&"lot_transaction")
	var move_building := FakeMember.new()
	move_building.on_execute = func() -> void: first.footprint = _rect(38, 2, 6, 6)
	move_building.on_undo = func() -> void: first.footprint = _rect(8, 4, 6, 6)
	check_true(CommandStack.commit(move_building), "the earlier building member joins the group")
	check_false(CommandStack.commit(plan.to_command()), "the boundary member refuses its stale fit")
	CommandStack.end_group()
	check_false(CommandStack.is_group_open(), "the group is closed")
	check_eq(CommandStack.get_undo_count(), 0, "a failed group adds no undo entry")
	check_eq(first.footprint, _rect(8, 4, 6, 6), "the earlier member rolled back")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "the lot was never written")
	check_eq(manager.get_revision(), revision, "no parcel revision changed")

	# Case B: the boundary member applies first; a later member fails and the group
	# rollback calls the plan's revert, which must restore the exact outline.
	var second := ParcelBoundaryEdit.prepare(
		manager, &"lot_a", _moved(_rect(0, 0, 20, 20), Vector2(2, 0)), {"allow_advisories": true}
	)
	check_true(second != null and second.is_valid(), "the second boundary member stages")
	if second == null:
		_dispose(manager)
		_restore_services()
		return
	CommandStack.begin_group(&"lot_transaction")
	check_true(CommandStack.commit(second.to_command()), "the boundary member joins the group")
	check_eq(lot.get_polygon(), _moved(_rect(0, 0, 20, 20), Vector2(2, 0)), "the outline is applied inside the group")
	var failing := FakeMember.new(true)
	check_false(CommandStack.commit(failing), "the later member refuses")
	CommandStack.end_group()
	check_false(CommandStack.is_group_open(), "the group is closed")
	check_eq(CommandStack.get_undo_count(), 0, "the failed group adds no undo entry")
	check_eq(lot.get_polygon(), _rect(0, 0, 20, 20), "the boundary member rolled back exactly")
	check_false(second.is_applied(), "the plan knows it was reverted")
	check_eq(manager.get_revision(), revision + 2, "apply and revert are two managed writes")

	_dispose(manager)
	_restore_services()
