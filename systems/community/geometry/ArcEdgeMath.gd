class_name ArcEdgeMath
extends RefCounted
## Community Planner arc-edge boundary kernel (CP1.2). Pure static maths over plain
## values, so workers and tests never need a Resource: an edge is
## {start: Vector2, end: Vector2, curve_t: float, bulge_h: float}.
##
## Plan space is Vector2(x, z) and plan polygons are CCW (Geom2D.signed_area > 0).
## DESIGN §5.1: a positive bulge_h bows OUTWARD. For a CCW edge outward is the right
## of travel, right_of_travel(d) == Vector2(d.y, -d.x). sample_edge() uses that one
## convention; boundary_polygon() re-wraps clockwise input first, so no caller has to
## flip signs.
##
## |bulge_h| < 0.25 m snaps to exactly 0 at the HANDLE: snap_bulge() and clamp_bulge()
## apply DESIGN §5.1's rule, so a player's tiny drag stores a straight edge. The
## samplers honour every non-zero stored value, so the sub-arcs insert_vertex() derives
## from an existing circle are never silently flattened into chords.
## curve_t == 0.5 is one circular arc through start, apex and end. Any other curve_t is a C1 bi-arc: two circles, both tangent to
## the chord direction at the apex (DESIGN §5.1). The circle tangent to direction d at
## the apex P and through Q has centre C = P + n*r, n the unit normal from P toward Q
## and r = |Q-P|^2 / (2*(Q-P)·n), so a half-arc departs its chord by
## theta = 2*atan(|h|/a) with a its chord extent along d (a = L/2 at curve_t 0.5).

const MIN_BULGE := 0.25
const MIN_ARC_SAMPLES := 8
const LIMIT_MARGIN_DEG := 5.0
const MAX_LIMIT_DEG := 90.0
const BISECTION_STEPS := 12
const SHARED_TOLERANCE := 0.05
const MIN_AREA := 2500.0
## Sampling step for the validity search. Coarse on purpose: a fold that survives this
## is far larger than 2 m, and the analytic clamp already rules out the tight ones.
const VALIDATE_STEP := 2.0
## Step for the arc-length polyline that backs param_to_point() / point_to_param().
## 0.1 m keeps a split point within ~0.2 mm of the true arc.
const POLYLINE_STEP := 0.1
## A split never leaves an edge shorter than this; the apex split point is dropped
## when the picked vertex lands on top of it.
const SPLIT_MIN_LENGTH := 0.05
## Overlap probes sit this far inside a plan (twice SHARED_TOLERANCE), spaced along each
## edge, so an identical concave plan cannot hide behind a centroid that lands in its
## notch. A legal shared edge leaves every probe outside the neighbour.
const OVERLAP_PROBE_DEPTH := 0.1
const OVERLAP_PROBE_STEP := 2.0
const EPSILON := 0.000001


## DESIGN §5.1's handle rule: below a quarter metre the stored edge is straight.
## Call this where a handle is set; sampling uses the stored value as-is.
static func snap_bulge(bulge_h: float) -> float:
	return 0.0 if absf(bulge_h) < MIN_BULGE else bulge_h


## Outward normal of a CCW edge: the right of travel (verified against
## Geom2D.signed_area, so it never disagrees with the winding authority).
static func right_of_travel(start: Vector2, end: Vector2) -> Vector2:
	var span := end - start
	if span.length_squared() <= EPSILON:
		return Vector2(0.0, -1.0)
	var direction := span.normalized()
	return Vector2(direction.y, -direction.x)


## Handle position: lerp(start, end, curve_t) + outward_normal * bulge_h. A straight
## edge has no apex offset, so its handle is the chord midpoint.
static func apex(
	start: Vector2, end: Vector2, curve_t: float, bulge_h: float, outward_normal: Vector2
) -> Vector2:
	var h := bulge_h
	if h == 0.0:
		return start.lerp(end, 0.5)
	var normal := outward_normal
	if normal.length_squared() <= EPSILON:
		normal = right_of_travel(start, end)
	return start.lerp(end, clampf(curve_t, 0.0, 1.0)) + normal.normalized() * h


