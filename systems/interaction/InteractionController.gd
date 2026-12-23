class_name InteractionController
extends Node
## The one pointer pipeline (skills/11 §1-§5). It sits inside WorldViewport, under
## World, and is the only node that reads the mouse for authoring:
##
##   1. read the pointer and the modifiers
##   2. if the GUI owns the pointer, clear the preview and stop
##   3. ground_hit = TerrainService.raycast_ground(...)
##   4. the active tool's handle_pointer(event, ground_hit) — the tool may consume
##   5. else the idle hover pick (throttled to 30 Hz) -> SelectionService
##
## It also owns the drag state machine (IDLE/ARMED/DRAGGING/COMMITTED/CANCELLED), the
## marquee (four corner rays, plan polygon), selection without a tool, the keyboard
## shortcuts of skill 11 §8, and the Ctrl+Z guard that refuses an undo mid-stroke.
##
## It never types a tool: any ToolBase behind ToolService gets the same pipeline, and
## a tool that wants the marquee implements set_marquee_polygon(polygon).

enum DragState { IDLE, ARMED, DRAGGING, COMMITTED, CANCELLED }

signal drag_state_changed(state: int)
signal marquee_changed(polygon: PackedVector2Array)
## A held gesture was rolled back (CR-092); nothing was committed.
signal gesture_cancelled(reason: StringName)

const HOVER_HZ := 30.0
const DRAG_THRESHOLD_PX := 4.0
## Right button: a press starts a candidate; past this travel it is a pan, else a click.
const RIGHT_DRAG_THRESHOLD_PX := 6.0
const MARQUEE_MIN_PIXELS := 6.0
const MAX_RAY_DISTANCE := 4000.0
const ROAD_PICK_RADIUS_M := 40.0
const ROAD_WRAPPER_CACHE_MAX := 64
const TOOL_ACTION_PREFIX := "tool:"

## Test/lane seams. Every one is optional and every production path has a default.
var camera_override: Camera3D = null
var ground_hit_provider: Callable = Callable() ## (screen: Vector2) -> Dictionary
var road_pick: Callable = Callable() ## (xz: Vector2) -> Object
var ghost: GhostPreview = null
var prop_field: PropField = null
var max_ray_distance := MAX_RAY_DISTANCE

var _state: int = DragState.IDLE
var _press_screen := Vector2.ZERO
var _pointer_screen := Vector2.ZERO
var _hover_accum := 0.0
var _hover_target: Object = null
var _marquee := PackedVector2Array()
var _road_wrappers: Dictionary = {} ## StringName (segment id) -> RoadInspectTarget
## Left-drag with no tool grabs the map: armed on the press, panning once the
## pointer travels past the drag threshold. A press that never moves stays a click.
var _pan_armed := false
var _panning := false
## True from a left press on the map to its release, wherever the release lands.
var _left_held := false
## Right button (F3): a press is a candidate. Moving past RIGHT_DRAG_THRESHOLD_PX pans
## and keeps the stroke and tool; a release without moving is a click that cancels
## the live stroke, or puts the tool away when no stroke is live.
var _right_pressed := false
var _right_panning := false
var _right_press_screen := Vector2.ZERO
## The tool that took the left press, and whether it already had a draft open then.
var _press_tool: ToolBase = null
var _armed_before_press := false
## After a cancelled press the late release belongs to nobody until the next press.
var _swallow_left_release := false
## Buttons that real events have shown held. Synthetic events carry no mask.
var _seen_mask := 0


func _ready() -> void:
	if not EventBus.ui_mode_changed.is_connected(_on_ui_mode_changed):
		EventBus.ui_mode_changed.connect(_on_ui_mode_changed)


func _exit_tree() -> void:
	if EventBus.ui_mode_changed.is_connected(_on_ui_mode_changed):
		EventBus.ui_mode_changed.disconnect(_on_ui_mode_changed)
	_road_wrappers.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_gesture(&"focus_lost")


# --- held gestures (CR-092) -------------------------------------------------

## True while a pointer button that went down on the map is still held.
func has_held_gesture() -> bool:
	return _left_held or _pan_armed or _right_pressed or _camera_is_capturing()


