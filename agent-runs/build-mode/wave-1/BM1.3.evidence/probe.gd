extends SceneTree
## BM1.3 windowed probe: synthetic input through the real Main scene. Saves two shots.
## Run: godot --path . -s res://agent-runs/build-mode/wave-1/BM1.3.evidence/probe.gd -- <out dir>
var main: Node
var controller: Node
var camera: Node
var at := Vector2.ZERO
var mask := 0
var bad := 0

func _initialize() -> void:
	await process_frame
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(30)
	controller = root.get_node("ServiceLocator").get_service(&"interaction")
	camera = main.get_node("%RTSCamera3D")
	camera.edge_pan_enabled = false
	var tools: Node = root.get_node("ToolService")
	var state: Node = root.get_node("GameState")
	var bus: Node = root.get_node("EventBus")
	var stack: Node = root.get_node("CommandStack")
	for scale: float in [1.0, 1.5]:
		_settings().set_ui_scale(int(scale * 100))
		await _frames(10)
		tools.deactivate()
		var size: Vector2 = root.get_visible_rect().size
		var map := size * Vector2(0.55, 0.5)
		print("== UI scale ", root.content_scale_factor, " logical ", size, " window ", root.size, " world ", camera.get_viewport().size)
		for elevation: float in [30.0, 100.0, 220.0]:
			for index: int in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				camera.set_view(Vector3(5, 0, 10), 20.0, 60.0, elevation)
				await _frames(2)
				_move(map)
				var held := _ground(map)
				_button(index, true); _button(index, false)
				_button(index, true); _button(index, false)
				await _frames(60)
				_near("wheel %d at %d m" % [index, int(elevation)], held, map)
			camera.set_view(Vector3(5, 0, 10), 20.0, 60.0, elevation)
			await _frames(2)
			_move(map)
			var grabbed := _ground(map)
			_button(MOUSE_BUTTON_RIGHT, true)
			_move(map + Vector2(30, 10))
			_move(map + Vector2(110, 60))
			_button(MOUSE_BUTTON_RIGHT, false)
			await _frames(60)
			_near("right pan at %d m" % int(elevation), grabbed, map + Vector2(110, 60))
		if scale == 1.0:
			_shot("pan")
		# A terrain stroke that ends on the HUD, then one that loses focus.
		state.set_mode(state.Mode.LANDSCAPE)
		bus.action_requested.emit(&"tool:terrain_brush", null)
		await _frames(5)
		tools.set_option(&"mode", "Raise")
		stack.clear()
		var panel := _find_panel(size)
		_move(map); _button(MOUSE_BUTTON_LEFT, true); _move(map + Vector2(40, 0)); _move(panel)
		await _frames(2)
		_ok("toolbar under the pointer: %s" % root.gui_get_hovered_control(), panel != Vector2.ZERO)
		_button(MOUSE_BUTTON_LEFT, false)
		_ok("release on the HUD commits one step", stack.can_undo() and not controller.has_held_gesture())
		stack.undo()
		_ok("and it was exactly one", not stack.can_undo())
		stack.clear()
		camera.set_view(Vector3(0, 0, 0), 0.0, 60.0, 60.0)
		await _frames(2)
		var before := _heights()
		_move(map); _button(MOUSE_BUTTON_LEFT, true); _move(map + Vector2(60, 0))
		await _frames(15)
		_ok("the brush changed the ground", before != _heights())
		root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		_move(map + Vector2(120, 40)); _button(MOUSE_BUTTON_LEFT, false)
		_ok("focus loss restored it, no step", before == _heights() and not stack.can_undo())
		tools.deactivate()
		for index: int in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			_move(map); _button(index, true); _move(map + Vector2(40, 0))
			var was: bool = controller.has_held_gesture()
			root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			_ok("button %d held, then released by focus loss" % index, was and not controller.has_held_gesture())
			mask = 0
	_settings().set_ui_scale(100)
	await _frames(5)
	# The real planner: press a rectangle, lose focus before moving, click elsewhere.
	state.set_mode(state.Mode.COMMUNITY)
	bus.action_requested.emit(&"tool:community_planner", null)
	await _frames(5)
	var tool: Node = tools.get_active_tool()
	_ok("planner open", tool != null and tool.tool_id == &"community_planner")
	if tool != null and tool.tool_id == &"community_planner":
		var session: Object = root.get_node("ServiceLocator").get_service(&"community_planner")
		session.set_option(&"area_shape", "rectangle")
		var spot := Vector2(root.get_visible_rect().size) * Vector2(0.45, 0.4)
		for travelled: bool in [false, true]:
			_move(spot); _button(MOUSE_BUTTON_LEFT, true)
			if travelled:
				_move(spot + Vector2(150, 100))
			root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
			mask = 0
			_move(spot + Vector2(220, 140)); _button(MOUSE_BUTTON_LEFT, false)
			_ok("focus loss leaves the plan empty (moved=%s)" % travelled,
				session.get_plan().edges.is_empty() and session.is_active() and not session.can_undo())
		_move(spot); _button(MOUSE_BUTTON_LEFT, true); _move(spot + Vector2(150, 100)); _button(MOUSE_BUTTON_LEFT, false)
		_ok("the next drag draws the area", session.get_plan().is_closed())
		_key(KEY_HOME)
		await _frames(90)
		_shot("home_plan")
		_key(KEY_DELETE)
		_ok("Del stays in the planner", tools.get_active_tool() == tool)
	print("PROBE failures: ", bad)
	quit(1 if bad else 0)

func _settings() -> Node:
	return main.find_children("*", "GameSettings", true, false)[0]

func _ok(what: String, passed: bool) -> void:
	bad += 0 if passed else 1
	print("  ", "ok   " if passed else "FAIL ", what)

func _near(what: String, point: Vector3, want: Vector2) -> void:
	var got: Vector2 = camera.unproject_position(point)
	_ok("%s: off by %.3f px" % [what, got.distance_to(want)], got.distance_to(want) < 0.75)

func _ground(screen: Vector2) -> Vector3:
	return root.get_node("TerrainService").raycast_ground(camera.project_ray_origin(screen), camera.project_ray_normal(screen), 4000.0)["position"]

func _heights() -> Array:
	var out := []
	for x in range(-40, 41, 2):
		for z in range(-40, 41, 2):
			out.append(root.get_node("TerrainService").get_height_at(x, z))
	return out

func _frames(count: int) -> void:
	for i in count: await process_frame

func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	var image := root.get_texture().get_image()
	image.resize(1280, int(1280.0 * image.get_height() / image.get_width()))
	image.save_jpg(OS.get_cmdline_user_args()[0].path_join(name + ".jpg"), 0.8)

func _move(to: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = to; event.global_position = to; event.relative = to - at; event.button_mask = mask
	at = to
	root.push_input(event, true)

func _button(index: int, pressed: bool) -> void:
	var bit := 1 << (index - 1)
	mask = mask | bit if pressed else mask & ~bit
	var event := InputEventMouseButton.new()
	event.position = at; event.global_position = at
	event.button_index = index; event.button_mask = mask; event.pressed = pressed
	root.push_input(event, true)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code; event.physical_keycode = code; event.pressed = true
	root.push_input(event, true)

func _find_panel(size: Vector2) -> Vector2:
	for y: float in [0.96, 0.9, 0.03, 0.13]:
		for x: float in [0.08, 0.5, 0.9]:
			_move(size * Vector2(x, y))
			var hovered := root.gui_get_hovered_control()
			if hovered != null and hovered.name != &"ViewportHost": return size * Vector2(x, y)
	return Vector2.ZERO
