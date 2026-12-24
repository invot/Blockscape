extends "res://tests/TestCase.gd"
## BM6.3: fences that open for paths, the player's own gates and gaps, the scoped eraser,
## and the automatic garden fence that makes room. Real paths, one undo step each.

const BRICK := PathSurfaces.BRICK
const Gardens := preload("res://systems/zoning/LotGardens.gd")
const PlatformSite := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd")

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _registry: BuildingRegistry
var _parcels: ParcelManager
var _host: SubViewportContainer
var _camera: RTSCamera3D
var _controller: InteractionController
var _props: PropField
var _demolish: DemolishTool
var _fences: FenceField
var _tool: FenceTool
var _old := {}
var _notices: Array[Dictionary] = []


func _begin() -> void:
	ToolService.deactivate()
	SelectionService.clear_selection()
	CommandStack.clear()
	_old = {"network": RoadService.get_network(), "canvas": TerrainService.get_canvas(), "district": GridManager.district_settings(),
		"rich": EconomyManager.is_infinite_funds, "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"fences", &"fence_links", &"building_links"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	EconomyManager.reset()
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_000)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(side * side)
	values.fill(1.0)
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	TerrainService.register_canvas(_canvas)
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_ribbons = PathRibbons.new()
	_ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_registry = BuildingRegistry.new()
	_registry.setup()
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	ServiceLocator.register(&"parcels", _parcels)
	_host = SubViewportContainer.new()
	_host.stretch = true
	_host.size = Vector2(1280, 720)
	get_tree_root().add_child(_host)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	_host.add_child(viewport)
	_camera = RTSCamera3D.new()
	_camera.edge_pan_enabled = false
	viewport.add_child(_camera)
	_camera.current = true
	_camera.set_view(Vector3(0, 1, 0), 0.0, 32.0, 45.0)
	_props = PropField.new()
	viewport.add_child(_props)
	_props.setup(_props)
	_demolish = DemolishTool.new()
	viewport.add_child(_demolish)
	_demolish.prop_field = _props
	_demolish.prop_picker = Callable(_props, &"query_at")
	_demolish.prop_collector = Callable(_props, &"handles_in_polygon")
	_controller = InteractionController.new()
	_controller.prop_field = _props
	viewport.add_child(_controller)
	_fences = _controller.fence_field
	_tool = _controller.fence_tool
	_notices.clear()
	EventBus.notice_posted.connect(_hear)


func _end() -> void:
	EventBus.notice_posted.disconnect(_hear)
	ToolService.deactivate()
	SelectionService.clear_selection()
	CommandStack.clear()
	_host.free()
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_ribbons.close()
	_registry.shutdown()
	_registry.free()
	ServiceLocator.unregister(&"parcels", _parcels)
	_parcels.free()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	_network.free()
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	EconomyManager.is_infinite_funds = _old["rich"]
	EconomyManager.reset()


func _hear(notice: Dictionary) -> void:
	_notices.append(notice)


# --- helpers ----------------------------------------------------------------

func _fence(points: Array, kind := &"picket", height := 1.0) -> StringName:
	var command := _fences.build_fence(kind, height, PackedVector2Array(points))
	check_true(CommandStack.commit(command), "a fence is built")
	return command.after[0]["id"]


func _path(points: Array, more := {}) -> bool:
	var request := {"grips": PackedVector2Array(points), "surface": BRICK, "width": 1.6, "curved": false}
	request.merge(more, true)
	var plan := PathPlan.stroke(_network, request)
	return plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(_network, plan)))


## Move the only piece at `near` to new points.
func _move(near: Vector2, points: Array, width := 1.6) -> bool:
	for segment in _network.get_segments():
		if ProtectionMap.edge_distance(segment.get_plan_polyline(), near, false) < 0.5:
			var widths := PackedFloat32Array()
			widths.resize(points.size())
			widths.fill(width)
			return _path(points, {"piece": segment.id, "widths": widths, "width": width})
	return false


func _links(id: StringName) -> Array:
	return _fences.peek(id).get("links", [])