## Arc-length uniform samples, interior spacing at most max_step. Includes start and
## excludes end, so consecutive edges concatenate without duplicates. A curved edge
## gets at least MIN_ARC_SAMPLES samples; sampling by equal angle is equal arc length
## on a circle.
static func sample_edge(
	start: Vector2, end: Vector2, curve_t: float, bulge_h: float, max_step: float = 1.0
) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.append(start)
	var length := start.distance_to(end)
	if length <= EPSILON:
		return out
	var step := maxf(0.05, max_step)
	var h := bulge_h
	var t := clampf(curve_t, 0.0, 1.0)
	var straight := _straight_points(start, end, maxi(1, ceili(length / step)))
	if h == 0.0 or t <= 0.0 or t >= 1.0:
		for point in straight:
			out.append(point)
		return out
	var ap := apex(start, end, t, h, right_of_travel(start, end))
	var first := _half_circle(start, ap, end - start)
	var second := _half_circle(end, ap, end - start)
	if first.is_empty() or second.is_empty():
		for point in straight:
			out.append(point)
		return out
	var first_length := float(first["radius"]) * absf(float(first["sweep"]))
	var second_length := float(second["radius"]) * absf(float(second["sweep"]))
	var first_steps := maxi(1, ceili(first_length / step))
	var second_steps := maxi(1, ceili(second_length / step))
	while first_steps + second_steps < MIN_ARC_SAMPLES:
		if first_length / float(first_steps) >= second_length / float(second_steps):
			first_steps += 1
		else:
			second_steps += 1
	var first_points := _arc_points(first, first_steps)
	for point in first_points:
		out.append(point) # carries the apex as its last point
	var second_points := _arc_points_to_outer(second, second_steps)
	for point in second_points:
		out.append(point) # apex+1 ... end
	out.remove_at(out.size() - 1) # exclude the end so edges concatenate
	return out


## (start, end) tangent departure angles in radians, measured from the chord and
## unsigned. A symmetric arc gives theta = 2*atan(2|h|/L) at both ends.
static func departure_angles(start: Vector2, end: Vector2, curve_t: float, bulge_h: float) -> Vector2:
	var h := bulge_h
	var t := clampf(curve_t, 0.0, 1.0)
	if h == 0.0 or t <= 0.0 or t >= 1.0:
		return Vector2.ZERO
	var chord := end - start
	if chord.length_squared() <= EPSILON:
		return Vector2.ZERO
	var ap := apex(start, end, t, h, right_of_travel(start, end))
	var first := _half_circle(start, ap, chord)
	var second := _half_circle(end, ap, chord)
	if first.is_empty() or second.is_empty():
		return Vector2.ZERO
	var chord_angle := chord.angle()
	var start_angle := absf(wrapf(_tangent_angle(first, true) - chord_angle, -PI, PI))
	# The second half is built outer=end, pivot=apex, so its own forward direction runs
	# end -> apex; the edge departs its end the other way.
	var end_tangent := _tangent_angle(second, true) + PI
	var end_angle := absf(wrapf(end_tangent - chord_angle, -PI, PI))
	return Vector2(start_angle, end_angle)


## Concatenated samples, CCW, no duplicate points. "Outward" comes from the edges'
## winding: clockwise input is re-wrapped so a positive bulge still bows outward.
static func boundary_polygon(edges: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for edge in _as_ccw(edges):
		var samples := sample_edge(
			edge["start"], edge["end"],
			float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0))
		)
		for point in samples:
			out.append(point)
	if out.size() > 1 and out[out.size() - 1].distance_to(out[0]) <= EPSILON:
		out.remove_at(out.size() - 1)
	return Geom2D.to_ccw(out)


