class_name StudioStructureTool
extends RefCounted
## BC2.1 — the Studio's default Block tool plus standalone wall, half wall and
## fence placement, as one gesture state machine over an ExteriorDraftHistory.
##
## One drag is one gesture: begin() opens a history gesture, update() moves the
## preview only (the draft is untouched), and end() applies exactly one intent and
## closes the gesture, so one drag records one undo entry. cancel() rolls back and
## records nothing. The preview is published by value, so the view can draw it
## without owning domain state.
##
## Coordinates are plan Vector2(x, z) in metres. Every point snaps to the current
## snap step (0.25 m structural, 0.5 m fine, 1 m visible). A standalone run locks
## to 0, 45 or 90 degrees within ANGLE_LOCK_DEG, which is what makes orthogonal
## and 45-degree walls easy without a separate mode. The locked end is projected
## onto the guide and stays on the snap lattice, so it welds to block corners.
##
## The Select tool edits what is already drawn: it moves and resizes blocks like
## the Block tool, moves a standalone run, and drags either end of one to reshape
## it. A press on empty ground with Select opens no gesture.

signal preview_changed(preview: Dictionary)
signal gesture_committed(action: StringName, object_id: StringName)

const TOOL_BLOCK := &"block"
const TOOL_SELECT := &"select"
const TOOL_WALL := &"wall"
const TOOL_HALF_WALL := &"half_wall"
const TOOL_FENCE := &"fence"
const TOOL_IDS: Array[StringName] = [&"block", &"select", &"wall", &"half_wall", &"fence"]

const SNAP_STEPS: Array[float] = [0.25, 0.5, 1.0]
const DEFAULT_SNAP_STEP := 0.5
const MIN_SIZE := 0.25
const ANGLE_LOCK_DEG := 10.0
const GUIDE_HALF_LENGTH := 60.0
const EPSILON := 0.0001

enum Phase { IDLE, DRAGGING }
enum Mode { NONE, DRAW_BLOCK, MOVE_BLOCK, RESIZE_BLOCK, DRAW_COMPONENT, MOVE_COMPONENT, MOVE_ENDPOINT }

var _history: ExteriorDraftHistory = null
var _draft: ExteriorDraft = null
var _tool_id: StringName = TOOL_BLOCK
var _snap_step := DEFAULT_SNAP_STEP
## Zoomed out, the half-square lattice is hidden and drawing snaps to whole metres
## (user decision 2026-12-10). The Studio sets this from the camera distance; the
## chosen step comes back as soon as the player zooms in again.
var coarse_snap := false
var _phase: int = Phase.IDLE
var _mode: int = Mode.NONE
var _story_id: StringName = &""
var _object_id: StringName = &""
var _handle: int = StudioSelection.Handle.NONE
var _origin_rect := Rect2()
var _press := Vector2.ZERO
var _current := Vector2.ZERO
var _preview: Dictionary = {}
var _guides: Array[Dictionary] = []
var _origin_a := Vector2.ZERO
var _origin_b := Vector2.ZERO
var _endpoint := -1
var _component_kind: StringName = &""
## Plan-space reach of a handle or a run end. The Studio scales it with the
## camera distance so a handle stays a few pixels wide at any zoom.
var handle_radius := StudioSelection.HANDLE_RADIUS


func _init(history: ExteriorDraftHistory = null, draft: ExteriorDraft = null) -> void:
	_history = history
	_draft = draft if draft != null else (history.get_draft() if history != null else null)


# --- tool and snap -----------------------------------------------------------


func set_tool(tool_id: StringName) -> bool:
	if not TOOL_IDS.has(tool_id):
		if String(tool_id).is_empty():
			return false
		# A later-wave tool id is accepted by the draft; this tool holds no stroke.
		cancel()
		_tool_id = tool_id
		return true
	if _tool_id == tool_id:
		return true
	cancel()
	_tool_id = tool_id
	return true


func get_tool_id() -> StringName:
	return _tool_id


func is_placed_tool() -> bool:
	return TOOL_IDS.has(_tool_id) and _tool_id != TOOL_SELECT


## True for every tool that can open a gesture: the placing tools and Select.
func is_gesture_tool() -> bool:
	return TOOL_IDS.has(_tool_id)


