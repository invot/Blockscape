extends "plants.gd"
## The wave's exercise with buttons, mouse and keys: a rose on a porch trellis and ivy on a wall;
## porch deeper, a window moved, pruned, lattice resized, undo, Apply, Ctrl+Z in the city, reload.


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 10, 7), 0, 2, {}]])).id
	var bare: Dictionary = home().blueprint.blocks.duplicate(true)
	open(lot.id)
	await frames(90)
	await view(0.45, 0.45, 20.0, Vector3(5, 1.5, 0))
	await exterior(Vector3(8.5, 1.6, 0))
	await kind(&"porch")
	await press(entries().preset_buttons[&"porch_covered"], "Covered porch")
	await drag(at_plan(Vector3(1, 0, -0.1)), at_plan(Vector3(7, 0, -2.2)))
	var porch := session.selected_attachment
	check(porch != 0, "a porch drawn")
	var cover: Control = panel().rows["cover"]["control"]
	await tab_of(cover)
	await seen(cover)
	await pick(cover, "Pergola", "g_cover")
	check(prop("cover") == "pergola", "with a pergola")
	var shape := session.plan.platform(porch)
	var rect: Rect2 = shape["rects"][0]

	# The trellis, by the Garden card and a click near the porch's front edge.
	var card := await garden(&"trellises")
	await press(card.trellis_buttons["trellis_wall"], "Wall trellis")
	await click(at_plan(Vector3(rect.position.x + 1.0, float(shape["y"]), rect.position.y + 0.25)))
	await frames(20)
	var lattice := session.selected_attachment
	check(lattice != porch and session.plan.platform(lattice).get("kind") == AttachmentRules.ATTACHMENT, "a trellis on the porch: %s" % session.plan.platform(lattice).get("type"))
	await press(panel().planting.buttons["rose"], "Rose on it")
	await grown()
	var rose := session.selected_climber
	check(rose != 0, "a rose")
	var frame: Transform3D = session.plan.platform(lattice)["frame"]
	await view(0.35, 0.15, 6.0, frame * Vector3(0.9, 1.1, 0))
	await shot("g_rose_default")
	print("INFO rose ", draft())

	# Ivy on the side wall.
	card = await garden(&"climbers") if hud._garden.visible else null
	if card == null:
		key(KEY_ESCAPE)
		await frames(10)
		session.select_climber(0)
		session.select_attachment(0)
		card = await garden(&"climbers")
	await view(-1.45, 0.25, 17.0, Vector3(0, 2, 3))
	await press(card.species_buttons["ivy"], "Ivy")
	var wall := GrowthSurfaces.find(session.plan.surfaces(), "wall:1:3")
	await click(at_plan(GrowthSurfaces.at(wall, Vector2((wall["size"] as Vector2).x * 0.5, 2.9))))
	key(KEY_ESCAPE)
	await grown()
	check(session.plan.climbers.size() == 2, "and an ivy: %s" % [spots()])
	var first := draft()
	clean("planted", first)
	await shot("g_ivy")

	# A window moved: one bay blank, another gets it, by the wall's own menu.
	var windows: Array = []
	var blanks: Array = []
	for cell: Vector3i in session.plan.cells:
		if cell.y == 0 and session.plan.shows_wall(cell, 3):
			(blanks if session.plan.detail_at(cell, 3, session.plan.auto_door()) == &"blank" else windows).append(cell)
	print("INFO bays with a window ", windows, " blank ", blanks)
	var start := session.plan.to_dict()
	if blanks.is_empty():
		await bay(windows[0], "Blank")
		await grown()
		first = draft()
		blanks.append(windows.pop_front())
	await bay(windows[0], "Blank")
	await bay(blanks[0], "Window")
	await grown()
	var moved := draft()
	print("INFO details now ", session.plan.to_dict() != start, " ", spots())
	check(session.plan.to_dict() != start, "the window moved")
	clean("window moved", moved)
	check(moved[1][2] != first[1][2] and moved[0][2] == first[0][2], "only the ivy grows another way")
	await view(-1.45, 0.25, 17.0, Vector3(0, 2, 3))
	await shot("g_window_moved")

	# The porch deeper, by its slider.
	await view(0.45, 0.35, 18.0, Vector3(4, 1.5, -1))
	await reselect(porch)
	var root: Vector3 = nodes(builder._model)[0].global_position
	var was := float(session.plan.platform(porch)["depth"])
	var depth: Control = panel().rows["depth_m"]["control"]
	await tab_of(depth)
	await slide(depth, 0.45)
	await grown()
	var deeper := draft()
	print("INFO depth %.2f to %.2f, issues %s, the vine moved %s" % [was, session.plan.platform(porch)["depth"], issues_of(porch), nodes(builder._model)[0].global_position - root])
	check(float(session.plan.platform(porch)["depth"]) > was + 0.3, "a deeper porch")
	check(session.plan.plants()[0]["spot"]["status"] == ClimberRules.OK and deeper[1][2] == moved[1][2], "the rose goes along, the ivy stays")
	clean("deeper porch", deeper)
	await shot("g_deeper")

	# Pruned with the card's own button and a stroke.
	session.select_climber(rose)
	await frames(15)
	await press(hud._climber.prune_button, "Prune")
	frame = session.plan.platform(lattice)["frame"]
	var foot: Vector2 = session.plan.plants()[0]["spot"]["root_m"]
	await view(0.35, 0.2, 9.0, frame * Vector3(0.9, 1.1, 0))
	await drag(at_plan(frame * Vector3(foot.x - 0.5, foot.y + 1.2, 0)), at_plan(frame * Vector3(foot.x + 0.5, foot.y + 1.2, 0)))
	key(KEY_ESCAPE)
	await grown()
	var pruned := draft()
	check(pruned[0][0] < deeper[0][0], "pruned from %d to %d clusters, cuts %d" % [deeper[0][0], pruned[0][0], session.plan.climbers[0]["cuts"].size()])
	await shot("g_pruned")
	var kept := session.plan.to_dict()

	# The lattice wider by its slider, undone and done again with the keys.
	await reselect(lattice)
	var width: Control = panel().rows["width_m"]["control"]
	await tab_of(width)
	await slide(width, 0.3)
	await grown()
	var wide := draft()
	var after := session.plan.to_dict()
	check(after != kept, "lattice %.2f m wide" % session.plan.platform(lattice)["size"].x)
	clean("wider lattice", wide)
	await shot("g_lattice")
	key(KEY_Z, true)
	await grown()
	check(session.plan.to_dict() == kept and draft() == pruned, "Ctrl+Z: the old lattice, the same leaves")
	key(KEY_Z, true, true)
	await grown()
	check(session.plan.to_dict() == after and draft() == wide, "Ctrl+Shift+Z: the wide one again")

	# Apply by its button: what it says it costs is what is paid.
	var money := funds()
	print("INFO on screen ", on_screen(["$", "§"]), " button ", hud._primary.text)
	var quote := LiveLotQuote.compute({"kind": &"revision", "building_id": home_id, "blueprint": session.blueprint(), "registry": lane.registry, "terrain": TerrainService})
	await shot("g_before_apply")
	await press(hud._primary, "Apply changes")
	await frames(60)
	var paid := money - funds()
	var stored: Dictionary = home().blueprint.blocks.duplicate(true)
	print("INFO paid %d, quote %s, climber cents %s, attachment cents %s" % [paid, quote.get("charge_cents"), stored.get("climber_cents"), stored.get("attachment_cents")])
	check(paid > 0 and paid == int(quote.get("charge_cents", -1)), "paid what was quoted")
	check(stored.get("climber_cents") == 2 * ClimberRules.ROOT_CENTS, "two plants at $45")
	await leave()
	await grown()
	check(town()[0] == wide, "the city shows the same leaves")
	check(everywhere() == 2, "and no other plants: %d" % everywhere())
	key(KEY_Z, true)
	await frames(40)
	check(funds() == money and home().blueprint.blocks == bare and everywhere() == 0, "Ctrl+Z in the city: money to the cent, no plants left (%d)" % everywhere())
	key(KEY_Z, true, true)
	await frames(40)
	await grown()
	check(funds() == money - paid and home().blueprint.blocks == stored and town()[0] == wide, "and again")
	var stood := town()
	await far_look(home().transform.origin + Vector3.UP * 2.0, front - 0.4, 16.0, 6.0)
	await shot("g_city")
	check(SaveService.save_slot(&"gate") == OK and SaveService.load_slot(&"gate") == OK, "saved and loaded")
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	await frames(60)
	await grown()
	check(home().blueprint.blocks == stored and town() == stood and everywhere() == 2, "the same plants in the same place after loading")
	check(funds() == money - paid, "the same money")
	await far_look(home().transform.origin + Vector3.UP * 2.0, front - 0.4, 16.0, 6.0)
	await shot("g_loaded")
	open(lot.id)
	await frames(60)
	await grown()
	check(draft() == wide and not session.has_changes(), "the builder too, with nothing to apply")
	print("RESULT gate faults %d" % faults)


func bay(cell: Vector3i, what: String) -> void:
	session.select_climber(0)
	session.select_attachment(0)
	await view(-1.45, 0.25, 17.0, Vector3(0, 2, 3))
	await _pick_bay(cell, 3)
	if session.selected_climber != 0:
		print("INFO the click took the plant")
		session.request_action(&"select_climber", {"value": 0})
		await frames(5)
		session.select_surface(cell, 3)
		await frames(15)
	await press_text("Surface")
	await press(hud._tabs[&"exterior"][0], "Exterior tab")
	await _choose(what)
	await frames(20)
