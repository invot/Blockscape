extends "res://tests/TestCase.gd"
## BM1.3: pointer anchoring, held-gesture cancelling (CR-092), framing and planner Del.
## Events go through a real SubViewportContainer where the route matters. Real OS focus
## loss is not reachable headlessly: the engine notification stands in for it.

const VIEW := Vector2i(1280, 720)
const PIXEL := 0.75


class StrokeTool extends ToolBase:
	var armed := false
	var multi_click := false
	var commits := 0
	var cancels := 0

	func _init() -> void:
		tool_id = &"bm13_stroke"

	func handle_pointer(event: InputEvent, _hit: Dictionary) -> bool:
		var button := event as InputEventMouseButton
		if button == null or button.button_index != MOUSE_BUTTON_LEFT:
			return armed
		if button.pressed:
			armed = true
		elif armed and not multi_click:
			armed = false
			commits += 1
		return true

	func cancel() -> void:
		armed = false
		cancels += 1

	func is_armed() -> bool:
		return armed


class PlannerModule extends RefCounted:
	var held := false
	var points := 0

	func get_draft_count() -> int:
		return points

	func is_gesture_open() -> bool:
		return held or points > 0

	func cancel() -> void:
		held = false
		points = 0


class PlannerSession extends RefCounted:
	var modules: Array = [PlannerModule.new()]
	var escapes := 0
	var gestures := 0

	func get_modules() -> Array:
		return modules

	func cancel_gesture() -> bool:
		gestures += 1
		return false

	func cancel() -> void:
		escapes += 1


func _rig(view: Vector2i = VIEW) -> Dictionary:
	ToolService.deactivate()
	SelectionService.clear_selection()
	var host := SubViewportContainer.new()
	host.stretch = true
	host.size = Vector2(view)
	get_tree_root().add_child(host)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	host.add_child(viewport)
	var camera := RTSCamera3D.new()
	camera.fov = 65.0
	camera.edge_pan_enabled = false
	viewport.add_child(camera)
	camera.current = true
	camera.set_view(Vector3(10, 0, 20), 30.0, 60.0, 100.0)
	var controller := InteractionController.new()
	viewport.add_child(controller)
	return {"host": host, "viewport": viewport, "camera": camera, "controller": controller}


func _drop(rig: Dictionary) -> void:
	ToolService.deactivate()
	SelectionService.clear_selection()
	GameState.play_state = GameState.PlayState.PLAYING
	(rig["host"] as Node).free()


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


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


func _ground(camera: Camera3D, at: Vector2) -> Vector3:
	return TerrainService.raycast_ground(
		camera.project_ray_origin(at), camera.project_ray_normal(at), 4000.0
	).get("position", Vector3.INF)


func _stroke_tool() -> StrokeTool:
	var tool := StrokeTool.new()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	return tool


# --- anchoring ---------------------------------------------------------------

func test_wheel_zoom_keeps_the_ground_under_the_pointer_at_three_zoom_levels() -> void:
	var rig := _rig()
	var camera: RTSCamera3D = rig["camera"]
	var at := Vector2(900, 480)
	for elevation: float in [25.0, 100.0, 220.0]:
		for wheel: int in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			camera.set_view(Vector3(10, 0, 20), 30.0, 60.0, elevation)
			var held := _ground(camera, at)
			camera._unhandled_input(_button(wheel, true, at))
			camera._unhandled_input(_button(wheel, true, at))
			for frame in 4:
				camera._process(1.0 / 60.0)
				check_true(camera.unproject_position(held).distance_to(at) < PIXEL,
						"the anchor holds while the zoom settles from %d m" % int(elevation))
			camera.snap_to_target()
			check_true(camera.unproject_position(held).distance_to(at) < PIXEL,
					"and when it has settled from %d m" % int(elevation))
			check_true(not is_equal_approx(camera.get_elevation(), elevation), "the wheel did zoom")
	_drop(rig)


