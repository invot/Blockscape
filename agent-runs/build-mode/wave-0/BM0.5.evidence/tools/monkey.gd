extends Node
## Random real-input player for Blockscape. args: script, seed, actions, log path.

var main: Control
var session: Object
var rng := RandomNumberGenerator.new()
var out: FileAccess
var beat := 0
var current := ""
var watchdog: Thread
var done := false
var recorder: Object
var area := Rect2(-170, 16, 320, 165)


func say(text: String) -> void:
	out.store_line("[%d] %s" % [Time.get_ticks_msec(), text])
	out.flush()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	rng.seed = int(args[1])
	out = FileAccess.open(args[3], FileAccess.WRITE)
	watchdog = Thread.new()
	watchdog.start(_watch)
	_run.call_deferred()


func _watch() -> void:
	var reported := 0
	while not done:
		OS.delay_msec(500)
		var stale := Time.get_ticks_msec() - beat
		if beat > 0 and stale > 8000 and reported != beat:
			reported = beat
			print("WATCHDOG: main thread stalled > 8 s during: ", current)
			var args := OS.get_cmdline_user_args()
			var dump := FileAccess.open(str(args[3]) + ".stall", FileAccess.WRITE)
			dump.store_string(var_to_str(recorder.last))
			dump.close()
		if beat > 0 and stale > 20000:
			print("HANG ", current)
			OS.kill(OS.get_process_id())


func frames(count: int) -> void:
	for i in count:
		beat = Time.get_ticks_msec()
		await get_tree().process_frame


func to_screen(p: Vector2) -> Vector2:
	var camera: Camera3D = main.get_node("%RTSCamera3D")
	var world := Vector3(p.x, TerrainService.get_height_at(p.x, p.y), p.y)
	var host: Control = main.get_node("%ViewportHost")
	var viewport: SubViewport = main.get_node("%WorldViewport")
	return host.get_global_rect().position + camera.unproject_position(world) * (host.size / Vector2(viewport.size))


func mouse_move(at: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = mask
	get_tree().root.push_input(event, true)


func mouse_button(at: Vector2, index: int, pressed: bool, double: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.double_click = double
	event.position = at
	event.global_position = at
	event.button_mask = (MOUSE_BUTTON_MASK_LEFT if index == MOUSE_BUTTON_LEFT else 0) if pressed else 0
	get_tree().root.push_input(event, true)


func click_screen(at: Vector2, index: int = MOUSE_BUTTON_LEFT) -> void:
	mouse_move(at)
	await frames(1)
	mouse_button(at, index, true)
	await frames(1)
	mouse_button(at, index, false)
	await frames(1)


func drag_screen(from: Vector2, to: Vector2, index: int = MOUSE_BUTTON_LEFT) -> void:
	mouse_move(from)
	await frames(1)
	mouse_button(from, index, true)
	var mask := MOUSE_BUTTON_MASK_LEFT if index == MOUSE_BUTTON_LEFT else (MOUSE_BUTTON_MASK_RIGHT if index == MOUSE_BUTTON_RIGHT else MOUSE_BUTTON_MASK_MIDDLE)
	for i in range(1, 7):
		mouse_move(from.lerp(to, i / 6.0), mask)
		await frames(1)
	mouse_button(to, index, false)
	await frames(1)


func key(code: int, ctrl: bool = false, shift: bool = false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.ctrl_pressed = ctrl
		event.shift_pressed = shift
		get_tree().root.push_input(event, true)
		await frames(1)


func buttons() -> Array:
	var result: Array = []
	var banned := ["quit", "exit", "title", "main menu", "load", "save", "builder", "import", "export"]
	for node in get_tree().root.find_children("*", "BaseButton", true, false):
		var b := node as BaseButton
		if b == null or not b.is_visible_in_tree() or b.disabled or b.size.x < 4:
			continue
		var words := (str(b.name) + " " + str(b.get("text")) + " " + b.tooltip_text).to_lower()
		var skip := false
		for word in banned:
			if words.contains(word):
				skip = true
		if not skip:
			result.append(b)
	return result


func describe(b: BaseButton) -> String:
	var text := str(b.get("text"))
	if text.is_empty() or text == "<null>":
		text = b.tooltip_text.get_slice("\n", 0)
	return "%s '%s'" % [b.name, text]


func random_world() -> Vector2:
	var roll := rng.randf()
	if roll < 0.45:
		# on or near the community perimeter
		var side := rng.randi() % 4
		var t := rng.randf()
		var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
		var p: Vector2 = (corners[side] as Vector2).lerp(corners[(side + 1) % 4], t)
		return p + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)) * (1.0 if rng.randf() < 0.5 else 0.0)
	if roll < 0.55:
		return Vector2(rng.randf_range(-190, 190), 190.9 + rng.randf_range(-6, 6))
	if roll < 0.85:
		return Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y))
	return Vector2(rng.randf_range(-210, 210), rng.randf_range(-210, 210))


