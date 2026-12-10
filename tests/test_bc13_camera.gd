extends "res://tests/TestCase.gd"
## BC1.3 gates: the Studio camera maths and the Studio-only input router.
##
## Covered here: SubViewport-local ray to the selected story plane, no-hit for a
## parallel or behind-camera ray, the pointer anchor under wheel zoom, gesture
## ownership (left tool, middle orbit, right pan), GUI consumption before world
## actions, cancellation on focus loss / modal / hide / inactive, framing and the
## top/oblique presets, the stretched-viewport mapping, and the old BuildingStudio
## orbit path plus the district camera key map staying intact. The last four
## tests are the fix regressions: an auto-detected modal ends a live stroke, the
## hover helper stops at the GUI, a freed host unbinds the router, and bind()
## clears the previous session's flags.
##
## Not covered headlessly: real OS focus loss, a real mouse over a HUD panel, and
## what the router feels like in a live Studio session (BC2.1 mounts it).

const STUDIO_SCENE := "res://systems/building_editor/BuildingStudio.tscn"
const ROUTER_SOURCE := "res://systems/building_editor/StudioViewInput.gd"


## A host Control, a SubViewport camera inside it, and a bound router. The host
## may be smaller than the SubViewport: that is the stretch case the mapping must
## survive.
func _rig(host_size: Vector2 = Vector2(1280.0, 720.0), view_size: Vector2i = Vector2i(1280, 720)) -> Dictionary:
	var root := get_tree_root()
	if root == null:
		return {}
	var host := Control.new()
	host.size = host_size
	root.add_child(host)
	host.size = host_size
	var viewport := SubViewport.new()
	viewport.size = view_size
	viewport.own_world_3d = true
	host.add_child(viewport)
	var camera := StudioCamera.new()
	viewport.add_child(camera)
	camera.current = true
	camera.set_orbit(Vector3(0.0, 1.6, 0.0), StudioCamera.OBLIQUE_YAW, StudioCamera.OBLIQUE_PITCH, 20.0)
	var router := StudioViewInput.new()
	host.add_child(router)
	router.bind(host, viewport, camera)
	return {"host": host, "viewport": viewport, "camera": camera, "router": router}


func _free_rig(rig: Dictionary) -> void:
	var host := rig.get("host") as Control
	if host != null and is_instance_valid(host):
		host.free()


func _corners(bounds: AABB) -> Array:
	var points: Array = []
	for index in 8:
		points.append(bounds.get_endpoint(index))
	return points


# --- 1. ray -> story plane --------------------------------------------------


func test_ray_plane_maps_the_selected_story_plane() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput
	router.set_story_plane_y(2.8)
	check_almost(router.get_story_plane_y(), 2.8, 0.0001, "the router holds the selected story plane")

	var centre := Vector2(640.0, 360.0)
	var hit: Dictionary = router.screen_to_plane(centre)
	check_true(bool(hit.get("hit", false)), "the centre ray meets the story plane")
	check_almost(float(hit.get("plane_y", 0.0)), 2.8, 0.0001, "the hit is reported on the selected plane")
	var position: Vector3 = hit.get("position", Vector3.ZERO)
	check_almost(position.y, 2.8, 0.0001, "the hit sits on the story plane")
	var plane_point: Vector2 = hit.get("plane", Vector2.ZERO)
	check_almost(plane_point.y, position.z, 0.0001, "the plan point carries Z")
	check_true(float(hit.get("distance", 0.0)) > 0.0, "the hit is in front of the camera")
	check_eq(hit.get("normal", Vector3.ZERO), Vector3.UP, "the plane normal is up")

	var origin := camera.project_ray_origin(centre)
	var direction := camera.project_ray_normal(centre)
	var along := (position - origin).normalized()
	check_almost(along.dot(direction), 1.0, 0.0001, "the hit lies on the SubViewport camera's ray")

	var off_centre := Vector2(180.0, 610.0)
	var second: Dictionary = router.screen_to_plane(off_centre)
	check_true(bool(second.get("hit", false)), "an off-centre ray also meets the plane")
	var second_position: Vector3 = second.get("position", Vector3.ZERO)
	check_true(second_position.distance_to(position) > 0.5, "a different pointer point lands elsewhere")
	check_almost(second_position.y, 2.8, 0.0001, "the off-centre hit is on the plane too")

	router.set_story_plane_y(0.0)
	var ground: Dictionary = router.screen_to_plane(centre)
	var ground_position: Vector3 = ground.get("position", Vector3.ZERO)
	check_almost(ground_position.y, 0.0, 0.0001, "lowering the plane moves the anchor down")

	_free_rig(rig)


