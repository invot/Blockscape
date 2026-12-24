extends "gate_base.gd"
## Gate items 2 and 3: one accepted event, one sound; nothing late after cancel, undo, redo and
## fast alternation; volume, mute, reduced motion; the plant brush with the mouse; a load; "Show".

const UI_SOUNDS := ["ui_click.wav", "ui_hover.wav", "ui_confirm.wav", "ui_cancel.wav"]
var plants: LandscapePlants


func built() -> Array:
	return sounds().filter(func(f: String) -> bool: return not f in UI_SOUNDS)


## One thing done: what was told, what sounded, and that nothing follows within a second.
func book(what: String, wanted: int, phase: StringName = &"accepted") -> void:
	await frames(12)
	var many := built().filter(func(f: String) -> bool: return not f.begins_with("snap"))
	var marks := events.filter(func(e: Dictionary) -> bool: return e["phase"] == phase).size()
	print("INFO %s: told %s | sounds %s" % [what, _short(told()), _short(sounds())])
	check(marks == 1 if phase != &"" else true, "%s: told once as %s (%d)" % [what, phase, marks])
	check(many.size() == wanted, "%s: %d building sounds %s" % [what, many.size(), many])
	var count := started.size()
	await frames(75)
	check(started.size() == count, "%s: nothing late %s" % [what, started.slice(count)])
	if is_instance_valid(builder) and builder.is_open():
		check(not builder._motion.is_moving() and builder._motion.shown() == 0, "%s: no copy left" % what)
	started.clear()
	events.clear()


func _short(list: Array) -> Dictionary:
	var out := {}
	for item: Variant in list:
		out[item] = out.get(item, 0) + 1
	return out


func top() -> Vector2:
	for handle: Dictionary in builder._handles:
		if handle["kind"] == &"top":
			return builder.camera.unproject_position(builder._world(handle["at"])) / builder._stretch() + builder.global_position
	return Vector2.INF


func bus(name: StringName, ms := 700) -> float:
	var clock := Time.get_ticks_msec()
	var peak := -200.0
	while Time.get_ticks_msec() - clock < ms:
		await frames(1)
		peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(AudioServer.get_bus_index(name), 0))
	return peak


func run() -> void:
	await furnish()
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	await _links()
	await _builder()
	await _district()
	await _volume()
	await _load()
	print("RESULT feedback faults %d" % faults)


func _builder() -> void:
	open(lot.id)
	await frames(90)
	await view(0.5, 0.35, 24.0, Vector3(4.5, 3.0, 2))
	session.request_action(&"select_mass", {"value": 1})
	if session.selected != 1:
		session.select_mass(1)
	await hush()
	await drag(top(), top() + Vector2(0, -90))
	check(int(session.selected_mass()["floors"]) > 2, "a storey more, by the handle")
	await book("storey dragged", 1)
	key(KEY_Z, true)
	await book("undone", 1, &"undone")
	key(KEY_Y, true)
	await book("redone", 1, &"redone")
	var plan := str(session.plan.to_dict())
	var at := top()
	move_to(at)
	await frames(4)
	button(at, MOUSE_BUTTON_LEFT, true)
	for i in 10:
		move_to(at + Vector2(0, 9 * (i + 1)), MOUSE_BUTTON_MASK_LEFT, Vector2(0, 9))
		await frames(2)
	key(KEY_ESCAPE)
	await frames(2)
	button(at + Vector2(0, 90), MOUSE_BUTTON_LEFT, false)
	await book("drag cancelled", 0, &"cancelled")
	check(str(session.plan.to_dict()) == plan, "cancel leaves the plan")
	session.request_action(&"choose", {"field": &"wall", "value": "bm_lap_sky", "scope": &"building"})
	await book("repainted", 1)
	session.select_mass(1)
	session.request_action(&"add_attachment", {"preset": &"porch_covered"})
	await book("porch", 1)
	key(KEY_DELETE)
	await book("porch removed", 1)
	# Undo and redo as fast as the keys go, also while the last motion runs.
	var steps := 24
	for i in steps:
		await key(KEY_Z, true, i % 2 == 1)
	print("INFO %d fast undo and redo: told %s | sounds %s" % [steps, _short(told()), _short(sounds())])
	check(events.size() == steps, "each step told once (%d)" % events.size())
	check(built().size() <= steps, "not more sounds than steps")
	await book("after the alternation", built().size(), &"")
	await drawn(2)
	var one := get_tree().root.get_texture().get_image()
	builder._motion.finish()
	builder._queue_rebuild()
	await drawn(6)
	var two := get_tree().root.get_texture().get_image()
	var differ := 0
	for y in range(220, 700, 4):
		for x in range(480, 1120, 4):
			differ += int(absf(one.get_pixel(x, y).get_luminance() - two.get_pixel(x, y).get_luminance()) > 0.08)
	check(differ < 10, "the house drawn afresh looks the same: %d of 19200 points differ" % differ)
	# Closed in the middle of a motion.
	key(KEY_Z, true)
	await frames(2)
	session.request_action(&"close")
	await frames(3)
	started.clear()
	await frames(60)
	check(built().is_empty() and not builder._motion.is_moving() and builder._motion.shown() == 0, "closed in a motion: nothing late, nothing left %s" % [built()])


