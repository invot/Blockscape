extends "scenario.gd"
## BM3.3 repair: one copy of each refusal, a visible cross, no tick over a refusal.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await _open(null, lots()[0].id)
	await press(hud._placing.add)
	await frames(30)
	report("garage added")
	print("INFO state %s %s %s" % [session.site_status, hud._site.get_meta("kind", &""), (hud._site.get_node("Text") as Label).text])
	check(structures().size() == 2 and hud._site.visible, "a garage, and the lot is ticked")
	session.select_structure(int(structures()[0]["key"]))
	await press(hud._tool_buttons[&"box"])
	await press(hud._placing.accessory)
	builder.frame_building()
	await frames(20)
	var a := BlockMass.area(session.plan.masses[0])
	var from := scr(a.position.x + 1.0, 0.0, a.position.y + 1.0)
	var to := scr(a.position.x + 4.0, 0.0, a.position.y + 4.0)
	await hold(from, to)
	report("dragging over the house")
	check(hud._blocked.visible and not hud._message.visible and not hud._site.visible, "beside the pointer only")
	await shot("lines_drag_%d" % percent)
	await release(to)
	report("dropped")
	check(hud._message.visible and not hud._site.visible and not hud._blocked.visible, "in the bar only, no tick")
	await shot("lines_drop_%d" % percent)
	# Push the garage off the lot: its button gets the cross.
	session.request_action(&"set_tool", {"value": &"select"})
	session.select_structure(int(structures()[1]["key"]))
	await frames(5)
	session.request_action(&"move_by", {"x": 40.0, "z": 0.0})
	await frames(30)
	session.select_structure(int(structures()[0]["key"]))
	hud._process(10.0)
	await frames(30)
	report("garage off the lot")
	var button: Button = hud._placing.structure_buttons.values()[1]
	check(button.icon != null, "the garage button carries a cross")
	await shot("lines_cross_%d" % percent)


func report(what: String) -> void:
	var shown: Array[String] = []
	for row: HBoxContainer in [hud._site, hud._reason, hud._placing.reason, hud._message]:
		if row.is_visible_in_tree():
			shown.append((row.get_node("Text") as Label).text)
	print("INFO %s: cursor '%s' bar %s" % [what,
		(hud._blocked_line.get_node("Text") as Label).text if hud._blocked.visible else "", shown])
