class_name RTSCamera3D
extends Camera3D
## Damped RTS camera for the world SubViewport (skills/11 §2).
##
## Pan is clamped to the district + 40 m; the camera never drops below terrain + 3 m.
## The set_view/snap/clamp methods are the headless control surface: mouse input cannot
## be driven from the test runner, so the scene test calls these directly.

const DISTRICT_HALF := 200.0
const BOUNDS_MARGIN := 40.0
const MIN_ELEVATION := 10.0
const MAX_ELEVATION := 350.0
const MIN_PITCH := 25.0
const MAX_PITCH := 80.0
const MIN_CLEARANCE := 3.0
const YAW_STEP_DEGREES := 45.0
const DAMPING := 12.0
const PAN_SPEED := 55.0
const EDGE_MARGIN := 14.0
const ORBIT_DEGREES_PER_PIXEL := 0.25
const DRAG_METRES_PER_PIXEL := 0.0016
## Road plan map (CR-200): a true top-down orthographic view with north (-Z) up.
const PLAN_ORTHO_HEIGHT := 300.0
const PLAN_SIZE_FACTOR := 0.75
const PLAN_MIN_SIZE := 24.0
const PLAN_MAX_SIZE := 450.0
const PLAN_PAN_REFERENCE_M := 90.0

## Edge scroll can be switched off in settings (controls/edge_pan); WASD still works.
@export var edge_pan_enabled := true
@export var pan_speed := PAN_SPEED
## Camera settings (PLAN §3.5). Percent / 100 from controls/pan_speed and
## controls/zoom_speed; 1.0 reproduces the original feel exactly.
var pan_speed_scale: float = 1.0
var zoom_speed_scale: float = 1.0
## controls/invert_orbit: negates both orbit axes when true.
var invert_orbit: bool = false
## Pivots (BM1.3). Cursor: the ground point under the pointer stays under it. Centre: the
## focus point stays in the middle of the view. Settings controls/zoom_to_cursor and
## controls/orbit_cursor change them live.
var zoom_to_cursor: bool = true
var orbit_cursor: bool = false

var _focus := Vector3.ZERO
var _target_focus := Vector3.ZERO
var _yaw := 0.0
var _target_yaw := 0.0
var _pitch := 60.0
var _target_pitch := 60.0
var _elevation := 350.0
var _target_elevation := 350.0
var _orbiting := false
var _dragging := false
## A held cursor pivot: world point `_anchor` stays on camera-local ray `_anchor_ray`
## while the view settles.
var _anchored := false
var _anchor := Vector3.ZERO
var _anchor_ray := Vector3.FORWARD
## Height of the ground grabbed by a pan drag; NAN while no drag is live.
var _grab_height := NAN
## Buttons that real events have shown held. Synthetic events carry no mask.
var _seen_mask := 0
var _working_area := Rect2()
## Road plan view state (CR-200). Saved once on entry and restored exactly on exit.
var _plan_active := false
var _plan_inspecting := false
var _plan_saved: Dictionary = {}
var _plan_focus := Vector3.ZERO
var _plan_size := 120.0


func _ready() -> void:
	snap_to_target()
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		release_capture()


## Ends orbit and drag pan and leaves the view where it is (CR-092). The release event
## never arrives after focus loss or behind a modal.
func release_capture() -> void:
	_orbiting = false
	_dragging = false
	_grab_height = NAN
	_seen_mask = 0


func is_capturing() -> bool:
	return _orbiting or _dragging or not is_nan(_grab_height)


## PLAN §3.5: the four controls/* keys adjust this camera live.
func _on_setting_changed(key: StringName, value: Variant) -> void:
	match key:
		&"controls/edge_pan":
			if value is bool:
				edge_pan_enabled = bool(value)
		&"controls/pan_speed":
			if value is int or value is float:
				pan_speed_scale = clampf(float(value) / 100.0, 0.1, 10.0)
		&"controls/zoom_speed":
			if value is int or value is float:
				zoom_speed_scale = clampf(float(value) / 100.0, 0.1, 10.0)
		&"controls/invert_orbit":
			if value is bool:
				invert_orbit = bool(value)
		&"controls/zoom_to_cursor":
			if value is bool:
				zoom_to_cursor = bool(value)
		&"controls/orbit_cursor":
			if value is bool:
				orbit_cursor = bool(value)


