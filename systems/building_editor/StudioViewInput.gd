class_name StudioViewInput
extends Node
## Studio-only input router: the camera half of the Building Creator's pointer
## contract (BC1.3). A session (BC2.1) mounts it next to the Studio view and calls
## handle_input() from its own input path. BuildingStudio is untouched, so its old
## orbit path keeps working until the session swaps this router in.
##
## Ownership, fixed for the Studio:
##   left button   -> tool gesture; the camera never moves on left
##   middle drag   -> orbit
##   right drag    -> pan (content follows the cursor)
##   wheel         -> zoom, anchored on the story-plane point under the cursor
##   F / T / O     -> frame request / top view / oblique view
##
## The router knows no domain. It reports gesture phases, the story-plane hit and
## the viewport-local pointer, and the session decides what a stroke means. No
## InputMap action is added or changed here: the district camera map
## (camera_orbit, camera_pan_drag, camera_zoom_*, ...) stays exactly as it is.
##
## Host contract: bind a Control with mouse_filter = STOP that covers the Studio
## view (the BuildingStudio root, or a view-only Control above the SubViewport).
## A descendant of that host is a panel and owns the pointer; the host itself is
## the view. Do not bind the SubViewportContainer: it is mouse_filter = IGNORE, so
## the hovered control would be the studio root and every press would look like a
## panel press.
##
## bind() resets set_listening(); a session that self-listens calls it after every
## bind. It also clears the session flags (gui blocked, modal, inactive) and
## re-arms the router, so a reused router never inherits the last session's state.
## unbind() drops the capture, stops listening and refuses every entry point until
## the next bind().
##
## A live capture is cancelled by an exclusive Window that becomes visible while
## the router is bound, so a dialog opened mid-stroke cannot leave the stroke
## alive until the next event.

signal tool_gesture(phase: int, plane_hit: Dictionary, viewport_pos: Vector2)
signal view_changed()
signal frame_requested()
## A live capture ended without a normal release. `tool_capture` is true when a
## tool stroke must be rolled back (focus loss, modal, Escape, another button).
signal capture_cancelled(reason: StringName, tool_capture: bool)
signal capture_changed(capturing: bool)

enum Capture { NONE, TOOL, ORBIT, PAN }
enum ToolPhase { PRESS, DRAG, RELEASE }

const ZOOM_STEP := 0.88
const TOOL_BUTTON := MOUSE_BUTTON_LEFT
const ORBIT_BUTTON := MOUSE_BUTTON_MIDDLE
const PAN_BUTTON := MOUSE_BUTTON_RIGHT
const KEY_FRAME := KEY_F
const KEY_TOP_VIEW := KEY_T
const KEY_OBLIQUE_VIEW := KEY_O
const KEY_CANCEL := KEY_ESCAPE

var _host: Control = null
var _viewport: SubViewport = null
var _camera: StudioCamera = null
var _window: Window = null
var _story_plane_y := 0.0
var _active := true
var _listening := false
var _gui_blocked := false
var _modal_open := false
var _capture: int = Capture.NONE
var _pointer := Vector2.ZERO
var _has_pointer := false
## Windows watched for visibility changes, i.e. auto-detected modals.
var _watched_windows: Array[Window] = []


# --- mounting ---------------------------------------------------------------


## `host` is the Control the SubViewport is shown through; its rect is the Studio
## view rectangle. `viewport` is the actual render target (stretch included).
## Every session flag starts clean: a reused router never inherits a stale
## panel block, modal flag or inactive state from the session that just closed.
func bind(host: Control, viewport: SubViewport, camera: StudioCamera) -> void:
	unbind()
	_gui_blocked = false
	_modal_open = false
	_active = true
	_host = host
	_viewport = viewport
	_camera = camera
	if is_instance_valid(_host) and not _host.visibility_changed.is_connected(_on_host_visibility_changed):
		_host.visibility_changed.connect(_on_host_visibility_changed)
	_window = get_window()
	if _window != null and not _window.focus_exited.is_connected(_on_window_focus_exited):
		_window.focus_exited.connect(_on_window_focus_exited)
	_watch_modals()
	set_process_unhandled_input(_listening)