func test_centre_zoom_and_sky_fall_back_to_the_focus() -> void:
	var rig := _rig()
	var camera: RTSCamera3D = rig["camera"]
	camera._on_setting_changed(&"controls/zoom_to_cursor", false)
	camera.zoom_by_at(0.88, Vector2(900, 480))
	camera.snap_to_target()
	check_true(camera.get_focus().is_equal_approx(Vector3(10, 0, 20)), "a centre zoom keeps the focus")
	camera._on_setting_changed(&"controls/zoom_to_cursor", true)
	camera.set_view(Vector3(10, 0, 20), 30.0, 25.0, 100.0)
	camera.zoom_by_at(0.88, Vector2(640, 0))
	camera.snap_to_target()
	check_true(camera.get_focus().is_equal_approx(Vector3(10, 0, 20)), "over the sky the centre is the pivot")
	check_almost(camera.get_elevation(), 88.0, 0.01, "and the zoom still happens")
	_drop(rig)


func test_pan_holds_the_grabbed_ground_at_three_zooms_and_any_view_size() -> void:
	for view: Vector2i in [VIEW, Vector2i(853, 480), Vector2i(1920, 1080)]:
		var rig := _rig(view)
		var camera: RTSCamera3D = rig["camera"]
		var controller: InteractionController = rig["controller"]
		var from := Vector2(view) * Vector2(0.4, 0.6)
		var to := Vector2(view) * Vector2(0.55, 0.7)
		var middle := from.lerp(to, 0.3)
		for elevation: float in [25.0, 100.0, 220.0]:
			for index: int in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
				camera.set_view(Vector3(10, 0, 20), 30.0, 60.0, elevation)
				var held := _ground(camera, from)
				controller._unhandled_input(_button(index, true, from))
				controller._unhandled_input(_motion(from, middle))
				controller._unhandled_input(_motion(middle, to))
				controller._unhandled_input(_button(index, false, to))
				camera.snap_to_target()
				check_true(camera.unproject_position(held).distance_to(to) < PIXEL,
						"button %d holds the ground at %d m in %s" % [index, int(elevation), view])
				check_false(controller.has_held_gesture(), "the release ends the pan")
		_drop(rig)


func test_orbit_pivots() -> void:
	var rig := _rig()
	var camera: RTSCamera3D = rig["camera"]
	var at := Vector2(800, 450)
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true, at))
	camera._unhandled_input(_motion(at, at + Vector2(80, 20)))
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, false, at))
	camera.snap_to_target()
	check_true(camera.get_focus().is_equal_approx(Vector3(10, 0, 20)), "the centre is the default pivot")
	check_almost(camera.get_yaw_degrees(), 10.0, 0.01, "0.25 degrees a pixel")
	check_almost(camera.get_pitch_degrees(), 65.0, 0.01, "on both axes")

	camera._on_setting_changed(&"controls/orbit_cursor", true)
	camera.set_view(Vector3(10, 0, 20), 30.0, 60.0, 100.0)
	var held := _ground(camera, at)
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true, at))
	camera._unhandled_input(_motion(at, at + Vector2(80, 20)))
	for frame in 4:
		camera._process(1.0 / 60.0)
		check_true(camera.unproject_position(held).distance_to(at) < PIXEL, "the cursor pivot stays put")
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, false, at))
	camera.snap_to_target()
	check_true(camera.unproject_position(held).distance_to(at) < PIXEL, "to the end")
	check_almost(camera.get_yaw_degrees(), 10.0, 0.01, "with the same sensitivity")
	_drop(rig)


# --- held gestures -----------------------------------------------------------