func test_no_hit_for_parallel_and_behind_camera_rays() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput

	# Horizontal view: the centre ray can never meet a horizontal plane.
	camera.global_position = Vector3(0.0, 5.0, 12.0)
	camera.look_at(Vector3(0.0, 5.0, 0.0), Vector3.UP)
	var parallel: Dictionary = router.screen_to_plane(Vector2(640.0, 360.0))
	check_false(bool(parallel.get("hit", true)), "a parallel ray is a miss")
	check_eq(parallel.get("reason", &""), &"parallel", "the miss names the parallel case")

	# Looking down from 5 m, a plane at 100 m is behind the ray origin.
	camera.global_position = Vector3(0.0, 5.0, 12.0)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	var behind: Dictionary = camera.screen_to_plane(Vector2(640.0, 360.0), 100.0)
	check_false(bool(behind.get("hit", true)), "a plane behind the camera is a miss")
	check_eq(behind.get("reason", &""), &"behind", "the miss names the behind case")
	check_eq(behind.get("position", Vector3.ONE), Vector3.ZERO, "a miss reports no position")

	var degenerate := camera.ray_plane_hit(Vector3.ZERO, Vector3.ZERO, 0.0)
	check_false(bool(degenerate.get("hit", true)), "a zero-length ray is a miss")
	check_eq(degenerate.get("reason", &""), &"invalid_ray", "the miss names the invalid ray")

	var loose_camera := StudioCamera.new()
	var unbound: Dictionary = loose_camera.screen_to_plane(Vector2(640.0, 360.0), 0.0)
	check_false(bool(unbound.get("hit", true)), "a camera outside a viewport has no hit")
	check_eq(unbound.get("reason", &""), &"no_viewport", "the miss names the missing viewport")
	loose_camera.free()

	var loose_router := StudioViewInput.new()
	var no_pointer: Dictionary = loose_router.get_pointer_hit()
	check_false(bool(no_pointer.get("hit", true)), "a router with no pointer has no hit")
	check_eq(no_pointer.get("reason", &""), &"no_pointer", "the miss names the missing pointer")
	var unbound_router: Dictionary = loose_router.screen_to_plane(Vector2.ZERO)
	check_eq(unbound_router.get("reason", &""), &"unbound", "an unbound router reports itself")
	loose_router.free()

	_free_rig(rig)


# --- 2. anchor-preserving zoom ---------------------------------------------


func test_zoom_keeps_the_pointer_anchor_on_the_story_plane() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput
	router.set_story_plane_y(2.8)
	var pointer := Vector2(320.0, 470.0)
	var before: Dictionary = router.screen_to_plane(pointer)
	check_true(bool(before.get("hit", false)), "the anchor starts on the plane")
	var before_position: Vector3 = before.get("position", Vector3.ZERO)

	var distance_before := camera.orbit_distance
	check_true(camera.zoom_by_at(0.5, pointer, 2.8), "the wheel moves the camera")
	check_almost(camera.orbit_distance, distance_before * 0.5, 0.0001, "the wheel halves the orbit distance")
	var zoomed_in: Dictionary = router.screen_to_plane(pointer)
	check_true(bool(zoomed_in.get("hit", false)), "the anchor survives zooming in")
	var in_position: Vector3 = zoomed_in.get("position", Vector3.ZERO)
	check_almost(in_position.x, before_position.x, 0.002, "zooming in keeps the anchor X")
	check_almost(in_position.z, before_position.z, 0.002, "zooming in keeps the anchor Z")

	check_true(camera.zoom_by_at(1.8, pointer, 2.8), "the wheel zooms back out")
	var zoomed_out: Dictionary = router.screen_to_plane(pointer)
	var out_position: Vector3 = zoomed_out.get("position", Vector3.ZERO)
	check_almost(out_position.x, before_position.x, 0.002, "zooming out keeps the anchor X")
	check_almost(out_position.z, before_position.z, 0.002, "zooming out keeps the anchor Z")

	camera.set_orbit(camera.target, camera.yaw, camera.pitch, StudioCamera.MAX_DISTANCE)
	check_false(camera.zoom_by_at(2.0, pointer, 2.8), "a clamped wheel changes nothing")
	check_almost(camera.orbit_distance, StudioCamera.MAX_DISTANCE, 0.0001, "the distance stays clamped")

	camera.set_orbit(Vector3(0.0, 1.6, 0.0), StudioCamera.OBLIQUE_YAW, StudioCamera.OBLIQUE_PITCH, 20.0)
	var wheel_before: Dictionary = router.screen_to_plane(pointer)
	var wheel_before_position: Vector3 = wheel_before.get("position", Vector3.ZERO)
	check_true(router.handle_wheel(1, pointer), "the router claims a wheel notch")
	var wheel_after: Dictionary = router.screen_to_plane(pointer)
	var wheel_after_position: Vector3 = wheel_after.get("position", Vector3.ZERO)
	check_almost(wheel_after_position.x, wheel_before_position.x, 0.002, "the router wheel keeps the anchor X")
	check_almost(wheel_after_position.z, wheel_before_position.z, 0.002, "the router wheel keeps the anchor Z")

	_free_rig(rig)


# --- 3. gesture ownership ---------------------------------------------------