## Rolls a held gesture back to its press and commits nothing. Without a held button it
## does nothing, so a click-move-click road or lot outline keeps its points.
func cancel_gesture(reason: StringName) -> void:
	if not has_held_gesture():
		return
	var left := _left_held
	var tool := _press_tool
	_left_held = false
	_pan_armed = false
	_panning = false
	_right_pressed = false
	_right_panning = false
	_press_tool = null
	_seen_mask = 0
	var camera := _camera()
	if camera != null and camera.has_method(&"release_capture"):
		camera.call(&"release_capture")
	if left:
		_swallow_left_release = true
		if tool != null and is_instance_valid(tool):
			GestureRollback.roll_back(tool, _armed_before_press)
		_cancel_stroke()
	gesture_cancelled.emit(reason)


func _camera_is_capturing() -> bool:
	var camera := _camera() if is_inside_tree() else null
	return camera != null and camera.has_method(&"is_capturing") and bool(camera.call(&"is_capturing"))


## Backstop for a release that never came: once real events have shown the button held,
## an event without it ends the gesture.
func _check_buttons(event: InputEventMouse) -> void:
	var held := 0
	if _left_held:
		held |= MOUSE_BUTTON_MASK_LEFT
	if _right_pressed:
		held |= MOUSE_BUTTON_MASK_RIGHT
	if (_seen_mask & held & ~event.button_mask) != 0:
		cancel_gesture(&"focus_lost")
	else:
		_seen_mask |= event.button_mask


## A full-screen editor turns the world viewport's input off, so a release cannot arrive.
func _world_input_blocked() -> bool:
	var viewport := get_viewport()
	return viewport is SubViewport and (viewport as SubViewport).gui_disable_input


# --- the 5-step pipeline ----------------------------------------------------

func _process(delta: float) -> void:
	if GameState.play_state == GameState.PlayState.MODAL:
		cancel_gesture(&"modal")
		return
	if _world_input_blocked():
		cancel_gesture(&"blocked")
	if _gui_owns_pointer():
		_clear_hover()
		return
	_hover_accum += delta
	if _hover_accum < 1.0 / HOVER_HZ:
		return
	_hover_accum = 0.0
	if is_stroke_active():
		return
	var tool := get_active_tool()
	if tool != null and tool.is_armed():
		return
	_set_hover(pick(_ground_hit(_viewport_mouse())))


func _unhandled_input(event: InputEvent) -> void:
	# A modal owns the pointer and the keyboard; do not consume the event, so Esc
	# still reaches ModalHost.
	if GameState.play_state == GameState.PlayState.MODAL:
		# A sheet can open under a held button: that gesture ends without a commit, and
		# the event is left for the modal.
		cancel_gesture(&"modal")
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if _handle_shortcut(key):
				return
		return

	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	var pointer := event as InputEventMouse
	# Motion only: the release of a held button also arrives without its own bit.
	if event is InputEventMouseMotion:
		_check_buttons(pointer)
	if _is_left_release(event) and _swallow_left_release:
		_swallow_left_release = false
		_consume()
		return
	if _gui_owns_pointer() and not _right_pressed:
		# A HUD panel takes new presses, never the end of a gesture that began on the
		# map: dropping that release left the brush raising ground with no button down.
		if _left_held and _is_left_release(event):
			_release_at_last_map_point(pointer as InputEventMouseButton)
			_consume()
			return
		if _panning and event is InputEventMouseMotion:
			_handle_motion(pointer, event)
			return
		_clear_hover()
		return

	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		# Middle-drag orbits and the wheel zooms: both belong to the camera.
		if button.button_index in [
			MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT,
		]:
			return
		if button.button_index == MOUSE_BUTTON_RIGHT:
			_handle_right_button(button)
			return
		if button.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_button(button)
		return

	if event is InputEventMouseMotion:
		_handle_motion(pointer, event)
		return


func _handle_right_button(button: InputEventMouseButton) -> void:
	if button.pressed:
		_right_pressed = true
		_right_panning = false
		_right_press_screen = button.position
		_seen_mask |= button.button_mask
		# Consume the press so the camera's own right-drag cannot also start: this
		# controller drives RTSCamera3D.drag_pan() once the pointer passes the threshold.
		_consume()
		return
	if not _right_pressed:
		return
	var was_panning := _right_panning
	_right_pressed = false
	_right_panning = false
	_end_camera_drag()
	if not was_panning:
		_right_click()
	_consume()


