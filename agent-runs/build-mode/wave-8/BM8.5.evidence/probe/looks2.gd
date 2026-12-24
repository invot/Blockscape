extends "plants.gd"
## Front views without trees in the way: every species on a white garden trellis at default and
## at full settings, ivy on real brick, and what a fence carries. Args: 100.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(40, 40))
	EconomyManager.set_balance_cents(80_000_000)
	for plants: LandscapePlants in main.find_children("*", "LandscapePlants", true, false):
		plants.visible = false
	var lot := lots()[2]
	var plan := design("Brick", [[Rect2(0, 0, 12, 7), 0, 2, {"material": "brick", "style": "traditional", "roof": "gable"}]])
	home_id = build_on(lot, plan).id
	open(lot.id)
	await frames(60)
	for tree in builder.find_children("*", "LandscapePlants", true, false):
		tree.visible = false
	var kinds := ["rose", "clematis", "honeysuckle", "wisteria", "grape", "ivy"]
	for i in 6:
		session.request_action(&"set_attachment_tool", {"preset": &"trellis_wall"})
		await frames(3)
		await view(PI, 0.7, 26.0, Vector3(6, 0, 12))
		await click(at_plan(Vector3(-1.0 + i * 2.6, 0, 13)))
		await frames(12)
		var id := session.selected_attachment
		session.request_action(&"add_climber", {"species": kinds[i]})
		await frames(5)
	await grown()
	print("INFO ", spots())
	for set: Array in [["default", {}], ["default_80", {"coverage": 0.8, "density": 0.8}], ["full", {"coverage": 1.0, "density": 1.0, "maturity": 1.0}]]:
		if not set[1].is_empty():
			for id: int in ClimberRules.ids(session.plan.climbers):
				session.request_action(&"set_climber", {"id": id, "values": set[1]})
		await grown()
		print("INFO %s clusters %s" % [set[0], draft().map(func(f: Array) -> int: return f[0])])
		session.select_climber(0)
		session.select_attachment(0)
		session.select_mass(0)
		await view(PI, 0.15, 13.0, Vector3(5.5, 1.1, 13))
		await shot("k_%s" % set[0])
	var cells: Array = session.plan.cells.keys().filter(func(c: Vector3i) -> bool: return c.y == 0 and session.plan.shows_wall(c, 3))
	session.select_surface(cells[0], 3)
	await frames(5)
	session.request_action(&"add_climber", {"species": "ivy"})
	await grown()
	clean("brick", draft().slice(-1))
	session.select_climber(0)
	session.select_mass(0)
	await view(-PI * 0.5 + 0.3, 0.15, 11.0, Vector3(0, 2.4, 3.5))
	await shot("k_brick")
	print("RESULT looks2 faults %d" % faults)
