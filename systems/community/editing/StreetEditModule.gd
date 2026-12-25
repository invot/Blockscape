class_name StreetEditModule
extends PlanEditModule
## CP3.2 - drag, draw and reshape streets with the angle guard (DESIGN.md §3, §6.2, §6.6, §9).
##
## The Streets step module. It never mutates the plan: a live drag goes through
## `ctx.preview_edit(record)` every frame and the release calls `ctx.apply_edit(record, label)`,
## so one gesture is exactly one history entry (PlanHistory keeps the snapshot the gesture
## started from).
##
## Pick priority is nodes, then edge mid handles, then edges. A press starts one of:
##   * a node drag, or a click on a node, a move and a second click -> `move_node`, on the
##                         clean angles of its streets (RoadAngles) and projected by `AngleGuard.project()` to the 45 degree
##                         envelope; the guarded position is what `get_hover()["amber"]` reports.
##   * a mid-handle drag -> `set_edge_curve`, bulge clamped to 0.6 x chord and to the class's
##                         centreline radius (`AngleGuard.max_bulge_for_radius`).
##   * an edge drag      -> draw a new street that starts on a T junction (`split_edges`).
##   * a ground drag     -> draw from the nearest node or edge, ending on a node, an edge
##                         (junction) or open ground (a bulb past 60 m). A crossing picks a
##                         `via` node, which makes a 4-way junction.
## Every drawn street is one `add_edge` record with a manual key (`m:edge:N`), which is what
## CP2.2's `StreetOverrides.apply()` already understands; CP3.2 extends that file with node
## creation and splits.
##
## Context actions (change type, delete, reset, pin) are methods here so a later session prompt
## can route the `context_action` intent to the active module; the session's intent is still a
## refusal in CP2.1, so nothing is faked.

const MODULE_ID := &"street_edit"
const STEP := &"streets"

const NODE_PICK_M := 3.0
const HANDLE_PICK_M := 4.0
const EDGE_PICK_M := 2.0
const ANCHOR_M := 12.0
const DRAG_START_M := 0.4
const MIN_DRAW_M := 2.0
const MIN_JOIN_DEG := AngleGuard.MIN_JOIN_DEG
const BULB_TRIGGER_M := 60.0
const BULB_RADIUS_M := 12.5
## A curve drag commits when the bulge actually changed, including *to* zero: straightening an
## already curved street is a real edit, and comparing against zero instead of the starting bulge
## would silently refuse it.
const BULGE_EPSILON := 0.001
const MANUAL_PREFIX := "m"

## DESIGN.md §6.2: local streets 25 m, collectors 60 m. Bike/walk/alley are tighter lanes; the
## existing class is never re-curved (it is the road lane's geometry, adopted as-is).
const CLASS_MIN_RADIUS_M := {
	&"collector": 60.0,
	&"local": 25.0,
	&"alley": 15.0,
	&"bike": 10.0,
	&"walk": 8.0,
	&"existing": 0.0,
}
const CLASSES: Array[String] = ["collector", "local", "alley", "bike", "walk"]
const PROFILES: Array[String] = ["avenue", "street", "alley"]

enum Mode { NONE, NODE, CURVE, EDGE, DRAW }

var _mode: int = Mode.NONE
var _pending := false
var _moved := false
var _press_point := Vector2.ZERO
var _action_key: StringName = &""
var _action_origin := Vector2.ZERO
## The edge's bulge when the gesture started, so a release can tell "unchanged" from "straightened".
var _action_origin_bulge := 0.0
var _live_pos := Vector2.ZERO
var _live_bulge := 0.0
var _live_clamped := false
var _live_angle := 180.0
var _hover: Dictionary = {}
var _selection: Dictionary = {}
var _draw_start: Dictionary = {}
var _draw_record: Dictionary = {}
var _draw_class: StringName = &"local"
var _draw_profile: StringName = &"street"
var _last_refusal := ""
## CP5.2: Shift on the last pointer event suspends the magnetism.
var _shift := false
## A clicked node follows the pointer until the next click.
var _carry := false
var _anchors: Array = []
var _lines: Array = []
## The streets at the held node as they were: `{points, half_width, far}`.
var _held: Array[Dictionary] = []


func get_module_id() -> StringName:
	return MODULE_ID


func get_step() -> StringName:
	return STEP


func deactivate() -> void:
	cancel()
	super.deactivate()


func get_last_refusal() -> String:
	return _last_refusal


func get_selection() -> Dictionary:
	return _selection.duplicate(true)


func is_gesture_open() -> bool:
	return _pending or not _draw_start.is_empty()


# --- pointer --------------------------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if ctx == null:
		return false
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.button_index != MOUSE_BUTTON_LEFT:
			return false
		if not bool(ground_hit.get("hit", false)):
			return false
		var point := plan_point(ground_hit)
		if button.pressed:
			_shift = button.shift_pressed
			return press_at(point)
		_shift = button.shift_pressed
		return release_at(point)
	if event is InputEventMouseMotion:
		if not bool(ground_hit.get("hit", false)):
			return false
		_shift = (event as InputEventMouseMotion).shift_pressed
		return move_to(plan_point(ground_hit))
	return false


