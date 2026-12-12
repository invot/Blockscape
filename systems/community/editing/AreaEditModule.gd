class_name AreaEditModule
extends PlanEditModule
## CP3.1 - draw and sculpt the community area (DESIGN.md §3 Area row, §5.1-§5.3, §6.6).
##
## The Area step module. It never mutates the plan: a live drag goes through
## `ctx.preview_edit(record)` every frame and the release calls `ctx.apply_edit(record, label)`,
## so one gesture is exactly one history entry (PlanHistory keeps the snapshot the gesture
## started from).
##
## Gestures:
##   * draw: the shared `PolygonDrawController` click-to-add loop; closing emits one
##     `set_edges` record (a bow-tie is refused with a reason).
##   * vertex drag: moves the vertex and the previous edge's end together.
##   * arc handle: decomposed into `curve_t` (along the chord) and `bulge_h` (perpendicular)
##     with `ArcEdgeMath.clamp_bulge` every frame. The handle stops at the limit and the hint
##     carries the reason. Below 0.25 m the edge snaps straight with a detent: it holds at 0
##     until the cursor leaves 0.5 m.
##   * press on an edge (or a click on its arc handle without dragging) inserts a vertex.
##     `ArcEdgeMath.insert_vertex()` returns two or three edges - a bi-arc split off its apex
##     also adds the apex vertex - so entries and the selection are remapped by WORLD
##     POSITION, never by edge index.
##   * Del deletes the selected vertex and heals its neighbours; refused when the result is
##     not simple or leaves the district bounds.
##   * drag the centre handle to move the whole shape, keeping it valid.
##
## HUD v2 (HV1.2, PROPOSAL §8.4): the step option `area_shape` picks the outline tool for
## an empty area: `polygon` (the click loop above), `rectangle` (drag corner to corner,
## Ctrl for a square) or `circle` (drag centre to radius: four vertices at 0/90/180/270
## degrees, every edge a quarter arc with `curve_t` 0.5 and `bulge_h` r(1 - cos 45°)
## outward). Both drags snap and clamp like the polygon, preview live, and close with one
## `set_edges` record. Esc or a right-click mid-drag leaves nothing.
##
## Records: one `set_edges` per completed gesture. When an edge edit re-indexes the boundary
## and entries exist, the additive `entries` key rides on that same record, so the session
## applies the new edges and the re-anchored entries as one mutation and one undo
## (integrator-approved wave-3 extension; a record without the key keeps its old meaning).

const MODULE_ID := &"area_edit"
const STEP := &"area"

const VERTEX_PICK_M := PolygonDrawController.VERTEX_RADIUS_M
const HANDLE_PICK_M := PolygonDrawController.HANDLE_RADIUS_M
const EDGE_PICK_M := PolygonDrawController.EDGE_RADIUS_M
const CENTRE_PICK_M := PolygonDrawController.CENTRE_RADIUS_M
## A press on a handle that moves less than this is a click: insert, not bend.
const DRAG_START_M := 0.4

const LABEL_DRAW := "Draw area"
const LABEL_VERTEX := "Move vertex"
const LABEL_ARC := "Bend edge"
const LABEL_INSERT := "Insert vertex"
const LABEL_DELETE := "Delete vertex"
const LABEL_MOVE := "Move area"
const LABEL_RECTANGLE := "Draw rectangle"
const LABEL_CIRCLE := "Draw circle"

const OPTION_SHAPE := &"area_shape"
const SHAPE_POLYGON := &"polygon"
const SHAPE_RECTANGLE := &"rectangle"
const SHAPE_CIRCLE := &"circle"
const SHAPES: Array[StringName] = [SHAPE_POLYGON, SHAPE_RECTANGLE, SHAPE_CIRCLE]
const SHAPE_LABELS := ["Polygon", "Rectangle", "Circle"]
## A rectangle side or a circle radius under this is a stray click, ignored.
const MIN_SHAPE_M := 3.0

var controller := PolygonDrawController.new()

var _drag: Dictionary = {}
var _selected: Dictionary = {}
var _hover: Dictionary = {}
var _world: Dictionary = {}
var _last_reason: String = ""
var _shape: StringName = SHAPE_POLYGON


func get_module_id() -> StringName:
	return MODULE_ID


func get_step() -> StringName:
	return STEP


func activate(context: Object) -> void:
	super.activate(context)
	controller.reset()
	_drag = {}
	_selected = {}
	_last_reason = ""
	_hover = _idle_hover()
	_refresh_world()