func test_left_is_a_tool_gesture_and_middle_or_right_move_the_camera() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput
	var phases: Array = []
	var hits: Array = []
	var collector := func(phase: int, hit: Dictionary, _pos: Vector2) -> void:
		phases.append(phase)
		hits.append(hit)
	router.tool_gesture.connect(collector)
	var cancellations: Array = []
	router.capture_cancelled.connect(func(reason: StringName, tool: bool) -> void:
		cancellations.append({"reason": reason, "tool": tool}))

	var yaw_before := camera.yaw
	var pitch_before := camera.pitch
	var distance_before := camera.orbit_distance
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "left press is claimed")
	check_eq(router.get_capture(), StudioViewInput.Capture.TOOL, "left owns a tool capture")
	check_true(router.is_capturing(), "the router reports the capture")
	check_eq(phases.size(), 1, "one gesture press")
	check_eq(phases[0], StudioViewInput.ToolPhase.PRESS, "the phase is press")
	var first_hit: Dictionary = hits[0]
	check_true(bool(first_hit.get("hit", false)), "the press carries a plane hit")

	router.handle_pointer_motion(Vector2(700.0, 380.0), Vector2(60.0, 20.0))
	check_eq(phases.size(), 2, "motion drags the same gesture")
	check_eq(phases[1], StudioViewInput.ToolPhase.DRAG, "the phase is drag")
	check_almost(camera.yaw, yaw_before, 0.000001, "left drag never orbits")
	check_almost(camera.pitch, pitch_before, 0.000001, "left drag never pitches")
	check_almost(camera.orbit_distance, distance_before, 0.000001, "left drag never zooms")

	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(700.0, 380.0)), "left release is claimed")
	check_eq(phases.size(), 3, "one gesture release")
	check_eq(phases[2], StudioViewInput.ToolPhase.RELEASE, "the phase is release")
	check_false(router.is_capturing(), "the release ends the capture")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(700.0, 380.0)), "a stray release is ignored")
	check_eq(phases.size(), 3, "the stray release added no gesture")

	check_true(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0)), "middle press is claimed")
	check_eq(router.get_capture(), StudioViewInput.Capture.ORBIT, "middle owns the orbit")
	router.handle_pointer_motion(Vector2(680.0, 360.0), Vector2(40.0, 0.0))
	check_true(absf(camera.yaw - yaw_before) > 0.1, "middle drag orbits the camera")
	check_eq(phases.size(), 3, "orbit emits no tool gesture")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, false, Vector2(680.0, 360.0)), "middle release is claimed")
	check_false(router.is_capturing(), "the orbit ends on release")

	var target_before := camera.target
	var yaw_before_pan := camera.yaw
	check_true(router.handle_pointer_button(MOUSE_BUTTON_RIGHT, true, Vector2(600.0, 320.0)), "right press is claimed")
	check_eq(router.get_capture(), StudioViewInput.Capture.PAN, "right owns the pan")
	router.handle_pointer_motion(Vector2(700.0, 320.0), Vector2(100.0, 0.0))
	check_true(camera.target.distance_to(target_before) > 0.5, "right drag pans the target")
	check_almost(camera.yaw, yaw_before_pan, 0.000001, "pan does not rotate")
	check_eq(phases.size(), 3, "pan emits no tool gesture")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_RIGHT, false, Vector2(700.0, 320.0)), "right release is claimed")
	check_false(router.is_capturing(), "the pan ends on release")
	check_eq(cancellations.size(), 0, "clean gestures never report a cancellation")

	# A second button interrupts a live tool stroke: one owner at a time.
	router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(500.0, 300.0))
	check_true(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(500.0, 300.0)), "middle interrupts a stroke")
	check_eq(router.get_capture(), StudioViewInput.Capture.ORBIT, "the camera owns the pointer")
	check_eq(cancellations.size(), 1, "the interrupted stroke is cancelled")
	check_eq(cancellations[0].get("reason", &""), &"interrupted", "the cancellation names the interruption")
	check_true(bool(cancellations[0].get("tool", false)), "the cancelled capture was a tool stroke")
	router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, false, Vector2(500.0, 300.0))
	check_false(router.is_capturing(), "the interrupting orbit still releases")

	router.tool_gesture.disconnect(collector)
	_free_rig(rig)


func test_gui_consumption_wins_before_world_actions() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var gestures: Array = []
	router.tool_gesture.connect(func(_phase: int, _hit: Dictionary, _pos: Vector2) -> void:
		gestures.append(1))

	router.set_gui_blocked(true)
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a blocked press is refused")
	check_false(router.is_capturing(), "a blocked press starts nothing")
	check_eq(gestures.size(), 0, "a blocked press emits no gesture")
	check_false(router.handle_wheel(1, Vector2(640.0, 360.0)), "a blocked wheel is refused")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0)), "a blocked middle press is refused")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_RIGHT, true, Vector2(640.0, 360.0)), "a blocked right press is refused")

	router.set_gui_blocked(false)
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(2000.0, 2000.0)), "a press outside the view is refused")
	check_false(router.is_capturing(), "an outside press starts nothing")
	check_eq(gestures.size(), 0, "an outside press emits no gesture")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "an inside press is claimed")
	check_eq(gestures.size(), 1, "the inside press emits one gesture")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0)), "the inside release is claimed")
	check_false(router.is_capturing(), "the fixture ends clean")

	_free_rig(rig)