## World-space ground hit to plan space `(x, z)`.
static func plan_point(ground_hit: Dictionary) -> Vector2:
	var position: Variant = ground_hit.get("position", Vector3.ZERO)
	if not (position is Vector3):
		return Vector2.ZERO
	var world: Vector3 = position
	return Vector2(world.x, world.z)


func press_at(point: Vector2) -> bool:
	if _carry:
		return _put_down(point)
	var hit := pick_at(point)
	_press_point = point
	_moved = false
	_live_clamped = false
	_live_angle = 180.0
	_action_origin_bulge = 0.0
	_draw_start = {}
	_draw_record = {}
	_last_refusal = ""
	_pending = true
	var kind := StringName(str(hit.get("kind", &"")))
	if kind == &"node":
		_mode = Mode.NODE
		_action_key = StringName(str(hit.get("key", &"")))
		if _is_entry(_action_key):
			_mode = Mode.NONE
			_pending = false
			return _refuse(ENTRY_TEXT)
		_take(_action_key)
		return true
	if kind == &"handle":
		_mode = Mode.CURVE
		_action_key = StringName(str(hit.get("key", &"")))
		var edge := _edge_by_key(graph(), _action_key)
		_action_origin_bulge = float(edge.get("bulge", 0.0))
		return true
	if kind == &"edge":
		_mode = Mode.EDGE
		_action_key = StringName(str(hit.get("key", &"")))
		return true
	var anchor := _anchor_at(point)
	if anchor.is_empty() or StringName(str(anchor.get("kind", &""))) != &"node" \
			and StringName(str(anchor.get("kind", &""))) != &"edge":
		_mode = Mode.NONE
		_pending = false
		return false
	_mode = Mode.DRAW
	_draw_start = anchor
	return true


func move_to(point: Vector2) -> bool:
	if not _pending or _mode == Mode.NONE:
		_hover = pick_at(point)
		return false
	if _mode == Mode.NODE:
		if _node_by_key(graph(), _action_key).is_empty():
			cancel()
			return true
		if point.distance_to(_press_point) > DRAG_START_M:
			_moved = true
		if not _moved:
			return true
		_live_pos = _node_target(point)
		_live_angle = AngleGuard.incident_angle(_live_pos, _neighbour_points(_action_key))
		_hover = {"kind": &"node", "key": _action_key, "handle": &"node"}
		ctx.preview_edit({"kind": &"move_node", "key": _action_key, "pos": _live_pos})
		return true
	if point.distance_to(_press_point) > DRAG_START_M:
		_moved = true
		# CP5.2: a live drag aims through the plan's own lines (1.5 m magnetism, Shift
		# suspends). The angle guard below still owns the 45 degree envelope.
		point = snapped_drag_point(point, _shift)["point"] as Vector2
	match _mode:
		Mode.CURVE:
			if not _moved:
				return true
			_live_bulge = _bulge_for(point, _action_key)
			_hover = {"kind": &"edge", "key": _action_key, "handle": &"mid"}
			ctx.preview_edit({"kind": &"set_edge_curve", "key": _action_key, "bulge": _live_bulge})
			return true
		Mode.EDGE:
			if not _moved:
				return true
			_draw_start = _edge_anchor(_action_key, point)
			_mode = Mode.DRAW
			return _update_draw(point)
		Mode.DRAW:
			if not _moved:
				return true
			return _update_draw(point)
	return false


func release_at(point: Vector2) -> bool:
	if not _pending or _carry:
		return false
	if _mode == Mode.NODE and not _moved:
		_selection = pick_at(point)
		_carry = true
		return true
	_pending = false
	var mode := _mode
	_mode = Mode.NONE
	if not _moved:
		var hit := pick_at(point)
		var hit_kind := StringName(str(hit.get("kind", &"")))
		_selection = hit if hit_kind != &"" else {}
		_draw_start = {}
		return true
	if mode != Mode.NODE:
		point = snapped_drag_point(point, _shift)["point"] as Vector2
	var ok := false
	match mode:
		Mode.NODE:
			var pos := _node_target(point)
			if pos.distance_to(_action_origin) > 0.01:
				ok = _apply(
					{"kind": &"move_node", "key": _action_key, "pos": pos}, "Move street node"
				)
		Mode.CURVE:
			var bulge := _bulge_for(point, _action_key)
			if absf(bulge - _action_origin_bulge) > BULGE_EPSILON:
				ok = _apply(
					{"kind": &"set_edge_curve", "key": _action_key, "bulge": bulge}, "Curve street"
				)
		Mode.DRAW:
			var record := _build_draw_record(point)
			if not record.is_empty():
				ok = _apply(record, "Draw street")
			_draw_start = {}
	_draw_record = {}
	_live_clamped = false
	_live_angle = 180.0
	_let_go()
	# A gesture that committed nothing must close the session's live preview, or the plan is
	# left with an open gesture that blocks undo and swallows the next edit's history entry.
	if not ok and (mode == Mode.NODE or mode == Mode.CURVE or mode == Mode.DRAW):
		_cancel_preview()
	return ok


