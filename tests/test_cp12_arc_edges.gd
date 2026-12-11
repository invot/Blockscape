extends "res://tests/TestCase.gd"
## CP1.2 arc-edge kernel: sampling, winding, clamping, params, insert/delete, hit
## testing, validation and snapping (DESIGN §5). Maths only, no scene access.

const WORLD := Rect2(-400.0, -400.0, 800.0, 800.0)


func _edge(a: Vector2, b: Vector2, t: float = 0.5, h: float = 0.0) -> Dictionary:
	return {"start": a, "end": b, "curve_t": t, "bulge_h": h}


func _square(size: float = 20.0) -> Array:
	return [
		_edge(Vector2(0, 0), Vector2(size, 0)),
		_edge(Vector2(size, 0), Vector2(size, size)),
		_edge(Vector2(size, size), Vector2(0, size)),
		_edge(Vector2(0, size), Vector2(0, 0)),
	]


## CCW equilateral triangle, every interior angle 60 degrees.
func _triangle_60() -> Array:
	var size := 20.0
	var height := size * sqrt(3.0) * 0.5
	return [
		_edge(Vector2(0, 0), Vector2(size, 0)),
		_edge(Vector2(size, 0), Vector2(size * 0.5, height)),
		_edge(Vector2(size * 0.5, height), Vector2(0, 0)),
	]


func _regular_polygon(count: int, radius: float) -> Array:
	var out: Array = []
	for i in count:
		var a := TAU * float(i) / float(count)
		var b := TAU * float(i + 1) / float(count)
		out.append(_edge(
			Vector2(cos(a), sin(a)) * radius,
			Vector2(cos(b), sin(b)) * radius
		))
	return out


## U-shaped plan: a 40 m square with a deep notch cut into its top. Its boundary
## centroid lands in the notch, which is the case the review found missing.
func _u_shape(origin: Vector2, size: float) -> Array:
	var half := size * 0.5
	var notch := size * 0.1
	var bottom := -size * 0.25
	var vertices: Array[Vector2] = [
		origin + Vector2(-half, -half),
		origin + Vector2(half, -half),
		origin + Vector2(half, half),
		origin + Vector2(notch, half),
		origin + Vector2(notch, bottom),
		origin + Vector2(-notch, bottom),
		origin + Vector2(-notch, half),
		origin + Vector2(-half, half),
	]
	var edges: Array = []
	for i in vertices.size():
		edges.append(_edge(vertices[i], vertices[(i + 1) % vertices.size()]))
	return edges


func _sample_mean(poly: PackedVector2Array) -> Vector2:
	var total := Vector2.ZERO
	for point in poly:
		total += point
	return total / float(maxi(1, poly.size()))


func _context(others: Array = []) -> Dictionary:
	return {"world_rect": WORLD, "others": others}


func _max_gap(points: PackedVector2Array) -> float:
	var worst := 0.0
	for i in points.size() - 1:
		worst = maxf(worst, points[i].distance_to(points[i + 1]))
	return worst


func _circumcentre(a: Vector2, b: Vector2, c: Vector2) -> Vector2:
	var d := 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
	if absf(d) <= 0.000001:
		return Vector2.INF
	var a2 := a.length_squared()
	var b2 := b.length_squared()
	var c2 := c.length_squared()
	return Vector2(
		(a2 * (b.y - c.y) + b2 * (c.y - a.y) + c2 * (a.y - b.y)) / d,
		(a2 * (c.x - b.x) + b2 * (a.x - c.x) + c2 * (b.x - a.x)) / d
	)


func _has_issue(issues: Array[Dictionary], code: StringName) -> bool:
	for issue in issues:
		if issue["code"] == code:
			return true
	return false


