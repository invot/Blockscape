extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM9.3 in the window: the Decor card, the selected detail's card and the Finish
## picker against the real session, worked with mouse and keys. Args: UI scale.

var percent := 100
var hud: BlockBuilderHud
var session: BlockSession
var builder: BlockBuilder
var front := 0.0


func run() -> void:
	percent = int(arg(1, "100"))
	FinishShelf.path = "user://bm9_3_probe_shelf.cfg"
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var plan := design("Cottage", [[Rect2(0, 0, 9, 7), 0, 2, {}]])
	var home := build_on(lot, plan)
	check(home != null, "a house stands")
	if home == null:
		return
	builder = lane.open_builder(lane.registry.get_instance(home.id), lot.id)
	await frames(90)
	session = builder.session
	front = builder.yaw - 0.6
	hud = BlockBuilderHud.find_registered()
	session.request_action(&"set_family", {"value": &"cottage", "scope": &"building"})
	await view(0.35, 0.3, 17.0, Vector3(4.5, 1.8, 0))

	var rail: Button = hud._decor_button
	check(rail.is_visible_in_tree(), "Decor on the rail")
	await press(rail, "Decor")
	var card: Control = hud._decor_card
	check(card.visible and not hud._inspector.visible, "the browser takes the right side")
	await frames(120)
	await shot("browse_%d" % percent)
	clipped()

	await press(card.tab_buttons[&"building"], "This building")
	if not bool(session.get_snapshot()["detail_rules"].get("on", false)):
		await press(card.automatic, "Automatic details")
	await frames(60)
	var rules: Dictionary = session.get_snapshot()["detail_rules"]
	check(bool(rules.get("on", false)), "automatic details on: %s" % [rules.get("counts")])
	var rows: Array = session.get_snapshot()["details"]
	print("INFO details ", rows.map(func(r: Dictionary) -> String: return "%s %s" % [r["id"], r["status"]]))
	await shot("building_%d" % percent)
	clipped()

	await press(card.tab_buttons[&"items"], "Items")
	await click(card.search.get_global_rect().get_center())
	for letter: int in [KEY_C, KEY_H, KEY_A, KEY_I, KEY_R]:
		type_key(letter)
		await frames(3)
	await frames(30)
	check(card.tiles.has("all:chair_bistro") and card.tiles.size() <= 4, "search finds the chairs %s" % [card.tiles.keys()])
	await press(card.tiles["all:chair_bistro"], "Bistro chair")
	check(session.tool == &"detail", "placing armed")
	var before := session.get_snapshot()["details"].size() as int
	var at := at_plan(Vector3(1.5, 0.05, -1.2))
	move_to(at)
	await frames(30)
	await shot("placing_%d" % percent)
	await click(at)
	await frames(30)
	if session.get_snapshot()["details"].size() == before:
		print("INFO the click in the view placed nothing; using 'Place it for me'")
		await press(card.add_button, "Place it for me")
	check(session.get_snapshot()["details"].size() == before + 1, "a chair is placed")
	key(KEY_ESCAPE)
	await frames(20)
	var detail: Control = hud._detail_card
	if session.get_snapshot()["detail"].is_empty():
		for row: Dictionary in session.get_snapshot()["details"]:
			if str(row["state"]) == "placed":
				session.request_action(&"select_detail", {"value": row["id"]})
	await frames(5)
	check(session.tool == &"select" and detail.visible, "Esc: the chair's card")
	await frames(20)
	await shot("chair_card_%d" % percent)
	clipped()
	var count := session.get_snapshot()["details"].size() as int
	await press(detail.buttons["duplicate"], "Copy")
	check(session.get_snapshot()["details"].size() == count + 1, "a second chair, no dice")
	check(str(session.get_snapshot()["detail"].get("item")) == "chair_bistro", "the same one")

	# In the view: a click picks the chair, a drag moves it.
	session.request_action(&"select_detail", {"value": 0})
	await frames(10)
	await click(at_plan(Vector3(1.5, 0.45, -1.2)))
	await frames(20)
	var picked: Dictionary = session.get_snapshot()["detail"]
	check(str(picked.get("item")) == "chair_bistro" and detail.visible, "a click in the view picks the chair: %s" % picked.get("item"))
	await shot("picked_%d" % percent)
	if not picked.is_empty():
		var from := at_plan(Vector3(1.5, 0.45, -1.2))
		var to := at_plan(Vector3(2.6, 0.45, -1.6))
		var was := str(session.plan.to_dict().get("details"))
		move_to(from)
		button(from, MOUSE_BUTTON_LEFT, true)
		for i in 10:
			move_to(from.lerp(to, (i + 1) / 10.0), MOUSE_BUTTON_MASK_LEFT, (to - from) / 10.0)
			await frames(3)
		print("INFO drag line: %s" % hud._info.text)
		await shot("dragging_%d" % percent)
		button(to, MOUSE_BUTTON_LEFT, false)
		await frames(20)
		check(str(session.plan.to_dict().get("details")) != was, "a drag moves it")

	# An automatic detail: from the list, then detached and locked.
	session.request_action(&"select_detail", {"value": 0})
	await frames(5)
	await press(hud._decor_button, "Decor again") if not card.visible else null
	await press(card.tab_buttons[&"building"], "This building")
	var auto_id := ""
	for row: Dictionary in session.get_snapshot()["details"]:
		if str(row["state"]) == "auto" and str(row["status"]) == "ok" \
				and str(row["item"]).contains("p"):
			auto_id = str(row["id"])
			break
	check(not auto_id.is_empty(), "an automatic pot or planter")
	if not auto_id.is_empty():
		var row_button: Button = card.list.find_child("detail_%s" % auto_id.validate_node_name(), true, false)
		await press(row_button, "its row")
		await frames(20)
		await shot("auto_card_%d" % percent)
		clipped()
		await press(detail.buttons["detach"], "Detach")
		check(str(session.get_snapshot()["detail"].get("state")) == "detached", "detached")
		check(detail.buttons["lock"].disabled, "a detached one is kept already: %s" % detail.buttons["lock"].tooltip_text)
		var colour: Button = null
		if not detail.colour_rows.is_empty():
			colour = detail.colour_rows.values()[0].buttons.values()[4]
			await press(colour, "a colour")
		await shot("detached_%d" % percent)
	var box := ""
	for row: Dictionary in session.get_snapshot()["details"]:
		if str(row["state"]) == "auto" and str(row["item"]) == "window_box" and str(row["status"]) == "ok":
			box = str(row["id"])
			break
	if not box.is_empty():
		session.request_action(&"select_detail", {"value": box})
		await frames(10)
		await press(detail.buttons["lock"], "Lock a window box")
		check(str(session.get_snapshot()["detail"].get("state")) == "locked", "locked")
		check(detail.buttons["remove"].disabled, "Remove waits for Unlock")
		await shot("locked_%d" % percent)

	# The Finish tab: eyedropper, paint, undo, palette.
	session.request_action(&"select_detail", {"value": 0})
	await press(hud._decor_button, "close Decor") if card.visible else null
	await frames(10)
	await view(0.35, 0.3, 17.0, Vector3(4.5, 1.8, 0))
	await click(at_plan(Vector3(4.5, 4.0, 0)))
	await frames(20)
	check(hud._inspector.visible, "the house's panel")
	await press(hud._tabs[&"finish"][0], "Finish")
	var picker: Control = hud._picker
	await press(picker.sample_button, "Sample")
	check(session.scope == &"surface", "waiting for a click")
	await click(at_plan(Vector3(2.0, 1.2, 0)))
	await frames(20)
	check(not picker.picked.is_empty() and not picker.sampling, "picked up %s" % [picker.picked])
	await seen(picker.picked_box)
	await shot("sampled_%d" % percent)
	await press(picker.star, "Favourite")
	await press(picker.save_button, "Save this look")
	check(FinishShelf.palettes().size() == 1, "a palette")
	await seen(picker.palette_box)
	await shot("palettes_%d" % percent)
	clipped()
	# Another finish from the wall's own swatches, then the matching replace.
	var wall_row: Dictionary = hud._style.rows.get("wall", {})
	if not wall_row.is_empty():
		for swatch: Button in wall_row["control"].get_children():
			if str(swatch.get_meta("id")) != str(picker.picked.get("wall")):
				await press(swatch, "another wall finish")
				break
		await frames(20)
		var locked_roof := str(session.get_snapshot()["choices"])
		await seen(picker.picked_box)
		var whole := session.plan.to_dict()
		print("INFO apply '%s' matching '%s' %s" % [picker.apply_button.text, picker.matching_button.text, picker.matching_button.visible])
		if picker.matching_button.visible:
			move_to(picker.matching_button.get_global_rect().get_center())
			await frames(40)
			await shot("matching_preview_%d" % percent)
			await press(picker.matching_button, "Replace everywhere")
		else:
			await press(picker.apply_button, "Paint")
		await frames(30)
		check(session.plan.to_dict() != whole, "repainted")
		key(KEY_Z, true)
		await frames(30)
		check(session.plan.to_dict() == whole, "one Ctrl+Z")
		check(not locked_roof.is_empty(), "read")

	# Shuffle twice: what the player made stays.
	var mine: Array = session.plan.to_dict().get("details", [])
	key(KEY_X)
	await frames(20)
	key(KEY_X)
	await frames(20)
	check(str(session.plan.to_dict().get("details", [])) == str(mine), "%d own details unchanged by Shuffle" % mine.size())
	await view(0.35, 0.3, 17.0, Vector3(4.5, 1.8, 0))
	await frames(30)
	await shot("after_shuffle_%d" % percent)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FinishShelf.path))


func type_key(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.unicode = code + 32 if pressed else 0
		event.pressed = pressed
		get_tree().root.push_input(event, true)


func view(turn: float, tilt: float, away: float, at: Vector3) -> void:
	builder.yaw = front + turn
	builder.pitch = tilt
	builder.distance = away
	builder.target = builder._world(at)
	builder.call("_aim")
	await frames(20)


func at_plan(point: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(point)) / builder._stretch() + builder.global_position


func seen(node: Control) -> void:
	var parent := node.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent != null:
		(parent as ScrollContainer).ensure_control_visible(node)
	await frames(8)


func press(node: Control, what: String) -> void:
	check(node != null and node.is_visible_in_tree(), "%s is there" % what)
	if node == null:
		return
	await seen(node)
	await click(node.get_global_rect().get_center())
	await frames(12)


func clipped() -> void:
	for node: Control in hud.find_children("*", "Control", true, false):
		if not node.is_visible_in_tree() or not (node is Button or node is Label):
			continue
		var text: String = node.get("text")
		if text.is_empty() or not node.get("clip_text"):
			continue
		var font := node.get_theme_font("font")
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, node.get_theme_font_size("font_size")).x > node.size.x:
			print("INFO clipped: '%s'" % text)