func cancel() -> void:
	_let_go()
	_pending = false
	_moved = false
	_mode = Mode.NONE
	_draw_start = {}
	_draw_record = {}
	_live_clamped = false
	_live_angle = 180.0
	_action_origin_bulge = 0.0
	_cancel_preview()


# --- a node in hand (BM11.6) ----------------------------------------------------------------


const ENTRY_TEXT := "This end belongs to an access point. Move it in Access."
const LIMIT_TEXT := "It stops here: streets need 45° between them."


func _is_entry(key: StringName) -> bool:
	return StringName(str(_node_by_key(graph(), key).get("kind", &""))) == &"entry"


## Remember the streets that follow the node and the angles they may run at.
func _take(key: StringName) -> void:
	_let_go()
	var built := _as_graph()
	_action_origin = built.node_pos(key)
	_live_pos = _action_origin
	for edge_key in built.incident(key):
		var edge: Dictionary = built.edges[edge_key]
		var far := StringName(str(edge.get("b", &""))) if StringName(str(edge.get("a", &""))) == key else StringName(str(edge.get("a", &"")))
		_held.append({"points": edge.get("points", PackedVector2Array()), "half_width": float(edge.get("half_width", 6.0)), "far": built.node_pos(far)})
		if bool(edge.get("is_curve", false)):
			continue
		var roads: Array = []
		for other in built.incident(far):
			var way := built.outward_direction(other, far)
			if other != edge_key and not way.is_zero_approx():
				roads.append(way)
		_anchors.append({"pos": built.node_pos(far), "roads": roads})


func _let_go() -> void:
	_carry = false
	_anchors = []
	_lines = []
	_held = []


## The second click of click, move, click.
func _put_down(point: Vector2) -> bool:
	_carry = false
	if point.distance_to(_press_point) > DRAG_START_M:
		_moved = true
	if not _moved:
		cancel()
		return true
	release_at(point)
	return true


## Where the held node goes for a pointer at `point`: a clean angle, else the plan's own
## lines, and never inside the 45 degree envelope.
func _node_target(point: Vector2) -> Vector2:
	var clean := RoadAngles.snap(point, _anchors, 0.0 if _shift else RoadAngles.STEPS[RoadAngles.chosen])
	_lines = clean["lines"]
	point = clean["point"] if not _lines.is_empty() else snapped_drag_point(point, _shift)["point"]
	var projected := AngleGuard.project(_action_origin, _neighbour_points(_action_key), point)
	_live_clamped = bool(projected["clamped"])
	if _live_clamped:
		_lines = []
	return projected["pos"]


## The nodes that can move, the one under the pointer and the one in hand; while it moves,
## its streets where they would run and where they leave.
func get_shape_view() -> Dictionary:
	var holding := _pending and _mode == Mode.NODE
	var moving := holding and _moved
	var handles: Array = []
	var over := StringName(str(_hover.get("key", &""))) if StringName(str(_hover.get("kind", &""))) == &"node" else &""
	var hint := ""
	var pointer := Vector2.INF
	for raw in _rows(graph().get("nodes", [])):
		var node: Dictionary = raw
		var key := StringName(str(node.get("key", &"")))
		var held := holding and key == _action_key
		var at: Vector2 = _live_pos if held else node.get("pos", Vector2.ZERO)
		var fixed := StringName(str(node.get("kind", &""))) == &"entry"
		handles.append({
			"kind": &"fixed" if fixed else &"corner", "point": at,
			"hot": held or key == over and not holding,
			"selected": StringName(str(_selection.get("key", &""))) == key,
		})
		if fixed and key == over and not holding:
			hint = ENTRY_TEXT
			pointer = at
	if handles.is_empty():
		return {}
	var streets: Array = []
	if moving:
		for row in _held:
			streets.append({"points": row["points"], "half_width": row["half_width"], "leaving": true})
		for row in _held:
			streets.append({"points": _follow(row), "half_width": row["half_width"]})
		if _live_clamped:
			# The node waits at the last place it may take, and that is where it is let go.
			hint = LIMIT_TEXT
			pointer = _live_pos
	return {
		"handles": handles, "streets": streets, "guides": _lines if moving else [],
		"hint": hint, "pointer": pointer, "valid": hint != ENTRY_TEXT,
	}


## A street turned and stretched about its far end, as the pipeline rebuilds it.
func _follow(row: Dictionary) -> PackedVector2Array:
	var far: Vector2 = row["far"]
	var was := _action_origin - far
	var now := _live_pos - far
	var out := PackedVector2Array()
	for point: Vector2 in row["points"]:
		out.append(far + (point - far).rotated(was.angle_to(now)) * now.length() / maxf(was.length(), 0.001))
	return out


func step_back() -> bool:
	if not _carry:
		return false
	cancel()
	return true


# --- picking --------------------------------------------------------------------------------