func test_straight_below_threshold() -> void:
	var start := Vector2(0, 0)
	var end := Vector2(10, 0)
	var samples := ArcEdgeMath.sample_edge(start, end, 0.5, 0.0, 1.0)
	check_eq(samples[0], start, "includes the start")
	var drift := 0.0
	for point in samples:
		drift = maxf(drift, absf(point.y))
	check_lt(drift, 0.000001, "a zero bulge is straight")
	check_lt(_max_gap(samples), 1.0 + 0.000001, "no gap over max_step")
	check_true(samples[samples.size() - 1].distance_to(end) > 0.5, "excludes the end")
	check_eq(ArcEdgeMath.snap_bulge(0.249), 0.0, "under a quarter metre snaps to zero")
	check_eq(ArcEdgeMath.snap_bulge(-6.0), -6.0, "a real bulge is kept")
	var handle := ArcEdgeMath.clamp_bulge(_square(20.0), 0, 0.2, _context())
	check_eq(float(handle["h"]), 0.0, "a 0.2 m handle request is stored straight")
	check_false(bool(handle["limited"]), "snapping to straight is not a limit")
	# A sub-arc derived by insert_vertex() may be gentler than the handle rule and keeps
	# its true sagitta; sampling must not flatten it or a split would move the curve.
	var gentle := ArcEdgeMath.sample_edge(start, end, 0.5, 0.2, 1.0)
	var bow := 0.0
	for point in gentle:
		bow = minf(bow, point.y)
	check_almost(bow, -0.2, 0.02, "a stored 0.2 m sub-arc is still sampled as an arc")


func test_symmetric_arc_is_one_circle() -> void:
	var start := Vector2(0, 0)
	var end := Vector2(10, 0)
	var h := 2.0
	var samples := ArcEdgeMath.sample_edge(start, end, 0.5, h, 1.0)
	var apex := ArcEdgeMath.apex(start, end, 0.5, h, Vector2(0, -1))
	check_almost(apex.x, 5.0, 0.000001, "apex at the chord midpoint")
	check_almost(apex.y, -2.0, 0.000001, "apex bows outward")
	check_true(samples.size() >= 8, "at least 8 samples on a curved edge")
	var centre := Vector2(5.0, (25.0 - h * h) / (2.0 * h))
	var radius := centre.distance_to(start)
	var worst := 0.0
	for point in samples:
		worst = maxf(worst, absf(point.distance_to(centre) - radius))
	check_lt(worst, 0.0001, "every sample is equidistant from the centre")
	var apex_gap := INF
	for point in samples:
		apex_gap = minf(apex_gap, point.distance_to(apex))
	check_lt(apex_gap, 0.000001, "the arc passes through the apex")


func test_bi_arc_tangent_continuity() -> void:
	var start := Vector2(0, 0)
	var end := Vector2(12, 0)
	var curve_t := 0.3
	var h := 3.0
	var samples := ArcEdgeMath.sample_edge(start, end, curve_t, h, 0.5)
	var apex := ArcEdgeMath.apex(start, end, curve_t, h, Vector2(0, -1))
	check_eq(samples[0], start, "bi-arc starts at start")
	check_lt(samples[samples.size() - 1].distance_to(end), 1.0, "bi-arc reaches the end")
	var apex_index := -1
	var apex_gap := INF
	for i in samples.size():
		var distance := samples[i].distance_to(apex)
		if distance < apex_gap:
			apex_gap = distance
			apex_index = i
	check_lt(apex_gap, 0.001, "bi-arc passes through the apex")
	check_true(apex_index > 2 and apex_index < samples.size() - 3, "apex is interior, not an end")
	var first_centre := _circumcentre(samples[0], samples[apex_index / 2], samples[apex_index])
	var second_centre := _circumcentre(
		samples[apex_index], samples[apex_index + (samples.size() - 1 - apex_index) / 2],
		samples[samples.size() - 1]
	)
	check_true(first_centre != Vector2.INF and second_centre != Vector2.INF, "both halves are circles")
	var first_tangent := (samples[apex_index] - first_centre).rotated(PI * 0.5).normalized()
	var second_tangent := (samples[apex_index] - second_centre).rotated(PI * 0.5).normalized()
	var turn := rad_to_deg(absf(wrapf(first_tangent.angle() - second_tangent.angle(), -PI, PI)))
	turn = minf(turn, 180.0 - turn)
	check_lt(turn, 0.5, "tangent continuity at the apex under 0.5 degrees")
	var chord_angle := (end - start).angle()
	var skew := rad_to_deg(absf(wrapf(first_tangent.angle() - chord_angle, -PI, PI)))
	check_lt(minf(skew, 180.0 - skew), 0.5, "apex tangent follows the chord")