func _process(delta: float) -> void:
	if _plan_active and not _plan_inspecting:
		if GameState.play_state == GameState.PlayState.MODAL or _district_input_blocked():
			release_capture()
		elif not _text_input_has_focus():
			_poll_plan_pan(delta)
		_apply_overhead_transform()
		return
	# A modal owns the pointer and the keyboard; the world camera must not drift behind it.
	if GameState.play_state == GameState.PlayState.MODAL:
		release_capture()
		return
	if is_capturing() and _district_input_blocked():
		release_capture()
	# A full-screen editor (the Building Studio) disables the world viewport's
	# input; WASD must not pan the district behind it. Damping still settles.
	# Typing in a HUD search field must not pan the world either.
	if not _district_input_blocked() and not _text_input_has_focus():
		_poll_pan(delta)
	var blend := 1.0 - exp(-DAMPING * delta)
	_yaw = lerp_angle(_yaw, _target_yaw, blend)
	_pitch = lerpf(_pitch, _target_pitch, blend)
	_elevation = lerpf(_elevation, _target_elevation, blend)
	_focus = _settled_focus(blend)
	_apply_transform()


func _unhandled_input(event: InputEvent) -> void:
	# A modal owns the pointer and the keyboard; camera keys, orbit and drag stand down.
	if GameState.play_state == GameState.PlayState.MODAL:
		release_capture()
		return
	if _plan_active and not _plan_inspecting:
		_plan_overhead_input(event)
		return
	if event is InputEventMouse and (_orbiting or _dragging):
		_check_buttons(event as InputEventMouse)
	if event.is_action_pressed("camera_orbit"):
		_orbiting = true
		_seen_mask = (event as InputEventMouse).button_mask if event is InputEventMouse else 0
		_release_anchor()
		if orbit_cursor and event is InputEventMouse:
			_hold_anchor((event as InputEventMouse).position)
		_consume()
		return
	if event.is_action_released("camera_orbit"):
		_orbiting = false
		return
	if event.is_action_pressed("camera_pan_drag"):
		_dragging = true
		_seen_mask = (event as InputEventMouse).button_mask if event is InputEventMouse else 0
		_consume()
		return
	if event.is_action_released("camera_pan_drag"):
		_dragging = false
		end_drag()
		return
	if event.is_action_pressed("camera_zoom_in"):
		_wheel_zoom(0.88, event)
		_consume()
		return
	if event.is_action_pressed("camera_zoom_out"):
		_wheel_zoom(1.14, event)
		_consume()
		return
	if event is InputEventKey and _text_input_has_focus():
		return
	if event.is_action_pressed("camera_yaw_left"):
		step_yaw(1)
		_consume()
		return
	if event.is_action_pressed("camera_yaw_right"):
		step_yaw(-1)
		_consume()
		return
	if event.is_action_pressed("camera_frame"):
		frame(SelectionService.get_selected())
		_consume()
		return
	if event is InputEventKey and _is_home(event as InputEventKey):
		frame_working_area()
		_consume()
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _orbiting:
			_orbit(motion.relative)
			_consume()
		elif _dragging:
			drag_pan_at(motion.position - motion.relative, motion.position)
			_consume()


func _is_home(key: InputEventKey) -> bool:
	return key.pressed and not key.echo and (key.keycode == KEY_HOME or key.physical_keycode == KEY_HOME)


## Backstop for a release that never came: once real events have shown the button held,
## an event without it ends the capture.
func _check_buttons(event: InputEventMouse) -> void:
	var held := 0
	if _orbiting:
		held |= MOUSE_BUTTON_MASK_MIDDLE
	if _dragging:
		held |= MOUSE_BUTTON_MASK_RIGHT
	if (_seen_mask & held & ~event.button_mask) != 0:
		release_capture()
	else:
		_seen_mask |= event.button_mask


func _orbit(relative: Vector2) -> void:
	var direction := -1.0 if invert_orbit else 1.0
	_target_yaw -= deg_to_rad(relative.x * ORBIT_DEGREES_PER_PIXEL) * direction
	var pitch := clampf(
		_target_pitch + relative.y * ORBIT_DEGREES_PER_PIXEL * direction, MIN_PITCH, MAX_PITCH
	)
	if not orbit_cursor:
		_release_anchor()
	if _anchored:
		var focus := CameraPivot.focus_for(_anchor, _anchor_ray, _target_yaw, pitch, _target_elevation)
		if not focus.is_finite():
			# Tilting further would lift the pivot's ray over the horizon: turn only.
			pitch = _target_pitch
			focus = CameraPivot.focus_for(_anchor, _anchor_ray, _target_yaw, pitch, _target_elevation)
		if focus.is_finite():
			_target_focus = clamp_focus(focus)
		else:
			_release_anchor()
	_target_pitch = pitch


