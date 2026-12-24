extends "res://tests/TestCase.gd"
## RB2.2 lane I: the road plan camera view and input ownership (CR-200).
##
## Covered: orthographic top-down with north (-Z) up, projected-node ground picking
## round trips at three zooms and both aspect ratios, cursor-centred zoom, clamped pan,
## inspect-in-3D navigation only and return, exact restore of projection/transform/
## focus/zoom/limits, dirty tool-switch deferral, repeated entry, HUD drag, focus loss,
## modal close, held gestures and Backspace undo ownership.

const VIEW := Vector2i(1280, 720)
const PICK_POINT := Vector3(23.0, 0.0, 4.0)


class PlanTool extends ToolBase:
	var dirty := true
	var entries := 0
	var undos := 0
	var redos := 0
	var pointer_calls := 0
	var key_calls := 0
	var armed := false

	func _init() -> void:
		tool_id = &"road"
		display_name = "Roads"

	func begin_road_plan() -> void:
		entries += 1

	func road_plan_snapshot() -> Dictionary:
		return {
			"dirty": dirty, "can_undo": true, "can_redo": false, "cost_cents": 1000,
			"reason": "", "revision": 1, "length_m": 60.0, "worst_grade_pct": 0.0,
			"affected_owners": [], "pending_nodes": [], "items": [], "grid": false,
			"magnets": true,
		}

	func road_plan_history(redo: bool) -> bool:
		if redo:
			redos += 1
		else:
			undos += 1
		return true

	func road_plan_command() -> EditorCommand:
		return null

	func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
		pointer_calls += 1
		return true

	func handle_key(_event: InputEventKey) -> bool:
		key_calls += 1
		return false

	func is_armed() -> bool:
		return armed


class RelayTool extends ToolBase:
	func _init() -> void:
		tool_id = &"other"
		display_name = "Other"


class PlanController extends InteractionController:
	var over_hud := false

	func _gui_owns_pointer() -> bool:
		return over_hud


func _rig(view: Vector2i = VIEW) -> Dictionary:
	var root := get_tree_root()
	if root == null:
		return {}
	var host := SubViewportContainer.new()
	host.stretch = true
	host.size = Vector2(view)
	root.add_child(host)
	host.size = Vector2(view)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	host.add_child(viewport)
	var camera := RTSCamera3D.new()
	camera.fov = 65.0
	camera.edge_pan_enabled = false
	viewport.add_child(camera)
	camera.current = true
	camera.set_view(Vector3(12.0, 0.0, 18.0), 25.0, 55.0, 110.0)
	var controller := PlanController.new()
	viewport.add_child(controller)
	return {"host": host, "viewport": viewport, "camera": camera, "controller": controller}


func _drop(rig: Dictionary, tool: ToolBase) -> void:
	if ToolService.road_plan_active():
		ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	ToolService.cancel()
	GameState.play_state = GameState.PlayState.PLAYING
	if tool != null and is_instance_valid(tool):
		tool.free()
	var host: Variant = rig.get("host")
	if host != null and is_instance_valid(host):
		(host as Node).free()


func _button(index: int, pressed: bool, at: Vector2, mask: int = 0) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = pressed
	event.position = at
	event.global_position = at
	event.button_mask = mask
	return event


func _motion(from: Vector2, to: Vector2, mask: int = 0) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = to
	event.global_position = to
	event.relative = to - from
	event.button_mask = mask
	return event


