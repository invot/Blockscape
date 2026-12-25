class_name AccessEditModule
extends PlanEditModule
## CP3.1 - entries and their external links (DESIGN.md §3 Access row, §5.3, §9 Gate 2).
##
## The Access step module. It never mutates the plan: one completed gesture is one
## `ctx.apply_edit({"kind": "set_entries", "entries": rows})` record, a live drag goes through
## `ctx.preview_edit`. Entries are `EntryNode` rows (`edge_index` + `t_along_edge`), so a moved
## entry rewrites only those two fields - id, mode and the external link are preserved.
##
## Gestures:
##   * click a ghost to accept it: `EntrySuggest` proposes a road entry where the perimeter
##     comes within 30 m of an existing road (one per 40 m), and bike/walk entries near path
##     rows when the world snapshot has them;
##   * click the perimeter to add an entry of the selected mode (Road, Bike, Walk);
##   * click an entry to select it: the selection card shows it with its Delete;
##   * drag an entry along the perimeter;
##   * Del removes the selected entry.
##
## Every entry hover carries its link preview: a T onto a road segment, a join of a road node
## when the row names one, or "no link yet" (Gate 2's advisory, never a refusal).

const MODULE_ID := &"access_edit"
const STEP := &"access"

## Pick reach on the screen; the metres are the reach without a camera, and the least.
const MARK_PICK_PX := 14.0
const LINE_PICK_PX := 12.0
## A press that moves less than this is a click, not a drag.
const DRAG_START_PX := 5.0
const DRAG_START_M := 0.05
const GHOST_PICK_M := 2.0
const ENTRY_PICK_M := 1.5
const PERIMETER_PICK_M := 2.0
## A drag that leaves the perimeter by more than this is ignored, not snapped to a far edge.
const PERIMETER_GIVE_UP_M := 40.0

const MODE_NAMES: Array[String] = ["road", "bike", "walk"]
const LABEL_ADD := "Add entry"
const LABEL_ACCEPT := "Accept entry"
const LABEL_DRAG := "Move entry"
const LABEL_DELETE := "Delete entry"

var _mode: int = EntryNode.Mode.ROAD
var _suggestions: Array[Dictionary] = []
var _drag: Dictionary = {}
var _selected_id: StringName = &""
var _hover: Dictionary = {}
var _world: Dictionary = {}
var _last_reason: String = ""
var _pointer := Vector2.INF


func get_module_id() -> StringName:
	return MODULE_ID


func get_step() -> StringName:
	return STEP


func activate(context: Object) -> void:
	super.activate(context)
	_mode = EntryNode.Mode.ROAD
	_drag = {}
	_selected_id = &""
	_last_reason = ""
	_hover = _idle_hover()
	_refresh_world()
	_refresh_suggestions()


func deactivate() -> void:
	_drag = {}
	_selected_id = &""
	_suggestions.clear()
	_world = {}
	_hover = _idle_hover()
	super.deactivate()


func is_gesture_open() -> bool:
	return not _drag.is_empty()


func get_last_refusal() -> String:
	return _last_reason


func get_selection() -> Dictionary:
	var row := _entry(_selected_id)
	if row.is_empty():
		return {}
	var link := EntrySuggest.link_preview(_entry_point(row), _link_context())
	var rows: Array = [{"label": "Connects to", "value": "a road beside it" if StringName(str(link.get("kind", &""))) != &"" else "nothing yet"}]
	if _entries().size() == 1:
		rows.append({"label": "Last one", "value": "a community needs one", "tone": 3})
	return {
		"kind": &"entry", "kind_label": "", "key": _selected_id,
		"label": _title(int(row.get("mode", 0))), "rows": rows,
		"actions": get_context_actions(_selected_id),
	}


static func _title(mode: int) -> String:
	return "%s access point" % MODE_NAMES[clampi(mode, 0, MODE_NAMES.size() - 1)].capitalize()