func _button(pressed: bool, at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = at
	_controller._unhandled_input(event)


func _motion(at: Vector2, held := false) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	_controller._unhandled_input(event)


func _click(at: Vector2) -> void:
	_motion(at)
	_button(true, at)
	_button(false, at)


func _px(x: float, z: float, up := 0.0) -> Vector2:
	return _camera.unproject_position(Vector3(x, 1.0 + up, z))


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	_controller._unhandled_input(event)


func _state() -> int:
	# The order of the props in a save says nothing; ids and values do.
	var props: Array = _props.save_state()["props"].duplicate(true)
	props.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	return hash_of([_fences.save_state(), props, _network.save_state(), EconomyManager.get_balance_cents()])


func _flower(id: StringName, x: float, z: float) -> void:
	check_true(_props.add_prop({"id": id, "entry_id": &"rose", "rotation_deg": 0.0, "parcel_id": &"", "position": Vector3(x, 1, z)}), "flowers")


# --- shape ------------------------------------------------------------------

func test_shape() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(9, 0), Vector2(9, 6)])
	var posts := FenceShape.posts(line)
	check_almost(posts[-1], 15.0, 0.001, "a post at the end")
	check_true(Array(posts).any(func(d: float) -> bool: return absf(d - 9.0) < 0.001), "a post at the corner")
	for i in range(1, posts.size()):
		check_lt(posts[i] - posts[i - 1], FenceShape.BAY_M * 1.06, "no wide section")
	var whole := FenceShape.sections(line, [] as Array[Vector2])
	var open := FenceShape.sections(line, [Vector2(4, 5.5)] as Array[Vector2])
	var metres := func(rows: Array[Dictionary]) -> float: return rows.reduce(func(sum: float, row: Dictionary) -> float: return sum + row["to_m"] - row["from_m"], 0.0)
	check_almost(metres.call(whole), 15.0, 0.001, "the sections fill the line")
	check_almost(metres.call(open), 13.5, 0.001, "less exactly the opening")
	var stroke := PackedVector2Array()
	for i in 41:
		stroke.append(Vector2(i * 0.25, sin(i * 0.9) * 0.05))
	check_eq(FenceShape.smooth(stroke).size(), 2, "a shaky straight stroke is one straight line")
	stroke.clear()
	for i in 41:
		stroke.append(Vector2.from_angle(i * PI / 40.0) * 8.0)
	var curve := FenceShape.smooth(stroke)
	for point in curve:
		check_almost(point.length(), 8.0, 0.35, "a drawn curve keeps its shape")
	check_eq(FenceShape.posts(curve).size() > 10, true, "and gets posts all along")


# --- gates of paths ---------------------------------------------------------

func test_curved_fence_crossed_twice_and_path_moved() -> void:
	_begin()
	var arc: Array = []
	for i in 25:
		arc.append(Vector2.from_angle(PI + i * PI / 24.0) * 8.0)
	var id := _fence(arc)
	var line: PackedVector2Array = _fences.peek(id)["points"]
	var bare := _state()
	var steps := CommandStack.get_undo_count()
	check_true(_path([Vector2(-14, -4), Vector2(14, -4)]), "a path through both sides of the arc")
	check_eq(CommandStack.get_undo_count(), steps + 1, "path and gates are one step")
	check_eq(_links(id).size(), 2, "two gates")
	for row: Dictionary in _links(id):
		check_eq(row["state"], "auto", "made by the path")
		check_almost(FenceShape.at(line, row["at_m"]).y, -4.0, 0.25, "where the path crosses")
	var crossed := _state()
	var first := _links(id).duplicate(true)
	check_true(_move(Vector2(0, -4), [Vector2(-14, -2), Vector2(14, -2)]), "the path moves")
	check_eq(_links(id).size(), 2, "still two gates")
	for i in 2:
		check_eq(_links(id)[i]["id"], first[i]["id"], "the same gates")
		check_almost(FenceShape.at(line, _links(id)[i]["at_m"]).y, -2.0, 0.25, "moved along")
	check_eq(_fences.peek(id)["points"], line, "the drawn line is untouched")
	var moved := _state()
	CommandStack.undo()
	check_eq(_state(), crossed, "undo brings the gates back to the old place")
	CommandStack.undo()
	check_eq(_state(), bare, "and then away, with the money")
	CommandStack.redo()
	CommandStack.redo()
	check_eq(_state(), moved, "redo gives the same ids")
	_end()


func test_own_gates_and_gaps_survive() -> void:
	_begin()
	var id := _fence([Vector2(-12, 0), Vector2(12, 0)])
	CommandStack.commit(_fences.erase_span(_fences.query_at(Vector2(-9.9, 0))))
	CommandStack.commit(_fences.place_gate(id, 4.0 + 12.0 + 4.0, &"arch", 1.4))
	var own := _links(id).duplicate(true)
	check_eq(own.size(), 2, "a gap and an arch of the player")
	check_true(_path([Vector2(0, -6), Vector2(0, 6)]), "a path between them")
	check_eq(_links(id).size(), 3, "gets its own gate")
	var gate: int = _links(id)[2]["id"]
	check_true(_fences.link_action(id, gate, LinkRules.LOCK), "the gate is locked")
	check_false(_fences.link_action(id, gate, LinkRules.VARIANT, "arch"), "a locked gate refuses")
	check_true(_notices[-1].get("focus") is Vector3 and "Unlock" in _notices[-1]["text"], "and says where and what to do")
	check_true(_move(Vector2.ZERO, [Vector2(4, -6), Vector2(4, 6)]), "the path moves")
	check_eq(_links(id).slice(0, 2), own, "gap and arch as they were")
	check_almost(_links(id)[2]["at_m"], 12.0, 0.01, "the locked gate stays")
	check_eq(_links(id).size(), 4, "a path never runs into a closed fence")
	for segment in _network.get_segments():
		CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(_network, segment.id)))
	check_eq(_links(id).size(), 3, "without the path its gate is closed again")
	check_eq(_links(id).slice(0, 2), own, "the player's own stay")
	check_true(FenceField.holes_of(_fences.peek(id)).size() == 3, "the locked one too")
	_end()