func _key(code: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


func _snapshot_camera(camera: RTSCamera3D) -> Dictionary:
	return {
		"transform": camera.global_transform,
		"projection": camera.projection,
		"focus": camera.get_focus(),
		"yaw": camera.get_yaw_degrees(),
		"pitch": camera.get_pitch_degrees(),
		"elevation": camera.get_elevation(),
		"fov": camera.fov,
		"size": camera.size,
		"near": camera.near,
		"far": camera.far,
	}


func _check_restored(camera: RTSCamera3D, saved: Dictionary, label: String) -> void:
	check_eq(camera.projection, int(saved["projection"]), label + ": projection")
	check_true(camera.global_transform.is_equal_approx(saved["transform"] as Transform3D), label + ": transform")
	check_true(camera.get_focus().is_equal_approx(saved["focus"] as Vector3), label + ": focus")
	check_almost(camera.get_yaw_degrees(), float(saved["yaw"]), 0.001, label + ": yaw")
	check_almost(camera.get_pitch_degrees(), float(saved["pitch"]), 0.001, label + ": pitch")
	check_almost(camera.get_elevation(), float(saved["elevation"]), 0.001, label + ": elevation")
	check_almost(camera.fov, float(saved["fov"]), 0.001, label + ": fov")
	check_almost(camera.size, float(saved["size"]), 0.001, label + ": size")
	check_almost(camera.near, float(saved["near"]), 0.001, label + ": near")
	check_almost(camera.far, float(saved["far"]), 0.001, label + ": far")


func _north_up(camera: RTSCamera3D) -> bool:
	var basis := camera.global_transform.basis
	return basis.x.is_equal_approx(Vector3.RIGHT) \
		and basis.y.is_equal_approx(Vector3(0.0, 0.0, -1.0)) \
		and basis.z.is_equal_approx(Vector3.UP) \
		and (-basis.z).is_equal_approx(Vector3.DOWN)


func test_ortho_round_trip_three_zooms_and_aspects() -> void:
	for aspect: Vector2i in [Vector2i(1280, 720), Vector2i(1024, 768)]:
		var rig := _rig(aspect)
		if rig.is_empty():
			check_true(false, "scene tree root exists")
			return
		var camera := rig["camera"] as RTSCamera3D
		var controller := rig["controller"] as PlanController
		var saved := _snapshot_camera(camera)
		var tool := PlanTool.new()
		check_true(ToolService.activate_tool(tool), "%s: enter Roads" % aspect)
		check_true(camera.is_road_plan_view(), "%s: camera owns the plan view" % aspect)
		check_true(controller.is_road_plan_view(), "%s: controller observes the plan" % aspect)
		check_false(controller.is_road_plan_inspecting(), "%s: starts overhead" % aspect)
		check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "%s: true orthographic" % aspect)
		check_true(_north_up(camera), "%s: north -Z up and right +X" % aspect)
		var viewport := rig["viewport"] as SubViewport
		check_eq(viewport.size, aspect, "%s: viewport keeps its aspect" % aspect)

		var size := Vector2(aspect)
		for zoom_step: int in [0, 1, 2]:
			if zoom_step == 1:
				camera.plan_zoom_at(0.65, size * 0.5)
			elif zoom_step == 2:
				camera.plan_zoom_at(1.55, size * 0.5)
			check_true(_north_up(camera), "%s: zoom %d keeps screen-up stable" % [aspect, zoom_step])
			var screen := camera.unproject_position(PICK_POINT)
			check_true(Rect2(Vector2.ZERO, size).has_point(screen), "%s: zoom %d projects inside the view" % [aspect, zoom_step])
			var hit := controller._ground_hit(screen)
			check_true(bool(hit.get("hit", false)), "%s: zoom %d ground pick hits" % [aspect, zoom_step])
			var at: Vector3 = hit.get("position", Vector3.INF)
			check_almost(at.x, PICK_POINT.x, 0.05, "%s: zoom %d X round trip" % [aspect, zoom_step])
			check_almost(at.z, PICK_POINT.z, 0.05, "%s: zoom %d Z round trip" % [aspect, zoom_step])

		# Cursor-centred zoom: the ground point under the pointer stays under it.
		var cursor := size * Vector2(0.32, 0.28)
		var before_hit := controller._ground_hit(cursor)
		check_true(bool(before_hit.get("hit", false)), "%s: cursor anchor hits" % aspect)
		var before_anchor: Vector3 = before_hit.get("position", Vector3.INF)
		camera.plan_zoom_at(0.8, cursor)
		var after_hit := controller._ground_hit(cursor)
		check_true(bool(after_hit.get("hit", false)), "%s: cursor anchor hits after zoom" % aspect)
		var after_anchor: Vector3 = after_hit.get("position", Vector3.INF)
		check_almost(after_anchor.x, before_anchor.x, 0.05, "%s: cursor X held" % aspect)
		check_almost(after_anchor.z, before_anchor.z, 0.05, "%s: cursor Z held" % aspect)

		# Clamped pan and zoom limits.
		camera.drag_pan_at(Vector2.ZERO, Vector2(200000.0, 200000.0))
		var limit := GridManager.get_bounds().end.x + RTSCamera3D.BOUNDS_MARGIN
		check_true(absf(camera.get_plan_focus().x) <= limit + 0.001, "%s: pan clamps X" % aspect)
		check_true(absf(camera.get_plan_focus().z) <= limit + 0.001, "%s: pan clamps Z" % aspect)
		for step in 8:
			camera.plan_zoom_at(0.5, size * 0.5)
		check_almost(camera.get_plan_size(), RTSCamera3D.PLAN_MIN_SIZE, 0.001, "%s: minimum zoom" % aspect)
		for step in 12:
			camera.plan_zoom_at(2.0, size * 0.5)
		check_almost(camera.get_plan_size(), RTSCamera3D.PLAN_MAX_SIZE, 0.001, "%s: maximum zoom" % aspect)
		check_true(_north_up(camera), "%s: pan and zoom keep the map orientation" % aspect)

		check_true(ToolService.road_plan_intent(&"discard"), "%s: discard" % aspect)
		check_false(camera.is_road_plan_view(), "%s: plan view closed" % aspect)
		_check_restored(camera, saved, "%s: exit restore" % aspect)
		check_eq(ToolService.road_plan_snapshot(), {}, "%s: no snapshot outside Roads" % aspect)
		_drop(rig, tool)


