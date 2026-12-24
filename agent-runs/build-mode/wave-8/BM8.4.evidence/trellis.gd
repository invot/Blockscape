extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM8.4: a trellis drawn by dragging, its dots pulled, and planted on, all with the
## real buttons, mouse and keys. Args: UI scale.

var percent := 100
var hud: BlockBuilderHud
var session: BlockSession
var builder: BlockBuilder
var front := 0.0


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	var lot := lots()[2]
	var home := build_on(lot, design("Trellis house", [[Rect2(0, 0, 10, 7), 0, 2, {"windows": "blank"}]]))
	check(home != null, "a house stands")
	if home == null:
		return
	builder = lane.open_builder(lane.registry.get_instance(home.id), lot.id)
	await frames(90)
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	front = builder.yaw - 0.6
	var card: Control = hud._garden
	await view(0.3, 0.45, 19.0, Vector3(3, 1, -1))

	key(KEY_G)
	await frames(15)
	await press(card.tab_buttons[&"trellises"], "Trellises")
	await press(card.trellis_buttons["trellis_free"], "Garden trellis")
	await drag(at_plan(Vector3(0.5, 0, -2.0)), at_plan(Vector3(3.0, 0, -2.0)), "t_drawing")
	var trellis := session.selected_attachment
	check(trellis != 0 and hud._attach.visible, "a garden trellis drawn by dragging")
	print("INFO attachments ", session.get_snapshot()["attachments"])
	if trellis == 0:
		return
	var edits: Array = builder._handles.map(func(h: Dictionary) -> String: return h.get("edit", ""))
	print("INFO grab points ", edits)
	var headings: Array = []
	for one: Dictionary in builder._handles.duplicate():
		if one.get("edit") in ["lift", "height"]:
			var from := at_plan(one["at"])
			move_to(from)
			await frames(5)
			button(from, MOUSE_BUTTON_LEFT, true)
			for i in 10:
				move_to(from + Vector2(0, -5) * (i + 1), MOUSE_BUTTON_MASK_LEFT, Vector2(0, -5))
				await frames(3)
			print("INFO pulling %s: %s | %s" % [one["edit"], hud._readout.heading.text, hud._readout.body.text.replace("\n", " / ")])
			headings.append(hud._readout.body.text)
			await shot("t_pull_%s_%d" % [one["edit"], percent])
			button(from + Vector2(0, -50), MOUSE_BUTTON_LEFT, false)
			await frames(30)
			break
	check(headings.any(func(t: String) -> bool: return t.contains("Height") and not t.contains("Depth")), "the drag readout says Height")

	# Planting through the Garden card and a click on the lattice.
	key(KEY_G)
	await frames(15)
	await press(card.tab_buttons[&"climbers"], "Climbers")
	await press(card.species_buttons["clematis"], "Clematis")
	var surface: Dictionary = {}
	for one in session.plan.surfaces():
		if str(one["key"]) == "trellis:%d" % trellis:
			surface = one
	var spot := at_plan(ClimberRules.at_uv(surface, Vector2((surface["size"] as Vector2).x * 0.5, 0.8), 0.02))
	move_to(spot)
	await frames(30)
	await shot("t_hover_%d" % percent)
	await click(spot)
	await frames(90)
	check(session.plan.climbers.size() == 1 and str(ClimberRules.key_of(session.plan.climbers[0]["host"])) == "trellis:%d" % trellis,
		"clematis planted on the trellis by a click")
	await view(0.0, 0.2, 9.0, Vector3(2, 1, -2))
	await frames(90)
	await shot("t_planted_%d" % percent)
	clipped()


func view(turn: float, tilt: float, away: float, at: Vector3) -> void:
	builder.yaw = front + 0.6 + turn - 0.6
	builder.pitch = tilt
	builder.distance = away
	builder.target = builder._world(at)
	builder._aim()
	await frames(20)


func at_plan(point: Vector3) -> Vector2:
	return builder.camera.unproject_position(builder._world(point)) / builder._stretch() + builder.global_position


func drag(a: Vector2, b: Vector2, mid_shot: String = "") -> void:
	move_to(a)
	await frames(5)
	button(a, MOUSE_BUTTON_LEFT, true)
	await frames(2)
	for i in 14:
		move_to(a.lerp(b, (i + 1) / 14.0), MOUSE_BUTTON_MASK_LEFT, (b - a) / 14.0)
		await frames(3)
	if not mid_shot.is_empty():
		await shot("%s_%d" % [mid_shot, percent])
	button(b, MOUSE_BUTTON_LEFT, false)
	await frames(20)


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


func info() -> Dictionary:
	return session.get_snapshot()["climber"]


func value_text(id: String) -> String:
	for row: Dictionary in info().get("properties", []):
		if row["id"] == id:
			return str(row["value"])
	return ""


func value(id: String) -> float:
	return float(value_text(id))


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
