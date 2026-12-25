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
## Members of the picked group; 0 below two (BM3.2).
signal group_changed(count: int)
## The road plan snap target changed (world target, source, held, bypass).
signal road_plan_snap_changed(record: Dictionary)

const HOVER_HZ := 30.0
## From the middle of the widest road to its lane handles.
const LANE_REACH_M := 14.0
const DRAG_THRESHOLD_PX := 4.0
## Right button: a press starts a candidate; past this travel it is a pan, else a click.
const RIGHT_DRAG_THRESHOLD_PX := 6.0
const MARQUEE_MIN_PIXELS := 6.0
const MAX_RAY_DISTANCE := 4000.0
const ROAD_PICK_RADIUS_M := 40.0
const ROAD_WRAPPER_CACHE_MAX := 64
const TOOL_ACTION_PREFIX := "tool:"
## Tools whose snap Shift releases, through `ground_hit["snap_free"]`.
const SNAP_TOOLS: Array[StringName] = [&"prop", &"parcel", &"road", &"place_building", &"fence"]
## A drawer tile that keeps the drawer open sends its action behind this prefix.
const TILE_PREFIX := "prop_pick:"
const ERASE_PREFIX := "erase_pick:"
const PLACER_KEY := &"building_placement"
const GUIDE_PX := 2.0
## Road plan pointer picking (RB3.3): screen radii keep grips and anchors usable at every zoom.
const ROAD_GRIP_PICK_PX := 22.0
const ROAD_CONTINUE_PICK_PX := 18.0
const ROAD_ANCHOR_PICK_PX := 18.0
const ROAD_ANCHOR_RADIUS_MIN_M := 1.4
const ROAD_ANCHOR_RADIUS_MAX_M := 12.0

## Test/lane seams. Every one is optional and every production path has a default.
var camera_override: Camera3D = null
var ground_hit_provider: Callable = Callable() ## (screen: Vector2) -> Dictionary
var road_pick: Callable = Callable() ## (xz: Vector2) -> Object
var ghost: GhostPreview = null
var prop_field: PropField = null
var fence_field: FenceField = null
var fence_tool: FenceTool = null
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
## Shift release and alignment for the active tool or the dragged copy (BM3.2).
var _snap := ScreenSnap.new()
var _snap_tool: ToolBase = null
var _pointer_seen := false
var _group := DistrictGroup.new()
## A held press that selects or copies, instead of going to a tool: &"" none, &"pick"
## (Shift), &"marquee", &"copy_ready" (Ctrl), &"copy".
var _select_gesture: StringName = &""
var _group_busy := false
var _group_count := 0
var _copy_source: Object = null
var _copy_from := Vector3.ZERO
var _copy: PropCopy = null
## The placement tool that shows and commits the copy of a building.
var _copy_tool: ToolBase = null
var _group_ghost: GhostPreview = null
var _cue_ghost: GhostPreview = null
## Road plan view (CR-200): observed from ToolService.road_plan_changed.
var _road_plan_active := false
var _road_plan_inspecting := false
## Road plan pointer routing (RB3.3).
var _road_input := RoadPlanInput.new()
var _road_snap_record: Dictionary = {}
var _last_map_screen := Vector2.INF
var _road_grip_dragging := false
var _road_view_seen: Array = []
var _road_grip_tool: ToolBase = null
var _road_anchor_dragging := false
var _road_anchor_tool: ToolBase = null
## Wave 5 RB4.4/RB5.1 live lane plus gesture. Reads handles through ToolService
## and sends lane intents; it never edits the graph or money.
var _lane_drag: Dictionary = {}
var _lane_handles: Array[Dictionary] = []


func _ready() -> void:
	if not EventBus.ui_mode_changed.is_connected(_on_ui_mode_changed):
		EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	if not ToolService.road_plan_changed.is_connected(_on_road_plan_changed):
		ToolService.road_plan_changed.connect(_on_road_plan_changed)
	_group.prop_field = prop_field
	_group.changed.connect(_on_group_changed)
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.stack_changed.connect(_on_stack_changed)
	EventBus.action_requested.connect(_on_action_requested)
	if prop_field != null:
		_add_fences()
	_sync_road_plan()


## Fences and garden walls (BM6.3): their storage and their tool live and go with me.
func _add_fences() -> void:
	fence_field = FenceField.new()
	fence_field.name = "FenceField"
	add_child(fence_field)
	fence_field.setup()
	fence_tool = FenceTool.new()
	fence_tool.name = "FenceTool"
	add_child(fence_tool)
	fence_tool.setup(fence_field, ghost)


func _on_action_requested(action_id: StringName, target: Object) -> void:
	var action := String(action_id).trim_prefix(TILE_PREFIX)
	if action_id == &"demolish" and target is FenceHandle and fence_field != null:
		var handle := target as FenceHandle
		CommandStack.commit(fence_field.erase_span(handle) if handle.link_id > 0 else fence_field.remove_fence(handle.fence_id))
	elif action.begins_with(ERASE_PREFIX):
		var tool := _demolish_tool()
		if tool != null and ToolService.activate_tool(tool):
			ToolService.set_option(&"what", action.trim_prefix(ERASE_PREFIX))
	elif action_id == &"tool:demolish":
		# The plain Bulldoze button means everything, whatever an eraser tile chose before.
		if _demolish_tool() != null:
			_demolish_tool().set_option(&"what", "all")
	elif fence_tool != null:
		fence_tool.handle_action(StringName(action))


func _demolish_tool() -> DemolishTool:
	var active := get_active_tool() as DemolishTool
	if active != null or not is_inside_tree():
		return active
	var found := get_tree().root.find_children("*", "DemolishTool", true, false)
	return found[0] as DemolishTool if not found.is_empty() else null


func _exit_tree() -> void:
	EventBus.action_requested.disconnect(_on_action_requested)
	if EventBus.ui_mode_changed.is_connected(_on_ui_mode_changed):
		EventBus.ui_mode_changed.disconnect(_on_ui_mode_changed)
	if ToolService.road_plan_changed.is_connected(_on_road_plan_changed):
		ToolService.road_plan_changed.disconnect(_on_road_plan_changed)
	if _road_plan_active:
		_road_plan_active = false
		_road_plan_inspecting = false
		var camera := _camera()
		if camera != null and camera.has_method(&"apply_road_plan"):
			camera.call(&"apply_road_plan", false, false)
	EventBus.selection_changed.disconnect(_on_selection_changed)
	EventBus.stack_changed.disconnect(_on_stack_changed)
	_group.changed.disconnect(_on_group_changed)
	_end_copy()
	for node: GhostPreview in [_group_ghost, _cue_ghost]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	_road_cancel_pointer_gesture()
	_road_input.reset()
	_road_wrappers.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_gesture(&"focus_lost")


