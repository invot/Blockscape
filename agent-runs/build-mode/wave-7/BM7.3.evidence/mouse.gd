extends "res://agent-runs/build-mode/wave-7/BM7.3.evidence/probe.gd"
## BM7.3 acceptance with the mouse and keys: porch and balcony drawn, finished,
## pulled by every grab point, refused past the lot line, undone, redone, applied,
## saved and loaded. Args: UI scale.

var builder: BlockBuilder
var front := 0.0
var home_id: StringName


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var plan := design("Porch house", [[Rect2(0, 0, 10, 7), 0, 2, {}]])
	BlockSession.Choices.set_family(plan, &"suburban", {"scope": &"building", "part": 1, "surface": {}})
	plan.rebuild_cells()
	var home := build_on(lot, plan)
	check(home != null, "a house stands")
	if home == null:
		return
	home_id = home.id
	open(lot.id)
	await frames(90)

	await view(0.45, 0.55, 27.0, Vector3(5, 1.5, 2))
	var porch := await porch_part()
	if porch == 0:
		return
	var balcony := await balcony_part()
	await closeups(porch, balcony, "drawn")
	await copy_part(porch)
	await handles_part(porch, "porch")
	await steps_part(porch)
	if balcony != 0:
		await handles_part(balcony, "balcony")
	await refusals(porch)
	await keep_part(lot.id, porch, balcony)


func open(lot: StringName) -> void:
	builder = lane.open_builder(lane.registry.get_instance(home_id), lot)
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	front = builder.yaw - 0.6


func view(turn: float, tilt: float, away: float, at: Vector3) -> void:
	builder.yaw = front + turn
	builder.pitch = tilt
	builder.distance = away
	builder.target = builder._world(at)
	builder._aim()
	await frames(20)


## Plan metres to the window.
func at_plan(point: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(point)) / builder._stretch() + builder.global_position