## Right click with no motion: cancel the live stroke if there is one, otherwise put
## the tool away. A live stroke keeps its tool, so the next right click puts it away.
func _right_click() -> void:
	var tool := get_active_tool()
	if _state == DragState.ARMED or _state == DragState.DRAGGING \
			or (tool != null and tool.is_armed()):
		ToolService.cancel()
		_marquee = PackedVector2Array()
		_set_state(DragState.CANCELLED)
	else:
		ToolService.deactivate()


func _is_left_release(event: InputEvent) -> bool:
	var button := event as InputEventMouseButton
	return button != null and button.button_index == MOUSE_BUTTON_LEFT and not button.pressed


## The release landed on a panel, so finish where the pointer last was on the map:
## that is the preview the player saw, and nothing gets placed underneath the panel.
func _release_at_last_map_point(button: InputEventMouseButton) -> void:
	var release := button.duplicate() as InputEventMouseButton
	release.position = _pointer_screen
	_handle_left_button(release)


func _handle_left_button(button: InputEventMouseButton) -> void:
	_pointer_screen = button.position
	_left_held = button.pressed
	var tool := get_active_tool()
	if button.pressed:
		_press_screen = button.position
		_swallow_left_release = false
		_pan_armed = false
		_panning = false
		_seen_mask |= button.button_mask
		_press_tool = tool
		_armed_before_press = tool != null and tool.is_armed()
		_marquee = PackedVector2Array()
		_set_state(DragState.ARMED)
		var hit := _ground_hit(button.position)
		if tool != null:
			if tool.handle_pointer(button, hit):
				_consume()
			return
		# No tool active: a click is an inspection, not an authoring gesture, and a
		# drag from the same press grabs the map (see _handle_motion).
		SelectionService.set_selection(pick(hit))
		_set_state(DragState.COMMITTED)
		if not _left_held:
			_consume()
			return # a selection listener changed the mode and ended this press
		_pan_armed = true
		_panning = false
		_consume()
		return

	if _pan_armed:
		var was_panning := _panning
		_pan_armed = false
		_panning = false
		_end_camera_drag()
		if was_panning or tool == null:
			_consume()
			return
	var hit := _ground_hit(button.position)
	if _state == DragState.DRAGGING:
		_update_marquee(button.position)
	if tool != null:
		if _marquee.size() >= 3 and tool.has_method(&"set_marquee_polygon"):
			tool.call(&"set_marquee_polygon", _marquee)
		var consumed := tool.handle_pointer(button, hit)
		if not consumed and _state == DragState.ARMED:
			# A tool may take the press and ignore the release; the gesture still ends.
			consumed = true
		_marquee = PackedVector2Array()
		if _state == DragState.ARMED or _state == DragState.DRAGGING:
			_set_state(DragState.COMMITTED)
		if consumed:
			_consume()
		return
	_marquee = PackedVector2Array()
	if _state == DragState.ARMED or _state == DragState.DRAGGING:
		_set_state(DragState.COMMITTED)


func _handle_motion(motion: InputEventMouse, _event: InputEvent) -> void:
	_pointer_screen = motion.position
	if _right_pressed:
		if not _right_panning \
				and motion.position.distance_to(_right_press_screen) > RIGHT_DRAG_THRESHOLD_PX:
			_right_panning = true
			_pan_camera(_right_press_screen, motion.position)
		elif _right_panning:
			_pan_camera_by(_event as InputEventMouseMotion)
		_consume()
		return
	if _pan_armed and get_active_tool() == null:
		if not _panning and motion.position.distance_to(_press_screen) >= DRAG_THRESHOLD_PX:
			_panning = true
			_pan_camera(_press_screen, motion.position)
			_consume()
			return
		if _panning:
			_pan_camera_by(_event as InputEventMouseMotion)
			_consume()
			return
	if _state == DragState.ARMED:
		if motion.position.distance_to(_press_screen) >= DRAG_THRESHOLD_PX:
			_set_state(DragState.DRAGGING)
	if _state == DragState.DRAGGING:
		_update_marquee(motion.position)
	var tool := get_active_tool()
	if tool == null:
		return
	if tool.handle_pointer(_event, _ground_hit(motion.position)):
		_consume()


# --- keyboard (skills/11 §8) ------------------------------------------------