# --- pivots -----------------------------------------------------------------

## Pins the ground point under `screen`. False over the sky.
func _hold_anchor(screen: Vector2) -> bool:
	_release_anchor()
	if not is_inside_tree():
		return false
	var ray := project_local_ray_normal(screen)
	var hit := TerrainService.raycast_ground(
		_focus + CameraPivot.eye_offset(_yaw, _pitch, _elevation),
		CameraPivot.basis_of(_yaw, _pitch) * ray,
		4000.0
	)
	var point: Variant = hit.get("position") if bool(hit.get("hit", false)) else hit.get("beyond")
	if not (point is Vector3):
		return false
	if not CameraPivot.focus_for(point as Vector3, ray, _yaw, _pitch, _elevation).is_finite():
		return false
	_anchor = point
	_anchor_ray = ray
	_anchored = true
	return true


func _release_anchor() -> void:
	_anchored = false


## The pinned point must hold in every frame, not only at the end, so the focus is
## solved from the damped angles instead of being damped itself.
func _settled_focus(blend: float) -> Vector3:
	if _anchored:
		var focus := CameraPivot.focus_for(_anchor, _anchor_ray, _yaw, _pitch, _elevation)
		if focus.is_finite():
			return clamp_focus(focus)
		_release_anchor()
	return _focus.lerp(_target_focus, blend)


func _wheel_zoom(factor: float, event: InputEvent) -> void:
	if event is InputEventMouse:
		zoom_by_at(factor, (event as InputEventMouse).position)
	else:
		zoom_by(factor)


## Wheel zoom at a world-viewport pixel. Honours `zoom_to_cursor`; over the sky it zooms
## at the centre.
func zoom_by_at(factor: float, screen: Vector2) -> void:
	if _plan_active and not _plan_inspecting:
		plan_zoom_at(factor, screen)
		return
	var before := _target_elevation
	zoom_by(factor)
	if not zoom_to_cursor or is_equal_approx(before, _target_elevation) or not _hold_anchor(screen):
		return
	var focus := CameraPivot.focus_for(
		_anchor, _anchor_ray, _target_yaw, _target_pitch, _target_elevation
	)
	if focus.is_finite():
		_target_focus = clamp_focus(focus)
	else:
		_release_anchor()


func _poll_pan(delta: float) -> void:
	var input := Input.get_vector(
		"camera_pan_left", "camera_pan_right", "camera_pan_forward", "camera_pan_back"
	)
	if edge_pan_enabled and not is_capturing() and _mouse_in_world():
		var sub := get_viewport() as SubViewport
		var mouse := sub.get_mouse_position()
		var size := Vector2(sub.size)
		if mouse.x < EDGE_MARGIN:
			input.x -= 1.0
		elif mouse.x > size.x - EDGE_MARGIN:
			input.x += 1.0
		if mouse.y < EDGE_MARGIN:
			input.y -= 1.0
		elif mouse.y > size.y - EDGE_MARGIN:
			input.y += 1.0
		input = input.limit_length(1.0)
	if input.is_zero_approx():
		return
	var speed := pan_speed * pan_speed_scale * clampf(_elevation / 100.0, 0.35, 2.5)
	_release_anchor()
	_target_focus += (_right() * input.x - _forward() * input.y) * speed * delta
	_target_focus = clamp_focus(_target_focus)


func _mouse_in_world() -> bool:
	# Edge pan must never fire while the window is unfocused or the pointer is over
	# the HUD (F18). The HUD check is _hud_owns_pointer() below.
	if not _window_focused():
		return false
	var sub := get_viewport() as SubViewport
	if sub == null:
		return false
	var rect := Rect2(Vector2.ZERO, Vector2(sub.size))
	if not rect.has_point(sub.get_mouse_position()):
		return false
	if _hud_owns_pointer():
		return false
	return sub.gui_get_hovered_control() == null