## `{kind, key, handle, distance}` for the item under `point`, in the DESIGN order:
## nodes, then edge mid handles, then edges.
func pick_at(point: Vector2) -> Dictionary:
	var data := graph()
	var nodes := _node_map(data)
	var best_node: StringName = &""
	var best_node_distance := maxf(NODE_PICK_M, pick_radius(point, ShapeHandles.CORNER_PX + 4.0, NODE_PICK_M))
	for key in nodes.keys():
		var node: Dictionary = nodes[key]
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if not (pos is Vector2):
			continue
		var distance := point.distance_to(pos)
		if distance <= best_node_distance:
			best_node_distance = distance
			best_node = key
	if best_node != &"":
		return {"kind": &"node", "key": best_node, "handle": &"node", "distance": best_node_distance}
	var best_handle: StringName = &""
	var best_handle_distance := HANDLE_PICK_M
	var best_edge: StringName = &""
	var best_edge_distance := EDGE_PICK_M
	var best_edge_point := Vector2.ZERO
	for raw in _rows(data.get("edges", [])):
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var key := StringName(str(edge.get("key", &"")))
		var mid := _edge_midpoint(points)
		var handle_distance := point.distance_to(mid)
		if handle_distance <= best_handle_distance:
			best_handle_distance = handle_distance
			best_handle = key
		var probe := StreetGraph.project_on_polyline(point, points)
		var distance := float(probe.get("distance", INF))
		if distance <= best_edge_distance:
			best_edge_distance = distance
			best_edge = key
			var closest: Variant = probe.get("point", point)
			best_edge_point = closest if closest is Vector2 else point
	if best_handle != &"":
		return {"kind": &"handle", "key": best_handle, "handle": &"mid", "distance": best_handle_distance}
	if best_edge != &"":
		return {
			"kind": &"edge", "key": best_edge, "handle": &"body",
			"distance": best_edge_distance, "point": best_edge_point,
		}
	return {"kind": &"", "key": &"", "handle": &"", "distance": INF}


func get_hover() -> Dictionary:
	var key := StringName(str(_hover.get("key", &"")))
	var kind := StringName(str(_hover.get("kind", &"")))
	var angle := 180.0
	if key != &"" and kind == &"node":
		angle = _as_graph().junction_angle(key)
	if _pending and _mode == Mode.NODE:
		angle = _live_angle
	var guides: Array = []
	if _live_clamped:
		guides.append({
			"kind": &"angle_warning",
			"limit_deg": MIN_JOIN_DEG,
			"angle_deg": _live_angle,
		})
	return {
		"key": key,
		"kind": kind,
		"handle": StringName(str(_hover.get("handle", &""))),
		"cursor_hint": _cursor_hint(),
		"guides": guides,
		"angle_deg": angle,
		"amber": _live_clamped,
		# CP5.2: what the overlay's refusal nudge reads; no session seam is needed.
		"refused": _last_refusal != "",
		"reason": _last_refusal,
		"suspend": _shift,
		"selection": _selection.duplicate(true),
	}


# --- options --------------------------------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	var out: Array[ToolOption] = []
	out.append(_option(&"street_class", "Street type", String(_draw_class), CLASSES))
	out.append(_option(&"street_profile", "Profile", String(_draw_profile), PROFILES))
	return out


func get_option_value(id: StringName) -> Variant:
	match id:
		&"street_class":
			return String(_draw_class)
		&"street_profile":
			return String(_draw_profile)
	return null


## The session's `context_action` route: the same `request_context_action()` the
## module's own HUD card uses, so delete/reset/pin/profile have one implementation.
func handle_context_action(action: StringName, key: StringName) -> bool:
	return request_context_action(action, key)


func set_option(id: StringName, value: Variant) -> void:
	match id:
		&"street_class":
			_draw_class = StringName(str(value))
		&"street_profile":
			_draw_profile = StringName(str(value))
		_:
			if _selection.get("kind", &"") == &"edge":
				apply_profile(
					StringName(str(_selection.get("key", &""))),
					StringName(str(value)),
					&""
				)
			return
	if _selection.get("kind", &"") == &"edge":
		apply_profile(
			StringName(str(_selection.get("key", &""))),
			_draw_class if id == &"street_class" else &"",
			_draw_profile if id == &"street_profile" else &""
		)


# --- context actions ------------------------------------------------------------------------


func get_context_actions(key: StringName) -> Array[Dictionary]:
	var data := graph()
	if not _edge_by_key(data, key).is_empty():
		return [
			{"id": &"change_profile", "label": "Change street type"},
			{"id": &"delete", "label": "Delete street"},
			{"id": &"reset", "label": "Reset to automatic"},
		]
	if not _node_by_key(data, key).is_empty():
		return [
			{"id": &"pin", "label": "Pin node"},
			{"id": &"unpin", "label": "Unpin node"},
			{"id": &"reset", "label": "Reset to automatic"},
		]
	return []


