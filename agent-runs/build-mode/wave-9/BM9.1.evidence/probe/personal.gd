extends "res://agent-runs/build-mode/wave-7/BM7.4.evidence/probe/base.gd"
## The wave's exercise with mouse and keys: a furnished cottage, a planter pulled away, a chair
## placed and copied, siding repainted, shuffled twice, resized, applied, reloaded.


func town_pieces() -> int:
	return lane.registry._details.count()


func here(id: Variant) -> Dictionary:
	return session.plan.detail_site().find(id)


func middle(id: Variant) -> Vector3:
	return (here(id)["box"] as AABB).get_center()


func pick_auto(items: Array) -> Dictionary:
	for entry in session.plan.details():
		if entry["id"] is String and entry["item"] in items and entry["parts"].size() == 1 and int((entry["slot"] as Dictionary).get("face", 0)) == 0:
			return entry
	return {}


func touches(when: String, all: Array[int], off: String) -> void:
	for id in all:
		check(here(id).get("status") in ["ok", "moved"], "%s: %s %d is there %s" % [when, here(id).get("item"), id, here(id).get("reason")])
	var ids := session.plan.details().map(func(e: Dictionary) -> String: return str(e["id"]))
	for id: String in ids:
		check(ids.count(id) == 1, "%s: %s once" % [when, id]) if ids.count(id) != 1 else null
	for entry in session.plan.details():
		if not entry["slot"].is_empty() and DetailRules.slot_key(entry["slot"]) == off:
			check(entry["state"] == "off", when + ": the light stays gone")


func run() -> void:
	percent = 100
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 9, 7), 0, 2, {}]], &"cottage")).id
	check(town_pieces() == 0, "a house of before has no details")
	open(lot.id)
	await frames(90)
	check(session.plan.details().is_empty(), "nor when it is opened")
	session.request_action(&"set_detail_rules", {"on": true})
	session.request_action(&"set_detail_rules", {"key": "density", "value": 1.0})
	await view(0.45, 0.32, 17.0, Vector3(4.5, 1.8, 0))
	await shot("p1_furnished")

	# A planter by the door: click, pull away.
	var pot := pick_auto(["pot_round", "planter_box"])
	check(not pot.is_empty(), "a planter by the front")
	var from := middle(pot["id"])
	await click(at_plan(from))
	check(is_same(session.selected_detail, pot["id"]), "a click picks it: %s" % [session.selected_detail])
	await shot("p2_picked")
	await drag(at_plan(from), at_plan(from + Vector3(1.0, 0, -1.6)))
	var planter: int = session.selected_detail if session.selected_detail is int else 0
	check(planter != 0 and here(planter)["state"] == "detached", "pulled away it is its own")
	print("INFO planter from %s to %s" % [from, middle(planter) if planter != 0 else null])

	# A chair placed with the tool, then Ctrl+D.
	session.request_action(&"set_detail_tool", {"item": "chair_bistro"})
	move_to(at_plan(Vector3(1.6, 0.05, -1.7)))
	await frames(20)
	await shot("p3_placing")
	await click(at_plan(Vector3(1.6, 0.05, -1.7)))
	var chair: int = session.selected_detail if session.selected_detail is int else 0
	check(chair != 0 and here(chair)["item"] == "chair_bistro", "a chair where the pointer was: %s" % [middle(chair) if chair != 0 else null])
	key(KEY_ESCAPE)
	await frames(10)
	await click(at_plan(middle(chair)))
	if session.selected_detail is not int or session.selected_detail != chair:
		session.select_detail(chair)
	key(KEY_D, true)
	await frames(20)
	var copy: int = session.selected_detail
	check(copy != chair, "Ctrl+D copies it")

	# A light taken away with Delete, a window box locked.
	var light := pick_auto(["light_lantern", "hanging_basket"])
	var off := DetailRules.slot_key(light["slot"])
	await click(at_plan(middle(light["id"])))
	check(is_same(session.selected_detail, light["id"]), "the light is picked")
	key(KEY_DELETE)
	await frames(15)
	check(session.plan.masses.size() == 1, "Delete leaves the house")
	var box := pick_auto(["window_box"])
	session.select_detail(box["id"])
	session.request_action(&"lock_detail")
	var locked: int = session.selected_detail
	var mine: Array[int] = [planter, chair, copy, locked]
	touches("first", mine, off)

	session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"})
	await frames(30)
	touches("repainted", mine, off)
	await shot("p4_repainted")
	for i in 2:
		session.select_mass(0)
		key(KEY_X)
		await frames(40)
		touches("shuffle %d" % (i + 1), mine, off)
	await shot("p5_shuffled")
	await click(at_plan(Vector3(7.6, 4.4, 0)))
	await frames(20)
	var width := float(session.plan.masses[0]["w"])
	var handle := handle_at(builder, 1)
	await drag(handle, handle + (handle - handle_at(builder, 3)).normalized() * 70.0)
	check(float(session.plan.masses[0]["w"]) > width, "wider: %.2f to %.2f" % [width, session.plan.masses[0]["w"]])
	touches("resized", mine, off)
	await view(0.45, 0.32, 17.0, Vector3(4.5, 1.8, 0))
	await shot("p6_resized")

	var parts := 0
	for entry in session.plan.details():
		parts += entry["parts"].size()
	var cents := funds()
	check(town_pieces() == 0, "the city draws nothing of it meanwhile")
	for i in 2:
		if not hud._primary.disabled and home().blueprint.blocks.get("details", []).is_empty():
			await click(hud._primary.get_global_rect().get_center())
			await frames(60)
	print("INFO paid ", cents - funds())
	check(home().blueprint.blocks.get("details", []).size() == session.plan.detail_rows.size(), "applied")
	await leave()
	check(town_pieces() == parts, "the city draws the same %d pieces: %d" % [parts, town_pieces()])
	var kept: Dictionary = home().blueprint.blocks.duplicate(true)
	await far_look(home().transform.origin + Vector3(0, 1.5, 0), front + 0.45, 14.0, 5.0)
	await shot("p7_city")
	key(KEY_Z, true)
	await frames(30)
	check(town_pieces() == 0, "undone in the city: nothing left behind")
	key(KEY_Z, true, true)
	await frames(30)
	check(town_pieces() == parts, "and done again")
	check(SaveService.save_slot(&"p") == OK and SaveService.load_slot(&"p") == OK, "saved and loaded")
	await frames(90)
	lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
	check(home().blueprint.blocks == kept, "the same after loading")
	check(town_pieces() == parts, "and drawn the same")
	await far_look(home().transform.origin + Vector3(0, 1.5, 0), front + 0.45, 14.0, 5.0)
	await shot("p8_reloaded")
	open(lot.id)
	await frames(60)
	touches("opened again", mine, off)
	await leave()
	lane.registry.remove(home_id)
	check(town_pieces() == 0, "bulldozed: nothing left behind")
	print("RESULT personal faults %d" % faults)