func _district() -> void:
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	var c := lot.get_centroid()
	var out := lot.frontage_dir.normalized()
	var side := out.orthogonal()
	camera.set_view(Vector3(c.x, 0, c.y), 0.0 if out.y < 0 else 180.0, 50.0, 40.0)
	await hush()
	var back := c - out * 13.0
	await path_line(PackedVector2Array([back - side * 8, back + side * 8]))
	await book("path by the mouse", 1)
	key(KEY_Z, true)
	await book("path undone", 1, &"")
	key(KEY_Z, true, true)
	await book("path again", 1, &"")

	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	ToolService.set_option(&"mode", "Mixed planting")
	ToolService.set_option(&"radius", 3.0)
	await hush()
	var paint_before := TerrainService.get_canvas().cover.get_data()
	var bed := back - out * 4.0
	await stroke(PackedVector2Array([bed - side * 7, bed + side * 7]))
	var grew := false
	for i in 40:
		grew = grew or plants.is_growing()
		await frames(1)
	check(grew, "what the brush planted grows in")
	check(TerrainService.get_canvas().cover.get_data() != paint_before, "the brush planted with the mouse")
	await frames(60)
	check(not plants.is_growing(), "and is full grown")
	var strokes := events.filter(func(e: Dictionary) -> bool: return e["phase"] == &"stroke").size()
	print("INFO plant stroke: told %s | sounds %s" % [_short(told()), _short(sounds())])
	check(events.filter(func(e: Dictionary) -> bool: return e["phase"] == &"accepted").size() == 1, "the stroke is accepted once, after %d dabs" % strokes)
	check(built().size() <= strokes + 1, "no more sounds than dabs %s" % [built().size()])
	await shot("gate_bed")
	await hush()
	key(KEY_Z, true)
	await frames(3)
	check(not plants.is_growing(), "undo is at once")
	await book("planting undone", 1, &"")
	check(TerrainService.get_canvas().cover.get_data() == paint_before, "the paint is back")
	await stroke(PackedVector2Array([bed - side * 7, bed + side * 7]), false)
	key(KEY_ESCAPE)
	await frames(3)
	button(ground(bed), MOUSE_BUTTON_LEFT, false)
	await frames(10)
	var last := started.size()
	print("INFO brush cancelled: told %s | sounds %s" % [_short(told()), _short(sounds())])
	check(TerrainService.get_canvas().cover.get_data() == paint_before and not plants.is_growing(), "Esc takes the stroke back, nothing grows")
	await frames(80)
	check(started.size() == last, "nothing late after Esc %s" % [started.slice(last)])
	ToolService.deactivate()
	await frames(10)
	# Reduced motion, by the View panel's own switch.
	await key(KEY_F9)
	var calm: Control = view_panel.find_child("ReducedMotion", true, false)
	await click(calm.get_global_rect().get_center())
	await key(KEY_ESCAPE)
	check(stage.motion_seconds(1.0) == 0.0, "reduced motion is on")
	EventBus.action_requested.emit(&"tool:terrain_brush", null)
	await hush()
	await stroke(PackedVector2Array([bed - side * 7, bed + side * 7]))
	check(not plants.is_growing(), "reduced: planted at once")
	check(not events.is_empty() and not built().is_empty(), "reduced: still heard")
	ToolService.deactivate()
	open(lot.id)
	await frames(60)
	session.select_mass(1)
	session.set_mass(1, {"floors": 2 if int(session.plan.masses[0]["floors"]) != 2 else 3})
	await frames(2)
	check(not builder._motion.is_moving() and builder._motion.shown() == 0, "reduced: no motion in the builder")
	await leave()
	await key(KEY_F9)
	await click(calm.get_global_rect().get_center())
	await key(KEY_ESCAPE)
	check(stage.motion_seconds(1.0) > 0.0, "motion is on again")