func set_handle_radius(radius: float) -> void:
	if is_finite(radius) and radius > 0.0:
		handle_radius = radius


## The snap step must be one of the published steps, so a caller cannot silently
## move vertices off the structural lattice.
func set_snap_step(step: float) -> bool:
	for candidate in SNAP_STEPS:
		if is_equal_approx(candidate, step):
			if is_equal_approx(_snap_step, candidate):
				return true
			_snap_step = candidate
			return true
	return false


func get_snap_step() -> float:
	return _snap_step


## The step drawing actually snaps to: the chosen one, or 1 m while zoomed out.
func get_effective_snap_step() -> float:
	return maxf(_snap_step, 1.0) if coarse_snap else _snap_step


func snap_point(point: Vector2) -> Vector2:
	if not point.is_finite():
		return Vector2.ZERO
	var step := get_effective_snap_step()
	return point.snapped(Vector2(step, step))


# --- gesture -----------------------------------------------------------------


func is_dragging() -> bool:
	return _phase == Phase.DRAGGING


func get_phase() -> int:
	return _phase


func get_preview() -> Dictionary:
	return _preview.duplicate(true)


func get_guides() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _guides:
		out.append((row as Dictionary).duplicate(true))
	return out


## True while the last preview would be refused on release. The view uses it for
## the invalid visual; end() enforces the same rule.
func is_preview_valid() -> bool:
	return bool(_preview.get("valid", false))


## Open a gesture. `pick` is StudioSelection.pick() at the press point; it decides
## between resize, move and a new object. False leaves the tool idle.
func begin(point: Vector2, pick: Dictionary = {}) -> bool:
	if _draft == null or _history == null:
		return false
	if not is_gesture_tool() or _phase != Phase.IDLE:
		return false
	var snapped := snap_point(point)
	_press = snapped
	_current = snapped
	_story_id = _draft.get_active_story_id()
	_object_id = &""
	_handle = StudioSelection.Handle.NONE
	_mode = Mode.NONE
	var kind := StringName(pick.get("kind", StudioSelection.KIND_NONE))
	var pick_id := StringName(pick.get("id", &""))
	var label: StringName = &"draw_block"
	var edits_blocks := _tool_id == TOOL_BLOCK or _tool_id == TOOL_SELECT
	var has_pick := not String(pick_id).is_empty()

	if edits_blocks and kind == StudioSelection.KIND_HANDLE and has_pick:
		var block := _draft.get_block(_story_id, pick_id)
		if block.is_empty():
			return false
		_mode = Mode.RESIZE_BLOCK
		_object_id = pick_id
		_handle = int(pick.get("handle", StudioSelection.Handle.NONE))
		_origin_rect = block["rect"]
		label = &"resize_block"
	elif edits_blocks and kind == StudioSelection.KIND_BLOCK and has_pick:
		var block := _draft.get_block(_story_id, pick_id)
		if block.is_empty():
			return false
		_mode = Mode.MOVE_BLOCK
		_object_id = pick_id
		_origin_rect = block["rect"]
		label = &"move_block"
	elif _tool_id == TOOL_SELECT and kind == StudioSelection.KIND_COMPONENT and has_pick:
		var component := _draft.get_component(_story_id, pick_id)
		if component.is_empty():
			return false
		_object_id = pick_id
		_component_kind = StringName(component.get("kind", &"wall"))
		_origin_a = component["a"]
		_origin_b = component["b"]
		_endpoint = StudioSelection.component_endpoint_at(component, point, handle_radius)
		if _endpoint >= 0:
			_mode = Mode.MOVE_ENDPOINT
			label = &"reshape_component"
		else:
			_mode = Mode.MOVE_COMPONENT
			label = &"move_component"
	elif _tool_id == TOOL_SELECT:
		# Select on empty ground picks nothing and draws nothing.
		return false
	elif _tool_id == TOOL_BLOCK:
		_mode = Mode.DRAW_BLOCK
	else:
		_mode = Mode.DRAW_COMPONENT
		label = StringName("draw_%s" % _tool_id)

	if not _history.begin_gesture(label):
		_mode = Mode.NONE
		return false
	_phase = Phase.DRAGGING
	_refresh_preview()
	preview_changed.emit(_preview)
	return true