func _entry(id: StringName) -> Dictionary:
	if id != &"":
		for raw in _entries():
			if raw is Dictionary and StringName(str((raw as Dictionary).get("id", &""))) == id:
				return raw
	return {}


func get_context_actions(key: StringName) -> Array[Dictionary]:
	if _entry(key).is_empty():
		return []
	return [{"id": &"delete", "label": "Delete (Del)", "hint": "Remove this access point. Undo brings it back."}]


## The access points as handles of one size at every zoom. Real ones are round and white, the
## selected one is large and gold with arrows, a suggestion is a small blue diamond.
func get_shape_view() -> Dictionary:
	var handles: Array[Dictionary] = []
	var hovered := StringName(str(_hover.get("key", &"")))
	for ghost in _suggestions:
		handles.append({"kind": &"bend", "point": ghost.get("point", Vector2.ZERO), "hot": hovered == _ghost_key(ghost)})
	for raw in _entries():
		if not raw is Dictionary or _entry_point(raw) == Vector2.INF:
			continue
		var id := StringName(str((raw as Dictionary).get("id", &"")))
		var selected := id == _selected_id
		handles.append({
			"kind": &"move" if selected else &"corner", "point": _entry_point(raw),
			"selected": selected, "hot": not selected and hovered == StringName("entry_%s" % id),
		})
	return {
		"handles": handles, "pointer": _pointer,
		"hint": str(_hover.get("cursor_hint", "")) if hovered != &"" and _drag.is_empty() else "",
	}


static func _ghost_key(ghost: Dictionary) -> StringName:
	return StringName("ghost_%d_%d" % [int(ghost.get("edge_index", 0)), int(round(float(ghost.get("t", 0.0)) * 1000.0))])


func get_suggestions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(_suggestions)
	return out


func cancel() -> void:
	_drag = {}
	_selected_id = &""
	_last_reason = ""
	_hover = _idle_hover()


# --- pointer ----------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if ctx == null:
		return false
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	var point := plan_point(ground_hit)
	_pointer = point
	if not _drag.is_empty():
		return _drag_pointer(event, point)
	if event is InputEventMouseMotion:
		_update_hover(point)
		return false
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return false
	var taken := _press(point)
	_update_hover(point)
	return taken


## World-space ground hit to plan space `(x, z)`.
static func plan_point(ground_hit: Dictionary) -> Vector2:
	var position: Variant = ground_hit.get("position", Vector3.ZERO)
	if not (position is Vector3):
		return Vector2.ZERO
	var world: Vector3 = position
	return Vector2(world.x, world.z)


func _press(point: Vector2) -> bool:
	_last_reason = ""
	var entry := _nearest_entry(point)
	if not entry.is_empty():
		_selected_id = StringName(str(entry.get("id", &"")))
		_drag = {"row": (entry as Dictionary).duplicate(true), "moved": false, "from": point}
		return true
	_selected_id = &""
	var ghost := _nearest_suggestion(point)
	if not ghost.is_empty():
		return _accept(ghost)
	var edges := _edges()
	if edges.size() < 3:
		_last_reason = "Close the area first."
		return true
	var found := ArcEdgeMath.point_to_param(edges, point)
	if int(found.get("edge_index", -1)) < 0 or float(found.get("distance", INF)) > _reach(point, LINE_PICK_PX, PERIMETER_PICK_M):
		_last_reason = "Click the boundary to add an access point."
		return false
	return _add_entry(int(found["edge_index"]), float(found.get("t", 0.0)))


