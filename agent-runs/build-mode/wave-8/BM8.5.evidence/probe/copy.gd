extends "plants.gd"
## A small part with a porch, a trellis and three plants copied and mirrored in a wide lot.

func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(40, 40))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 6, 6), 0, 2, {}]])).id
	open(lot.id)
	await frames(60)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
	session.request_action(&"add_climber", {"species": "clematis"})
	for face: int in [2, 1]:
		var cells: Array = session.plan.cells.keys().filter(func(c: Vector3i) -> bool: return c.y == 0 and session.plan.shows_wall(c, face))
		session.select_attachment(0)
		session.select_surface(cells[0], face)
		await frames(5)
		session.request_action(&"add_climber", {"species": "ivy"})
	await grown()
	print("INFO start ", spots())
	clean("start", draft())
	var n := 0
	for one: Array in [[&"mirror", {"axis": "x"}], [&"mirror", {"axis": "z"}], [&"mirror", {"axis": "x", "copy": true}], [&"mirror", {"axis": "z", "copy": true}], [&"duplicate_mass", {"dir": 1}], [&"duplicate_mass", {"dir": 3}], [&"duplicate_mass", {"dir": 1, "count": 2}]]:
		var here := session.plan.to_dict()
		session.select_mass(1)
		var ok := session.request_action(one[0], one[1])
		await grown()
		print("INFO %s %s ok %s '%s': %s" % [one[0], one[1], ok, hud._reason.get_node("Text").text, spots()])
		clean(str(one), draft())
		check(draft().size() == spots().filter(func(s: Array) -> bool: return s[3] != ClimberRules.LOST).size(), "every plant that grows is drawn")
		await view(0.45, 0.4, 32.0, Vector3(6, 1.5, 2))
		await shot("copy_%d" % n)
		n += 1
		if session.plan.to_dict() != here:
			key(KEY_Z, true)
			await frames(20)
			check(session.plan.to_dict() == here, "undone")
	print("RESULT copy faults %d" % faults)
