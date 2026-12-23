extends "lines.gd"
## BM3.3 gate repair: a refused twin's warning goes with the next good edit, selection or undo.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(18, 28))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await _open(null, lots()[0].id)
	session.select_mass(int(session.plan.masses[0]["id"]))
	await frames(5)
	hud.show_tab(&"shape")
	await frames(10)
	for way: String in ["edit", "selection", "undo"]:
		await press(hud._shape.twin)
		if not hud._shape.twin.button_pressed:
			await press(hud._shape.twin)
		# A part alone on the middle line: its twin would land where it stands.
		await press(hud._shape.mirror_x)
		report("refused twin before " + way)
		check(hud._message.visible and said().contains("already built"), "refused: " + said())
		if way == "edit":
			await shot("refused_%d" % percent)
			await press(hud._shape.width.up)
		elif way == "selection":
			session.select_mass(0)
			await frames(3)
		else:
			await press(hud._undo)
		await frames(5)
		report("after " + way)
		check(not hud._message.visible, "gone after " + way)
		if way == "edit":
			await shot("cleared_%d" % percent)
		session.select_mass(int(session.plan.masses[0]["id"]))
		await frames(5)
