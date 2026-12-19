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

## Edge scroll can be switched off in settings (controls/edge_pan); WASD still works.
@export var edge_pan_enabled := true
@export var pan_speed := PAN_SPEED
## Camera settings (PLAN §3.5). Percent / 100 from controls/pan_speed and
## controls/zoom_speed; 1.0 reproduces the original feel exactly.
var pan_speed_scale: float = 1.0
var zoom_speed_scale: float = 1.0
## controls/invert_orbit: negates both orbit axes when true.
var invert_orbit: bool = false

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


func _ready() -> void:
	snap_to_target()
	if not EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	if EventBus.setting_changed.is_connected(_on_setting_changed):
		EventBus.setting_changed.disconnect(_on_setting_changed)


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


func _process(delta: float) -> void:
	# A modal owns the pointer and the keyboard; the world camera must not drift behind it.
	if GameState.play_state == GameState.PlayState.MODAL:
		return
	# A full-screen editor (the Building Studio) disables the world viewport's
	# input; WASD must not pan the district behind it. Damping still settles.
	# Typing in a HUD search field must not pan the world either.
	if not _district_input_blocked() and not _text_input_has_focus():
		_poll_pan(delta)
	var blend := 1.0 - exp(-DAMPING * delta)
	_focus = _focus.lerp(_target_focus, blend)
	_yaw = lerp_angle(_yaw, _target_yaw, blend)
	_pitch = lerpf(_pitch, _target_pitch, blend)
	_elevation = lerpf(_elevation, _target_elevation, blend)
	_apply_transform()


func _unhandled_input(event: InputEvent) -> void:
	# A modal owns the pointer and the keyboard; camera keys, orbit and drag stand down.
	if GameState.play_state == GameState.PlayState.MODAL:
		return
	if event.is_action_pressed("camera_orbit"):
		_orbiting = true
		_consume()
		return
	if event.is_action_released("camera_orbit"):
		_orbiting = false
		return
	if event.is_action_pressed("camera_pan_drag"):
		_dragging = true
		_consume()
		return
	if event.is_action_released("camera_pan_drag"):
		_dragging = false
		return
	if event.is_action_pressed("camera_zoom_in"):
		zoom_by(0.88)
		_consume()
		return
	if event.is_action_pressed("camera_zoom_out"):
		zoom_by(1.14)
		_consume()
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
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _orbiting:
			var direction := -1.0 if invert_orbit else 1.0
			_target_yaw -= deg_to_rad(motion.relative.x * ORBIT_DEGREES_PER_PIXEL) * direction
			_target_pitch = clampf(
				_target_pitch + motion.relative.y * ORBIT_DEGREES_PER_PIXEL * direction,
				MIN_PITCH,
				MAX_PITCH
			)
			_consume()
		elif _dragging:
			_drag_pan(motion.relative)


func _poll_pan(delta: float) -> void:
	var input := Input.get_vector(
		"camera_pan_left", "camera_pan_right", "camera_pan_forward", "camera_pan_back"
	)
	if edge_pan_enabled and _mouse_in_world():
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
func drag_pan(relative: Vector2) -> void:
	var speed := _elevation * DRAG_METRES_PER_PIXEL * pan_speed_scale
	_target_focus -= (_right() * relative.x - _forward() * relative.y) * speed
	_target_focus = clamp_focus(_target_focus)


func _drag_pan(relative: Vector2) -> void:
	var speed := _elevation * DRAG_METRES_PER_PIXEL * pan_speed_scale
	_target_focus -= (_right() * relative.x - _forward() * relative.y) * speed
	_target_focus = clamp_focus(_target_focus)
	_consume()


## One 45-degree yaw step; direction +1 is Q, -1 is E.
func step_yaw(direction: int) -> void:
	_target_yaw += deg_to_rad(YAW_STEP_DEGREES) * signf(float(direction))


## Multiplicative wheel zoom, clamped to the 10..350 m elevation band.
## zoom_speed_scale scales the exponent so 1.0 keeps the exact old step.
func zoom_by(factor: float) -> void:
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


# --- test / lane control surface -------------------------------------------

## Frame an inspectable (a Node3D for now) or the whole district when null.
func frame(target: Object) -> void:
	if target is Node3D:
		frame_position((target as Node3D).global_position, 18.0)
	else:
		frame_position(Vector3.ZERO, 190.0)


## Move the view to a ground point and choose an elevation from the target radius.
func frame_position(point: Vector3, radius: float = 20.0) -> void:
	_target_focus = clamp_focus(Vector3(point.x, 0.0, point.z))
	_target_elevation = clamp_elevation(maxf(radius * 4.0, MIN_ELEVATION))


## Set the whole view at once (startup, tests, save restore) and apply it immediately.
func set_view(focus: Vector3, yaw_degrees: float, pitch_degrees: float, elevation: float) -> void:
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