func test_lost_focus_rolls_a_stroke_back_and_swallows_the_late_release() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var tool := _stroke_tool()
	var reasons: Array = []
	controller.gesture_cancelled.connect(func(reason: StringName) -> void: reasons.append(reason))
	for what: int in [Node.NOTIFICATION_APPLICATION_FOCUS_OUT, Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		tool.cancels = 0
		controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(600, 400)))
		controller._unhandled_input(_motion(Vector2(600, 400), Vector2(660, 430)))
		check_true(controller.has_held_gesture(), "the stroke is held")
		get_tree_root().propagate_notification(what)
		check_eq(tool.cancels, 1, "focus loss cancels the stroke once")
		check_false(controller.is_stroke_active(), "no stroke is left")
		controller._unhandled_input(_motion(Vector2(660, 430), Vector2(700, 430)))
		controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(700, 430)))
		check_eq(tool.commits, 0, "the late release places nothing")
	check_eq(reasons, [&"focus_lost", &"focus_lost"], "one signal per cancel, with its reason")
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(600, 400)))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(600, 400)))
	check_eq(tool.commits, 1, "the next click works at once")
	_drop(rig)
	tool.free()


func test_click_move_click_drafts_survive_focus_loss() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var tool := _stroke_tool()
	tool.multi_click = true
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(600, 400)))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, Vector2(600, 400)))
	controller.cancel_gesture(&"focus_lost")
	check_true(tool.armed, "nothing is held, so the draft stays")
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, Vector2(700, 400)))
	controller.cancel_gesture(&"focus_lost")
	check_true(tool.armed, "a later held click does not drop the earlier points")
	_drop(rig)
	tool.free()


func test_captures_end_on_focus_loss_modal_blocked_view_and_mode_change() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var camera: RTSCamera3D = rig["camera"]
	var viewport: SubViewport = rig["viewport"]
	var from := Vector2(600, 400)
	var mode_before: int = GameState.mode
	for trigger: String in ["focus", "modal", "blocked", "mode"]:
		for index: int in [MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_LEFT]:
			var receiver: Node = camera if index == MOUSE_BUTTON_MIDDLE else controller
			receiver._unhandled_input(_button(index, true, from))
			receiver._unhandled_input(_motion(from, from + Vector2(40, 0)))
			check_true(controller.has_held_gesture(), "%s: button %d is held" % [trigger, index])
			match trigger:
				"focus":
					get_tree_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
				"modal":
					GameState.play_state = GameState.PlayState.MODAL
					controller._process(0.016)
					GameState.play_state = GameState.PlayState.PLAYING
				"blocked":
					viewport.gui_disable_input = true
					controller._process(0.016)
					viewport.gui_disable_input = false
				"mode":
					EventBus.ui_mode_changed.emit(GameState.get_mode_name())
			check_false(controller.has_held_gesture(), "%s ends button %d" % [trigger, index])
			camera.snap_to_target()
			var focus := camera.get_focus()
			var yaw := camera.get_yaw_degrees()
			camera._unhandled_input(_motion(from, from + Vector2(90, 30)))
			controller._unhandled_input(_motion(from, from + Vector2(90, 30)))
			camera.snap_to_target()
			check_true(camera.get_focus().is_equal_approx(focus), "%s: bare motion does not pan" % trigger)
			check_almost(camera.get_yaw_degrees(), yaw, 0.001, "%s: or turn the view" % trigger)
	check_eq(GameState.mode, mode_before, "the test left the mode alone")
	_drop(rig)


func test_motion_without_the_button_ends_a_real_gesture() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var camera: RTSCamera3D = rig["camera"]
	var tool := _stroke_tool()
	var at := Vector2(600, 400)
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, at, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_motion(at, at + Vector2(20, 0), MOUSE_BUTTON_MASK_LEFT))
	check_eq(tool.cancels, 0, "the held button keeps the stroke")
	controller._unhandled_input(_motion(at, at + Vector2(40, 0), 0))
	check_eq(tool.cancels, 1, "motion without it cancels")
	check_eq(tool.commits, 0, "and commits nothing")
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true, at, MOUSE_BUTTON_MASK_MIDDLE))
	camera._unhandled_input(_motion(at, at + Vector2(20, 0), MOUSE_BUTTON_MASK_MIDDLE))
	check_true(camera.is_capturing(), "orbit is held")
	camera._unhandled_input(_motion(at, at + Vector2(40, 0), 0))
	check_false(camera.is_capturing(), "and ends the same way")
	# The real release event no longer carries its own bit: it must still commit.
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, at, MOUSE_BUTTON_MASK_LEFT))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, at, 0))
	check_eq(tool.commits, 1, "a normal release commits once")
	_drop(rig)
	tool.free()