func test_uniform_spacing() -> void:
	var samples := ArcEdgeMath.sample_edge(Vector2(0, 0), Vector2(10, 0), 0.5, 2.0, 1.0)
	var total := 0.0
	for i in samples.size() - 1:
		total += samples[i].distance_to(samples[i + 1])
	var mean := total / float(samples.size() - 1)
	var worst := 0.0
	for i in samples.size() - 1:
		worst = maxf(worst, absf(samples[i].distance_to(samples[i + 1]) - mean) / mean)
	check_lt(worst, 0.05, "spacing within 5 percent")


func test_departure_angles_match_the_formula() -> void:
	for h in [0.5, 1.0, 2.0, 4.0]:
		var angles := ArcEdgeMath.departure_angles(Vector2(0, 0), Vector2(10, 0), 0.5, h)
		var expected := 2.0 * atan(2.0 * h / 10.0)
		check_almost(angles.x, expected, 0.0001, "start departure for h=%.2f" % h)
		check_almost(angles.y, expected, 0.0001, "end departure for h=%.2f" % h)
	var bi := ArcEdgeMath.departure_angles(Vector2(0, 0), Vector2(10, 0), 0.25, 2.0)
	check_almost(bi.x, 2.0 * atan(2.0 / 2.5), 0.0001, "bi-arc start half")
	check_almost(bi.y, 2.0 * atan(2.0 / 7.5), 0.0001, "bi-arc end half")


func test_clamp_corner_sides() -> void:
	var edges := _triangle_60()
	var inward := ArcEdgeMath.clamp_bulge(edges, 0, -8.0, _context())
	check_true(bool(inward["limited"]), "inward bulge at a 60 degree corner is limited")
	var inward_h := absf(float(inward["h"]))
	check_lt(inward_h, 8.0, "inward request is cut down")
	var inward_angles := ArcEdgeMath.departure_angles(
		edges[0]["start"], edges[0]["end"], 0.5, float(inward["h"])
	)
	check_lt(rad_to_deg(inward_angles.y), 60.0 - 5.0 + 0.01, "inward departure stays inside the corner")
	var outward := ArcEdgeMath.clamp_bulge(edges, 0, 8.0, _context())
	check_false(bool(outward["limited"]), "outward bulge at a 60 degree corner is not limited")
	check_almost(float(outward["h"]), 8.0, 0.000001, "outward request is kept")
	var square := _square(20.0)
	var square_inward := ArcEdgeMath.clamp_bulge(square, 0, -6.0, _context())
	check_false(bool(square_inward["limited"]), "6 m inward at a 90 degree corner still fits")


func test_curved_neighbour_reduces_the_limit() -> void:
	var straight := _square(20.0)
	var plain := ArcEdgeMath.clamp_bulge(straight, 0, -6.0, _context())
	var curved := _square(20.0)
	curved[1]["bulge_h"] = -6.0
	var bent := ArcEdgeMath.clamp_bulge(curved, 0, -6.0, _context())
	check_lt(absf(float(bent["h"])), absf(float(plain["h"])), "a curved neighbour eats the corner")
	check_true(bool(bent["limited"]), "the curved neighbour limits the request")
	check_true(absf(float(bent["h"])) < 4.0, "the limit is well under the plain corner")


