extends "streets.gd"
## Cost of one pointer step while a street node of a plan with 300 lots is dragged.

func run() -> void:
	await begin()
	quiet_window()
	await mode(GameState.Mode.COMMUNITY)
	await plan_area(Rect2(-190, -190, 380, 330))
	var session: CommunityPlannerSession = ServiceLocator.get_service(&"community_planner")
	for pair: Array in [["lot_width_m", 11.0], ["lot_depth_m", 20.0], ["block_length_m", 160.0]]:
		session.request_planner_action(&"set_param", {"key": StringName(pair[0]), "value": pair[1]})
	session.evaluate_preview_now()
	for i in 600:
		if session.get_preview_result().get("street_graph", {}).has("nodes"):
			break
		await frames(1)
	await frames(30)
	var graph: Dictionary = session.get_preview_result()["street_graph"]
	print("RESULT nodes %d streets %d lots %d" % [graph["nodes"].size(), graph["edges"].size(), session.get_preview_result().get("lots", []).size()])
	var from := Vector2.INF
	for node: Dictionary in graph["nodes"]:
		if node["kind"] != &"entry" and (node["pos"] as Vector2).length() < from.length():
			from = node["pos"]
	await aim(Vector2.ZERO, 0.0, 55.0, 260.0)
	await hover(from)
	press(from, true)
	await frames(2)
	var step: Array[float] = []
	var frame: Array[float] = []
	for i in 120:
		var event := InputEventMouseMotion.new()
		event.position = px(from + Vector2(i * 0.08, i * 0.05))
		event.global_position = event.position
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		var began := Time.get_ticks_usec()
		get_tree().root.push_input(event, true)
		step.append((Time.get_ticks_usec() - began) / 1000.0)
		await get_tree().process_frame
		frame.append((Time.get_ticks_usec() - began) / 1000.0)
	step.sort()
	frame.sort()
	print("RESULT street node: step ms p50 %.2f p95 %.2f max %.2f | frame ms p50 %.2f p95 %.2f max %.2f" % [step[60], step[114], step[119], frame[60], frame[114], frame[119]])
	if tag == "before":
		return
	var root: Node = main.find_children("*", "CommunityRoot", true, false)[0]
	var view := session.get_shape_view()
	for name: String in ["view", "draw", "no streets", "no guides", "no handles"]:
		var some := view.duplicate()
		some.erase(name.trim_prefix("no "))
		var began := Time.get_ticks_usec()
		for i in 20:
			if name == "view":
				session.get_shape_view()
				continue
			root._handles._fingerprint = 0
			root._handles.draw(some, get_viewport().get_camera_3d() if main == null else main.get_node("%RTSCamera3D"))
		print("INFO   %s %.2f ms" % [name, (Time.get_ticks_usec() - began) / 20000.0])
	print("INFO   streets %d vertices %d" % [view["streets"].size(), root._handles.get_vertex_count()])
