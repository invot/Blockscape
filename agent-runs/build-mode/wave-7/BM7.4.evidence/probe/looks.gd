extends "base.gd"
## Close pictures: a rooftop deck, a porch, a deck cut into a steep slope. looks.gd 100

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	slope(-0.12, lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	for row: Array in [[&"contemporary", &"deck_roof", "roof"], [&"suburban", &"porch_covered", "posts"], [&"suburban", &"deck_raised", "cut"]]:
		session.plan = styled([[Rect2(0, 0, 10, 7), 0, 2, {}]], row[0])
		session.selected = 1
		session.select_mass(1)
		check(session.request_action(&"add_attachment", {"preset": row[1]}), "%s" % row[1])
		var id := session.selected_attachment
		await frames(20)
		print("INFO ", row[1], " ", issues_of(id), " ", session.site_status)
		session.select_attachment(0)
		session.select_mass(0)
		var dir := int(session.plan.platform(id)["dir"])
		var turn: float = [0.55, PI * 0.5 + 0.55, PI + 0.55, -PI * 0.5 + 0.55][dir]
		var at := Vector3(5, 6.0, 3.5) if row[2] == "roof" else Vector3(5, 0.8, -1.0 if dir == 0 else 8.5)
		await view(turn, 0.75 if row[2] == "roof" else 0.12, 15.0 if row[2] == "roof" else 8.0, at)
		await shot("o_%s" % row[2])
		if row[2] == "cut":
			await view(turn + 0.2, 0.7, 16.0, at)
			await shot("o_cut_above")
			await view(turn + 1.4, 0.1, 9.0, at)
			await shot("o_cut_side")
	for i in 2:
		if rows_of(home_id).is_empty():
			await click(hud._primary.get_global_rect().get_center())
			await frames(50)
	check(rows_of(home_id).size() == 1, "the deck in the steep slope applied")
	await leave()
	var foot := home().transform.origin
	var back := atan2(-lot.frontage_dir.x, lot.frontage_dir.y)
	await far_look(foot + Vector3(0, 1.0, 0), back + 0.5, 15.0, 9.0)
	await shot("o_cut_city")
	await far_look(foot + Vector3(0, 0.6, 0) - Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * 5.0, back + 0.9, 7.0, 2.6)
	await shot("o_cut_city_near")
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(30)
	await shot("o_cut_city_build")
	# The same without the tint the lots have in Plan and Build.
	for node in main.find_children("*", "ZoneOverlayMesh", true, false):
		print("INFO lot tint ", node.name, " ", node.visible)
		node.visible = false
	await frames(20)
	await shot("o_cut_city_untinted")
	await far_look(foot + Vector3(0, 1.0, 0), back + 0.5, 15.0, 9.0)
	await shot("o_cut_city_untinted_far")
	print("RESULT looks faults %d" % faults)
