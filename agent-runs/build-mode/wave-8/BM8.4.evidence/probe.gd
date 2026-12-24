extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM8.4 in the window: the Garden card and the plant card against the real session,
## worked with mouse and keys. Args: UI scale.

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
	var plan := design("Garden house", [[Rect2(0, 0, 10, 7), 0, 2, {"windows": "blank"}]])
	var home := build_on(lot, plan)
	check(home != null, "a house stands")
	if home == null:
		return
	builder = lane.open_builder(lane.registry.get_instance(home.id), lot.id)
	await frames(90)
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	front = builder.yaw - 0.6
	await view(0.3, 0.3, 19.0, Vector3(5, 2, 0))

	await click(at_plan(Vector3(5, 1.6, 0)))
	await frames(10)
	key(KEY_G)
	await frames(20)
	var card: Control = hud._garden
	check(session.tool == &"garden" and card.visible and not hud._inspector.visible, "G brings the Garden card")
	await shot("garden_%d" % percent)
	await press(card.tab_buttons[&"trellises"], "Trellises")
	await press(card.trellis_buttons["trellis_wall"], "Wall trellis")
	check(session.tool == &"attach", "trellis armed")
	check(card.visible and card.tab == &"trellises", "card stays while drawing")
	await click(at_plan(Vector3(2, 1.2, 0)))
	await frames(30)
	var trellis := session.selected_attachment
	check(trellis != 0, "a trellis on the wall")
	print("INFO attachments ", session.get_snapshot()["attachments"])
	await shot("trellis_card_%d" % percent)
	var panel: Node = hud._attach
	check(panel.visible and panel.planting.visible, "its card offers planting")
	if panel.visible:
		var rose: Button = panel.planting.buttons.get("rose")
		await seen(rose)
		await press(rose, "plant a rose")
	await frames(60)
	var plant := session.selected_climber
	check(plant != 0 and hud._climber.visible, "the rose is selected, its card up")
	var climber: Control = hud._climber
	await shot("rose_card_%d" % percent)
	if plant == 0:
		return
	await view(0.0, 0.12, 9.0, Vector3(2, 1.4, 0))
	await frames(90)
	await shot("close_rose_%d" % percent)
	await view(0.3, 0.3, 19.0, Vector3(5, 2, 0))
	var price: String = climber.place.text
	print("INFO rose ", price, " issues ", info().get("issues"))

	var age: HSlider = climber.rows["maturity"]["slider"]
	await seen(age)
	await click(age.get_global_rect().position + Vector2(age.size.x * 0.25, age.size.y * 0.5))
	await frames(20)
	var young := value("maturity")
	check(young < 0.8, "age by mouse %s" % young)
	await frames(60)
	await view(0.0, 0.12, 9.0, Vector3(2, 1.4, 0))
	await frames(60)
	await shot("young_%d" % percent)
	var before := session.plan.to_dict()
	await seen(climber.full)
	await press(climber.full, "Show fully grown")
	await frames(90)
	await shot("full_preview_%d" % percent)
	check(session.plan.to_dict() == before, "the look ahead changes nothing")
	await press(climber.full, "back")
	await frames(30)

	var colour: Button = climber.swatches.values()[1]
	await seen(colour)
	await press(colour, "another bloom colour")
	await frames(30)
	check(str(value_text("bloom")) == String(colour.name), "bloom %s" % value_text("bloom"))
	await press(climber.rows["maturity"]["slider"], "age")
	await frames(60)
	await shot("colour_%d" % percent)

	await press(climber.prune_button, "Prune")
	check(session.tool == &"prune" and card.visible and card.tab == &"prune", "pruning tab with its brush")
	await shot("prune_tab_%d" % percent)
	await view(0.0, 0.12, 9.0, Vector3(2, 1.4, 0))
	var from := at_plan(Vector3(1.4, 1.0, -0.1))
	var to := at_plan(Vector3(2.6, 1.6, -0.1))
	var whole := session.plan.to_dict()
	await drag(from, to, "m_pruning")
	await frames(60)
	var cuts := int(ClimberRules.find(session.plan.climbers, plant).get("cuts", []).size())
	check(cuts > 0, "a stroke cuts %d" % cuts)
	await shot("pruned_%d" % percent)
	check(session.plan.attachments.size() == 1 and session.plan.climbers.size() == 1, "only the plant is cut")
	key(KEY_Z, true)
	await frames(30)
	check(session.plan.to_dict() == whole, "one Ctrl+Z for the stroke")
	await drag(from, to)
	await frames(30)
	key(KEY_ESCAPE)
	await frames(10)
	check(session.tool == &"select", "Esc leaves pruning, keys stay with the builder")
	session.select_climber(plant)
	await frames(20)
	check(climber.visible and not climber.restore_button.disabled, "its card again, regrow offered")
	await seen(climber.restore_button)
	await press(climber.restore_button, "Regrow")
	await frames(60)
	check(int(info().get("pruned", -1)) == 0, "grown back")

	# A second plant: ivy on the bare wall, through the Garden card.
	session.select_climber(0)
	await frames(10)
	await view(0.3, 0.3, 19.0, Vector3(5, 2, 0))
	key(KEY_G)
	await frames(10)
	await press(card.tab_buttons[&"climbers"], "Climbers")
	await press(card.species_buttons["ivy"], "English ivy")
	check(session.tool == &"climber", "planting armed")
	move_to(at_plan(Vector3(8.2, 1.0, 0)))
	await frames(30)
	await shot("ivy_preview_%d" % percent)
	# Over a door: the tool says why or moves aside, the last good picture stays.
	move_to(at_plan(Vector3(5, 0.5, 0)))
	await frames(20)
	await shot("over_door_%d" % percent)
	print("INFO over the door: ", hud._gesture.get("reason", ""), " ok ", hud._gesture.get("ok"))
	await click(at_plan(Vector3(8.2, 1.0, 0)))
	await frames(90)
	var ivy := session.selected_climber
	check(ivy != 0 and ivy != plant, "ivy planted")
	await shot("ivy_%d" % percent)
	var rose_row := ClimberRules.find(session.plan.climbers, plant).duplicate(true)
	await seen(climber.reset_button)
	await press(climber.reset_button, "Reset")
	await frames(30)
	check(ClimberRules.find(session.plan.climbers, plant) == rose_row, "reset leaves the rose alone")
	await press(climber.close_button, "close")
	check(session.selected_climber == 0 and not climber.visible, "back to the house")
	key(KEY_ESCAPE)
	await frames(10)
	await click(at_plan(Vector3(6.5, 4.5, 0)))
	await frames(20)
	check(session.selected == 1 and hud._inspector.visible, "the wall is picked by clicking it")

	# The support goes: the rose is kept and said.
	session.select_attachment(trellis)
	await frames(20)
	await press(panel.find_child("remove", true, false), "remove the trellis")
	await frames(30)
	key(KEY_G)
	await frames(20)
	await press(card.tab_buttons[&"climbers"], "Climbers")
	await shot("planted_%d" % percent)
	var row: Button = card.planted.find_child("plant_%d" % plant, true, false)
	check(row != null and row.text.contains("lost"), "the lost one is listed")
	if row != null:
		await seen(row)
		await press(row, "the lost rose")
		await frames(20)
		check(climber.visible and climber.issues.get_child_count() > 0, "why, and a way out")
		await shot("lost_%d" % percent)
	session.undo()
	await frames(60)
	check(str(session.plan.climbers.size()) == "2", "undo brings the trellis back")

	# Resize the lattice: the rose follows, one undo.
	key(KEY_ESCAPE)
	await frames(10)
	session.select_attachment(trellis)
	await frames(20)
	var plain := session.plan.to_dict()
	var width: HSlider = panel.rows["width_m"]["control"]
	await seen(width)
	await click(width.get_global_rect().position + Vector2(width.size.x * 0.4, width.size.y * 0.5))
	await frames(40)
	check(session.plan.to_dict() != plain and session.plan.climbers.size() == 2, "lattice resized, both plants kept")
	await view(0.0, 0.12, 11.0, Vector3(3, 1.4, 0))
	await frames(60)
	await shot("resized_%d" % percent)
	key(KEY_Z, true)
	await frames(30)
	check(session.plan.to_dict() == plain, "one Ctrl+Z for the resize")

	var rows: Array = session.plan.climbers.duplicate(true)
	await press(hud._primary, "Apply changes")
	await frames(60)
	if is_instance_valid(builder) and builder.visible:
		session.request_action(&"close")
		await frames(60)
	check(SaveService.save_slot(&"bm84") == OK and SaveService.load_slot(&"bm84") == OK, "saved and loaded")
	await frames(90)
	builder = lane.open_builder(lane.registry.get_instance(home.id), lot.id)
	await frames(120)
	session = builder.session
	hud = BlockBuilderHud.find_registered()
	front = builder.yaw - 0.6
	check(str(session.plan.climbers) == str(rows), "the same plants after loading %d" % session.plan.climbers.size())
	await view(0.2, 0.2, 15.0, Vector3(4, 1.8, 0))
	await frames(90)
	await shot("loaded_%d" % percent)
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
