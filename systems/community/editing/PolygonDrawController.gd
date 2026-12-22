class_name PolygonDrawController
extends RefCounted
## Shared click-to-add loop for the planner's Area and Zones steps (CP3.1, DESIGN.md §3).
##
## The controller owns only the gesture: it collects points, shows the live rubber-band
## edge and the snap guides, and reports an action. It never writes the plan; the owning
## module turns a `close` result into one `ctx.apply_edit` record.
##
## Controls (DESIGN.md §3):
##   * left click adds a point. From the third point on the shape is already closed on
##     screen; more clicks add corners, and a click on the first point (or a double-click)
##     finishes;
##   * a placed point can be dragged before the shape is finished;
##   * closing is refused with a reason when the polygon is not simple;
##   * Backspace removes the last point;
##   * Shift suspends snapping (BoundarySnap);
##   * Ctrl constrains to 0/45/90 degrees relative to the previous edge.
##
## Snap context keys are BoundarySnap's (§5.3), plus `bounds_polygon`: when the caller
## passes a PackedVector2Array there (the Zones step's community boundary), a point
## outside it is refused instead of added. With `clamp_rect` (the Area step's district
## bounds), a point outside it lands on its edge instead.
##
## The static helpers at the bottom are the shared edge edit vocabulary the area and zone
## modules use (vertex drag, arc handle drag, insert, translate); they are pure functions
## over the plain edge rows `ArcEdgeMath` takes.

const CLOSE_RADIUS_M := 2.0
## Handle targets on screen, in pixels of a 900 px tall view.
const PICK_PX := 13.0
const CLOSE_PX := 18.0
const MIN_POINT_SPACING_M := 0.5
const DOUBLE_CLICK_MSEC := 350
## Ctrl's step: multiples of 45 degrees are 0/45/90 relative to the previous edge.
const ANGLE_STEP_DEG := 45.0
const VERTEX_RADIUS_M := 1.5
const HANDLE_RADIUS_M := 1.5
const EDGE_RADIUS_M := 1.0
const CENTRE_RADIUS_M := 2.5
## The straight detent: once the handle is at 0 it stays at 0 until the cursor is 0.5 m out.
const ARC_DETENT_RELEASE_M := 0.5
const MIN_CURVE_T := 0.15
const MAX_CURVE_T := 0.85
const EPSILON := 0.000001

## Vertices placed so far, in plan space (x, z).
var points: PackedVector2Array = PackedVector2Array()
## Last cursor position after snapping, for the rubber-band edge.
var cursor: Vector2 = Vector2.ZERO
## Shift held on the last event.
var snap_disabled: bool = false
## Ctrl held on the last event.
var angle_locked: bool = false
var last_reason: String = ""
## `{key, kind, handle, cursor_hint, guides}` for the overlay.
var hover: Dictionary = {}
## How close, in metres, a press must be to grab a placed point or close on the first one.
## The owning module sets both from the camera so the target matches the drawn handle.
var close_radius: float = CLOSE_RADIUS_M
var pick_radius: float = VERTEX_RADIUS_M

## Index of the placed point being dragged, or -1.
var _moving: int = -1
var _last_click_msec: int = -1000000
var _last_click_point: Vector2 = Vector2.ZERO
var _closed_msec: int = -1000000


func _init() -> void:
	_set_idle_hover()


func reset() -> void:
	points = PackedVector2Array()
	_moving = -1
	cursor = Vector2.ZERO
	snap_disabled = false
	angle_locked = false
	last_reason = ""
	_set_idle_hover()


func is_drawing() -> bool:
	return points.size() > 0


func point_count() -> int:
	return points.size()


## The live rubber-band edge, empty before the first point.
func rubber_band() -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.is_empty():
		return out
	out.append(points[points.size() - 1])
	out.append(cursor)
	return out


## True for a moment after a close, so the second press of a closing double-click cannot
## immediately start a new gesture on the boundary it just created.
func recently_closed() -> bool:
	return Time.get_ticks_msec() - _closed_msec <= DOUBLE_CLICK_MSEC