# --- road plan view (CR-200) -------------------------------------------------

func is_road_plan_view() -> bool:
	return _road_plan_active


func is_road_plan_inspecting() -> bool:
	return _road_plan_active and _road_plan_inspecting


## The last road plan pointer record: source, kind, target id, world position, held, bypass.
func get_road_plan_snap() -> Dictionary:
	return _road_snap_record.duplicate(true)


## Recent road plan pointer records: pointer screen, world target, snap source.
func get_road_input_trace() -> Array[Dictionary]:
	if _road_input == null:
		return []
	return _road_input.get_trace()


func is_road_anchor_dragging() -> bool:
	return _road_anchor_dragging


func is_road_grip_dragging() -> bool:
	return _road_grip_dragging


func _on_road_plan_changed() -> void:
	_sync_road_plan()


## Mirrors the ToolService plan state into the camera. Overhead is the drawing view;
## inspecting is navigation only and returns to the map without losing the draft.
func _sync_road_plan() -> void:
	if not is_inside_tree():
		return
	var snapshot := ToolService.road_plan_snapshot()
	var active := bool(snapshot.get("active", false))
	var inspecting := active and bool(snapshot.get("inspecting", false))
	var was_active := _road_plan_active
	var was_inspecting := _road_plan_inspecting
	_road_plan_active = active
	_road_plan_inspecting = inspecting
	var camera := _camera()
	if camera != null and camera.has_method(&"apply_road_plan"):
		camera.call(&"apply_road_plan", active, inspecting)
	if active != was_active or inspecting != was_inspecting:
		_road_view_seen = []
		_road_input.reset()
		_road_snap_record = {}
		_last_map_screen = Vector2.INF
	if active and (not was_active or inspecting != was_inspecting):
		if has_held_gesture():
			cancel_gesture(&"plan_view")
		_clear_hover()
	elif not active and was_active:
		if has_held_gesture():
			cancel_gesture(&"plan_exit")
		_clear_hover()


# --- held gestures (CR-092) -------------------------------------------------

## True while a pointer button that went down on the map is still held.
func has_held_gesture() -> bool:
	return _left_held or _pan_armed or _right_pressed or _road_anchor_dragging \
		or _road_grip_dragging or _camera_is_capturing()


## Rolls a held gesture back to its press and commits nothing. Without a held button it
## does nothing, so a click-move-click road or lot outline keeps its points.
func cancel_gesture(reason: StringName) -> void:
	if not has_held_gesture():
		return
	var left := _left_held
	var tool := _press_tool
	_road_cancel_pointer_gesture()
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
		_cancel_select_gesture()
		if tool != null and is_instance_valid(tool):
			_roll_back_removals(tool)
			GestureRollback.roll_back(tool, _armed_before_press)
		_cancel_stroke()
		_snap.reset()
		_clear_cue()
	_road_input.reset_hold()
	_last_map_screen = Vector2.INF
	gesture_cancelled.emit(reason)


## Bulldoze removes as it goes, so its cancel has something to put back.
func _roll_back_removals(tool: ToolBase) -> void:
	if tool.has_method(&"roll_back_gesture"):
		tool.call(&"roll_back_gesture")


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
	# 3D inspection lets the player look around only: no hover, pick or draw.
	if _road_plan_inspecting:
		_clear_hover()
		return
	if not RoadLaneInput.shown.is_empty() and (not _road_plan_active or _gui_owns_pointer()):
		_show_lane_handles(_pointer_screen)
	if _gui_owns_pointer():
		_clear_hover()
		return
	_resend_road_pointer()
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
			if key.keycode == KEY_SHIFT:
				_release_snap_now()
			elif _handle_shortcut(key):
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
		if _left_held and _press_tool is DemolishTool:
			(_press_tool as DemolishTool).break_sweep() # what lies under the panel stays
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
	if _road_plan_inspecting:
		ToolService.road_plan_intent(&"inspect")
		_set_state(DragState.CANCELLED)
		return
	var tool := get_active_tool()
	if _state == DragState.ARMED or _state == DragState.DRAGGING \
			or (tool != null and tool.is_armed()):
		if _select_gesture != &"":
			_cancel_select_gesture()
			_left_held = false
			_swallow_left_release = true
		elif _left_held and tool != null:
			_roll_back_removals(tool)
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
	release.position = _last_map_screen if _last_map_screen != Vector2.INF else _pointer_screen
	_handle_left_button(release)