## Route one context action. `delete` refuses with the blocking `streets_disconnected` reason
## from `StreetOverrides` before anything is released.
func request_context_action(action: StringName, key: StringName) -> bool:
	if _carry:
		cancel()
	match action:
		&"delete":
			return apply_delete(key)
		&"reset":
			return apply_reset(key)
		&"pin":
			return apply_pin(key, true)
		&"unpin":
			return apply_pin(key, false)
		&"change_profile":
			return apply_profile(key, _draw_class, _draw_profile)
	return _refuse("Unknown street action '%s'." % action)


## `set_edge_profile`; an empty argument keeps the edge's current value.
func apply_profile(key: StringName, edge_class: StringName, profile_id: StringName) -> bool:
	var data := graph()
	var edge := _edge_by_key(data, key)
	if edge.is_empty():
		return _refuse("No street with key '%s'." % key)
	var next_class := edge_class
	if next_class == &"":
		next_class = StringName(str(edge.get("class", &"local")))
	var next_profile := profile_id
	if next_profile == &"":
		next_profile = StringName(str(edge.get("profile_id", &"street")))
	return _apply(
		{
			"kind": &"set_edge_profile", "key": key,
			"class": next_class, "profile_id": next_profile,
		},
		"Change street type"
	)


## Delete the edge, but never disconnect the rest of the network: the dry run below is the
## same `StreetOverrides.apply()` the pipeline runs, so the reason is the Gate 3/4 one.
func apply_delete(key: StringName) -> bool:
	var data := graph()
	if _edge_by_key(data, key).is_empty():
		return _refuse("No street with key '%s'." % key)
	var probe := StreetOverrides.apply(data, [{"kind": &"delete_edge", "key": key}])
	for raw in _rows(probe.get("issues", [])):
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		if StringName(str(issue.get("severity", &""))) != &"blocking":
			continue
		return _refuse(str(issue.get("reason", "That street cannot be deleted.")))
	return _apply({"kind": &"delete_edge", "key": key}, "Delete street")


## Reset to automatic. The session's override list is append-only, so the reset is recorded as
## a cancelling record (`reset: true`); `StreetOverrides` restores the generated baseline.
func apply_reset(key: StringName) -> bool:
	var record := _last_record_for(key)
	if record.is_empty():
		return _refuse("Nothing to reset on this item.")
	var reset: Dictionary = record.duplicate(true)
	reset["reset"] = true
	return _apply(reset, "Reset street")


func apply_pin(key: StringName, pinned: bool = true) -> bool:
	var node := _node_by_key(graph(), key)
	if node.is_empty():
		return _refuse("No street node with key '%s'." % key)
	var pos: Variant = node.get("pos", Vector2.ZERO)
	if not (pos is Vector2):
		return _refuse("That node has no position.")
	return _apply(
		{"kind": &"move_node", "key": key, "pos": pos, "pinned": pinned},
		"Pin street node" if pinned else "Unpin street node"
	)


# --- drawing --------------------------------------------------------------------------------


## Build the pending `add_edge` record for a drag from `from_point` to `to_point` without
## committing it. Used by tests and by a future hover preview.
func build_draw(from_point: Vector2, to_point: Vector2) -> Dictionary:
	if not press_at(from_point):
		return {}
	move_to(to_point)
	var record := _draw_record
	_pending = false
	_mode = Mode.NONE
	_draw_start = {}
	_draw_record = {}
	_live_clamped = false
	return record


func _update_draw(point: Vector2) -> bool:
	var record := _build_draw_record(point)
	_draw_record = record
	if record.is_empty():
		return true
	ctx.preview_edit(record)
	return true


