extends "cases.gd"
## A patio or low deck on the uphill street side, where levelling would reach past the lot line:
## what the player reads, and the ways out. Args: 100, fall.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	slope(float(arg(2, "0.05")), lot)
	await frames(60)
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	_start = session.plan.to_dict()
	await view(0.5, 0.6, 26.0, Vector3(5, 1.0, -1))
	for preset: StringName in [&"deck_patio", &"deck_stepped"]:
		await place(preset, Vector3(5.4, 1.5, 0))
		var id := session.selected_attachment
		check(id != 0, "%s placed" % preset)
		print("INFO %s %s row %s remedy %s" % [preset, issues_of(id), session.plan.platform(id)["row"]["params"], (session.plan.platform(id)["issues"] as Array).map(func(i: Dictionary) -> String: return i["remedy"])])
		var seen_text := []
		for l: Label in hud.find_children("*", "Label", true, false):
			if l.is_visible_in_tree() and ("lawn" in l.text or "lot line" in l.text):
				seen_text.append(l.text)
		print("INFO on screen: ", seen_text)
		await shot("l_%s" % preset)
		var here := session.plan.to_dict()
		for one: Array in [["depth_m", 2.0], ["depth_m", 1.5], ["lift_m", 0.3], ["lift_m", 0.45], ["lift_m", 0.6]]:
			session.request_action(&"set_attachment", {"key": one[0], "value": one[1]})
			await frames(15)
			print("INFO %s %s: %s" % [one[0], one[1], issues_of(id)])
			while session.plan.to_dict() != here:
				key(KEY_Z, true)
				await frames(4)
		session.select_attachment(0)
		session.select_mass(0)
		await drag(at_plan(Vector3(1.2, 4.4, 0)), at_plan(Vector3(1.2, 4.4, 2)))
		await frames(20)
		print("INFO house pulled 2 m back by the mouse: %s %s" % [session.site_status, issues_of(id)])
		await back()
	print("RESULT lotline faults %d" % faults)