func unbind() -> void:
	cancel_capture(&"unbind")
	_unwatch_modals()
	if is_instance_valid(_host) and _host.visibility_changed.is_connected(_on_host_visibility_changed):
		_host.visibility_changed.disconnect(_on_host_visibility_changed)
	if is_instance_valid(_window) and _window.focus_exited.is_connected(_on_window_focus_exited):
		_window.focus_exited.disconnect(_on_window_focus_exited)
	_window = null
	_host = null
	_viewport = null
	_camera = null
	_has_pointer = false
	_pointer = Vector2.ZERO
	set_listening(false)


## Bound means host, render target and camera are all alive. A host freed without
## unbind() makes the router inert instead of erroring on the next pointer event.
func is_bound() -> bool:
	return is_instance_valid(_host) and is_instance_valid(_viewport) and is_instance_valid(_camera)


func get_camera() -> StudioCamera:
	return _camera


func get_viewport_node() -> SubViewport:
	return _viewport


## The session decides when the Studio owns input. Inactive drops any capture and
## every entry point becomes a no-op, so the district controls keep their events.
func set_active(value: bool) -> void:
	_active = value
	if not _active:
		cancel_capture(&"inactive")


func is_active() -> bool:
	return _active


## Self-listen through `_unhandled_input`. Off by default: BC2.1 may route events
## through handle_input() itself. `_unhandled_input` only runs after the GUI had its
## turn, which is the consumption order the Studio needs.
func set_listening(value: bool) -> void:
	_listening = value
	set_process_unhandled_input(value)


func is_listening() -> bool:
	return _listening


## The selected story's plane height. Every pointer mapping uses it.
func set_story_plane_y(value: float) -> void:
	_story_plane_y = value


func get_story_plane_y() -> float:
	return _story_plane_y


## The GUI-ownership rule: null and the bound host are the Studio view; any other
## visible Control is a panel. Exposed so a session can apply the same rule to its
## own hit testing.
func gui_owns(hovered: Control) -> bool:
	if not is_instance_valid(hovered):
		return false
	if is_instance_valid(_host) and hovered == _host:
		return false
	return hovered.is_visible_in_tree()


## The session sets this while a panel owns the pointer (a flyout, a picker).
func set_gui_blocked(value: bool) -> void:
	_gui_blocked = value


func is_gui_blocked() -> bool:
	return _gui_blocked


## The session sets this while it shows a dialog. A visible exclusive Window in
## the tree is also treated as a modal (a ConfirmationDialog popup).
func set_modal_open(value: bool) -> void:
	_modal_open = value
	if value:
		cancel_capture(&"modal")


func is_capturing() -> bool:
	return _capture != Capture.NONE


func get_capture() -> int:
	return _capture


# --- pointer maths ----------------------------------------------------------


## Studio-view-local pixels -> SubViewport pixels. The container stretches, so
## this is the only correct way to feed the SubViewport camera.
func host_to_viewport(local_pos: Vector2) -> Vector2:
	if not is_instance_valid(_viewport) or not is_instance_valid(_host):
		return local_pos
	var host_size := _host.size
	if host_size.x <= 0.0 or host_size.y <= 0.0:
		return local_pos
	return local_pos * (Vector2(_viewport.size) / host_size)


func viewport_to_host(viewport_pos: Vector2) -> Vector2:
	if not is_instance_valid(_viewport) or not is_instance_valid(_host):
		return viewport_pos
	var view_size := Vector2(_viewport.size)
	if view_size.x <= 0.0 or view_size.y <= 0.0:
		return viewport_pos
	return viewport_pos * (_host.size / view_size)


## The story-plane hit under a SubViewport-local point.
func screen_to_plane(viewport_pos: Vector2) -> Dictionary:
	if not is_instance_valid(_camera):
		return _no_hit(&"unbound")
	return _camera.screen_to_plane(viewport_pos, _story_plane_y)