func test_two_paths_share_a_gate_and_walls_get_arches() -> void:
	_begin()
	var id := _fence([Vector2(-10, 0), Vector2(10, 0)], &"stone")
	check_true(_path([Vector2(-1.1, -6), Vector2(-1.1, 6)]) and _path([Vector2(1.0, 6), Vector2(1.0, -6)]), "two paths side by side")
	check_eq(_links(id).size(), 1, "one opening")
	check_eq((_links(id)[0]["sources"] as Array).size(), 2, "for both")
	check_eq(FenceField.form_of(_links(id)[0]), &"arch", "an arch in a wall")
	var steps := CommandStack.get_undo_count()
	check_true(_path([Vector2(-8, 12), Vector2(8, 12)]), "a path elsewhere")
	check_true(CommandStack.get_undo_count() == steps + 1 and _links(id).size() == 1, "leaves the wall alone")
	var other := _fence([Vector2(-9, -3), Vector2(9, -3)], &"iron")
	check_eq(_links(other).size(), 1, "a fence drawn over standing paths opens at once")
	_end()


# --- drawing ----------------------------------------------------------------

func test_draw_change_and_price() -> void:
	_begin()
	EventBus.action_requested.emit(&"prop_pick:fence_pick:cedar", null)
	check_eq(ToolService.get_active_tool(), _tool, "the tile arms the tool")
	_tool.set_option(&"snap", false)
	var heard: Array[Dictionary] = []
	_fences.stroke_accepted.connect(func(info: Dictionary) -> void: heard.append(info))
	var funds := EconomyManager.get_balance_cents()
	_motion(_px(-6, 2))
	_button(true, _px(-6, 2))
	for i in 13:
		_motion(_px(-6 + i, 2), true)
	var shown := -int(_tool.get_cost_preview()["total_cents"])
	_button(false, _px(6, 2))
	check_eq(_fences.get_fences().size(), 1, "one drag, one fence")
	check_eq(CommandStack.get_undo_count(), 1, "one step")
	check_eq(funds - EconomyManager.get_balance_cents(), shown, "at the price shown")
	check_true(heard.size() == 1 and (heard[0]["posts"] as PackedVector3Array).size() >= 7 and heard[0]["material"] == &"bm_accent_cedar", "Wave 10 hears of the stroke")
	var id: StringName = _fences.get_fences()[0]["id"]
	for spot in [Vector2(-6, 6), Vector2(-2, 6), Vector2(-2, 9)]:
		_click(_px(spot.x, spot.y))
	check_true(_tool.is_armed(), "corner by corner")
	SelectionService.set_selection(FenceHandle.make(_fences, id, 1.0))
	_key(KEY_DELETE)
	check_true(_fences.has_fence(id), "Delete leaves the selection alone while a line is open")
	SelectionService.clear_selection()
	_click(_px(-6, 6))
	check_eq(_fences.get_fences().size(), 2, "a click on the first corner closes the loop")
	check_true(FenceShape.is_closed(_fences.get_fences()[1]["points"]), "closed")
	funds = EconomyManager.get_balance_cents()
	_tool.set_option(&"mode", 2)
	_motion(_px(0, 2, 0.8))
	_button(true, _px(0, 2, 0.8))
	_motion(_px(0, 2, 0.8) + Vector2(0, -12), true)
	_button(false, _px(0, 2, 0.8) + Vector2(0, -12))
	check_true(float(_fences.peek(id)["height_m"]) > 1.8, "dragged higher")
	check_eq(_fences.get_fences()[1]["height_m"], 1.8, "the other fence keeps its height")
	check_true(EconomyManager.get_balance_cents() < funds, "for the difference")
	CommandStack.undo()
	check_eq(EconomyManager.get_balance_cents(), funds, "given back by undo")
	_end()


func test_refusals() -> void:
	_begin()
	check_true("1 m" in _tool.refusal(PackedVector2Array([Vector2.ZERO, Vector2(0.5, 0)])), "too short")
	check_true("outside" in _tool.refusal(PackedVector2Array([Vector2.ZERO, Vector2(5000, 0)])), "off the map")
	var a := _network.add_node(Vector3(-40, 1, 20))
	var b := _network.add_node(Vector3(40, 1, 20))
	_network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))
	check_true("street" in _tool.refusal(PackedVector2Array([Vector2(0, 0), Vector2(0, 40)])), "across a street")
	EconomyManager.set_balance_cents(100)
	ToolService.activate_tool(_tool)
	var steps := CommandStack.get_undo_count()
	_tool._corners = PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	check_false(_tool.commit(), "no money")
	check_true("Not enough money" in _notices[-1]["text"] and CommandStack.get_undo_count() == steps, "said so, nothing built")
	_end()


# --- erasing ----------------------------------------------------------------