## The Studio covers the district and sets `gui_disable_input` on the world
## SubViewport (BuildingRoot.is_district_input_blocked()). No service lookup is
## needed: the camera reads the state of its own viewport, and clearing the flag
## on close restores panning with no saved camera state.
func _district_input_blocked() -> bool:
	var viewport := get_viewport()
	return viewport is SubViewport and (viewport as SubViewport).gui_disable_input


func _window_focused() -> bool:
	var window := get_window()
	return window != null and window.has_focus()


## True when the pointer is over a HUD panel rather than the world container.
func _hud_owns_pointer() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var hovered := tree.root.gui_get_hovered_control()
	if hovered == null:
		return false
	var host := get_viewport().get_parent() as Control
	if host == null:
		return false
	return hovered != host


## A search field or console owns the keyboard; polling WASD would fight it.
func _text_input_has_focus() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var focus := tree.root.gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


## Grab-and-drag the map by `relative` screen pixels: the ground follows the pointer.
## The left-drag pan of the pointer pipeline calls this when no tool is armed.
## Without a pointer position this can only approximate; prefer drag_pan_at().
func drag_pan(relative: Vector2) -> void:
	if _plan_active and not _plan_inspecting:
		_plan_pan_pixels(relative)
		return
	_release_anchor()
	_drag_pan(relative)


func _drag_pan(relative: Vector2) -> void:
	var speed := _elevation * DRAG_METRES_PER_PIXEL * pan_speed_scale
	_target_focus -= (_right() * relative.x - _forward() * relative.y) * speed
	_target_focus = clamp_focus(_target_focus)


## Drag the map from one world-viewport pixel to another. The ground grabbed first stays
## under the pointer at any zoom, window size or UI scale; pan_speed_scale multiplies it.
func drag_pan_at(from: Vector2, to: Vector2) -> void:
	if _plan_active and not _plan_inspecting:
		_plan_pan_pixels(to - from)
		return
	if not is_inside_tree():
		_drag_pan(to - from)
		return
	if is_nan(_grab_height):
		_grab_height = _anchor.y if _hold_anchor(from) else 0.0
	_release_anchor()
	var start := _target_plane_point(from)
	var finish := _target_plane_point(to)
	if not start.is_finite() or not finish.is_finite():
		_drag_pan(to - from)
		return
	var shift := (start - finish) * pan_speed_scale
	_target_focus = clamp_focus(_target_focus + Vector3(shift.x, 0.0, shift.z))


## Ends a drag begun by drag_pan_at().
func end_drag() -> void:
	_grab_height = NAN


func _target_plane_point(screen: Vector2) -> Vector3:
	return CameraPivot.plane_point(
		_target_focus, project_local_ray_normal(screen),
		_target_yaw, _target_pitch, _target_elevation, _grab_height
	)


## One 45-degree yaw step; direction +1 is Q, -1 is E.
func step_yaw(direction: int) -> void:
	_release_anchor()
	_target_yaw += deg_to_rad(YAW_STEP_DEGREES) * signf(float(direction))


## Multiplicative wheel zoom, clamped to the 10..350 m elevation band.
## zoom_speed_scale scales the exponent so 1.0 keeps the exact old step.
func zoom_by(factor: float) -> void:
	_release_anchor()
	var step := factor if zoom_speed_scale == 1.0 else pow(factor, zoom_speed_scale)
	_target_elevation = clamp_elevation(_target_elevation * step)


func _consume() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


func _forward() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


func _right() -> Vector3:
	return Vector3(cos(_yaw), 0.0, -sin(_yaw))


func _apply_transform() -> void:
	var pitch := deg_to_rad(_pitch)
	var horizontal := _elevation / maxf(tan(pitch), 0.001)
	var offset := Vector3(sin(_yaw), 0.0, cos(_yaw)) * horizontal
	var position := _focus + offset + Vector3.UP * _elevation
	global_position = clamp_height(position)
	if global_position.distance_squared_to(_focus) > 0.000001:
		look_at(_focus, Vector3.UP)


# --- road plan view (CR-200) -------------------------------------------------