## The hover hit the session should draw: the story-plane point under the last
## pointer, or no hit while the router is unbound or inactive, a modal is up, the
## pointer is outside the Studio view, or the GUI owns it (a panel, or
## set_gui_blocked). A hover preview therefore cannot show through a flyout or a
## dialog. Miss reasons: &"no_pointer" | &"unbound" | &"inactive" | &"modal" |
## &"outside" | &"gui". Use screen_to_plane() for an explicit point.
func get_pointer_hit() -> Dictionary:
	if not _has_pointer:
		return _no_hit(&"no_pointer")
	if not is_bound():
		return _no_hit(&"unbound")
	if not _active:
		return _no_hit(&"inactive")
	if _modal_now():
		return _no_hit(&"modal")
	if not _inside_host(_pointer):
		return _no_hit(&"outside")
	if _panel_owns_pointer(_pointer):
		return _no_hit(&"gui")
	return screen_to_plane(_pointer)


func get_pointer_position() -> Vector2:
	return _pointer


func has_pointer() -> bool:
	return _has_pointer


# --- the router -------------------------------------------------------------


## Route one event. Positions are converted from window pixels to SubViewport
## pixels. Returns true when the Studio owned the event; the caller then marks the
## event handled. This method never sets input-handled itself, so a direct call
## from a session handler is safe.
func handle_input(event: InputEvent) -> bool:
	if event == null or not _active or not is_bound():
		return false
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		var viewport_pos := host_to_viewport(_local_from_event(button))
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			return handle_wheel(1, viewport_pos)
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			return handle_wheel(-1, viewport_pos)
		match button.button_index:
			TOOL_BUTTON, ORBIT_BUTTON, PAN_BUTTON:
				return handle_pointer_button(button.button_index, button.pressed, viewport_pos)
		return false
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var viewport_pos := host_to_viewport(_local_from_event(motion))
		return handle_pointer_motion(viewport_pos, host_to_viewport(motion.relative))
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		var code := key.keycode if key.keycode != 0 else key.physical_keycode
		return handle_key(code, true)
	return false


func handle_pointer_button(button: int, pressed: bool, viewport_pos: Vector2) -> bool:
	if not _active or not is_bound():
		return false
	_pointer = viewport_pos
	_has_pointer = true
	if not pressed:
		# A modal seen at release must never commit the live tool stroke: the
		# dialog may have taken the press and left the capture open.
		if _capture == Capture.TOOL and _modal_now():
			cancel_capture(&"modal")
			return true
		return _release(button)
	if _modal_now():
		cancel_capture(&"modal")
		return false
	if button == TOOL_BUTTON or button == ORBIT_BUTTON or button == PAN_BUTTON:
		if _panel_owns_pointer(viewport_pos):
			return false
	match button:
		TOOL_BUTTON:
			if _capture != Capture.NONE:
				cancel_capture(&"interrupted")
			_capture = Capture.TOOL
			capture_changed.emit(true)
			tool_gesture.emit(ToolPhase.PRESS, screen_to_plane(viewport_pos), viewport_pos)
			return true
		ORBIT_BUTTON:
			return _begin_camera_capture(Capture.ORBIT)
		PAN_BUTTON:
			return _begin_camera_capture(Capture.PAN)
	return false


func handle_pointer_motion(viewport_pos: Vector2, relative: Vector2) -> bool:
	if not _active or not is_bound():
		return false
	_pointer = viewport_pos
	_has_pointer = true
	if _capture != Capture.NONE and _modal_now():
		cancel_capture(&"modal")
		return false
	match _capture:
		Capture.TOOL:
			tool_gesture.emit(ToolPhase.DRAG, screen_to_plane(viewport_pos), viewport_pos)
			return true
		Capture.ORBIT:
			if _camera != null and not relative.is_zero_approx():
				_camera.orbit(relative.x, relative.y)
				view_changed.emit()
			return true
		Capture.PAN:
			if _camera != null and _camera.pan_by_screen(relative):
				view_changed.emit()
			return true
	return false