func _volume() -> void:
	var beds := hooks.find_children("Ambience_*", "AudioStreamPlayer", true, false)
	print("INFO ambience ", beds.map(func(p: AudioStreamPlayer) -> String: return "%s playing %s bus %s %.0f dB" % [p.name, p.playing, p.bus, p.volume_db]))
	check(beds.size() == 3 and beds.all(func(p: AudioStreamPlayer) -> bool: return p.playing and p.bus == &"SFX"), "three beds play on the effects bus")
	GameState.set_mode(GameState.Mode.SETTINGS)
	await frames(30)
	for label in ["Audio", "Sound"]:
		for b: BaseButton in get_tree().root.find_children("*", "BaseButton", true, false):
			if b.is_visible_in_tree() and (str(b.get("text")) == label or not b.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == label).is_empty()):
				await click(b.get_global_rect().get_center())
				await frames(30)
				break
	await shot("gate_sound_settings")
	var sliders := get_tree().root.find_children("*", "HSlider", true, false).filter(func(s: HSlider) -> bool: return s.is_visible_in_tree())
	print("INFO sliders ", sliders.map(func(s: HSlider) -> String: return "%s %.2f" % [s.get_path().get_concatenated_names().right(70), s.value]))
	print("INFO loud: SFX %.1f, Master %.1f dB" % [await bus(&"SFX"), await bus(&"Master")])
	var settings: GameSettings = get_tree().root.find_children("*", "GameSettings", true, false)[0]
	for pair in [["sfx", 0.25], ["sfx", 0.0], ["sfx", 0.8], ["master", 0.0], ["master", 0.8]]:
		var was := str(GameSettings.state())
		var nth := 1 if pair[0] == "sfx" else 0
		if sliders.size() >= 2:
			var r: Rect2 = sliders[nth].get_global_rect()
			await click(r.position + Vector2(clampf(r.size.x * pair[1], 2, r.size.x - 2), r.size.y * 0.5))
			await frames(10)
		if str(GameSettings.state()) == was:
			settings.call("set_%s_volume" % pair[0], pair[1])
		await frames(6)
		stage.post(BuildFeedback.event(&"add", &"accepted", &"stone", Vector3.ZERO, 1.0))
		await frames(4)
		var master := await bus(&"Master")
		var value := settings.get_sfx_volume() if pair[0] == "sfx" else settings.get_master_volume()
		print("INFO %s asked %.2f is %.2f: Master peak %.1f dB, mute %s" % [pair[0], pair[1], value, master, AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX" if pair[0] == "sfx" else &"Master"))])
		if pair[1] == 0.0:
			check(master < -100.0, "%s at 0: silence, beds and cues" % pair[0])
		else:
			check(master > -80.0, "%s at %.2f: heard" % pair)
	GameState.set_mode(GameState.Mode.BUILD)
	await frames(20)
	await key(KEY_F9)
	await tap("Look_night")
	await frames(140)
	var birds: AudioStreamPlayer = hooks.find_child("Ambience_birds", true, false)
	check(birds.volume_db <= -59.0, "no birds at night (%.0f dB)" % birds.volume_db)
	await key(KEY_ESCAPE)
	await frames(140)
	check(birds.volume_db > -30.0, "birds again by day (%.0f dB)" % birds.volume_db)


func _load() -> void:
	check(SaveService.save_slot(&"beds") == OK, "saved with beds")
	await hush()
	check(SaveService.load_slot(&"beds") == OK, "loaded")
	var grew := 0
	for i in 150:
		grew += int(plants.is_growing()) if is_instance_valid(plants) else 0
		await frames(1)
	plants = main.find_children("*", "LandscapePlants", true, false)[0]
	check(grew == 0 and not plants.is_growing(), "a load replays no growth")
	check(built().is_empty() and events.is_empty(), "a load is silent: %s %s" % [_short(sounds()), told()])
	await shot("gate_loaded")


func _links() -> void:
	var house := home()
	var out := lot.frontage_dir.normalized()
	var middle := Vector2(house.transform.origin.x, house.transform.origin.z)
	var face := 0.0
	for p in house.get_footprint_world():
		face = maxf(face, (p - middle).dot(-out))
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	GameState.set_mode(GameState.Mode.BUILD)
	camera.set_view(Vector3(middle.x, 0, middle.y), 0.0 if out.y < 0 else 180.0, 45.0, 24.0)
	await frames(60)
	var wall := middle - out * face
	await path_line(PackedVector2Array([wall - out * 7.0, wall - out * 0.05]))
	await frames(40)
	open(lot.id)
	await frames(90)
	var rows: Array = session.link_rows()
	print("INFO links ", rows.map(func(r: Dictionary) -> String: return "%s %s" % [r.get("kind"), r.get("state")]))
	check(rows.size() > 0, "the path has a door")
	var button_show: Button = null
	for tries in 2:
		for b: Button in hud.find_children("show", "Button", true, false):
			if b.is_visible_in_tree():
				button_show = b
		if button_show == null:
			await click(at_plan(Vector3(7.5, 1.6, -0.02)))
			await frames(20)
			for b: Button in hud.find_children("*", "Button", true, false):
				if b.is_visible_in_tree() and b.text == "Exterior":
					await click(b.get_global_rect().get_center())
			await frames(20)
	await shot("gate_links")
	check(button_show != null, "Show is there")
	if button_show != null:
		await view(PI, 0.4, 40.0, Vector3(4.5, 2, 8))
		var plan := str(session.plan.to_dict())
		var was: Dictionary = builder.view_state()
		await click(button_show.get_global_rect().get_center())
		await frames(40)
		var now: Dictionary = builder.view_state()
		var door := at_plan(Vector3(4.5, 1, 0))
		print("INFO Show: from %s to %s; the door's wall is at %s of the window" % [was, now, door])
		check(not same_view(was, now) and float(now["distance"]) <= 14.01, "Show turns the builder's camera there")
		check(str(session.plan.to_dict()) == plan, "and changes nothing")
		await shot("gate_link_shown")
	await leave()