func _handle_shortcut(key: InputEventKey) -> bool:
	if GameState.play_state == GameState.PlayState.MODAL:
		return false
	if _text_input_has_focus():
		return false
	if key.is_action_pressed("ui_cancel"):
		_escape()
		return true
	# HUD v2: the keys follow project.godot and GameState.MODE_ORDER: 1 Terrain
	# (internal landscape), 2 Build, 3 Community, 4 Settings. Data left the mode
	# order and its action has no events; the branch stays harmless for a caller that
	# still sends it, and GameState lands it on Community. `has_action` keeps a
	# project without the action from pushing an error.
	if key.is_action_pressed("mode_build"):
		GameState.set_mode(GameState.Mode.BUILD)
		_consume()
		return true
	if key.is_action_pressed("mode_community"):
		GameState.set_mode(GameState.Mode.COMMUNITY)
		_consume()
		return true
	if InputMap.has_action(&"mode_landscape") and key.is_action_pressed("mode_landscape"):
		GameState.set_mode(GameState.Mode.LANDSCAPE)
		_consume()
		return true
	if key.is_action_pressed("mode_settings"):
		GameState.set_mode(GameState.Mode.SETTINGS)
		_consume()
		return true
	if InputMap.has_action(&"mode_data") and key.is_action_pressed("mode_data"):
		GameState.set_mode(GameState.Mode.DATA)
		_consume()
		return true
	if key.is_action_pressed("mode_cycle"):
		GameState.cycle_mode()
		_consume()
		return true
	if key.is_action_pressed("mode_build_last"):
		GameState.set_mode(GameState.Mode.BUILD)
		_consume()
		return true
	if key.is_action_pressed("demolish"):
		if has_held_gesture():
			_consume()
			return true
		request_demolish_selection()
		_consume()
		return true
	if key.is_action_pressed("grid_snap_toggle"):
		GridManager.toggle_grid()
		EventBus.toast.emit(0, "Grid snap %s." % ("on" if GridManager.grid_enabled else "off"))
		_consume()
		return true
	if key.is_action_pressed("pause"):
		GameClock.toggle_pause()
		_consume()
		return true
	if key.is_action_pressed("screenshot"):
		_save_screenshot()
		_consume()
		return true
	# Everything else is the active tool's: R/,/. rotate, Enter commits, M/A/P are the
	# road tool's keyboard fallbacks. A tool answers through handle_pointer (PlaceBuilding,
	# Parcel) or its own handle_key (Road), so no lane's key map is copied here.
	var tool := get_active_tool()
	if tool == null:
		return false
	var hit := _ground_hit(_viewport_mouse())
	if tool.handle_pointer(key, hit):
		_consume()
		return true
	if tool.has_method(&"handle_key") and bool(tool.call(&"handle_key", key)):
		_consume()
		return true
	return false


## Esc cascade: end the held gesture alone, then cancel an open draft, then put the tool
## away, then let go of the selection.
## With nothing left to cancel, Esc asks the HUD for the game menu (PLAN §3.4).
func _escape() -> void:
	if has_held_gesture():
		cancel_gesture(&"escape")
		_consume()
		return
	var tool := get_active_tool()
	if _state == DragState.ARMED or _state == DragState.DRAGGING \
			or (tool != null and tool.is_armed()):
		ToolService.cancel()
		_marquee = PackedVector2Array()
		_set_state(DragState.CANCELLED)
	elif tool != null:
		ToolService.deactivate()
		_set_state(DragState.CANCELLED)
	elif SelectionService.has_selection():
		SelectionService.clear_selection()
	else:
		EventBus.action_requested.emit(&"open_game_menu", null)
	_consume()


func _on_ui_mode_changed(_mode: StringName) -> void:
	# Authoring tools belong to Build, Community and Terrain (internal landscape;
	# PROPOSAL.md §8.1). Leaving them must drop the tool, or its draft and ghost
	# would stay on screen with nothing to clear them (the same rule ParcelRoot applies
	# to its own tool). A held gesture never carries over into another mode.
	cancel_gesture(&"mode")
	if not GameState.is_authoring_mode(GameState.mode):
		if ToolService.get_active_tool() != null:
			ToolService.deactivate()
		_cancel_stroke()


## Ctrl+Z is a no-op while a stroke is live: undoing mid-stroke corrupts the
## command's before/after snapshot (skills/11 §8).
func request_undo() -> bool:
	if is_stroke_active():
		return false
	if not CommandStack.can_undo():
		return false
	return CommandStack.undo()