func test_inspect_is_navigation_only_and_returns() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as PlanController
	var saved := _snapshot_camera(camera)
	var tool := PlanTool.new()
	ToolService.activate_tool(tool)
	var middle := Vector2(VIEW) * 0.5
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, middle))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, middle))
	check_eq(tool.pointer_calls, 2, "overhead press and release reach the road tool")

	var map_transform := camera.global_transform
	var map_size := camera.get_plan_size()
	var map_focus := camera.get_plan_focus()
	check_true(ToolService.road_plan_intent(&"inspect"), "toggle inspect on")
	check_true(camera.is_road_plan_inspecting(), "camera enters inspection")
	check_true(controller.is_road_plan_inspecting(), "controller enters inspection")
	check_eq(camera.projection, Camera3D.PROJECTION_PERSPECTIVE, "inspection is perspective")
	check_true(camera.global_transform.is_equal_approx(saved["transform"] as Transform3D), "inspection opens the saved 3D view")

	# Left drag pans in inspection, never draws.
	var start := middle
	var finish := middle + Vector2(120.0, 40.0)
	var focus_before := camera.get_focus()
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, start, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_motion(start, finish, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, finish))
	camera.snap_to_target()
	check_eq(tool.pointer_calls, 2, "inspection drag never reaches the road tool")
	check_true(not camera.get_focus().is_equal_approx(focus_before), "inspection drag pans the camera")

	# A HUD panel owns the drag: no pan, no draw, even while inspecting.
	controller.over_hud = true
	var hud_focus := camera.get_focus()
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, start, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_motion(start, finish, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, finish))
	camera.snap_to_target()
	check_true(camera.get_focus().is_equal_approx(hud_focus), "HUD drag does not pan")
	check_eq(tool.pointer_calls, 2, "HUD drag does not draw")
	controller.over_hud = false

	# Keys in inspection do not reach the tool; Backspace does not undo there.
	controller._unhandled_input(_key(KEY_BACKSPACE))
	controller._unhandled_input(_key(KEY_M))
	check_eq(tool.undos, 0, "Backspace waits for the map view")
	check_eq(tool.key_calls, 0, "tool keys stand down in inspection")

	# Esc cancels the pan first, then returns to the map with the draft intact.
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, start, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_motion(start, finish, MOUSE_BUTTON_MASK_LEFT))
	check_true(controller.has_held_gesture(), "inspect pan is held")
	controller._unhandled_input(_key(KEY_ESCAPE))
	check_false(controller.has_held_gesture(), "first Esc ends the held pan")
	check_true(camera.is_road_plan_inspecting(), "still inspecting after the gesture cancel")
	controller._unhandled_input(_key(KEY_ESCAPE))
	check_false(camera.is_road_plan_inspecting(), "second Esc returns to the map")
	check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "back to orthographic")
	check_true(camera.global_transform.is_equal_approx(map_transform), "map transform preserved")
	check_almost(camera.get_plan_size(), map_size, 0.001, "map zoom preserved")
	check_true(camera.get_plan_focus().is_equal_approx(map_focus), "map focus preserved")
	check_true(bool(ToolService.road_plan_snapshot().get("dirty", false)), "draft survives inspection")

	# Toggling inspect off directly returns to the same top-down state.
	check_true(ToolService.road_plan_intent(&"inspect"), "inspect on again")
	check_eq(camera.projection, Camera3D.PROJECTION_PERSPECTIVE, "second inspection")
	check_true(ToolService.road_plan_intent(&"inspect"), "inspect off again")
	check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "toggled back overhead")
	check_true(camera.global_transform.is_equal_approx(map_transform), "overhead after toggle")

	check_true(ToolService.road_plan_intent(&"discard"), "discard")
	_check_restored(camera, saved, "exit after inspection")
	_drop(rig, tool)