func drag(a: Vector2, b: Vector2, mid_shot: String = "") -> void:
	move_to(a)
	await frames(5)
	button(a, MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in 12:
		move_to(a.lerp(b, (i + 1) / 12.0), MOUSE_BUTTON_MASK_LEFT, (b - a) / 12.0)
		await frames(2)
	await frames(10)
	if not mid_shot.is_empty():
		await shot("%s_%d" % [mid_shot, percent])
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(20)


func panel() -> Node:
	return hud.find_child("AttachPanel", true, false)


func entries() -> Node:
	return hud.find_child("AttachEntries", true, false)


## Click a wall of the house, then Exterior.
func exterior(wall: Vector3) -> void:
	await click(at_plan(wall))
	await frames(20)
	check(session.selected == 1 and hud._inspector.visible, "the house is picked by clicking its wall")
	await press(hud._tabs[&"exterior"][0], "Exterior tab")
	clipped("exterior")


## Open a kind's presets; the row may still be open from before.
func kind(type: StringName) -> void:
	if entries()._open != type:
		await press(entries().type_buttons[type], String(type))


func porch_part() -> int:
	await exterior(Vector3(8.5, 1.6, 0))
	await kind(&"porch")
	await shot("m_entries_%d" % percent)
	var page: Node = hud._tabs[&"exterior"][1]
	check(page.get_child(0) == entries(), "the entries lead the Exterior page")
	await press(entries().preset_buttons[&"porch_covered"], "Covered porch")
	check(session.tool == &"attach", "the preset arms the tool")
	key(KEY_ESCAPE)
	await frames(10)
	check(session.tool == &"select", "Esc leaves the tool")
	await exterior(Vector3(8.5, 1.6, 0))
	await kind(&"porch")
	await press(entries().preset_buttons[&"porch_covered"], "Covered porch")
	var a := at_plan(Vector3(2, 0, -0.1))
	var b := at_plan(Vector3(7, 0, -2.2))
	move_to(a)
	await frames(5)
	button(a, MOUSE_BUTTON_LEFT, true)
	for i in 8:
		move_to(a.lerp(b, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT)
		await frames(2)
	key(KEY_ESCAPE)
	await frames(5)
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(20)
	check(session.plan.attachments.is_empty(), "Esc takes a drawn floor back")
	if session.tool != &"attach":
		await exterior(Vector3(8.5, 1.6, 0))
		await kind(&"porch")
		await press(entries().preset_buttons[&"porch_covered"], "Covered porch")
	await drag(a, b, "m_draw")
	var porch := session.selected_attachment
	check(porch != 0 and panel().visible, "a porch drawn by dragging, its card up")
	if porch == 0:
		return 0
	say(porch)
	clipped("porch shape")

	await press(panel().tabs["finish"][0], "Finish")
	await press(panel().finish.rows["post"]["head"], "Posts")
	await press(part("material_bx_board_painted"), "painted posts")
	await press(part("tint_paint_blue"), "blue")
	check(finish("post").begins_with("bx_board_painted") and finish("post").split(":").size() > 1, "posts %s" % finish("post"))
	await press(panel().finish.rows["rail"]["head"], "Rail")
	await press(part("material_bx_metal_painted"), "metal rail")
	await press(part("tint_paint_brick"), "rail tint")
	check(finish("rail").begins_with("bx_metal_painted"), "rails %s" % finish("rail"))
	await press(panel().finish.rows["floor"]["head"], "Floor")
	await press(part("material_bx_board_cedar"), "cedar floor")
	await shot("m_porch_card_%d" % percent)
	clipped("porch finish")
	return porch


func balcony_part() -> int:
	await view(PI + 0.5, 0.45, 27.0, Vector3(5, 2.5, 6))
	await exterior(Vector3(1.0, 1.6, 7))
	await kind(&"balcony")
	await press(entries().preset_buttons[&"balcony_plain"], "Projecting")
	await click(at_plan(Vector3(5, 4.6, 7)))
	await frames(30)
	var balcony := session.selected_attachment
	check(balcony != 0 and session.plan.platform(balcony).get("type") == "balcony", "a balcony by a click upstairs")
	key(KEY_ESCAPE)
	await frames(5)
	if balcony == 0:
		return 0
	await reselect(balcony)
	say(balcony)
	await press(panel().tabs["frame"][0], "Frame")
	var infill: OptionButton = panel().rows["rail_infill"]["control"]
	await seen(infill)
	await pick(infill, "Glass", "m_infill_%d" % percent)
	check(str(prop("rail_infill")) == "glass", "glass infill")
	await press(panel().tabs["finish"][0], "Finish")
	await press(panel().finish.rows["floor"]["head"], "Floor")
	await press(part("material_bx_deck_concrete"), "concrete floor")
	check(finish("floor") == "bx_deck_concrete", "concrete balcony")
	print("INFO balcony infill finish ", finish("infill"))
	if not finish("infill").begins_with("bx_glass"):
		await press(panel().finish.rows["infill"]["head"], "Infill")
		await press(part("material_bx_glass"), "clear glass")
	check(finish("infill").begins_with("bx_glass"), "the infill is glass: %s" % finish("infill"))
	await shot("m_balcony_card_%d" % percent)
	clipped("balcony finish")
	return balcony


func part(id: String) -> Control:
	return panel().finish.find_child(id, true, false)


## The model close by, with nothing selected over it.
func closeups(porch: int, balcony: int, tag: String) -> void:
	session.select_attachment(0)
	session.select_mass(0)
	for one: Array in [[porch, "porch", 0.5, 8.0], [porch, "porchside", 1.1, 6.0], [balcony, "balcony", PI + 0.4, 7.0], [balcony, "balconyside", PI - 0.9, 6.0]]:
		if one[0] == 0:
			continue
		var shape := session.plan.platform(one[0])
		var middle: Vector2 = (shape["rects"][0] as Rect2).get_center()
		await view(one[2], 0.22, one[3], Vector3(middle.x, float(shape["y"]) + 0.8, middle.y))
		await shot("close_%s_%s_%d" % [tag, one[1], percent])


## Copy Finish, Apply to All Matching and Reset between two porches.
func copy_part(porch: int) -> void:
	await view(PI - 0.5, 0.6, 27.0, Vector3(5, 1, 8))
	await exterior(Vector3(1.0, 1.6, 7))
	await kind(&"porch")
	await press(entries().preset_buttons[&"porch_open"], "Open porch")
	await drag(at_plan(Vector3(6, 0, 7.2)), at_plan(Vector3(9.5, 0, 9.0)))
	var other := session.selected_attachment
	check(other != 0 and other != porch, "a second porch drawn")
	if other == 0 or other == porch:
		return
	var post := finish("post")
	await reselect(porch)
	var mine := finish("post")
	var rail := finish("rail")
	await press(panel().tabs["finish"][0], "Finish")
	await press(panel().finish.copy_button, "Copy finish")
	await reselect(other)
	await press(panel().finish.paste_button, "Paste finish")
	check(finish("post") == mine and finish("rail") == rail, "pasted %s %s" % [finish("post"), finish("rail")])
	key(KEY_Z, true)
	await frames(15)
	await reselect(other)
	check(finish("post") == post, "Ctrl+Z takes the paste back")
	key(KEY_Z, true, true)
	await frames(15)
	await reselect(other)
	check(finish("post") == mine, "Ctrl+Shift+Z brings it again")
	await press(panel().finish.reset_button, "Reset finish")
	check(finish("post") == post, "reset: automatic again")
	await reselect(porch)
	await press(panel().tabs["finish"][0], "Finish")
	await press(panel().finish.all_button, "Apply to all porches")
	await reselect(other)
	check(finish("post") == mine and finish("rail") == rail, "both porches alike")
	await press(panel().find_child("remove", true, false), "Remove the second")
	check(session.plan.attachments.size() == 2, "removed")


func handles_part(id: int, name: String) -> void:
	var back := name == "balcony"
	var shape := session.plan.platform(id)
	var middle: Vector2 = (shape["rects"][0] as Rect2).get_center()
	await view((PI + 0.5) if back else 0.45, 0.65, 20.0, Vector3(middle.x, float(shape["y"]) + 0.5, middle.y))
	await reselect(id)
	var edits: Array = builder._handles.map(func(h: Dictionary) -> String: return h.get("edit", ""))
	print("INFO %s grab points %s" % [name, edits])
	for edit: String in edits:
		await reselect(id)
		var handle: Dictionary = {}
		for one: Dictionary in builder._handles:
			if one.get("edit") == edit:
				handle = one
		if handle.is_empty():
			check(false, "%s: grab point %s is still there" % [name, edit])
			continue
		var from := at_plan(handle["at"])
		var way := Vector2(0, -60)
		if edit != "lift":
			var out := Vector2(handle["out"]) if handle["out"] != Vector2.ZERO else Vector2(1, 0)
			way = (at_plan(handle["at"] + Vector3(out.x, 0, out.y)) - from).normalized() * 70.0
		var before := session.plan.to_dict()
		await drag(from, from + way, "m_pull_%s_%s" % [name, edit])
		var after := session.plan.to_dict()
		say(id)
		check(after != before, "%s: pulling %s changes it" % [name, edit])
		if after == before:
			continue
		key(KEY_Z, true)
		await frames(15)
		check(session.plan.to_dict() == before, "%s %s: one Ctrl+Z" % [name, edit])
		key(KEY_Y, true)
		await frames(15)
		check(session.plan.to_dict() == after, "%s %s: Ctrl+Y redoes" % [name, edit])
		key(KEY_Z, true)
		await frames(15)


## The way down has a grab point only once there are steps: raise the floor first.
func steps_part(porch: int) -> void:
	await reselect(porch)
	var start := session.plan.to_dict()
	for edit: String in ["lift", "access"]:
		var handle: Dictionary = {}
		for one: Dictionary in builder._handles:
			if one.get("edit") == edit:
				handle = one
		check(not handle.is_empty(), "grab point %s" % edit)
		if handle.is_empty():
			break
		var from := at_plan(handle["at"])
		var way := Vector2(0, -35) if edit == "lift" else (at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y)) - from).normalized() * 50.0
		var before := session.plan.to_dict()
		await drag(from, from + way, "m_steps_%s" % edit)
		say(porch)
		check(session.plan.to_dict() != before, "porch: pulling %s with steps" % edit)
	while session.plan.to_dict() != start and session.undo():
		await frames(3)
	check(session.plan.to_dict() == start, "steps undone")