func test_a_stale_pan_no_longer_eats_a_tool_release() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var at := Vector2(600, 400)
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, at))
	controller._unhandled_input(_motion(at, at + Vector2(40, 0)))
	controller.cancel_gesture(&"focus_lost")
	var tool := _stroke_tool()
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, at))
	controller._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, at))
	check_eq(tool.commits, 1, "the first click commits")
	check_false(tool.armed, "and nothing stays armed")
	_drop(rig)
	tool.free()


func test_escape_ends_the_held_gesture_before_the_tool() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var camera: RTSCamera3D = rig["camera"]
	var tool := _stroke_tool()
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true, Vector2(600, 400)))
	controller._unhandled_input(_key(KEY_ESCAPE))
	check_false(camera.is_capturing(), "Esc ends the orbit")
	check_true(ToolService.get_active_tool() == tool, "and keeps the tool")
	controller._unhandled_input(_key(KEY_ESCAPE))
	check_true(ToolService.get_active_tool() == null, "the next Esc puts it away")
	_drop(rig)
	tool.free()


func test_the_planner_keeps_corners_and_never_steps_back_on_focus_loss() -> void:
	var saved: Object = ServiceLocator.get_service(&"community_planner")
	var session := PlannerSession.new()
	ServiceLocator.register(&"community_planner", session)
	var tool := StrokeTool.new()
	tool.tool_id = &"community_planner"
	var module: PlannerModule = session.modules[0]
	module.held = true
	GestureRollback.roll_back(tool, true)
	check_false(module.held, "a press that never moved is dropped")
	check_eq(session.escapes, 0, "without walking the Esc cascade")
	module.points = 2
	GestureRollback.roll_back(tool, true)
	check_eq(module.points, 2, "placed corners stay")
	check_eq(tool.cancels, 0, "the tool itself is not cancelled")
	ServiceLocator.unregister(&"community_planner", session)
	if saved != null:
		ServiceLocator.register(&"community_planner", saved)
	tool.free()


# --- the HUD and text fields -------------------------------------------------

func test_release_over_a_toolbar_commits_once_and_presses_no_button() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var root := get_tree_root()
	var bar := Button.new()
	bar.position = Vector2(400, 0)
	bar.size = Vector2(400, 60)
	root.add_child(bar)
	var presses := [0]
	bar.pressed.connect(func() -> void: presses[0] += 1)
	var tool := _stroke_tool()
	var on_map := Vector2(600, 400)
	var on_bar := Vector2(600, 30)
	root.push_input(_motion(on_map, on_map), true)
	root.push_input(_button(MOUSE_BUTTON_LEFT, true, on_map, MOUSE_BUTTON_MASK_LEFT), true)
	check_true(controller.has_held_gesture(), "the press reached the map through the container")
	root.push_input(_motion(on_map, on_bar, MOUSE_BUTTON_MASK_LEFT), true)
	root.push_input(_button(MOUSE_BUTTON_LEFT, false, on_bar), true)
	check_eq(tool.commits, 1, "the stroke commits once")
	check_eq(presses[0], 0, "the toolbar button under the release does not fire")
	check_false(controller.has_held_gesture(), "nothing stays held")
	bar.free()
	_drop(rig)
	tool.free()