func _build_draw_record(to_point: Vector2) -> Dictionary:
	if _draw_start.is_empty():
		return {}
	var start_point: Variant = _draw_start.get("point", Vector2.ZERO)
	if not (start_point is Vector2):
		return {}
	var origin: Vector2 = start_point
	var start_dirs: Array = _dirs(_draw_start)
	var offset := to_point - origin
	if offset.length() < MIN_DRAW_M:
		return {}
	var distance := offset.length()
	var heading := offset / distance
	var start_fix := AngleGuard.project_direction(start_dirs, heading)
	var fixed: Variant = start_fix.get("dir", Vector2.ZERO)
	if not (fixed is Vector2) or (fixed as Vector2).is_zero_approx():
		return _empty_draw("The street would double back on itself.")
	heading = fixed
	var to := origin + heading * distance
	var ignore: Array = []
	var start_key := StringName(str(_draw_start.get("key", &"")))
	if StringName(str(_draw_start.get("kind", &""))) == &"edge":
		ignore.append(start_key)
	var end := _anchor_at(to)
	if not end.is_empty():
		var end_key := StringName(str(end.get("key", &"")))
		if end_key != &"":
			ignore.append(end_key)
		if not AngleGuard.direction_ok(_dirs(end), -heading):
			var end_fix := AngleGuard.project_direction(_dirs(end), -heading)
			var end_dir: Variant = end_fix.get("dir", Vector2.ZERO)
			if not (end_dir is Vector2) or (end_dir as Vector2).is_zero_approx():
				return _empty_draw("The street cannot meet that junction at 45 degrees.")
			heading = -(end_dir as Vector2)
			var again := AngleGuard.project_direction(start_dirs, heading)
			var again_dir: Variant = again.get("dir", Vector2.ZERO)
			if not (again_dir is Vector2) or (again_dir as Vector2).is_zero_approx():
				return _empty_draw("The street cannot leave that junction at 45 degrees.")
			heading = again_dir
			to = origin + heading * distance
			end = _anchor_at(to)
	if start_dirs.size() >= 2 and not AngleGuard.direction_ok(start_dirs, heading):
		return _empty_draw("The street would leave that junction under 45 degrees.")
	var crossing := _first_crossing(origin, to, ignore)
	if not crossing.is_empty():
		var cross_dirs: Array = crossing.get("dirs", [])
		if not AngleGuard.direction_ok(cross_dirs, heading):
			return _empty_draw("A crossing under 45 degrees is not allowed.")
	var serial := _next_serial()
	var record := {
		"kind": &"add_edge",
		"key": StringName("%s:edge:%d" % [MANUAL_PREFIX, serial]),
		"a": &"",
		"b": &"",
		"class": _draw_class,
		"profile_id": _draw_profile,
		"is_curve": false,
		"bulge": 0.0,
	}
	var splits: Array = []
	var a_key: StringName = &""
	if StringName(str(_draw_start.get("kind", &""))) == &"node":
		a_key = start_key
	else:
		a_key = StringName("%s:node:%d:a" % [MANUAL_PREFIX, serial])
		record["a_pos"] = origin
		record["a_kind"] = &"junction"
		splits.append({"key": start_key, "point": origin, "node": a_key})
	record["a"] = a_key
	var via_key: StringName = &""
	if not crossing.is_empty():
		via_key = StringName("%s:node:%d:via" % [MANUAL_PREFIX, serial])
		record["via"] = via_key
		record["via_pos"] = crossing.get("point", Vector2.ZERO)
		record["via_kind"] = &"junction"
		splits.append({
			"key": StringName(str(crossing.get("key", &""))),
			"point": crossing.get("point", Vector2.ZERO),
			"node": via_key,
		})
	var b_key: StringName = &""
	var end_kind := StringName(str(end.get("kind", &"open")))
	match end_kind:
		&"node":
			b_key = StringName(str(end.get("key", &"")))
		&"edge":
			b_key = StringName("%s:node:%d:b" % [MANUAL_PREFIX, serial])
			record["b_pos"] = end.get("point", to)
			record["b_kind"] = &"junction"
			splits.append({
				"key": StringName(str(end.get("key", &""))),
				"point": end.get("point", to),
				"node": b_key,
			})
		_:
			b_key = StringName("%s:node:%d:b" % [MANUAL_PREFIX, serial])
			record["b_pos"] = to
			var length := _path_length(origin, to, crossing)
			if length > BULB_TRIGGER_M:
				record["b_kind"] = &"bulb"
				record["bulb"] = true
				record["bulb_radius"] = BULB_RADIUS_M
			else:
				record["b_kind"] = &"end"
	if b_key == &"" or b_key == a_key or b_key == via_key:
		return {}
	record["b"] = b_key
	if not splits.is_empty():
		record["split_edges"] = splits
	return record


func _empty_draw(reason: String) -> Dictionary:
	_last_refusal = reason
	return {}


# --- helpers --------------------------------------------------------------------------------


## Drop any live preview the gesture submitted. Safe after a successful apply too: the session's
## gesture is already closed, so `cancel_gesture()` is a no-op there.
func _cancel_preview() -> void:
	if ctx != null and ctx.has_method("cancel_gesture"):
		ctx.cancel_gesture()


func _apply(record: Dictionary, label: String) -> bool:
	if ctx == null or not ctx.has_method("apply_edit"):
		return _refuse("The planner is not open.")
	var ok := bool(ctx.apply_edit(record, label))
	if not ok and ctx.has_method("get_last_refusal"):
		_last_refusal = str(ctx.get_last_refusal())
	return ok


func _refuse(reason: String) -> bool:
	_last_refusal = reason
	return false


func graph() -> Dictionary:
	if ctx == null or not ctx.has_method("get_preview_result"):
		return {}
	var result: Variant = ctx.get_preview_result()
	if not (result is Dictionary):
		return {}
	var value: Variant = (result as Dictionary).get("street_graph", {})
	if not (value is Dictionary):
		return {}
	# The street from an entrance to the road outside follows the entrance; it has no handles.
	var rows := _rows((value as Dictionary).get("edges", []))
	if not rows.any(_is_entry_link):
		return value
	var own: Dictionary = (value as Dictionary).duplicate()
	own["edges"] = rows.filter(func(edge: Variant) -> bool: return not _is_entry_link(edge))
	own["nodes"] = _rows(own.get("nodes", [])).filter(func(node: Variant) -> bool:
		return not (node is Dictionary and str((node as Dictionary).get("key", "")).begins_with("n:link:")))
	return own


static func _is_entry_link(edge: Variant) -> bool:
	return edge is Dictionary and StringName(str((edge as Dictionary).get("source", &""))) == &"link"


