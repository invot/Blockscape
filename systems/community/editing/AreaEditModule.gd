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
##   * press on an edge puts a new vertex there; keep holding to drag it into place. The
##     release commits. A click on an arc handle without dragging inserts one too.
##     `ArcEdgeMath.insert_vertex()` returns two or three edges - a bi-arc split off its apex
##     also adds the apex vertex - so entries and the selection are remapped by WORLD
##     POSITION, never by edge index.
##   * Del deletes the selected vertex and heals its neighbours; refused when the result is
##     not simple or leaves the district bounds.
##   * drag the centre handle to move the whole shape, keeping it valid.
##   * drag the resize grip off the shape's corner to scale it from the opposite corner.
##
## Every handle is picked at the same on-screen size `ShapeHandles` draws it, through
## `metres_per_pixel()`. The session also runs this module on Review, so the boundary stays
## editable next to the finished layout and its price.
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
const LABEL_RESIZE := "Resize area"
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

## On-screen targets, in pixels of a 900 px tall view.
const CORNER_PX := PolygonDrawController.PICK_PX
const BEND_PX := 11.0
const MOVE_PX := 18.0
const EDGE_PX := 9.0
const RESIZE_PX := 15.0
## How far the resize grip stands off the shape's bounding corner.
const RESIZE_OFFSET_PX := 30.0
const RESIZE_OFFSET_M := 6.0
## An edge shorter than this on screen has no room for a bend handle.
const MIN_BEND_EDGE_PX := 56.0
const MIN_SCALE := 0.1
## A refusal stays by the cursor this long, then the normal hint returns.
const REASON_MSEC := 2500

var controller := PolygonDrawController.new()

var _drag: Dictionary = {}
## Where the pointer last was on the ground, for a release with nothing under it.
var _last_point := Vector2.ZERO
var _selected: Dictionary = {}
var _hover: Dictionary = {}
var _world: Dictionary = {}
var _last_reason: String = "":
	set(value):
		_last_reason = value
		_reason_msec = Time.get_ticks_msec()
var _reason_msec := 0
## The outline under the current drag; empty between gestures.
var _live_edges: Array = []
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


func get_draft_count() -> int:
	return controller.point_count()


func step_back() -> bool:
	return controller.remove_last()


func finish_drawing() -> bool:
	if controller.point_count() < 3:
		return false
	var result := controller.finish()
	if StringName(str(result.get("action", &""))) != &"close":
		_last_reason = str(result.get("reason", ""))
		return false
	return _close_drawing(result["points"]) and not controller.is_drawing()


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
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	var point := plan_point(ground_hit)
	if not bool(ground_hit.get("hit", true)):
		if ground_hit.get("beyond") is Vector3:
			# Past the map edge: the gesture goes on, and the geometry stops at the edge.
			point = plan_point({"position": ground_hit["beyond"]})
		elif not _drag.is_empty() and event is InputEventMouseButton:
			# Released over the sky: end the drag where the pointer last touched ground.
			point = _last_point
		else:
			# A ray into the sky has no ground point; the origin would be a phantom click.
			return false
	_last_point = point
	controller.pick_radius = pick_radius(point, CORNER_PX, VERTEX_PICK_M)
	controller.close_radius = pick_radius(
		point, PolygonDrawController.CLOSE_PX, PolygonDrawController.CLOSE_RADIUS_M
	)
	var consumed := false
	if not _drag.is_empty():
		consumed = _drag_pointer(event, point)
	elif controller.is_drawing():
		consumed = _draw_pointer(event, point)
	else:
		consumed = _edit_pointer(event, point)
	# A finished gesture changes what is under a pointer that has not moved.
	if event is InputEventMouseButton and not is_gesture_open():
		_update_edit_hover(point)
	return consumed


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

	_last_reason = ""
	var vertex := _vertex_at(edges, point)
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

	var handle := _bend_at(edges, point)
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

	if _is_on_resize(edges, point):
		_drag = {
			"kind": &"resize",
			"start_edges": PolygonDrawController.copy_edges(edges),
			"pivot": resize_grip(edges)["pivot"],
			"start_point": point,
			"label": LABEL_RESIZE,
		}
		return true

	var centre := _centre_at(edges, point)
	if not centre.is_empty():
		_drag = {
			"kind": &"move",
			"start_edges": PolygonDrawController.copy_edges(edges),
			"start_point": point,
			"label": LABEL_MOVE,
			"moved": false,
		}
		return true

	var edge_hit := _edge_at(edges, point)
	if not edge_hit.is_empty():
		return _start_insert(edges, int(edge_hit["index"]), float(edge_hit["t"]), point)

	_selected = {}
	_last_reason = "Grab a handle to change the shape, or click its edge to add a corner."
	return false


