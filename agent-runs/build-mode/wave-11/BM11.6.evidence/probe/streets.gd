extends "ui.gd"
## The Community planner: moving a street node in a plan that is not built yet.

func plan_area(area: Rect2) -> void:
	var session: CommunityPlannerSession = ServiceLocator.get_service(&"community_planner")
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(3)
	var plan := CommunityPlan.new()
	var c := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
	for i in 4:
		var edge := CommunityEdge.new()
		edge.start = c[i]
		edge.end = c[(i + 1) % 4]
		plan.edges.append(edge)
	plan.sanitise()
	var snap := plan.to_snapshot()
	snap["entries"] = [{"id": "entry_1", "edge_index": 2, "t_along_edge": 0.5, "mode": 0}]
	if not session.is_active():
		session.set_active(true)
	session.request_planner_action(&"load_plan", {"plan": snap})
	session.request_planner_action(&"select_step", {"step": &"streets"})
	session.request_planner_action(&"select_pattern", {"pattern": &"grid"})
	await frames(40)


func run() -> void:
	await begin()
	await mode(GameState.Mode.COMMUNITY)
	await plan_area(Rect2(-90, -70, 180, 140))
	var session: CommunityPlannerSession = ServiceLocator.get_service(&"community_planner")
	await aim(Vector2(0, 0), 20.0, 52.0, 150.0)
	print("INFO step ", session.get_step(), " tool ", ToolService.get_active_tool())
	var graph: Dictionary = session.get_preview_result().get("street_graph", {})
	var spots: Array = graph.get("nodes", []).map(func(n: Dictionary) -> Array: return [n["key"], n["pos"], n["kind"]])
	print("INFO nodes ", spots)
	await go(Vector2(5, 60))
	await picture("3_streets")
	var from := Vector2.INF
	for row: Array in spots:
		if row[2] != &"entry" and (row[1] as Vector2).length() < from.length():
			from = row[1]
	print("INFO node at ", from)
	await go(from)
	await frames(5)
	await picture("3_over_node")
	press(from, true)
	await frames(2)
	await go(from + Vector2(13, 9), true)
	await picture("3_moving")
	await frames(20)
	await picture("3_moving_settled")
	press(from + Vector2(13, 9), false)
	await frames(1)
	await picture("3_released")
	await frames(30)
	await picture("3_after")
	print("INFO undo depth ", session.undo_depth(), " overrides ", session.get_plan_snapshot().get("overrides"))
	if tag == "before":
		return
	# Click, move without a button, click: an end of a street, on the clean angle.
	var tool: ToolBase = ToolService.get_active_tool()
	var module: StreetEditModule = session._active_module
	var end := Vector2.INF
	for row: Array in spots:
		if row[2] == &"bulb" and (end == Vector2.INF or row[1].x > end.x):
			end = row[1]
	var depth := session.undo_depth()
	await tick(end)
	check(module.is_gesture_open(), "a click takes the street end")
	await go(end + Vector2(3, 14))
	await frames(4)
	await picture("3_click_moving")
	await key(KEY_ESCAPE)
	await frames(4)
	check(not module.is_gesture_open() and session.get_step() == &"streets" and ToolService.get_active_tool() == tool, "Esc drops it and stays in Streets")
	check(session.undo_depth() == depth, "and changes nothing")
	await tick(end)
	button(px(at), MOUSE_BUTTON_RIGHT, true)
	await frames(1)
	button(px(at), MOUSE_BUTTON_RIGHT, false)
	await frames(4)
	check(not module.is_gesture_open() and session.get_step() == &"streets", "so does the right button")
	await tick(end)
	await tick(end + Vector2(3, 14))
	await frames(40)
	check(session.undo_depth() == depth + 1, "the second click is one step")
	print("INFO moved ", session.get_plan_snapshot().get("overrides")[-1])
	await picture("3_click_done")
	session.undo()
	await frames(40)
	check(session.undo_depth() == depth, "undone in one")
