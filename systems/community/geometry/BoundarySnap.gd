class_name BoundarySnap
extends RefCounted
## Planner boundary snapping (CP1.2, DESIGN §5.3). Pure static maths: the caller passes
## a context dictionary, so tests and worker threads never touch a node.
##
## Priority: an existing community vertex (1.5 m) > a community edge (projection onto
## its polyline, 1.0 m) > a road's right-of-way line (1.0 m) > the GridManager
## increment. The road entries are RoadService.query_edges_in_rect() rows, whose a/b are
## already the curb polyline, i.e. the centreline offset by half_width; the offset is
## therefore applied by the road service, not again here.
##
## context keys:
##   vertices:   [{point: Vector2, key: StringName}]
##   edges:      [{points: PackedVector2Array, key: StringName}]
##   road_edges: [{a: Vector2, b: Vector2, segment_id: StringName, half_width: float, side: int}]
##   grid_step:  float (0 disables grid snapping)
##   disabled:   bool (Shift; every snap off. Ctrl constrains the angle instead, via
##               constrain_angle() — the two are different keys)

const VERTEX_RADIUS := 1.5
const EDGE_RADIUS := 1.0
const ROAD_RADIUS := 1.0
const EPSILON := 0.000001


## {point, kind: &"vertex"|&"edge"|&"road"|&"grid"|&"none", target_key, guide}.
## guide is the snapped line, empty when there is nothing to draw.
static func snap_point(point: Vector2, context: Dictionary) -> Dictionary:
	var miss := {
		"point": point,
		"kind": &"none",
		"target_key": &"",
		"guide": PackedVector2Array(),
	}
	if bool(context.get("disabled", false)):
		return miss

	var vertices: Array = context.get("vertices", [])
	var best := VERTEX_RADIUS
	var vertex_hit := {}
	for entry in vertices:
		if not (entry is Dictionary):
			continue
		var candidate: Variant = entry.get("point", null)
		if not (candidate is Vector2):
			continue
		var distance := point.distance_to(candidate)
		if distance <= best:
			best = distance
			vertex_hit = entry
	if not vertex_hit.is_empty():
		return {
			"point": vertex_hit["point"],
			"kind": &"vertex",
			"target_key": vertex_hit.get("key", &""),
			"guide": PackedVector2Array(),
		}

	var edges: Array = context.get("edges", [])
	best = EDGE_RADIUS
	var edge_hit := {}
	var edge_point := Vector2.ZERO
	var edge_polyline := PackedVector2Array()
	for entry in edges:
		if not (entry is Dictionary):
			continue
		var polyline: Variant = entry.get("points", null)
		if not (polyline is PackedVector2Array):
			continue
		var found := _nearest_on_polyline(polyline, point)
		if found.is_empty():
			continue
		if float(found["distance"]) <= best:
			best = float(found["distance"])
			edge_hit = entry
			edge_point = found["point"]
			edge_polyline = polyline
	if not edge_hit.is_empty():
		return {
			"point": edge_point,
			"kind": &"edge",
			"target_key": edge_hit.get("key", &""),
			"guide": edge_polyline,
		}

	var roads: Array = context.get("road_edges", [])
	best = ROAD_RADIUS
	var road_key: StringName = &""
	var road_point := Vector2.ZERO
	var road_guide := PackedVector2Array()
	for entry in roads:
		if not (entry is Dictionary):
			continue
		var span := PackedVector2Array()
		span.append(entry.get("a", Vector2.ZERO))
		span.append(entry.get("b", Vector2.ZERO))
		var found := _nearest_on_polyline(span, point)
		if found.is_empty():
			continue
		if float(found["distance"]) <= best:
			best = float(found["distance"])
			road_key = StringName(str(entry.get("segment_id", &"road")))
			road_point = found["point"]
			road_guide = span
	if not road_guide.is_empty():
		return {
			"point": road_point,
			"kind": &"road",
			"target_key": road_key,
			"guide": road_guide,
		}

	var step := float(context.get("grid_step", 0.0))
	if step > 0.0:
		var snapped := point.snapped(Vector2(step, step))
		var guide := PackedVector2Array()
		guide.append(snapped - Vector2(step, 0.0))
		guide.append(snapped + Vector2(step, 0.0))
		return {"point": snapped, "kind": &"grid", "target_key": &"grid", "guide": guide}
	return miss


## Ctrl angle guard: project `point` onto the nearest ray from `previous` at a multiple
## of step_deg, keeping its distance. step_deg <= 0 is free.
static func constrain_angle(previous: Vector2, point: Vector2, step_deg: float) -> Vector2:
	if step_deg <= 0.0:
		return point
	var offset := point - previous
	var length := offset.length()
	if length <= EPSILON:
		return point
	var step := deg_to_rad(step_deg)
	var angle := roundf(offset.angle() / step) * step
	return previous + Vector2(cos(angle), sin(angle)) * length


## {point, distance} of the nearest spot on an open polyline, or {} when it is degenerate.
static func _nearest_on_polyline(polyline: PackedVector2Array, point: Vector2) -> Dictionary:
	if polyline.size() < 2:
		return {}
	var best := INF
	var nearest := polyline[0]
	for i in polyline.size() - 1:
		var a := polyline[i]
		var b := polyline[i + 1]
		var span := b - a
		var length := span.length()
		if length <= EPSILON:
			continue
		var fraction := clampf((point - a).dot(span) / (length * length), 0.0, 1.0)
		var candidate := a + span * fraction
		var distance := candidate.distance_to(point)
		if distance < best:
			best = distance
			nearest = candidate
	return {"point": nearest, "distance": best}