func _drag_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		if not bool(_drag["moved"]) and point.distance_to(_drag["from"]) < pick_radius(point, DRAG_START_PX, DRAG_START_M):
			return true
		var moved := _drag_candidate(point)
		if moved.is_empty():
			return true
		_drag["moved"] = true
		ctx.preview_edit({"kind": &"set_entries", "entries": moved})
		return true
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return false
	if not bool(_drag["moved"]):
		_drag = {} # a click selects and changes nothing
		_update_hover(point)
		return true
	# The candidate is computed from the live gesture state, so `_drag` is cleared after it.
	var moved := _drag_candidate(point)
	_drag = {}
	if moved.is_empty():
		_abort()
		return true
	return _apply({"kind": &"set_entries", "entries": moved}, LABEL_DRAG)


## The whole entry list with only the dragged entry's anchor rewritten.
func _drag_candidate(point: Vector2) -> Array:
	var row: Dictionary = _drag.get("row", {})
	if row.is_empty():
		return []
	var edges := _edges()
	if edges.size() < 3:
		return []
	var found := ArcEdgeMath.point_to_param(edges, point)
	if int(found.get("edge_index", -1)) < 0 or float(found.get("distance", INF)) > PERIMETER_GIVE_UP_M:
		return []
	var id := StringName(str(row.get("id", &"")))
	var rows: Array = []
	for raw in _entries():
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = (raw as Dictionary).duplicate(true)
		if StringName(str(entry.get("id", &""))) == id:
			entry["edge_index"] = int(found["edge_index"])
			entry["t_along_edge"] = clampf(float(found.get("t", 0.0)), 0.0, 1.0)
		rows.append(entry)
	return rows


func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	if key.keycode != KEY_DELETE and key.physical_keycode != KEY_DELETE:
		return false
	var target := _selected_id
	if target == &"":
		var found := _nearest_entry(_pointer) if _pointer.is_finite() else {}
		target = StringName(str(found.get("id", &"")))
	if target == &"":
		_last_reason = "Click an access point first, then press Del."
		return true
	return _delete_entry(target)


## Delete one entry by id. Shared by Del and the `delete` context action.
func _delete_entry(target: StringName) -> bool:
	var rows: Array = []
	for raw in _entries():
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		if StringName(str(entry.get("id", &""))) == target:
			continue
		rows.append((entry as Dictionary).duplicate(true))
	_selected_id = &""
	var gone := _apply({"kind": &"set_entries", "entries": rows}, LABEL_DELETE)
	_hover = _idle_hover()
	if gone and rows.is_empty():
		_last_reason = "A community needs at least one access point. Click the boundary to add one."
	return gone


# --- edits ------------------------------------------------------------------


func _accept(ghost: Dictionary) -> bool:
	var rows := _entries()
	var row := _entry_row(ghost, rows)
	rows.append(row)
	if not _apply({"kind": &"set_entries", "entries": rows}, LABEL_ACCEPT):
		return true
	_refresh_suggestions()
	return true


func _add_entry(edge_index: int, t: float) -> bool:
	var point := ArcEdgeMath.param_to_point(_edges(), edge_index, t)
	var link := EntrySuggest.link_preview(point, _link_context())
	var row := {
		"id": _next_entry_id(_entries()),
		"edge_index": edge_index,
		"t_along_edge": clampf(t, 0.0, 1.0),
		"mode": _mode,
		"external_kind": String(link.get("kind", &"")),
		"external_id": String(link.get("id", &"")),
	}
	var rows := _entries()
	rows.append(row)
	return _apply({"kind": &"set_entries", "entries": rows}, LABEL_ADD)


func _apply(record: Dictionary, label: String) -> bool:
	if ctx == null or not ctx.has_method("apply_edit"):
		_last_reason = "The planner is not open."
		return false
	var ok := bool(ctx.apply_edit(record, label))
	if not ok and ctx.has_method("get_last_refusal"):
		_last_reason = str(ctx.get_last_refusal())
		return false
	_last_reason = ""
	_refresh_world()
	_refresh_suggestions()
	return true


func _abort() -> void:
	_drag = {}
	if ctx != null and ctx.has_method("cancel_gesture"):
		ctx.cancel_gesture()