## True while a drag rectangle is meaningful: a tool must opt in with
## wants_marquee_rect(), because a drag is a line of single demolitions for the other
## Bulldoze gesture and a rectangle would be a lie there.
func is_dragging_marquee() -> bool:
	if _state != DragState.DRAGGING:
		return false
	var tool := get_active_tool()
	if tool == null or not tool.has_method(&"wants_marquee_rect"):
		return false
	return bool(tool.call(&"wants_marquee_rect"))


## The live drag rectangle in screen pixels, from the press to the pointer.
func get_marquee_screen_rect() -> Rect2:
	if not is_dragging_marquee():
		return Rect2()
	var from := Vector2(
		minf(_press_screen.x, _pointer_screen.x), minf(_press_screen.y, _pointer_screen.y)
	)
	var to := Vector2(
		maxf(_press_screen.x, _pointer_screen.x), maxf(_press_screen.y, _pointer_screen.y)
	)
	return Rect2(from, to - from)


## Delete removes the selection at once through the owner's undoable command and
## posts an Undo notice (PLAN §2: undo replaces confirmation).
func request_demolish_selection() -> bool:
	var target := SelectionService.get_selected()
	if target == null or not is_instance_valid(target):
		_post_refusal("Select a building, road, lot or prop to remove it.")
		return false
	var payload: Object = target
	if target is RoadInspectTarget:
		payload = (target as RoadInspectTarget).segment
	if not _is_demolishable(payload):
		_post_refusal("Only buildings, roads, lots and props can be removed. Select one of those, then try again.")
		return false
	if payload is PropHandle and prop_field != null and is_instance_valid(prop_field) \
			and not prop_field.has_prop((payload as PropHandle).id):
		_post_refusal("That prop is already gone. Pick another prop.")
		return false
	var title := _title_of(payload)
	var focus := _focus_of(payload)
	var commits: Array[int] = [0]
	var on_committed := func(_cmd: EditorCommand) -> void:
		commits[0] += 1
	var explained: Array[int] = [0]
	var on_notice := func(_notice: Dictionary) -> void:
		explained[0] += 1
	EventBus.command_committed.connect(on_committed)
	EventBus.notice_posted.connect(on_notice)
	EventBus.action_requested.emit(&"demolish", payload)
	if EventBus.command_committed.is_connected(on_committed):
		EventBus.command_committed.disconnect(on_committed)
	EventBus.notice_posted.disconnect(on_notice)
	if commits[0] == 0:
		# The owner gives its own reason when it refuses; do not talk over it.
		if explained[0] == 0:
			_post_refusal("That is already gone. Select another target to remove.")
		return false
	EventBus.notice_posted.emit({"text": "Removed %s." % title, "undo": true, "focus": focus})
	return true


func _is_demolishable(payload: Object) -> bool:
	return payload is BuildingInstance or payload is ZoneParcel \
			or payload is RoadSegment or payload is PropHandle


func _post_refusal(text: String) -> void:
	EventBus.notice_posted.emit({"text": text, "severity": 1})


## Where the "Show me" button frames the removed or refused target.
func _focus_of(target: Object) -> Vector3:
	if target is BuildingInstance:
		return (target as BuildingInstance).transform.origin
	if target is PropHandle:
		return (target as PropHandle).position
	if target is ZoneParcel:
		var centroid := (target as ZoneParcel).get_centroid()
		return Vector3(centroid.x, 0.0, centroid.y)
	if target is RoadSegment:
		var segment := target as RoadSegment
		if segment.get_length() > 0.0:
			return segment.sample_point(segment.get_length() * 0.5)
		return Vector3.ZERO
	if target != null and is_instance_valid(target) and target.has_method("get_world_anchor"):
		var anchor: Variant = target.call("get_world_anchor")
		if anchor is Vector3:
			return anchor as Vector3
	return Vector3.ZERO


# --- pick (skills/11 §3) ----------------------------------------------------

## Building instance, then prop, then parcel, then road, then terrain. A prop sits
## on a lot and is drawn on top of it, so clicking a bench must select the bench, not
## the lot under it. Terrain has no inspectable of its own, so null is the honest
## answer for it.
func pick(ground_hit: Dictionary) -> Object:
	if not bool(ground_hit.get("hit", false)):
		return null
	var position: Variant = ground_hit.get("position")
	if not (position is Vector3):
		return null
	var point: Vector3 = position
	return pick_at(Vector2(point.x, point.z))


