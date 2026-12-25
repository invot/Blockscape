extends "res://tests/TestCase.gd"
## BM11.6: the start marker, clean angles, moving road ends and junctions, and the street
## nodes of the Community planner.

var _notices: Array[String] = []
var _library: RoadProfileLibrary
var _net: RoadNetwork
var _tool: RoadTool
var _preview: RoadPreview


func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	_notices.clear()
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)
	_library = RoadProfileLibrary.new(false)
	_net = RoadNetwork.new()
	_preview = RoadPreview.new()
	_tool = RoadTool.new()
	for node: Node in [_net, _preview, _tool]:
		get_tree_root().add_child(node)
	RoadService.set_network(_net)
	_tool.setup(_net, _preview, _library)
	_tool.activate()


func _end() -> void:
	_tool.deactivate()
	RoadService.set_network(null)
	for node: Node in [_tool, _preview, _net]:
		node.get_parent().remove_child(node)
		node.free()
	CommandStack.clear()


func _on_notice(notice: Dictionary) -> void:
	_notices.append(str(notice.get("text", "")))


func _road(from: Vector3, to: Vector3, curve := false) -> RoadSegment:
	var a := _node(from.x, from.z)
	var b := _node(to.x, to.z)
	var plan := _net.plan_placement(a.id if a != null else &"", from, to, _library.get_profile(&"street"),
		curve, 6.0 if curve else 0.0, b.id if b != null else &"")
	check_true(plan["ok"], "a road from %s to %s: %s" % [from, to, plan.get("reason", "")])
	_net.apply_plan(plan)
	var near := _net.nearest_segment(Vector2(from.x + to.x, from.z + to.z) * 0.5, 20.0)
	return _net.get_segment(near.get("segment_id", &""))


func _hit(x: float, z: float, free := false) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0, z), "normal": Vector3.UP, "snap_free": free}


func _move(x: float, z: float, free := false) -> void:
	_tool.handle_pointer(InputEventMouseMotion.new(), _hit(x, z, free))


func _press(x: float, z: float) -> void:
	_button(true, x, z)


func _release(x: float, z: float) -> void:
	_button(false, x, z)