# --- 4. cancellation --------------------------------------------------------


func test_capture_cancels_on_focus_loss_modal_and_close() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var cancellations: Array = []
	router.capture_cancelled.connect(func(reason: StringName, tool: bool) -> void:
		cancellations.append({"reason": reason, "tool": tool}))

	var host := rig["host"] as Control
	check_true(host.get_window().focus_exited.is_connected(Callable(router, "_on_window_focus_exited")), "the router watches the window for focus loss")
	router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0))
	check_true(router.is_capturing(), "the stroke is live before focus loss")
	router.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check_false(router.is_capturing(), "focus loss drops the capture")
	check_eq(cancellations.size(), 1, "focus loss reports one cancellation")
	check_eq(cancellations[0].get("reason", &""), &"focus_lost", "focus loss is named")
	check_true(bool(cancellations[0].get("tool", false)), "the lost stroke was a tool stroke")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0)), "the release after focus loss is stale")

	router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0))
	check_true(router.is_capturing(), "the orbit is live before the modal")
	router.set_modal_open(true)
	check_false(router.is_capturing(), "a modal drops the capture")
	check_eq(cancellations.size(), 2, "the modal adds one cancellation")
	check_eq(cancellations[1].get("reason", &""), &"modal", "the modal cancellation is named")
	check_false(bool(cancellations[1].get("tool", true)), "an orbit cancellation is not a tool stroke")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a press while modal is refused")
	router.set_modal_open(false)

	GameState.play_state = GameState.PlayState.MODAL
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "the shared MODAL state blocks the router")
	check_eq(cancellations.size(), 2, "a blocked press adds no cancellation")
	GameState.play_state = GameState.PlayState.PLAYING

	router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0))
	router.set_active(false)
	check_false(router.is_capturing(), "going inactive drops the capture")
	check_eq(cancellations.size(), 3, "inactive reports one cancellation")
	check_eq(cancellations[2].get("reason", &""), &"inactive", "the inactive cancellation is named")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "an inactive router refuses the pointer")
	check_false(router.handle_wheel(1, Vector2(640.0, 360.0)), "an inactive router refuses the wheel")
	router.set_active(true)

	router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0))
	check_true(router.handle_key(KEY_ESCAPE, true), "Escape cancels a live stroke")
	check_false(router.is_capturing(), "Escape ends the capture")
	check_eq(cancellations.size(), 4, "Escape reports one cancellation")
	check_eq(cancellations[3].get("reason", &""), &"escape", "the Escape cancellation is named")
	check_false(router.handle_key(KEY_ESCAPE, true), "Escape with no capture is left to the studio")

	router.cancel_capture()
	check_eq(cancellations.size(), 4, "cancelling nothing emits nothing")

	# A visible exclusive Window is a dialog: the press never becomes a gesture.
	var dialog := ConfirmationDialog.new()
	host.add_child(dialog)
	dialog.visible = true
	check_true(dialog.visible, "the fixture dialog is visible")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "an open dialog blocks the press")
	check_false(router.is_capturing(), "the dialog press starts nothing")
	dialog.visible = false
	dialog.free()
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "closing the dialog unblocks the press")
	router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0))

	# The studio hides the whole view while a modal is up.
	router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0))
	host.visible = false
	check_false(router.is_capturing(), "a hidden host drops the capture")
	check_eq(cancellations.size(), 5, "hiding reports one cancellation")
	check_eq(cancellations[4].get("reason", &""), &"hidden", "the hide cancellation is named")
	host.visible = true

	_free_rig(rig)


# --- 5. framing and view presets --------------------------------------------


