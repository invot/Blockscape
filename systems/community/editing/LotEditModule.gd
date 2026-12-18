class_name LotEditModule
extends PlanEditModule
## CP3.3 - the Lots step (DESIGN.md §3, §6.4, §6.6, §11).
##
## Select a lot with a click and Shift to add; hover a lot line to read its divider
## handle and both neighbour widths; drag it in 0.5 m steps, clamped so neither lot
## drops under `min_width`. The brush places a 20 m (or stepped) lot on a frontage with
## the neighbours' re-flow already drawn, and the freeform mode turns a dragged
## rectangle into snapped stations. CR-077 adds the other tools PROPOSAL §3 lists:
## Line targets and drags one lot line, Merge takes two clicked adjacent lots through
## the `merge` context action, and Split cuts the clicked lot into `split_parts`. Every
## completed gesture is exactly one `ctx.apply_edit()` call, so the planner history gets
## one entry per gesture.
##
## The module never touches `CommandStack`, `RoadService` or `ParcelManager`, and it
## never writes the plan itself: it changes lots only through the session context and
## `LotReflow`/`LotBrush` (pure). All hover geometry is plain data.

const MODULE_ID := &"lot_edit"
const STEP := &"lots"

const MODE_SELECT := &"select"
const MODE_BRUSH := &"brush"
const MODE_LINE := &"line"
const MODE_MERGE := &"merge"
const MODE_SPLIT := &"split"
const MODE_FREEFORM := &"freeform"
## `select` is the resting pointer; the five tools after it are PROPOSAL §3's Lots
## column, in its order.
const MODES: Array[StringName] = [
	MODE_SELECT, MODE_BRUSH, MODE_LINE, MODE_MERGE, MODE_SPLIT, MODE_FREEFORM,
]

const BRUSH_SNAP_M := 0.5
const LABEL_INSET_M := 2.0
const MIN_SPLIT_PARTS := 2
const MAX_SPLIT_PARTS := 6

var mode: StringName = MODE_SELECT
var brush_width: float = LotBrush.DEFAULT_WIDTH_M
var split_parts: int = MIN_SPLIT_PARTS
## Selected lot keys, in click order.
var selection: Array[StringName] = []

var _hover: Dictionary = {}
var _ghost: Dictionary = {}
var _drag: Dictionary = {}
var _last_refusal: String = ""
## CP5.2: Shift on the last pointer event suspends the magnetism.
var _shift := false


func get_module_id() -> StringName:
	return MODULE_ID


func get_step() -> StringName:
	return STEP


func activate(context: Object) -> void:
	super.activate(context)
	clear_state()


func deactivate() -> void:
	clear_state()
	super.deactivate()


func clear_state() -> void:
	selection.clear()
	_hover = {}
	_ghost = {}
	_drag = {}
	_last_refusal = ""


func get_selection() -> Array[StringName]:
	return selection.duplicate()


func get_ghost() -> Dictionary:
	return _ghost


func get_last_refusal() -> String:
	return _last_refusal


func is_gesture_open() -> bool:
	return not _drag.is_empty()


func cancel() -> void:
	_drag = {}
	_ghost = {}
	_hover = {}
	_last_refusal = ""


# --- options ----------------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = []
	out.append(_option(&"mode", "Mode", ToolOption.Kind.SELECT, mode, 0.0, 1.0, 0.0, MODES))
	out.append(_option(
		&"brush_width", "Brush width", ToolOption.Kind.SLIDER, brush_width,
		_min_width(), _max_brush_width(), BRUSH_SNAP_M, [], "m"
	))
	out.append(_option(
		&"split_parts", "Split into", ToolOption.Kind.STEPPER, float(split_parts),
		float(MIN_SPLIT_PARTS), float(MAX_SPLIT_PARTS), 1.0, []
	))
	return out


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"mode":
			var next := StringName(str(value))
			if MODES.has(next):
				mode = next
				selection.clear()
				_drag = {}
				_ghost = {}
				_hover = {}
		&"brush_width":
			brush_width = LotBrush.clamp_width(
				float(value), _min_width(), _max_brush_width()
			)
		&"split_parts":
			split_parts = clampi(int(value), MIN_SPLIT_PARTS, MAX_SPLIT_PARTS)


func _option(
	id: StringName,
	label: String,
	kind: int,
	value: Variant,
	min_value: float,
	max_value: float,
	step: float,
	options: Array,
	unit: String = ""
) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = kind
	option.value = value
	option.min_value = min_value
	option.max_value = max_value
	option.step = step
	var packed := PackedStringArray()
	for entry in options:
		packed.append(str(entry))
	option.options = packed
	option.unit = unit
	return option