func test_erase_one_span_and_undo_identity() -> void:
	_begin()
	var id := _fence([Vector2(-9, 0), Vector2(9, 0)])
	var before := _state()
	EventBus.action_requested.emit(&"erase_pick:fences", null)
	check_eq(ToolService.get_active_tool(), _demolish, "the eraser is armed")
	_click(_px(0.9, 0, 0.6))
	check_eq(_links(id).size(), 1, "one section is gone")
	check_almost(_links(id)[0]["width_m"], 1.8, 0.01, "exactly one")
	check_eq(FenceShape.posts(_fences.peek(id)["points"]).size(), 11, "all posts of the line are remembered")
	CommandStack.undo()
	check_eq(_state(), before, "undo restores the identical fence")
	_button(true, _px(-8, 0, 0.6))
	for i in 17:
		_motion(_px(-8 + i, 0, 0.6), true)
	_button(false, _px(8, 0, 0.6))
	check_false(_fences.has_fence(id), "without a section left the fence is gone")
	CommandStack.undo()
	check_eq(_state(), before, "one undo for the whole drag")
	_end()


func test_quick_eraser_takes_everything_on_its_way() -> void:
	_begin()
	var slow := {}
	for moves: int in [20, 1]:
		var id := _fence([Vector2(-9, 0), Vector2(9, 0)])
		_flower(&"prop_9", 0, 3)
		var before := _state()
		var steps := CommandStack.get_undo_count()
		EventBus.action_requested.emit(&"erase_pick:fences", null)
		_button(true, _px(-6, 0, 0.6))
		for i in moves:
			_motion(_px(-6 + 12.0 * (i + 1) / moves, 0, 0.6), true)
		_button(false, _px(6, 0, 0.6))
		var holes := FenceField.holes_of(_fences.peek(id)).map(func(hole: Dictionary) -> Vector2: return Vector2(hole["from_m"], hole["to_m"]))
		holes.sort()
		if moves == 20:
			slow["holes"] = holes
			check_eq(holes.size(), 8, "a slow drag takes the sections it passes")
		else:
			check_eq(holes, slow["holes"], "one quick move takes the same")
		check_eq(_props.get_count(), 1, "and nothing beside them")
		check_eq(CommandStack.get_undo_count(), steps + 1, "in one undo step")
		CommandStack.undo()
		check_eq(_state(), before, "which brings all back")
		CommandStack.clear()
		_fences.load_state({})
		_props.remove_prop(&"prop_9")
	# The camera turned between two events: the pointer was never over what lies between.
	var fence := _fence([Vector2(-9, 0), Vector2(9, 0)])
	EventBus.action_requested.emit(&"erase_pick:fences", null)
	_button(true, _px(-6, 5))
	_camera.set_view(Vector3(0, 1, 0), 5.0, 32.0, 45.0)
	_motion(_px(6, -5), true)
	_button(false, _px(6, -5))
	check_eq(_links(fence).size(), 0, "a camera move sweeps nothing")
	_button(true, _px(-6, 5))
	_demolish.break_sweep()
	_motion(_px(6, -5), true)
	_button(false, _px(6, -5))
	check_eq(_links(fence).size(), 0, "nor does the way across a panel")
	_end()


func test_flowers_beside_a_wall() -> void:
	_begin()
	var wall := _fence([Vector2(-6, 0), Vector2(6, 0)], &"brick", 1.4)
	_path([Vector2(-8, 2), Vector2(8, 2)])
	var lot := ZoneParcel.new()
	lot.id = &"parcel_1"
	lot.assign_polygon(PackedVector2Array([Vector2(-10, -8), Vector2(10, -8), Vector2(10, 8), Vector2(-10, 8)]))
	_parcels.add_parcel(lot)
	for i in 3:
		_flower(StringName("prop_%d" % i), -2.0 + i * 2.0, 0.7)
	var before := _state()
	var rest := hash_of([_fences.save_state(), _network.save_state(), _parcels.save_state()])
	EventBus.action_requested.emit(&"erase_pick:plants", null)
	_button(true, _px(-4, 0.7))
	for i in 17:
		_motion(_px(-4 + i * 0.5, 0.7), true)
	_button(false, _px(4, 0.7))
	check_eq(_props.get_count(), 0, "the flowers are gone")
	check_eq(hash_of([_fences.save_state(), _network.save_state(), _parcels.save_state()]), rest, "wall, path and lot are untouched")
	CommandStack.undo()
	check_eq(_state(), before, "and one undo brings them all back")
	SelectionService.set_selection(FenceHandle.make(_fences, wall, 3.0))
	_key(KEY_DELETE)
	check_true(_fences.has_fence(wall), "Delete does not bulldoze while the eraser is limited")
	EventBus.action_requested.emit(&"tool:demolish", null)
	check_eq(_demolish.what, &"all", "the Bulldoze button means everything again")
	_end()


