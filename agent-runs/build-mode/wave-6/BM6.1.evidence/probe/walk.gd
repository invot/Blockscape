extends "res://agent-runs/build-mode/wave-6/BM6.3.evidence/probe/fence.gd"
## BM6.1 in the real window with synthetic mouse and keys, throwaway user folder: a path
## through a fence to a house, wider, entrance locked, path moved, all undone; then three
## windows joined and let down in the builder. walk.gd

const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	fences = ServiceLocator.get_service(&"fences")
	tool = main.find_children("*", "FenceTool", true, false)[0]
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	camera = main.get_node("%RTSCamera3D")
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	EventBus.toast.connect(func(_l: int, text: String) -> void: print("INFO toast ", text))
	await add_community(Rect2(-90, -90, 180, 170), Vector2(20, 30), 80.0)
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var plan := design("House", [[Rect2(0, 0, 10, 7), 0, 2, {"roof": "gable"}]])
	Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	var house := build_on(lot, plan)
	check(house != null, "a house")
	await frames(30)
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(30)
	var service: Object = ServiceLocator.get_service(&"building_links")
	check(service != null, "the house answers paths")
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	# The garden side, away from the street.
	var wall := middle - out * face
	var line := wall - out * 5.0
	await look(wall - out * 1.5, 0.0 if out.y < 0 else 180.0, 38.0, 22.0)
	CommandStack.commit(fences.build_fence(&"cedar", 1.2, PackedVector2Array([line - side * 8, line + side * 8])))
	var id: StringName = fences.get_fences()[0]["id"]
	CommandStack.clear()
	var steps: Array[Dictionary] = [_world()]
	var tool_path: PathTool = main.find_children("*", "PathTool", true, false)[0]
	await act(&"path_pick:brick")
	tool_path.set_option(&"shape", 1)
	tool_path.set_option(&"width", 1.4)
	var from := line - out * 3.0 + side * 1.2
	var to := wall + side * 1.2 - out * 0.05
	await drag([from, to], 0.0, "1_drawing")
	print("INFO link preview ", str(tool_path.get_link_preview()).left(300) if tool_path.has_method(&"get_link_preview") else "none")
	steps.append(_world())
	ToolService.deactivate()
	_report("path", id, house)
	var rows: Array = service.get_links(house.id)
	check(rows.size() == 1 and str(rows[0]["kind"]) == "door", "the path made a single door")
	check(fences.get_links(id).size() == 1, "and a gate")
	await frames(20)
	await shot("2_path")
	var piece := _path_at(line + side * 1.2)
	check(piece != null, "the path stands")
	if piece == null:
		return
	await _edit(piece, piece.get_plan_polyline(), 2.4)
	steps.append(_world())
	rows = service.get_links(house.id)
	check(rows.size() == 1 and str(rows[0]["kind"]) == "double", "wider: double doors")
	await frames(20)
	await shot("3_wider")
	check(service.link_action(house.id, int(rows[0]["id"]), &"lock"), "the entrance is locked")
	steps.append(_world())
	var moved := PackedVector2Array()
	for p in piece.get_plan_polyline():
		moved.append(p - side * 4.0)
	await _edit(_path_at(line + side * 1.2), moved, 2.4)
	steps.append(_world())
	rows = service.get_links(house.id)
	_report("moved", id, house)
	check(rows.size() == 2 and str(rows[0]["state"]) == "locked" and str(rows[1]["state"]) == "offer", "the locked door stays, a new one is suggested")
	SelectionService.set_selection(house)
	await frames(30)
	await shot("4_locked_moved")
	SelectionService.clear_selection()
	for i in range(steps.size() - 2, -1, -1):
		await key(KEY_Z, true)
		await frames(5)
		_same(steps[i], "Ctrl+Z %d" % (steps.size() - 1 - i))
	await frames(20)
	await shot("5_undone")
	# The builder.
	EventBus.action_requested.emit(&"edit_shell", house)
	await frames(60)
	var root: Node = main.find_children("*", "BuildingRoot", true, false)[0]
	var builder: BlockBuilder = root.get_builder()
	check(builder != null and builder.is_open(), "the builder is open")
	var session := builder.session
	check(not session.dirty, "opening changed nothing")
	var windows: Array[Vector4i] = []
	var door := session.plan.auto_door()
	for cell: Vector3i in session.plan.cells:
		if cell.y == 0 and session.plan.shows_wall(cell, 2) and session.plan.detail_at(cell, 2, door) in [&"window", &"tall"]:
			windows.append(Vector4i(cell.x, 0, cell.z, 2))
	windows.sort()
	print("INFO garden windows ", windows)
	for key_ in windows:
		session.select_surface(Vector3i(key_.x, 0, key_.z), 2)
		session.request_action(&"choose", {"field": &"detail", "value": &"window", "scope": &"surface"})
	session.select_mass(1)
	session.select_surface(Vector3i(windows[1].x, 0, windows[1].z), 2)
	session.request_action(&"set_scope", {"value": &"surface"})
	builder.yaw = 0.25 + PI
	await frames(30)
	await shot("6_builder_before")
	check(session.request_action(&"join_windows", {"count": 3}), "three windows joined")
	await frames(30)
	await shot("7_joined")
	check(session.request_action(&"lower_opening"), "let down to the floor")
	await frames(30)
	await shot("8_lowered")
	var money := EconomyManager.get_balance_cents()
	session.request_action(&"build")
	await frames(20)
	if builder.is_open():
		session.request_action(&"build")
		await frames(20)
	check(not builder.is_open(), "applied")
	print("INFO charged ", money - EconomyManager.get_balance_cents())
	await frames(40)
	await shot("9_applied")
	await key(KEY_Z, true)
	await frames(10)
	_same(steps[0], "undo Apply")