func test_dirty_switch_repeats_and_restores_once() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as PlanController
	var saved := _snapshot_camera(camera)
	var tool := PlanTool.new()
	var other := RelayTool.new()
	check_true(ToolService.activate_tool(tool), "enter Roads")
	check_eq(tool.entries, 1, "one session begun")
	check_true(camera.is_road_plan_view(), "camera in plan view")
	check_false(ToolService.activate_tool(other), "dirty draft defers the switch")
	check_true(bool(ToolService.road_plan_snapshot().get("exit_pending", false)), "asks first")
	check_true(camera.is_road_plan_view(), "camera waits on the dirty decision")
	check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "still overhead while asking")
	check_true(ToolService.road_plan_intent(&"keep"), "keep editing")
	check_true(camera.is_road_plan_view(), "keep keeps the map view")
	check_false(ToolService.activate_tool(other), "switch is asked again")
	check_true(ToolService.road_plan_intent(&"discard"), "discard then switch")
	check_true(ToolService.get_active_tool() == other, "switch completes")
	check_false(camera.is_road_plan_view(), "camera leaves the plan view")
	_check_restored(camera, saved, "switch restore")

	# Repeated entry: each exit restores the same original view, no drift.
	for cycle in 2:
		tool.dirty = false
		check_true(ToolService.activate_tool(tool), "cycle %d enter" % cycle)
		check_eq(tool.entries, 2 + cycle, "cycle %d new session" % cycle)
		check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "cycle %d orthographic" % cycle)
		check_true(_north_up(camera), "cycle %d north up" % cycle)
		camera.plan_zoom_at(0.8, Vector2(VIEW) * 0.5)
		camera.drag_pan_at(Vector2.ZERO, Vector2(40.0, -25.0))
		check_true(ToolService.road_plan_intent(&"exit"), "cycle %d exit" % cycle)
		check_false(camera.is_road_plan_view(), "cycle %d plan closed" % cycle)
		_check_restored(camera, saved, "cycle %d restore" % cycle)
		check_false(controller.has_held_gesture(), "cycle %d no held gesture" % cycle)
	other.free()
	_drop(rig, tool)