func deactivate() -> void:
	_abort_drag()
	controller.reset()
	_selected = {}
	_drag = {}
	_world = {}
	_hover = _idle_hover()
	super.deactivate()


func is_gesture_open() -> bool:
	return controller.is_drawing() or not _drag.is_empty()


func get_shape() -> StringName:
	return _shape


func get_last_refusal() -> String:
	return _last_reason


func get_selection() -> Dictionary:
	return _selected.duplicate(true)


func cancel() -> void:
	_abort_drag()
	controller.reset()
	_selected = {}
	_last_reason = ""
	_hover = _idle_hover()


# --- pointer ----------------------------------------------------------------


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if ctx == null:
		return false
	var point := plan_point(ground_hit)
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	if not _drag.is_empty():
		return _drag_pointer(event, point)
	if controller.is_drawing():
		return _draw_pointer(event, point)
	return _edit_pointer(event, point)


## World-space ground hit to plan space `(x, z)`.
static func plan_point(ground_hit: Dictionary) -> Vector2:
	var position: Variant = ground_hit.get("position", Vector3.ZERO)
	if not (position is Vector3):
		return Vector2.ZERO
	var world: Vector3 = position
	return Vector2(world.x, world.z)


func _draw_pointer(event: InputEvent, point: Vector2) -> bool:
	var result := controller.handle_pointer(event, point, _draw_context())
	var action := StringName(str(result.get("action", &"")))
	match action:
		&"close":
			return _close_drawing(result.get("points", PackedVector2Array()))
		&"refuse":
			_last_reason = str(result.get("reason", ""))
			return true
		&"add":
			_last_reason = ""
			return true
		&"backspace":
			return true
	return bool(result.get("consumed", false))


func _edit_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		_update_edit_hover(point)
		return false
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return false
	if controller.recently_closed():
		return true
	var edges := _edges()
	if edges.size() < 3:
		if _shape != SHAPE_POLYGON:
			return _start_shape(point)
		# Nothing authored yet: the first click starts the drawing loop.
		return _draw_pointer(event, point)

	var vertex := PolygonDrawController.nearest_vertex(edges, point, VERTEX_PICK_M)
	if not vertex.is_empty():
		_selected = {"kind": &"vertex", "index": int(vertex["index"]), "point": vertex["point"]}
		_drag = {
			"kind": &"vertex",
			"index": int(vertex["index"]),
			"start_edges": PolygonDrawController.copy_edges(edges),
			"label": LABEL_VERTEX,
			"moved": false,
		}
		return true

	var handle := PolygonDrawController.nearest_handle(edges, point, HANDLE_PICK_M)
	if not handle.is_empty():
		# The handle sits on the apex; for a straight edge that is the chord midpoint, where
		# DESIGN also wants the "+" insert ghost. A press that moves bends, a click inserts.
		var index := int(handle["index"])
		_drag = {
			"kind": &"arc_or_insert",
			"index": index,
			"start_edges": PolygonDrawController.copy_edges(edges),
			"detent_h": float((edges[index] as Dictionary).get("bulge_h", 0.0)),
			"label": LABEL_ARC,
			"handle_t": float(handle.get("t", 0.5)),
			"press": point,
			"moved": false,
		}
		return true

	var centre := PolygonDrawController.nearest_centre(edges, point, CENTRE_PICK_M)
	if not centre.is_empty():
		_drag = {
			"kind": &"move",
			"start_edges": PolygonDrawController.copy_edges(edges),
			"start_point": point,
			"label": LABEL_MOVE,
			"moved": false,
		}
		return true

	var edge_hit := PolygonDrawController.nearest_edge(edges, point, EDGE_PICK_M)
	if not edge_hit.is_empty():
		return _insert_vertex(int(edge_hit["index"]), float(edge_hit["t"]))

	_last_reason = "Click a vertex, a curve handle or an edge to edit the area."
	return false