func test_focus_loss_rolls_a_bulldoze_drag_back() -> void:
	_begin()
	_fence([Vector2(-9, 0), Vector2(9, 0)])
	_flower(&"prop_1", 0, 3)
	var before := _state()
	var steps := CommandStack.get_undo_count()
	ToolService.activate_tool(_demolish)
	_button(true, _px(0, 3))
	_motion(_px(0.5, 0, 0.6), true)
	check_ne(_state(), before, "the drag removes as it goes")
	_controller.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check_eq(_state(), before, "losing the window puts everything back")
	check_eq(CommandStack.get_undo_count(), steps, "without an undo step")
	_button(false, _px(0, 3))
	check_eq(_state(), before, "and the late release removes nothing")
	_end()


func test_bulldozer_takes_the_wall_it_points_at() -> void:
	_begin()
	var house := BuildingInstance.new()
	house.id = &"building_1"
	house.blueprint = BuildingBlueprint.new()
	house.blueprint.id = &"design_1"
	house.blueprint_id = &"design_1"
	for i in 3:
		var storey := FloorData.new()
		storey.rect_walls(Rect2(0, 0, 8, 6))
		house.blueprint.floors.append(storey)
	house.transform.origin = Vector3(0, 1, 0)
	_registry.add(house)
	ToolService.activate_tool(_demolish)
	var at := _px(0, 3, 6.0)
	_motion(at)
	check_eq(_demolish.get_hovered(), house, "the wall, not the lawn behind it")
	_demolish.set_option(&"what", "fences")
	_motion(at)
	check_eq(_demolish.get_hovered(), null, "limited to fences it looks through the house")
	_end()


# --- storage and gardens ------------------------------------------------------

func test_save_and_older_saves() -> void:
	_begin()
	var id := _fence([Vector2(-9, 0.25), Vector2(3, 4), Vector2(9, 0)], &"iron", 1.7)
	_path([Vector2(-3, -8), Vector2(-3, 8)])
	_fences.link_action(id, 1, LinkRules.LOCK)
	var saved: Dictionary = bytes_to_var(var_to_bytes(_fences.save_state()))
	var before := _fences.get_fences()
	check_eq(_fences.load_state(saved), OK, "loads")
	check_eq(_fences.get_fences(), before, "the same records")
	check_eq(_fences.load_state({}), OK, "a save from before fences")
	check_eq(_fences.get_fences().size(), 0, "opens without any")
	_end()


## Whatever comes and goes around the fences, looking only beside it finds what looking
## everywhere finds, also back and forward again.
func test_partial_check_equals_full_check() -> void:
	_begin()
	var dice := RandomNumberGenerator.new()
	dice.seed = 63
	for i in 36:
		var at := Vector2(-150 + (i % 6) * 55, -150 + (i / 6) * 55)
		var line := [at, at + Vector2(22, dice.randf_range(-6, 6)), at + Vector2(20, 20)]
		if i % 2 == 0:
			line.append(at)
		_fence(line, FenceCatalog.IDS[i % 5])
	_fences.draw_now()
	var streets := RoadProfileLibrary.new()
	var cut := 0
	for step in 110:
		var spot := Vector2(dice.randf_range(-150, 150), dice.randf_range(-150, 150))
		match dice.randi() % 8:
			0:
				var a := _network.add_node(Vector3(spot.x, 1, spot.y))
				var b := _network.add_node(Vector3(spot.x + dice.randf_range(-40, 40), 1, spot.y + 30))
				_network.add_segment(a.id, b.id, streets.get_profile(&"street"))
				EventBus.road_network_changed.emit()
			1:
				var pieces := _network.get_segments()
				if not pieces.is_empty():
					CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(_network, pieces[dice.randi() % pieces.size()].id)))
			2, 3:
				var house := BuildingInstance.new()
				house.id = StringName("building_%d" % step)
				house.blueprint = BuildingBlueprint.new()
				house.blueprint.id = StringName("design_%d" % step)
				house.blueprint_id = house.blueprint.id
				var storey := FloorData.new()
				storey.rect_walls(Rect2(0, 0, 14, 12))
				house.blueprint.floors.append(storey)
				house.transform.origin = Vector3(spot.x, 1, spot.y)
				_registry.add(house)
			4:
				var homes := _registry.get_all()
				if not homes.is_empty(): # without a signal of its own
					_registry.move(homes[dice.randi() % homes.size()].id, Transform3D(Basis(), Vector3(spot.x, 1, spot.y)))
					EventBus.stack_changed.emit(true, false)
			5:
				var homes := _registry.get_all()
				if not homes.is_empty():
					_registry.remove(homes[dice.randi() % homes.size()].id)
			6:
				for i in dice.randi_range(1, 4):
					CommandStack.undo()
				for i in dice.randi_range(0, 3):
					CommandStack.redo()
			7:
				_path([spot, spot + Vector2(dice.randf_range(10, 40), 8)])
		if dice.randf() < 0.3:
			_canvas.protection.update() # the plants may look first
		if dice.randf() < 0.7:
			_fences._process(0.0) # several changes may share a frame
		else:
			continue
		for id: StringName in _fences._records:
			var full := _fences._cuts_of(_fences.peek(id))
			if _fences._cuts[id] != full:
				check_true(false, "step %d: %s is out of date" % [step, id])
			var fresh := FenceMesh.build(_fences.peek(id), FenceField.holes_of(_fences.peek(id)), _fences._blocker(_fences.peek(id)))
			if fresh.get_faces() != _fences.get_mesh(id).get_faces():
				check_true(false, "step %d: the picture of %s is out of date" % [step, id])
			var points: PackedVector2Array = _fences.peek(id)["points"]
			var stops := FenceShape.posts(points)
			for i in range(1, stops.size()):
				cut += int(_fences._blocker(_fences.peek(id)).call(FenceShape.at(points, (stops[i - 1] + stops[i]) * 0.5)))
		# The index against the plain list.
		var area := Rect2(spot, Vector2(dice.randf_range(0, 90), dice.randf_range(0, 90)))
		var plain := _fences._ids().filter(func(id: StringName) -> bool: return FenceField._area_of(_fences.peek(id)).intersects(area, true))
		check_eq(Array(_fences._ids_near(area)), plain, "the index finds the same fences")
	check_true(cut > 100, "streets and houses did interrupt fences: %d" % cut)
	_end()