## Switches the district camera between the normal view and the road plan view.
## `active` enters orthographic top-down with north (-Z) up; `inspecting` opens the
## saved perspective view for 3D navigation only. Leaving restores the saved view.
func apply_road_plan(active: bool, inspecting: bool) -> void:
	if not active:
		if _plan_active:
			end_road_plan_view()
		return
	if not _plan_active:
		_begin_road_plan_view()
	if inspecting == _plan_inspecting:
		return
	if inspecting:
		_plan_inspecting = true
		_enter_inspect_view()
	else:
		_plan_inspecting = false
		_apply_overhead_view()


func is_road_plan_view() -> bool:
	return _plan_active


func is_road_plan_inspecting() -> bool:
	return _plan_active and _plan_inspecting


func get_plan_size() -> float:
	return _plan_size


func get_plan_focus() -> Vector3:
	return Vector3(_plan_focus.x, 0.0, _plan_focus.z)


## Cursor-centred zoom for the top-down map. Same factor direction as zoom_by_at().
func plan_zoom_at(factor: float, screen: Vector2) -> void:
	if not _plan_active or _plan_inspecting:
		return
	var before := _plan_size
	_plan_size = clampf(_plan_size * factor, PLAN_MIN_SIZE, PLAN_MAX_SIZE)
	if is_equal_approx(before, _plan_size):
		return
	var anchor := _screen_ground_point(screen)
	size = _plan_size
	_apply_overhead_transform()
	if anchor == Vector3.INF or not is_inside_tree():
		return
	var moved := unproject_position(anchor)
	var wpp := _plan_size / _viewport_height()
	_plan_focus = clamp_focus(Vector3(_plan_focus.x, 0.0, _plan_focus.z)
		+ Vector3(moved.x - screen.x, 0.0, moved.y - screen.y) * wpp)
	_apply_overhead_transform()


## Restores the projection, transform, limits, focus and zoom saved on entry.
func end_road_plan_view() -> void:
	if not _plan_active:
		return
	_plan_active = false
	_plan_inspecting = false
	release_capture()
	_release_anchor()
	if _plan_saved.is_empty():
		return
	projection = int(_plan_saved["projection"])
	fov = float(_plan_saved["fov"])
	size = float(_plan_saved["size"])
	near = float(_plan_saved["near"])
	far = float(_plan_saved["far"])
	_focus = _plan_saved["focus"]
	_target_focus = _plan_saved["target_focus"]
	_yaw = _plan_saved["yaw"]
	_target_yaw = _plan_saved["target_yaw"]
	_pitch = _plan_saved["pitch"]
	_target_pitch = _plan_saved["target_pitch"]
	_elevation = _plan_saved["elevation"]
	_target_elevation = _plan_saved["target_elevation"]
	_apply_transform()
	var saved_transform: Variant = _plan_saved.get("transform")
	if saved_transform is Transform3D:
		if is_inside_tree():
			global_transform = saved_transform
		else:
			transform = saved_transform
	_plan_saved.clear()


func _begin_road_plan_view() -> void:
	release_capture()
	_release_anchor()
	_plan_saved = {
		"focus": _focus, "target_focus": _target_focus,
		"yaw": _yaw, "target_yaw": _target_yaw,
		"pitch": _pitch, "target_pitch": _target_pitch,
		"elevation": _elevation, "target_elevation": _target_elevation,
		"projection": projection, "fov": fov, "size": size, "near": near, "far": far,
		"transform": global_transform if is_inside_tree() else transform,
	}
	_plan_active = true
	_plan_inspecting = false
	_plan_focus = clamp_focus(Vector3(_focus.x, 0.0, _focus.z))
	_plan_size = clampf(_elevation * PLAN_SIZE_FACTOR if _elevation > 0.0 else 120.0,
		PLAN_MIN_SIZE, PLAN_MAX_SIZE)
	_apply_overhead_view()


func _apply_overhead_view() -> void:
	projection = PROJECTION_ORTHOGONAL
	near = minf(float(_plan_saved.get("near", near)), 0.5)
	far = maxf(float(_plan_saved.get("far", far)), PLAN_ORTHO_HEIGHT + 200.0)
	size = _plan_size
	_apply_overhead_transform()


func _enter_inspect_view() -> void:
	projection = PROJECTION_PERSPECTIVE
	fov = float(_plan_saved.get("fov", fov))
	near = float(_plan_saved.get("near", near))
	far = float(_plan_saved.get("far", far))
	_focus = _plan_saved["focus"]
	_target_focus = _plan_saved["target_focus"]
	_yaw = _plan_saved["yaw"]
	_target_yaw = _plan_saved["target_yaw"]
	_pitch = _plan_saved["pitch"]
	_target_pitch = _plan_saved["target_pitch"]
	_elevation = _plan_saved["elevation"]
	_target_elevation = _plan_saved["target_elevation"]
	release_capture()
	_apply_transform()