func test_frame_fits_the_bounds_and_presets_change_the_view() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput
	var bounds := AABB(Vector3(-6.0, 0.0, -12.0), Vector3(12.0, 8.0, 24.0))
	var view_changes: Array = []
	router.view_changed.connect(func() -> void:
		view_changes.append(1))

	router.frame_aabb(bounds)
	check_eq(view_changes.size(), 1, "framing reports one view change")
	check_almost(camera.target.x, 0.0, 0.0001, "the frame centres X")
	check_almost(camera.target.y, 4.0, 0.0001, "the frame centres the height")
	check_almost(camera.target.z, 0.0, 0.0001, "the frame centres Z")
	check_true(camera.orbit_distance > 20.0, "a 28 m diagonal pulls the camera back")
	check_true(camera.orbit_distance <= StudioCamera.MAX_DISTANCE, "the frame stays inside the distance band")
	var view_size := camera.get_view_size()
	for corner in _corners(bounds):
		var point: Vector3 = corner
		var screen := camera.unproject_position(point)
		check_true(
			screen.x >= -0.5 and screen.y >= -0.5 and screen.x <= view_size.x + 0.5 and screen.y <= view_size.y + 0.5,
			"every framed corner lands inside the SubViewport"
		)

	var heading := camera.yaw
	check_true(router.handle_key(KEY_T, true), "T is the top view")
	check_almost(camera.pitch, StudioCamera.MAX_PITCH, 0.0001, "top view uses the strongest pitch the rig allows")
	check_almost(camera.yaw, heading, 0.0001, "top view keeps the heading")
	check_true(camera.global_position.y > camera.target.y, "top view looks down from above")
	check_eq(view_changes.size(), 2, "the top view reports one view change")

	check_true(router.handle_key(KEY_O, true), "O is the oblique view")
	check_almost(camera.yaw, StudioCamera.OBLIQUE_YAW, 0.0001, "oblique view restores the 3/4 heading")
	check_almost(camera.pitch, StudioCamera.OBLIQUE_PITCH, 0.0001, "oblique view restores the 3/4 elevation")
	check_eq(view_changes.size(), 3, "the oblique view reports one view change")

	var frames: Array = []
	router.frame_requested.connect(func() -> void:
		frames.append(1))
	check_true(router.handle_key(KEY_F, true), "F asks for a frame")
	check_eq(frames.size(), 1, "F emits exactly one frame request")
	router.request_frame()
	check_eq(frames.size(), 2, "request_frame emits once directly")
	check_false(router.handle_key(KEY_F, false), "a key release is not a frame")
	check_false(router.handle_key(KEY_G, true), "an unowned key is left alone")

	var rect := Rect2(Vector2(-5.0, -20.0), Vector2(10.0, 40.0))
	router.frame_rect(rect)
	check_almost(camera.target.z, 0.0, 0.0001, "frame_rect centres the plan rectangle")

	_free_rig(rig)


# --- 6. stretched viewport mapping ------------------------------------------


func test_viewport_scale_uses_the_subviewport_camera() -> void:
	var rig := _rig(Vector2(640.0, 360.0), Vector2i(1280, 720))
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var router := rig["router"] as StudioViewInput
	var host := rig["host"] as Control

	check_eq(router.host_to_viewport(Vector2(320.0, 180.0)), Vector2(640.0, 360.0), "the host centre maps to the viewport centre")
	check_eq(router.viewport_to_host(Vector2(640.0, 360.0)), Vector2(320.0, 180.0), "the mapping reverses")
	var direct: Dictionary = camera.screen_to_plane(Vector2(640.0, 360.0), 0.0)
	check_true(bool(direct.get("hit", false)), "the direct centre hit exists")
	var direct_position: Vector3 = direct.get("position", Vector3.ZERO)

	var centre_screen := host.get_global_transform_with_canvas() * Vector2(320.0, 180.0)
	var motion := InputEventMouseMotion.new()
	motion.position = centre_screen
	motion.relative = Vector2.ZERO
	check_false(router.handle_input(motion), "a hover motion is not consumed")
	check_true(router.has_pointer(), "the hover is remembered")
	check_eq(router.get_pointer_position(), Vector2(640.0, 360.0), "the event position becomes a SubViewport position")
	var hover: Dictionary = router.get_pointer_hit()
	var hover_position: Vector3 = hover.get("position", Vector3.ZERO)
	check_almost(hover_position.x, direct_position.x, 0.0001, "the hover hit uses the stretched camera")
	check_almost(hover_position.z, direct_position.z, 0.0001, "the hover hit uses the stretched camera Z")

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = centre_screen
	var hits: Array = []
	router.tool_gesture.connect(func(phase: int, hit: Dictionary, _pos: Vector2) -> void:
		if phase == StudioViewInput.ToolPhase.PRESS:
			hits.append(hit))
	check_true(router.handle_input(press), "a press at the viewport centre is claimed")
	check_eq(hits.size(), 1, "the press emits one gesture")
	if hits.size() == 1:
		var press_hit: Dictionary = hits[0]
		var press_position: Vector3 = press_hit.get("position", Vector3.ZERO)
		check_almost(press_position.x, direct_position.x, 0.0001, "the press hit matches the centre ray")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = centre_screen
	check_true(router.handle_input(release), "the release is claimed")
	check_false(router.is_capturing(), "the release ends the capture")

	var outside_screen := host.get_global_transform_with_canvas() * Vector2(700.0, 400.0)
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.pressed = true
	outside.position = outside_screen
	check_false(router.handle_input(outside), "a press outside the host rect is refused")

	_free_rig(rig)


# --- 7. old paths and district controls ------------------------------------


