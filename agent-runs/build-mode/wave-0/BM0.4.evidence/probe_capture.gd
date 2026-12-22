extends SceneTree
## Read-only BM0.4 probe: pushes synthetic window events into the real Main scene and
## logs who reacted. Writes no file and saves nothing. Focus loss is the engine
## notification, not a real OS focus change.
## Run: godot --headless --path . -s res://agent-runs/build-mode/wave-0/BM0.4.evidence/probe_capture.gd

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
	var tap_script := GDScript.new()
	tap_script.source_code = "extends Node\nfunc _unhandled_input(e):\n\tif e is InputEventMouseButton:\n\t\tprint(\"    tap: WorldViewport got button \", e.button_index, \" pressed=\", e.pressed)\n"
	tap_script.reload()
	var tap := Node.new()
	tap.set_script(tap_script)
	main.get_node("%RTSCamera3D").get_parent().add_child(tap)
	var services: Node = root.get_node("ServiceLocator")
	controller = services.get_service(&"interaction")
	camera = main.get_node("%RTSCamera3D")
	camera.edge_pan_enabled = false
	var tools: Node = root.get_node("ToolService")
	var state: Node = root.get_node("GameState")
	var bus: Node = root.get_node("EventBus")
	var panel := _find_panel()
	print("controller=", controller != null, " play_state=", state.play_state,
		" hud_point=", panel)
	var map := Vector2(800, 430)

	print("\n== A1 terrain stroke, released over the HUD")
	state.set_mode(state.Mode.LANDSCAPE)
	bus.action_requested.emit(&"tool:terrain_brush", null)
	await _frames(3)
	_move(map)
	_log("hover map")
	_button(MOUSE_BUTTON_LEFT, true)
	_log("LMB press on map")
	_move(map + Vector2(60, 0))
	_log("drag")
	_move(panel)
	await _frames(3)
	_log("pointer over HUD")
	_button(MOUSE_BUTTON_LEFT, false)
	_log("LMB release over HUD")

	print("\n== A2 no tool: left-drag pan released over the HUD")
	tools.deactivate()
	_move(map)
	_button(MOUSE_BUTTON_LEFT, true)
	_move(map + Vector2(60, 0))
	_move(panel)
	await _frames(3)
	_log("pointer over HUD")
	_button(MOUSE_BUTTON_LEFT, false)
	_log("release over HUD")

	for spec in [["middle", MOUSE_BUTTON_MIDDLE], ["right", MOUSE_BUTTON_RIGHT]]:
		print("\n== A3 ", spec[0], " drag released over the HUD")
		_move(map)
		_button(spec[1], true)
		_move(map + Vector2(40, 0))
		_move(panel)
		await _frames(3)
		_log("over HUD")
		_button(spec[1], false)
		_log("release over HUD")

	for spec in [["terrain LMB", MOUSE_BUTTON_LEFT, true], ["no-tool LMB pan", MOUSE_BUTTON_LEFT, false],
			["middle orbit", MOUSE_BUTTON_MIDDLE, false], ["right pan", MOUSE_BUTTON_RIGHT, false]]:
		print("\n== B ", spec[0], " cancelled by focus loss")
		_reset(tools)
		if spec[2]:
			bus.action_requested.emit(&"tool:terrain_brush", null)
			await _frames(3)
		_move(map)
		_button(spec[1], true)
		_move(map + Vector2(50, 0))
		_log("before focus loss")
		_focus_out()
		await _frames(2)
		_log("after focus-out")
		mask = 0
		var before: Vector3 = camera._target_focus
		var yaw: float = camera._target_yaw
		_move(map + Vector2(120, 30))
		_log("bare motion, no button held")
		print("    camera moved by bare motion: ", before != camera._target_focus,
			" yawed: ", not is_equal_approx(yaw, camera._target_yaw))
		_button(spec[1], false)
		_log("late release")

	print("\n== C press on HUD, release on map")
	_reset(tools)
	bus.action_requested.emit(&"tool:terrain_brush", null)
	await _frames(3)
	_move(panel)
	_button(MOUSE_BUTTON_LEFT, true)
	_move(map)
	_log("dragged from HUD to map")
	_button(MOUSE_BUTTON_LEFT, false)
	_log("release on map")

	await _builder(tools)
	quit(0)


func _builder(tools: Node) -> void:
	tools.deactivate()
	var session: RefCounted = load("res://systems/building_editor/blocks/BlockSession.gd").new()
	var builder: Control = load("res://systems/building_editor/blocks/BlockBuilder.gd").new()
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	layer.add_child(builder)
	builder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	builder.open(session)
	await _frames(10)
	var map := Vector2(800, 520)
	for tool_id in [&"build", &"box"]:
		print("\n== D builder ", tool_id, " drag, focus loss")
		session.request_action(&"set_tool", {"value": tool_id})
		_move(map)
		_button(MOUSE_BUTTON_LEFT, true)
		_move(map + Vector2(90, 40))
		var cells: int = session.plan.cells.size()
		print("    drag=", builder._drag.get("mode", &"-"), " cells=", cells)
		_focus_out()
		await _frames(2)
		print("    after focus-out drag=", builder._drag.get("mode", &"-"), " cells=",
			session.plan.cells.size(), " (changed=", cells != session.plan.cells.size(), ")")
		mask = 0
		_move(map + Vector2(160, 90))
		_button(MOUSE_BUTTON_LEFT, false)
		print("    after late release drag=", builder._drag.get("mode", &"-"), " cells=",
			session.plan.cells.size(), " moved=", builder._drag.get("moved", false))
		_button(MOUSE_BUTTON_LEFT, true)
		_button(MOUSE_BUTTON_LEFT, false)
		print("    after a fresh click drag=", builder._drag.get("mode", &"-"), " cells=",
			session.plan.cells.size())
	print("\n== D builder build drag, released over a toolbar (top edge)")
	session.request_action(&"set_tool", {"value": &"build"})
	mask = 0
	var before_cells: int = session.plan.cells.size()
	_move(map)
	_button(MOUSE_BUTTON_LEFT, true)
	_move(map + Vector2(90, 40))
	_move(Vector2(800, 20))
	_button(MOUSE_BUTTON_LEFT, false)
	print("    drag=", builder._drag.get("mode", &"-"), " cells ", before_cells, " -> ",
		session.plan.cells.size(), " can_undo=", session.can_undo() if session.has_method(&"can_undo") else not session._undo.is_empty())
	builder.close()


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


## A point over a HUD control that takes the pointer.
func _find_panel() -> Vector2:
	for y in [860, 800, 30, 120]:
		for x in [120, 800, 1450]:
			_move(Vector2(x, y))
			var hovered := root.gui_get_hovered_control()
			if hovered != null and hovered.name != &"ViewportHost":
				return Vector2(x, y)
	return Vector2.ZERO
