extends "exercise.gd"
## An opening behind a deck moved to another bay with the mouse, undone and reloaded.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	slope(0.05, lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(90)
	await view(PI + 0.4, 0.35, 24.0, Vector3(5, 1.5, 7))
	await exterior(Vector3(1.0, 4.4, 7))
	await kind(&"deck")
	await press(entries().preset_buttons[&"deck_raised"], "Raised deck")
	await drag(at_plan(Vector3(0.5, 0, 7.1)), at_plan(Vector3(9.5, 0, 10)))
	var deck := session.selected_attachment
	key(KEY_ESCAPE)
	await frames(10)
	say(deck)
	print("INFO deck doors ", session.plan.platform(deck)["doors"], " all ", door_keys())
	var before := session.plan.to_dict()
	var old: Vector4i = session.plan.platform(deck)["doors"][0]["key"]
	var to := old
	for cell: Vector3i in session.plan.cells:
		if cell.y == 0 and cell.z == old.z and cell.x != old.x:
			to = Vector4i(cell.x, 0, cell.z, 2)
	for one: Array in [[old, "Window"], [to, "Garden Door"]]:
		session.select_attachment(0)
		await _pick_bay(Vector3i(one[0].x, 0, one[0].z), 2)
		await press_text("Surface")
		await press(hud._tabs[&"exterior"][0], "Exterior tab")
		if true:
			print("INFO card ", buttons_seen(hud._inspector))
			for menu: OptionButton in hud._inspector.find_children("*", "OptionButton", true, false):
				if menu.is_visible_in_tree():
					print("INFO menu ", menu.name, " ", range(menu.item_count).map(func(i: int) -> String: return menu.get_item_text(i)))
			await shot("o_card")
		await _choose(one[1])
		await frames(20)
		print("INFO doors ", door_keys(), " deck doors ", session.plan.platform(deck)["doors"].map(func(d: Dictionary) -> Vector4i: return d["key"]), issues_of(deck))
	check(to in door_keys() and not old in door_keys(), "the opening moved from %s to %s" % [old, to])
	await shot("o_moved")
	var after := session.plan.to_dict()
	var steps := 0
	while session.plan.to_dict() != before and steps < 10:
		key(KEY_Z, true)
		await frames(6)
		steps += 1
	check(session.plan.to_dict() == before, "undone in %d steps" % steps)
	for i in steps:
		key(KEY_Z, true, true)
		await frames(6)
	check(session.plan.to_dict() == after, "redone")
	await press(hud._primary, "Apply")
	await frames(60)
	await leave()
	var built := home().blueprint.blocks.duplicate(true)
	check(built.get("attachments", []).size() == 1, "applied")
	check(SaveService.save_slot(&"o") == OK and SaveService.load_slot(&"o") == OK, "saved and loaded")
	await frames(60)
	check(home().blueprint.blocks == built, "same after loading")
	print("RESULT opening faults %d" % faults)