## Counts, not milliseconds: a change elsewhere looks at no fence.
func test_a_change_elsewhere_looks_at_no_fence() -> void:
	_begin()
	for i in 20:
		_fence([Vector2(-150 + i * 15, 0), Vector2(-140 + i * 15, 0)])
	_fences._process(0.0)
	var house := BuildingInstance.new()
	house.id = &"building_1"
	house.blueprint = BuildingBlueprint.new()
	house.blueprint.id = &"design_1"
	house.blueprint_id = &"design_1"
	var storey := FloorData.new()
	storey.rect_walls(Rect2(0, 0, 8, 6))
	house.blueprint.floors.append(storey)
	house.transform.origin = Vector3(0, 1, 100)
	_registry.add(house)
	_canvas.protection.update()
	var sources := _canvas.protection.get_sources()
	check_eq(_fences._near.size(), 0, "a house far away concerns no fence")
	_fences._process(0.0)
	check_true(is_same(sources, _canvas.protection.get_sources()), "and the district is not compared a second time")
	_registry.move(&"building_1", Transform3D(Basis(), Vector3(5, 1, 0)))
	_canvas.protection.update()
	check_true(_fences._near.size() in [1, 2, 3], "beside fences only those: %d" % _fences._near.size())
	_end()


func test_damaged_and_empty_rows() -> void:
	_begin()
	var id := _fence([Vector2(-9, 0), Vector2(9, 0)])
	CommandStack.commit(_fences.erase_span(_fences.query_at(Vector2(0.5, 0))))
	var link: int = _links(id)[0]["id"]
	check_true(_fences.link_action(id, link, LinkRules.RESTORE), "the section is put back")
	var saved: Dictionary = bytes_to_var(var_to_bytes(_fences.save_state()))
	check_false(saved["fences"][0].has("links"), "no empty list is saved")
	_fences.load_state(saved)
	check_eq(_fences.save_state(), saved, "loading changes nothing")
	saved["fences"][0]["links"] = [{"id": 1, "kind": "gate", "sources": [], "track": "line", "at_m": NAN, "width_m": 1.0, "value": {}, "state": "custom"},
		{"id": 2, "kind": "gate", "sources": [], "track": "line", "at_m": 4.0, "width_m": 1.0, "value": {"variant": "gate"}, "state": "custom", "odd": [NAN]},
		{"id": 3, "kind": "gate", "sources": [], "track": "line", "at_m": 12.0, "width_m": 1.0, "value": {"variant": "gate"}, "state": "custom"}]
	saved["fences"][0]["height_m"] = NAN
	_fences.load_state(saved)
	check_eq(_links(id).size(), 1, "rows that are no numbers are dropped, sound ones stay")
	check_true(CommandStack.commit(_fences.change_fence(id, &"iron", 1.5)), "and the fence can be changed")
	CommandStack.undo()
	saved["fences"][0]["line"] = PackedFloat32Array([0, 0, NAN, 1])
	_fences.load_state(saved)
	check_eq(_fences.get_fences().size(), 0, "a line without a place is no fence")
	_end()


func test_a_line_with_text_costs_only_its_own_fence() -> void:
	_begin()
	for z: float in [0.0, 6.0, 12.0]:
		_fence([Vector2(-9, z), Vector2(9, z)])
	var saved: Dictionary = bytes_to_var(var_to_bytes(_fences.save_state()))
	var good := Array(saved["fences"][0]["line"])
	for bad: Variant in ["far", null, Vector2.ONE, [1.0]]:
		for at in 4:
			var line := good.duplicate()
			line[at] = bad
			saved["fences"][0]["line"] = line
			check_eq(_fences.load_state(saved), OK, "%s at %d is loaded" % [bad, at])
			check_eq(_fences.get_fences().size(), 2, "%s at %d: the later fences are there" % [bad, at])
	saved["fences"][0]["line"] = good
	_fences.load_state(saved)
	check_eq(_fences.get_fences().size(), 3, "a plain list of numbers is a line")
	_end()