## North (-Z) up, right +X, looking straight down. The perspective basis is not
## reused, so the map sets its own basis each frame.
func _apply_overhead_transform() -> void:
	_focus = clamp_focus(Vector3(_plan_focus.x, 0.0, _plan_focus.z))
	_target_focus = _focus
	_yaw = 0.0
	_target_yaw = 0.0
	_pitch = 90.0
	_target_pitch = 90.0
	_elevation = PLAN_ORTHO_HEIGHT
	_target_elevation = PLAN_ORTHO_HEIGHT
	var basis := Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0))
	var xf := Transform3D(basis, _focus + Vector3.UP * PLAN_ORTHO_HEIGHT)
	if is_inside_tree():
		global_transform = xf
	else:
		transform = xf


func _plan_overhead_input(event: InputEvent) -> void:
	if event is InputEventMouse and (_orbiting or _dragging):
		_check_buttons(event as InputEventMouse)
	if event.is_action_pressed("camera_zoom_in"):
		if event is InputEventMouse:
			plan_zoom_at(0.88, (event as InputEventMouse).position)
		_consume()
		return
	if event.is_action_pressed("camera_zoom_out"):
		if event is InputEventMouse:
			plan_zoom_at(1.14, (event as InputEventMouse).position)
		_consume()
		return
	if event.is_action_pressed("camera_pan_drag"):
		_dragging = true
		_seen_mask = (event as InputEventMouse).button_mask if event is InputEventMouse else 0
		_consume()
		return
	if event.is_action_released("camera_pan_drag"):
		_dragging = false
		end_drag()
		return
	# The map keeps north up and a stable scale: orbit, yaw and framing stand down.
	for action in ["camera_orbit", "camera_yaw_left", "camera_yaw_right", "camera_frame"]:
		if InputMap.has_action(action) and event.is_action_pressed(action):
			_consume()
			return
	if event is InputEventKey and _is_home(event as InputEventKey):
		_consume()
		return
	if event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		drag_pan_at(motion.position - motion.relative, motion.position)
		_consume()


func _poll_plan_pan(delta: float) -> void:
	var input := Input.get_vector(
		"camera_pan_left", "camera_pan_right", "camera_pan_forward", "camera_pan_back"
	)
	if edge_pan_enabled and not is_capturing() and _mouse_in_world():
		var sub := get_viewport() as SubViewport
		if sub != null:
			var mouse := sub.get_mouse_position()
			var extent := Vector2(sub.size)
			if mouse.x < EDGE_MARGIN:
				input.x -= 1.0
			elif mouse.x > extent.x - EDGE_MARGIN:
				input.x += 1.0
			if mouse.y < EDGE_MARGIN:
				input.y -= 1.0
			elif mouse.y > extent.y - EDGE_MARGIN:
				input.y += 1.0
			input = input.limit_length(1.0)
	if input.is_zero_approx():
		return
	var speed := pan_speed * pan_speed_scale * clampf(_plan_size / PLAN_PAN_REFERENCE_M, 0.4, 2.5)
	_plan_focus = clamp_focus(Vector3(_plan_focus.x, 0.0, _plan_focus.z)
		+ (Vector3.RIGHT * input.x + Vector3(0.0, 0.0, 1.0) * input.y) * speed * delta)


func _plan_pan_pixels(delta: Vector2) -> void:
	var wpp := _plan_size / _viewport_height()
	var shift := Vector3(-delta.x, 0.0, -delta.y) * wpp * pan_speed_scale
	_plan_focus = clamp_focus(Vector3(_plan_focus.x, 0.0, _plan_focus.z) + shift)
	_apply_overhead_transform()


func _screen_ground_point(screen: Vector2) -> Vector3:
	if not is_inside_tree():
		return Vector3.INF
	var origin := project_ray_origin(screen)
	var direction := project_ray_normal(screen)
	if absf(direction.y) <= 0.000001:
		return Vector3.INF
	var t := -origin.y / direction.y
	if t < 0.0:
		return Vector3.INF
	return origin + direction * t