func remove_last() -> bool:
	if points.is_empty():
		return false
	points.remove_at(points.size() - 1)
	_moving = -1
	last_reason = ""
	if points.is_empty():
		_set_idle_hover()
	return true


## Put a closed outline back in the draw loop, for an owner that had to refuse it. The
## player fixes the shape instead of starting over.
func restore(source: PackedVector2Array, reason: String) -> void:
	points = source.duplicate()
	last_reason = reason
	_closed_msec = -1000000
	_update_hover(cursor, {})


## True when finishing now would give a usable outline.
func can_close() -> bool:
	return points.size() >= 3 and Geom2D.is_simple(points)


## True when a click at the cursor would finish the shape.
func is_over_first() -> bool:
	return points.size() >= 3 and _moving < 0 and cursor.distance_to(points[0]) <= close_radius


## Finish from a key or a button: same result dictionary as the closing click.
func finish() -> Dictionary:
	return _try_close()


## The placed point under `at` within the pick radius, or -1.
func point_at(at: Vector2) -> int:
	var best := pick_radius
	var found := -1
	for index in points.size():
		var distance := points[index].distance_to(at)
		if distance <= best:
			best = distance
			found = index
	return found


func moving_index() -> int:
	return _moving


## Result keys: `consumed`, `action` (&"add"|&"move"|&"close"|&"backspace"|&"hover"|&"refuse"|&"none"),
## `reason`, `points` (the closed polygon for a close, the working list otherwise).
func handle_pointer(event: InputEvent, ground_point: Vector2, context: Dictionary = {}) -> Dictionary:
	snap_disabled = _has_modifier(event, true)
	angle_locked = _has_modifier(event, false)
	if event is InputEventKey:
		return _handle_key(event as InputEventKey)
	ground_point = _clamped(ground_point, context)
	if event is InputEventMouseMotion:
		if _moving >= 0:
			var dragged: Vector2 = _snap_point(ground_point, context).get("point", ground_point)
			if _inside_bounds(dragged, context):
				points[_moving] = dragged
			last_reason = ""
			_update_cursor(ground_point, context)
			return _result(&"move", "", true)
		last_reason = ""
		_update_cursor(ground_point, context)
		return _result(&"hover", "", false)
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.button_index == MOUSE_BUTTON_LEFT and not button.pressed and _moving >= 0:
			_moving = -1
			_update_cursor(ground_point, context)
			return _result(&"move", "", true)
		if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
			return _result(&"none", "", false)
		return _press(ground_point, context)
	return _result(&"none", "", false)


# --- gesture ----------------------------------------------------------------


func _press(ground_point: Vector2, context: Dictionary) -> Dictionary:
	var now := Time.get_ticks_msec()
	# The second press of a closing double-click must not start a fresh polygon.
	if now - _closed_msec <= DOUBLE_CLICK_MSEC:
		return _result(&"none", "", true)
	var snapped := _snap_point(ground_point, context)
	var point: Vector2 = snapped.get("point", ground_point)
	var double_click := (
		now - _last_click_msec <= DOUBLE_CLICK_MSEC
		and ground_point.distance_to(_last_click_point) <= close_radius
	)
	_last_click_msec = now
	_last_click_point = ground_point
	if points.size() >= 3 and (
		point.distance_to(points[0]) <= close_radius
		or ground_point.distance_to(points[0]) <= close_radius
	):
		return _try_close()
	if double_click and points.size() >= 3:
		return _try_close()

	# Pressing a placed point picks it up; the release drops it.
	var grabbed := point_at(ground_point)
	if grabbed >= 0:
		_moving = grabbed
		last_reason = ""
		return _result(&"move", "", true)
	if not _inside_bounds(point, context):
		last_reason = "Points must stay inside the area."
		return _result(&"refuse", last_reason, true)
	if not points.is_empty() and point.distance_to(points[points.size() - 1]) < MIN_POINT_SPACING_M:
		last_reason = "That point is too close to the previous one."
		return _result(&"refuse", last_reason, true)

	points.append(point)
	cursor = point
	last_reason = ""
	_update_hover(point, snapped)
	return _result(&"add", "", true)