## A house of 8 x 6 m with its front at z = 0, two floors, and one attachment. Returns the
## plan with the world outlines of the attachment: {floors, way}.
func _house_with(preset: StringName, more := {}) -> Dictionary:
	var plan := BlockPlan.new()
	var mass := BlockMass.make(Rect2(Vector2.ZERO, Vector2(8, 6)), 0, 2)
	mass["id"] = 1
	plan.masses.append(mass)
	plan.massed = true
	plan.rebuild_cells()
	var session := BlockSession.new()
	session.plan = plan
	session.selected = 1
	check_true(session.request_action(&"add_attachment", {"preset": preset}), "%s is added" % preset)
	var id := session.selected_attachment
	for key: String in more:
		check_true(session.request_action(&"set_attachment", {"id": id, "key": key, "value": more[key]}), "%s = %s" % [key, more[key]])
	var house := BuildingInstance.new()
	house.id = &"platform_house"
	house.blueprint = session.site_blueprint()
	house.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 1, -4))
	check_true(_registry.add(house), "the house stands")
	var shape := session.plan.platform(id)
	var all: Array = PlatformSite.outlines(house.blueprint, house.transform).values()
	var way := PackedVector2Array()
	if (shape["access"] as Dictionary).has("area"):
		way = all.pop_back()
	return {"house": house, "floors": all, "way": way}


static func _middle(outline: PackedVector2Array) -> Vector2:
	return (outline[0] + outline[2]) * 0.5


func test_a_fence_ends_at_a_platform() -> void:
	_begin()
	for preset: StringName in [&"deck_raised", &"deck_stepped", &"deck_patio", &"porch_covered", &"porch_wrap"]:
		var built := _house_with(preset)
		var house: BuildingInstance = built["house"]
		var across := house.transform.basis.x
		var way := Vector2(across.x, across.z)
		for outline: PackedVector2Array in built["floors"]:
			var middle := _middle(outline)
			var said := _tool.refusal(PackedVector2Array([middle - way * 30.0, middle + way * 30.0]))
			check_true("in the way" in said, "through a %s: %s" % [preset, said])
		_registry.remove(house.id)
		check_eq(_tool.refusal(PackedVector2Array([Vector2(-30, 0), Vector2(30, 0)])), "", "gone with the house")
	_end()


func test_a_fence_meets_the_edge_of_a_deck() -> void:
	_begin()
	var built := _house_with(&"deck_raised", {"connection": "none"})
	var house: BuildingInstance = built["house"]
	# The floor comes in pieces side by side: the whole of it, along the house's own axes.
	var home := house.transform.affine_inverse()
	var whole := Rect2()
	for piece: PackedVector2Array in built["floors"]:
		for point in piece:
			var there := home * Vector3(point.x, 1, point.y)
			whole = Rect2(there.x, there.z, 0, 0) if whole == Rect2() else whole.expand(Vector2(there.x, there.z))
	var deck := PackedVector2Array()
	for point: Vector2 in [whole.position, Vector2(whole.end.x, whole.position.y), whole.end, Vector2(whole.position.x, whole.end.y)]:
		var there := house.transform * Vector3(point.x, 0, point.y)
		deck.append(Vector2(there.x, there.z))
	var middle := _middle(deck)
	var free := 0
	for i in 4:
		var edge := (deck[i] + deck[(i + 1) % 4]) * 0.5
		var out := middle.direction_to(edge)
		if _registry.query_at(edge + out * 0.5) != null:
			continue
		free += 1
		check_eq(_tool.refusal(PackedVector2Array([edge + out * 8.0, edge])), "", "it ends at the edge")
		check_true("raised deck is in the way" in _tool.refusal(PackedVector2Array([edge + out * 8.0, edge - out * 0.3])), "0.3 m too far")
		var along := out.orthogonal()
		check_eq(_tool.refusal(PackedVector2Array([edge - along * 0.8, edge + along * 0.8])), "", "it runs along the edge")
		_tool._pointer = edge + out * 0.25
		check_almost(_tool._snapped(edge + out * 0.25).distance_to(edge), 0.0, 0.02, "the end jumps to the edge")
	check_eq(free, 3, "three open sides")
	# Cutting a corner by half a metre falls between the samples of the other rules.
	var corner := deck[0] if _registry.query_at(deck[0] + middle.direction_to(deck[0]) * 0.3) == null else deck[2]
	var into := corner.direction_to(middle)
	var cut := corner + into * 0.3
	check_true("in the way" in _tool.refusal(PackedVector2Array([cut - into.orthogonal() * 9.0, cut + into.orthogonal() * 9.0])), "across a corner")
	# The house moves: the remembered outlines move along.
	house.transform.origin.x += 40.0
	check_eq(_tool.refusal(PackedVector2Array([middle, middle + Vector2(1, 1)])), "", "the old place is free")
	_end()


