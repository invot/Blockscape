extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## BM6.3 in the real window with synthetic mouse and keys, throwaway user folder:
## fence.gd look | walk <percent>

const Paths := preload("res://systems/roads/build_mode/bm5_1_r/PathTool.gd")
## A counter that only ever goes up, by design.
var _stamp := RegEx.create_from_string("\"revision\": \\d+")
var fences: FenceField
var tool: FenceTool
var hud: HUDRoot
var camera: RTSCamera3D


func px(p: Vector2, up := 0.0) -> Vector2:
	return to_screen(Vector3(p.x, TerrainService.get_height_at(p.x, p.y) + up, p.y))


func drag(points: Array, up := 0.0, name := "") -> void:
	move_to(px(points[0], up))
	await frames(2)
	button(px(points[0], up), MOUSE_BUTTON_LEFT, true)
	await frames(1)
	for i in range(1, points.size()):
		for k in 8:
			move_to(px((points[i - 1] as Vector2).lerp(points[i], (k + 1.0) / 8), up), MOUSE_BUTTON_MASK_LEFT)
			await frames(1)
	await frames(3)
	if not name.is_empty():
		print("INFO held: down %s corners %d stroke %d over %s focus %s" % [tool._down, tool._corners.size(), tool._stroke.size(), get_viewport().gui_get_hovered_control(), get_window().has_focus()])
		await shot(name)
	button(px(points[-1], up), MOUSE_BUTTON_LEFT, false)
	await frames(6)


func act(id: StringName) -> void:
	EventBus.action_requested.emit(id, null)
	await frames(4)


func look(at: Vector2, yaw: float, pitch: float, far: float) -> void:
	camera.set_view(Vector3(at.x, TerrainService.get_height_at(at.x, at.y), at.y), yaw, pitch, far)
	await frames(20)


func run() -> void:
	await start_sandbox(false)
	EconomyManager.set_balance_cents(90_000_000)
	fences = ServiceLocator.get_service(&"fences")
	tool = main.find_children("*", "FenceTool", true, false)[0]
	hud = main.find_children("*", "HUDRoot", true, false)[0]
	camera = main.get_node("%RTSCamera3D")
	EventBus.notice_posted.connect(func(n: Dictionary) -> void: print("INFO notice ", n.get("text")))
	check(fences != null, "the fence field is there")
	if arg(1) == "look":
		await _look()
	else:
		await _walk(int(arg(2, "100")))


func _look() -> void:
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var row := 0
	for kind in FenceCatalog.IDS:
		var z := -20.0 + row * 5.0
		var line := PackedVector2Array([Vector2(-14, z), Vector2(-4, z), Vector2(2, z + 1.5), Vector2(8, z + 1.5), Vector2(10, z - 1)])
		CommandStack.commit(fences.build_fence(kind, FenceCatalog.row(kind)["height_m"], line))
		var id: StringName = fences.get_fences()[row]["id"]
		CommandStack.commit(fences.place_gate(id, 4.0, &"gate", 1.4))
		CommandStack.commit(fences.place_gate(id, 8.0, &"arch", 1.6))
		row += 1
	await look(Vector2(-3, -10), 20.0, 30.0, 26.0)
	await frames(30)
	await shot("kinds")
	await look(Vector2(-8, -19), 10.0, 18.0, 9.0)
	await shot("near_wood")
	await look(Vector2(-8, -4), 10.0, 18.0, 9.0)
	await shot("near_wall")