# --- pointer ----------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if ctx == null:
		return false
	if event is InputEventKey:
		return _on_key(event as InputEventKey)
	# A release ends the gesture even when the ray missed the ground.
	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		_shift = (event as InputEventMouseButton).shift_pressed
		return _on_release()
	var point := _point_of(ground_hit)
	if not bool(point["ok"]):
		return is_gesture_open()
	if event is InputEventMouseMotion:
		_shift = (event as InputEventMouseMotion).shift_pressed
		return _on_motion(point["point"] as Vector2)
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if button.pressed:
			_shift = button.shift_pressed
			return _on_press(point["point"] as Vector2, button.shift_pressed)
	return false


func get_hover() -> Dictionary:
	if _hover.is_empty():
		return {"key": &"", "kind": &"", "handle": &"", "cursor_hint": "", "guides": [], "refused": false}
	# CP5.2: the overlay's refusal nudge reads these two keys; no session seam is needed.
	_hover["refused"] = _last_refusal != ""
	if _last_refusal != "":
		_hover["reason"] = _last_refusal
	# Shift suspends the magnetism; the overlay draws no guides while it is held.
	_hover["suspend"] = _shift
	return _hover


func _on_key(event: InputEventKey) -> bool:
	if not event.pressed or event.echo:
		return false
	if event.keycode == KEY_BRACKETLEFT or event.keycode == KEY_BRACKETRIGHT:
		var direction := -1 if event.keycode == KEY_BRACKETLEFT else 1
		brush_width = LotBrush.step_width(brush_width, direction, _min_width(), _max_brush_width())
		if mode != MODE_BRUSH:
			mode = MODE_BRUSH
		return true
	if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
		if selection.is_empty():
			return false
		return request_context_action(&"reset", {"key": selection[0]})
	return false


func _on_motion(point: Vector2) -> bool:
	match StringName(_drag.get("mode", &"")):
		&"divider":
			return _drag_divider(point)
		&"freeform":
			return _drag_freeform(point)
	return _update_hover(point)


func _on_press(point: Vector2, shift: bool) -> bool:
	_update_hover(point)
	var kind := StringName(_hover.get("kind", &""))
	# CR-077: Line, Merge and Split are single-purpose. A hit that is not theirs is
	# refused, never turned into a selection or a placement.
	if mode == MODE_LINE and kind != &"lot_line":
		return false
	if (mode == MODE_MERGE or mode == MODE_SPLIT) and kind != &"lot":
		return false
	if kind == &"lot_line":
		var divider: Dictionary = _hover.get("divider", {})
		var block: Dictionary = _hover.get("block", {})
		if divider.is_empty() or block.is_empty():
			return false
		_drag = {
			"mode": &"divider",
			"block": block,
			"s": float(divider["s"]),
			"overrides": _overrides(),
		}
		return true
	if kind == &"lot":
		var key := StringName(_hover.get("key", &""))
		if mode == MODE_MERGE:
			return _merge_click(key)
		if mode == MODE_SPLIT:
			_select(key, false)
			return request_context_action(&"split", {"key": key, "parts": split_parts})
		_select(key, shift)
		return true
	if mode == MODE_BRUSH:
		if _ghost.is_empty():
			return false
		if not bool(_ghost.get("ok", false)):
			_last_refusal = String(_ghost.get("reason", "no_room"))
			return true
		var record: Dictionary = _ghost.get("record", {})
		if record.is_empty():
			return false
		_last_refusal = ""
		return _apply(record, "Place lot")
	if mode == MODE_FREEFORM:
		var freeform_block := _block_at(point)
		if freeform_block.is_empty():
			return false
		_drag = {"mode": &"freeform", "start": point, "block": freeform_block, "overrides": _overrides()}
		return true
	_select(&"", false)
	return false


func _on_release() -> bool:
	var mode_value := StringName(_drag.get("mode", &""))
	if mode_value == &"":
		return false
	var pending: Dictionary = _drag.get("pending", {})
	_drag = {}
	_ghost = {}
	if pending.is_empty():
		return true
	var label := "Move lot line" if mode_value == &"divider" else "Freeform lot"
	return _apply(pending, label)


