extends "feedback.gd"
## What feedback.gd could not settle: "Show" for a link (below the fold of the card), the volume
## sliders by the mouse and silence on the effects bus, and how much of a redrawn picture differs
## by itself.


func run() -> void:
	await furnish()
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	await _show_link()
	await _redrawn()
	await _sliders()
	print("RESULT feedback2 faults %d" % faults)


func _show_link() -> void:
	var house := home()
	var out := lot.frontage_dir.normalized()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	GameState.set_mode(GameState.Mode.BUILD)
	(main.get_node("%RTSCamera3D") as RTSCamera3D).set_view(Vector3(middle.x, 0, middle.y), 0.0 if out.y < 0 else 180.0, 45.0, 24.0)
	await frames(60)
	await path_line(PackedVector2Array([middle - out * (face + 7.0), middle - out * (face + 0.05)]))
	await frames(40)
	open(lot.id)
	await frames(90)
	await click(at_plan(Vector3(7.5, 1.6, -0.02)))
	await frames(20)
	await press_text("Exterior")
	await frames(20)
	var show: Button = null
	for i in 12:
		for b: Button in hud.find_children("show", "Button", true, false):
			var scroll := b.get_parent()
			while scroll != null and not scroll is ScrollContainer:
				scroll = scroll.get_parent()
			if b.is_visible_in_tree() and (scroll == null or (scroll as Control).get_global_rect().encloses(b.get_global_rect())):
				show = b
		if show != null:
			break
		var pane: ScrollContainer = null
		for s: ScrollContainer in hud.find_children("*", "ScrollContainer", true, false):
			if s.is_visible_in_tree() and s.get_global_rect().position.x > 1200:
				pane = s
		if pane != null:
			var at := pane.get_global_rect().get_center()
			move_to(at)
			button(at, MOUSE_BUTTON_WHEEL_DOWN, true)
			button(at, MOUSE_BUTTON_WHEEL_DOWN, false)
		await frames(8)
	await shot("gate_links")
	var panel: Node = hud._openings
	print("INFO can_show %s, places %s, buttons %s" % [panel.list.can_show, session.link_rows().map(func(r: Dictionary) -> Variant: return panel.Text.focus_of(r)),
		panel.list.find_children("*", "BaseButton", true, false).map(func(b: BaseButton) -> String: return str(b.get("text")))])
	check(show != null, "Show is there, by the wheel")
	if show == null:
		# Is it only the list that was made before the builder drove the view?
		panel.list._signature = ""
		session.changed.emit()
		await frames(20)
		print("INFO after the list is made anew: ", panel.list.find_children("*", "BaseButton", true, false).map(func(b: BaseButton) -> String: return str(b.get("text"))))
		for b: Button in hud.find_children("show", "Button", true, false):
			if b.is_visible_in_tree():
				show = b
		if show != null:
			var pane: Node = show.get_parent()
			while pane != null and not pane is ScrollContainer:
				pane = pane.get_parent()
			if pane != null:
				(pane as ScrollContainer).ensure_control_visible(show)
			await frames(10)
	if show == null:
		return
	await view(0.6, 0.4, 40.0, Vector3(9.0, 2, 0))
	var plan := str(session.plan.to_dict())
	var was: Dictionary = builder.view_state()
	await click(show.get_global_rect().get_center())
	await frames(40)
	var now: Dictionary = builder.view_state()
	print("INFO Show: from %s to %s" % [was, now])
	check(not same_view(was, now) and float(now["distance"]) <= 14.01, "Show turns the builder's camera")
	check(str(session.plan.to_dict()) == plan, "and changes nothing")
	await shot("gate_link_shown")


func _redrawn() -> void:
	await view(0.5, 0.35, 24.0, Vector3(4.5, 3.0, 2))
	session.request_action(&"select_mass", {"value": 1})
	for round in 4:
		if round % 2 == 1:
			for i in 12:
				await key(KEY_Z, true, i % 2 == 1)
			await frames(60)
			session.set_mass(1, {"floors": 3 if int(session.plan.masses[0]["floors"]) == 2 else 2})
			await frames(60)
		await drawn(2)
		var one := get_tree().root.get_texture().get_image()
		if round > 0:
			builder._motion.finish()
			builder._queue_rebuild()
		await drawn(6)
		var two := get_tree().root.get_texture().get_image()
		var differ := 0
		for y in range(220, 700, 4):
			for x in range(480, 1120, 4):
				differ += int(absf(one.get_pixel(x, y).get_luminance() - two.get_pixel(x, y).get_luminance()) > 0.08)
		print("INFO %s: %d of 19200 points differ after six frames" % [["nothing done", "after undo and redo, redrawn", "redrawn only", "after undo and redo, redrawn"][round], differ])
	await leave()


func _sliders() -> void:
	for player: AudioStreamPlayer in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		if player.playing and not hooks.is_ancestor_of(player):
			print("INFO also playing: %s on %s" % [player.name, player.bus])
			player.stop()
	GameState.set_mode(GameState.Mode.SETTINGS)
	await frames(30)
	for label in ["Sound", "Volume levels"]:
		for b: BaseButton in get_tree().root.find_children("*", "BaseButton", true, false):
			if b.is_visible_in_tree() and (label in str(b.get("text")) or not b.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == label).is_empty()):
				await click(b.get_global_rect().get_center())
				await frames(30)
				break
	await shot("gate_sound_settings")
	var sliders := _sliders_now()
	check(sliders.size() >= 2, "two sliders: %d" % sliders.size())
	if sliders.size() < 2:
		return
	var settings: GameSettings = get_tree().root.find_children("*", "GameSettings", true, false)[0]
	for pair in [[1, 0.25], [1, 0.0], [1, 0.8], [0, 0.0], [0, 0.8]]:
		sliders = _sliders_now()
		var r: Rect2 = sliders[pair[0]].get_global_rect()
		await click(r.position + Vector2(clampf(r.size.x * pair[1], 1, r.size.x - 1), r.size.y * 0.5))
		await frames(20)
		for i in 3:
			if pair[1] == 0.0 and sliders[pair[0]].value > 0.0:
				await key(KEY_LEFT)
		print("INFO the slider says %.2f, before Done the setting is %.2f" % [sliders[pair[0]].value, [settings.get_master_volume(), settings.get_sfx_volume()][pair[0]]])
		await press_button("Done")
		await frames(30)
		await bus(&"Master", 400)
		stage.post(BuildFeedback.event(&"add", &"accepted", &"stone", Vector3.ZERO, 1.0))
		var master := await bus(&"Master")
		var value: float = [settings.get_master_volume(), settings.get_sfx_volume()][pair[0]]
		print("INFO %s asked %.2f is %.2f: Master peak %.1f dB" % [["master", "sfx"][pair[0]], pair[1], value, master])
		check((master < -100.0) == (pair[1] == 0.0) and absf(value - pair[1]) < 0.11, "%s by the slider at %.2f: %s" % [["master", "sfx"][pair[0]], pair[1], "silent" if pair[1] == 0.0 else "heard"])
		for b: BaseButton in get_tree().root.find_children("*", "BaseButton", true, false):
			if b.is_visible_in_tree() and ("Volume levels" in str(b.get("text")) or not b.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == "Volume levels").is_empty()):
				await click(b.get_global_rect().get_center())
				await frames(30)
				break


func _sliders_now() -> Array:
	return get_tree().root.find_children("*", "HSlider", true, false).filter(func(s: HSlider) -> bool: return s.is_visible_in_tree())