func _drag_pointer(event: InputEvent, point: Vector2) -> bool:
	if StringName(str(_drag.get("kind", &""))) == &"shape":
		return _shape_pointer(event, point)
	if event is InputEventMouseMotion:
		if StringName(str(_drag.get("kind", &""))) == &"arc_or_insert":
			var press: Vector2 = _drag.get("press", point)
			if not bool(_drag.get("moved", false)):
				if press.distance_to(point) < DRAG_START_M:
					return true
				_drag["moved"] = true
		var candidate := _drag_candidate(point)
		if candidate.is_empty():
			return true
		_last_reason = str(candidate.get("reason", ""))
		ctx.preview_edit({"kind": &"set_edges", "edges": PolygonDrawController.rows(candidate["edges"])})
		_update_drag_hover(point, candidate)
		return true
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return false
	var drag := _drag
	var kind := StringName(str(drag.get("kind", &"")))
	if kind == &"arc_or_insert" and not bool(drag.get("moved", false)):
		_drag = {}
		return _insert_vertex(int(drag.get("index", -1)), float(drag.get("handle_t", 0.5)))
	# The candidate is computed from the live gesture state, so `_drag` is cleared after it.
	var candidate := _drag_candidate(point)
	_drag = {}
	if candidate.is_empty():
		_abort_drag()
		return true
	return _commit_edges(candidate["edges"], str(drag.get("label", LABEL_VERTEX)))


func _drag_candidate(point: Vector2) -> Dictionary:
	var drag := _drag
	var edges: Array = drag.get("start_edges", [])
	var kind := StringName(str(drag.get("kind", &"")))
	match kind:
		&"vertex":
			var snapped := _snap_point(point)
			var index := int(drag.get("index", -1))
			if index < 0 or index >= edges.size():
				return {}
			return {
				"edges": PolygonDrawController.move_vertex(edges, index, snapped),
				"reason": "",
			}
		&"arc_or_insert":
			var result := PolygonDrawController.drag_arc(
				edges, int(drag.get("index", -1)), _snap_point(point), _arc_context(),
				float(drag.get("detent_h", 0.0))
			)
			if result.is_empty():
				return {}
			drag["detent_h"] = float(result.get("h", 0.0))
			_drag = drag
			if bool(result.get("limited", false)):
				result["reason"] = str(result.get("reason", ""))
			return result
		&"move":
			var origin: Vector2 = drag.get("start_point", point)
			var delta := _snap_delta(point - origin)
			return {"edges": PolygonDrawController.translate(edges, delta), "reason": ""}
	return {}


func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	var is_backspace := key.keycode == KEY_BACKSPACE or key.physical_keycode == KEY_BACKSPACE
	var is_delete := key.keycode == KEY_DELETE or key.physical_keycode == KEY_DELETE
	if is_backspace:
		if controller.is_drawing():
			return controller.remove_last()
		return false
	if is_delete:
		return _delete_selected()
	return false


# --- outline shapes (HV1.2) -------------------------------------------------


func _start_shape(point: Vector2) -> bool:
	var snapped := _snap_point(point)
	_drag = {"kind": &"shape", "anchor": snapped, "label": _shape_label(), "moved": false}
	_last_reason = ""
	return true


func _shape_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		var edges := shape_edges(_shape, _drag["anchor"], _snap_point(point), motion.ctrl_pressed)
		if edges.is_empty():
			return true
		_drag["moved"] = true
		_drag["ctrl"] = motion.ctrl_pressed
		ctx.preview_edit({"kind": &"set_edges", "edges": PolygonDrawController.rows(edges)})
		_update_drag_hover(point, {"reason": ""})
		return true
	if not (event is InputEventMouseButton):
		return false
	var button: InputEventMouseButton = event
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		_abort_drag()
		return true
	if button.button_index != MOUSE_BUTTON_LEFT or button.pressed:
		return true
	var anchor: Vector2 = _drag["anchor"]
	var label := str(_drag.get("label", LABEL_RECTANGLE))
	_drag = {}
	var edges := shape_edges(_shape, anchor, _snap_point(point), button.ctrl_pressed)
	if edges.is_empty():
		# Shorter than the minimum: a stray click, not an error.
		_abort_drag()
		return true
	_commit_edges(edges, label)
	return true


func _shape_label() -> String:
	return LABEL_CIRCLE if _shape == SHAPE_CIRCLE else LABEL_RECTANGLE