func _handle_left_button(button: InputEventMouseButton) -> void:
	var had_left := _left_held
	if not button.pressed and had_left and not _inside_viewport(button.position) \
			and _last_map_screen != Vector2.INF:
		var moved := button.duplicate() as InputEventMouseButton
		moved.position = _last_map_screen
		moved.global_position = _last_map_screen
		button = moved
	_pointer_screen = button.position
	if _inside_viewport(button.position):
		_last_map_screen = button.position
	_left_held = button.pressed
	if _handle_lane_button(button):
		_consume()
		return
	if _road_plan_inspecting:
		if button.pressed:
			_press_screen = button.position
			_swallow_left_release = false
			_pan_armed = true
			_panning = false
			_seen_mask |= button.button_mask
			_set_state(DragState.ARMED)
			_consume()
			return
		if _pan_armed:
			_pan_armed = false
			_panning = false
			_end_camera_drag()
		_set_state(DragState.COMMITTED)
		_consume()
		return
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
		if _begin_select_gesture(tool, button, hit):
			_consume()
			return
		if _road_plan_press(tool, button, hit):
			_consume()
			return
		if tool != null:
			if _dispatch_tool(tool, button, _tool_hit(tool, button, hit)):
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

	if _road_anchor_dragging:
		if is_instance_valid(_road_anchor_tool) and _road_anchor_tool.has_method(&"finish_anchor_drag"):
			_road_anchor_tool.call(&"finish_anchor_drag")
		_road_anchor_dragging = false
		_road_anchor_tool = null
		_road_input.reset_hold()
		_marquee = PackedVector2Array()
		_set_state(DragState.COMMITTED)
		_consume()
		return
	if _select_gesture != &"":
		_finish_select_gesture(button)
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
		var consumed := _dispatch_tool(tool, button, _tool_hit(tool, button, hit))
		if not consumed and _state == DragState.ARMED:
			# A tool may take the press and ignore the release; the gesture still ends.
			consumed = true
		if _road_grip_dragging:
			_road_grip_dragging = false
			_road_grip_tool = null
			_road_input.reset_hold()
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
	_pointer_seen = true
	if _inside_viewport(motion.position):
		_last_map_screen = motion.position
	if _road_anchor_dragging:
		_road_anchor_motion(motion)
		_consume()
		return
	if not _lane_drag.is_empty() and bool(_lane_drag.get("active", false)):
		_handle_lane_motion(motion)
		_consume()
		return
	if _right_pressed:
		if not _right_panning \
				and motion.position.distance_to(_right_press_screen) > RIGHT_DRAG_THRESHOLD_PX:
			_right_panning = true
			_pan_camera(_right_press_screen, motion.position)
		elif _right_panning:
			_pan_camera_by(_event as InputEventMouseMotion)
		_consume()
		return
	if _select_gesture != &"":
		if motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			return # the camera orbits; the copy waits where it is
		_move_select_gesture(motion)
		_consume()
		return
	if _pan_armed and (get_active_tool() == null or _road_plan_inspecting):
		if not _panning and motion.position.distance_to(_press_screen) >= DRAG_THRESHOLD_PX:
			_panning = true
			_pan_camera(_press_screen, motion.position)
			_consume()
			return
		if _panning:
			_pan_camera_by(_event as InputEventMouseMotion)
			_consume()
			return
	if _road_plan_inspecting:
		return
	if _state == DragState.ARMED:
		if motion.position.distance_to(_press_screen) >= DRAG_THRESHOLD_PX:
			_set_state(DragState.DRAGGING)
	if _state == DragState.DRAGGING:
		_update_marquee(motion.position)
	var tool := get_active_tool()
	if tool == null:
		return
	if _dispatch_tool(tool, _event, _tool_hit(tool, motion, _ground_hit(motion.position))):
		_consume()


# --- road plan pointer routing (RB3.3) ---------------------------------------

func _inside_viewport(point: Vector2) -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	return viewport.get_visible_rect().has_point(point)


func _road_anchor_radius(hit: Dictionary) -> float:
	var camera := _camera()
	var at: Vector3 = hit.get("position", Vector3.ZERO) if hit.get("position") is Vector3 else Vector3.ZERO
	var m_per_px := RoadPlanInput.metres_per_pixel(camera, at)
	return clampf(ROAD_ANCHOR_PICK_PX * m_per_px, ROAD_ANCHOR_RADIUS_MIN_M, ROAD_ANCHOR_RADIUS_MAX_M)


func _continue_ring_position(snapshot: Dictionary) -> Dictionary:
	var grips: Variant = snapshot.get("grips", [])
	if not (grips is Array):
		return {}
	var best: Dictionary = {}
	for raw_row in grips as Array:
		if not (raw_row is Dictionary):
			continue
		var row: Dictionary = raw_row
		var kind := StringName(row.get("kind", &""))
		var position: Variant = row.get("position", null)
		if not (position is Vector3):
			continue
		if kind == &"continue":
			return {"position": position}
		if StringName(row.get("role", &"")) == &"continue" and kind != &"start":
			best = {"position": position}
	if not best.is_empty():
		return best
	# The last grip is the continuation ring of the preview.
	if not (grips as Array).is_empty():
		var last: Variant = (grips as Array)[-1]
		if last is Dictionary and (last as Dictionary).get("position") is Vector3:
			return {"position": (last as Dictionary)["position"]}
	return {}


## Left press interception for grips, continuation rings and existing-road anchors.
func _road_plan_press(tool: ToolBase, button: InputEventMouseButton, hit: Dictionary) -> bool:
	if not _road_plan_active or _road_plan_inspecting or tool == null or not is_instance_valid(tool):
		return false
	if not tool.has_method(&"road_plan_snapshot"):
		return false
	var snapshot := ToolService.road_plan_snapshot()
	if snapshot.is_empty() or not bool(snapshot.get("active", false)):
		return false
	var camera := _camera()
	if camera == null:
		return false
	var pointer := button.position
	var grip: Variant = snapshot.get("bend_grip", {})
	if grip is Dictionary and not (grip as Dictionary).is_empty():
		var row: Dictionary = grip
		var at: Variant = row.get("position", null)
		if at is Vector3 and not camera.is_position_behind(at as Vector3):
			var screen := camera.unproject_position(at as Vector3)
			if pointer.distance_to(screen) <= ROAD_GRIP_PICK_PX:
				var grip_hit := hit.duplicate()
				grip_hit["hit"] = true
				grip_hit["position"] = at
				grip_hit["snap_free"] = false
				grip_hit["snap_source"] = &"grip"
				if bool(tool.handle_pointer(button, grip_hit)):
					_road_grip_dragging = true
					_road_grip_tool = tool
					_road_input.reset_hold()
					_publish_road_snap(_road_input.record_pick(&"grip", at as Vector3, pointer))
					return true
				return false
	if tool.is_armed():
		var ring := _continue_ring_position(snapshot)
		if not ring.is_empty():
			var ring_pos: Vector3 = ring["position"]
			if not camera.is_position_behind(ring_pos):
				var ring_screen := camera.unproject_position(ring_pos)
				if pointer.distance_to(ring_screen) <= ROAD_CONTINUE_PICK_PX:
					var ring_hit := hit.duplicate()
					ring_hit["hit"] = true
					ring_hit["position"] = ring_pos
					ring_hit["snap_free"] = false
					var result := _road_input.resolve(tool, ring_hit, snapshot, button, camera, pointer)
					var resolved: Variant = result.get("hit", ring_hit)
					var resolved_hit: Dictionary = resolved if resolved is Dictionary else ring_hit
					if bool(tool.handle_pointer(button, resolved_hit)):
						_road_input.reset_hold()
						_publish_road_snap(_road_input.record_kind(&"continue"))
						return true
					return false
	if not tool.is_armed() and tool.has_method(&"pick_anchor") and tool.has_method(&"begin_anchor_drag"):
		var radius_m := _road_anchor_radius(hit)
		var anchor: Variant = tool.call(&"pick_anchor", hit, radius_m)
		if anchor is Dictionary and not (anchor as Dictionary).is_empty():
			var selected: Dictionary = anchor
			if bool(tool.call(&"begin_anchor_drag", selected)):
				_road_anchor_dragging = true
				_road_anchor_tool = tool
				_road_input.reset_hold()
				var anchor_pos: Vector3 = selected.get("position", Vector3.ZERO)
				var segment_id := StringName(selected.get("segment_id", &""))
				_publish_road_snap(_road_input.record_pick(&"anchor", anchor_pos, pointer, segment_id))
				return true
	return false


