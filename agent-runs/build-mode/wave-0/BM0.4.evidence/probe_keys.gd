extends SceneTree
## Read-only BM0.4 probe 2 (keyboard order, extra latches): pushes synthetic window events into the real Main scene and
## logs who reacted. Writes no file and saves nothing. Focus loss is the engine
## notification, not a real OS focus change.
## Run: godot --headless --path . -s res://agent-runs/build-mode/wave-0/BM0.4.evidence/probe_keys.gd

var main: Node
var controller: Node
var camera: Node
var at := Vector2.ZERO
var mask := 0


func _initialize() -> void:
	await process_frame
	root.size = Vector2i(1600, 900)
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(20)
	controller = root.get_node("ServiceLocator").get_service(&"interaction")
	camera = main.get_node("%RTSCamera3D")
	camera.edge_pan_enabled = false
	var tools: Node = root.get_node("ToolService")
	var state: Node = root.get_node("GameState")
	var bus: Node = root.get_node("EventBus")
	var map := Vector2(800, 430)
	var names: Array = []
	for child in camera.get_parent().get_children():
		names.append(child.name)
	print("World children (input runs last-to-first): ", names)

	print("\n== K1 keys typed into a focused root LineEdit")
	var edit := LineEdit.new()
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	layer.add_child(edit)
	edit.size = Vector2(300, 30)
	edit.grab_focus()
	edit.edit()
	for key in [KEY_Q, KEY_E, KEY_F, KEY_G, KEY_B, KEY_2, KEY_SPACE, KEY_DELETE]:
		var yaw: float = camera._target_yaw
		var height: float = camera._target_elevation
		var mode: int = state.mode
		var clock: int = root.get_node("GameClock").get_speed_index()
		var grid: bool = root.get_node("GridManager").grid_enabled
		edit.text = ""
		_key(key)
		print("  ", OS.get_keycode_string(key), ": text='", edit.text, "' yawed=",
			not is_equal_approx(yaw, camera._target_yaw), " zoomed=",
			not is_equal_approx(height, camera._target_elevation), " mode=", mode != state.mode,
			" pause=", clock != root.get_node("GameClock").get_speed_index(),
			" grid=", grid != root.get_node("GridManager").grid_enabled)
	layer.free()

	print("\n== E modal opens during a middle drag and a right drag")
	for spec in [["middle", MOUSE_BUTTON_MIDDLE], ["right", MOUSE_BUTTON_RIGHT]]:
		_reset(tools)
		_move(map)
		_button(spec[1], true)
		_move(map + Vector2(40, 0))
		print("    before modal: camOrbit=", camera._orbiting, " right=", controller._right_pressed,
			" hovered=", root.gui_get_hovered_control().name)
		var was: int = state.play_state
		state.play_state = state.PlayState.MODAL
		_button(spec[1], false)
		state.play_state = was
		print("  ", spec[0], " after release under modal: camOrbit=", camera._orbiting,
			" right=", controller._right_pressed, "/", controller._right_panning)

	print("\n== F stale no-tool pan, then a tool is armed")
	_reset(tools)
	state.set_mode(state.Mode.LANDSCAPE)
	await _frames(3)
	_move(map)
	_button(MOUSE_BUTTON_LEFT, true)
	_move(map + Vector2(50, 0))
	_focus_out()
	mask = 0
	bus.action_requested.emit(&"tool:terrain_brush", null)
	await _frames(3)
	for click in 2:
		_move(map)
		_button(MOUSE_BUTTON_LEFT, true)
		_button(MOUSE_BUTTON_LEFT, false)
		_tool("click %d" % (click + 1))
		print("    state=", controller.get_state_name(), " pan=", controller._pan_armed, "/", controller._panning)
	print("\n== K3 which side sees a key first (root tap vs world consumer)")
	_reset(tools)
	state.set_mode(state.Mode.LANDSCAPE)
	bus.action_requested.emit(&"tool:terrain_brush", null)
	await _frames(3)
	var script := GDScript.new()
	script.source_code = "extends Node\nfunc _unhandled_input(e):\n\tif e is InputEventKey and e.pressed:\n\t\tprint(\"    root _unhandled_input still got \", OS.get_keycode_string(e.keycode))\n"
	script.reload()
	var tap := Node.new()
	tap.set_script(script)
	root.add_child(tap)
	print("  Esc with a tool active (play_state=", state.play_state, "):")
	_key(KEY_ESCAPE)
	_tool("after Esc")
	print("  Enter with no tool:")
	_key(KEY_ENTER)
	print("\n== K2 planner armed: Esc and Del")
	state.set_mode(state.Mode.COMMUNITY)
	await _frames(3)
	_key(KEY_P)
	await _frames(5)
	bus.action_requested.emit(&"tool:community_planner", null)
	await _frames(5)
	_tool("after P")
	if tools.get_active_tool() == null:
		var community: Node = main.find_child("CommunityRoot", true, false)
		if community != null:
			community.arm()
		await _frames(5)
		_tool("after arm()")
	_key(KEY_ESCAPE)
	await _frames(3)
	_tool("after Esc")

	quit(0)


func _tool(label: String) -> void:
	var tool: Node = root.get_node("ToolService").get_active_tool()
	print("  [", label, "] tool=", tool.tool_id if tool != null else &"-", " armed=",
		tool != null and tool.is_armed(), " mode=", root.get_node("GameState").mode)


func _key(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.unicode = code + 32 if code >= KEY_A and code <= KEY_Z else (code if code < 128 else 0)
		event.pressed = pressed
		root.push_input(event, true)


## Probe-only: drop every latch so one case cannot colour the next.
func _reset(tools: Node) -> void:
	tools.deactivate()
	mask = 0
	controller._left_held = false
	controller._pan_armed = false
	controller._panning = false
	controller._right_pressed = false
	controller._right_panning = false
	controller._set_state(controller.DragState.IDLE)
	camera._orbiting = false
	camera._dragging = false


func _focus_out() -> void:
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	root.get_node("/root").emit_signal(&"focus_exited")


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _move(to: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = to
	event.global_position = to
	event.relative = to - at
	event.button_mask = mask
	at = to
	root.push_input(event, true)


func _button(index: int, pressed: bool) -> void:
	var bit := 1 << (index - 1)
	mask = mask | bit if pressed else mask & ~bit
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = index
	event.button_mask = mask
	event.pressed = pressed
	root.push_input(event, true)


func _log(label: String) -> void:
	var tools: Node = root.get_node("ToolService")
	var tool: Node = tools.get_active_tool()
	var hovered := root.gui_get_hovered_control()
	print("  [", label, "] state=", controller.get_state_name(),
		" tool=", tool.tool_id if tool != null else &"-",
		" armed=", tool != null and tool.is_armed(),
		" leftHeld=", controller._left_held, " pan=", controller._pan_armed, "/", controller._panning,
		" right=", controller._right_pressed, "/", controller._right_panning,
		" camOrbit=", camera._orbiting, " camDrag=", camera._dragging,
		" hovered=", hovered.name if hovered != null else &"-",
		" undo=", root.get_node("CommandStack").can_undo())