## The closed outline for a shape drag from `anchor` to `cursor`, or [] when the drag is
## under `MIN_SHAPE_M`. Rectangle: corner to corner (`square` keeps the sides equal).
## Circle: `anchor` is the centre and the cursor sets the radius.
static func shape_edges(shape: StringName, anchor: Vector2, cursor: Vector2, square: bool = false) -> Array:
	match shape:
		SHAPE_RECTANGLE:
			var delta := cursor - anchor
			if square:
				var side := maxf(absf(delta.x), absf(delta.y))
				delta = Vector2(side * signf(delta.x if delta.x != 0.0 else 1.0), side * signf(delta.y if delta.y != 0.0 else 1.0))
			if absf(delta.x) < MIN_SHAPE_M or absf(delta.y) < MIN_SHAPE_M:
				return []
			var far := anchor + delta
			return PolygonDrawController.edges_from_points(PackedVector2Array([
				anchor, Vector2(far.x, anchor.y), far, Vector2(anchor.x, far.y),
			]))
		SHAPE_CIRCLE:
			var radius := anchor.distance_to(cursor)
			if radius < MIN_SHAPE_M:
				return []
			return circle_edges(anchor, radius)
	return []


## Four quarter arcs through 0, 90, 180 and 270 degrees: `curve_t` 0.5 and
## `bulge_h` r(1 - cos 45°), signed so each apex lies outside its chord.
static func circle_edges(centre: Vector2, radius: float) -> Array:
	var points := PackedVector2Array()
	for index in 4:
		var angle := float(index) * PI * 0.5
		points.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	var edges := PolygonDrawController.edges_from_points(points)
	var height := radius * (1.0 - cos(PI * 0.25))
	for index in edges.size():
		var edge: Dictionary = edges[index]
		var start: Vector2 = edge["start"]
		var end: Vector2 = edge["end"]
		var normal := ArcEdgeMath.right_of_travel(start, end)
		var midpoint := start.lerp(end, 0.5)
		var sign := 1.0 if (midpoint + normal).distance_to(centre) > midpoint.distance_to(centre) else -1.0
		edge["curve_t"] = 0.5
		edge["bulge_h"] = height * sign
		edges[index] = edge
	return edges


# --- gestures ---------------------------------------------------------------


func _close_drawing(polygon: PackedVector2Array) -> bool:
	if polygon.size() < 3:
		_last_reason = "An area needs at least three points."
		return true
	var edges := PolygonDrawController.edges_from_points(polygon)
	if not _commit_edges(edges, LABEL_DRAW):
		return true
	if _last_reason.is_empty():
		controller.reset()
		_selected = {}
	return true


## Insert a vertex at `t` of edge `index`. Two or three edges come back (a bi-arc split off
## its apex also returns the apex vertex), so the picked point - not the index - names the
## new vertex.
func _insert_vertex(index: int, t: float) -> bool:
	var edges := _edges()
	if index < 0 or index >= edges.size():
		_last_reason = "That edge cannot be split here."
		return true
	var picked := ArcEdgeMath.param_to_point(edges, index, clampf(t, 0.05, 0.95))
	var split := ArcEdgeMath.insert_vertex(edges, index, clampf(t, 0.05, 0.95))
	if split.size() == edges.size():
		_last_reason = "That edge cannot be split here."
		return true
	_commit_edges(split, LABEL_INSERT)
	if _last_reason.is_empty():
		_select_nearest(split, picked)
	return true


func _delete_selected() -> bool:
	var edges := _edges()
	var index := int(_selected.get("index", -1))
	if index < 0 or index >= edges.size():
		var found := PolygonDrawController.nearest_vertex(edges, controller.cursor, VERTEX_PICK_M)
		if found.is_empty():
			_last_reason = "Select a vertex to delete."
			return true
		index = int(found["index"])
	if edges.size() <= 3:
		_last_reason = "A triangle cannot lose a vertex."
		return true
	var reduced := ArcEdgeMath.delete_vertex(edges, index)
	if reduced.size() == edges.size():
		_last_reason = "A triangle cannot lose a vertex."
		return true
	_commit_edges(reduced, LABEL_DELETE)
	if _last_reason.is_empty():
		_selected = {}
	return true


## One plan write for a finished gesture, plus the entry re-anchor when the edit changed
## how many edges there are (entries store `edge_index + t`, so an insert or delete shifts
## them). Validation happens first, so a refused edit never reaches the session.
func _commit_edges(new_edges: Array, label: String) -> bool:
	var old_edges := _edges()
	var reason := _invalid_reason(new_edges)
	if not reason.is_empty():
		_last_reason = reason
		_abort_drag()
		return false
	var entries := _remap_entries(old_edges, new_edges)
	var record := {"kind": &"set_edges", "edges": PolygonDrawController.rows(new_edges)}
	if not entries.is_empty():
		# One record, one mutation, one undo: the session applies both halves together.
		record["entries"] = entries
	var ok := _apply(record, label)
	if not ok:
		_abort_drag()
		return false
	_selected = _remap_selection(_selected, old_edges, new_edges)
	_last_reason = ""
	_refresh_world()
	return true