func _road_anchor_motion(motion: InputEventMouse) -> void:
	if not is_instance_valid(_road_anchor_tool):
		_road_anchor_dragging = false
		_road_anchor_tool = null
		return
	if _state == DragState.ARMED and motion.position.distance_to(_press_screen) >= DRAG_THRESHOLD_PX:
		_set_state(DragState.DRAGGING)
	if not _inside_viewport(motion.position):
		return
	var hit := _ground_hit(motion.position)
	if not bool(hit.get("hit", false)) or not (hit.get("position") is Vector3):
		return
	var point: Vector3 = hit["position"]
	var snapshot := ToolService.road_plan_snapshot()
	var free := bool(snapshot.get("free", false)) or motion.shift_pressed
	if bool(snapshot.get("grid", false)) and not free:
		var snapped := GridManager.snap_position(Vector2(point.x, point.z))
		point = Vector3(snapped.x, TerrainService.get_height_at(snapped.x, snapped.y), snapped.y)
	else:
		point.y = TerrainService.get_height_at(point.x, point.z)
	if bool(_road_anchor_tool.call(&"drag_anchor", point)):
		var record := _road_input.update_pick(point, motion.position)
		if not record.is_empty():
			_publish_road_snap(record)


func _road_cancel_pointer_gesture() -> void:
	if _road_anchor_dragging:
		if is_instance_valid(_road_anchor_tool) and _road_anchor_tool.has_method(&"cancel_anchor_drag"):
			_road_anchor_tool.call(&"cancel_anchor_drag")
		_road_anchor_dragging = false
		_road_anchor_tool = null
	if _road_grip_dragging:
		if is_instance_valid(_road_grip_tool):
			if _road_grip_tool.has_method(&"curve_intent"):
				if not bool(_road_grip_tool.call(&"curve_intent", &"straighten")):
					if _road_grip_tool.has_method(&"cancel"):
						_road_grip_tool.call(&"cancel")
			elif _road_grip_tool.has_method(&"cancel"):
				_road_grip_tool.call(&"cancel")
		_road_grip_dragging = false
		_road_grip_tool = null


func _dispatch_tool(tool: ToolBase, event: InputEvent, hit: Dictionary) -> bool:
	var consumed := tool.handle_pointer(event, hit)
	if _road_plan_active:
		_adopt_road_plan_source()
	return consumed


func _resolve_road_plan_hit(tool: ToolBase, event: InputEvent, hit: Dictionary) -> Dictionary:
	if not _road_plan_active or _road_plan_inspecting or tool == null or not is_instance_valid(tool):
		return hit
	if not tool.has_method(&"road_plan_snapshot"):
		return hit
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return hit
	var camera := _camera()
	if camera == null:
		return hit
	var snapshot := ToolService.road_plan_snapshot()
	if snapshot.is_empty() or not bool(snapshot.get("active", false)):
		return hit
	var mouse := event as InputEventMouse
	if bool(snapshot.get("moves_nodes", false)):
		# The tool joins roads itself; the magnets here would hold a node to its own old place.
		snapshot["magnets"] = false
		snapshot["guides"] = false
	var result := _road_input.resolve(tool, hit, snapshot, mouse, camera, mouse.position)
	_publish_road_snap(result.get("record", {}))
	var resolved: Variant = result.get("hit", hit)
	var out: Dictionary = resolved if resolved is Dictionary else hit
	if event is InputEventMouseMotion and not tool.is_armed() and _road_press_taken(tool, mouse.position, hit):
		out = out.duplicate()
		out["hit"] = false
	return out


## A resting pointer points at another place once the map moves or zooms, or the plan changes.
func _resend_road_pointer() -> void:
	var tool := get_active_tool()
	var camera := _camera()
	if not _road_plan_active or camera == null or not _pointer_seen or tool == null or not tool.has_method(&"get_view_key"):
		return
	var key: Array = tool.call(&"get_view_key")
	var now := [camera.global_transform, camera.size, key]
	if key.is_empty() or now == _road_view_seen:
		return
	var first := _road_view_seen.is_empty()
	_road_view_seen = now
	if first or _camera_is_capturing():
		return
	var motion := InputEventMouseMotion.new()
	motion.position = _pointer_screen
	motion.global_position = _pointer_screen
	motion.shift_pressed = Input.is_key_pressed(KEY_SHIFT)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT if _left_held else 0
	_dispatch_tool(tool, motion, _tool_hit(tool, motion, _ground_hit(_pointer_screen)))


func _adopt_road_plan_source() -> void:
	if not _road_plan_active:
		return
	var snapshot := ToolService.road_plan_snapshot()
	if snapshot.is_empty():
		return
	var source := StringName(snapshot.get("snap_source", &""))
	if source.is_empty():
		return
	if bool(snapshot.get("moves_nodes", false)):
		var own := _road_snap_record.duplicate(true)
		own.merge({"source": source, "kind": source}, true)
		_publish_road_snap(own)
		return
	var updated := _road_input.adopt_tool_source(source)
	if not updated.is_empty():
		_publish_road_snap(updated)


func _publish_road_snap(record: Dictionary) -> void:
	if record.is_empty():
		return
	var changed: bool = record.get("source") != _road_snap_record.get("source") \
			or record.get("kind") != _road_snap_record.get("kind") \
			or record.get("position") != _road_snap_record.get("position") \
			or bool(record.get("held", false)) != bool(_road_snap_record.get("held", false))
	_road_snap_record = record.duplicate(true)
	if changed:
		road_plan_snap_changed.emit(_road_snap_record.duplicate(true))


# --- keyboard (skills/11 §8) ------------------------------------------------