func _drag_pointer(event: InputEvent, point: Vector2) -> bool:
	if StringName(str(_drag.get("kind", &""))) == &"shape":
		return _shape_pointer(event, point)
	if event is InputEventMouseMotion:
		if StringName(str(_drag.get("kind", &""))) == &"arc_or_insert":
			var press: Vector2 = _drag.get("press", point)
			if not bool(_drag.get("moved", false)):
				if press.distance_to(point) < _drag_start(point):
					return true
				_drag["moved"] = true
		var candidate := _drag_candidate(point)
		if candidate.is_empty():
			return true
		_live_edges = candidate["edges"]
		_last_reason = str(candidate.get("reason", ""))
		if _last_reason.is_empty():
			_last_reason = _invalid_reason(_live_edges)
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
	_live_edges = []
	if kind == &"insert" and not candidate.is_empty():
		if _commit_edges(candidate["edges"], LABEL_INSERT):
			_select_nearest(candidate["edges"], candidate["vertex"])
		return true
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
			var snapped := GridManager.clamp_to_bounds(_snap_point(point))
			var index := int(drag.get("index", -1))
			if index < 0 or index >= edges.size():
				return {}
			return {
				"edges": PolygonDrawController.move_vertex(edges, index, snapped),
				"reason": "",
			}
		&"insert":
			# Until the pointer really moves, the corner stays exactly on the edge.
			var at: Vector2 = drag["at"]
			if bool(drag.get("moved", false)) or point.distance_to(drag["press"]) >= _drag_start(point):
				drag["moved"] = true
				at = GridManager.clamp_to_bounds(_snap_point(point))
				edges = PolygonDrawController.move_vertex(edges, int(drag["index"]), at)
			return {"edges": edges, "vertex": at, "reason": ""}
		&"resize":
			var pivot: Vector2 = drag["pivot"]
			var reach := pivot.distance_to(drag["start_point"])
			if reach <= 0.01:
				return {}
			var factor := maxf(pivot.distance_to(point) / reach, MIN_SCALE)
			return {
				"edges": fit_to_district(PolygonDrawController.scale_about(edges, pivot, factor)),
				"reason": "",
				"factor": factor,
			}
		&"arc_or_insert":
			var result := PolygonDrawController.drag_arc(
				edges, int(drag.get("index", -1)), GridManager.clamp_to_bounds(_snap_point(point)), _arc_context(),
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
			# The area stops at the map edge and slides along it.
			var outline := ArcEdgeMath.boundary_polygon(edges)
			var area := Rect2(outline[0], Vector2.ZERO)
			for corner in outline:
				area = area.expand(corner)
			var district := GridManager.get_bounds()
			var low := district.position - area.position
			var high := district.end - area.end
			delta.x = clampf(delta.x, minf(low.x, 0.0), maxf(high.x, 0.0))
			delta.y = clampf(delta.y, minf(low.y, 0.0), maxf(high.y, 0.0))
			return {"edges": fit_to_district(PolygonDrawController.translate(edges, delta)), "reason": ""}
	return {}


func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	var is_backspace := key.keycode == KEY_BACKSPACE or key.physical_keycode == KEY_BACKSPACE
	var is_delete := key.keycode == KEY_DELETE or key.physical_keycode == KEY_DELETE
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		if not controller.is_drawing():
			return false
		finish_drawing()
		return true
	if is_backspace:
		if controller.is_drawing():
			return controller.remove_last()
		return false
	if is_delete:
		return _delete_selected()
	return false


# --- outline shapes (HV1.2) -------------------------------------------------


func _start_shape(point: Vector2) -> bool:
	var snapped := GridManager.clamp_to_bounds(_snap_point(point))
	_drag = {"kind": &"shape", "anchor": snapped, "label": _shape_label(), "moved": false}
	_last_reason = ""
	return true


func _shape_pointer(event: InputEvent, point: Vector2) -> bool:
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		var edges := fit_to_district(shape_edges(_shape, _drag["anchor"], _snap_point(point), motion.ctrl_pressed))
		if edges.is_empty():
			return true
		_live_edges = edges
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
	_live_edges = []
	var edges := fit_to_district(shape_edges(_shape, anchor, _snap_point(point), button.ctrl_pressed))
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
	var edges := fit_to_district(PolygonDrawController.edges_from_points(polygon))
	if not _commit_edges(edges, LABEL_DRAW):
		# Refused: hand the points back so the player can fix the outline.
		controller.restore(polygon, _last_reason)
		return true
	if _last_reason.is_empty():
		controller.reset()
		_selected = {}
	return true


## A press on an edge: the split is live at once, and the release commits it.
func _start_insert(edges: Array, index: int, t: float, press: Vector2) -> bool:
	var at := ArcEdgeMath.param_to_point(edges, index, clampf(t, 0.05, 0.95))
	var split := ArcEdgeMath.insert_vertex(edges, index, clampf(t, 0.05, 0.95))
	var vertex := PolygonDrawController.nearest_vertex(split, at, 0.05)
	if split.size() == edges.size() or vertex.is_empty():
		_last_reason = "That edge cannot be split here."
		return true
	_drag = {
		"kind": &"insert", "index": int(vertex["index"]), "at": vertex["point"],
		"press": press, "start_edges": split, "label": LABEL_INSERT, "moved": false,
	}
	_live_edges = split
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
		var found := PolygonDrawController.nearest_vertex(
			edges, controller.cursor, pick_radius(controller.cursor, CORNER_PX, VERTEX_PICK_M)
		)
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
	_live_edges = []
	if ctx != null and ctx.has_method("cancel_gesture"):
		ctx.cancel_gesture()


## `edges` cut back to the map: corners outside it move to its edge, corners that land on the
## same spot become one, and a curve that would still bulge past the edge is straightened.
static func fit_to_district(edges: Array) -> Array:
	var out := PolygonDrawController.copy_edges(edges)
	for raw in out:
		var edge: Dictionary = raw
		edge["start"] = GridManager.clamp_to_bounds(edge["start"])
		edge["end"] = GridManager.clamp_to_bounds(edge["end"])
	for index in range(out.size() - 1, -1, -1):
		var edge: Dictionary = out[index]
		if out.size() > 3 and (edge["start"] as Vector2).is_equal_approx(edge["end"]):
			out.remove_at(index)
	for index in out.size():
		var edge: Dictionary = out[index]
		if is_zero_approx(float(edge.get("bulge_h", 0.0))):
			continue
		for step in range(1, 8):
			if not GridManager.is_in_bounds(ArcEdgeMath.param_to_point(out, index, float(step) / 8.0)):
				edge["bulge_h"] = 0.0
				break
	return out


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
		hover["cursor_hint"] = ""
		var vertex := _vertex_at(edges, point)
		var handle := _bend_at(edges, point)
		var centre := _centre_at(edges, point)
		var edge_hit := _edge_at(edges, point)
		if not vertex.is_empty():
			hover = _hover_row(
				"vertex_%d" % int(vertex["index"]), &"vertex", &"drag_vertex",
				"Drag to move this corner · Del removes it"
			)
		elif not handle.is_empty():
			hover = _hover_row(
				"edge_%d" % int(handle["index"]), &"arc_handle", &"drag_arc",
				"%s · Drag to curve this edge, or click to add a corner" % _edge_length(edges, int(handle["index"]))
			)
			var edge: Dictionary = edges[int(handle["index"])]
			var apex: Vector2 = handle["point"]
			var chord_mid: Vector2 = (edge["start"] as Vector2).lerp(edge["end"], 0.5)
			guides.append(PackedVector2Array([chord_mid, apex]))
		elif _is_on_resize(edges, point):
			hover = _hover_row("boundary", &"boundary", &"resize_area", "Drag to resize the whole area")
		elif not centre.is_empty():
			hover = _hover_row("boundary", &"boundary", &"move_area", "Drag to move the whole area")
		elif not edge_hit.is_empty():
			hover = _hover_row(
				"edge_%d" % int(edge_hit["index"]), &"edge", &"insert_vertex",
				"%s · Click or drag to add a corner" % _edge_length(edges, int(edge_hit["index"]))
			)
			hover["ghost"] = edge_hit["point"]
	hover["guides"] = guides
	# The hint already names the length, so the map needs no second label for it.
	hover["length_shown"] = true
	hover["pointer"] = point
	if edges.size() < 3 and _shape != SHAPE_POLYGON:
		hover["cursor_hint"] = "Press and drag to draw a %s" % String(_shape)
	if not _last_reason.is_empty() and Time.get_ticks_msec() - _reason_msec < REASON_MSEC:
		hover["cursor_hint"] = _last_reason
	_hover = hover


func _update_drag_hover(point: Vector2, candidate: Dictionary) -> void:
	var hover := _hover_row("boundary", &"boundary", &"drag", str(candidate.get("reason", "")))
	hover["cursor_hint"] = _last_reason
	if _last_reason.is_empty() and candidate.has("factor"):
		hover["cursor_hint"] = "%d%%" % roundi(float(candidate["factor"]) * 100.0)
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
		"cursor_hint": "Click to place the first corner",
		"guides": [],
	}