func test_random_pentagons_stay_simple() -> void:
	var rng := RandomNumberGenerator.new()
	for seed_value in 200:
		rng.seed = seed_value
		var edges := _regular_polygon(5, 25.0)
		for i in edges.size():
			edges[i]["curve_t"] = rng.randf_range(0.2, 0.8)
			var clamped := ArcEdgeMath.clamp_bulge(edges, i, rng.randf_range(-5.0, 5.0), _context())
			edges[i]["bulge_h"] = float(clamped["h"])
		var boundary := ArcEdgeMath.boundary_polygon(edges)
		var simple := Geom2D.is_simple(boundary)
		check_true(Geom2D.signed_area(boundary) > 0.0, "seed %d keeps CCW" % seed_value)
		check_true(simple, "seed %d stays simple after clamping" % seed_value)


func test_boundary_polygon_is_always_ccw() -> void:
	var square := _square(10.0)
	var poly := ArcEdgeMath.boundary_polygon(square)
	check_true(Geom2D.signed_area(poly) > 0.0, "CCW input stays CCW")
	check_eq(poly.size(), 40, "four 10 m edges at 1 m steps give 40 points")
	var clockwise: Array = [
		_edge(Vector2(0, 0), Vector2(0, 10)),
		_edge(Vector2(0, 10), Vector2(10, 10)),
		_edge(Vector2(10, 10), Vector2(10, 0)),
		_edge(Vector2(10, 0), Vector2(0, 0)),
	]
	clockwise[3]["bulge_h"] = 3.0 # outward on the bottom edge of a CW loop
	var wrapped := ArcEdgeMath.boundary_polygon(clockwise)
	check_true(Geom2D.signed_area(wrapped) > 0.0, "CW input comes back CCW")
	var lowest := INF
	for point in wrapped:
		lowest = minf(lowest, point.y)
	check_almost(lowest, -3.0, 0.05, "a positive bulge still bows outward on CW input")


func test_insert_vertex_preserves_shape() -> void:
	var edges := _square(20.0)
	edges[0] = _edge(Vector2(0, 0), Vector2(20, 0), 0.5, 4.0)
	var split := ArcEdgeMath.insert_vertex(edges, 0, 0.37)
	check_eq(split.size(), 5, "a symmetric arc gains exactly one vertex")
	check_lt(
		_deviation(_outline(edges), _outline(split)), 0.001,
		"a symmetric arc split stays on the same circle"
	)
	var vertex: Vector2 = split[0]["end"]
	check_lt(
		vertex.distance_to(ArcEdgeMath.param_to_point(edges, 0, 0.37)), 0.000001,
		"the picked point becomes a vertex exactly"
	)
	check_lt(
		float(ArcEdgeMath.distance_to_edge(edges, vertex)["distance"]), 0.001,
		"the new vertex sits on the old edge"
	)
	var straight := _square(20.0)
	check_eq(ArcEdgeMath.insert_vertex(straight, 1, 0.5).size(), 5, "a straight edge gains one vertex")

	# A bi-arc is two circles meeting at the apex, so the split also lands on the apex:
	# the edge becomes three and both source circles survive, with no shape drift.
	for probe in [[0.4, 2.0, 0.5], [0.25, 2.0, 0.5], [0.15, 1.5, 0.5], [0.35, 3.0, 0.6], [0.4, 2.0, 0.7]]:
		var bent := _square(20.0)
		bent[0] = _edge(Vector2(0, 0), Vector2(20, 0), probe[0], probe[1])
		var pieces := ArcEdgeMath.insert_vertex(bent, 0, probe[2])
		var label := "bi-arc t=%.2f h=%.2f split=%.2f" % [probe[0], probe[1], probe[2]]
		check_eq(pieces.size(), 6, "%s: picked vertex plus apex" % label)
		check_lt(_deviation(_outline(bent), _outline(pieces)), 0.005, "%s keeps the shape" % label)
		var expected := ArcEdgeMath.param_to_point(bent, 0, probe[2])
		var picked_kept := false
		for piece in pieces:
			var piece_end: Vector2 = piece["end"]
			if piece_end.distance_to(expected) < 0.000001:
				picked_kept = true
		check_true(picked_kept, "%s keeps the picked vertex" % label)
		var apex_point := ArcEdgeMath.apex(
			bent[0]["start"], bent[0]["end"], probe[0], probe[1], Vector2(0, -1)
		)
		var apex_kept := false
		for piece in pieces:
			var piece_start: Vector2 = piece["start"]
			if piece_start.distance_to(apex_point) < 0.001:
				apex_kept = true
		check_true(apex_kept, "%s keeps the source apex as a vertex" % label)
		check_true(Geom2D.is_simple(_outline(pieces)), "%s stays simple" % label)

	var at_apex := _square(20.0)
	at_apex[0] = _edge(Vector2(0, 0), Vector2(20, 0), 0.3, 2.0)
	var apex_here := ArcEdgeMath.apex(at_apex[0]["start"], at_apex[0]["end"], 0.3, 2.0, Vector2(0, -1))
	var apex_t := float(ArcEdgeMath.point_to_param([at_apex[0]], apex_here)["t"])
	var apex_pieces := ArcEdgeMath.insert_vertex(at_apex, 0, apex_t)
	check_eq(apex_pieces.size(), 5, "a split on the apex needs no extra vertex")
	check_lt(
		_deviation(_outline(at_apex), _outline(apex_pieces)), 0.001,
		"a split on the apex keeps both circles"
	)