func test_typing_and_a_held_orbit_never_delete_or_move_the_view() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var camera: RTSCamera3D = rig["camera"]
	var parcel := ZoneParcel.new()
	parcel.id = &"bm13_lot"
	SelectionService.set_selection(parcel)
	var asked := [0]
	var on_action := func(action: StringName, _target: Object) -> void:
		if action == &"demolish":
			asked[0] += 1
	EventBus.action_requested.connect(on_action)
	camera._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true, Vector2(600, 400)))
	controller._unhandled_input(_key(KEY_DELETE))
	check_eq(asked[0], 0, "Del during an orbit removes nothing")
	camera.release_capture()
	var field := LineEdit.new()
	get_tree_root().add_child(field)
	field.grab_focus()
	var elevation := camera.get_elevation()
	for code: Key in [KEY_DELETE, KEY_HOME, KEY_F, KEY_Q]:
		controller._unhandled_input(_key(code))
		camera._unhandled_input(_key(code))
	camera.snap_to_target()
	check_eq(asked[0], 0, "Del in a text field removes nothing")
	check_almost(camera.get_elevation(), elevation, 0.001, "Home and F do not move the view")
	check_almost(camera.get_yaw_degrees(), 30.0, 0.001, "Q does not turn it")
	field.free()
	EventBus.action_requested.disconnect(on_action)
	_drop(rig)


# --- framing -----------------------------------------------------------------

func test_f_frames_a_selected_lot_and_home_the_working_area() -> void:
	var rig := _rig()
	var camera: RTSCamera3D = rig["camera"]
	var parcel := ZoneParcel.new()
	parcel.polygon = PackedVector2Array([
		Vector2(60, 40), Vector2(80, 40), Vector2(80, 70), Vector2(60, 70),
	])
	SelectionService.set_selection(parcel)
	camera._unhandled_input(_key(KEY_F))
	camera.snap_to_target()
	var middle := Vector3(70, TerrainService.get_height_at(70, 55), 55)
	check_true(camera.unproject_position(middle).distance_to(Vector2(VIEW) * 0.5) < 2.0,
			"F centres the selected lot")
	check_true(camera.get_elevation() < 100.0, "close enough to work on it")
	for point in parcel.polygon:
		check_true(Rect2(Vector2.ZERO, VIEW).has_point(camera.unproject_position(
				Vector3(point.x, middle.y, point.y))), "every corner is on screen")

	camera.set_working_area(Rect2(-90, -60, 40, 40))
	camera._unhandled_input(_key(KEY_HOME))
	camera.snap_to_target()
	middle = Vector3(-70, TerrainService.get_height_at(-70, -40), -40)
	check_true(camera.unproject_position(middle).distance_to(Vector2(VIEW) * 0.5) < 2.0,
			"Home centres the working area")
	camera.set_working_area(Rect2())
	SelectionService.clear_selection()
	camera._unhandled_input(_key(KEY_F))
	camera.snap_to_target()
	check_true(camera.get_focus().is_equal_approx(Vector3.ZERO), "F with no selection shows the district")
	_drop(rig)


func test_f_frames_a_road_and_a_prop() -> void:
	var prop := PropHandle.new()
	prop.position = Vector3(12, 0, -8)
	var found := FrameTarget.of(prop)
	check_true((found["area"] as Rect2).get_center().is_equal_approx(Vector2(12, -8)), "a prop is framed")
	var segment := RoadSegment.new()
	segment.control_points = PackedVector3Array([Vector3(0, 0, 0), Vector3(40, 0, 0)])
	found = FrameTarget.of(RoadInspectTarget.wrap(segment))
	check_true(not found.is_empty(), "a road is framed")
	if not found.is_empty():
		check_almost((found["area"] as Rect2).size.x, 40.0, 0.5, "from end to end")
	check_true(FrameTarget.of(null).is_empty(), "nothing selected has no place")


# --- planner Del -------------------------------------------------------------

func test_planner_del_never_reaches_the_district() -> void:
	var root := CommunityRoot.new()
	get_tree_root().add_child(root)
	var mode_before: int = GameState.mode
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(root.arm(), "the planner opens")
	check_true(root.handle_input(_key(KEY_DELETE)), "Del with nothing to delete stops at the planner")
	check_true(root.handle_input(_key(KEY_BACKSPACE)), "and so does Backspace")
	ToolService.deactivate()
	check_false(root.handle_input(_key(KEY_DELETE)), "with the planner closed Del is the district's again")
	GameState.set_mode(mode_before)
	root.free()
