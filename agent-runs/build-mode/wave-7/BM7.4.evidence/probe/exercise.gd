extends "base.gd"
## The wave's exercise with mouse and keys. Args: UI scale, fall of the ground.

func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	var lot := lots()[2]
	slope(float(arg(2, "0.08")), lot)
	await frames(60)
	var house := build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]]))
	home_id = house.id
	open(lot.id)
	await frames(90)
	var start := session.plan.to_dict()

	await view(0.45, 0.55, 27.0, Vector3(5, 1.5, 2))
	await exterior(Vector3(8.5, 1.6, 0))
	await kind(&"porch")
	await press(entries().preset_buttons[&"porch_wrap"], "Wraparound porch")
	await drag(at_plan(Vector3(1, 0, -0.1)), at_plan(Vector3(12, 0, -2)), "x_draw")
	var porch := session.selected_attachment
	check(porch != 0, "wraparound porch drawn")
	say(porch)
	print("INFO porch issues ", issues_of(porch))
	await view(PI + 0.55, 0.5, 27.0, Vector3(5, 1.5, 6))
	await exterior(Vector3(1.0, 1.6, 7))
	await kind(&"deck")
	await press(entries().preset_buttons[&"deck_raised"], "Raised deck")
	await drag(at_plan(Vector3(2, 0, 7.1)), at_plan(Vector3(7, 0, 10.5)))
	var deck := session.selected_attachment
	check(deck != 0 and deck != porch, "deck drawn")
	say(deck)
	check(session.plan.platform(deck)["access"].get("kind") != null, "it has a way down: %s" % session.plan.platform(deck)["access"].get("kind"))
	await exterior(Vector3(1.0, 1.6, 7))
	await kind(&"balcony")
	await press(entries().preset_buttons[&"balcony_plain"], "Projecting")
	await click(at_plan(Vector3(7, 4.6, 7)))
	await frames(30)
	var balcony := session.selected_attachment
	check(balcony != deck and balcony != 0, "balcony by a click")
	key(KEY_ESCAPE)
	await frames(5)
	say(balcony)

	# Materials, each for itself.
	for one: Array in [[porch, "post", "bx_board_painted", "tint_paint_blue"], [deck, "rail", "bx_metal_painted", "tint_paint_brick"], [balcony, "floor", "bx_deck_concrete", ""]]:
		var was := {}
		for id: int in [porch, deck, balcony]:
			await reselect(id)
			was[id] = _finishes()
		await reselect(one[0])
		await press(panel().tabs["finish"][0], "Finish")
		await press(panel().finish.rows[one[1]]["head"], one[1])
		await press(part("material_" + one[2]), one[2])
		if one[3] != "":
			await press(part(one[3]), one[3])
		for id: int in [porch, deck, balcony]:
			await reselect(id)
			var now := _finishes()
			for slot: String in now:
				var mine: bool = id == one[0] and slot == one[1]
				check((now[slot] != was[id][slot]) == mine, "%d %s %s" % [id, slot, now[slot]]) if mine or now[slot] != was[id][slot] else null
	var finishes := session.plan.attachments.map(func(r: Dictionary) -> Dictionary: return r["finishes"])
	print("INFO finishes ", finishes)
	await shot("x_back_%d" % percent)

	# Pull the right wall of the house out by its handle.
	session.select_attachment(0)
	await view(0.5, 0.7, 30.0, Vector3(5, 1.5, 3))
	await click(at_plan(Vector3(8.5, 4.6, 0)))
	await frames(20)
	var before := session.plan.to_dict()
	var width := float(session.plan.masses[0]["w"])
	var from := handle_at(builder, 1)
	check(from.x > 0, "side handle of the house")
	await drag(from, from + (from - handle_at(builder, 3)).normalized() * 70.0, "x_resize")
	print("INFO house %.2f -> %.2f wide" % [width, session.plan.masses[0]["w"]])
	check(float(session.plan.masses[0]["w"]) > width, "the house is wider")
	for id: int in [porch, deck, balcony]:
		say(id)
	check(session.plan.attachments.map(func(r: Dictionary) -> Dictionary: return r["finishes"]) == finishes, "finishes kept")
	key(KEY_Z, true)
	await frames(15)
	check(session.plan.to_dict() == before, "one Ctrl+Z for the resize")
	key(KEY_Z, true, true)
	await frames(15)

	# The front door moves to another bay, by the wall card.
	session.select_attachment(0)
	var door := session.plan.auto_door()
	print("INFO door ", door, " doors ", door_keys())
	await _door_moves(door)
	await view(0.45, 0.45, 27.0, Vector3(5, 1.5, 2))
	await shot("x_front_%d" % percent)

	# All the way back and forward.
	var end := session.plan.to_dict()
	var steps := 0
	while session.plan.to_dict() != start and steps < 60:
		key(KEY_Z, true)
		await frames(4)
		steps += 1
	check(session.plan.to_dict() == start, "back to the start in %d x Ctrl+Z" % steps)
	for i in steps:
		key(KEY_Z, true, true)
		await frames(4)
	check(session.plan.to_dict() == end, "and forward again")

	var cents := funds()
	var said := int(LiveLotQuote.compute(BlockLotSite.request(session, session.blueprint(), lane.registry)).get("charge_cents", -1))
	print("INFO status ", session.site_status)
	await press(hud._primary, "Apply")
	await frames(60)
	if rows_of(home_id).is_empty():
		await press(hud._primary, "Apply again (warnings)")
		await frames(60)
	print("INFO paid %d quoted %d" % [cents - funds(), said])
	check(rows_of(home_id).size() == 3 and cents - funds() == said, "applied at the quoted price")
	await leave()
	var built := home().blueprint.blocks.duplicate(true)
	var paid := funds()
	key(KEY_Z, true)
	await frames(30)
	check(rows_of(home_id).is_empty() and funds() == cents, "city undo: %d of %d back" % [funds(), cents])
	key(KEY_Z, true, true)
	await frames(30)
	check(home().blueprint.blocks == built and funds() == paid, "city redo")
	check(SaveService.save_slot(&"x") == OK and SaveService.load_slot(&"x") == OK, "saved and loaded")
	await frames(90)
	check(home().blueprint.blocks == built, "the same after loading")
	await far_look(home().transform.origin + Vector3(0, 2, 0), front + 0.5, 15.0, 6.0)
	await shot("x_city_front_%d" % percent)
	await far_look(home().transform.origin + Vector3(0, 2, 0), front + PI + 0.5, 15.0, 6.0)
	await shot("x_city_back_%d" % percent)
	print("RESULT exercise faults %d" % faults)