func test_delete_vertex_heals_straight() -> void:
	var edges := _square(20.0)
	edges[0] = _edge(Vector2(0, 0), Vector2(20, 0), 0.5, 3.0)
	var healed := ArcEdgeMath.delete_vertex(edges, 1)
	check_eq(healed.size(), 3, "one edge fewer")
	check_eq(healed[0]["start"], Vector2(0, 0), "healed edge starts at the previous vertex")
	check_eq(healed[0]["end"], Vector2(20, 20), "healed edge ends at the next vertex")
	check_eq(float(healed[0]["bulge_h"]), 0.0, "the healed edge is straight")
	check_eq(ArcEdgeMath.delete_vertex(healed, 0).size(), 3, "a triangle keeps its vertices")


func test_param_round_trip() -> void:
	var edges := _square(20.0)
	edges[1] = _edge(Vector2(20, 0), Vector2(20, 20), 0.4, 3.0)
	for probe in [[0.13, 0], [0.37, 1], [0.82, 2], [0.5, 3]]:
		var t: float = probe[0]
		var index: int = probe[1]
		var point := ArcEdgeMath.param_to_point(edges, index, t)
		var hit := ArcEdgeMath.point_to_param(edges, point)
		check_eq(int(hit["edge_index"]), index, "round trip finds edge %d" % index)
		check_almost(float(hit["t"]), t, 0.02, "round trip keeps t=%.2f" % t)
		check_lt(float(hit["distance"]), 0.01, "round trip lands on the curve")
	check_eq(ArcEdgeMath.param_to_point(edges, 0, 0.0), Vector2(0, 0), "t=0 is the start")


func test_hit_test_priority() -> void:
	var edges := _square(20.0)
	edges[0] = _edge(Vector2(0, 0), Vector2(20, 0), 0.5, 4.0)
	var vertex := ArcEdgeMath.hit_test(edges, Vector2(0.2, 0.1), 1.0)
	check_eq(vertex["kind"], &"vertex", "a vertex wins inside its radius")
	check_eq(int(vertex["index"]), 0, "vertex belongs to the edge that starts there")
	var apex := ArcEdgeMath.apex(Vector2(0, 0), Vector2(20, 0), 0.5, 4.0, Vector2(0, -1))
	var handle := ArcEdgeMath.hit_test(edges, apex + Vector2(0.2, 0.0), 1.0)
	check_eq(handle["kind"], &"arc_handle", "the handle sits at the apex")
	check_eq(int(handle["index"]), 0, "handle belongs to its edge")
	check_almost(float(handle["t"]), 0.5, 0.02, "handle t is the apex parameter")
	var on_edge := ArcEdgeMath.hit_test(edges, Vector2(2.0, 19.7), 1.0)
	check_eq(on_edge["kind"], &"edge", "an edge hit when no vertex or handle is near")
	check_eq(int(on_edge["index"]), 2, "edge hit names its edge")
	var missed := ArcEdgeMath.hit_test(edges, Vector2(40, 40), 1.0)
	check_eq(missed["kind"], &"", "misses outside radius")