func test_focus_loss_modal_and_pan_do_not_stick() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as PlanController
	var saved := _snapshot_camera(camera)
	var tool := PlanTool.new()
	tool.dirty = false
	ToolService.activate_tool(tool)

	# WASD pans the map north (-Z) and stays clamped.
	var start_focus := camera.get_plan_focus()
	Input.action_press(&"camera_pan_forward")
	for frame in 6:
		camera._process(0.1)
	Input.action_release(&"camera_pan_forward")
	check_true(camera.get_plan_focus().z < start_focus.z, "forward pans north")
	check_almost(camera.get_plan_focus().x, start_focus.x, 0.001, "forward keeps X")
	check_true(_north_up(camera), "poll pan keeps north up")

	# Right-drag pan, interrupted by focus loss: release is swallowed, no stuck pan.
	var from := Vector2(640.0, 360.0)
	var focus_before_drag := camera.get_plan_focus()
	controller._unhandled_input(_button(MOUSE_BUTTON_RIGHT, true, from, MOUSE_BUTTON_MASK_RIGHT))
	var mid := from + Vector2(60.0, 0.0)
	controller._unhandled_input(_motion(from, mid, MOUSE_BUTTON_MASK_RIGHT))
	check_true(controller.has_held_gesture(), "right drag is held")
	var panned := camera.get_plan_focus()
	check_true(not panned.is_equal_approx(focus_before_drag), "right drag pans")
	get_tree_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check_false(controller.has_held_gesture(), "focus loss ends the drag")
	check_false(camera.is_capturing(), "focus loss releases the camera")
	controller._unhandled_input(_motion(mid, mid + Vector2(90.0, 30.0), 0))
	controller._unhandled_input(_button(MOUSE_BUTTON_RIGHT, false, mid + Vector2(90.0, 30.0)))
	camera._process(0.1)
	check_true(camera.get_plan_focus().is_equal_approx(panned), "late motion does not pan")
	check_true(camera.is_road_plan_view(), "plan view survives focus loss")

	# Modal owns input: held WASD, pointer presses and wheel do nothing.
	var before_modal := tool.pointer_calls
	GameState.play_state = GameState.PlayState.MODAL
	var modal_focus := camera.get_plan_focus()
	var modal_size := camera.get_plan_size()
	Input.action_press(&"camera_pan_right")
	for frame in 4:
		camera._process(0.1)
	Input.action_release(&"camera_pan_right")
	camera._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(500.0, 300.0), MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(500.0, 300.0), MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(500.0, 300.0)))
	controller._process(0.016)
	check_eq(tool.pointer_calls, before_modal, "no draw behind a modal")
	check_true(camera.get_plan_focus().is_equal_approx(modal_focus), "no pan behind a modal")
	check_almost(camera.get_plan_size(), modal_size, 0.001, "no zoom behind a modal")
	GameState.play_state = GameState.PlayState.PLAYING
	camera._process(0.016)
	check_true(camera.is_road_plan_view(), "modal close keeps the plan map")
	check_true(_north_up(camera), "modal close keeps north up")
	check_eq(camera.projection, Camera3D.PROJECTION_ORTHOGONAL, "modal close keeps orthographic")
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(500.0, 300.0), MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(500.0, 300.0)))
	check_eq(tool.pointer_calls, before_modal + 2, "drawing resumes once after the modal closes")

	# Wheel zoom in the map keeps the cursor anchor and never rotates the view.
	var cursor := Vector2(700.0, 260.0)
	var before := controller._ground_hit(cursor)
	var event := _button(MOUSE_BUTTON_WHEEL_UP, true, cursor)
	camera._unhandled_input(event)
	var after := controller._ground_hit(cursor)
	check_true(bool(before.get("hit", false)) and bool(after.get("hit", false)), "wheel anchor hit")
	var anchor_a: Vector3 = before.get("position", Vector3.INF)
	var anchor_b: Vector3 = after.get("position", Vector3.INF)
	check_almost(anchor_a.x, anchor_b.x, 0.05, "wheel keeps cursor X")
	check_almost(anchor_a.z, anchor_b.z, 0.05, "wheel keeps cursor Z")
	check_true(_north_up(camera), "wheel keeps north up")

	check_true(ToolService.road_plan_intent(&"exit"), "clean exit")
	_check_restored(camera, saved, "restore after focus and modal")
	_drop(rig, tool)


func test_backspace_undo_ownership() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as PlanController
	var tool := PlanTool.new()
	ToolService.activate_tool(tool)
	controller._unhandled_input(_key(KEY_BACKSPACE))
	check_eq(tool.undos, 1, "Backspace undoes the draft stroke")
	check_eq(tool.key_calls, 0, "Backspace never reaches the tool")
	check_true(camera.is_road_plan_view(), "Backspace keeps the plan view")

	# A held gesture owns the gesture first.
	tool.armed = true
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(600.0, 360.0), MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_key(KEY_BACKSPACE))
	check_eq(tool.undos, 1, "no undo mid-gesture")
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(600.0, 360.0)))
	tool.armed = false

	# HUD or text keyboard focus takes Backspace away from the canvas.
	var root := get_tree_root()
	var edit := LineEdit.new()
	edit.size = Vector2(200.0, 30.0)
	root.add_child(edit)
	edit.grab_focus()
	var focused := root.gui_get_focus_owner()
	check_true(focused == edit, "text field takes keyboard focus")
	controller._unhandled_input(_key(KEY_BACKSPACE))
	check_eq(tool.undos, 1, "a focused text field keeps Backspace")
	edit.release_focus()
	root.remove_child(edit)
	edit.free()
	controller._unhandled_input(_key(KEY_BACKSPACE))
	check_eq(tool.undos, 2, "canvas focus restores Backspace undo")

	ToolService.road_plan_intent(&"discard")
	_drop(rig, tool)