func handle_wheel(step: int, viewport_pos: Vector2) -> bool:
	if not _active or step == 0 or not is_bound():
		return false
	_pointer = viewport_pos
	_has_pointer = true
	if _modal_now():
		cancel_capture(&"modal")
		return false
	if _panel_owns_pointer(viewport_pos):
		return false
	if _camera == null:
		return false
	if _camera.zoom_by_at(pow(ZOOM_STEP, float(step)), viewport_pos, _story_plane_y):
		view_changed.emit()
	return true


func handle_key(keycode: int, pressed: bool) -> bool:
	if not pressed or not _active or not is_bound():
		return false
	if keycode == KEY_CANCEL:
		if _capture == Capture.NONE:
			return false
		cancel_capture(&"escape")
		return true
	if _modal_now():
		cancel_capture(&"modal")
		return false
	if _text_input_has_focus():
		return false
	match keycode:
		KEY_FRAME:
			frame_requested.emit()
			return true
		KEY_TOP_VIEW:
			if _camera == null:
				return false
			_camera.top_view()
			view_changed.emit()
			return true
		KEY_OBLIQUE_VIEW:
			if _camera == null:
				return false
			_camera.oblique_view()
			view_changed.emit()
			return true
	return false


## Drop the live capture. A live tool stroke is reported through
## capture_cancelled() so the session rolls its draft back; camera captures only
## stop. Idempotent: no capture, no signal.
func cancel_capture(reason: StringName = &"cancelled") -> void:
	if _capture == Capture.NONE:
		return
	var was_tool := _capture == Capture.TOOL
	_capture = Capture.NONE
	capture_changed.emit(false)
	capture_cancelled.emit(reason, was_tool)


## `F` asks the session for the bounds; BC2.1 answers with camera.frame_aabb().
func request_frame() -> void:
	if _active and is_bound():
		frame_requested.emit()


func top_view() -> void:
	if not is_instance_valid(_camera):
		return
	_camera.top_view()
	view_changed.emit()


func oblique_view() -> void:
	if not is_instance_valid(_camera):
		return
	_camera.oblique_view()
	view_changed.emit()


func frame_aabb(bounds: AABB) -> void:
	if not is_instance_valid(_camera):
		return
	_camera.frame_aabb(bounds)
	view_changed.emit()


func frame_rect(rect: Rect2) -> void:
	if not is_instance_valid(_camera):
		return
	_camera.frame_rect(rect)
	view_changed.emit()


func frame_points(points: PackedVector3Array) -> void:
	if not is_instance_valid(_camera):
		return
	_camera.frame_points(points)
	view_changed.emit()


# --- internals --------------------------------------------------------------


func _unhandled_input(event: InputEvent) -> void:
	if not _listening or not _active:
		return
	if handle_input(event):
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			cancel_capture(&"focus_lost")
		NOTIFICATION_EXIT_TREE:
			cancel_capture(&"exit_tree")


func _on_window_focus_exited() -> void:
	cancel_capture(&"focus_lost")


# --- auto-detected modals ---------------------------------------------------


## Watch every Window in the tree: an exclusive dialog that becomes visible while
## a capture is live ends the capture at once. Signal-driven, so no tree walk is
## needed per pointer motion.
func _watch_modals() -> void:
	var tree := get_tree()
	if tree == null:
		return
	if not tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.connect(_on_tree_node_added)
	if not tree.node_removed.is_connected(_on_tree_node_removed):
		tree.node_removed.connect(_on_tree_node_removed)
	for node in tree.root.find_children("*", "Window", true, false):
		_watch_window(node as Window)


func _unwatch_modals() -> void:
	var tree := get_tree()
	if tree != null:
		if tree.node_added.is_connected(_on_tree_node_added):
			tree.node_added.disconnect(_on_tree_node_added)
		if tree.node_removed.is_connected(_on_tree_node_removed):
			tree.node_removed.disconnect(_on_tree_node_removed)
	for window in _watched_windows:
		if is_instance_valid(window) and window.visibility_changed.is_connected(_on_window_visibility_changed):
			window.visibility_changed.disconnect(_on_window_visibility_changed)
	_watched_windows.clear()