func test_steps_stop_a_fence_and_a_high_floor_does_not() -> void:
	_begin()
	var built := _house_with(&"balcony_posts", {"connection": "stair"})
	var steps: PackedVector2Array = built["way"]
	check_eq(steps.size(), 4, "the balcony has steps")
	if steps.size() == 4:
		var side := (steps[1] - steps[0]).normalized()
		var along := (steps[2] - steps[1]).normalized()
		if steps[0].distance_to(steps[1]) > steps[1].distance_to(steps[2]):
			side = along
		var middle := _middle(steps)
		check_true("steps of the supported balcony are" in _tool.refusal(PackedVector2Array([middle - side * 1.4, middle + side * 1.4])), "through the steps")
	_registry.remove(&"platform_house")
	var plain := _house_with(&"balcony_plain")
	var over: PackedVector2Array = plain["floors"][0]
	var spot := _middle(over)
	var turn := (plain["house"] as BuildingInstance).transform.basis.x
	var line := PackedVector2Array([spot - Vector2(turn.x, turn.z) * 5.0, spot + Vector2(turn.x, turn.z) * 5.0])
	check_eq(_tool.refusal(line), "", "a fence passes under a balcony")
	_end()


func test_a_drawn_fence_stops_and_a_saved_one_stays() -> void:
	_begin()
	var id := _fence([Vector2(-20, 0), Vector2(20, 0)])
	var built := _house_with(&"deck_raised")
	var middle := _middle(built["floors"][0])
	var turn := (built["house"] as BuildingInstance).transform.basis.x
	var way := Vector2(turn.x, turn.z)
	var through := _fence([middle - way * 8.0, middle + way * 8.0])
	var saved: Dictionary = bytes_to_var(var_to_bytes(_fences.save_state()))
	_fences.load_state(saved)
	check_true(_fences.has_fence(id) and _fences.has_fence(through), "fences of an older save stay")
	check_eq(_fences.save_state(), saved, "unchanged")
	ToolService.activate_tool(_tool)
	var steps := CommandStack.get_undo_count()
	var money := EconomyManager.get_balance_cents()
	_tool._corners = PackedVector2Array([middle - way * 9.0, middle + way * 9.0])
	check_true("in the way" in str(_tool._planned()["reason"]), "the preview says why")
	check_false(_tool.commit(), "it is not built")
	check_true("raised deck" in str(_notices[-1]["text"]), "the reason is told")
	check_true(CommandStack.get_undo_count() == steps and EconomyManager.get_balance_cents() == money, "nothing built, nothing charged")
	_end()


func test_garden_fence_makes_room() -> void:
	_begin()
	var lot := ZoneParcel.new()
	lot.id = &"parcel_1"
	lot.zone = ZoneParcel.Zone.RESIDENTIAL
	lot.assign_polygon(PackedVector2Array([Vector2(-10, -8), Vector2(10, -8), Vector2(10, 8), Vector2(-10, 8)]))
	_parcels.add_parcel(lot)
	var layout := func() -> Dictionary:
		var gardens: Node3D = Gardens.new()
		gardens.manager = _parcels
		gardens._player_fences = _fences
		gardens._layout(lot)
		var out := {}
		for key: String in gardens._batches:
			out[key] = gardens._batches[key].transforms
		gardens.free()
		return out
	var posts := func(batches: Dictionary) -> Array:
		var out: Array = []
		for key: String in batches:
			if key.ends_with("/post"):
				for pose: Transform3D in batches[key]:
					out.append(Vector2(pose.origin.x, pose.origin.z))
		return out
	var before: Dictionary = layout.call()
	_fence([Vector2(-4, 8), Vector2(5, 8)])
	var after: Dictionary = layout.call()
	var left: Array = posts.call(after).filter(func(p: Vector2) -> bool: return absf(p.y - 8.0) < 0.1)
	check_true(left.size() > 4, "the rest of that side keeps its posts")
	check_false(left.any(func(p: Vector2) -> bool: return p.x > -4.2 and p.x < 5.2), "no second fence, no doubled post")
	var panels: Array = []
	for key: String in after:
		if key.ends_with("/picket") or key.ends_with("/cedar"):
			for pose: Transform3D in after[key]:
				if absf(pose.origin.z - 8.0) < 0.1:
					panels.append(Vector2(pose.origin.x - pose.basis.x.length() * 0.5, pose.origin.x + pose.basis.x.length() * 0.5))
	check_true(panels.any(func(p: Vector2) -> bool: return absf(p.y + 4.0) < 0.02), "the rest reaches up to it on the left")
	check_true(panels.any(func(p: Vector2) -> bool: return absf(p.x - 5.0) < 0.02), "and on the right")
	for key: String in before:
		if not (key.ends_with("/post") or key.ends_with("/picket") or key.ends_with("/cedar")):
			check_eq(after.get(key), before[key], "%s stays" % key)
	CommandStack.undo()
	check_eq(hash_of(layout.call()), hash_of(before), "undo brings the garden fence back exactly")
	_end()