func _handle_shortcut(key: InputEventKey) -> bool:
	if GameState.play_state == GameState.PlayState.MODAL:
		return false
	if _text_input_has_focus():
		return false
	if key.pressed and not key.echo and _is_backspace(key):
		if _road_plan_active:
			if not _road_plan_inspecting and not has_held_gesture() and _canvas_owns_focus():
				ToolService.road_plan_intent(&"undo")
			_consume()
			return true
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
		if _tool_owns_delete():
			if not _give_key(get_active_tool(), key):
				return false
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
	if _road_plan_inspecting:
		return false
	var tool := get_active_tool()
	if tool == null:
		return false
	var hit := _ground_hit(_viewport_mouse())
	if _snap.is_free() and _snap_tool == tool:
		hit = hit.duplicate()
		hit["snap_free"] = true
	if _dispatch_tool(tool, key, hit):
		_consume()
		return true
	if tool.has_method(&"handle_key") and bool(tool.call(&"handle_key", key)):
		_consume()
		return true
	return false


## Delete never bulldozes the selection behind an open draft or a limited eraser.
func _tool_owns_delete() -> bool:
	var tool := get_active_tool()
	return tool != null and (tool.is_armed() or (tool is DemolishTool and (tool as DemolishTool).what != &"all"))


func _give_key(tool: ToolBase, key: InputEventKey) -> bool:
	return tool.has_method(&"handle_key") and bool(tool.call(&"handle_key", key))


## Esc cascade: end the held gesture alone, then cancel an open draft, then put the tool
## away, then let go of the selection.
## With nothing left to cancel, Esc asks the HUD for the game menu (PLAN §3.4).
func _escape() -> void:
	if ToolService.road_lane_active():
		ToolService.road_lane_intent(&"cancel")
		_lane_drag = {}
		_set_state(DragState.CANCELLED)
		_consume()
		return
	if has_held_gesture():
		cancel_gesture(&"escape")
		_consume()
		return
	if _road_plan_active and _road_plan_inspecting:
		ToolService.road_plan_intent(&"inspect")
		_set_state(DragState.CANCELLED)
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
	if _select_gesture != &"":
		return _select_gesture == &"marquee"
	var tool := get_active_tool()
	if tool == null or not tool.has_method(&"wants_marquee_rect"):
		return false
	return bool(tool.call(&"wants_marquee_rect"))


## Where words about the hovered thing belong, in screen pixels. INF over a HUD panel.
func get_note_anchor() -> Vector2:
	return Vector2.INF if _gui_owns_pointer() or not _pointer_seen else _pointer_screen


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
	var group := get_group()
	if not group.is_empty():
		return _demolish_group(group)
	var target := SelectionService.get_selected()
	if target == null or not is_instance_valid(target):
		_post_refusal("Select a building, road, lot, fence or prop to remove it.")
		return false
	var payload: Object = target
	if target is RoadInspectTarget:
		payload = (target as RoadInspectTarget).segment
	if not _is_demolishable(payload):
		_post_refusal("Only buildings, roads, lots, fences and props can be removed. Select one of those, then try again.")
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
			or payload is RoadSegment or payload is PropHandle or payload is FenceHandle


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

## Building instance, then prop, then fence, then parcel, then road, then terrain. A prop sits
## on a lot and is drawn on top of it, so clicking a bench must select the bench, not
## the lot under it. Terrain has no inspectable of its own, so null is the honest
## answer for it.
##
## A hit the controller made itself names its pixel, so a tower is picked by its walls
## and roof and a small prop by its place on screen.
func pick(ground_hit: Dictionary) -> Object:
	if ground_hit.get("screen") is Vector2:
		return _pick_on_screen(ground_hit)
	return _pick_ground(ground_hit)


func _pick_on_screen(ground_hit: Dictionary) -> Object:
	var camera := _camera()
	var under := _pick_ground(ground_hit)
	if camera == null:
		return under
	var screen: Vector2 = ground_hit["screen"]
	var origin := camera.project_ray_origin(screen)
	var on_ground := bool(ground_hit.get("hit", false))
	var ground: Vector3 = ground_hit.get("position", Vector3.ZERO)
	var seen := DistrictPick.building(origin, camera.project_ray_normal(screen),
		ground.y if on_ground else 0.0, origin.distance_to(ground) if on_ground else INF)
	var limit := float(seen.get("distance", origin.distance_to(ground) + 0.5 if on_ground else INF))
	var fence := fence_field.pick_ray(origin, camera.project_ray_normal(screen), limit) if fence_field != null else {}
	if fence.is_empty():
		if not seen.is_empty():
			return seen["target"]
		if under is BuildingInstance or under is PropHandle or not on_ground:
			return under
	var held := _hover_target as PropHandle
	var prop := DistrictPick.prop(camera, screen, ground, prop_field, held.id if held != null else &"") if on_ground else null
	if fence.is_empty():
		return prop if prop != null else under
	# Flowers in front of a fence are the flowers, those behind it are the fence.
	if prop != null and origin.distance_to(prop.position) < float(fence["distance"]):
		return prop
	return fence["target"]


func _pick_ground(ground_hit: Dictionary) -> Object:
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
	var fence := fence_field.query_at(xz) if fence_field != null else null
	if fence != null:
		return fence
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
	# Every pick of a prop is a fresh handle; the same prop is not a new hover.
	if target is PropHandle and _hover_target is PropHandle \
			and (target as PropHandle).to_record() == (_hover_target as PropHandle).to_record():
		return
	if target is FenceHandle and (target as FenceHandle).is_same(_hover_target):
		return
	_hover_target = target
	SelectionService.set_hover(target)


func _clear_hover() -> void:
	if _hover_target != null:
		_hover_target = null
		SelectionService.clear_hover()
	if not is_stroke_active():
		if ghost != null and is_instance_valid(ghost):
			ghost.clear()
		_clear_cue()


# --- snap release and alignment (BM3.2) -------------------------------------

## The hit a tool gets: `snap_free` while Shift (or its afterglow) releases the snap, and
## for a prop the point already lined up with its neighbours.
func _tool_hit(tool: ToolBase, event: InputEventMouse, hit: Dictionary) -> Dictionary:
	return _resolve_road_plan_hit(tool, event, _base_tool_hit(tool, event, hit))


func _base_tool_hit(tool: ToolBase, event: InputEventMouse, hit: Dictionary) -> Dictionary:
	if _snap_tool != tool:
		_snap_tool = tool
		_snap.reset()
		_clear_cue()
	if not SNAP_TOOLS.has(tool.tool_id):
		return hit
	var free := _snap.update(event.position, event.shift_pressed)
	if not free:
		return _aligned(tool, hit)
	_clear_cue()
	var out := hit.duplicate()
	out["snap_free"] = true
	return out