func _button(down: bool, x: float, z: float, free := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	_tool.handle_pointer(event, _hit(x, z, free))


func _node(x: float, z: float) -> RoadNode:
	return _net.find_node_within(Vector2(x, z), 0.05)


func _view() -> RoadMoveView:
	return _preview.view()


# --- the start marker --------------------------------------------------------


func test_a_road_starts_where_the_marker_is() -> void:
	_begin()
	_road(Vector3(-40, 0, 0), Vector3(40, 0, 0))
	_tool.set_option(&"mode", "Straight")
	for at: Vector2 in [Vector2(41.5, 1.2), Vector2(3.3, 2.1), Vector2(13.37, 30.71)]:
		for free: bool in [false, true]:
			_move(at.x, at.y, free)
			check_true(_view().is_start_shown(), "a marker at %s" % at)
			var marked: Vector3 = _tool._start_spot(_hit(at.x, at.y, free))["position"]
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = true
			_tool.handle_pointer(event, _hit(at.x, at.y, free))
			check_false(_view().is_start_shown(), "the draft takes over from the marker")
			_move(at.x + 5, at.y + 60, free)
			check_eq(_tool._plan["start_position"], marked, "the road starts on the marker (%s, free %s)" % [at, free])
			_tool.cancel()
			check_false(_view().is_start_shown(), "no marker after cancel")
	_end()


func test_the_marker_tells_what_it_would_join() -> void:
	_begin()
	_road(Vector3(-40, 0, 0), Vector3(40, 0, 0))
	check_eq(_tool._start_spot(_hit(39, 1))["kind"], RoadMoveView.Start.NODE, "a road end")
	check_eq(_tool._start_spot(_hit(3, 1))["kind"], RoadMoveView.Start.ROAD, "a point on a road")
	var end := _node(40, 0)
	for x: float in [40.0, 40.5, 38.5]:
		check_eq(_tool._start_spot(_hit(x, 0, true))["node_id"], end.id, "Shift at %.1f m: the road end, not a second one on it" % x)
	check_eq(_tool._start_spot(_hit(37, 0, true))["node_id"], &"", "farther in the road is split")
	GridManager.grid_enabled = true
	check_eq(_tool._start_spot(_hit(3, 40))["kind"], RoadMoveView.Start.GRID, "the grid")
	check_eq(_tool._start_spot(_hit(3, 40, true))["kind"], RoadMoveView.Start.GROUND, "Shift: free ground")
	_move(3, 40)
	_tool.handle_pointer(InputEventMouseMotion.new(), {"hit": false})
	check_false(_view().is_start_shown(), "no marker off the map")
	_move(3, 40)
	_tool.set_option(&"mode", "Move")
	check_false(_view().is_start_shown(), "no marker in another mode")
	_tool.set_option(&"mode", "Straight")
	_move(3, 40)
	_tool.deactivate()
	check_false(_view().is_start_shown(), "no marker with the tool put away")
	_end()


func test_no_road_starts_on_a_bridge() -> void:
	_begin()
	var bridge := _road(Vector3(-40, 0, 0), Vector3(40, 0, 0))
	bridge.is_bridge = true
	_move(0, 0)
	check_false(_view().is_start_shown(), "no marker in the middle of a bridge")
	_press(0, 0)
	check_false(_tool.is_armed(), "and no road starts there")
	check_eq(_notices.size(), 1, "the player hears why")
	_end()


# --- clean angles ------------------------------------------------------------


func test_angles_are_clean_to_the_world_and_to_the_roads() -> void:
	var lone := [{"pos": Vector2.ZERO, "roads": []}]
	check_eq(RoadAngles.snap(Vector2(40, 15), lone, 45.0)["point"], Vector2(40, 0), "nearest of eight")
	check_true(RoadAngles.snap(Vector2(40, 30), lone, 45.0)["point"].is_equal_approx(Vector2(35, 35)), "45 degrees")
	check_eq(RoadAngles.snap(Vector2(40, 30), lone, 90.0)["point"], Vector2(40, 0), "90 only")
	check_eq(RoadAngles.snap(Vector2(40, 15), lone, 0.0)["point"], Vector2(40, 15), "free")
	var way := Vector2.from_angle(deg_to_rad(200.0))
	var joined := [{"pos": Vector2.ZERO, "roads": [way]}]
	var spot: Vector2 = RoadAngles.snap(Vector2.from_angle(deg_to_rad(23.0)) * 50.0, joined, 45.0)["point"]
	check_almost(rad_to_deg(spot.angle()), 20.0, 0.01, "straight on from a slanted road")
	for k in 36:
		var end: Vector2 = RoadAngles.snap(Vector2.from_angle(TAU * k / 36.0) * 50.0, joined, 45.0)["point"]
		check_true(absf(end.angle_to(way)) >= deg_to_rad(44.9), "never sharper than 45 degrees to its road")
	var two := [{"pos": Vector2(-50, 0), "roads": []}, {"pos": Vector2(0, 50), "roads": []}]
	check_eq(RoadAngles.snap(Vector2(1.5, -1), two, 45.0)["point"], Vector2.ZERO, "both roads clean")
	check_eq(RoadAngles.snap(Vector2(14, 21), two, 45.0)["point"], Vector2(14, 21), "far from a clean spot it stays")


# --- moving ------------------------------------------------------------------


func test_a_loose_end_snaps_follows_and_undoes() -> void:
	_begin()
	var road := _road(Vector3.ZERO, Vector3(30, 0, 0))
	var before := _net.capture_state()
	_tool.set_option(&"mode", "Move")
	check_eq(_view().get_node_count(), 2, "both ends are marked when the mode is chosen")
	_press(30, 0)
	_release(30, 0)
	check_true(_tool.is_armed(), "a click takes the end")
	_move(40, 15)
	check_eq(_view().get_road_count(), 1, "the road is shown on its way")
	check_eq(_net.capture_state(), before, "and the real one waits")
	var quoted: int = -_tool.get_cost_preview()["total_cents"]
	var balance := EconomyManager.get_balance_cents()
	_press(40, 15)
	check_eq(_net.get_segment(road.id).get_end_position(), Vector3(40, 0, 0), "on the clean angle")
	check_eq(balance - EconomyManager.get_balance_cents(), quoted, "the price shown is the price paid")
	check_eq(_view().get_road_count(), 0, "nothing of the preview stays")
	check_eq(_view().get_node_count(), 2, "the marks do")
	CommandStack.undo()
	check_eq(_net.capture_state(), before, "undone exactly")
	check_eq(EconomyManager.get_balance_cents(), balance, "with the money")
	_end()


func test_press_drag_release_and_a_shaky_click() -> void:
	_begin()
	var road := _road(Vector3.ZERO, Vector3(30, 0, 0))
	_tool.set_option(&"mode", "Move")
	_press(33, 2)
	_move(33.5, 2)
	_release(33.5, 2)
	check_true(_tool.is_armed(), "a shaky click only takes the end")
	check_eq(_tool._end, Vector3(30, 0, 0), "the end stays where it was")
	check_eq(_net.get_segment(road.id).get_end_position(), Vector3(30, 0, 0), "and moves nothing")
	_press(33.5, 2)
	_tool.cancel()
	_press(30, 0)
	_move(20, 20)
	_release(30, 30)
	check_true(_net.get_segment(road.id).get_end_position().is_equal_approx(Vector3(30, 0, 30)), "a drag moves it where it is let go")
	check_false(_tool.is_armed(), "and is over")
	_end()


func test_a_shared_node_takes_its_roads_along() -> void:
	_begin()
	_road(Vector3(-50, 0, 0), Vector3.ZERO)
	_road(Vector3.ZERO, Vector3(50, 0, 0))
	_road(Vector3.ZERO, Vector3(0, 0, 60))
	var ids := _net.get_segments().map(func(road: RoadSegment) -> StringName: return road.id)
	check_eq(ids.size(), 3, "three roads meet")
	var before := _net.capture_state()
	_tool.set_option(&"mode", "Move")
	_press(0, 0)
	_move(12, -10, true)
	check_eq(_view().get_road_count(), 3, "all three are shown")
	var quoted: int = -_tool.get_cost_preview()["total_cents"]
	var street := _library.get_profile(&"street")
	var dearer := 0
	for pair: Array in [[Vector2(-50, 0), 50.0], [Vector2(50, 0), 50.0], [Vector2(0, 60), 60.0]]:
		dearer += street.get_cost_cents((pair[0] as Vector2).distance_to(Vector2(12, -10))) - street.get_cost_cents(pair[1])
	check_true(dearer > 0 and absi(quoted - dearer) <= 3, "only the added metres are charged: %d, %d" % [quoted, dearer])
	var balance := EconomyManager.get_balance_cents()
	_button(false, 12, -10)
	check_eq(_net.get_segments().map(func(road: RoadSegment) -> StringName: return road.id), ids, "the same roads")
	check_eq(balance - EconomyManager.get_balance_cents(), quoted, "the price shown is the price paid")
	for road in _net.get_segments():
		for end in [[road.start_node_id, road.get_start_position()], [road.end_node_id, road.get_end_position()]]:
			check_eq(end[1], _net.get_road_node(end[0]).position, "every road ends on its node")
	var after := _net.capture_state()
	CommandStack.undo()
	check_eq(_net.capture_state(), before, "undone exactly")
	check_eq(EconomyManager.get_balance_cents(), balance, "with the money")
	CommandStack.redo()
	check_eq(_net.capture_state(), after, "and redone")
	_end()


func test_what_cannot_be_moved_there_says_why() -> void:
	_begin()
	_road(Vector3(-50, 0, 0), Vector3.ZERO)
	_road(Vector3.ZERO, Vector3(50, 0, 0))
	_road(Vector3(-40, 0, 40), Vector3(40, 0, 40))
	_tool.set_option(&"mode", "Move")
	_press(0, 0)
	_release(0, 0)
	for at: Vector2 in [Vector2(0, 60), Vector2(0, 40), Vector2(-49, 0), Vector2(-60, 3)]:
		_move(at.x, at.y, true)
		check_false(_tool.get_cost_preview()["valid"], "refused at %s" % at)
		check_false(_view().get_text().is_empty(), "with a reason beside the pointer")
	var count := CommandStack.get_undo_count()
	_press(0, 60)
	check_true(_tool.is_armed(), "a refused click keeps the node in hand")
	check_eq(CommandStack.get_undo_count(), count, "and changes nothing")
	_tool.cancel()
	check_eq(_view().get_text(), "", "nothing is left after cancel")
	_end()


func test_a_curve_and_a_bridge() -> void:
	_begin()
	var curve := _road(Vector3(0, 0, 0), Vector3(40, 0, 0), true)
	var bridge := _road(Vector3(0, 0, 80), Vector3(40, 0, 80))
	bridge.is_bridge = true
	var length := curve.get_length()
	_tool.set_option(&"mode", "Move")
	_press(40, 0)
	_move(60, 0, true)
	_button(false, 60, 0)
	curve = _net.get_segment(curve.id)
	check_almost(curve.get_length(), length * 1.5, 0.05, "a curve keeps its shape")
	_move(40, 80)
	check_eq(_view().get_text(), RoadNodeMove.TEXT_BRIDGE, "a fixed node says why under the pointer")
	_press(40, 80)
	check_false(_tool.is_armed(), "and stays")
	_end()


## A lot of 20 x 24 m north of the road, with a house on it.
func test_lots_and_houses_keep_their_street() -> void:
	_begin()
	var helper: RefCounted = load("res://tests/test_bm5_1_r.gd").new()
	var parcels: ParcelManager = helper._with_lots([Rect2(-10, -30, 20, 24)] as Array[Rect2])
	var registry: BuildingRegistry = helper._with_house(Vector2(0, -18))
	parcels.get_parcels()[0].building_ids.append(&"bld_bm51")
	var old := {&"parcels": ServiceLocator.get_service(&"parcels"), &"buildings": ServiceLocator.get_service(&"buildings")}
	for key: StringName in old:
		if old[key] != null:
			ServiceLocator.unregister(key, old[key])
	ServiceLocator.register(&"parcels", parcels)
	ServiceLocator.register(&"buildings", registry)
	_road(Vector3(-40, 0, 0), Vector3(0, 0, 0))
	_road(Vector3(0, 0, 0), Vector3(40, 0, 0))
	_tool.set_option(&"mode", "Straight")
	for at: Vector2 in [Vector2(0, -18), Vector2(8, -28)]:
		_move(at.x, at.y)
		check_false(_view().is_start_shown(), "no marker on a lot or in a house")
		_press(at.x, at.y)
		check_false(_tool.is_armed(), "and no road starts there")
	check_eq(_notices.size(), 2, "the player hears why")
	_move(0, 30)
	check_true(_view().is_start_shown(), "outside there is one")
	_tool.set_option(&"mode", "Move")
	_press(0, 0)
	_move(0, 40, true)
	check_true(_view().get_text().contains("street"), "a street can't leave its house: %s" % _view().get_text())
	_move(0, -14, true)
	check_false(_view().get_text().is_empty(), "nor run through it")
	_move(0, 3, true)
	check_eq(_view().get_text(), "", "a small move does no harm")
	_tool.cancel()
	for key: StringName in old:
		ServiceLocator.unregister(key, parcels if key == &"parcels" else registry)
		if old[key] != null:
			ServiceLocator.register(key, old[key])
	parcels.free()
	registry.free()
	_end()


# --- in the road plan ---------------------------------------------------------


## The same tool the way the player has it: roads are drafts until Apply.
func _begin_plan() -> void:
	_begin()
	_road(Vector3(-50, 0, 0), Vector3.ZERO)
	_road(Vector3.ZERO, Vector3(50, 0, 0))
	_road(Vector3.ZERO, Vector3(0, 0, 60))
	_tool.deactivate()
	ToolService.activate_tool(_tool)


func _end_plan() -> void:
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	_end()


func _state() -> Array:
	return [_net.capture_state(), EconomyManager.get_balance_cents(), Ids.snapshot()]


func _drag(from: Vector2, to: Vector2, free := true) -> void:
	_press(from.x, from.y)
	_move(to.x, to.y, free)
	_button(false, to.x, to.y, free)


func _planned(x: float, z: float) -> RoadNode:
	return _tool._graph.find_node_within(Vector2(x, z), 0.05)


func test_moves_in_a_road_plan() -> void:
	_begin_plan()
	check_true(ToolService.road_plan_active(), "the plan is open")
	var before := _state()
	check_eq(_tool.angle_step, 2, "roads are drawn freely")
	_tool.set_option(&"mode", "Move")
	check_eq(_tool.angle_step, 0, "and moved at clean angles")
	check_true(ToolService.road_plan_snapshot()["moves_nodes"], "the plan says that nodes are moved")
	# Several strokes on top of each other: a junction, a loose end, a road to it, the end again.
	_drag(Vector2.ZERO, Vector2(8, 6))
	check_true(_planned(8, 6) != null, "the junction moved in the plan")
	check_true(_view().is_leaving_shown(), "the old place fades")
	check_eq(_state(), before, "and nothing in the district")
	_drag(Vector2(50, 0), Vector2(70, 8))
	check_true(_planned(70, 8) != null, "so did a loose end")
	_tool.set_option(&"mode", "Straight")
	_drag(Vector2(70, 8), Vector2(70, 50))
	_tool.cancel()
	_tool.set_option(&"mode", "Move")
	_drag(Vector2(70, 8), Vector2(74, 4))
	check_true(_planned(74, 4) != null, "the end of a road that isn't built yet can be moved")
	var quote := ToolService.road_plan_snapshot()
	check_eq(quote["items"].size(), 4, "four strokes: %s" % [_notices])
	check_eq(quote["reason"], "", "nothing is stale")
	var states: Array = []
	for i in 4:
		states.push_front(_tool._graph.capture_state())
		check_true(ToolService.road_plan_intent(&"undo"), "a step back")
	check_eq(_tool._graph.capture_state()["nodes"], before[0]["nodes"], "back at the start")
	check_false(_view().is_leaving_shown(), "nothing leaves any more")
	for state: Dictionary in states:
		check_true(ToolService.road_plan_intent(&"redo"), "a step forward")
		check_eq(_tool._graph.capture_state(), state, "exactly")
	check_eq(_state(), before, "still nothing in the district")
	check_true(ToolService.road_plan_intent(&"apply"), "applied: %s" % [_notices])
	check_eq(before[1] - EconomyManager.get_balance_cents(), int(quote["cost_cents"]), "the price shown is the price paid")
	for road in _net.get_segments():
		for end in [[road.start_node_id, road.get_start_position()], [road.end_node_id, road.get_end_position()]]:
			check_almost((end[1] as Vector3).distance_to(_net.get_road_node(end[0]).position), 0.0, 0.001, "every road ends on its node")
	var after := _state()
	check_true(CommandStack.undo(), "one undo")
	check_eq([_net.capture_state(), EconomyManager.get_balance_cents()], before.slice(0, 2), "undone exactly")
	check_true(CommandStack.redo(), "one redo")
	check_eq(_state(), after, "redone exactly")
	_end_plan()


func test_a_plan_with_moves_is_dropped_or_refused_whole() -> void:
	_begin_plan()
	var before := _state()
	_tool.set_option(&"mode", "Move")
	_drag(Vector2.ZERO, Vector2(8, 6))
	_drag(Vector2(50, 0), Vector2(70, 8))
	check_true(ToolService.road_plan_intent(&"discard"), "discarded")
	check_eq(_state(), before, "without a trace")
	check_false(_view().is_leaving_shown(), "nor a picture")
	ToolService.activate_tool(_tool)
	_tool.set_option(&"mode", "Move")
	_drag(Vector2.ZERO, Vector2(8, 6))
	_road(Vector3(-40, 0, 90), Vector3(40, 0, 90))
	var changed := _state()
	check_false(ToolService.road_plan_intent(&"apply"), "a plan for another district is refused")
	check_eq(_state(), changed, "and nothing of it is built")
	_press(8, 6)
	_move(9, 9, true)
	_button(false, 9, 9)
	check_eq(ToolService.road_plan_snapshot()["items"].size(), 1, "nor can it grow")
	_end_plan()


func test_a_curved_road_moves_with_its_bends_and_lanes() -> void:
	_begin_plan()
	var road := _net.get_segment(_net.nearest_segment(Vector2(25, 0), 1.0)["segment_id"])
	road.lane_edits = [{"id": "l", "side": 1, "from_m": 10.0, "to_m": 45.0}] as Array[Dictionary]
	check_eq(RoadNodeMove.lane_problem(road, 50.0), "", "a longer road keeps its lane")
	check_false(RoadNodeMove.lane_problem(road, 40.0).is_empty(), "a shorter one would cut it")
	road.lane_edits = [] as Array[Dictionary]
	var points := PackedVector3Array([Vector3(80, 0, 0), Vector3(100, 0, 20), Vector3(120, 0, 0)])
	var net := RoadNetwork.new()
	var a := net.add_node(points[0])
	var plan := net.plan_placement(a.id, points[0], points[2], _library.get_profile(&"street"), true, 8.0)
	net.apply_plan(plan)
	var curve: RoadSegment = net.get_segments()[0]
	curve.curve_knots = PackedVector3Array([points[0], curve.sample_point(curve.get_length() * 0.5), points[2]])
	curve.curve_tangents = PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	var far := net.find_node_within(Vector2(120, 0), 0.1)
	var move := RoadNodeMove.new(net, far)
	var out := move.plan(Vector3(80, 0, 40))
	check_true(out["ok"], "a curve end moves: %s" % out["reason"])
	check_true(RoadNodeMove.apply(net, out), "and can be applied")
	check_eq(curve.curve_knots[0], points[0], "the first knot stays")
	check_eq(curve.curve_knots[2], Vector3(80, 0, 40), "the last one goes along")
	var off := curve.get_plan_polyline()
	var mid := Vector2(curve.curve_knots[1].x, curve.curve_knots[1].z)
	var best := INF
	for i in off.size() - 1:
		best = minf(best, Geometry2D.get_closest_point_to_segment(mid, off[i], off[i + 1]).distance_to(mid))
	check_true(best < 0.05, "the middle one lies on the road: %f" % best)
	check_almost(absf(curve.curve_tangents[1].z), 1.0, 0.001, "and points along it")
	move.close()
	net.free()
	_end_plan()


## Through the real controller: a map from above, a mouse, and the pack's lane handles.
func test_a_lane_plus_and_a_node_share_a_place() -> void:
	_begin_plan()
	ToolService.road_plan_intent(&"discard")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.own_world_3d = true
	get_tree_root().add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 180.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0, 100, 0), Vector3.ZERO, Vector3(0, 0, -1))
	camera.current = true
	var controller := InteractionController.new()
	viewport.add_child(controller)
	controller.ground_hit_provider = func(screen: Vector2) -> Dictionary:
		var at := camera.project_ray_origin(screen)
		return {"hit": true, "position": Vector3(at.x, 0, at.z), "normal": Vector3.UP}
	ToolService.activate_tool(_tool)
	check_true(controller.is_road_plan_view(), "the controller sees the plan")
	_tool.set_option(&"mode", "Straight")
	var beside := Vector2(50, 5.5)
	check_true(RoadTool.lanes_are_drawn, "added lanes are drawn by default")
	_mouse(controller, camera, beside)
	check_eq(RoadLaneInput.shown.size(), 6, "the road at the pointer shows its own")
	check_false(_view().is_start_shown(), "no start marker where a plus takes the click")
	_mouse(controller, camera, Vector2(30, 60))
	check_eq(RoadLaneInput.shown.size(), 0, "no plus on open ground")
	_mouse(controller, camera, beside)
	check_eq(RoadLaneInput.shown.size(), 6, "the road at the pointer shows its own")
	check_false(_view().is_start_shown(), "no start marker where a plus takes the click")
	for handle in RoadLaneInput.shown:
		var out := absf((handle["world"] as Vector3).z)
		check_true(out > _library.get_profile(&"street").get_total_width() * 0.5, "each just outside the pavement")
	_mouse(controller, camera, Vector2(50, 2))
	check_true(_view().is_start_shown(), "on the road the marker is back")
	_mouse(controller, camera, beside, 1)
	check_true(ToolService.road_lane_active(), "a click beside the end opens the lane panel")
	check_false(_tool.is_armed(), "and starts no road")
	_mouse(controller, camera, beside, -1)
	ToolService.road_lane_intent(&"cancel")
	_tool.set_option(&"mode", "Move")
	_mouse(controller, camera, beside)
	check_eq(RoadLaneInput.shown.size(), 0, "no plus in Move")
	_mouse(controller, camera, beside, 1)
	check_true(_tool.is_armed() and not ToolService.road_lane_active(), "the same place takes the node there")
	_mouse(controller, camera, Vector2(66, 0))
	_mouse(controller, camera, Vector2(66, 0), -1)
	check_eq(ToolService.road_plan_snapshot()["items"].size(), 1, "and moves it")
	_tool.set_option(&"mode", "Straight")
	_mouse(controller, camera, Vector2(30, 5.5))
	check_eq(RoadLaneInput.shown.size(), 0, "no lanes beside a plan that isn't built")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	RoadLaneInput.shown = []
	viewport.get_parent().remove_child(viewport)
	viewport.free()
	_end_plan()