## Clamp one edge's bulge. Returns {h, limited, reason}. Step 1 is the side-aware
## analytic limit of DESIGN §5.2 (inward rooms inside the corner, outward outside it,
## always at most 90 degrees); step 2 is the simplicity / world-bounds / overlap
## bisection, at most BISECTION_STEPS halvings toward straight.
static func clamp_bulge(
	edges: Array, index: int, requested_h: float, context: Dictionary
) -> Dictionary:
	var count := edges.size()
	if count < 3 or index < 0 or index >= count:
		return {"h": 0.0, "limited": true, "reason": "No such edge"}
	var edge: Dictionary = edges[index]
	var start: Vector2 = edge["start"]
	var end: Vector2 = edge["end"]
	var length := start.distance_to(end)
	if length <= EPSILON:
		return {"h": 0.0, "limited": true, "reason": "Zero-length edge"}
	var h := snap_bulge(requested_h)
	if h == 0.0:
		return {"h": 0.0, "limited": false, "reason": ""}
	var t := clampf(float(edge.get("curve_t", 0.5)), 0.05, 0.95)
	var inward := h < 0.0
	var previous: Dictionary = edges[(index - 1 + count) % count]
	var following: Dictionary = edges[(index + 1) % count]
	var start_limit := _corner_limit_deg(previous, start, end, inward)
	var end_limit := _corner_limit_deg(following, end, start, inward)
	var cap := minf(
		length * t * tan(deg_to_rad(start_limit) * 0.5),
		length * (1.0 - t) * tan(deg_to_rad(end_limit) * 0.5)
	)
	var limited := false
	var reason := ""
	if absf(h) > cap:
		h = signf(h) * cap
		limited = true
		reason = "Edge would fold into its neighbour"
	if h == 0.0:
		return {
			"h": 0.0,
			"limited": true,
			"reason": reason if not reason.is_empty() else "The corner leaves no room for a bulge",
		}
	if not _candidate_passes(edges, index, h, context):
		if reason.is_empty():
			reason = "Edge would leave the world or overlap another community"
			limited = true
		if not _candidate_passes(edges, index, 0.0, context):
			return {"h": 0.0, "limited": true, "reason": "The boundary is already invalid here"}
		var low := 0.0
		var high := h
		for i in BISECTION_STEPS:
			var middle := (low + high) * 0.5
			if _candidate_passes(edges, index, middle, context):
				low = middle
			else:
				high = middle
		h = low
	return {"h": h, "limited": limited, "reason": reason}


## Point at parameter t of one edge; t is the fraction of the edge's sampled length,
## 0 at start and 1 at end.
static func param_to_point(edges: Array, edge_index: int, t: float) -> Vector2:
	if edge_index < 0 or edge_index >= edges.size():
		return Vector2.ZERO
	var polyline := _edge_polyline(edges[edge_index])
	var total := _polyline_length(polyline)
	if polyline.size() < 2 or total <= EPSILON:
		return polyline[0] if polyline.size() > 0 else Vector2.ZERO
	var target := clampf(t, 0.0, 1.0) * total
	var travelled := 0.0
	for i in polyline.size() - 1:
		var a := polyline[i]
		var b := polyline[i + 1]
		var span := a.distance_to(b)
		if travelled + span >= target - EPSILON:
			var fraction := 0.0 if span <= EPSILON else clampf((target - travelled) / span, 0.0, 1.0)
			return a.lerp(b, fraction)
		travelled += span
	return polyline[polyline.size() - 1]


## Nearest point on the whole boundary: {edge_index, t, distance, point}.
static func point_to_param(edges: Array, point: Vector2) -> Dictionary:
	var best := {"edge_index": -1, "t": 0.0, "distance": INF, "point": Vector2.ZERO}
	for index in edges.size():
		var polyline := _edge_polyline(edges[index])
		var total := _polyline_length(polyline)
		if polyline.size() < 2 or total <= EPSILON:
			continue
		var travelled := 0.0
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
			if distance < float(best["distance"]):
				best = {
					"edge_index": index,
					"t": (travelled + fraction * length) / total,
					"distance": distance,
					"point": candidate,
				}
			travelled += length
	return best


## Contract §14 spells the seam as distance_to_edge(); it is point_to_param().
static func distance_to_edge(edges: Array, point: Vector2) -> Dictionary:
	return point_to_param(edges, point)


## Split edge `index` at parameter t; the picked point always becomes a vertex.
##
## A straight edge or a symmetric arc is one circle, so the split gives two edges and
## one new vertex. A bi-arc is two circles meeting at its apex, and a split anywhere
## else could only approximate one of them: the split is therefore also made at the
## apex, the original vertex of the two source circles, and the edge becomes three.
## Both circles then survive exactly, so the shape does not drift.
##
## Callers must expect TWO OR THREE edges back and remap anything they store per
## vertex (entries, zone anchors, selection) by world position, not by edge index.
static func insert_vertex(edges: Array, index: int, t: float) -> Array:
	var count := edges.size()
	if count == 0 or index < 0 or index >= count:
		return edges.duplicate()
	var edge: Dictionary = edges[index]
	var curve_t := clampf(float(edge.get("curve_t", 0.5)), 0.05, 0.95)
	var bulge := float(edge.get("bulge_h", 0.0))
	var split_t := clampf(t, 0.05, 0.95)
	var stops: Array = [0.0, split_t, 1.0]
	if bulge != 0.0 and not is_equal_approx(curve_t, 0.5):
		var apex_point := apex(
			edge["start"], edge["end"], curve_t, bulge, right_of_travel(edge["start"], edge["end"])
		)
		var apex_t := float(point_to_param([edge], apex_point)["t"])
		stops = [0.0, apex_t, split_t, 1.0]
	var length := _polyline_length(_edge_polyline(edge))
	var keep := _stops_within(stops, length)
	var halves: Array = []
	for i in keep.size() - 1:
		halves.append(_sub_edge(edges, index, keep[i], keep[i + 1]))
	var out: Array = []
	for i in count:
		if i == index:
			for half in halves:
				out.append(half)
		else:
			out.append(edges[i])
	return out