func pick_at(xz: Vector2) -> Object:
	var building := _building_at(xz)
	if building != null:
		return building
	var prop := _prop_at(xz)
	if prop != null:
		return prop
	var parcel := _parcel_at(xz)
	if parcel != null:
		return parcel
	var road := _road_at(xz)
	if road != null:
		return _wrap_road(road)
	return null


func _building_at(xz: Vector2) -> Object:
	var buildings: Object = ServiceLocator.get_service(&"buildings")
	if buildings == null or not buildings.has_method(&"query_at"):
		return null
	return buildings.call(&"query_at", xz)


func _prop_at(xz: Vector2) -> Object:
	if prop_field == null or not is_instance_valid(prop_field):
		return null
	return prop_field.query_at(xz)


func _parcel_at(xz: Vector2) -> Object:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null or not parcels.has_method(&"parcel_at"):
		return null
	return parcels.call(&"parcel_at", xz)


## The road whose full cross-section contains `xz`, sidewalks included.
## The controller picks at 30 Hz and SelectionService compares hover targets by
## identity. A fresh wrapper per pick therefore fired `hover_changed` 30 times a
## second over a road (the minimap repainted each time) and allocated a Resource per
## sample. One wrapper per segment id, reused until that segment is replaced.
func _wrap_road(segment: RoadSegment) -> RoadInspectTarget:
	var segment_id := segment.id
	if segment_id != &"":
		var cached: Variant = _road_wrappers.get(segment_id)
		if cached is RoadInspectTarget:
			var wrapper: RoadInspectTarget = cached
			if is_instance_valid(wrapper) and wrapper.segment == segment:
				return wrapper
	if _road_wrappers.size() >= ROAD_WRAPPER_CACHE_MAX:
		_road_wrappers.clear()
	var fresh := RoadInspectTarget.wrap(segment)
	if fresh != null and segment_id != &"":
		_road_wrappers[segment_id] = fresh
	return fresh


func _road_at(xz: Vector2) -> RoadSegment:
	if road_pick.is_valid():
		var picked: Variant = road_pick.call(xz)
		return picked as RoadSegment if picked is RoadSegment else null
	if not RoadService.is_ready():
		return null
	var nearest := RoadService.nearest_segment(xz, ROAD_PICK_RADIUS_M)
	if nearest.is_empty():
		return null
	var segment := RoadService.get_segment(StringName(nearest.get("segment_id", &"")))
	if segment == null or segment.profile == null:
		return null
	if float(nearest.get("distance", INF)) > segment.profile.get_total_width() * 0.5:
		return null
	return segment


# --- marquee (skills/11 §5) -------------------------------------------------

## A screen rectangle is not a world rectangle under a perspective camera: convert
## the four corners individually. A corner behind the camera is dropped rather than
## projected to infinity, so the caller gets a 3-gon instead of a runaway quad.
func get_marquee_world_polygon(screen_rect: Rect2) -> PackedVector2Array:
	var camera := _camera()
	if camera == null or screen_rect.size.x <= 0.0 or screen_rect.size.y <= 0.0:
		return PackedVector2Array()
	var corners: Array[Vector2] = [
		screen_rect.position,
		Vector2(screen_rect.end.x, screen_rect.position.y),
		screen_rect.end,
		Vector2(screen_rect.position.x, screen_rect.end.y),
	]
	var rays: Array[Dictionary] = []
	for corner in corners:
		rays.append({
			"origin": camera.project_ray_origin(corner),
			"direction": camera.project_ray_normal(corner),
		})
	return marquee_from_rays(rays)


## Pure half of the marquee: intersect each ray with the Y = 0 plane. A ray that
## never reaches the plane (parallel or pointing away) drops its corner.
static func marquee_from_rays(rays: Array[Dictionary]) -> PackedVector2Array:
	var out := PackedVector2Array()
	for raw in rays:
		if not (raw is Dictionary):
			continue
		var ray: Dictionary = raw
		var origin: Variant = ray.get("origin", Vector3.ZERO)
		var direction: Variant = ray.get("direction", Vector3.ZERO)
		if not (origin is Vector3) or not (direction is Vector3):
			continue
		var start: Vector3 = origin
		var dir: Vector3 = direction
		if absf(dir.y) < 0.0001:
			continue
		var distance := -start.y / dir.y
		if distance < 0.0:
			continue
		var point := Vector2(start.x + dir.x * distance, start.z + dir.z * distance)
		if not is_finite(point.x) or not is_finite(point.y):
			continue
		out.append(point)
	return out