## `button`: 1 press, -1 release, 0 only motion.
func _mouse(controller: InteractionController, camera: Camera3D, at: Vector2, button := 0) -> void:
	var event: InputEventMouse = InputEventMouseMotion.new()
	if button != 0:
		event = InputEventMouseButton.new()
		(event as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
		(event as InputEventMouseButton).pressed = button > 0
	event.position = camera.unproject_position(Vector3(at.x, 0, at.y))
	event.global_position = event.position
	controller._unhandled_input(event)


func test_nothing_is_refused_before_there_is_a_road() -> void:
	_begin_plan()
	_tool.set_option(&"mode", "Straight")
	_press(80, 80)
	check_eq(_tool.get_cost_preview()["reason"], "", "the first click alone is no road and no mistake")
	check_true(_tool.get_cost_preview()["valid"], "nor red")
	_tool.cancel()
	_net.add_node(Vector3(150, 0, 150))
	_tool._process(0.0)
	check_eq(ToolService.road_plan_snapshot()["reason"], "", "an empty plan goes on when the district changes")
	_drag(Vector2(80, 80), Vector2(110, 80))
	_net.add_node(Vector3(150, 0, -150))
	_tool._process(0.0)
	check_false(str(ToolService.road_plan_snapshot()["reason"]).is_empty(), "one with roads in it does not")
	_end_plan()


## With no camera of the district the plan still starts where the marker is, on planned roads too.
func test_the_marker_in_a_plan() -> void:
	_begin_plan()
	_tool.set_option(&"mode", "Straight")
	_drag(Vector2(-20, 90), Vector2(20, 90))
	_tool.cancel()
	for at: Vector2 in [Vector2(19.5, 90.4), Vector2(3, 90.8), Vector2(49.4, 0.3), Vector2(90, -70)]:
		_move(at.x, at.y)
		check_true(_view().is_start_shown(), "a marker at %s" % at)
		var marked: Vector3 = _tool._start_spot(_hit(at.x, at.y))["position"]
		_press(at.x, at.y)
		_move(at.x + 5, at.y - 40)
		check_eq(_tool._plan.get("start_position"), marked, "the road starts on the marker (%s)" % at)
		_tool.cancel()
	_end_plan()


func test_driveways_and_communities_hold_their_streets() -> void:
	_begin_plan()
	var helper: RefCounted = load("res://tests/test_bm5_1_r.gd").new()
	var parcels: ParcelManager = helper._with_lots([Rect2(-30, -30, 20, 24)] as Array[Rect2])
	parcels.get_parcels()[0].community_id = &"com_1"
	var old := ServiceLocator.get_service(&"parcels")
	if old != null:
		ServiceLocator.unregister(&"parcels", old)
	ServiceLocator.register(&"parcels", parcels)
	check_true(parcels.get_parcels()[0].is_community_lot(), "a community lot")
	var middle := _node(0, 0)
	check_eq(RoadNodeMove.locked(_net, middle, true), RoadNodeMove.TEXT_COMMUNITY, "its street stays")
	check_eq(RoadNodeMove.locked(_net, _node(50, 0), true), "", "the others don't")
	_tool.set_option(&"mode", "Move")
	_press(0, 0)
	check_false(_tool.is_armed(), "it can't be taken")
	ServiceLocator.unregister(&"parcels", parcels)
	if old != null:
		ServiceLocator.register(&"parcels", old)
	parcels.free()
	_end_plan()


func test_cost_of_a_preview_step() -> void:
	_begin()
	for x in 6:
		_road(Vector3(-150 + x * 50, 0, 0), Vector3(-100 + x * 50, 0, 0))
	_road(Vector3(0, 0, 0), Vector3(0, 0, 120))
	_tool.set_option(&"mode", "Move")
	_press(0, 0)
	var began := Time.get_ticks_usec()
	for i in 20:
		_move(i * 0.4, 6 + i * 0.3, true)
	print("INFO move step ms ", (Time.get_ticks_usec() - began) / 20000.0)
	var build := Time.get_ticks_usec()
	for road: RoadSegment in _tool._plan["rows"]:
		RoadMeshBuilder.build(road, 0.0, 0.0, RoadRoot.ground_sampler())
	print("INFO real meshes ms ", (Time.get_ticks_usec() - build) / 1000.0)
	_end()


# --- street nodes in the Community planner -----------------------------------


class PlanContext:
	extends RefCounted
	var result := {}
	var edits: Array = []
	var previews: Array = []
	var closed := 0

	func get_preview_result() -> Dictionary:
		return result

	func preview_edit(record: Dictionary) -> void:
		previews.append(record)

	func apply_edit(record: Dictionary, _label: String) -> bool:
		edits.append(record)
		return true

	func cancel_gesture() -> void:
		closed += 1

	func metres_per_pixel(_point: Vector2) -> float:
		return 0.1


func _street(key: StringName, a: StringName, b: StringName, from: Vector2, to: Vector2) -> Dictionary:
	return {"key": key, "a": a, "b": b, "points": PackedVector2Array([from, to]), "half_width": 5.0,
		"class": &"local", "profile_id": &"street", "is_curve": false, "bulge": 0.0}


## An entrance at the bottom, a junction in the middle, two ends.
func _planner() -> Array:
	RoadAngles.chosen = 0
	var context := PlanContext.new()
	context.result = {"revision": 1, "street_graph": {
		"nodes": [
			{"key": &"entry", "pos": Vector2(0, 60), "kind": &"entry"},
			{"key": &"mid", "pos": Vector2.ZERO, "kind": &"junction"},
			{"key": &"left", "pos": Vector2(-50, 0), "kind": &"bulb"},
			{"key": &"right", "pos": Vector2(50, 0), "kind": &"bulb"},
		],
		"edges": [
			_street(&"e1", &"entry", &"mid", Vector2(0, 60), Vector2.ZERO),
			_street(&"e2", &"left", &"mid", Vector2(-50, 0), Vector2.ZERO),
			_street(&"e3", &"mid", &"right", Vector2.ZERO, Vector2(50, 0)),
		],
	}}
	var module := StreetEditModule.new()
	module.activate(context)
	return [module, context]


func test_planner_nodes_are_shown_and_held() -> void:
	var made := _planner()
	var module: StreetEditModule = made[0]
	var context: PlanContext = made[1]
	var view := module.get_shape_view()
	check_eq(view["handles"].size(), 4, "every street node is shown")
	check_eq(view["handles"].filter(func(row: Dictionary) -> bool: return row["kind"] == &"fixed").size(), 1, "the entrance apart")
	module.move_to(Vector2(50, 1))
	check_true(module.get_shape_view()["handles"][3]["hot"], "the node under the pointer lights up")
	module.move_to(Vector2(0, 60))
	check_false(str(module.get_shape_view()["hint"]).is_empty(), "the entrance says why it stays")
	module.press_at(Vector2(0, 60))
	check_false(module.is_gesture_open(), "and is not taken")
	module.press_at(Vector2(50, 0))
	module.release_at(Vector2(50, 0))
	check_true(module.is_gesture_open(), "a click takes a node")
	module.move_to(Vector2(70, 9))
	check_eq(context.previews[-1]["pos"], Vector2(70, 0), "straight on from its street")
	view = module.get_shape_view()
	check_eq(view["streets"].size(), 2, "the street leaving and the street coming")
	check_eq((view["streets"][1]["points"] as PackedVector2Array)[1], Vector2(70, 0), "at the new place")
	check_eq(view["streets"][1]["half_width"], 5.0, "at its real width")
	module.press_at(Vector2(70, 9))
	module.release_at(Vector2(70, 9))
	check_eq(context.edits.size(), 1, "the second click is one edit")
	check_eq(context.edits[0]["pos"], Vector2(70, 0), "where the preview was")
	check_false(module.is_gesture_open(), "and it is over")
	check_eq(module.get_shape_view()["streets"].size(), 0, "nothing of the preview stays")


func test_planner_drag_shift_and_cancel() -> void:
	var made := _planner()
	var module: StreetEditModule = made[0]
	var context: PlanContext = made[1]
	module.press_at(Vector2(50, 0))
	module._shift = true
	module.move_to(Vector2(70, 9))
	module.release_at(Vector2(70, 9))
	check_eq(context.edits[0]["pos"], Vector2(70, 9), "Shift frees the angle; press, drag, release")
	module._shift = false
	RoadAngles.chosen = 2
	module.press_at(Vector2(50, 0))
	module.release_at(Vector2(50, 0))
	module.move_to(Vector2(72, 13))
	check_eq(context.previews[-1]["pos"], Vector2(72, 13), "the Roads tool's Free counts here too")
	check_true(module.step_back(), "Esc and the right button end it")
	check_false(module.is_gesture_open(), "nothing in hand")
	check_eq(context.edits.size(), 1, "nothing changed")
	check_false(module.step_back(), "and the next one is the session's")
	RoadAngles.chosen = 0


func test_no_numbers_over_street_nodes() -> void:
	var made := _planner()
	var result: Dictionary = made[1].result
	check_eq(AlignmentGuides.dimension_items(result, {"kind": &"node", "key": &"mid"}).size(), 0, "just the roads")
	check_eq(AlignmentGuides.dimension_items(result, {"kind": &"edge", "key": &"e2"}).size(), 1, "a street still tells its length")
	var label := Label3D.new()
	label.text = "45.0 m"
	label.font_size = 40
	label.pixel_size = 0.1
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	get_tree_root().add_child(label)
	var extent := DimensionLabels.text_extent(label)
	check_true(extent.y < extent.x * 0.6, "a label's pill is as high as its text, not as wide")
	label.free()


# --- a held terrain stroke beside a street ----------------------------------


## All meshes of the streets, their cuts and the cars' plan, to the bit.
func _picture(root: RoadRoot) -> Dictionary:
	var out := {"aprons": root._aprons.duplicate(), "raises": root._raises.duplicate()}
	for child: MeshInstance3D in root.meshes.get_children():
		var parts := []
		for i in child.mesh.get_surface_count():
			parts.append(child.mesh.surface_get_arrays(i))
		out[String(child.name)] = hash(parts)
	out["cars"] = root._traffic._slots.map(func(slot: Variant) -> Array:
		return [slot.start_time, slot.rank, hash([slot.circuit.times, slot.circuit.curve.get_baked_points()]) if slot.circuit != null else 0])
	out["parked"] = root._traffic._parked
	return out


func _frame(root: RoadRoot, run_due: bool) -> void:
	TerrainService._process(0.0)
	if root._rebuild_queued:
		root._rebuild_deferred()
	root._refresh._next_ms = 0 if run_due else Time.get_ticks_msec() + 60000
	if root._refresh._is_watching():
		root._refresh._on_frame()


func test_streets_after_a_stroke_are_the_same_to_the_bit() -> void:
	var old_canvas := TerrainService.get_canvas()
	var services := {}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels"]:
		services[key] = ServiceLocator.get_service(key)
		if services[key] != null:
			ServiceLocator.unregister(key, services[key])
	CommandStack.clear()
	EconomyManager.reset()
	EconomyManager.credit(100000000, "test")
	GridManager.configure_district({})
	var canvas := TerrainCanvas.new()
	canvas.auto_flush = false
	canvas.configure(null, false)
	TerrainService.register_canvas(canvas)
	var root: RoadRoot = load("res://systems/roads/RoadRoot.tscn").instantiate()
	get_tree_root().add_child(root)
	var profile := RoadProfileLibrary.new(false).get_profile(&"street")
	root.network.apply_plan(root.network.plan_placement(&"", Vector3(-60, 0, 0), Vector3(60, 0, 0), profile))
	root.network.apply_plan(root.network.plan_placement(&"", Vector3(0, 0, 0), Vector3(0, 0, 50), profile))
	root._rebuild()
	var tool := TerrainTool.new()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	tool.brush.mode = TerrainBrush.Mode.RAISE
	tool.brush.radius = 9.0
	var flat := _picture(root)
	for ends: StringName in [&"commit", &"cancel"]:
		check_true(tool.begin_stroke(Vector2(20, 12)), "a stroke beside the street")
		var mid := _picture(root)
		for i in 12:
			tool.brush.center = Vector2(20 + i, 9)
			tool.tick_stroke(0.2)
			_frame(root, false)
			check_eq(_picture(root), mid, "the streets wait for their turn")
		var cars: Variant = _picture(root)["cars"]
		_frame(root, true)
		check_true(_picture(root) != mid, "then they follow the ground")
		check_true(root._refresh._is_watching(), "and the stroke goes on")
		check_eq(_picture(root)["cars"], cars, "the traffic waits")
		tool.tick_stroke(0.2)
		tool.call(ends)
		_frame(root, false)
		_frame(root, false)
		check_false(root._refresh._is_watching(), "all is done after the stroke")
		var kept := _picture(root)
		root._rebuild()
		check_eq(kept, _picture(root), "%s: the same as built from scratch" % ends)
		if ends == &"commit":
			check_true(kept != flat, "the ground did move")
			CommandStack.undo()
			_frame(root, false)
		check_eq(_picture(root), flat, "%s: and back where it was" % ends)
	ToolService.deactivate()
	for node: Node in [tool, root]:
		node.free()
	TerrainService.unregister_canvas(canvas)
	canvas.free()
	if is_instance_valid(old_canvas):
		TerrainService.register_canvas(old_canvas)
	RoadService.set_network(null)
	for key: StringName in services:
		if is_instance_valid(services[key]):
			ServiceLocator.register(key, services[key])
	CommandStack.clear()
	EconomyManager.reset()