func update(point: Vector2) -> bool:
	if _phase != Phase.DRAGGING:
		return false
	_current = snap_point(point)
	_refresh_preview()
	preview_changed.emit(_preview)
	return true


## Close the gesture and apply one intent. False when the preview was invalid, the
## intent was refused, or nothing actually changed; the history then holds no entry.
func end(point: Variant = null) -> bool:
	if _phase != Phase.DRAGGING:
		return false
	if point is Vector2:
		_current = snap_point(point)
		_refresh_preview()
	var preview := _preview
	_phase = Phase.IDLE
	if not bool(preview.get("valid", false)):
		_history.cancel_gesture()
		_reset()
		return false

	var action := &""
	var applied := false
	match _mode:
		Mode.DRAW_BLOCK:
			action = &"add_block"
			applied = _history.apply_intent(action, {
				"story_id": _story_id,
				"rect": preview["rect"],
			})
		Mode.MOVE_BLOCK, Mode.RESIZE_BLOCK:
			action = &"set_property"
			applied = _history.apply_intent(action, {
				"story_id": _story_id,
				"object_id": _object_id,
				"property": "block_rect",
				"value": preview["rect"],
			})
		Mode.MOVE_COMPONENT, Mode.MOVE_ENDPOINT:
			action = &"set_property"
			applied = _history.apply_intent(action, {
				"story_id": _story_id,
				"object_id": _object_id,
				"property": "component_endpoints",
				"value": {"a": preview["a"], "b": preview["b"]},
			})
		Mode.DRAW_COMPONENT:
			action = &"add_component"
			applied = _history.apply_intent(action, {
				"story_id": _story_id,
				"kind": _tool_id,
				"a": preview["a"],
				"b": preview["b"],
			})
		_:
			applied = false

	if not applied:
		_history.cancel_gesture()
		_reset()
		return false
	var committed_id := _committed_id()
	var recorded := _history.end_gesture()
	_reset()
	if not recorded:
		return false
	gesture_committed.emit(action, committed_id)
	return true


func cancel() -> bool:
	if _phase != Phase.DRAGGING:
		return false
	_phase = Phase.IDLE
	_history.cancel_gesture()
	_reset()
	return true


# --- internals ---------------------------------------------------------------


func _reset() -> void:
	_mode = Mode.NONE
	_handle = StudioSelection.Handle.NONE
	_endpoint = -1
	_component_kind = &""
	_preview = {}
	_guides = []
	preview_changed.emit({})