func refusals(porch: int) -> void:
	await view(0.9, 0.9, 40.0, Vector3(5, 0, -3))
	await reselect(porch)
	var handle: Dictionary = {}
	for one: Dictionary in builder._handles:
		if one.get("edit") == "depth":
			handle = one
	var from := at_plan(handle["at"])
	var way := at_plan(handle["at"] + Vector3(handle["out"].x, 0, handle["out"].y) * 8.0) - from
	var before := session.plan.to_dict()
	var cents := EconomyManager.get_balance_cents()
	move_to(from)
	await frames(5)
	button(from, MOUSE_BUTTON_LEFT, true)
	for i in 12:
		move_to(from + way * (i + 1) / 12.0, MOUSE_BUTTON_MASK_LEFT, way / 12.0)
		await frames(3)
	await frames(10)
	var said := str(hud._gesture.get("reason", ""))
	await shot("m_past_lot_%d" % percent)
	button(from + way, MOUSE_BUTTON_LEFT, false)
	await frames(20)
	print("INFO past the lot: '%s' depth %s" % [said, session.plan.platform(porch)["depth"]])
	var line: Label = hud._reason.get_node("Text")
	var site: Label = hud._site.get_node("Text")
	print("INFO status %s %s apply disabled %s" % [site.text, line.text, hud._primary.disabled])
	check(site.text.contains("lot line") or line.text.contains("lot line"), "the builder says it passes the lot line")
	var stands := lane.registry.get_instance(home_id)
	var was: Dictionary = stands.blueprint.blocks.duplicate(true)
	await press(hud._primary, "Apply changes while past the line")
	await frames(30)
	check(lane.registry.get_instance(home_id).blueprint.blocks == was, "nothing is applied")
	check(EconomyManager.get_balance_cents() == cents, "nothing charged")
	await shot("m_refused_%d" % percent)
	key(KEY_Z, true)
	await frames(30)
	check(session.plan.to_dict() == before, "Ctrl+Z takes it back inside the lot")


