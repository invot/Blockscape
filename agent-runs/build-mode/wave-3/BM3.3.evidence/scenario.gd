extends "../../wave-0/BM0.1.evidence/probe/common.gd"
## BM3.3 windowed scenario against the real builder: house, wing, recess, setback,
## detached garage and shed, readouts, apply, undo, reload, and the pivot cards.

const SLOT := &"bm33_probe"
const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")

var hud: BlockBuilderHud
var builder: BlockBuilder
var session: BlockSession
var percent := 100


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await _open(null, lots()[0].id)
	await _house_and_wing()
	await _cuts()
	await _detached()
	await _readouts()
	await _apply_undo_reload()
	await _pivot_cards()


func _open(instance: BuildingInstance, lot_id: StringName) -> void:
	builder = lane.open_builder(instance, lot_id)
	await frames(60)
	hud = BlockBuilderHud.find_registered()
	session = hud._session


# --- helpers ------------------------------------------------------------------


func scr(x: float, y: float, z: float) -> Vector2:
	return builder.camera.unproject_position(builder._world(Vector3(x, y, z))) / builder._stretch() + builder.global_position


func grip(kind: StringName, dir: int = -9) -> Vector2:
	for handle: Dictionary in builder._handles:
		if handle["kind"] == kind and (dir == -9 or int(handle["dir"]) == dir):
			return builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
	return Vector2(-1, -1)