func _inside_bounds(point: Vector2, context: Dictionary) -> bool:
	var bounds: Variant = context.get("bounds_polygon", null)
	if not (bounds is PackedVector2Array) or (bounds as PackedVector2Array).size() < 3:
		return true
	return Geom2D.point_in_polygon(point, bounds)


func _try_close() -> Dictionary:
	if points.size() < 3:
		last_reason = "An area needs at least three points."
		return _result(&"refuse", last_reason, true)
	if not Geom2D.is_simple(points):
		last_reason = "The outline crosses itself. Drag a corner to untangle it."
		return _result(&"refuse", last_reason, true)
	var closed: PackedVector2Array = points
	points = PackedVector2Array()
	_moving = -1
	last_reason = ""
	_closed_msec = Time.get_ticks_msec()
	_set_idle_hover()
	return {"consumed": true, "action": &"close", "reason": "", "points": closed}


func _handle_key(key: InputEventKey) -> Dictionary:
	if not key.pressed or key.echo:
		return _result(&"none", "", false)
	if key.keycode == KEY_BACKSPACE or key.physical_keycode == KEY_BACKSPACE:
		if remove_last():
			return _result(&"backspace", "", true)
	return _result(&"none", "", false)


func _update_cursor(ground_point: Vector2, context: Dictionary) -> void:
	var snapped := _snap_point(ground_point, context)
	cursor = snapped.get("point", ground_point)
	_update_hover(cursor, snapped)


func _snap_point(raw: Vector2, context: Dictionary) -> Dictionary:
	var local: Dictionary = context.duplicate()
	local["disabled"] = snap_disabled or bool(context.get("disabled", false))
	var result: Dictionary = BoundarySnap.snap_point(raw, local)
	var point: Vector2 = result.get("point", raw)
	if angle_locked and not points.is_empty():
		point = BoundarySnap.constrain_angle(points[points.size() - 1], point, ANGLE_STEP_DEG)
		result["point"] = point
		if StringName(str(result.get("kind", &"none"))) == &"none":
			result["kind"] = &"angle"
		# A constrained point is no longer on the guide the snap came from.
		result["guide"] = PackedVector2Array()
	# Neither a snap nor an angle lock may carry the point back off the map.
	var kept := _clamped(point, context)
	if not kept.is_equal_approx(point) or _on_clamp_edge(kept, context):
		result["point"] = kept
		result["kind"] = &"map edge"
		result["guide"] = PackedVector2Array()
	return result


static func _clamped(point: Vector2, context: Dictionary) -> Vector2:
	var rect: Variant = context.get("clamp_rect", null)
	if not (rect is Rect2):
		return point
	return point.clamp((rect as Rect2).position, (rect as Rect2).end)


static func _on_clamp_edge(point: Vector2, context: Dictionary) -> bool:
	var rect: Variant = context.get("clamp_rect", null)
	if not (rect is Rect2):
		return false
	var box: Rect2 = rect
	return (is_equal_approx(point.x, box.position.x) or is_equal_approx(point.x, box.end.x)
		or is_equal_approx(point.y, box.position.y) or is_equal_approx(point.y, box.end.y))


func _update_hover(point: Vector2, snapped: Dictionary) -> void:
	var guides: Array = []
	var snap_guide: Variant = snapped.get("guide", PackedVector2Array())
	if snap_guide is PackedVector2Array and (snap_guide as PackedVector2Array).size() >= 2:
		guides.append(snap_guide)
	hover = {
		"key": &"boundary",
		"kind": &"vertex",
		"handle": &"draw",
		"cursor_hint": _hint(point, snapped),
		"guides": guides,
		"point": point,
		"snap": StringName(str(snapped.get("kind", &"none"))),
	}