func _aligned(tool: ToolBase, hit: Dictionary) -> Dictionary:
	var prop := tool as PropTool
	var at: Vector3 = hit.get("position", Vector3.ZERO)
	var px := _metres_per_pixel(at)
	if prop == null or not prop.snap_enabled or px == Vector2.ZERO \
			or not bool(hit.get("hit", false)):
		_clear_cue()
		return hit
	var centre := Vector2(at.x, at.z)
	var radius := PropCatalog.radius_m(StringName(PropCatalog.entry_at(prop.entry_index).get("id", &"")))
	var solved := _snap.solve_centre(centre, Vector2.ONE * radius * 2.0,
		PropCopy.neighbours(prop_field, centre), px,
		GridManager.snap_increment if GridManager.grid_enabled else 0.0)
	var guides: Array[PackedVector2Array] = solved["guides"]
	_show_cue([], guides, true, px)
	# Off the map the tool must see the real point to refuse it.
	if guides.is_empty() or not GridManager.is_in_bounds(centre):
		return hit
	var spot: Vector2 = solved["centre"]
	var out := hit.duplicate()
	out["position"] = Vector3(spot.x, at.y, spot.y)
	out["snap_free"] = true
	return out


## Shift went down under a resting pointer: show the freed place before a click takes it.
## Letting go needs no such step, because it moves nothing.
func _release_snap_now() -> void:
	var tool := get_active_tool()
	if tool == null or not _pointer_seen or not SNAP_TOOLS.has(tool.tool_id) \
			or _select_gesture != &"" or _text_input_has_focus() or _gui_owns_pointer():
		return
	var motion := InputEventMouseMotion.new()
	motion.position = _pointer_screen
	motion.global_position = _pointer_screen
	motion.shift_pressed = true
	_dispatch_tool(tool, motion, _tool_hit(tool, motion, _ground_hit(_pointer_screen)))


func _metres_per_pixel(at: Vector3) -> Vector2:
	var camera := _camera()
	return Vector2(ScreenSnap.metres_per_pixel(camera, at, Vector3.RIGHT),
		ScreenSnap.metres_per_pixel(camera, at, Vector3.BACK))


# --- group and copy (BM3.2) -------------------------------------------------

## Buildings and props picked together, in the order they were picked. Empty below two.
func get_group() -> Array[Object]:
	var members := _group.members()
	if members.size() < 2:
		members.clear()
	return members


func clear_group() -> void:
	_group.clear()


## Shift or Ctrl with no tool, or with Select. Everything else keeps its meaning.
func _begin_select_gesture(tool: ToolBase, button: InputEventMouseButton, hit: Dictionary) -> bool:
	if tool != null and tool.tool_id != &"select":
		return false
	if button.shift_pressed:
		_select_gesture = &"pick"
		return true
	if not (button.ctrl_pressed or button.meta_pressed):
		return false
	var target := pick(hit)
	if DistrictGroup.key_of(target).is_empty() or not bool(hit.get("hit", false)):
		return false
	_copy_source = target
	_copy_from = hit["position"]
	_select_gesture = &"copy_ready"
	return true


func _move_select_gesture(motion: InputEventMouse) -> void:
	if _state == DragState.ARMED:
		if motion.position.distance_to(_press_screen) < DRAG_THRESHOLD_PX:
			return
		_set_state(DragState.DRAGGING)
		if _select_gesture == &"pick":
			_select_gesture = &"marquee"
		elif _select_gesture == &"copy_ready" and _start_copy():
			_select_gesture = &"copy"
	if _select_gesture == &"copy":
		_drag_copy(motion)


func _finish_select_gesture(button: InputEventMouseButton) -> void:
	var gesture := _select_gesture
	_select_gesture = &""
	match gesture:
		&"pick":
			_toggle_in_group(pick(_ground_hit(button.position)))
		&"marquee":
			var rect := Rect2(_press_screen, Vector2.ZERO).expand(button.position)
			_add_to_group(_group.inside(get_marquee_world_polygon(rect)))
		&"copy_ready":
			# Never dragged (or it could not start): a plain click on the thing.
			SelectionService.set_selection(_copy_source)
		&"copy":
			_drag_copy(button)
			_commit_copy()
	_end_copy()
	_set_state(DragState.COMMITTED)


func _cancel_select_gesture() -> void:
	_select_gesture = &""
	_end_copy()


## The thing already selected joins first, so Shift-click after a click picks both.
func _seed_group() -> void:
	var selected := SelectionService.get_selected()
	if _group.members().is_empty() and not DistrictGroup.key_of(selected).is_empty():
		_group.toggle(selected)


func _toggle_in_group(target: Object) -> void:
	if DistrictGroup.key_of(target).is_empty():
		if target != null:
			SelectionService.set_selection(target)
		return
	_group_busy = true
	_seed_group()
	var last := target
	if not _group.toggle(target):
		var rest := _group.members()
		last = rest.back() if not rest.is_empty() else null
	SelectionService.set_selection(last)
	_group_busy = false


func _add_to_group(targets: Array[Object]) -> void:
	if targets.is_empty():
		return
	_group_busy = true
	_seed_group()
	_group.add_all(targets)
	SelectionService.set_selection(targets.back())
	_group_busy = false


## The HUD, a plain click or Esc picked something else: the group is over.
func _on_selection_changed(target: Object) -> void:
	if not _group_busy and not _group.has(target):
		_group.clear()


## An undo or a removal can take members away.
func _on_stack_changed(_can_undo: bool, _can_redo: bool) -> void:
	_on_group_changed(_group.members().size())


func _on_group_changed(count: int) -> void:
	var outlines: Array[PackedVector2Array] = []
	if count > 1:
		outlines = _group.outlines()
	if not outlines.is_empty() or _group_ghost != null:
		_group_ghost = _ghost_node(_group_ghost, "GroupGhost")
		if _group_ghost != null:
			_group_ghost.show_cues(outlines)
	var shown := count if count > 1 else 0
	if shown != _group_count:
		_group_count = shown
		group_changed.emit(shown)


## Every member through its own lane's command, as one undo entry or not at all.
func _demolish_group(group: Array[Object]) -> bool:
	if CommandStack.is_group_open():
		return false
	var focus := _focus_of(group.back())
	CommandStack.begin_group(&"bulldoze")
	for member in group:
		# A house takes its garage along, so a later member may be gone already.
		if not _group.is_live(member):
			continue
		EventBus.action_requested.emit(&"demolish", member)
		if _group.is_live(member):
			AbortGestureCommand.roll_back_group()
			_post_refusal("Nothing was removed: %s has to stay." % _title_of(member))
			return false
	CommandStack.end_group()
	_group.clear()
	SelectionService.clear_selection()
	EventBus.notice_posted.emit({"text": "Removed %d items." % group.size(), "undo": true, "focus": focus})
	return true