func top_view() -> void:
	var camera: RTSCamera3D = main.get_node("%RTSCamera3D")
	camera.set_view(Vector3(rng.randf_range(-20, 20), 0, rng.randf_range(20, 90)), 0, 89, rng.randf_range(300, 420))


func setup_game() -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": ["meadow", "meadow", "highlands", "prairie"][rng.randi() % 4], "border": "road", "lot": Vector2(18, 28), "free": rng.randf() < 0.8}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(10)
	session = ServiceLocator.get_service(&"community_planner")
	recorder = (load((OS.get_cmdline_user_args()[0] as String).get_base_dir() + "/recorder.gd") as GDScript).new(get_tree())
	session.set_pipeline(recorder)


func draw_community() -> void:
	key(KEY_3)
	await frames(2)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	await frames(3)
	top_view()
	await frames(20)
	var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y), area.position]
	for corner in corners:
		await click_screen(to_screen(corner))
	say("drawn closed=%s active=%s" % [session.is_boundary_closed(), session.is_active()])


func progress(i: int) -> void:
	if not session.is_active():
		current = "#%d reopen planner" % i
		say(current)
		key(KEY_3)
		await frames(2)
		EventBus.action_requested.emit(&"tool:community_planner", null)
		await frames(3)
		return
	if not session.is_boundary_closed():
		current = "#%d redraw community" % i
		say(current)
		# random size and place, sometimes hugging or crossing the road
		var width := rng.randf_range(60, 340)
		var height := rng.randf_range(50, 260)
		var left := rng.randf_range(-195, 195 - width)
		var bottom: float = [181.0, 186.0, 190.9, 198.0, rng.randf_range(-100, 170)][rng.randi() % 5]
		area = Rect2(left, maxf(-198.0, bottom - height), width, bottom - maxf(-198.0, bottom - height))
		await draw_community()
		return
	var pick := rng.randf()
	if session.get_plan().entries.size() < 1 or pick < 0.22:
		session.request_planner_action(&"select_step", {"step": &"access"})
		await frames(2)
		var side := rng.randi() % 4
		var corners := [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]
		var p: Vector2 = (corners[side] as Vector2).lerp(corners[(side + 1) % 4], rng.randf())
		current = "#%d add entry %s (have %d)" % [i, p.snappedf(0.1), session.get_plan().entries.size()]
		say(current)
		top_view()
		await frames(20)
		await click_screen(to_screen(p))
	elif pick < 0.7:
		var step: StringName = [&"area", &"access", &"streets", &"lots", &"gaps", &"zones", &"review"][rng.randi() % 7]
		current = "#%d step %s" % [i, step]
		say(current)
		session.request_planner_action(&"select_step", {"step": step})
		if step == &"streets" and rng.randf() < 0.8:
			session.request_planner_action(&"select_pattern", {"pattern": [&"grid", &"curving", &"courts", &"mixed"][rng.randi() % 4]})
	elif pick < 0.82:
		current = "#%d commit" % i
		say(current)
		session.request_planner_action(&"select_step", {"step": &"review"})
		session.request_planner_action(&"commit", {})
		await frames(5)
		session.request_planner_action(&"confirm_commit", session.get_commit_confirm())
		await frames(10)
		say("   commit: %s roads=%d" % [session.get_last_commit_refusal(), RoadService.get_network().get_segment_count()])
	elif pick < 0.9:
		current = "#%d undo x3" % i
		say(current)
		for n in 3:
			CommandStack.undo()
			await frames(2)
	else:
		current = "#%d redo x3" % i
		say(current)
		for n in 3:
			CommandStack.redo()
			await frames(2)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	await setup_game()
	say("booted seed=%s" % args[1])
	await draw_community()
	var until := Time.get_ticks_msec() + int(args[2]) * 1000
	for i in 9999:
		if Time.get_ticks_msec() > until: break
		var roll := rng.randf()
		beat = Time.get_ticks_msec()
		if i % 40 == 0:
			say("--- #%d mem=%d MB objects=%d nodes=%d orphans=%d step=%s active=%s entries=%d roads=%d" % [i, OS.get_static_memory_usage() / 1048576, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), session.get_step() if session else &"?", session.is_active() if session else false, session.get_plan().entries.size() if session and session.get_plan() else -1, RoadService.get_network().get_segment_count()])
		if not is_instance_valid(main) or get_tree().current_scene != main:
			say("left the district scene; rebooting")
			await setup_game()
			await draw_community()
		if session != null and not session.is_active() and rng.randf() < 0.08:
			current = "#%d redraw community" % i
			say(current)
			await draw_community()
			continue
		# Keep the run deep in the planner instead of idling on an empty area.
		if rng.randf() < 0.14 and session != null:
			await progress(i)
			await frames(rng.randi_range(1, 6))
			continue
		if roll < 0.30:
			var p := random_world()
			current = "#%d click world %s step=%s" % [i, p.snappedf(0.1), session.get_step()]
			say(current)
			await click_screen(to_screen(p), MOUSE_BUTTON_LEFT)
		elif roll < 0.38:
			var a := random_world()
			var b := random_world() if rng.randf() < 0.6 else a + Vector2(rng.randf_range(-8, 8), rng.randf_range(-8, 8))
			current = "#%d drag world %s -> %s step=%s" % [i, a.snappedf(0.1), b.snappedf(0.1), session.get_step()]
			say(current)
			await drag_screen(to_screen(a), to_screen(b))
		elif roll < 0.40:
			var p := random_world()
			current = "#%d right click %s" % [i, p.snappedf(0.1)]
			say(current)
			await click_screen(to_screen(p), MOUSE_BUTTON_RIGHT)
		elif roll < 0.42:
			var p := random_world()
			current = "#%d double click %s" % [i, p.snappedf(0.1)]
			say(current)
			var at := to_screen(p)
			await click_screen(at)
			mouse_button(at, MOUSE_BUTTON_LEFT, true, true)
			await frames(1)
			mouse_button(at, MOUSE_BUTTON_LEFT, false)
			await frames(1)
		elif roll < 0.72:
			var list := buttons()
			if not list.is_empty():
				var b: BaseButton = list[rng.randi() % list.size()]
				current = "#%d button %s step=%s" % [i, describe(b), session.get_step()]
				say(current)
				var rect := b.get_global_rect()
				await click_screen(rect.position + rect.size * 0.5)
		elif roll < 0.86:
			var keys := [[KEY_ESCAPE], [KEY_DELETE], [KEY_Z, true], [KEY_Y, true], [KEY_1], [KEY_2], [KEY_3], [KEY_3], [KEY_4], [KEY_TAB], [KEY_B], [KEY_P], [KEY_P], [KEY_R], [KEY_G], [KEY_F], [KEY_COMMA], [KEY_PERIOD], [KEY_SPACE], [KEY_ENTER], [KEY_L], [KEY_Z], [KEY_X], [KEY_C], [KEY_V], [KEY_M], [KEY_N], [KEY_I], [KEY_T], [KEY_H], [KEY_BRACKETLEFT], [KEY_BRACKETRIGHT]]
			var choice: Array = keys[rng.randi() % keys.size()]
			current = "#%d key %s ctrl=%s" % [i, OS.get_keycode_string(choice[0]), choice.size() > 1]
			say(current)
			await key(choice[0], choice.size() > 1)
		elif roll < 0.90:
			var p := random_world()
			current = "#%d hover sweep %s" % [i, p.snappedf(0.1)]
			say(current)
			for n in 5:
				mouse_move(to_screen(p.lerp(random_world(), n / 8.0)))
				await frames(1)
		elif roll < 0.94:
			current = "#%d wheel/orbit" % i
			say(current)
			var mid := Vector2(get_tree().root.get_visible_rect().size) * 0.5
			if rng.randf() < 0.5:
				for n in rng.randi_range(1, 8):
					mouse_button(mid, [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN][rng.randi() % 2], true)
					await frames(1)
			else:
				await drag_screen(mid, mid + Vector2(rng.randf_range(-300, 300), rng.randf_range(-200, 200)), [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT][rng.randi() % 2])
		else:
			current = "#%d wait + top view" % i
			say(current)
			top_view()
			await frames(30)
		await frames(rng.randi_range(1, 6))
	say("DONE")
	done = true
	watchdog.wait_to_finish()
	get_tree().quit(0)