func _refresh_preview() -> void:
	_guides = []
	match _mode:
		Mode.DRAW_BLOCK:
			var rect := Rect2(_press, _current - _press).abs()
			var valid := rect.size.x >= MIN_SIZE - EPSILON and rect.size.y >= MIN_SIZE - EPSILON
			_preview = {
				"kind": &"block",
				"mode": &"create",
				"story_id": _story_id,
				"rect": rect,
				"valid": valid,
				"reason": "" if valid else "Drag at least 0.25 m in each direction.",
			}
			_guides = _axis_guides(_press) + _axis_guides(_current)
		Mode.MOVE_BLOCK:
			var delta := _current - _press
			_preview = {
				"kind": &"block",
				"mode": &"move",
				"story_id": _story_id,
				"id": _object_id,
				"rect": Rect2(_origin_rect.position + delta, _origin_rect.size),
				"valid": true,
				"reason": "",
			}
			_guides = _axis_guides(_current)
		Mode.RESIZE_BLOCK:
			var rect := StudioSelection.resize_rect(_origin_rect, _handle, _current)
			_preview = {
				"kind": &"block",
				"mode": &"resize",
				"story_id": _story_id,
				"id": _object_id,
				"handle": _handle,
				"origin": _origin_rect,
				"rect": rect,
				"valid": true,
				"reason": "",
			}
			_guides = _axis_guides(_current)
		Mode.DRAW_COMPONENT:
			var end_point := _lock_direction(_press, _current)
			var length := _press.distance_to(end_point)
			var valid := length >= MIN_SIZE - EPSILON
			_preview = {
				"kind": _tool_id,
				"mode": &"create",
				"story_id": _story_id,
				"a": _press,
				"b": end_point,
				"length": length,
				"valid": valid,
				"reason": "" if valid else "Drag at least 0.25 m.",
			}
			_guides = [{
				"axis": &"run",
				"from": _press,
				"to": _press + (_press.direction_to(end_point) * GUIDE_HALF_LENGTH),
			}]
		Mode.MOVE_COMPONENT:
			var delta := _current - _press
			_preview = {
				"kind": _component_kind,
				"mode": &"move",
				"story_id": _story_id,
				"id": _object_id,
				"a": _origin_a + delta,
				"b": _origin_b + delta,
				"length": _origin_a.distance_to(_origin_b),
				"valid": true,
				"reason": "",
			}
			_guides = _axis_guides(_current)
		Mode.MOVE_ENDPOINT:
			# The far end stays put; the dragged end follows the same 0/45/90 lock
			# as a new run, measured from the end that does not move.
			var fixed := _origin_b if _endpoint == 0 else _origin_a
			var moved := _lock_direction(fixed, _current)
			var a := moved if _endpoint == 0 else fixed
			var b := fixed if _endpoint == 0 else moved
			var length := a.distance_to(b)
			var valid := length >= MIN_SIZE - EPSILON
			_preview = {
				"kind": _component_kind,
				"mode": &"reshape",
				"story_id": _story_id,
				"id": _object_id,
				"endpoint": _endpoint,
				"a": a,
				"b": b,
				"length": length,
				"valid": valid,
				"reason": "" if valid else "Keep the run at least 0.25 m long.",
			}
			_guides = [{
				"axis": &"run",
				"from": fixed,
				"to": fixed + (fixed.direction_to(moved) * GUIDE_HALF_LENGTH),
			}]
		_:
			_preview = {}
			_guides = []


## 0/45/90 degree lock for a straight run. The pointer is projected onto the
## locked guide and the distance along it snaps to the current step, so the end
## lands on the snap lattice. Keeping the raw drag length instead put a slightly
## off-axis 5 m wall at 5.025 m, which never welds (1 mm) to a block corner.
func _lock_direction(from: Vector2, to: Vector2) -> Vector2:
	var delta := to - from
	if delta.length_squared() <= EPSILON * EPSILON:
		return from
	var angle := rad_to_deg(delta.angle())
	var snapped_angle := roundf(angle / 45.0) * 45.0
	if absf(angle - snapped_angle) > ANGLE_LOCK_DEG:
		return to
	var radians := deg_to_rad(snapped_angle)
	var direction := Vector2(roundf(cos(radians)), roundf(sin(radians)))
	var diagonal := not is_zero_approx(direction.x) and not is_zero_approx(direction.y)
	# Along a diagonal both axes move by the same amount: half the dot product.
	var along := delta.dot(direction) * (0.5 if diagonal else 1.0)
	along = snappedf(along, get_effective_snap_step())
	return from + direction * along


func _axis_guides(point: Vector2) -> Array[Dictionary]:
	return [
		{
			"axis": &"horizontal",
			"from": point - Vector2(GUIDE_HALF_LENGTH, 0.0),
			"to": point + Vector2(GUIDE_HALF_LENGTH, 0.0),
		},
		{
			"axis": &"vertical",
			"from": point - Vector2(0.0, GUIDE_HALF_LENGTH),
			"to": point + Vector2(0.0, GUIDE_HALF_LENGTH),
		},
	]


func _committed_id() -> StringName:
	if _draft == null:
		return &""
	match _mode:
		Mode.DRAW_BLOCK:
			var blocks := _draft.get_blocks(_story_id)
			if blocks.is_empty():
				return &""
			return StringName(blocks[blocks.size() - 1]["block_id"])
		Mode.DRAW_COMPONENT:
			var components := _draft.get_components(_story_id)
			if components.is_empty():
				return &""
			return StringName(components[components.size() - 1]["component_id"])
		Mode.MOVE_BLOCK, Mode.RESIZE_BLOCK, Mode.MOVE_COMPONENT, Mode.MOVE_ENDPOINT:
			return _object_id
	return &""