func _apply(record: Dictionary, label: String) -> bool:
	if ctx == null or not ctx.has_method("apply_edit"):
		_last_reason = "The planner is not open."
		return false
	var ok := bool(ctx.apply_edit(record, label))
	if not ok and ctx.has_method("get_last_refusal"):
		_last_reason = str(ctx.get_last_refusal())
	return ok


func _abort_drag() -> void:
	_drag = {}
	if ctx != null and ctx.has_method("cancel_gesture"):
		ctx.cancel_gesture()


## Validity for an edit: simple, non-zero area, inside the district. A surface check at a
## 2 m step, the same coarse step ArcEdgeMath's own validity search uses.
func _invalid_reason(edges: Array) -> String:
	var boundary := ArcEdgeMath.boundary_polygon(edges)
	if boundary.size() < 3:
		return "That change leaves no area."
	var coarse := Geom2D.resample_polyline(boundary, 2.0, true)
	if not Geom2D.is_simple(coarse):
		return "That change would cross the boundary."
	for point in boundary:
		if not GridManager.is_in_bounds(point):
			return "That change would leave the district bounds."
	return ""


func _remap_entries(old_edges: Array, new_edges: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if old_edges.is_empty() or new_edges.is_empty():
		return out
	var changed := false
	for raw in _entries():
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = (raw as Dictionary).duplicate(true)
		var index := int(entry.get("edge_index", 0))
		var t := float(entry.get("t_along_edge", 0.5))
		if index < 0 or index >= old_edges.size():
			continue
		var world := ArcEdgeMath.param_to_point(old_edges, index, t)
		var found := ArcEdgeMath.point_to_param(new_edges, world)
		var new_index := int(found.get("edge_index", -1))
		if new_index < 0:
			continue
		var new_t := clampf(float(found.get("t", 0.0)), 0.0, 1.0)
		entry["edge_index"] = new_index
		entry["t_along_edge"] = new_t
		out.append(entry)
		if new_index != index or absf(new_t - t) > 0.000001:
			changed = true
	if not changed:
		out.clear()
	return out


func _remap_selection(selection: Dictionary, old_edges: Array, new_edges: Array) -> Dictionary:
	if selection.is_empty() or StringName(str(selection.get("kind", &""))) != &"vertex":
		return selection
	var index := int(selection.get("index", -1))
	if index < 0 or index >= old_edges.size():
		return {}
	var world: Vector2 = (old_edges[index] as Dictionary).get("start", Vector2.ZERO)
	var found := PolygonDrawController.nearest_vertex(new_edges, world, 0.02)
	if found.is_empty():
		return {}
	return {"kind": &"vertex", "index": int(found["index"]), "point": found["point"]}


func _select_nearest(edges: Array, point: Vector2) -> void:
	var found := PolygonDrawController.nearest_vertex(edges, point, 0.05)
	if found.is_empty():
		_selected = {}
		return
	_selected = {"kind": &"vertex", "index": int(found["index"]), "point": found["point"]}


# --- hover ------------------------------------------------------------------


func _update_edit_hover(point: Vector2) -> void:
	controller.cursor = point
	var edges := _edges()
	var guides: Array = []
	var hover := _idle_hover()
	if edges.size() >= 3:
		var vertex := PolygonDrawController.nearest_vertex(edges, point, VERTEX_PICK_M)
		var handle := PolygonDrawController.nearest_handle(edges, point, HANDLE_PICK_M)
		var centre := PolygonDrawController.nearest_centre(edges, point, CENTRE_PICK_M)
		var edge_hit := PolygonDrawController.nearest_edge(edges, point, EDGE_PICK_M)
		if not vertex.is_empty():
			hover = _hover_row(
				"vertex_%d" % int(vertex["index"]), &"vertex", &"drag_vertex",
				"Drag to move the vertex · Del deletes it"
			)
		elif not handle.is_empty():
			hover = _hover_row(
				"edge_%d" % int(handle["index"]), &"arc_handle", &"drag_arc",
				"Drag to bend the edge · click to insert a point"
			)
			var edge: Dictionary = edges[int(handle["index"])]
			var apex: Vector2 = handle["point"]
			var chord_mid: Vector2 = (edge["start"] as Vector2).lerp(edge["end"], 0.5)
			guides.append(PackedVector2Array([chord_mid, apex]))
		elif not centre.is_empty():
			hover = _hover_row("boundary", &"boundary", &"move_area", "Drag to move the whole area")
		elif not edge_hit.is_empty():
			hover = _hover_row(
				"edge_%d" % int(edge_hit["index"]), &"edge", &"insert_vertex",
				"Click to insert a point"
			)
			guides.append(PackedVector2Array([edge_hit["point"], edge_hit["point"]]))
	hover["guides"] = guides
	hover["pointer"] = point
	if not _last_reason.is_empty():
		hover["cursor_hint"] = _last_reason
	_hover = hover


func _update_drag_hover(point: Vector2, candidate: Dictionary) -> void:
	var hover := _hover_row("boundary", &"boundary", &"drag", str(candidate.get("reason", "")))
	hover["cursor_hint"] = str(candidate.get("reason", ""))
	hover["pointer"] = point
	_hover = hover


func get_hover() -> Dictionary:
	if controller.is_drawing():
		return controller.hover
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
		"handle": &"draw",
		"cursor_hint": "Click to draw the area",
		"guides": [],
	}