func _drag_divider(point: Vector2) -> bool:
	var block: Dictionary = _drag.get("block", {})
	var station_s := float(_drag.get("s", 0.0))
	# CP5.2: the drag point is magnetised to the plan's lot lines, street edges and
	# boundary; Shift (held) suspends it. The snap is pure and cached per revision.
	var snapped := snapped_drag_point(point, _shift)
	var target := LotBrush.nearest_s(block, snapped["point"] as Vector2)
	var result := LotReflow.move_divider(block, station_s, target, _drag.get("overrides", []))
	if not bool(result.get("ok", false)):
		_last_refusal = String(result.get("reason", "no_room"))
		return true
	var record: Dictionary = (result.get("overrides", []) as Array)[0]
	var previous: Dictionary = _drag.get("pending", {})
	if previous.is_empty() or previous.get("s") != record.get("s"):
		if ctx != null and ctx.has_method("preview_edit"):
			ctx.call("preview_edit", record)
	_drag["pending"] = record
	_hover = _divider_hover(block, result, record, _drag.get("overrides", []))
	return true


func _drag_freeform(point: Vector2) -> bool:
	var block: Dictionary = _drag.get("block", {})
	var start: Vector2 = _drag.get("start", Vector2.ZERO)
	var polygon := rect_polygon(start, point)
	if polygon.size() < 3:
		_last_refusal = "too_small"
		_hover = {"key": &"", "kind": &"freeform", "handle": &"ghost", "cursor_hint": "Drag a rectangle at least 0.5 m wide.", "guides": []}
		return true
	var result := LotReflow.freeform_to_stations(block, polygon)
	if not bool(result.get("ok", false)):
		_last_refusal = String(result.get("reason", "invalid_polygon"))
		_hover = {"key": &"", "kind": &"freeform", "handle": &"ghost", "cursor_hint": _refusal_hint(_last_refusal), "guides": []}
		return true
	var record: Dictionary = (result.get("overrides", []) as Array)[0]
	if ctx != null and ctx.has_method("preview_edit"):
		ctx.call("preview_edit", record)
	_drag["pending"] = record
	_ghost = {"ok": true, "record": record, "polygon": polygon, "lots": result.get("lots", [])}
	_hover = {
		"key": StringName(record.get("id", &"")),
		"kind": &"freeform",
		"handle": &"ghost",
		"cursor_hint": "Release to place the freeform lot.",
		"guides": [],
		"polygon": polygon,
	}
	return true


func _update_hover(point: Vector2) -> bool:
	for block in _blocks():
		var block_key := StringName(block.get("key", &""))
		var lots := _lots_for(block_key)
		# The brush owns the cursor while it is armed: it is the explicit mode, and a
		# frontage point also lies inside the lot that touches it.
		if mode == MODE_BRUSH:
			var brush_ghost := LotBrush.ghost(block, _overrides(), point, brush_width)
			if not bool(brush_ghost.get("ok", false)):
				_last_refusal = String(brush_ghost.get("reason", ""))
				_ghost = brush_ghost
				_hover = {
					"key": &"",
					"kind": &"brush",
					"handle": &"ghost",
					"cursor_hint": _refusal_hint(_last_refusal),
					"guides": [],
					"block": block,
					"ghost": brush_ghost,
				}
				return true
			_last_refusal = ""
			var brush_placed: Dictionary = brush_ghost.get("placed", {})
			_ghost = brush_ghost
			_hover = {
				"key": StringName(brush_placed.get("key", &"")),
				"kind": &"brush",
				"handle": &"ghost",
				"cursor_hint": "Click to place a %.1f m lot. [ ] changes the width." % float(brush_ghost.get("width", 0.0)),
				"guides": _ghost_guides(brush_ghost),
				"block": block,
				"ghost": brush_ghost,
			}
			return true
		# Line targets only a lot line; Merge and Split target only a lot. Select and
		# Freeform keep both hits.
		if mode != MODE_MERGE and mode != MODE_SPLIT:
			var divider := LotReflow.divider_at(block, lots, point)
			if not divider.is_empty():
				_hover = _divider_hover(block, divider, {}, _overrides())
				_ghost = {}
				return true
		if mode == MODE_LINE:
			continue
		var lot := LotReflow.lot_at(block, lots, point)
		if not lot.is_empty():
			_hover = {
				"key": StringName(lot.get("key", &"")),
				"kind": &"lot",
				"handle": &"lot",
				"cursor_hint": _lot_hint(),
				"guides": [],
				"block_key": block_key,
				"garage": StringName(lot.get("garage", &"")),
			}
			_ghost = {}
			return true
	# A hover that found nothing has no refusal to report; a stale reason would put the
	# refuse cursor and the overlay's nudge on empty ground.
	_last_refusal = ""
	_hover = {}
	_ghost = {}
	if mode == MODE_LINE:
		_hover = {
			"key": &"",
			"kind": &"",
			"handle": &"",
			"cursor_hint": "Hover a lot line and drag it.",
			"guides": [],
		}
	return false