func keep_part(lot: StringName, porch: int, balcony: int) -> void:
	await view(0.45, 0.55, 27.0, Vector3(5, 1.5, 2))
	var there: int = session.plan.attachments.size()
	await reselect(porch)
	var cents := EconomyManager.get_balance_cents()
	await press(hud._primary, "Apply changes")
	await frames(60)
	print("INFO paid ", cents - EconomyManager.get_balance_cents())
	var stands := lane.registry.get_instance(home_id)
	check(stands.blueprint.blocks.get("attachments", []).size() == there, "applied")
	var built := stands.blueprint.blocks.duplicate(true)
	if is_instance_valid(builder) and builder.visible:
		session.request_action(&"close")
		await frames(60)
	check(SaveService.save_slot(&"bm73") == OK, "saved")
	check(SaveService.load_slot(&"bm73") == OK, "loaded")
	await frames(90)
	stands = lane.registry.get_instance(home_id)
	check(stands != null and stands.blueprint.blocks == built, "the same house after loading")
	open(lot)
	await frames(90)
	check(session.plan.attachments.size() == there, "the builder shows them again")
	await closeups(porch, balcony, "loaded")
	await view(0.45, 0.55, 27.0, Vector3(5, 1.5, 2))
	await reselect(porch)
	await press(panel().tabs["finish"][0], "Finish")
	await shot("m_loaded_%d" % percent)


func say(id: int) -> void:
	var shape := session.plan.platform(id)
	if not shape.is_empty():
		print("INFO %s %.2f..%.2f depth %.2f lift %.2f access %s %s issues %s" % [shape["label"], shape["from"], shape["to"], shape["depth"],
			float(shape["row"].get("lift_m", 0.0)), shape["access"].get("kind"), shape["access"].get("at"),
			shape["issues"].map(func(i: Dictionary) -> String: return i["reason"])])


## Words cut off in the builder's panels.
func clipped(where: String) -> void:
	for node: Control in hud.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree() or not (node is Button or node is Label):
			continue
		var text: String = node.get("text")
		if text.is_empty() or not node.get("clip_text"):
			continue
		var font := node.get_theme_font("font")
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, node.get_theme_font_size("font_size")).x
		if wide > node.size.x:
			print("INFO clipped in %s: '%s' needs %d of %d" % [where, text, wide, node.size.x])