func test_validate_boundary() -> void:
	var small := ArcEdgeMath.validate_boundary(_square(20.0), _context())
	check_true(_has_issue(small, &"area_too_small"), "under 2,500 m2 is blocking")
	check_eq(small[0]["severity"], &"blocking", "issues are blocking by default")
	check_eq(small[0]["target_key"], &"boundary", "issues carry the DESIGN §9 shape")
	var big := _square(60.0)
	check_true(ArcEdgeMath.validate_boundary(big, _context()).is_empty(), "a 60 m square is valid")
	var outside := ArcEdgeMath.validate_boundary(big, {"world_rect": Rect2(0, 0, 50, 50)})
	check_true(_has_issue(outside, &"out_of_bounds"), "leaving the world is blocking")
	var overlapping := ArcEdgeMath.validate_boundary(
		big, _context([ArcEdgeMath.boundary_polygon(_square(60.0))])
	)
	check_true(_has_issue(overlapping, &"overlap"), "two identical areas overlap")
	var shared := ArcEdgeMath.boundary_polygon(big)
	var shifted: Array = []
	for edge in _square(60.0):
		shifted.append(_edge(edge["start"] + Vector2(60, 0), edge["end"] + Vector2(60, 0)))
	var neighbours := ArcEdgeMath.validate_boundary(shifted, _context([shared]))
	check_false(_has_issue(neighbours, &"overlap"), "a shared edge is not an overlap")
	var crossed: Array = [
		_edge(Vector2(0, 0), Vector2(10, 10)),
		_edge(Vector2(10, 10), Vector2(10, 0)),
		_edge(Vector2(10, 0), Vector2(0, 10)),
		_edge(Vector2(0, 10), Vector2(0, 0)),
	]
	var bowtie := ArcEdgeMath.validate_boundary(crossed, _context())
	check_true(_has_issue(bowtie, &"not_simple"), "a self-crossing boundary is blocking")
	check_eq(bowtie.size(), 1, "a self-crossing boundary reports once")


func test_identical_concave_plans_overlap() -> void:
	var u := ArcEdgeMath.boundary_polygon(_u_shape(Vector2.ZERO, 40.0))
	check_true(Geom2D.signed_area(u) > 0.0, "the U plan is CCW")
	check_false(
		Geom2D.point_in_polygon(_sample_mean(u), u),
		"the U's sample centroid falls in the notch (the blind spot under test)"
	)
	var issues := ArcEdgeMath.validate_boundary(_u_shape(Vector2.ZERO, 40.0), _context([u]))
	check_true(_has_issue(issues, &"overlap"), "an identical U-shaped plan overlaps itself")
	var moved := ArcEdgeMath.validate_boundary(_u_shape(Vector2(30, 0), 40.0), _context([u]))
	check_true(_has_issue(moved, &"overlap"), "a U shifted onto its twin overlaps")
	var apart := ArcEdgeMath.validate_boundary(_u_shape(Vector2(45, 0), 40.0), _context([u]))
	check_false(_has_issue(apart, &"overlap"), "a 5 m gap stays legal")
	var square := ArcEdgeMath.boundary_polygon(_square(60.0))
	var touching: Array = []
	for edge in _square(60.0):
		touching.append(_edge(edge["start"] + Vector2(60, 60), edge["end"] + Vector2(60, 60)))
	check_false(
		_has_issue(ArcEdgeMath.validate_boundary(touching, _context([square])), &"overlap"),
		"a shared corner only is still not an overlap"
	)