func _start_copy() -> bool:
	_snap.reset()
	if not GameState.is_authoring_mode(GameState.mode):
		return false
	if _copy_source is PropHandle:
		var sources: Array[PropHandle] = []
		if _group.has(_copy_source):
			for member in get_group():
				if not (member is PropHandle):
					_post_refusal("Buildings copy one at a time. Ctrl-drag the building on its own.")
					return false
				sources.append(member as PropHandle)
		if sources.is_empty():
			sources.append(_copy_source as PropHandle)
		_copy = PropCopy.new(prop_field, sources, _copy_source as PropHandle,
			Vector2(_copy_from.x, _copy_from.z))
		return true
	var building := _copy_source as BuildingInstance
	var placer: Object = ServiceLocator.get_service(PLACER_KEY)
	if building == null or building.blueprint == null or placer == null \
			or not placer.has_method(&"activate_place_tool"):
		return false
	if not bool(placer.call(&"activate_place_tool", building.blueprint.duplicate_blueprint())):
		return false
	_copy_tool = ToolService.get_active_tool()
	if _copy_tool != null:
		_copy_tool.set(&"copy_source", building) # its garage goes along
	if _copy_tool != null and not _copy_tool.get_option_specs().is_empty():
		# Free ground keeps the angle. On a lot of the district the lot decides it.
		ToolService.set_option(&"rotation", rad_to_deg(building.transform.basis.get_euler().y))
	return _copy_tool != null


func _drag_copy(event: InputEventMouse) -> void:
	var hit := _ground_hit(event.position)
	if _copy_tool != null and is_instance_valid(_copy_tool):
		_copy_tool.handle_pointer(InputEventMouseMotion.new(), _copy_hit(event, hit))
		return
	if _copy == null or not bool(hit.get("hit", false)):
		return
	var at: Vector3 = hit["position"]
	var px := _metres_per_pixel(at)
	_snap.update(event.position, event.shift_pressed)
	_copy.move(Vector2(at.x, at.z), _snap, px)
	_show_cue(_copy.outlines, _copy.guides, _copy.valid, px)


## On free ground the building stays under the point it was grabbed by.
func _copy_hit(event: InputEventMouse, hit: Dictionary) -> Dictionary:
	var out := hit.duplicate()
	var source := _copy_source as BuildingInstance
	if bool(hit.get("hit", false)) \
			and (source.primary_id != &"" or not _copy_tool.get_option_specs().is_empty()):
		var origin := source.transform.origin
		out["position"] = (hit["position"] as Vector3) + origin - _copy_from
	if _snap.update(event.position, event.shift_pressed):
		out["snap_free"] = true
	return out


func _commit_copy() -> void:
	if _copy_tool != null and is_instance_valid(_copy_tool):
		_copy_tool.commit()
		return
	if _copy == null:
		return
	var made := _copy.commit()
	if made.is_empty():
		return
	# The copies become the pick, so the next Ctrl-drag carries on from them.
	_group_busy = true
	_group.clear()
	if made.size() > 1:
		var targets: Array[Object] = []
		targets.assign(made)
		_group.add_all(targets)
	SelectionService.set_selection(made.back())
	_group_busy = false


func _end_copy() -> void:
	if _copy != null:
		_copy.dispose()
		_copy = null
	if _copy_tool != null:
		if is_instance_valid(_copy_tool) and ToolService.get_active_tool() == _copy_tool:
			ToolService.deactivate()
			if _press_tool != null and is_instance_valid(_press_tool):
				ToolService.activate_tool(_press_tool)
		_copy_tool = null
	_copy_source = null
	_clear_cue()


func _show_cue(
	polygons: Array[PackedVector2Array], guides: Array[PackedVector2Array], valid: bool, px: Vector2
) -> void:
	if polygons.is_empty() and guides.is_empty():
		_clear_cue()
		return
	_cue_ghost = _ghost_node(_cue_ghost, "CueGhost")
	if _cue_ghost != null:
		_cue_ghost.show_cues(polygons, guides, valid, clampf(px.x * GUIDE_PX, 0.03, 0.6))


func _clear_cue() -> void:
	if _cue_ghost != null and is_instance_valid(_cue_ghost):
		_cue_ghost.clear()


## Beside the shared ghost, which belongs to the active tool.
func _ghost_node(node: GhostPreview, title: String) -> GhostPreview:
	if node != null and is_instance_valid(node):
		return node
	if ghost == null or not is_instance_valid(ghost) or ghost.get_parent() == null:
		return null
	var fresh := GhostPreview.new()
	fresh.name = title
	ghost.get_parent().add_child(fresh)
	return fresh


# --- world access -----------------------------------------------------------

func _lane_selected_id() -> StringName:
	if ToolService.road_lane_active():
		return StringName(str(ToolService.road_lane_snapshot().get("host_id", "")))
	var selected := SelectionService.get_selected()
	if selected != null and selected.has_method(&"get_segment_id"):
		return StringName(str(selected.call(&"get_segment_id")))
	return &""


func _lane_project() -> Callable:
	var camera := _camera()
	if camera == null:
		return Callable()
	return func(world: Vector3) -> Vector2: return camera.unproject_position(world)


func get_lane_handles() -> Array[Dictionary]:
	return _lane_handles


func get_lane_gesture() -> Dictionary:
	return _lane_drag.duplicate(true)


func _lane_nearest_station(segment: RoadSegment, xz: Vector2) -> float:
	var length := segment.get_length()
	var best_s := 0.0
	var best_d := INF
	var s := 0.0
	while s <= length + 0.001:
		var point := segment.sample_point(s)
		var d := Vector2(point.x, point.z).distance_squared_to(xz)
		if d < best_d:
			best_d = d
			best_s = s
		s += 1.0
	return best_s


