extends "gate_base.gd"
## What isolation.gd left open: whether a running district's save differs because of previews;
## which of the actions leaves an object behind; a held drag when the window loses focus, with
## and without a view.


func _sections() -> Dictionary:
	return SaveService.collect_save().sections.duplicate(true)


func _where(a: Variant, b: Variant, at := "") -> Array:
	if a is Dictionary and b is Dictionary:
		var out := []
		for k: Variant in a:
			out.append_array(_where(a[k], b.get(k), at + "/" + str(k)))
		return out
	if a is Array and b is Array and a.size() == b.size():
		var out := []
		for i in a.size():
			out.append_array(_where(a[i], b[i], at + "/" + str(i)))
		return out
	return [] if var_to_str(a) == var_to_str(b) else ["%s: %s | %s" % [at, str(a).left(60), str(b).left(60)]]


func run() -> void:
	await furnish()
	check(SaveService.save_slot(&"gate") == OK, "saved")
	var ends := []
	for round in 6:
		SaveService.load_slot(&"gate")
		await frames(60)
		GameClock.set_speed(3)
		GameClock.set_process(false)
		for i in 400:
			GameClock.advance(0.05)
			if round in [2, 4] and i % 40 == 5:
				await key(KEY_F9)
				await tap("Look_%s" % ["golden", "night"][(i / 40) % 2])
				await key(KEY_F12)
			elif round in [2, 4] and i % 40 == 25:
				await key(KEY_ESCAPE)
			elif i % 40 in [5, 25]:
				await frames(20)
			await frames(1)
		await frames(20)
		ends.append([facts(), _sections()])
		GameClock.set_process(true)
		GameClock.set_speed(0)
	print("INFO rounds 2 and 4 have previews; facts ", ends.map(func(e: Array) -> Array: return e[0]))
	for pair in [[0, 1], [1, 3], [3, 5], [1, 2], [3, 4], [2, 4]]:
		var rows := _where(ends[pair[0]][1], ends[pair[1]][1])
		print("INFO rounds %s: %d values differ %s" % [pair, rows.size(), rows.slice(0, 5)])

	for what in ["view", "look", "picture", "builder", "builder and view"]:
		var from := Performance.get_monitor(Performance.OBJECT_COUNT)
		for i in 12:
			if "builder" in what:
				open(lot.id)
				await frames(20)
			if what != "builder":
				await key(KEY_F9)
			if what == "look":
				await tap("Look_night")
			if what == "picture":
				await key(KEY_F12)
				await frames(6)
			if what != "builder":
				await key(KEY_ESCAPE)
			if "builder" in what:
				session.request_action(&"close")
				await frames(20)
		await frames(120)
		print("INFO 12 x %s: objects %+d" % [what, Performance.get_monitor(Performance.OBJECT_COUNT) - from])

	for looking in [false, true]:
		if looking:
			await key(KEY_F9)
		button(Vector2(800, 300), MOUSE_BUTTON_RIGHT, true)
		for i in 5:
			move_to(Vector2(800 + i * 10, 300), MOUSE_BUTTON_MASK_RIGHT, Vector2(10, 0))
			await frames(2)
		get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		await frames(40)
		var still: Dictionary = main.call(&"view_state")
		for i in 5:
			move_to(Vector2(900 + i * 10, 420), 0, Vector2(10, 0))
			await frames(2)
		await frames(30)
		print("INFO focus lost in a right drag, view %s: camera still follows %s" % [looking, not same_view(main.call(&"view_state"), still)])
		button(Vector2(900, 420), MOUSE_BUTTON_RIGHT, false)
		await frames(10)
		if looking:
			await key(KEY_ESCAPE)
	print("RESULT isolation2 faults %d" % faults)