# --- handles ----------------------------------------------------------------


func _edge_length(edges: Array, index: int) -> String:
	var edge: Dictionary = edges[index]
	var line := ArcEdgeMath.sample_edge(
		edge["start"], edge["end"], float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0))
	)
	var length := 0.0
	for step in line.size() - 1:
		length += line[step].distance_to(line[step + 1])
	return "%.0f m" % length


func _drag_start(point: Vector2) -> float:
	return pick_radius(point, 4.0, DRAG_START_M)


func _vertex_at(edges: Array, point: Vector2) -> Dictionary:
	return PolygonDrawController.nearest_vertex(edges, point, pick_radius(point, CORNER_PX, VERTEX_PICK_M))


func _bend_at(edges: Array, point: Vector2) -> Dictionary:
	var found := PolygonDrawController.nearest_handle(edges, point, pick_radius(point, BEND_PX, HANDLE_PICK_M))
	if not found.is_empty() and not _has_bend_handle(edges[int(found["index"])]):
		return {}
	return found


func _centre_at(edges: Array, point: Vector2) -> Dictionary:
	return PolygonDrawController.nearest_centre(edges, point, pick_radius(point, MOVE_PX, CENTRE_PICK_M))


func _edge_at(edges: Array, point: Vector2) -> Dictionary:
	return PolygonDrawController.nearest_edge(edges, point, pick_radius(point, EDGE_PX, EDGE_PICK_M))