func _as_graph() -> StreetGraph:
	var built := StreetGraph.new()
	var data := graph()
	for raw in _rows(data.get("nodes", [])):
		if not (raw is Dictionary):
			continue
		var node: Dictionary = raw
		built.nodes[StringName(str(node.get("key", &"")))] = node.duplicate(true)
	for raw in _rows(data.get("edges", [])):
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		built.edges[StringName(str(edge.get("key", &"")))] = edge.duplicate(true)
	return built


func _neighbour_points(node_key: StringName) -> Array:
	var built := _as_graph()
	var origin := built.node_pos(node_key)
	var out: Array = []
	for edge_key in built.incident(node_key):
		var direction := built.outward_direction(edge_key, node_key)
		if direction.is_zero_approx():
			continue
		# The local tangent direction at the real edge length: the angle is measured where the
		# edge leaves the node, and the distance is the edge's own, so a 10 m drag toward a
		# 40 m neighbour is legal instead of being rejected as a zero-length edge.
		var length := built.edge_length(edge_key)
		out.append(origin + direction * maxf(length, 0.5))
	return out


func _departures(node_key: StringName) -> Array:
	var built := _as_graph()
	var out: Array = []
	for edge_key in built.incident(node_key):
		var direction := built.outward_direction(edge_key, node_key)
		if not direction.is_zero_approx():
			out.append(direction)
	return out


## Anchor for a drawing start or end: `{kind, key, point, dirs}`. A node wins over an edge;
## nothing within `ANCHOR_M` is open ground.
func _anchor_at(point: Vector2) -> Dictionary:
	var hit := pick_at(point)
	var kind := StringName(str(hit.get("kind", &"")))
	if kind == &"node":
		var node_key := StringName(str(hit.get("key", &"")))
		return {
			"kind": &"node", "key": node_key,
			"point": _node_position(_node_map(graph()), node_key),
			"dirs": _departures(node_key),
		}
	if kind == &"handle" or kind == &"edge":
		var edge_key := StringName(str(hit.get("key", &"")))
		var data := graph()
		var edge := _edge_by_key(data, edge_key)
		if edge.is_empty():
			return {}
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		var probe := StreetGraph.project_on_polyline(point, points)
		var closest: Variant = probe.get("point", point)
		var anchor_point: Vector2 = closest if closest is Vector2 else point
		if anchor_point.distance_to(point) > ANCHOR_M:
			return {}
		return _edge_anchor(edge_key, anchor_point)
	if point.distance_to(_nearest_node_point(point)) > ANCHOR_M:
		return {}
	var node_key := _nearest_node(point)
	if node_key == &"":
		return {}
	return {
		"kind": &"node", "key": node_key,
		"point": _node_position(_node_map(graph()), node_key),
		"dirs": _departures(node_key),
	}


func _edge_anchor(edge_key: StringName, point: Vector2) -> Dictionary:
	var edge := _edge_by_key(graph(), edge_key)
	if edge.is_empty():
		return {}
	var points: PackedVector2Array = edge.get("points", PackedVector2Array())
	if points.size() < 2:
		return {}
	var probe := StreetGraph.project_on_polyline(point, points)
	var index := int(probe.get("index", 0))
	var a := points[index]
	var b := points[mini(index + 1, points.size() - 1)]
	var tangent := (b - a).normalized()
	if tangent.is_zero_approx():
		tangent = Vector2.RIGHT
	var closest: Variant = probe.get("point", point)
	return {
		"kind": &"edge",
		"key": edge_key,
		"point": closest if closest is Vector2 else point,
		"dirs": [tangent, -tangent],
	}


## `dirs` of an anchor as unit departure vectors; open ground has none.
static func _dirs(anchor: Dictionary) -> Array:
	var raw: Variant = anchor.get("dirs", [])
	return raw if raw is Array else []


func _bulge_for(point: Vector2, edge_key: StringName) -> float:
	var data := graph()
	var edge := _edge_by_key(data, edge_key)
	if edge.is_empty():
		return 0.0
	var nodes := _node_map(data)
	var a := _node_position(nodes, StringName(str(edge.get("a", &""))))
	var b := _node_position(nodes, StringName(str(edge.get("b", &""))))
	var chord := a.distance_to(b)
	if chord < RoadDraftMath.MIN_CHORD_M:
		return 0.0
	var tangent := (b - a) / chord
	var normal := Vector2(-tangent.y, tangent.x)
	var sagitta := (point - (a + b) * 0.5).dot(normal)
	var requested := RoadDraftMath.bulge_for_sagitta(sagitta, chord)
	var limit := AngleGuard.max_bulge_for_radius(
		chord, _class_radius(StringName(str(edge.get("class", &"local"))))
	)
	var bulge := clampf(requested, -limit, limit)
	if not AngleGuard.meets_class_radius(
		chord, bulge, _class_radius(StringName(str(edge.get("class", &"local"))))
	):
		bulge = clampf(bulge, -limit, limit)
	return bulge


