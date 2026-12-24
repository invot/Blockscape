extends "gate_base.gd"
## Gate item 1: previews leave clock, schedules, funds and the save alone, paused and running;
## every way out puts light, camera, play state and input back; nothing piles up.

var folder_file := "user://not_a_folder"


func run() -> void:
	await furnish()
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	var c := lot.get_centroid()
	camera.set_view(Vector3(c.x, 0, c.y), 20.0, 40.0, 45.0)
	await frames(60)
	await path_line(PackedVector2Array([c + Vector2(-8, 14), c + Vector2(8, 14)]))
	FileAccess.open(folder_file, FileAccess.WRITE).store_string("x")
	check(SaveService.save_slot(&"gate") == OK, "saved")

	# Paused: ten rounds of every look.
	await frames(30)
	var before := saved()
	var was := facts()
	for i in 10:
		await key(KEY_F9)
		for id in ["morning", "midday", "golden", "evening", "night"]:
			await tap("Look_%s" % id)
			await frames(3)
		await key(KEY_ESCAPE)
	await frames(20)
	check(differs(before, saved()).is_empty(), "paused: the save is the same after 50 looks %s (of %d parts)" % [differs(before, saved()), before.size()])
	check(facts() == was, "paused: clock, money, mode %s" % [facts()])

	await _ways_out(false)
	await _running()
	await _pile()
	print("RESULT isolation faults %d" % faults)


func _open_deep(in_builder: bool) -> void:
	await key(KEY_F9)
	check(view_panel.is_open(), "open")
	await tap("Look_night")
	await tap("FrameAll")
	var slider: Control = view_panel.find_child("Depth", true, false)
	await click(slider.get_global_rect().position + Vector2(slider.size.x * 0.7, slider.size.y * 0.5))
	await frames(10)
	check(stage.get_look() == &"night" and stage.get_depth_of_field() > 0.3, "night and blurred")


func _back(what: String, lights: Dictionary, eye: Dictionary, layers: Array, was: Array, host: Node) -> void:
	await frames(30)
	check(not view_panel.is_open() and not stage.is_viewing() and stage.is_chrome_visible(), "%s: the view is over" % what)
	check(stage.is_live() and stage.get_depth_of_field() == 0.0, "%s: live light, sharp" % what)
	var now := light()
	var off := lights.keys().filter(func(k: String) -> bool: return now.has(k) and str(now[k]) != str(lights[k]))
	check(off.is_empty(), "%s: light and lens as before %s" % [what, off])
	if not eye.is_empty():
		check(same_view(host.call(&"view_state"), eye), "%s: camera %s" % [what, "" if same_view(host.call(&"view_state"), eye) else "%s for %s" % [host.call(&"view_state"), eye]])
	if not layers.is_empty():
		var now_layers := hud_layers()
		check(now_layers == layers, "%s: panels as before %s" % [what, now_layers.filter(func(l: String) -> bool: return not layers.has(l))])
	check(facts() == was, "%s: clock, money, play state, mode %s%s" % [what, facts(), "" if facts() == was else " for %s" % [was]])


func _ways_out(_running: bool) -> void:
	for where in ["district", "builder"]:
		if where == "builder":
			open(lot.id)
			await frames(90)
		var host: Node = main if where == "district" else builder
		var eye: Dictionary = host.call(&"view_state")
		var lights := light()
		var layers := hud_layers()
		var was := facts()
		for way in ["Esc", "F9", "button", "Esc hidden", "failed picture", "focus lost", "mode", "minimised", "load"]:
			if way == "load" and where == "builder":
				continue
			await _open_deep(where == "builder")
			match way:
				"Esc":
					await key(KEY_ESCAPE)
				"F9":
					await key(KEY_F9)
				"button":
					await tap("BackToLive")
				"Esc hidden":
					await key(KEY_H)
					check(view_panel.is_interface_hidden(), "hidden")
					await key(KEY_ESCAPE)
					await key(KEY_ESCAPE)
				"failed picture":
					view_panel.picture_folder = folder_file
					await tap("TakePicture")
					await frames(20)
					print("INFO said ", view_panel.get_message())
					check(view_panel.is_open() and view_panel.visible and stage.get_look() == &"night", "failed picture: the view goes on")
					view_panel.picture_folder = ""
					await key(KEY_ESCAPE)
				"focus lost":
					# A held right drag when the window loses focus, as Alt+Tab does.
					button(Vector2(800, 300), MOUSE_BUTTON_RIGHT, true)
					move_to(Vector2(840, 300), MOUSE_BUTTON_MASK_RIGHT, Vector2(40, 0))
					await frames(4)
					get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
					get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
					await frames(10)
					get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
					get_tree().root.propagate_notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
					await frames(4)
					var still: Dictionary = host.call(&"view_state")
					move_to(Vector2(900, 420), 0, Vector2(60, 120))
					await frames(20)
					print("INFO focus lost: open %s, camera follows the free mouse %s" % [view_panel.is_open(), not same_view(host.call(&"view_state"), still)])
					button(Vector2(900, 420), MOUSE_BUTTON_RIGHT, false)
					if view_panel.is_open():
						await key(KEY_ESCAPE)
				"mode":
					var mode := GameState.mode
					GameState.set_mode(GameState.Mode.LANDSCAPE)
					await frames(20)
					print("INFO after a mode change: open %s look %s" % [view_panel.is_open(), stage.get_look()])
					if view_panel.is_open():
						await key(KEY_ESCAPE)
					GameState.set_mode(mode)
					await frames(20)
				"minimised":
					var had := pictures().size()
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
					await frames(20)
					var drawn_now := DisplayServer.window_can_draw()
					await key(KEY_F12)
					await frames(30)
					var said := view_panel.get_message()
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
					await frames(40)
					print("INFO minimised: can draw %s, pictures +%d, said '%s'" % [drawn_now, pictures().size() - had, said])
					check(drawn_now or pictures().size() == had, "no picture of a minimised window")
					if view_panel.is_open():
						await key(KEY_ESCAPE)
				"load":
					check(SaveService.load_slot(&"gate") == OK, "loaded under the view")
					await frames(60)
					lane = main.get_node("%World").find_children("*", "BuildingRoot", true, false)[0]
					parcels = ServiceLocator.get_service(&"parcels")
			await _back("%s, %s" % [where, way], lights, eye if way != "load" else {}, layers if way != "load" else [], was, host)
	# The builder closes, and opens, under an open view.
	await leave()
	check(stage.get_host() == main, "the district drives again")
	var lights := light()
	var was := facts()
	open(lot.id)
	await frames(60)
	await _open_deep(true)
	session.request_action(&"close")
	await _back("builder closed under the view", lights, {}, [], was, main)
	check(stage.get_host() == main, "the district drives again")
	await _open_deep(false)
	open(lot.id)
	await frames(60)
	check(not view_panel.is_open() and stage.is_live() and stage.get_host() == builder, "builder opened under the view: over, %s" % stage.get_look())
	await leave()
	await _back("and closed", lights, {}, [], was, main)
	key(KEY_1)
	await frames(10)
	check(not view_panel.is_open(), "keys belong to the game again")