func test_old_studio_orbit_path_and_district_controls_stay_intact() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var packed := load(STUDIO_SCENE) as PackedScene
	check_true(packed != null, "the studio scene loads")
	if packed == null:
		return
	var studio := packed.instantiate() as BuildingStudio
	check_true(studio != null, "the studio scene has its script")
	if studio == null:
		return
	root.add_child(studio)
	var camera := studio.get_node_or_null("%StudioCamera") as StudioCamera
	check_true(camera != null, "the studio camera is mounted")
	if camera != null:
		var yaw_before := camera.yaw
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		studio._gui_input(press)
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(40.0, 0.0)
		studio._gui_input(motion)
		check_true(absf(camera.yaw - yaw_before) > 0.2, "the old BuildingStudio orbit still turns the camera")
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.pressed = false
		studio._gui_input(release)

		var distance_before := camera.orbit_distance
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		studio._gui_input(wheel)
		check_almost(camera.orbit_distance, distance_before * 0.9, 0.0001, "the old BuildingStudio wheel still zooms")
	studio.free()

	check_true(InputMap.has_action(&"camera_orbit"), "the district orbit action is untouched")
	check_true(InputMap.has_action(&"camera_pan_drag"), "the district pan action is untouched")
	check_true(InputMap.has_action(&"camera_zoom_in"), "the district zoom action is untouched")

	var rts := RTSCamera3D.new()
	var host := Node3D.new()
	root.add_child(host)
	host.add_child(rts)
	rts.set_view(Vector3(10.0, 0.0, 20.0), 45.0, 60.0, 200.0)
	check_eq(rts.get_focus(), Vector3(10.0, 0.0, 20.0), "the district camera still takes a view")
	rts.zoom_by(0.5)
	rts.snap_to_target()
	check_almost(rts.get_elevation(), 100.0, 0.0001, "the district camera still zooms")
	rts.frame_position(Vector3(30.0, 0.0, 40.0), 20.0)
	rts.snap_to_target()
	check_eq(rts.get_focus(), Vector3(30.0, 0.0, 40.0), "the district camera still frames a point")
	rts.free()
	host.free()

	var rig := _rig()
	if rig.is_empty():
		check_true(false, "a router fixture exists for the inactive case")
		return
	var router := rig["router"] as StudioViewInput
	router.set_active(false)
	check_false(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0)), "an inactive router leaves the pointer alone")
	check_false(router.is_capturing(), "an inactive router captures nothing")
	router.set_active(true)
	check_true(router.handle_pointer_button(MOUSE_BUTTON_MIDDLE, true, Vector2(640.0, 360.0)), "an active router owns the orbit")
	router.cancel_capture()
	_free_rig(rig)


func test_a_detached_router_claims_nothing() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var gestures: Array = []
	router.tool_gesture.connect(func(_phase: int, _hit: Dictionary, _pos: Vector2) -> void:
		gestures.append(1))
	router.set_listening(true)
	check_true(router.is_listening(), "the bound router can self-listen")
	router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0))
	check_true(router.is_capturing(), "the bound router captures the press")
	router.unbind()
	check_false(router.is_bound(), "unbind clears the binding")
	check_false(router.is_listening(), "unbind stops self-listening")
	check_false(router.is_capturing(), "unbind drops the capture")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a detached router refuses a press")
	check_false(router.handle_wheel(1, Vector2(640.0, 360.0)), "a detached router refuses the wheel")
	check_false(router.handle_pointer_motion(Vector2(640.0, 360.0), Vector2(1.0, 1.0)), "a detached router refuses motion")
	check_false(router.handle_key(KEY_T, true), "a detached router refuses a view key")
	check_false(router.handle_input(InputEventMouseMotion.new()), "a detached router refuses events")
	var frames: Array = []
	router.frame_requested.connect(func() -> void:
		frames.append(1))
	router.request_frame()
	check_eq(frames.size(), 0, "a detached router requests no frame")
	check_eq(gestures.size(), 1, "unbind emits no extra press")
	_free_rig(rig)


func test_the_host_side_panel_is_gui_not_world() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var host := rig["host"] as Control
	var panel := Panel.new()
	host.add_child(panel)
	panel.size = Vector2(200.0, 200.0)
	check_true(router.gui_owns(panel), "a panel inside the host is GUI")
	check_false(router.gui_owns(host), "the bound host is the Studio view")
	check_false(router.gui_owns(null), "no hovered control is world")
	panel.visible = false
	check_false(router.gui_owns(panel), "a hidden panel does not own the pointer")
	router.set_gui_blocked(true)
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a blocked press over the view is refused")
	router.set_gui_blocked(false)
	_free_rig(rig)


## The largest supported content: a 200 x 250 ft lot (61 x 76 m) with a
## 20-storey shell at the 2.8 m default. Framing must not clamp inside it.
func test_frame_fits_the_largest_supported_lot_and_tower() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var camera := rig["camera"] as StudioCamera
	var bounds := AABB(Vector3(-30.48, 0.0, -38.1), Vector3(60.96, 56.0, 76.2))
	camera.frame_aabb(bounds)
	check_true(camera.orbit_distance > 60.0, "the largest lot needs more than the old 60 m wheel cap")
	check_true(camera.orbit_distance <= StudioCamera.MAX_DISTANCE, "the frame stays inside the distance band")
	check_true(camera.orbit_distance < 500.0, "the frame stays inside the SubViewport far plane")
	var view_size := camera.get_view_size()
	for corner in _corners(bounds):
		var point: Vector3 = corner
		var screen := camera.unproject_position(point)
		check_true(
			screen.x >= -0.5 and screen.y >= -0.5 and screen.x <= view_size.x + 0.5 and screen.y <= view_size.y + 0.5,
			"every corner of the largest shell lands inside the SubViewport"
		)
	_free_rig(rig)