# --- options ----------------------------------------------------------------


func get_option_specs() -> Array[ToolOption]:
	var option := ToolOption.new()
	option.id = OPTION_SHAPE
	option.label = "Shape"
	option.kind = ToolOption.Kind.SELECT
	option.value = String(_shape)
	option.options = PackedStringArray(SHAPES.map(func(id: StringName) -> String: return String(id)))
	return [option]


func get_option_value(id: StringName) -> Variant:
	if id == OPTION_SHAPE:
		return String(_shape)
	return null


## `area_shape`: a name (`polygon`, `rectangle`, `circle`, any case) or an index. A
## change mid-gesture cancels the gesture.
func set_option(id: StringName, value: Variant) -> void:
	if id != OPTION_SHAPE:
		return
	var next := _shape
	if value is int:
		next = SHAPES[clampi(int(value), 0, SHAPES.size() - 1)]
	else:
		var name := StringName(str(value).to_lower())
		if SHAPES.has(name):
			next = name
	if next == _shape:
		return
	if is_gesture_open():
		_abort_drag()
		controller.reset()
	_shape = next


# --- snapping and context ---------------------------------------------------


func _draw_context() -> Dictionary:
	return _snap_context()


func _arc_context() -> Dictionary:
	return {"world_rect": GridManager.get_bounds()}


func _snap_context() -> Dictionary:
	var vertices: Array = []
	var community_vertices: Variant = _world.get("community_vertices", PackedVector2Array())
	if community_vertices is PackedVector2Array:
		for point in community_vertices as PackedVector2Array:
			vertices.append({"point": point, "key": &"community"})
	var edges: Array = []
	var community_edges: Variant = _world.get("community_edges", [])
	if community_edges is Array:
		for raw in community_edges as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var start: Variant = row.get("start", null)
			var end: Variant = row.get("end", null)
			if not (start is Vector2) or not (end is Vector2):
				continue
			edges.append({
				"points": ArcEdgeMath.sample_edge(
					start, end,
					float(row.get("curve_t", 0.5)), float(row.get("bulge_h", 0.0))
				),
				"key": StringName(str(row.get("community_id", &"community"))),
			})
	return {
		"vertices": vertices,
		"edges": edges,
		"road_edges": _world.get("road_edges", []),
		"grid_step": _grid_step(),
		"disabled": false,
	}


func _snap_point(point: Vector2) -> Vector2:
	var snapped := BoundarySnap.snap_point(point, _snap_context())
	return snapped.get("point", point)


func _snap_delta(delta: Vector2) -> Vector2:
	var step := _grid_step()
	if step <= 0.0:
		return delta
	return delta.snapped(Vector2(step, step))


func _grid_step() -> float:
	if not GridManager.grid_enabled:
		return 0.0
	return GridManager.snap_increment


## The world snapshot is plain data and is gathered on the main thread (§7). It only moves
## when the roads or neighbouring communities change, so it is cached per activation and
## refreshed after a committed gesture instead of per pointer event.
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


# --- plan reads -------------------------------------------------------------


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
