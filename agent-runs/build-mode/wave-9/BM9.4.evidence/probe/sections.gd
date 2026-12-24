extends "res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/round.gd"
## Mirrored, copied and cut sections with the player's own items on them, and moving the house.
## sections.gd <UI scale>


func rows_said() -> Array:
	return session.plan.details().filter(func(e: Dictionary) -> bool: return e["state"] != "auto").map(func(e: Dictionary) -> String:
		var box: AABB = e.get("box", AABB())
		return "%s %s %s %s at %.1f %.1f" % [e["id"], e["item"], e["state"], e["status"], box.get_center().x, box.get_center().z])


func sound(when: String, expected: int) -> void:
	var off := inside()
	check(off.is_empty(), "%s: nothing inside anything %s" % [when, off])
	var lost := session.plan.details().filter(func(e: Dictionary) -> bool: return e["state"] in ["placed", "detached", "locked", "custom"] and e["status"] not in ["ok", "moved"])
	check(lost.is_empty(), "%s: nothing lost %s" % [when, lost.map(func(e: Dictionary) -> String: return "%s %s" % [e["item"], e.get("reason")])])
	print("INFO %s: %d own, expected %d | %s" % [when, rows_said().size(), expected, rows_said()])
	check(rows_said().size() == expected, "%s: %d own" % [when, expected])
	# No item in a wall.
	for e in session.plan.details():
		for box: AABB in e.get("boxes", []):
			var c := box.get_center()
			for m in session.plan.masses:
				var body := Rect2(m["x"], m["z"], m["w"], m["d"]).grow(-0.3)
				if body.has_point(Vector2(c.x, c.z)) and box.position.y < session.plan.level_base(int(m.get("base", 0)) + int(m["floors"])) and not _cut_there(c):
					check(false, "%s: %s %s is inside a part" % [when, e["id"], e["item"]])


func _cut_there(c: Vector3) -> bool:
	for m in session.plan.masses:
		for cut: Dictionary in m.get("cuts", []):
			if Rect2(cut["x"], cut["z"], cut["w"], cut["d"]).grow(0.3).has_point(Vector2(c.x - float(m["x"]), c.z - float(m["z"]))) or Rect2(cut["x"], cut["z"], cut["w"], cut["d"]).grow(0.3).has_point(Vector2(c.x, c.z)):
				return true
	return false


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(44, 40))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	EconomyManager.set_balance_cents(50_000_000)
	var lot := lots()[2]
	home_id = build_on(lot, styled([[Rect2(0, 0, 8, 7), 0, 2, {}], [Rect2(8, 2, 5, 5), 0, 1, {}]], &"cottage")).id
	open(lot.id)
	await frames(90)
	session.request_action(&"set_detail_rules", {"on": true})
	session.request_action(&"set_detail_rules", {"key": "density", "value": 1.0})
	await view(0.45, 0.4, 24.0, Vector3(6, 1.8, 0))
	# On the small part: a chair in front, a locked window box.
	session.request_action(&"set_detail_tool", {"item": "chair_bistro"})
	await click(at_plan(Vector3(12.0, 0.05, 1.0)))
	key(KEY_ESCAPE)
	await frames(10)
	var chair: Array = session.plan.detail_rows.duplicate(true)
	check(chair.size() == 1, "a chair by a click: %s" % [chair])
	for e in session.plan.details():
		if e["id"] is String and e["parts"].size() > 0 and int(e["slot"].get("face", -1)) == 0 and int(e["slot"].get("sid", 0)) == int(session.plan.masses[1]["id"]):
			session.select_detail(e["id"])
			await frames(8)
			await press(hud._detail_card.buttons["lock"], "Lock")
			break
	sound("before", 2)
	await shot("x0_before_%d" % percent)

	var small: Array[int] = [int(session.plan.masses[1]["id"])]
	var pick := func() -> void:
		session.select_detail(0)
		session.select_mass(small[0])
		await frames(10)
		if hud._decor_card.visible:
			await press(hud._decor_button, "Decor away")
		await press(hud._tabs[&"shape"][0], "Shape")
	var start := session.plan.to_dict()
	await pick.call()
	await press(hud._shape.mirror_x, "Mirror left to right")
	await frames(20)
	sound("mirrored", 2)
	await shot("x1_mirrored_%d" % percent)
	key(KEY_Z, true)
	await frames(20)
	check(session.plan.to_dict() == start, "mirror undone by one Ctrl+Z")

	await pick.call()
	await press(hud._shape.copy_buttons[1], "Copy to one side")
	await frames(20)
	if session.plan.masses.size() == 2:
		await press(hud._shape.copy_buttons[0], "Copy to the other side")
	check(session.plan.masses.size() == 3, "a copied part")
	sound("copied", 4)
	await shot("x2_copied_%d" % percent)
	key(KEY_Z, true)
	await frames(20)
	check(session.plan.to_dict() == start, "copy undone")

	# A recess in the front of the big part, by dragging along its wall.
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(5)
	for b: Button in hud.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == "Cut out":
			await press(b, "Cut out")
			break
	await drag(at_plan(Vector3(5.0, 1.2, 0)), at_plan(Vector3(7.5, 1.2, 0)))
	var cuts := 0
	for m in session.plan.masses:
		cuts += (m.get("cuts", []) as Array).size()
	check(cuts == 1, "a recess cut: %d" % cuts)
	key(KEY_ESCAPE)
	await frames(10)
	sound("cut", 2)
	for e in session.plan.details():
		if e["item"] == "window_box" and e["parts"].size() > 0 and int(e["slot"].get("face", -1)) == 0 and (e["box"] as AABB).position.y < 2.5:
			print("INFO box %s %s colours %s" % [e["id"], e["box"], e["colours"]])
	await view(0.45, 0.35, 19.0, Vector3(6, 1.8, 0))
	await shot("x3_cut_%d" % percent)

	await press(hud._primary, "Apply")
	await frames(60)
	await leave()
	check(town_pieces() > 0, "the city shows them")

	# Moving the house: the ghost, and the house where it lands.
	for node in get_tree().root.find_children("*", "HUDRoot", true, false):
		node.visible = true
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var o := home().transform.origin
	await far_look(o + Vector3(0, 1.0, 0), lot.frontage_dir.angle() + 0.6, 26.0, 12.0)
	var asked: bool = lane.relocate(home()) if lane.has_method("relocate") else false
	print("INFO relocate started ", asked)
	var to := camera.unproject_position(o + Vector3(lot.frontage_dir.x, 0, lot.frontage_dir.y) * 2.0)
	move_to(to)
	await frames(40)
	await shot("x4_ghost_%d" % percent)
	print("INFO pieces drawn while the ghost is out %d" % town_pieces())
	await click(to)
	await frames(60)
	print("INFO moved by %.1f m" % (home().transform.origin - o).length())
	await shot("x5_moved_%d" % percent)
	print("RESULT sections %d faults %d" % [percent, faults])