## The lane handle a press at `screen` takes: one of those on screen, unless the pointer is
## nearer to the middle of a road, where a road would start.
func _lane_handle_at(screen: Vector2) -> Dictionary:
	_show_lane_handles(screen)
	var hit := RoadLaneInput.hit_test(_lane_handles, screen, 0)
	if not bool(hit["hit"]):
		return {}
	var ground := _ground_hit(screen)
	if not ToolService.road_lane_active() and bool(ground.get("hit", false)):
		var at: Vector3 = ground["position"]
		var reach := float(hit["distance_px"]) * RoadPlanInput.metres_per_pixel(_camera(), at)
		if not RoadService.get_network().nearest_segment(Vector2(at.x, at.z), reach).is_empty():
			return {}
	return hit["handle"]


## Offer the handles of the lane's road, the selected road or the one at the pointer, and only
## while roads are planned. The overlay draws `RoadLaneInput.shown`, so what is seen is what
## takes a click.
func _show_lane_handles(screen: Vector2) -> void:
	_lane_handles = _lane_handles_near(screen)
	RoadLaneInput.shown = _lane_handles


func _lane_handles_near(screen: Vector2) -> Array[Dictionary]:
	var none: Array[Dictionary] = []
	var camera := _camera()
	var network := RoadService.get_network()
	var tool := get_active_tool()
	if camera == null or network == null or tool == null or _gui_owns_pointer() or not _road_plan_active \
			or _road_plan_inspecting or GameState.play_state != GameState.PlayState.PLAYING:
		return none
	var id := _lane_selected_id()
	if not ToolService.road_lane_active():
		if tool.has_method(&"offers_lanes") and not tool.call(&"offers_lanes"):
			return none
		if id.is_empty() or network.get_segment(id) == null:
			var ground := _ground_hit(screen)
			if not bool(ground.get("hit", false)):
				return none
			var at: Vector3 = ground["position"]
			var reach := RoadLaneInput.HANDLE_HIT_PX * RoadPlanInput.metres_per_pixel(camera, at)
			var near := network.nearest_street(Vector2(at.x, at.z), reach + LANE_REACH_M)
			if near.is_empty():
				return none
			id = near["segment_id"]
	return ToolService.road_lane_handles(_lane_project(), id)


## Whether a press here belongs to a lane handle or a bend of a road, not to the tool.
func _road_press_taken(tool: ToolBase, screen: Vector2, hit: Dictionary) -> bool:
	if not tool.has_method(&"get_view_key"):
		return false
	if not _lane_handle_at(screen).is_empty():
		return true
	return not (tool.call(&"pick_anchor", hit, _road_anchor_radius(hit)) as Dictionary).is_empty()


func _handle_lane_button(button: InputEventMouseButton) -> bool:
	if not _road_plan_active or _road_plan_inspecting or GameState.play_state != GameState.PlayState.PLAYING:
		return false
	if button.pressed:
		var project := _lane_project()
		if not project.is_valid():
			return false
		var network := RoadService.get_network()
		if network == null:
			return false
		var handle := _lane_handle_at(button.position)
		if not handle.is_empty():
			var segment := network.get_segment(StringName(str(handle["segment_id"])))
			if segment == null:
				return false
			var length := segment.get_length()
			var start_m := minf(20.0, length * 0.2)
			var end_m := maxf(24.0, length - 24.0)
			var params := {"side": int(handle["side"]), "arrival": "continue", "start_m": start_m, "end_m": minf(length - 2.0, end_m)}
			if str(handle["kind"]) == "mid":
				params["branch_m"] = clampf(float(handle["station_m"]), start_m + 18.0, maxf(start_m + 18.5, float(params["end_m"]) - 1.0))
			ToolService.road_lane_begin(StringName(str(handle["segment_id"])), params)
			var world: Vector3 = handle["world"]
			_lane_drag = RoadLaneInput.begin_gesture(network, project, StringName(str(handle["segment_id"])), button.position, Vector2(world.x, world.z))
			_lane_drag["active"] = true
			_lane_drag["capture"] = true
			return true
		if ToolService.road_lane_active():
			return true
		return false
	if not _lane_drag.is_empty():
		_lane_drag = RoadLaneInput.end_gesture(_lane_drag)
		_lane_drag = {}
		return true
	return false


func _handle_lane_motion(motion: InputEventMouse) -> void:
	if _lane_drag.is_empty():
		return
	var project := _lane_project()
	if not project.is_valid():
		return
	var hit := _ground_hit(motion.position)
	var world_xz := Vector2(INF, INF)
	if bool(hit.get("hit", false)) and hit.get("position") is Vector3:
		var pos: Vector3 = hit["position"]
		world_xz = Vector2(pos.x, pos.z)
	if world_xz == Vector2(INF, INF):
		return
	var network := RoadService.get_network()
	_lane_drag = RoadLaneInput.update_gesture(network, project, _lane_drag, motion.position, world_xz)
	if not ToolService.road_lane_active():
		return
	var snapshot := ToolService.road_lane_snapshot()
	var segment := network.get_segment(StringName(str(snapshot.get("host_id", "")))) if network != null else null
	if segment == null:
		return
	if StringName(str(_lane_drag.get("mode", &"follow"))) == RoadLaneInput.MODE_BRANCH or float(snapshot.get("split_m", -1.0)) >= 0.0:
		var station := _lane_nearest_station(segment, world_xz)
		var start_m := float(snapshot.get("start_m", 20.0))
		var end_m := float(snapshot.get("end_m", segment.get_length() - 24.0))
		ToolService.road_lane_update({"branch_m": clampf(station, start_m + 18.0, maxf(start_m + 18.5, end_m - 1.0))})


func cancel_lane_gesture() -> void:
	if not _lane_drag.is_empty():
		_lane_drag = RoadLaneInput.gesture_intent(_lane_drag, &"focus_lost")
		_lane_drag = {}
	if ToolService.road_lane_active():
		ToolService.road_lane_intent(&"cancel")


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
	var hit := TerrainService.raycast_ground(
		camera.project_ray_origin(screen_position),
		camera.project_ray_normal(screen_position),
		max_ray_distance
	)
	hit["screen"] = screen_position
	return hit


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


func _is_backspace(key: InputEventKey) -> bool:
	return key.keycode == KEY_BACKSPACE or key.physical_keycode == KEY_BACKSPACE


## True when no HUD control owns the keyboard focus: Backspace belongs to the canvas.
func _canvas_owns_focus() -> bool:
	if _text_input_has_focus():
		return false
	var tree := get_tree()
	if tree == null:
		return true
	var focus := tree.root.gui_get_focus_owner()
	if focus == null:
		return true
	var viewport := get_viewport()
	if viewport == null:
		return false
	return focus == viewport.get_parent()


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