## Remove edge `index`, healing its two neighbours into one straight edge.
static func delete_vertex(edges: Array, index: int) -> Array:
	var count := edges.size()
	if count <= 3 or index < 0 or index >= count:
		return edges.duplicate() # a triangle cannot lose a vertex
	var previous_index := (index - 1 + count) % count
	var previous: Dictionary = edges[previous_index]
	var removed: Dictionary = edges[index]
	var out: Array = []
	for i in count:
		if i == previous_index:
			# The merged edge replaces the previous edge; edge `index` disappears.
			out.append({
				"start": previous["start"],
				"end": removed["end"],
				"curve_t": 0.5,
				"bulge_h": 0.0,
			})
		elif i == index:
			continue
		else:
			out.append(edges[i])
	return out


## Vertex > arc handle > edge. The handle sits at the apex (chord midpoint when
## straight); t is that point's arc-length parameter on its edge.
static func hit_test(edges: Array, point: Vector2, radius: float) -> Dictionary:
	var miss := {"kind": &"", "index": -1, "t": 0.0}
	if radius <= 0.0 or edges.is_empty():
		return miss
	var best_distance := radius
	var result := miss
	for index in edges.size():
		var vertex: Vector2 = edges[index]["start"]
		var distance := vertex.distance_to(point)
		if distance <= best_distance:
			best_distance = distance
			result = {"kind": &"vertex", "index": index, "t": 0.0}
	if result["kind"] != &"":
		return result
	best_distance = radius
	var handle_index := -1
	var handle := Vector2.ZERO
	for index in edges.size():
		var edge: Dictionary = edges[index]
		var candidate := apex(
			edge["start"], edge["end"],
			float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0)),
			right_of_travel(edge["start"], edge["end"])
		)
		var distance := candidate.distance_to(point)
		if distance <= best_distance:
			best_distance = distance
			handle_index = index
			handle = candidate
	if handle_index >= 0:
		var parameter := point_to_param([edges[handle_index]], handle)
		return {
			"kind": &"arc_handle",
			"index": handle_index,
			"t": float(parameter["t"]),
		}
	var nearest := point_to_param(edges, point)
	if int(nearest["edge_index"]) >= 0 and float(nearest["distance"]) <= radius:
		return {"kind": &"edge", "index": int(nearest["edge_index"]), "t": float(nearest["t"])}
	return miss


## Gate 1 issues in the DESIGN §9 shape. context: {world_rect: Rect2,
## others: Array[PackedVector2Array]}. Shared edges and vertices within 0.05 m are
## allowed, so two communities that snapped together do not report an overlap.
static func validate_boundary(edges: Array, context: Dictionary) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	var boundary := boundary_polygon(edges)
	if boundary.size() < 3 or not Geom2D.is_simple(boundary):
		issues.append(_issue(&"not_simple", "The boundary crosses itself"))
		return issues # nothing else is meaningful on a self-crossing loop
	if absf(Geom2D.signed_area(boundary)) < MIN_AREA:
		issues.append(_issue(&"area_too_small", "The area is under 2,500 m²"))
	var world: Variant = context.get("world_rect", null)
	if world is Rect2:
		var world_rect: Rect2 = world
		if world_rect.has_area() and not _rect_contains(world_rect, boundary, SHARED_TOLERANCE):
			issues.append(_issue(&"out_of_bounds", "The area leaves the district bounds"))
	var others: Array = context.get("others", [])
	for other in others:
		if _polygons_overlap(boundary, other):
			issues.append(_issue(&"overlap", "The area overlaps another community"))
			break
	return issues