func _viewport_height() -> float:
	var viewport := get_viewport()
	if viewport != null:
		var height := viewport.get_visible_rect().size.y
		if height > 1.0:
			return height
	return 900.0


# --- test / lane control surface -------------------------------------------

## Frame a selection: a Node3D, a building, lot, road or prop. Null, or a target with no
## place of its own, frames the whole district.
func frame(target: Object) -> void:
	if target is Node3D:
		frame_position((target as Node3D).global_position, 18.0)
		return
	var found := FrameTarget.of(target)
	if found.is_empty():
		frame_position(Vector3.ZERO, 190.0)
	else:
		_frame_area(found["area"], float(found["height"]))


## `Home`: the area set by set_working_area(), else the open plan, else all lots, else
## the whole district.
func frame_working_area() -> void:
	var area := _working_area if _working_area.has_area() else FrameTarget.working_area()
	if area.has_area():
		_frame_area(area, 0.0)
	else:
		frame(null)


## Lets a build surface name what `Home` frames, in x/z metres. Rect2() clears it.
func set_working_area(area: Rect2) -> void:
	_working_area = area.abs()


## Centres the area on screen at its real ground height.
func _frame_area(area: Rect2, height: float) -> void:
	var middle := area.get_center()
	var ground := TerrainService.get_height_at(middle.x, middle.y)
	var radius := maxf(maxf(area.size.x, area.size.y) * 0.5, height)
	frame_position(Vector3(middle.x, 0.0, middle.y), radius)
	_target_elevation = clamp_elevation(_target_elevation + ground)
	var focus := CameraPivot.focus_for(
		Vector3(middle.x, ground + height * 0.5, middle.y),
		Vector3.FORWARD, _target_yaw, _target_pitch, _target_elevation
	)
	if focus.is_finite():
		_target_focus = clamp_focus(focus)


## Move the view to a ground point and choose an elevation from the target radius.
func frame_position(point: Vector3, radius: float = 20.0) -> void:
	_release_anchor()
	_target_focus = clamp_focus(Vector3(point.x, 0.0, point.z))
	_target_elevation = clamp_elevation(maxf(radius * 4.0, MIN_ELEVATION))


## Set the whole view at once (startup, tests, save restore) and apply it immediately.
func set_view(focus: Vector3, yaw_degrees: float, pitch_degrees: float, elevation: float) -> void:
	_release_anchor()
	_focus = clamp_focus(Vector3(focus.x, 0.0, focus.z))
	_target_focus = _focus
	_yaw = deg_to_rad(yaw_degrees)
	_target_yaw = _yaw
	_pitch = clampf(pitch_degrees, MIN_PITCH, MAX_PITCH)
	_target_pitch = _pitch
	_elevation = clamp_elevation(elevation)
	_target_elevation = _elevation
	_apply_transform()


## Jump to the current targets without damping (tests and first frame).
func snap_to_target() -> void:
	_release_anchor()
	_focus = clamp_focus(_target_focus)
	_yaw = _target_yaw
	_pitch = clampf(_target_pitch, MIN_PITCH, MAX_PITCH)
	_elevation = clamp_elevation(_target_elevation)
	_apply_transform()


## The controlled XZ clamp. The eye position is derived from focus + pitch/elevation
## and is only height-clamped, so a shallow high-zoom view can put the eye outside the
## district while still looking at a point inside it; the player cannot pan off-block.
func clamp_focus(point: Vector3) -> Vector3:
	var limit := GridManager.get_bounds().end.x + BOUNDS_MARGIN
	return Vector3(clampf(point.x, -limit, limit), point.y, clampf(point.z, -limit, limit))


func clamp_elevation(value: float) -> float:
	return clampf(value, MIN_ELEVATION, MAX_ELEVATION * GridManager.district_size / 400.0)


## Terrain may rise; the camera must never clip into it.
func clamp_height(position: Vector3) -> Vector3:
	var floor_y := TerrainService.get_height_at(position.x, position.z) + MIN_CLEARANCE
	return Vector3(position.x, maxf(position.y, floor_y), position.z)


func get_focus() -> Vector3:
	return _focus


func get_yaw_degrees() -> float:
	return rad_to_deg(_yaw)


func get_pitch_degrees() -> float:
	return _pitch


func get_elevation() -> float:
	return _elevation