func _finishes() -> Dictionary:
	var out := {}
	for slot: Dictionary in session.get_snapshot()["attachment"].get("slots", []):
		out[String(slot["id"])] = String(slot["value"])
	return out


func door_keys() -> Array:
	var out := []
	var door := session.plan.auto_door()
	for cell: Vector3i in session.plan.cells:
		for dir in 4:
			if cell.y == 0 and session.plan.shows_wall(cell, dir) and session.plan.detail_at(cell, dir, door) in [&"door", &"garden_door"]:
				out.append(Vector4i(cell.x, cell.y, cell.z, dir))
	return out


func _pick_bay(cell: Vector3i, dir: int) -> void:
	var rect := session.plan.rect_of(cell.x, cell.z)
	var at := rect.get_center()
	at = [Vector2(at.x, rect.position.y), Vector2(rect.end.x, at.y), Vector2(at.x, rect.end.y), Vector2(rect.position.x, at.y)][dir]
	session.select_mass(1)
	# Beside the middle, where the wall has its handle.
	await click(at_plan(Vector3(at.x + 0.55, 1.9, at.y)))
	await frames(15)
	print("INFO picked ", session.get_snapshot().get("surface", {}))


## Door to window, and the window next but one to a door.
func _door_moves(door: Vector4i) -> void:
	var was := door_keys()
	var before := session.plan.to_dict()
	var other := Vector4i(-99, 0, 0, 0)
	for cell: Vector3i in session.plan.cells:
		if cell.y == 0 and cell.z == door.z and absi(cell.x - door.x) >= 1 and session.plan.shows_wall(cell, door.w):
			other = Vector4i(cell.x, 0, cell.z, door.w)
			break
	# From low down, under the porch roof.
	await view(0.12, 0.05, 15.0 if percent == 100 else 9.0, Vector3(6, 1.4, -1)) # nearer than the parked car
	for one: Array in [[door, "Window"], [other, "Door"]]:
		session.select_attachment(0)
		await _pick_bay(Vector3i(one[0].x, 0, one[0].z), one[0].w)
		await press_text("Surface")
		await press(hud._tabs[&"exterior"][0], "Exterior tab")
		await shot("x_wall_card_%d" % percent)
		await _choose(one[1])
		await frames(15)
	for id: int in [1, 2, 3, 4]:
		if not session.plan.platform(id).is_empty():
			print("INFO after the door moved: ", id, " doors ", session.plan.platform(id)["doors"].map(func(d: Dictionary) -> Vector4i: return d["key"]), issues_of(id))
	print("INFO doors %s -> %s" % [was, door_keys()])
	check(other in door_keys(), "a door at the other bay")
	check(session.plan.to_dict() != before, "the opening moved")


func _choose(what: String) -> void:
	for node: Control in hud._inspector.find_children("*", "Button", true, false):
		var b := node as Button
		if b.is_visible_in_tree() and (b.text == what or b.tooltip_text == what or str(b.name).to_lower().ends_with(what.to_lower())):
			await press(b, "wall: " + what)
			return
	for menu: OptionButton in hud._inspector.find_children("*", "OptionButton", true, false):
		if not menu.is_visible_in_tree():
			continue
		for i in menu.item_count:
			if menu.get_item_text(i) == what:
				await seen(menu)
				await pick(menu, what, "x_menu")
				return
	check(false, "no wall choice %s" % what)