func _entry_row(ghost: Dictionary, rows: Array) -> Dictionary:
	return {
		"id": _next_entry_id(rows),
		"edge_index": int(ghost.get("edge_index", 0)),
		"t_along_edge": clampf(float(ghost.get("t", 0.5)), 0.0, 1.0),
		"mode": int(ghost.get("mode", EntryNode.Mode.ROAD)),
		"external_kind": String(ghost.get("external_kind", &"")),
		"external_id": String(ghost.get("external_id", &"")),
	}


## `rows` are the entrances so far, the ones being added in this same edit included.
func _next_entry_id(rows: Array) -> String:
	var used: Dictionary = {}
	for raw in rows:
		if raw is Dictionary:
			used[StringName(str((raw as Dictionary).get("id", &"")))] = true
	var index := 1
	while used.has(StringName("entry_%d" % index)):
		index += 1
	return "entry_%d" % index


# --- lookups ----------------------------------------------------------------


func _entry_point(row: Dictionary) -> Vector2:
	var edges := _edges()
	var index := int(row.get("edge_index", 0))
	if index < 0 or index >= edges.size():
		return Vector2.INF
	return ArcEdgeMath.param_to_point(edges, index, float(row.get("t_along_edge", 0.5)))


func _nearest_entry(point: Vector2) -> Dictionary:
	var best := _reach(point, MARK_PICK_PX, ENTRY_PICK_M)
	var out: Dictionary = {}
	for raw in _entries():
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var at := _entry_point(entry)
		if at == Vector2.INF:
			continue
		var distance := at.distance_to(point)
		if distance <= best:
			best = distance
			out = entry
	return out


func _nearest_suggestion(point: Vector2) -> Dictionary:
	var best := _reach(point, MARK_PICK_PX, GHOST_PICK_M)
	var out: Dictionary = {}
	for ghost in _suggestions:
		var at: Vector2 = ghost.get("point", Vector2.ZERO)
		var distance := at.distance_to(point)
		if distance <= best:
			best = distance
			out = ghost
	return out


func controller_cursor() -> Vector2:
	return _pointer if _pointer.is_finite() else Vector2.ZERO


func _reach(point: Vector2, pixels: float, metres: float) -> float:
	return maxf(pick_radius(point, pixels, metres), metres)


# --- hover ------------------------------------------------------------------


func _update_hover(point: Vector2) -> void:
	var hover := _idle_hover()
	var ghost := _nearest_suggestion(point)
	var entry := _nearest_entry(point)
	if not entry.is_empty():
		hover = _hover_row(
			"entry_%s" % str(entry.get("id", &"")), &"entry", &"drag_entry",
			"%s\n%s" % [_title(int(entry.get("mode", 0))), "Drag to move · Del removes it"
				if StringName(str(entry.get("id", &""))) == _selected_id else "Click to select · Drag to move"]
		)
	elif not ghost.is_empty():
		hover = _hover_row(String(_ghost_key(ghost)), &"entry_suggestion", &"accept",
			"Suggested %s\nClick to add it" % _title(int(ghost.get("mode", 0))).to_lower())
	else:
		var edges := _edges()
		if edges.size() >= 3:
			var found := ArcEdgeMath.point_to_param(edges, point)
			if float(found.get("distance", INF)) <= _reach(point, LINE_PICK_PX, PERIMETER_PICK_M):
				hover = _hover_row(
					"perimeter", &"perimeter", &"add_entry",
					"Click to add a %s" % _title(_mode).to_lower()
				)
	if not _last_reason.is_empty():
		hover["cursor_hint"] = _last_reason
	_hover = hover


func get_hover() -> Dictionary:
	return _hover


func _hover_row(key: String, kind: StringName, handle: StringName, hint: String) -> Dictionary:
	return {
		"key": StringName(key),
		"kind": kind,
		"handle": handle,
		"cursor_hint": hint,
		"guides": [],
	}