## Hover payload for a lot line: both neighbour widths, with the label positions and
## text the overlay draws. `result` may be a `move_divider` result (live drag) or a
## `divider_at` hit (hover, `record` empty).
func _divider_hover(
	block: Dictionary,
	result: Dictionary,
	record: Dictionary,
	overrides: Array
) -> Dictionary:
	var params := _params()
	var loop := LotTiler.loop_for(block, params)
	var station_s := float(result.get("s", 0.0))
	if not record.is_empty():
		station_s = float(record.get("s", station_s))
	var divider_point := FrontageLoop.point_at(loop, station_s)
	var width_a := float(result.get("width_a", 0.0))
	var width_b := float(result.get("width_b", 0.0))
	var tangent := FrontageLoop.tangent_at(loop, station_s)
	var inward := FrontageLoop.inward_normal_at(loop, station_s)
	var position_a := divider_point - tangent * (width_a * 0.5) + inward * LABEL_INSET_M
	var position_b := divider_point + tangent * (width_b * 0.5) + inward * LABEL_INSET_M
	var lot_a := StringName(result.get("lot_a", &""))
	var lot_b := StringName(result.get("lot_b", &""))
	var guides: Array[Dictionary] = []
	guides.append(_label(position_a, width_a, lot_a))
	guides.append(_label(position_b, width_b, lot_b))
	var hint := "Drag to move the lot line."
	if bool(result.get("clamped", false)):
		hint = "The lot line stops at the minimum width."
	return {
		"key": lot_a if lot_a != &"" else StringName(result.get("lot_key", &"")),
		"kind": &"lot_line",
		"handle": &"divider",
		"cursor_hint": hint,
		"guides": guides,
		"position": divider_point,
		"s": station_s,
		"width_a": width_a,
		"width_b": width_b,
		"divider": result,
		"block": block,
		"overrides": overrides,
	}


func _ghost_guides(ghost: Dictionary) -> Array[Dictionary]:
	var placed: Dictionary = ghost.get("placed", {})
	var polygon := FrontageLoop.polygon_of(placed.get("polygon", PackedVector2Array()))
	if polygon.size() < 3:
		return []
	var centre := polygon[0]
	for point in polygon:
		centre += point
	centre /= float(polygon.size())
	return [_label(centre, float(ghost.get("width", 0.0)), StringName(placed.get("key", &"")))]


func _label(position: Vector2, width_m: float, target: StringName) -> Dictionary:
	return {
		"kind": &"width_label",
		"position": position,
		"text": "%.1f m" % width_m,
		"width_m": width_m,
		"target": target,
	}


## Merge is a two-click tool: the first click starts the pair, the second merges it
## through the same context action the selection menu uses. A refused pair stays
## selected; the next click starts a new pair from that lot.
func _merge_click(key: StringName) -> bool:
	if key == &"":
		return false
	_last_refusal = ""
	if selection.has(key):
		return true
	if selection.size() >= 2:
		selection = [key]
		return true
	selection.append(key)
	if selection.size() < 2:
		return true
	return request_context_action(&"merge", {"key": key})


func _lot_hint() -> String:
	match mode:
		MODE_MERGE:
			if selection.size() < 2:
				return "Click two adjacent lots to merge them."
			return "Click a lot to start a new pair."
		MODE_SPLIT:
			return "Click a lot to split it into %d." % split_parts
	return "Click to select. Shift adds to the selection."


func _select(key: StringName, additive: bool) -> void:
	_last_refusal = ""
	if key == &"":
		selection.clear()
		return
	if additive:
		if selection.has(key):
			selection.erase(key)
		else:
			selection.append(key)
		return
	selection = [key]


func _refusal_hint(reason: String) -> String:
	match reason:
		"no_frontage":
			return "A lot needs a street, alley or community edge to face."
		"too_narrow":
			return "That lot would be narrower than the minimum."
		"too_wide":
			return "That lot is wider than the frontage."
		"no_room":
			return "The neighbours cannot re-flow around that lot."
		"invalid_polygon", "polygon_does_not_face_the_block":
			return "That shape does not face the block."
		"coverage":
			return "The block would not cover completely."
	return "That lot cannot go there."


