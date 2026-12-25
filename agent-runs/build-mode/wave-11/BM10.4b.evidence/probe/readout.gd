extends "repairs.gd"
## The drag readout against the status panel, for every handle and a move.


func run() -> void:
	percent = int(arg(1, "100"))
	await start_sandbox(false)
	await add_community(Rect2(-120, 40, 240, 140), Vector2(26, 32))
	for settings in get_tree().root.find_children("*", "GameSettings", true, false):
		settings.set_ui_scale(percent)
	await frames(20)
	lot = lots()[2]
	house = build_on(lot, design("Cottage", [[Rect2(0, 0, 9, 7), 0, 2, {}]]))
	await open()
	session.select_mass(1)
	builder.frame_building()
	await frames(20)
	var room := get_tree().root.get_visible_rect().size
	var starts := {}
	for dir in 5:
		starts["handle %d" % dir] = handle_at(builder, dir)
	starts["move"] = builder.camera.unproject_position(builder._world(Vector3(4.5, 1.5, 0))) / builder._stretch()
	for name: String in starts:
		var from: Vector2 = starts[name]
		if from.x < 0:
			continue
		var worst := 0.0
		var note := ""
		move_to(from)
		await frames(2)
		button(from, MOUSE_BUTTON_LEFT, true)
		var last := from
		for fy: float in [0.6, 0.72, 0.8, 0.86, 0.9, 0.95]:
			for fx: float in [0.2, 0.35, 0.5, 0.65]:
				var to := room * Vector2(fx, fy)
				move_to(to, MOUSE_BUTTON_MASK_LEFT, to - last)
				last = to
				await frames(5)
				var readout: Control = hud._readout
				if not readout.visible:
					continue
				var over := 0.0
				for panel: Control in [hud._status_panel]:
					over = maxf(over, readout.get_global_rect().intersection(panel.get_global_rect()).get_area())
				if over > worst:
					worst = over
					note = "at %s readout %s status %s" % [to, readout.get_global_rect(), hud._status_panel.get_global_rect()]
					await shot("5_over_%s_%d" % [name.replace(" ", ""), percent])
		check(worst <= 1.0, "5: %s: readout off the status panel (worst %.0f) %s" % [name, worst, note])
		key(KEY_ESCAPE)
		button(last, MOUSE_BUTTON_LEFT, false)
		await frames(10)
		builder.frame_building()
		await frames(10)
	# A line that arrives while the button is held and the pointer rests: the panel
	# grows up under the readout.
	for name: String in ["move", "handle 1"]:
		session.select_mass(1)
		builder.frame_building()
		await frames(20)
		var from: Vector2 = handle_at(builder, 1) if name == "handle 1" else builder.camera.unproject_position(builder._world(Vector3(4.5, 1.5, 0))) / builder._stretch()
		move_to(from)
		await frames(2)
		button(from, MOUSE_BUTTON_LEFT, true)
		var last := from
		var readout: Control = hud._readout
		for fy: float in [0.7, 0.78, 0.84]:
			var to := room * Vector2(0.4, fy)
			move_to(to, MOUSE_BUTTON_MASK_LEFT, to - last)
			last = to
			await frames(5)
		hud._on_message("A longer notice that arrives while the pointer rests and needs a second line of the status panel to be read to its end.")
		await frames(10)
		var over := readout.get_global_rect().intersection(hud._status_panel.get_global_rect()).get_area() if readout.visible else 0.0
		check(readout.visible, "5: %s: the drag is held and measured" % name)
		check(over <= 1.0, "5: %s: a late line does not slide under the readout (%.0f) readout %s status %s" % [name, over, readout.get_global_rect(), hud._status_panel.get_global_rect()])
		await shot("5_late_%s_%d" % [name.replace(" ", ""), percent])
		key(KEY_ESCAPE)
		button(last, MOUSE_BUTTON_LEFT, false)
		await frames(250)
		builder.frame_building()
		await frames(10)