func _idle_hover() -> Dictionary:
	return {
		"key": &"",
		"kind": &"",
		"handle": &"add_entry",
		"cursor_hint": "Click the boundary to add an access point",
		"guides": [],
	}


# --- options ----------------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	var option := ToolOption.new()
	option.id = &"entry_mode"
	option.label = "Entry"
	option.kind = ToolOption.Kind.SELECT
	option.value = MODE_NAMES[clampi(_mode, 0, MODE_NAMES.size() - 1)]
	option.options = PackedStringArray(MODE_NAMES)
	return [option]


func get_option_value(id: StringName) -> Variant:
	if id == &"entry_mode":
		return MODE_NAMES[clampi(_mode, 0, MODE_NAMES.size() - 1)]
	return null


## `accept_suggestions`: every offered ghost in one `set_entries` record, so a bulk
## accept is one history entry and one undo.
func accept_suggestions() -> bool:
	if _suggestions.is_empty():
		_last_reason = "No suggestions to accept."
		return false
	var rows := _entries()
	for ghost in _suggestions:
		rows.append(_entry_row(ghost, rows))
	if not _apply({"kind": &"set_entries", "entries": rows}, "Accept entries"):
		return false
	_suggestions.clear()
	return true


func handle_context_action(action: StringName, key: StringName) -> bool:
	if action != &"delete":
		return false
	var target := key
	if target == &"":
		target = _selected_id
	if target == &"":
		_last_reason = "Click an access point first, then press Del."
		return false
	return _delete_entry(target)


func set_option(id: StringName, value: Variant) -> void:
	if id != &"entry_mode":
		return
	if value is int:
		_mode = clampi(int(value), 0, EntryNode.Mode.size() - 1)
		return
	var name := StringName(str(value))
	var index := MODE_NAMES.find(String(name))
	if index >= 0:
		_mode = index
		return
	match name:
		&"ROAD", &"Road":
			_mode = EntryNode.Mode.ROAD
		&"BIKE", &"Bike":
			_mode = EntryNode.Mode.BIKE
		&"WALK", &"Walk":
			_mode = EntryNode.Mode.WALK


# --- world and plan ---------------------------------------------------------


func _link_context() -> Dictionary:
	return {
		"road_edges": _world.get("road_edges", []),
		"paths": _world.get("paths", []),
	}


func _refresh_suggestions() -> void:
	_suggestions.clear()
	var edges := _edges()
	if edges.size() < 3:
		return
	for ghost in EntrySuggest.suggest(edges, _link_context()):
		_suggestions.append(ghost)
	# A ghost that a committed entry already sits on is not offered again.
	var kept: Array[Dictionary] = []
	for ghost in _suggestions:
		var at: Vector2 = ghost.get("point", Vector2.ZERO)
		var taken := false
		for raw in _entries():
			if not (raw is Dictionary):
				continue
			if _entry_point(raw as Dictionary).distance_to(at) < GHOST_PICK_M:
				taken = true
				break
		if not taken:
			kept.append(ghost)
	_suggestions = kept


func _refresh_world() -> void:
	_world = {}
	if ctx == null or not ctx.has_method("build_preview_snapshot"):
		return
	var snapshot: Variant = ctx.build_preview_snapshot()
	if not (snapshot is Dictionary):
		return
	var world: Variant = (snapshot as Dictionary).get("world")
	if world is Dictionary:
		_world = world


func _plan_snapshot() -> Dictionary:
	if ctx == null or not ctx.has_method("get_plan_snapshot"):
		return {}
	var value: Variant = ctx.get_plan_snapshot()
	return value if value is Dictionary else {}


func _edges() -> Array:
	var rows: Variant = _plan_snapshot().get("edges", [])
	return rows if rows is Array else []


func _entries() -> Array:
	var rows: Variant = _plan_snapshot().get("entries", [])
	return rows if rows is Array else []