# --- 8. fix regressions: modal, hover, freed host, rebind --------------------


## B1: an exclusive dialog that becomes visible during a live stroke ends it at
## once, and a modal seen at release never commits the stroke.
func test_an_auto_detected_modal_ends_a_live_stroke() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var host := rig["host"] as Control
	var gestures: Array = []
	router.tool_gesture.connect(func(phase: int, _hit: Dictionary, _pos: Vector2) -> void:
		gestures.append(phase))
	var cancellations: Array = []
	router.capture_cancelled.connect(func(reason: StringName, tool: bool) -> void:
		cancellations.append({"reason": reason, "tool": tool}))

	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "the stroke starts")
	check_true(router.is_capturing(), "the stroke is live before the dialog")
	check_eq(gestures.size(), 1, "the stroke starts with one press")

	# An embedded dialog does not take OS focus on desktop, so only the window
	# watcher can see it. Headless shows the dialog as a focused window, which
	# would cancel through focus loss instead; remove that path for this case.
	var window := host.get_window()
	var focus_handler := Callable(router, "_on_window_focus_exited")
	if window.focus_exited.is_connected(focus_handler):
		window.focus_exited.disconnect(focus_handler)
	var dialog := ConfirmationDialog.new()
	host.add_child(dialog)
	dialog.visible = true
	check_false(router.is_capturing(), "a dialog that appears ends the live stroke")
	check_eq(cancellations.size(), 1, "the dialog reports one cancellation")
	if cancellations.size() == 1:
		check_eq(cancellations[0].get("reason", &""), &"modal", "the dialog cancellation is named")
		check_true(bool(cancellations[0].get("tool", false)), "the ended stroke was a tool stroke")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0)), "the stale release claims nothing")
	check_eq(gestures.size(), 1, "the stale release emits no gesture")
	dialog.visible = false
	dialog.free()

	# A visible non-exclusive Window is not a modal: the stroke must survive it.
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a stroke under a plain window starts")
	var plain := Window.new()
	plain.exclusive = false
	host.add_child(plain)
	plain.visible = true
	check_true(router.is_capturing(), "a non-exclusive window leaves the stroke alone")
	plain.visible = false
	plain.free()
	check_true(router.is_capturing(), "hiding the non-exclusive window keeps the stroke")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0)), "the plain-window release is claimed")
	check_eq(gestures.size(), 3, "the plain-window stroke emits its release")
	if gestures.size() == 3:
		check_eq(gestures[2], StudioViewInput.ToolPhase.RELEASE, "the plain-window stroke ends as a release")
	if not window.focus_exited.is_connected(focus_handler):
		window.focus_exited.connect(focus_handler)

	# The release path: a modal that only the release path sees must not commit.
	GameState.play_state = GameState.PlayState.PLAYING
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a modal-release stroke starts")
	check_true(router.is_capturing(), "the modal-release stroke is live")
	GameState.play_state = GameState.PlayState.MODAL
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0)), "the modal release is claimed")
	check_false(router.is_capturing(), "the modal release ends the stroke")
	check_eq(cancellations.size(), 2, "the modal release reports one cancellation")
	if cancellations.size() == 2:
		check_eq(cancellations[1].get("reason", &""), &"modal", "the modal release is named")
	check_eq(gestures.size(), 4, "the modal release emits no release gesture")
	if gestures.size() == 4:
		check_eq(gestures[3], StudioViewInput.ToolPhase.PRESS, "the modal stroke's last gesture is its press")
	GameState.play_state = GameState.PlayState.PLAYING
	_free_rig(rig)


## B2: the hover helper stops at the GUI, the modal, inactivity and the host edge.
func test_hover_stops_at_the_gui() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var host := rig["host"] as Control
	router.set_story_plane_y(0.0)
	var pointer := Vector2(640.0, 360.0)
	check_false(router.handle_pointer_motion(pointer, Vector2.ZERO), "a hover is not consumed")
	var over_view: Dictionary = router.get_pointer_hit()
	check_true(bool(over_view.get("hit", false)), "a hover over the view hits the story plane")

	router.set_gui_blocked(true)
	var over_panel: Dictionary = router.get_pointer_hit()
	check_false(bool(over_panel.get("hit", true)), "a flyout blocks the hover hit")
	check_eq(over_panel.get("reason", &""), &"gui", "the blocked hover names the GUI")
	router.set_gui_blocked(false)

	check_false(router.handle_pointer_motion(Vector2(2000.0, 2000.0), Vector2.ZERO), "an outside hover is not consumed")
	var outside: Dictionary = router.get_pointer_hit()
	check_false(bool(outside.get("hit", true)), "a pointer outside the view has no hit")
	check_eq(outside.get("reason", &""), &"outside", "the outside hover names the edge")

	router.handle_pointer_motion(pointer, Vector2.ZERO)
	router.set_modal_open(true)
	var modal: Dictionary = router.get_pointer_hit()
	check_false(bool(modal.get("hit", true)), "a modal hides the hover hit")
	check_eq(modal.get("reason", &""), &"modal", "the modal hover is named")
	router.set_modal_open(false)

	# An auto-detected dialog blocks the hover too, not just the flagged modal.
	var window := host.get_window()
	var focus_handler := Callable(router, "_on_window_focus_exited")
	if window.focus_exited.is_connected(focus_handler):
		window.focus_exited.disconnect(focus_handler)
	var dialog := ConfirmationDialog.new()
	host.add_child(dialog)
	dialog.visible = true
	var dialog_hit: Dictionary = router.get_pointer_hit()
	check_false(bool(dialog_hit.get("hit", true)), "an auto-detected dialog hides the hover hit")
	check_eq(dialog_hit.get("reason", &""), &"modal", "the dialog hover is named")
	dialog.visible = false
	dialog.free()
	if not window.focus_exited.is_connected(focus_handler):
		window.focus_exited.connect(focus_handler)
	check_true(bool(router.get_pointer_hit().get("hit", false)), "the hover returns after the dialog")

	router.set_active(false)
	var inactive: Dictionary = router.get_pointer_hit()
	check_false(bool(inactive.get("hit", true)), "an inactive router has no hover hit")
	check_eq(inactive.get("reason", &""), &"inactive", "the inactive hover is named")
	router.set_active(true)
	check_true(bool(router.get_pointer_hit().get("hit", false)), "the hover returns with the view")
	_free_rig(rig)