func test_snap_priority() -> void:
	var edge_line := PackedVector2Array()
	edge_line.append(Vector2(0, 0))
	edge_line.append(Vector2(10, 0))
	var context := {
		"vertices": [{"point": Vector2(5, 0), "key": &"v1"}],
		"edges": [{"points": edge_line, "key": &"e1"}],
		"road_edges": [{
			"a": Vector2(5.4, -5), "b": Vector2(5.4, 5),
			"segment_id": &"road_1", "half_width": 3.0, "side": 1,
		}],
		"grid_step": 1.0,
	}
	var probe := Vector2(5.2, 0.2)
	var by_vertex := BoundarySnap.snap_point(probe, context)
	check_eq(by_vertex["kind"], &"vertex", "vertex beats edge, road and grid")
	check_eq(by_vertex["point"], Vector2(5, 0), "vertex snaps exactly")
	check_eq(by_vertex["target_key"], &"v1", "vertex keeps its key")

	var without_vertex := context.duplicate(true)
	without_vertex["vertices"] = []
	var by_edge := BoundarySnap.snap_point(probe, without_vertex)
	check_eq(by_edge["kind"], &"edge", "edge beats road and grid")
	check_eq(by_edge["target_key"], &"e1", "edge keeps its key")
	check_almost(float(by_edge["point"].y), 0.0, 0.000001, "edge snap projects onto the line")
	var edge_guide: PackedVector2Array = by_edge["guide"]
	check_eq(edge_guide.size(), 2, "edge snap draws its guide")

	var without_edge := without_vertex.duplicate(true)
	without_edge["edges"] = []
	var by_road := BoundarySnap.snap_point(probe, without_edge)
	check_eq(by_road["kind"], &"road", "road beats grid")
	check_almost(float(by_road["point"].x), 5.4, 0.000001, "road snaps to the right-of-way line")
	check_eq(by_road["target_key"], &"road_1", "road keeps the segment id")

	var without_road := without_edge.duplicate(true)
	without_road["road_edges"] = []
	var by_grid := BoundarySnap.snap_point(probe, without_road)
	check_eq(by_grid["kind"], &"grid", "grid is the last resort")
	check_eq(by_grid["point"], Vector2(5, 0), "grid snaps to the increment")

	without_road["disabled"] = true
	var free := BoundarySnap.snap_point(probe, without_road)
	check_eq(free["kind"], &"none", "disabled returns no snap")
	check_eq(free["point"], probe, "disabled returns the raw point")

	without_road["grid_step"] = 0.0
	check_eq(BoundarySnap.snap_point(probe, without_road)["kind"], &"none", "no grid step, no snap")

	var aimed := BoundarySnap.constrain_angle(Vector2.ZERO, Vector2(10, 2), 45.0)
	check_almost(rad_to_deg(aimed.angle()), 0.0, 0.000001, "Ctrl projects to the 45 degree envelope")
	check_almost(aimed.length(), Vector2(10, 2).length(), 0.000001, "Ctrl keeps the distance")
	check_eq(BoundarySnap.constrain_angle(Vector2.ZERO, Vector2(10, 2), 0.0), Vector2(10, 2), "0 is free")


func _outline(edges: Array, step: float = 0.1) -> PackedVector2Array:
	var out := PackedVector2Array()
	for edge in edges:
		var samples := ArcEdgeMath.sample_edge(
			edge["start"], edge["end"],
			float(edge.get("curve_t", 0.5)), float(edge.get("bulge_h", 0.0)), step
		)
		for point in samples:
			out.append(point)
	return out


## Worst distance from a point of `before` to the polyline `after`.
func _deviation(before: PackedVector2Array, after: PackedVector2Array) -> float:
	var worst := 0.0
	for point in before:
		var best := INF
		for i in after.size() - 1:
			var a := after[i]
			var b := after[i + 1]
			var span := b - a
			var length := span.length()
			if length <= 0.000001:
				continue
			var fraction := clampf((point - a).dot(span) / (length * length), 0.0, 1.0)
			best = minf(best, (a + span * fraction).distance_to(point))
		worst = maxf(worst, best)
	return worst