func _watch_window(window: Window) -> void:
	if not is_instance_valid(window):
		return
	var id := window.get_instance_id()
	for index in _watched_windows.size():
		var watched := _watched_windows[index]
		if is_instance_valid(watched) and watched.get_instance_id() == id:
			return
	_watched_windows.append(window)
	if not window.visibility_changed.is_connected(_on_window_visibility_changed):
		window.visibility_changed.connect(_on_window_visibility_changed)


func _on_tree_node_added(node: Node) -> void:
	if node is Window:
		_watch_window(node as Window)


func _on_tree_node_removed(node: Node) -> void:
	if not (node is Window):
		return
	if is_instance_valid(node):
		var window := node as Window
		if window.visibility_changed.is_connected(_on_window_visibility_changed):
			window.visibility_changed.disconnect(_on_window_visibility_changed)
	_prune_watched_windows()


func _on_window_visibility_changed() -> void:
	if _capture == Capture.NONE:
		return
	if _modal_window_open():
		cancel_capture(&"modal")


func _modal_window_open() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var main := tree.root
	for window in _watched_windows:
		if not is_instance_valid(window) or window == main:
			continue
		if window.visible and window.exclusive:
			return true
	return false


func _prune_watched_windows() -> void:
	var live: Array[Window] = []
	for window in _watched_windows:
		if is_instance_valid(window):
			live.append(window)
	_watched_windows = live


func _enter_tree() -> void:
	_watch_modals()


func _exit_tree() -> void:
	_unwatch_modals()


func _on_host_visibility_changed() -> void:
	if _host == null or not is_instance_valid(_host) or not _host.is_visible_in_tree():
		cancel_capture(&"hidden")


func _begin_camera_capture(mode: int) -> bool:
	if _capture != Capture.NONE:
		cancel_capture(&"interrupted")
	_capture = mode
	capture_changed.emit(true)
	return true


func _release(button: int) -> bool:
	match button:
		TOOL_BUTTON:
			if _capture != Capture.TOOL:
				return false
			tool_gesture.emit(ToolPhase.RELEASE, screen_to_plane(_pointer), _pointer)
		ORBIT_BUTTON:
			if _capture != Capture.ORBIT:
				return false
		PAN_BUTTON:
			if _capture != Capture.PAN:
				return false
		_:
			return false
	_capture = Capture.NONE
	capture_changed.emit(false)
	return true


## Local Studio-view pixels from a window-space event.
func _local_from_event(event: InputEvent) -> Vector2:
	if not (event is InputEventMouse):
		return Vector2.ZERO
	var mouse := event as InputEventMouse
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return mouse.position
	return _host.get_global_transform_with_canvas().affine_inverse() * mouse.position


## A press or wheel must start inside the Studio view rectangle. A capture that
## began inside may leave it.
func _inside_host(viewport_pos: Vector2) -> bool:
	if not is_instance_valid(_host):
		return true
	return Rect2(Vector2.ZERO, _host.size).has_point(viewport_to_host(viewport_pos))


func _panel_owns_pointer(viewport_pos: Vector2) -> bool:
	if _gui_blocked:
		return true
	if not _inside_host(viewport_pos):
		return true
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return false
	var viewport := _host.get_viewport()
	if viewport == null or not viewport.has_method("gui_get_hovered_control"):
		return false
	return gui_owns(viewport.gui_get_hovered_control())


func _text_input_has_focus() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var focus := tree.root.gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


## One predicate for every path: the session flag, the shared MODAL state, or a
## visible exclusive Window. The watcher keeps that window list current, so a
## dialog the session never flagged still blocks a press, the wheel, a key, the
## hover hit and a tool release.
func _modal_now() -> bool:
	if _modal_open:
		return true
	if GameState.play_state == GameState.PlayState.MODAL:
		return true
	return _modal_window_open()


func _no_hit(reason: StringName) -> Dictionary:
	return {
		"hit": false,
		"position": Vector3.ZERO,
		"plane": Vector2.ZERO,
		"distance": 0.0,
		"normal": Vector3.UP,
		"plane_y": _story_plane_y,
		"reason": reason,
	}