## Snapping lives in BoundarySnap.gd; this forwarder keeps the single ArcEdgeMath
## name that contract §14 lists for the seam.
static func snap_point(point: Vector2, context: Dictionary) -> Dictionary:
	return BoundarySnap.snap_point(point, context)


# --- internals ---------------------------------------------------------------


static func _straight_points(start: Vector2, end: Vector2, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(1, steps):
		out.append(start.lerp(end, float(i) / float(steps)))
	return out


## Unique circle tangent to `direction` at `pivot` (the apex) and through `outer`.
## Empty when the half is degenerate and the caller must use a chord.
static func _half_circle(outer: Vector2, pivot: Vector2, direction: Vector2) -> Dictionary:
	var span := direction
	if span.length_squared() <= EPSILON:
		return {}
	var along := span.normalized()
	var to_outer := outer - pivot
	var perpendicular := to_outer - along * to_outer.dot(along)
	if perpendicular.length_squared() <= EPSILON * EPSILON:
		return {}
	var normal := perpendicular.normalized()
	var radius := to_outer.length_squared() / (2.0 * to_outer.dot(normal))
	var centre := pivot + normal * radius
	var start_angle := (outer - centre).angle()
	var end_angle := (pivot - centre).angle()
	return {
		"outer": outer,
		"pivot": pivot,
		"centre": centre,
		"radius": absf(radius),
		"start_angle": start_angle,
		"sweep": wrapf(end_angle - start_angle, -PI, PI),
	}


## Forward samples of a half-arc: outer+1 ... pivot.
static func _arc_points(arc: Dictionary, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var centre: Vector2 = arc["centre"]
	var radius: float = arc["radius"]
	var start_angle: float = arc["start_angle"]
	var sweep: float = arc["sweep"]
	for i in range(1, steps + 1):
		var angle := start_angle + sweep * float(i) / float(steps)
		out.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return out


## Backward samples of a half-arc: pivot-1 ... outer, i.e. the second half in travel
## order (apex -> end). Excludes the apex and includes the outer point.
static func _arc_points_to_outer(arc: Dictionary, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var centre: Vector2 = arc["centre"]
	var radius: float = arc["radius"]
	var sweep: float = arc["sweep"]
	var end_angle: float = float(arc["start_angle"]) + sweep
	for i in range(1, steps + 1):
		var angle := end_angle - sweep * float(i) / float(steps)
		out.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return out


## Tangent direction at one end of a half-arc, following its sweep.
static func _tangent_angle(arc: Dictionary, at_start: bool) -> float:
	var centre: Vector2 = arc["centre"]
	var anchor: Vector2 = arc["outer"] if at_start else arc["pivot"]
	var radial := anchor - centre
	return radial.rotated(PI * 0.5 * signf(float(arc["sweep"]))).angle()


static func _is_ccw(edges: Array) -> bool:
	var count := edges.size()
	if count < 3:
		return true
	var loop := PackedVector2Array()
	for edge in edges:
		var start: Vector2 = edge["start"]
		loop.append(start)
	return Geom2D.signed_area(loop) >= 0.0


## Clockwise input is reversed so positive bulge_h keeps meaning "outward": the
## reversed edge's outward normal is the original left normal, so h keeps its sign and
## only curve_t mirrors.
static func _as_ccw(edges: Array) -> Array:
	if _is_ccw(edges):
		return edges
	var out: Array = []
	for i in range(edges.size() - 1, -1, -1):
		var edge: Dictionary = edges[i]
		out.append({
			"start": edge["end"],
			"end": edge["start"],
			"curve_t": 1.0 - clampf(float(edge.get("curve_t", 0.5)), 0.0, 1.0),
			"bulge_h": float(edge.get("bulge_h", 0.0)),
		})
	return out


## Room, in degrees, that one end of an edge has before its arc folds past the
## neighbour (DESIGN §5.2). Inward: alpha - neighbour; outward: 360 - alpha -
## neighbour; both lose the 5 degree margin and never exceed 90.
static func _corner_limit_deg(
	neighbour: Dictionary, vertex: Vector2, other: Vector2, inward: bool
) -> float:
	var alpha := _interior_angle_deg(neighbour, vertex, other)
	var used := _neighbour_departure_deg(neighbour, vertex, inward)
	var room := (alpha - used) if inward else (360.0 - alpha - used)
	room -= LIMIT_MARGIN_DEG
	return clampf(minf(room, MAX_LIMIT_DEG), 0.0, MAX_LIMIT_DEG)


static func _interior_angle_deg(neighbour: Dictionary, vertex: Vector2, other: Vector2) -> float:
	var neighbour_start: Vector2 = neighbour["start"]
	var neighbour_end: Vector2 = neighbour["end"]
	var far := neighbour_start if neighbour_end.is_equal_approx(vertex) else neighbour_end
	var a := far - vertex
	var b := other - vertex
	if a.length_squared() <= EPSILON or b.length_squared() <= EPSILON:
		return 0.0
	return rad_to_deg(absf(wrapf(a.angle() - b.angle(), -PI, PI)))


static func _neighbour_departure_deg(neighbour: Dictionary, vertex: Vector2, inward: bool) -> float:
	var h := float(neighbour.get("bulge_h", 0.0))
	if absf(h) <= EPSILON or (h < 0.0) != inward:
		return 0.0 # a straight or opposite-side neighbour does not eat the corner
	var angles := departure_angles(
		neighbour["start"], neighbour["end"],
		float(neighbour.get("curve_t", 0.5)), h
	)
	var neighbour_end: Vector2 = neighbour["end"]
	return rad_to_deg(angles.x if not neighbour_end.is_equal_approx(vertex) else angles.y)


static func _edge_polyline(edge: Dictionary) -> PackedVector2Array:
	var out := sample_edge(
		edge["start"], edge["end"],
		float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0)),
		POLYLINE_STEP
	)
	var end: Vector2 = edge["end"]
	if out.is_empty() or out[out.size() - 1].distance_to(end) > EPSILON:
		out.append(end)
	return out


static func _polyline_length(polyline: PackedVector2Array) -> float:
	var total := 0.0
	for i in polyline.size() - 1:
		total += polyline[i].distance_to(polyline[i + 1])
	return total


## Sorted split stops, dropping any sub-edge shorter than SPLIT_MIN_LENGTH so a split
## next to the apex does not leave a sliver.
static func _stops_within(values: Array, length: float) -> Array[float]:
	var sorted := values.duplicate()
	sorted.sort()
	var out: Array[float] = []
	for value in sorted:
		var t: float = value
		if out.is_empty() or (t - out[out.size() - 1]) * length >= SPLIT_MIN_LENGTH:
			out.append(t)
	if out[out.size() - 1] < 1.0:
		out.append(1.0)
	return out


## One sub-arc of edge `index` between two parameters of a single source circle,
## refitted as a symmetric arc through its midpoint (DESIGN §5.1) so the circle is the
## same one to within the 0.1 m parameter polyline.
static func _sub_edge(edges: Array, index: int, t0: float, t1: float) -> Dictionary:
	return _symmetric_edge(
		param_to_point(edges, index, t0),
		param_to_point(edges, index, (t0 + t1) * 0.5),
		param_to_point(edges, index, t1)
	)


static func _symmetric_edge(start: Vector2, middle: Vector2, end: Vector2) -> Dictionary:
	var span := end - start
	if span.length_squared() <= EPSILON:
		return {"start": start, "end": end, "curve_t": 0.5, "bulge_h": 0.0}
	var h := (middle - (start + end) * 0.5).dot(right_of_travel(start, end))
	# No snap_bulge() here: a sub-arc keeps its true sagitta so a split preserves shape.
	return {"start": start, "end": end, "curve_t": 0.5, "bulge_h": h}


static func _with_bulge(edges: Array, index: int, h: float) -> Array:
	var out := edges.duplicate()
	var edge: Dictionary = out[index]
	out[index] = {
		"start": edge["start"],
		"end": edge["end"],
		"curve_t": float(edge.get("curve_t", 0.5)),
		"bulge_h": h,
	}
	return out


static func _candidate_passes(edges: Array, index: int, h: float, context: Dictionary) -> bool:
	var boundary := boundary_polygon(_with_bulge(edges, index, h))
	if boundary.size() < 3 or not Geom2D.is_simple(Geom2D.resample_polyline(boundary, VALIDATE_STEP, true)):
		return false
	var world: Variant = context.get("world_rect", null)
	if world is Rect2:
		var world_rect: Rect2 = world
		if world_rect.has_area() and not _rect_contains(world_rect, boundary, SHARED_TOLERANCE):
			return false
	var others: Array = context.get("others", [])
	for other in others:
		if _polygons_overlap(boundary, other):
			return false
	return true


static func _rect_contains(rect: Rect2, poly: PackedVector2Array, tolerance: float) -> bool:
	var bounds := rect.grow(tolerance)
	for point in poly:
		if (
			point.x < bounds.position.x or point.y < bounds.position.y
			or point.x > bounds.end.x or point.y > bounds.end.y
		):
			return false
	return true


static func _polygons_overlap(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() < 3 or b.size() < 3:
		return false
	# The centroid catches two identical areas, which a pure boundary test reads as
	# "every vertex is shared" and would wrongly allow.
	var centre_a := _centroid(a)
	if Geom2D.point_in_polygon(centre_a, b) and _distance_to_polygon(centre_a, b) > SHARED_TOLERANCE:
		return true
	var centre_b := _centroid(b)
	if Geom2D.point_in_polygon(centre_b, a) and _distance_to_polygon(centre_b, a) > SHARED_TOLERANCE:
		return true
	# Interiors, not just outlines: two identical concave plans share every vertex and
	# every edge (no proper crossing, nothing deep enough to look "inside"), and a
	# concave centroid can fall in the notch. Probing just inside each outline settles it.
	for probe in _interior_probes(a):
		if Geom2D.point_in_polygon(probe, b) and _distance_to_polygon(probe, b) > SHARED_TOLERANCE:
			return true
	for probe in _interior_probes(b):
		if Geom2D.point_in_polygon(probe, a) and _distance_to_polygon(probe, a) > SHARED_TOLERANCE:
			return true
	for point in a:
		if Geom2D.point_in_polygon(point, b) and _distance_to_polygon(point, b) > SHARED_TOLERANCE:
			return true
	for point in b:
		if Geom2D.point_in_polygon(point, a) and _distance_to_polygon(point, a) > SHARED_TOLERANCE:
			return true
	for i in a.size():
		var a0 := a[i]
		var a1 := a[(i + 1) % a.size()]
		for j in b.size():
			var b0 := b[j]
			var b1 := b[(j + 1) % b.size()]
			var hit: Variant = Geometry2D.segment_intersects_segment(a0, a1, b0, b1)
			if hit == null:
				continue
			var crossing: Vector2 = hit
			# A crossing at a shared endpoint is a legal shared edge, not an overlap.
			if (
				crossing.distance_to(a0) > SHARED_TOLERANCE and crossing.distance_to(a1) > SHARED_TOLERANCE
				and crossing.distance_to(b0) > SHARED_TOLERANCE
				and crossing.distance_to(b1) > SHARED_TOLERANCE
			):
				return true
	return false


## Probes a fixed depth inside each edge of the outline. For a CCW polygon the interior
## is the left of travel, so a shared edge leaves its probe on the lawful side.
static func _interior_probes(poly: PackedVector2Array) -> PackedVector2Array:
	var ccw := Geom2D.to_ccw(poly)
	var probes := PackedVector2Array()
	for i in ccw.size():
		var a := ccw[i]
		var b := ccw[(i + 1) % ccw.size()]
		var span := b - a
		var length := span.length()
		if length <= EPSILON:
			continue
		var direction := span / length
		var inward := Vector2(-direction.y, direction.x)
		var steps := maxi(1, int(ceil(length / OVERLAP_PROBE_STEP)))
		for k in steps:
			var base := a.lerp(b, (float(k) + 0.5) / float(steps))
			probes.append(base + inward * OVERLAP_PROBE_DEPTH)
	return probes


static func _centroid(poly: PackedVector2Array) -> Vector2:
	var total := Vector2.ZERO
	for point in poly:
		total += point
	return total / float(maxi(1, poly.size()))


static func _distance_to_polygon(point: Vector2, poly: PackedVector2Array) -> float:
	var best := INF
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var span := b - a
		var length := span.length()
		if length <= EPSILON:
			continue
		var fraction := clampf((point - a).dot(span) / (length * length), 0.0, 1.0)
		best = minf(best, (a + span * fraction).distance_to(point))
	return best


static func _issue(code: StringName, reason: String) -> Dictionary:
	return {
		"code": code,
		"severity": &"blocking",
		"reason": reason,
		"target_key": &"boundary",
	}