func mouse(at: Vector2, down: bool, ctrl: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = at
	event.global_position = at
	event.ctrl_pressed = ctrl
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	get_tree().root.push_input(event, true)


## Press at `from`, move to `to` in steps and hold there.
func hold(from: Vector2, to: Vector2, ctrl: bool = false) -> void:
	move_to(from)
	await frames(2)
	mouse(from, true, ctrl)
	await frames(1)
	var last := from
	for i in 8:
		var at := from.lerp(to, (i + 1) / 8.0)
		var event := InputEventMouseMotion.new()
		event.position = at
		event.global_position = at
		event.relative = at - last
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
		event.ctrl_pressed = ctrl
		get_tree().root.push_input(event, true)
		last = at
		await frames(2)


func release(at: Vector2, ctrl: bool = false) -> void:
	mouse(at, false, ctrl)
	await frames(5)


func read(what: String) -> void:
	print("INFO readout %s: shown %s | %s | %s | refusal '%s'" % [what, hud._readout.visible, hud._readout.heading.text,
		hud._readout.body.text.replace("\n", " / "),
		(hud._blocked_line.get_node("Text") as Label).text if hud._blocked.visible else ""])
	if hud._readout.visible:
		check(get_tree().root.get_visible_rect().grow(0.5).encloses(hud._readout.get_global_rect()), "readout on screen: " + what)


func press(control: Control) -> void:
	await click(control.get_global_rect().get_center())


func inside(what: String) -> void:
	var view := get_tree().root.get_visible_rect()
	for part: Array in [["panel", hud._inspector], ["status", hud._status_panel], ["rail", hud._tool_panel]]:
		var control: Control = part[1]
		if control.visible:
			check(view.grow(0.5).encloses(control.get_global_rect()), "%s: %s inside %s" % [what, part[0], control.get_global_rect()])
	if hud._inspector.visible:
		check(not hud._inspector.get_global_rect().intersects(hud._status_panel.get_global_rect()), "%s: panel clear of status" % what)


func said() -> String:
	return (hud._message.get_node("Text") as Label).text if hud._message.visible else ""


func structures() -> Array:
	return session.get_snapshot().get("structures", [])


func state(what: String) -> void:
	print("INFO %s: parts %d area %s floors %d cuts %d structures %s said '%s'" % [what, session.plan.masses.size(),
		session.selected_area(), session.plan.level_count(), session.get_snapshot().get("cuts", 0),
		structures().map(func(r: Dictionary) -> String: return "%s%s%s" % [r["name"], "*" if r["active"] else "",
			"" if r["ok"] else " (" + str(r["reason"]) + ")"]), said()])


# --- scenario -----------------------------------------------------------------


func _house_and_wing() -> void:
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(5)
	hud.show_tab(&"shape")
	await frames(5)
	for i in 4:
		await press(hud._shape.width.up)
	await press(hud._storeys.get_child(2) as Control)
	state("house")
	check(float(session.selected_area().get("w", 0.0)) == 8.0 and session.plan.level_count() == 2, "house is 8 m, two storeys")

	await press(hud._tool_buttons[&"box"])
	check(hud._placing.extension.is_visible_in_tree() and hud._placing.accessory.is_visible_in_tree(), "extension or detached is offered")
	check(not hud._placing.add.visible, "no Add button while a shape tool is armed")
	var a := BlockMass.area(session.plan.masses[0])
	var from := scr(a.end.x, 0.0, a.position.y)
	var to := scr(a.end.x + 3.0, 0.0, a.position.y + 4.0)
	await hold(from, to)
	read("draw wing")
	await shot("wing_draw_%d" % percent)
	await release(to)
	state("wing")
	check(session.plan.masses.size() == 2, "a wing was added")
	await frames(30)
	print("INFO wing panel %s scroll %s content %s more %s" % [hud._inspector.size, hud._inspector_scroll.size,
		hud._inspector_pages.size, hud._more.visible])
	await shot("wing_%d" % percent)
	inside("wing")


func _cuts() -> void:
	session.request_action(&"set_tool", {"value": &"select"})
	var main: Dictionary = session.plan.masses[0]
	var a := BlockMass.area(main)
	await press(hud._tool_buttons[&"cut"])
	# A recessed entry: drag along the front wall.
	var from := scr(a.position.x + 3.0, 1.2, a.position.y)
	var to := scr(a.position.x + 5.0, 1.2, a.position.y)
	await hold(from, to)
	read("cut recess")
	await shot("cut_draw_%d" % percent)
	await release(to)
	state("recess by drag")
	var by_drag := int(session.get_snapshot()["cuts"]) == 1
	print("INFO recess cut by pointer: ", by_drag)
	if not by_drag:
		session.carve(Rect2(a.position.x + 3.0, a.position.y, 2.0, 1.5), 0, 1)
	await frames(5)
	var wide := float(session.cut_box().get("w", 0.0))
	await press(hud._shape.cut_width.up)
	check(float(session.cut_box().get("w", 0.0)) == wide + 0.5, "a step widens the recess: %s" % said())
	# A rooftop setback on the upper storey.
	check(session.carve(Rect2(a.position.x, a.end.y - 2.0, a.size.x, 2.0), 1, 1), "the upper storey steps back")
	await frames(10)
	state("setback")
	check(hud._shape.cut_box.visible and hud._part_title.text.begins_with("Cut-out"), "the cut-out page is up")
	inside("cut page")
	await shot("cut_page_%d" % percent)
	var deep := float(session.cut_box().get("d", 0.0))
	await press(hud._shape.cut_depth.down)
	print("INFO setback depth %s -> %s said '%s'" % [deep, session.cut_box().get("d", 0.0), said()])
	var side := grip(&"floor")
	if side.x >= 0:
		await hold(side, side + Vector2(0, -50))
		read("cut storeys handle")
		await key(KEY_ESCAPE)
		await release(side + Vector2(0, -50))
	await press(hud._shape.cut_box.find_children("*", "Button", true, false).back())
	check(hud._shape.part_box.visible, "Back to the part")


func _detached() -> void:
	session.request_action(&"set_tool", {"value": &"select"})
	session.select_mass(0)
	await frames(5)
	check(hud._placing.add.is_visible_in_tree(), "Add detached building while selecting")
	await shot("add_%d" % percent)
	await press(hud._placing.add)
	await frames(30)
	state("garage added")
	check(structures().size() == 2, "a garage stands")
	check(hud._placing.structures.is_visible_in_tree() and hud._placing.remove.is_visible_in_tree(), "list and remove")
	builder.frame_building()
	await frames(20)
	inside("garage")
	await shot("garage_%d" % percent)

	var keys: Array = hud._placing.structure_buttons.keys()
	await press(hud._placing.structure_buttons[keys[0]])
	await frames(10)
	check(bool(structures()[0]["active"]) and not hud._placing.remove.visible, "the house is picked, no remove for it")
	await press(hud._placing.structure_buttons[keys[1]])
	await frames(10)
	check(bool(structures()[1]["active"]), "the garage is picked")
	await press(hud._placing.remove)
	await frames(10)
	check(structures().size() == 1 and not hud._placing.structures.visible, "removed, list gone")
	await press(hud._undo)
	await frames(10)
	check(structures().size() == 2, "undo brings it back")
	state("after undo")

	# A valid extension, then a detached building refused over the house.
	await press(hud._placing.structure_buttons[hud._placing.structure_buttons.keys()[0]])
	await frames(10)
	await press(hud._tool_buttons[&"box"])
	await press(hud._placing.accessory)
	check(session.place_as == &"accessory" and hud._placing.accessory.button_pressed, "Detached building is chosen")
	builder.frame_building()
	await frames(20)
	var a := BlockMass.area(session.plan.masses[0])
	var from := scr(a.position.x + 1.0, 0.0, a.position.y + 1.0)
	var to := scr(a.position.x + 4.0, 0.0, a.position.y + 4.0)
	await hold(from, to)
	read("detached over the house")
	await shot("blocked_%d" % percent)
	await release(to)
	state("after blocked drop")
	check(structures().size() == 2, "the overlapping one is refused")
	await press(hud._placing.extension)
	check(session.place_as == &"extension", "Extension is chosen")
	await hold(from, to)
	read("extension over the house")
	await key(KEY_ESCAPE)
	await release(to)
	await press(hud._placing.accessory)
	# A shed on free ground, left of the house.
	for spot: Rect2 in [Rect2(a.position.x - 4.5, a.position.y, 3, 3), Rect2(a.position.x, a.end.y + 2.0, 3, 3), Rect2(a.position.x - 4.5, a.end.y - 3, 3, 3)]:
		if structures().size() == 3:
			break
		from = scr(spot.position.x, 0.0, spot.position.y)
		to = scr(spot.end.x, 0.0, spot.end.y)
		await hold(from, to)
		read("shed at %s" % spot)
		await release(to)
		state("shed try")
	check(structures().size() == 3, "a shed on free ground")
	# The drop went back to Select, where the toggles are not shown.
	session.request_action(&"set_place_as", {"value": &"extension"})
	session.request_action(&"set_tool", {"value": &"select"})
	builder.frame_building()
	await frames(20)
	inside("three buildings")
	await shot("three_%d" % percent)


func _readouts() -> void:
	session.select_structure(int(structures()[0]["key"]))
	await frames(10)
	var wing := int(session.plan.masses[1]["id"])
	session.select_mass(wing)
	await frames(10)
	builder.frame_building()
	await frames(30)
	var before := session.plan.to_dict()
	for spec: Array in [["move", &"move", Vector2(70, 10), false], ["copy", &"move", Vector2(110, 30), true],
			["resize", &"side", Vector2(40, 10), false], ["storeys", &"top", Vector2(0, -60), false],
			["pitch", &"pitch", Vector2(0, -35), false], ["eaves", &"eave", Vector2(0, 30), false]]:
		var from := grip(spec[1], 1 if spec[1] == &"side" else -9)
		if from.x < 0:
			print("INFO no handle ", spec[0])
			continue
		var to: Vector2 = from + spec[2]
		await hold(from, to, spec[3])
		read(spec[0])
		print("INFO gesture %s guides %d" % [spec[0], (session.gesture.get("guides", []) as Array).size()])
		await shot("%s_%d" % [spec[0], percent])
		await key(KEY_ESCAPE)
		await release(to, spec[3])
		check(not hud._readout.visible and not hud._blocked.visible, "%s cancelled, nothing left" % spec[0])
	check(session.plan.to_dict() == before, "cancelled drags changed nothing")
	# Guides: slide the wing back and forth along the house until edges line up.
	var from := grip(&"move")
	var found := 0
	for way: Vector2 in [Vector2(0, 14), Vector2(0, -14), Vector2(14, 6), Vector2(-14, -6)]:
		if found > 0 or from.x < 0:
			break
		move_to(from)
		await frames(2)
		mouse(from, true)
		for i in 8:
			move_to(from + way * (i + 1), MOUSE_BUTTON_MASK_LEFT, way)
			await frames(2)
			found = (session.gesture.get("guides", []) as Array).size()
			if found > 0:
				read("guides")
				await shot("guides_%d" % percent)
				break
		await key(KEY_ESCAPE)
		await release(from)
	print("INFO guides seen ", found)


func _apply_undo_reload() -> void:
	session.request_action(&"set_tool", {"value": &"select"})
	await frames(30)
	state("before apply")
	print("INFO site status ", session.site_status)
	print("INFO caption %s cost %s button %s" % [hud._cost_caption.text, hud._cost.text, hud._primary.text])
	var count := lane.registry.get_count()
	var funds: int = EconomyManager.get_balance_cents()
	await shot("before_apply_%d" % percent)
	for i in 3:
		if not builder.is_open():
			break
		await press(hud._primary)
		await frames(20)
		if builder.is_open():
			print("INFO apply said '%s' reason '%s'" % [said(), session.get_snapshot()["build_reason"]])
	var built := lane.registry.get_count() - count
	var spent: int = funds - EconomyManager.get_balance_cents()
	print("INFO built %d spent %d" % [built, spent])
	check(built == 3, "one Apply built house, garage and shed")
	check(CommandStack.undo(), "one undo")
	await frames(20)
	check(lane.registry.get_count() == count and EconomyManager.get_balance_cents() == funds, "undo removes all and refunds exactly")
	check(CommandStack.redo(), "redo")
	await frames(20)
	check(lane.registry.get_count() == count + built and EconomyManager.get_balance_cents() == funds - spent, "redo at the same price")
	check(SaveService.save_slot(SLOT) == OK, "saved")
	check(SaveService.load_slot(SLOT) == OK, "reloaded")
	await frames(60)
	check(lane.registry.get_count() == count + built, "the property survives a reload: %d" % lane.registry.get_count())
	var house: BuildingInstance = null
	for instance in lane.registry.get_all():
		if instance.primary_id == &"":
			house = instance
	if house == null:
		check(false, "a main building is found")
		return
	await _open(house, house.parcel_id)
	state("reopened")
	check(structures().size() == 3, "reopened with garage and shed")
	builder.frame_building()
	await frames(20)
	inside("reopened")
	await shot("reopened_%d" % percent)
	# Adjust the garage and apply again, then take that back.
	var total: int = EconomyManager.get_balance_cents()
	session.select_structure(int(structures()[1]["key"]))
	await frames(10)
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(10)
	hud.show_tab(&"shape")
	await frames(5)
	await press(hud._shape.depth.up)
	await frames(30)
	state("garage deeper")
	print("INFO caption %s cost %s button %s" % [hud._cost_caption.text, hud._cost.text, hud._primary.text])
	for i in 3:
		if not builder.is_open():
			break
		await press(hud._primary)
		await frames(20)
		if builder.is_open():
			print("INFO apply said '%s' reason '%s'" % [said(), session.get_snapshot()["build_reason"]])
	check(not builder.is_open(), "the change applied")
	print("INFO change charged %d" % (total - EconomyManager.get_balance_cents()))
	check(CommandStack.undo(), "undo the change")
	await frames(10)
	check(EconomyManager.get_balance_cents() == total, "refunded exactly")
	if builder.is_open():
		builder.close()


func _pivot_cards() -> void:
	if builder.is_open():
		builder.close()
	ToolService.deactivate()
	await frames(10)
	var drawers := get_tree().root.find_children("*", "FlyoutDrawer", true, false)
	if drawers.is_empty():
		check(false, "the drawer is found")
		return
	var drawer: FlyoutDrawer = drawers[0]
	await key(KEY_4)
	await frames(20)
	if not drawer.is_open():
		drawer.open_with(&"settings")
	drawer.select_tab(&"camera")
	await frames(20)
	await shot("pivots_%d" % percent)
	for id: StringName in [&"camera_zoom_pivot", &"camera_orbit_pivot"]:
		var card := drawer.get_setting_control(id) as CheckButton
		check(card != null and card.is_visible_in_tree(), "%s card shows" % id)
		if card == null:
			continue
		var view := drawer._tiles.get_global_rect()
		var pages := 0
		while not view.grow(1.0).encloses(card.get_global_rect()) and pages < 8:
			await press(drawer._scroll_forward)
			await frames(30)
			pages += 1
			print("INFO page %d card %s view %s forward %s %s scroll %d" % [pages, card.get_global_rect(), view,
				drawer._scroll_forward.is_visible_in_tree(), drawer._scroll_forward.get_global_rect(), drawer._tiles.scroll_horizontal])
		var reached := view.grow(1.0).encloses(card.get_global_rect())
		check(reached, "%s reached after %d pages" % [id, pages])
		if reached:
			var was := card.button_pressed
			await press(card)
			var now := Pivots.read(Pivots.ZOOM_TO_CURSOR if id == &"camera_zoom_pivot" else Pivots.ORBIT_CURSOR)
			check(now != was, "%s click is stored" % id)
	await shot("pivots_after_%d" % percent)
