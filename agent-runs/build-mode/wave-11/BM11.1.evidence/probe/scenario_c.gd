extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## Six storeys: a wide balcony and two plain ones by click, a finish of its own for one, then the house is
## pulled wider: balconies, places and finishes stay; Apply, city, save and load.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	EconomyManager.set_balance_cents(900_000_000)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(32, 40))
	var lot := lots()[2]
	var house := build_on(lot, styled([[Rect2(0, 0, 14, 10), 0, 6, {}]], &"urban"))
	check(house != null, "a house of six storeys stands")
	if house == null:
		return
	home_id = house.id
	open(lot.id)
	await frames(90)
	await view(0.45, 0.35, 46.0, Vector3(7, 9, 2))
	for one: Array in [[&"balcony_wide", 4], [&"balcony_plain", 2], [&"balcony_plain", 3]]:
		session.select_attachment(0)
		await exterior(Vector3(12.5, 1.6, 0))
		await kind(&"balcony")
		await press(entries().preset_buttons[one[0]], one[0])
		await click(at_plan(Vector3(4.0, one[1] * 3.0 + 1.4, 0)))
		await frames(30)
		key(KEY_ESCAPE)
		await frames(6)
	var rows := session.plan.attachments.duplicate(true)
	print("INFO rows ", rows.map(func(r: Dictionary) -> String: return "%s storey %s" % [r.get("type"), r.get("floor", r.get("storey"))]))
	check(rows.size() == 3, "three balconies by click: %d" % rows.size())
	for row in session.plan.attachments:
		print("INFO issues ", issues_of(int(row["id"])))
	if not rows.is_empty():
		await reselect(int(session.plan.attachments[0]["id"]))
		await press(panel().tabs["finish"][0], "Finish")
		await press(panel().finish.rows["floor"]["head"], "floor")
		await press(part("material_bx_deck_concrete"), "concrete")
	var finishes := session.plan.attachments.map(func(r: Dictionary) -> Dictionary: return r["finishes"])
	await shot("c_1_balconies")
	session.select_attachment(0)
	session.select_mass(1)
	await frames(20)
	var width := float(session.plan.masses[0]["w"])
	var from := handle_at(builder, 1)
	await drag(from, from + (from - handle_at(builder, 3)).normalized() * 45.0)
	check(float(session.plan.masses[0]["w"]) > width, "wider: %.1f to %.1f" % [width, session.plan.masses[0]["w"]])
	check(session.plan.attachments.size() == rows.size() and session.plan.attachments.map(func(r: Dictionary) -> Dictionary: return r["finishes"]) == finishes, "balconies and finishes kept")
	for row in session.plan.attachments:
		say(int(row["id"]))
	await shot("c_2_wider")
	var cents := funds()
	for i in 2:
		if funds() == cents:
			await press(hud._primary, "Apply")
			await frames(60)
	check(funds() != cents, "applied")
	await leave()
	var built := home().blueprint.blocks.duplicate(true)
	check(SaveService.save_slot(&"c") == OK and SaveService.load_slot(&"c") == OK, "saved and loaded")
	await frames(90)
	check(home().blueprint.blocks == built, "the same after loading")
	await far_look(home().transform.origin + Vector3(0, 8, 0), front + 0.5, 30.0, 10.0)
	await shot("c_3_city")
	print("RESULT scenario_c faults %d" % faults)