# --- context actions --------------------------------------------------------


## The session's flat route: `handle_context_action(action, key)` becomes the same
## payload `request_context_action()` expects, so there is one implementation.
func handle_context_action(action: StringName, key: StringName) -> bool:
	return request_context_action(action, {"key": key})


## DESIGN §11 `context_action`: merge, split, pin, unpin, reset, set_garage,
## set_block_depth. Returns false with `get_last_refusal()` set when refused.
func request_context_action(action: StringName, payload: Dictionary = {}) -> bool:
	if ctx == null:
		return _refuse("no_session")
	var key := StringName(payload.get("key", selection[0] if not selection.is_empty() else &""))
	match action:
		&"merge":
			if selection.size() != 2:
				return _refuse("select_two_lots")
			var block_a := _block_of_lot(selection[0])
			if block_a.is_empty():
				return _refuse("unknown_lot")
			var overrides := _overrides()
			var merged := LotReflow.merge(block_a, selection[0], selection[1], overrides)
			if not bool(merged.get("ok", false)):
				return _refuse(String(merged.get("reason", "")))
			var record: Dictionary = (merged.get("overrides", []) as Array)[0]
			selection = [selection[0]]
			return _apply(record, "Merge lots")
		&"split":
			if key == &"":
				return _refuse("no_selection")
			var block_b := _block_of_lot(key)
			if block_b.is_empty():
				return _refuse("unknown_lot")
			var parts := clampi(int(payload.get("parts", split_parts)), MIN_SPLIT_PARTS, MAX_SPLIT_PARTS)
			var split := LotReflow.split(block_b, key, parts, _overrides())
			if not bool(split.get("ok", false)):
				return _refuse(String(split.get("reason", "")))
			return _apply((split.get("overrides", []) as Array)[0], "Split lot")
		&"pin", &"unpin":
			if key == &"":
				return _refuse("no_selection")
			var block_c := _block_of_lot(key)
			if block_c.is_empty():
				return _refuse("unknown_lot")
			var pinned := LotReflow.pin_lot(block_c, key) if action == &"pin" else LotReflow.unpin_lot(block_c, key)
			if not bool(pinned.get("ok", false)):
				return _refuse(String(pinned.get("reason", "")))
			return _apply((pinned.get("overrides", []) as Array)[0], "Pin lot" if action == &"pin" else "Unpin lot")
		&"reset":
			if key == &"":
				return _refuse("no_selection")
			var reduced := LotReflow.reset_lots_overrides(_overrides(), key)
			if ctx.has_method("replace_overrides"):
				var applied: Variant = ctx.call("replace_overrides", reduced, "Reset lot to automatic")
				return bool(applied)
			return _refuse("reset_needs_set_overrides")
		&"reset_all_lots":
			var cleared := LotReflow.reset_lots_overrides(_overrides())
			if ctx.has_method("replace_overrides"):
				var applied_all: Variant = ctx.call("replace_overrides", cleared, "Reset all lots")
				return bool(applied_all)
			return _refuse("reset_needs_set_overrides")
		&"set_garage":
			if key == &"":
				return _refuse("no_selection")
			var block_d := _block_of_lot(key)
			if block_d.is_empty():
				return _refuse("unknown_lot")
			var garage := StringName(payload.get("garage", &"front"))
			var result := LotReflow.set_garage(block_d, key, garage)
			if not bool(result.get("ok", false)):
				return _refuse(_garage_reason(key, block_d, garage, String(result.get("reason", ""))))
			return _apply((result.get("overrides", []) as Array)[0], "Set garage")
		&"set_block_depth":
			var depth := float(payload.get("depth_m", _params().get("lot_depth_m", 33.5)))
			var block_e := _block_of_lot(key) if key != &"" else _first_block()
			if block_e.is_empty():
				return _refuse("no_block")
			var depth_result := LotReflow.set_block_depth(block_e, depth, _overrides())
			if not bool(depth_result.get("ok", false)):
				return _refuse(String(depth_result.get("reason", "")))
			return _apply((depth_result.get("overrides", []) as Array)[0], "Set block depth")
	return _refuse("unknown_action")


## The plan's override list with every lot record removed, and nothing else touched.
func reset_all_lots_overrides() -> Array:
	return LotReflow.reset_lots_overrides(_overrides())


func _garage_reason(key: StringName, block: Dictionary, garage: StringName, fallback: String) -> String:
	if garage == &"rear_alley":
		return "garage_needs_alley"
	if garage == &"side_turn":
		return "garage_needs_corner"
	return fallback