func _class_radius(edge_class: StringName) -> float:
	var radius: Variant = CLASS_MIN_RADIUS_M.get(edge_class, 25.0)
	return float(radius)


func _first_crossing(a: Vector2, b: Vector2, ignore: Array) -> Dictionary:
	var data := graph()
	for raw in _rows(data.get("edges", [])):
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if ignore.has(key):
			continue
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		for i in range(0, points.size() - 1):
			var hit = Geometry2D.segment_intersects_segment(a, b, points[i], points[i + 1])
			if hit == null:
				continue
			var point: Vector2 = hit
			if point.distance_to(a) < 1.0 or point.distance_to(b) < 1.0:
				continue
			var tangent := (points[i + 1] - points[i]).normalized()
			if tangent.is_zero_approx():
				tangent = Vector2.RIGHT
			return {"key": key, "point": point, "dirs": [tangent, -tangent]}
	return {}


static func _path_length(origin: Vector2, to: Vector2, crossing: Dictionary) -> float:
	if crossing.is_empty():
		return origin.distance_to(to)
	var point: Variant = crossing.get("point", origin)
	if not (point is Vector2):
		return origin.distance_to(to)
	return origin.distance_to(point) + (point as Vector2).distance_to(to)


func _next_serial() -> int:
	var best := 0
	var snapshot := _plan_snapshot()
	for raw in _rows(snapshot.get("overrides", [])):
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		var parts := String(str(record.get("key", &""))).split(":")
		if parts.size() < 3 or parts[0] != MANUAL_PREFIX:
			continue
		if not parts[2].is_valid_int():
			continue
		best = maxi(best, int(parts[2]))
	var data := graph()
	var nodes := _node_map(data)
	var edges := _edge_map(data)
	while nodes.has(StringName("%s:node:%d:a" % [MANUAL_PREFIX, best + 1])) \
			or edges.has(StringName("%s:edge:%d" % [MANUAL_PREFIX, best + 1])):
		best += 1
	return best + 1


func _last_record_for(key: StringName) -> Dictionary:
	var snapshot := _plan_snapshot()
	var found: Dictionary = {}
	for raw in _rows(snapshot.get("overrides", [])):
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if StringName(str(record.get("key", &""))) == key:
			found = record
	return found


func _plan_snapshot() -> Dictionary:
	if ctx == null or not ctx.has_method("get_plan_snapshot"):
		return {}
	var value: Variant = ctx.get_plan_snapshot()
	return value if value is Dictionary else {}


func _cursor_hint() -> String:
	match _mode:
		Mode.NODE:
			return "Drag to move the junction"
		Mode.CURVE:
			return "Drag to curve the street"
		Mode.DRAW:
			return "Release to draw the street"
		Mode.EDGE:
			return "Drag to draw from this street"
	return ""


func _nearest_node(point: Vector2) -> StringName:
	var nodes := _node_map(graph())
	var best: StringName = &""
	var best_distance := ANCHOR_M
	for key in nodes.keys():
		var pos: Variant = (nodes[key] as Dictionary).get("pos", Vector2.ZERO)
		if not (pos is Vector2):
			continue
		var distance := point.distance_to(pos)
		if distance <= best_distance:
			best_distance = distance
			best = key
	return best


func _nearest_node_point(point: Vector2) -> Vector2:
	var key := _nearest_node(point)
	if key == &"":
		return Vector2.INF
	return _node_position(_node_map(graph()), key)


static func _rows(value: Variant) -> Array:
	return value if value is Array else []


static func _node_map(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in _rows(data.get("nodes", [])):
		if not (raw is Dictionary):
			continue
		var node: Dictionary = raw
		out[StringName(str(node.get("key", &"")))] = node
	return out


static func _edge_map(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in _rows(data.get("edges", [])):
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		out[StringName(str(edge.get("key", &"")))] = edge
	return out


static func _node_by_key(data: Dictionary, key: StringName) -> Dictionary:
	var node: Variant = _node_map(data).get(key, {})
	return node if node is Dictionary else {}


static func _edge_by_key(data: Dictionary, key: StringName) -> Dictionary:
	var edge: Variant = _edge_map(data).get(key, {})
	return edge if edge is Dictionary else {}


static func _node_position(nodes: Dictionary, key: StringName) -> Vector2:
	if not nodes.has(key):
		return Vector2.ZERO
	var node: Dictionary = nodes[key]
	var pos: Variant = node.get("pos", Vector2.ZERO)
	return pos if pos is Vector2 else Vector2.ZERO


static func _edge_midpoint(points: PackedVector2Array) -> Vector2:
	var length := RoadDraftMath.polyline_length(points)
	var probe := StreetGraph.point_at_arc(points, length * 0.5)
	var point: Variant = probe.get("point", points[0])
	return point if point is Vector2 else points[0]


static func _option(id: StringName, label: String, value: String, options: Array[String]) -> ToolOption:
	var option := ToolOption.new()
	option.id = id
	option.label = label
	option.kind = ToolOption.Kind.SELECT
	option.value = value
	option.options = PackedStringArray(options)
	return option