func _is_on_resize(edges: Array, point: Vector2) -> bool:
	var grip := resize_grip(edges)
	return not grip.is_empty() and point.distance_to(grip["point"]) <= pick_radius(point, RESIZE_PX, CENTRE_PICK_M)


func _has_bend_handle(edge: Dictionary) -> bool:
	var start: Vector2 = edge["start"]
	var end: Vector2 = edge["end"]
	return start.distance_to(end) >= MIN_BEND_EDGE_PX * metres_per_pixel(start.lerp(end, 0.5))


## `{point, pivot}`: the grip stands off the bounding box's far corner and the shape scales
## from the opposite one, which stays put.
func resize_grip(edges: Array) -> Dictionary:
	var outline := ArcEdgeMath.boundary_polygon(edges)
	if outline.size() < 3:
		return {}
	var box := Rect2(outline[0], Vector2.ZERO)
	for at in outline:
		box = box.expand(at)
	var offset := pick_radius(box.end, RESIZE_OFFSET_PX, RESIZE_OFFSET_M)
	return {"point": box.end + Vector2.ONE.normalized() * offset, "pivot": box.position}


func get_shape_view() -> Dictionary:
	if controller.is_drawing():
		var moving := controller.moving_index()
		return {
			"draft": controller.points,
			"cursor": controller.points[moving] if moving >= 0 else controller.cursor,
			"closing": controller.is_over_first(),
			"valid": controller.points.size() < 3 or controller.can_close(),
			"hint": str(controller.hover.get("cursor_hint", "")),
			"pointer": controller.cursor,
		}
	var edges := _live_edges if not _live_edges.is_empty() else _edges()
	var pointer: Vector2 = _hover.get("pointer", Vector2.INF)
	var view := {"hint": str(_hover.get("cursor_hint", "")), "pointer": pointer}
	if edges.size() < 3:
		if pointer.is_finite():
			view["ghost"] = _snap_point(pointer)
		return view
	view["edges"] = edges
	view["valid"] = _drag.is_empty() or _invalid_reason(edges).is_empty()
	view["handles"] = _handle_rows(edges)
	view["fill"] = not _drag.is_empty() or not _has_lots()
	if _hover.has("ghost") and _drag.is_empty():
		view["ghost"] = _hover["ghost"]
	return view


