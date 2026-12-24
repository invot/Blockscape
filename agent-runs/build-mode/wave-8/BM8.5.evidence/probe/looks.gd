extends "plants.gd"
## Pictures: climbers on brick, siding, a porch, a trellis and a fence at default settings and by
## coverage; the flower colour under the pointer; the species drop-down. Args: UI scale.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	EconomyManager.set_balance_cents(80_000_000)
	var free := lots()
	for one: Array in [["brick", &"traditional_brick", 2], ["siding", &"suburban", 4]]:
		var lot: ZoneParcel = free[one[2]]
		home_id = build_on(lot, styled([[Rect2(0, 0, 11, 7), 0, 2, {}]], one[1])).id
		open(lot.id)
		await frames(60)
		session.request_action(&"add_attachment", {"preset": &"porch_covered"})
		var porch := session.selected_attachment
		session.request_action(&"set_attachment", {"key": "cover", "value": "pergola"})
		session.request_action(&"add_climber", {"species": "wisteria"})
		var cells: Array = session.plan.cells.keys().filter(func(c: Vector3i) -> bool: return c.y == 0 and session.plan.shows_wall(c, 3))
		session.select_attachment(0)
		session.select_surface(cells[0], 3)
		await frames(5)
		session.request_action(&"add_climber", {"species": "ivy"})
		await grown()
		print("INFO %s %s %s" % [one[0], spots(), draft()])
		clean(one[0], draft())
		await _still("l_%s_wall_default" % one[0], -1.2, 0.2, 14.0, Vector3(0, 2.2, 3))
		await _still("l_%s_porch_default" % one[0], 0.5, 0.2, 13.0, Vector3(5, 1.8, -1))
		for id: int in ClimberRules.ids(session.plan.climbers):
			session.request_action(&"set_climber", {"id": id, "values": {"coverage": 1.0, "maturity": 1.0, "density": 0.8}})
		await grown()
		clean("%s, full" % one[0], draft())
		await _still("l_%s_wall_full" % one[0], -1.2, 0.2, 14.0, Vector3(0, 2.2, 3))
		await _still("l_%s_porch_full" % one[0], 0.5, 0.2, 13.0, Vector3(5, 1.8, -1))
		for i in 2:
			if home().blueprint.blocks.get("climbers", []).is_empty():
				await click(hud._primary.get_global_rect().get_center())
				await frames(40)
		await leave()

	# A rose on a trellis: default, then by coverage and density.
	open(free[4].id)
	await frames(60)
	session.request_action(&"set_attachment_tool", {"preset": &"trellis_wall"})
	await frames(5)
	await view(-0.2, 0.35, 16.0, Vector3(-3, 1.0, 0))
	move_to(at_plan(Vector3(-3.0, 0, 0)))
	await frames(20)
	print("INFO aim ", session.tool, " ", hud._gesture, " ", builder._aim_box.get("why"))
	await shot("l_aim_%d" % percent)
	await click(at_plan(Vector3(-3.0, 0, 0)))
	await frames(20)
	var lattice := session.selected_attachment
	key(KEY_ESCAPE)
	await reselect(lattice)
	await press(panel().planting.buttons["rose"], "Rose")
	await grown()
	var rose := session.selected_climber
	var frame: Transform3D = session.plan.platform(lattice)["frame"]
	var wide := (session.plan.platform(lattice)["size"] as Vector2)
	for set: Array in [["default", {}], ["cover_80", {"coverage": 0.8}], ["dense", {"coverage": 0.8, "density": 0.8}], ["full", {"coverage": 1.0, "density": 0.8, "maturity": 1.0}]]:
		if not set[1].is_empty():
			session.request_action(&"set_climber", {"id": rose, "values": set[1]})
			await grown()
		print("INFO rose %s %s %s" % [set[0], session.plan.climbers[-1]["look"], draft()[-1]])
		var face := frame.basis.z
		await _still("l_rose_%s" % set[0], atan2(face.x, -face.z) + 0.35, 0.12, 6.0, frame * Vector3(wide.x * 0.5, wide.y * 0.5, 0))
	session.request_action(&"set_climber", {"id": rose, "values": {"coverage": 0.6, "density": 0.5, "maturity": 0.7}})

	# Under the pointer only: another flower colour; the menu of species.
	session.select_climber(rose)
	await grown()
	var card: Control = hud._climber
	var kept := session.plan.to_dict()
	var was := _bloom_look()
	var last: Button = card.swatches[card.swatches.keys()[-1]]
	await seen(last)
	await hover(last)
	await grown()
	var over := _bloom_look()
	await shot("l_bloom_hover_%d" % percent)
	check(session.plan.to_dict() == kept, "hovering a colour changes nothing in the design")
	check(over != was, "hovering a colour shows it")
	move_to(Vector2(800, 300))
	await frames(20)
	await grown()
	check(_bloom_look() == was, "and it is back when the pointer leaves")
	var menu: OptionButton = card.species_menu
	print("INFO species menu ", menu.get_global_rect(), " items ", range(menu.item_count).map(func(i: int) -> String: return menu.get_item_text(i)))
	await seen(menu)
	await click(menu.get_global_rect().get_center())
	await frames(15)
	var popup := menu.get_popup()
	var on_top := Rect2(Vector2(popup.position), Vector2(popup.size)).intersects(menu.get_global_rect().grow(-2.0))
	print("INFO list ", popup.visible, " ", popup.position, " ", popup.size, " button ", menu.get_screen_transform() * Rect2(Vector2.ZERO, menu.size))
	await shot("l_menu_%d" % percent)
	check(popup.visible, "the list stays open after a click")
	check(not on_top, "the list does not cover its button")
	key(KEY_ESCAPE)
	await frames(10)
	if popup.visible:
		popup.hide()
	await pick(menu, "Honeysuckle", "l_menu_pick_%d" % percent)
	await grown()
	check(str(session.plan.climbers[-1]["species"]) == "honeysuckle", "another plant by the list: %s" % session.plan.climbers[-1]["species"])
	print("RESULT looks faults %d" % faults)


## What colours the flowers of the drawn plants have now.
func _bloom_look() -> int:
	return hash(nodes(builder._model).map(func(n: Node) -> Array: return n.look))

func _still(name: String, turn: float, tilt: float, away: float, at: Vector3) -> void:
	session.select_climber(0)
	session.select_attachment(0)
	session.select_mass(0)
	move_to(Vector2(800, 880))
	await view(turn, tilt, away, at)
	await shot("%s_%d" % [name, percent])