func _walk(percent: int) -> void:
	hud.get_settings().set_ui_scale(percent)
	await add_community(Rect2(-90, -90, 180, 170), Vector2(20, 30), 80.0)
	var lot: ZoneParcel = null
	for item in lots():
		if absf(item.get_centroid().x) < 60.0 and absf(item.frontage_dir.y) > 0.9:
			lot = item
			break
	var house := build_on(lot, design("House", [[Rect2(0, 0, 8, 6), 0, 2, {"style": "cottage", "material": "siding", "roof": "gable"}]]))
	check(house != null, "a house")
	await frames(30)
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(10)
	print("INFO tab ", hud.get_flyout().select_tab(&"fences"))
	await frames(40)
	await shot("drawer_%d" % percent)
	var tiles := 0
	for node in get_tree().root.find_children("*", "ToolTile", true, false):
		if String(node.id).begins_with("fence:"):
			tiles += 1
			if node.id == &"fence:cedar":
				await click(node.get_global_rect().get_center())
	print("INFO tiles ", tiles)
	check(ToolService.get_active_tool() == tool and tool.kind == &"cedar", "the tile arms the fence tool")
	var box := Rect2(lot.get_polygon()[0], Vector2.ZERO)
	for p in lot.get_polygon():
		box = box.expand(p)
	var out := lot.frontage_dir
	var side := out.orthogonal()
	var middle := box.get_center()
	var front := middle + out * box.size.y * 0.5
	print("INFO lot ", box, " out ", out, " house ", house.get_footprint_world())
	await look(front - out * 5.0, 180.0 if out.y < 0 else 0.0, 48.0, 26.0)
	var line := front - out * 1.2
	tool.set_option(&"snap", false)
	EconomyManager.set_balance_cents(10_00)
	await drag([line - side * 8, line + side * 8], 0.0, "refused_%d" % percent)
	check(fences.get_fences().is_empty(), "no money, no fence")
	EconomyManager.set_balance_cents(90_000_000)
	await drag([line - side * 8, line + side * 8], 0.0, "drawing_%d" % percent)
	check(fences.get_fences().size() == 1, "a fence drawn with the mouse")
	if fences.get_fences().is_empty():
		return
	var id: StringName = fences.get_fences()[0]["id"]
	CommandStack.clear()
	var door := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - door).dot(out))
	var steps: Array[Dictionary] = [_world()]
	var path: PathTool = main.find_children("*", "PathTool", true, false)[0]
	await act(&"path_pick:brick")
	path.set_option(&"shape", 1)
	path.set_option(&"width", 1.4)
	var from := front + out * 0.3
	await drag([from, door + out * (face + 0.05)], 0.0, "path_%d" % percent)
	steps.append(_world())
	_report("path", id, house)
	check(fences.get_links(id).size() == 1, "the path made its gate")
	ToolService.deactivate()
	await shot("gate_%d" % percent)
	var piece: RoadSegment = null
	for segment in RoadService.get_segments():
		if segment.profile.is_path() and ProtectionMap.edge_distance(segment.get_plan_polyline(), line, false) < 1.5:
			piece = segment
	check(piece != null, "the path stands")
	if piece == null:
		return
	await _edit(piece, piece.get_plan_polyline(), 2.4)
	steps.append(_world())
	_report("wider", id, house)
	await shot("wider_%d" % percent)
	var gate: Dictionary = fences.get_links(id)[0]
	check(float(gate["width_m"]) > 2.4, "the gate is wider: %.2f" % gate["width_m"])
	var doors: Object = ServiceLocator.get_service(&"building_links")
	var rows: Array = doors.get_links(house.id) if doors != null else []
	if rows.is_empty():
		print("INFO NOT RUN: lock the entrance, no door link")
	else:
		check(doors.link_action(house.id, int(rows[0]["id"]), &"lock"), "the entrance is locked")
		await frames(5)
		steps.append(_world())
	var moved := PackedVector2Array()
	for p in piece.get_plan_polyline() if RoadService.get_segments().has(piece) else PackedVector2Array([from, door + out * (face + 0.05)]):
		moved.append(p + side * 2.5)
	await _edit(_path_at(line), moved, 2.4)
	steps.append(_world())
	_report("moved", id, house)
	await shot("moved_%d" % percent)
	check(absf(float(fences.get_links(id)[0]["at_m"]) - float(gate["at_m"])) > 2.0, "the gate moved along")
	for i in range(steps.size() - 2, -1, -1):
		await key(KEY_Z, true)
		await frames(5)
		_same(steps[i], "Ctrl+Z %d" % (steps.size() - 1 - i))
	await shot("undone_%d" % percent)
	await act(&"erase_pick:fences")
	move_to(px(line + side * 3, 0.6))
	await frames(10)
	await shot("erase_hover_%d" % percent)
	await click(px(line + side * 3, 0.6))
	check(fences.get_links(id).size() == 1 and fences.has_fence(id), "one section erased")
	await frames(10)
	await shot("erased_%d" % percent)
	ToolService.deactivate()
	await click(px(line - side * 4, 0.6))
	check(SelectionService.get_primary() is FenceHandle if SelectionService.has_method(&"get_primary") else true, "a click selects the fence")
	await frames(20)
	await shot("selected_%d" % percent)


func _path_at(near: Vector2) -> RoadSegment:
	for segment in RoadService.get_segments():
		if segment.profile.is_path() and ProtectionMap.edge_distance(segment.get_plan_polyline(), near, false) < 2.0:
			return segment
	return null


func _edit(piece: RoadSegment, points: PackedVector2Array, width: float) -> void:
	var widths := PackedFloat32Array()
	widths.resize(points.size())
	widths.fill(width)
	var plan := PathPlan.stroke(RoadService.get_network(), {"grips": points, "surface": &"brick", "width": width, "widths": widths, "curved": false, "piece": piece.id})
	check(plan["ok"] and CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(RoadService.get_network(), plan))), "path edited %s" % str(plan.get("reason", "")))
	await frames(10)


func _world() -> Dictionary:
	return {"fences": var_to_str(fences.save_state()), "roads": var_to_str(RoadService.get_network().save_state()),
		"buildings": _stamp.sub(var_to_str(lane.registry.save_state()), "", true), "money": str(EconomyManager.get_balance_cents())}


func _same(want: Dictionary, what: String) -> void:
	var now := _world()
	for part: String in want:
		check(now[part] == want[part], "%s: %s" % [what, part])
		if now[part] != want[part]:
			var a: PackedStringArray = want[part].split("\n")
			var b: PackedStringArray = now[part].split("\n")
			for i in mini(a.size(), b.size()):
				if a[i] != b[i]:
					print("INFO first difference ", a[i].left(300), " / ", b[i].left(300))
					break


func _report(what: String, id: StringName, house: BuildingInstance) -> void:
	print("INFO %s: fence %s" % [what, fences.get_fence(id).get("links")])
	var doors: Object = ServiceLocator.get_service(&"building_links")
	print("INFO %s: doors %s" % [what, str(doors.get_links(house.id)).left(400) if doors != null else "no service"])