## Once lots fill the area they show it better than a wash of colour over them.
func _has_lots() -> bool:
	if ctx == null or not ctx.has_method("get_preview_result"):
		return false
	var lots: Variant = (ctx.call("get_preview_result") as Dictionary).get("lots", [])
	return lots is Array and not (lots as Array).is_empty()


func _handle_rows(edges: Array) -> Array:
	var rows: Array = []
	var dragging := StringName(str(_drag.get("kind", &"")))
	if dragging == &"shape":
		return rows
	var drag_index := int(_drag.get("index", -1))
	var hovering := StringName(str(_hover.get("handle", &""))) if _drag.is_empty() else &""
	var hover_key := str(_hover.get("key", ""))
	for index in edges.size():
		var edge: Dictionary = edges[index]
		if not _has_bend_handle(edge):
			continue
		var start: Vector2 = edge["start"]
		var end: Vector2 = edge["end"]
		var hot := hovering == &"drag_arc" and hover_key == "edge_%d" % index
		rows.append({
			"kind": &"bend",
			"point": ArcEdgeMath.apex(
				start, end, float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0)),
				ArcEdgeMath.right_of_travel(start, end)
			),
			"dir": (end - start).normalized(),
			"hot": hot or (dragging == &"arc_or_insert" and drag_index == index),
		})
	var centre := PolygonDrawController.nearest_centre(edges, Vector2.ZERO, INF)
	if not centre.is_empty():
		rows.append({
			"kind": &"move", "point": centre["point"],
			"hot": hovering == &"move_area" or dragging == &"move",
		})
	var grip := resize_grip(edges)
	if not grip.is_empty():
		rows.append({
			"kind": &"resize", "point": grip["point"],
			"hot": hovering == &"resize_area" or dragging == &"resize",
		})
	for index in edges.size():
		var hot := hovering == &"drag_vertex" and hover_key == "vertex_%d" % index
		rows.append({
			"kind": &"corner",
			"point": (edges[index] as Dictionary)["start"],
			"hot": hot or (dragging in [&"vertex", &"insert"] and drag_index == index),
			"selected": _drag.is_empty() and int(_selected.get("index", -1)) == index,
		})
	return rows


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
	var context := _snap_context()
	# A corner clicked past the map lands on its edge, so the shape can still be finished.
	context["clamp_rect"] = GridManager.get_bounds()
	return context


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