func _apply(record: Dictionary, label: String) -> bool:
	if record.is_empty() or ctx == null:
		return false
	if not ctx.has_method("apply_edit"):
		return false
	var applied: Variant = ctx.call("apply_edit", record, label)
	_last_refusal = "" if bool(applied) else "refused"
	return bool(applied)


func _refuse(reason: String) -> bool:
	_last_refusal = reason
	return false


# --- context reading --------------------------------------------------------


func _snapshot() -> Dictionary:
	if ctx != null and ctx.has_method("get_plan_snapshot"):
		var snapshot: Variant = ctx.call("get_plan_snapshot")
		if snapshot is Dictionary:
			return snapshot
	return {}


func _result() -> Dictionary:
	if ctx != null and ctx.has_method("get_preview_result"):
		var result: Variant = ctx.call("get_preview_result")
		if result is Dictionary:
			return result
	return {}


func _params() -> Dictionary:
	var params: Variant = _snapshot().get("params", {})
	return params if params is Dictionary else {}


func _overrides() -> Array:
	var overrides: Variant = _snapshot().get("overrides", [])
	return overrides if overrides is Array else []


## Preview blocks carry key/polygon/holes; the loop and the depth need the plan's
## street graph and parameters, which the module attaches here.
func _blocks() -> Array[Dictionary]:
	var result := _result()
	var params := _params()
	var overrides := _overrides()
	var graph: Dictionary = result.get("street_graph", {}) if result.get("street_graph", {}) is Dictionary else {}
	var out: Array[Dictionary] = []
	for raw in result.get("blocks", []):
		if not (raw is Dictionary):
			continue
		var block: Dictionary = (raw as Dictionary).duplicate()
		block["street_graph"] = graph
		block["params"] = params
		block["overrides"] = overrides
		out.append(block)
	return out


func _lots_for(block_key: StringName) -> Array:
	var out: Array = []
	for raw in _result().get("lots", []):
		if raw is Dictionary and StringName((raw as Dictionary).get("block_key", &"")) == block_key:
			out.append(raw)
	return out


func _block_at(point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_area := INF
	for block in _blocks():
		var polygon := FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))
		if polygon.size() < 3 or not Geom2D.point_in_polygon(point, polygon):
			continue
		var area := absf(Geom2D.signed_area(polygon))
		if area < best_area:
			best_area = area
			best = block
	return best


func _block_of_lot(lot_key: StringName) -> Dictionary:
	var text := String(lot_key)
	var slash := text.find("/")
	var block_key := text.substr(0, slash) if slash > 0 else ""
	for block in _blocks():
		if StringName(block.get("key", &"")) == StringName(block_key):
			return block
	return {}


func _first_block() -> Dictionary:
	var blocks := _blocks()
	return blocks[0] if not blocks.is_empty() else {}


func _min_width() -> float:
	return float(LotTiler.resolve_params(_params()).min_width_m)


func _max_brush_width() -> float:
	var blocks := _blocks()
	if blocks.is_empty():
		return LotTiler.resolve_params(_params()).lot_width_m * LotBrush.MAX_WIDTH_FACTOR
	return LotBrush.max_width_for(blocks[0], _params())


func _point_of(ground_hit: Dictionary) -> Dictionary:
	if not bool(ground_hit.get("hit", false)):
		return {"ok": false, "point": Vector2.ZERO}
	var position: Variant = ground_hit.get("position", Vector3.ZERO)
	if position is Vector3:
		var vector: Vector3 = position
		return {"ok": true, "point": Vector2(vector.x, vector.z)}
	if position is Vector2:
		return {"ok": true, "point": position}
	return {"ok": false, "point": Vector2.ZERO}


## A drag rectangle as a CCW polygon with 0.5 m corners. Empty when it is too thin to
## be a lot.
static func rect_polygon(a: Vector2, b: Vector2) -> PackedVector2Array:
	var x0 := snappedf(minf(a.x, b.x), BRUSH_SNAP_M)
	var x1 := snappedf(maxf(a.x, b.x), BRUSH_SNAP_M)
	var z0 := snappedf(minf(a.y, b.y), BRUSH_SNAP_M)
	var z1 := snappedf(maxf(a.y, b.y), BRUSH_SNAP_M)
	if x1 - x0 < BRUSH_SNAP_M or z1 - z0 < BRUSH_SNAP_M:
		return PackedVector2Array()
	return Geom2D.to_ccw(PackedVector2Array([
		Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1),
	]))