## B3: a host freed without unbind() makes the router inert instead of erroring,
## even when the render target and the camera are still alive.
func test_a_freed_host_unbinds_the_router() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var host := Control.new()
	host.size = Vector2(800.0, 600.0)
	root.add_child(host)
	host.size = Vector2(800.0, 600.0)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 600)
	viewport.own_world_3d = true
	root.add_child(viewport)
	var camera := StudioCamera.new()
	viewport.add_child(camera)
	camera.current = true
	camera.set_orbit(Vector3(0.0, 1.6, 0.0), StudioCamera.OBLIQUE_YAW, StudioCamera.OBLIQUE_PITCH, 20.0)
	var router := StudioViewInput.new()
	root.add_child(router)
	router.bind(host, viewport, camera)
	check_true(router.is_bound(), "the router is bound to a live host")
	check_true(is_instance_valid(camera), "the camera outlives the host in this fixture")
	host.free()
	check_false(router.is_bound(), "a freed host unbinds the router")
	check_eq(router.host_to_viewport(Vector2(10.0, 10.0)), Vector2(10.0, 10.0), "the mapping falls back without a host")
	check_eq(router.viewport_to_host(Vector2(10.0, 10.0)), Vector2(10.0, 10.0), "the reverse mapping falls back too")
	check_false(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(400.0, 300.0)), "a router with no host claims nothing")
	check_false(router.handle_wheel(1, Vector2(400.0, 300.0)), "a router with no host zooms nothing")
	check_false(router.handle_input(InputEventMouseMotion.new()), "a router with no host takes no event")
	check_false(router.is_capturing(), "a router with no host captures nothing")
	router.free()
	viewport.free()


## B5: bind() clears the previous session's gui block, modal flag and inactive state.
func test_bind_clears_the_previous_session_flags() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "scene tree root exists")
		return
	var router := rig["router"] as StudioViewInput
	var host := rig["host"] as Control
	var viewport := rig["viewport"] as SubViewport
	var camera := rig["camera"] as StudioCamera
	router.set_gui_blocked(true)
	router.set_modal_open(true)
	router.set_active(false)
	check_true(router.is_gui_blocked(), "the old session left the GUI blocked")
	check_false(router.is_active(), "the old session left the router inactive")
	router.bind(host, viewport, camera)
	check_false(router.is_gui_blocked(), "bind clears the GUI block")
	check_true(router.is_active(), "bind makes the router active again")
	check_true(router.handle_pointer_button(MOUSE_BUTTON_LEFT, true, Vector2(640.0, 360.0)), "a rebound router accepts a press")
	check_true(router.is_capturing(), "the press starts a stroke")
	router.handle_pointer_button(MOUSE_BUTTON_LEFT, false, Vector2(640.0, 360.0))
	check_false(router.is_capturing(), "the stroke ends cleanly")
	_free_rig(rig)


func test_router_binds_no_global_input_actions() -> void:
	var source := FileAccess.get_file_as_string(ROUTER_SOURCE)
	check_true(source.length() > 0, "the router source is readable")
	check_false(source.contains("InputMap."), "the router registers no InputMap entry")
	check_false(source.contains("is_action_pressed"), "the router reads no pressed action")
	check_false(source.contains("is_action_released"), "the router reads no released action")
	check_false(source.contains("Input.action"), "the router touches no action state")
	var camera_source := FileAccess.get_file_as_string("res://systems/building_editor/StudioCamera.gd")
	check_true(camera_source.contains("func orbit("), "the old orbit entry point is still declared")
	check_true(camera_source.contains("func zoom_by("), "the old zoom entry point is still declared")
	check_true(camera_source.contains("func set_cutaway("), "the old cutaway entry point is still declared")