func _hint(point: Vector2, snapped: Dictionary) -> String:
	if not last_reason.is_empty():
		return last_reason
	if points.is_empty():
		return "Click to place the first corner"
	if _moving >= 0:
		return "Release to drop the corner"
	if points.size() >= 3 and point.distance_to(points[0]) <= close_radius:
		return "Click to finish the shape"
	if point_at(point) >= 0:
		return "Drag to move this corner"
	var parts: Array[String] = ["%.0f m" % points[points.size() - 1].distance_to(point)]
	if points.size() < 3:
		parts.append("Click to add a corner")
	else:
		parts.append("Click to add a corner, or click the first corner to finish")
	if snap_disabled:
		parts.append("Shift: snapping off")
	else:
		var kind := StringName(str(snapped.get("kind", &"none")))
		if kind != &"none" and kind != &"grid":
			parts.append("Snap: %s" % String(kind))
	if angle_locked:
		parts.append("Ctrl: 0/45/90")
	return " · ".join(parts)


func _set_idle_hover() -> void:
	hover = {
		"key": &"",
		"kind": &"",
		"handle": &"draw",
		"cursor_hint": "",
		"guides": [],
	}


func _result(action: StringName, reason: String, consumed: bool) -> Dictionary:
	return {"consumed": consumed, "action": action, "reason": reason, "points": points}


static func _has_modifier(event: InputEvent, shift: bool) -> bool:
	if not (event is InputEventWithModifiers):
		return false
	var modifiers: InputEventWithModifiers = event
	return modifiers.shift_pressed if shift else modifiers.ctrl_pressed


# --- shared edge maths ------------------------------------------------------