## The same number of clock steps from the same save, with and without previews.
func _running() -> void:
	var ends := []
	for round in 3:
		check(SaveService.load_slot(&"gate") == OK, "loaded, round %d" % round)
		await frames(60)
		GameClock.set_speed(3)
		GameClock.set_process(false)
		seed(5)
		for i in 400:
			GameClock.advance(0.05)
			if round == 2 and i % 40 == 5:
				await key(KEY_F9)
				await tap("Look_%s" % ["golden", "night"][(i / 40) % 2])
				await key(KEY_F12)
			elif round == 2 and i % 40 == 25:
				await key(KEY_ESCAPE)
			await frames(1)
		await frames(20)
		ends.append([facts(), saved()])
		GameClock.set_process(true)
		check(GameClock.speed_index == 3, "round %d: still running at the same speed" % round)
		GameClock.set_speed(0)
	print("INFO running: ", ends[0][0])
	print("INFO two rounds without previews differ in ", differs(ends[0][1], ends[1][1]))
	check(ends[1][0] == ends[2][0], "running: ticks, money and people equal with previews: %s, without: %s" % [ends[2][0], ends[1][0]])
	var alone := differs(ends[0][1], ends[1][1]) # ids of residents are numbered on: see isolation2.gd
	check(differs(ends[1][1], ends[2][1]).all(func(k: String) -> bool: return alone.has(k)), "running: the save differs in nothing that does not differ without: %s" % [differs(ends[1][1], ends[2][1])])
	# With the real clock: time does not stop or jump under a preview.
	GameClock.set_speed(1)
	var rates := []
	for looking in [false, true]:
		if looking:
			await key(KEY_F9)
			await tap("Look_night")
		var from := GameClock._sim_ticks
		var clock := Time.get_ticks_msec()
		while Time.get_ticks_msec() - clock < 4000:
			await frames(1)
		rates.append((GameClock._sim_ticks - from) * 1000.0 / (Time.get_ticks_msec() - clock))
	await key(KEY_ESCAPE)
	check(absf(rates[0] - rates[1]) < 1.0, "steps a second without %.2f, with a view %.2f" % rates)
	check(GameClock.speed_index == 1, "still running")
	GameClock.set_speed(0)


func _count() -> Array:
	var wires := 0
	for name in ["look_changed", "view_ended", "feedback_posted"]:
		wires += stage.get_signal_connection_list(name).size()
	return [Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), wires, hooks.get_child_count(), stage._hosts.size(), Performance.get_monitor(Performance.OBJECT_COUNT)]


func _pile() -> void:
	var rows := []
	for round in 4:
		for i in 8:
			await key(KEY_F9)
			await tap("Look_night")
			await key(KEY_H)
			await key(KEY_F12)
			await frames(6)
			await key(KEY_ESCAPE)
			await key(KEY_ESCAPE)
			open(lot.id)
			await frames(20)
			await key(KEY_F9)
			await tap("Look_golden")
			session.request_action(&"close")
			await frames(20)
		await frames(120)
		rows.append(_count())
	print("INFO nodes, orphans, connections, players, hosts, objects: ", rows)
	check(rows[1].slice(0, 5) == rows[3].slice(0, 5), "nothing piles up over 16 rounds")