func _update_marquee(screen_position: Vector2) -> void:
	var rect := Rect2(_press_screen, Vector2.ZERO).expand(screen_position)
	if rect.size.x < MARQUEE_MIN_PIXELS or rect.size.y < MARQUEE_MIN_PIXELS:
		_marquee = PackedVector2Array()
	else:
		_marquee = get_marquee_world_polygon(rect)
	var tool := get_active_tool()
	if tool != null and tool.has_method(&"set_marquee_polygon"):
		tool.call(&"set_marquee_polygon", _marquee)
	marquee_changed.emit(_marquee)


# --- state ------------------------------------------------------------------

func get_drag_state() -> int:
	return _state


func get_state_name() -> String:
	return String(DragState.keys()[_state])


func is_stroke_active() -> bool:
	if _state == DragState.ARMED or _state == DragState.DRAGGING:
		return true
	var tool := get_active_tool()
	return tool != null and tool.is_armed()


func get_marquee() -> PackedVector2Array:
	return _marquee.duplicate()


func _set_state(next: int) -> void:
	if _state == next:
		return
	_state = next
	drag_state_changed.emit(_state)


func _cancel_stroke() -> void:
	if _state == DragState.ARMED or _state == DragState.DRAGGING:
		_marquee = PackedVector2Array()
		_set_state(DragState.CANCELLED)


func _set_hover(target: Object) -> void:
	if target == _hover_target:
		return
	_hover_target = target
	SelectionService.set_hover(target)


func _clear_hover() -> void:
	if _hover_target != null:
		_hover_target = null
		SelectionService.clear_hover()
	if ghost != null and is_instance_valid(ghost) and not is_stroke_active():
		ghost.clear()


# --- world access -----------------------------------------------------------

func get_active_tool() -> ToolBase:
	return ToolService.get_active_tool()


## True while a no-tool left drag is moving the map.
func is_panning() -> bool:
	return _panning


## Drags the map so the ground at pixel `from` moves to pixel `to`.
func _pan_camera(from: Vector2, to: Vector2) -> void:
	var camera := _camera()
	if camera == null:
		return
	if camera.has_method(&"drag_pan_at"):
		camera.call(&"drag_pan_at", from, to)
	elif camera.has_method(&"drag_pan"):
		camera.call(&"drag_pan", to - from)


func _pan_camera_by(motion: InputEventMouseMotion) -> void:
	if motion != null:
		_pan_camera(motion.position - motion.relative, motion.position)


func _end_camera_drag() -> void:
	var camera := _camera()
	if camera != null and camera.has_method(&"end_drag"):
		camera.call(&"end_drag")


func _camera() -> Camera3D:
	if camera_override != null and is_instance_valid(camera_override):
		return camera_override
	var viewport := get_viewport()
	if viewport == null:
		return null
	return viewport.get_camera_3d()


func _viewport_mouse() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2.ZERO
	return viewport.get_mouse_position()


func _ground_hit(screen_position: Vector2) -> Dictionary:
	if ground_hit_provider.is_valid():
		return ground_hit_provider.call(screen_position)
	var camera := _camera()
	if camera == null:
		return {"hit": false, "position": Vector3.ZERO, "normal": Vector3.UP}
	return TerrainService.raycast_ground(
		camera.project_ray_origin(screen_position),
		camera.project_ray_normal(screen_position),
		max_ray_distance
	)


## True when a HUD panel (not the world container) is under the pointer.
func _gui_owns_pointer() -> bool:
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


func _text_input_has_focus() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	var focus := tree.root.gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _title_of(target: Object) -> String:
	if target is RoadSegment:
		var profile: Variant = (target as RoadSegment).profile
		if profile != null:
			var road_name := str(profile.get("display_name"))
			if not road_name.is_empty():
				return road_name
		return "Road"
	if target != null and is_instance_valid(target) and target.has_method("get_inspect_title"):
		return str(target.call("get_inspect_title"))
	return "it"


func _save_screenshot() -> void:
	if not OS.is_debug_build():
		return
	var directory := "user://shots"
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var viewport := get_viewport()
	if viewport == null:
		return
	var image := viewport.get_texture().get_image()
	var path := "%s/shot_%d.png" % [directory, Time.get_unix_time_from_system()]
	image.save_png(path)
	EventBus.toast.emit(0, "Screenshot saved to %s" % path)


func _consume() -> void:
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()