## Straight CCW edges around a closed point list, the shape `ArcEdgeMath` takes.
static func edges_from_points(source: PackedVector2Array) -> Array:
	var out: Array = []
	if source.size() < 3:
		return out
	var loop := Geom2D.to_ccw(source)
	for index in loop.size():
		out.append({
			"start": loop[index],
			"end": loop[(index + 1) % loop.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	return out


## Plain rows for a `set_edges`/`set_zone` record. Never a Resource reference.
static func rows(edges: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for edge in edges:
		if not (edge is Dictionary):
			continue
		var row: Dictionary = edge
		out.append({
			"start": row.get("start", Vector2.ZERO),
			"end": row.get("end", Vector2.ZERO),
			"curve_t": float(row.get("curve_t", 0.5)),
			"bulge_h": float(row.get("bulge_h", 0.0)),
		})
	return out


## Independent copies: a drag always starts from the frozen gesture snapshot.
static func copy_edges(edges: Array) -> Array:
	var out: Array = []
	for edge in edges:
		if edge is Dictionary:
			out.append((edge as Dictionary).duplicate(true))
	return out


## `{index, point, distance}` of the nearest edge start within `radius`, else {}.
static func nearest_vertex(edges: Array, point: Vector2, radius: float) -> Dictionary:
	var best := radius
	var out: Dictionary = {}
	for index in edges.size():
		var candidate: Vector2 = edges[index]["start"]
		var distance := candidate.distance_to(point)
		if distance <= best:
			best = distance
			out = {"index": index, "point": candidate, "distance": distance}
	return out


## `{index, point, t, distance}` of the nearest arc handle (apex) within `radius`, else {}.
static func nearest_handle(edges: Array, point: Vector2, radius: float) -> Dictionary:
	var best := radius
	var out: Dictionary = {}
	for index in edges.size():
		var edge: Dictionary = edges[index]
		var handle := ArcEdgeMath.apex(
			edge["start"], edge["end"],
			float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0)),
			ArcEdgeMath.right_of_travel(edge["start"], edge["end"])
		)
		var distance := handle.distance_to(point)
		if distance <= best:
			best = distance
			var parameter := ArcEdgeMath.point_to_param([edge], handle)
			out = {
				"index": index,
				"point": handle,
				"t": float(parameter.get("t", 0.5)),
				"distance": distance,
			}
	return out


## `{index, point, t, distance}` of the nearest boundary point within `radius`, else {}.
static func nearest_edge(edges: Array, point: Vector2, radius: float) -> Dictionary:
	if edges.is_empty():
		return {}
	var found := ArcEdgeMath.point_to_param(edges, point)
	if int(found.get("edge_index", -1)) < 0:
		return {}
	if float(found.get("distance", INF)) > radius:
		return {}
	return {
		"index": int(found["edge_index"]),
		"point": found.get("point", point),
		"t": float(found.get("t", 0.0)),
		"distance": float(found["distance"]),
	}


## `{point, distance}` of the polygon's centre handle within `radius`, else {}.
static func nearest_centre(edges: Array, point: Vector2, radius: float) -> Dictionary:
	if edges.is_empty():
		return {}
	var centre := Vector2.ZERO
	var count := 0
	for edge in edges:
		if edge is Dictionary:
			centre += (edge as Dictionary).get("start", Vector2.ZERO)
			count += 1
	if count == 0:
		return {}
	centre /= float(count)
	var distance := centre.distance_to(point)
	if distance > radius:
		return {}
	return {"point": centre, "distance": distance}


## Move vertex `index`, keeping the two incident edges chained.
static func move_vertex(edges: Array, index: int, point: Vector2) -> Array:
	var out := copy_edges(edges)
	var count := out.size()
	if index < 0 or index >= count:
		return out
	var current: Dictionary = out[index]
	current["start"] = point
	out[index] = current
	var previous: Dictionary = out[(index - 1 + count) % count]
	previous["end"] = point
	out[(index - 1 + count) % count] = previous
	return out


## Uniform scale about `pivot`. Arc heights scale with the chord, so curves keep their shape.
static func scale_about(edges: Array, pivot: Vector2, factor: float) -> Array:
	var out := copy_edges(edges)
	for index in out.size():
		var edge: Dictionary = out[index]
		edge["start"] = pivot + ((edge["start"] as Vector2) - pivot) * factor
		edge["end"] = pivot + ((edge["end"] as Vector2) - pivot) * factor
		edge["bulge_h"] = float(edge.get("bulge_h", 0.0)) * factor
		out[index] = edge
	return out


static func translate(edges: Array, delta: Vector2) -> Array:
	var out := copy_edges(edges)
	for index in out.size():
		var edge: Dictionary = out[index]
		edge["start"] = (edge["start"] as Vector2) + delta
		edge["end"] = (edge["end"] as Vector2) + delta
		out[index] = edge
	return out


## Arc handle drag decomposed the way DESIGN.md §5.1 stores an edge: the along-chord
## component is `curve_t` in [0.15, 0.85], the perpendicular component is `bulge_h`,
## clamped by `ArcEdgeMath.clamp_bulge` every frame. `previous_h` is the live handle
## value, which gives the straight snap its detent (hold 0 until the cursor leaves 0.5 m).
##
## Returns `{edges, curve_t, h, limited, reason, detent}`, or {} when the edge is degenerate.
static func drag_arc(
	edges: Array,
	index: int,
	cursor: Vector2,
	context: Dictionary,
	previous_h: float
) -> Dictionary:
	if index < 0 or index >= edges.size():
		return {}
	var edge: Dictionary = edges[index]
	var start: Vector2 = edge["start"]
	var end: Vector2 = edge["end"]
	var chord := end - start
	var length := chord.length()
	if length <= EPSILON:
		return {}
	var direction := chord / length
	var normal := ArcEdgeMath.right_of_travel(start, end)
	var along := (cursor - start).dot(direction)
	var curve_t := clampf(along / length, MIN_CURVE_T, MAX_CURVE_T)
	var base := start.lerp(end, curve_t)
	var requested := (cursor - base).dot(normal)
	var detent := absf(previous_h) <= EPSILON
	var h := 0.0
	var limited := false
	var reason := ""
	if not (detent and absf(requested) <= ARC_DETENT_RELEASE_M):
		var with_t := copy_edges(edges)
		var candidate: Dictionary = with_t[index]
		candidate["curve_t"] = curve_t
		with_t[index] = candidate
		var clamp_result := ArcEdgeMath.clamp_bulge(with_t, index, requested, context)
		h = float(clamp_result.get("h", 0.0))
		limited = bool(clamp_result.get("limited", false))
		reason = str(clamp_result.get("reason", ""))
	var out := copy_edges(edges)
	var moved: Dictionary = out[index]
	moved["curve_t"] = curve_t
	moved["bulge_h"] = h
	out[index] = moved
	return {
		"edges": out,
		"curve_t": curve_t,
		"h": h,
		"limited": limited,
		"reason": reason,
		"detent": detent and h == 0.0,
	}
