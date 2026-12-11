class_name ZoneLayoutCommon
extends RefCounted
## CP2.5 - shared plan-space helpers for the zone layouts.
##
## A layout works in a frame derived from the plan, never from a block: `u` is the
## nearest street's direction, `n` is the inward normal (toward the zone centroid),
## and the frame origin is the projection of the centroid onto that street. Every
## generated rectangle is built in plan coordinates from that frame, then clipped
## to the zone polygon, so the frontage follows the street in (x, z) wherever it
## runs and every output ring is CCW.
##
## Pure static maths over plain data: no node, service or Resource is touched.


const EPSILON := 0.0001
const INSIDE_RATIO := 0.995
## Deterministic candidate spacing for amenity placement.
const FIT_STEP_M := 2.0


# --- records ----------------------------------------------------------------


static func polygon(zone: Dictionary) -> PackedVector2Array:
	var ring := FrontageLoop.clean_ring(FrontageLoop.polygon_of(zone.get("polygon", PackedVector2Array())))
	if ring.size() < 3:
		return PackedVector2Array()
	return Geom2D.to_ccw(ring)


static func params(zone: Dictionary) -> Dictionary:
	var raw: Variant = zone.get("params", {})
	return raw if raw is Dictionary else {}


static func zone_value(zone: Dictionary) -> int:
	var category := int(zone.get("category", CustomZonePlan.Category.RESIDENTIAL))
	return int(zone.get("zone", CustomZonePlan.zone_value(category)))


static func enum_name(value: Variant, fallback: StringName) -> StringName:
	if value is StringName:
		return value
	if value is String:
		return StringName(value)
	return fallback


static func centroid(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var total := Vector2.ZERO
	for point in points:
		total += point
	return total / float(points.size())


static func area(points: PackedVector2Array) -> float:
	return absf(Geom2D.signed_area(points))


static func issue(
	code: StringName,
	reason: String,
	target_key: StringName = &"",
	severity: StringName = &"advisory"
) -> Dictionary:
	return {
		"code": code,
		"severity": severity,
		"reason": reason,
		"target_key": target_key,
	}


# --- frame ------------------------------------------------------------------


## `{origin, direction: u, inward: n, edge_key, min_x, max_x, min_y, max_y,
##   width, depth}` in plan coordinates. With no street the zone's longest edge
## gives the frontage direction, so a layout still has a deterministic frame.
static func frame(zone: Dictionary, street_graph: Dictionary) -> Dictionary:
	var ring := polygon(zone)
	if ring.size() < 3:
		return {}
	var centre := centroid(ring)
	var best := {
		"distance": INF,
		"key": &"",
		"direction": Vector2.RIGHT,
		"anchor": ring[0],
	}
	var edges: Array = []
	var raw_edges: Variant = street_graph.get("edges", [])
	if raw_edges is Array:
		edges = raw_edges
	for raw in edges:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var edge_class := StringName(edge.get("class", &"local"))
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var points := _edge_points(edge, street_graph)
		if points.size() < 2:
			continue
		var key := StringName(edge.get("key", &""))
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var span := b - a
			if span.length_squared() <= EPSILON:
				continue
			var direction := span.normalized()
			for vertex in ring:
				var closest := Geometry2D.get_closest_point_to_segment(vertex, a, b)
				var distance := vertex.distance_to(closest)
				if distance < float(best["distance"]) - EPSILON:
					best = {
						"distance": distance,
						"key": key,
						"direction": direction,
						"anchor": Geometry2D.get_closest_point_to_segment(centre, a, b),
					}
				elif absf(distance - float(best["distance"])) <= EPSILON:
					if String(key) < String(best["key"]):
						best = {
							"distance": distance,
							"key": key,
							"direction": direction,
							"anchor": Geometry2D.get_closest_point_to_segment(centre, a, b),
						}
	var direction: Vector2 = best["direction"]
	if String(best["key"]) == "":
		# No street: use the zone's longest edge, travelled along its winding.
		var longest := 0.0
		for i in ring.size():
			var a := ring[i]
			var b := ring[(i + 1) % ring.size()]
			var length := a.distance_to(b)
			if length > longest + EPSILON:
				longest = length
				var span := b - a
				direction = span.normalized()
				best["anchor"] = a
				best["key"] = &"zone_edge"
	var inward := Vector2(-direction.y, direction.x)
	if inward.dot(centre - (best["anchor"] as Vector2)) < 0.0:
		inward = -inward
	var origin: Vector2 = best["anchor"]
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for point in ring:
		var local := point - origin
		var x := local.dot(direction)
		var y := local.dot(inward)
		min_x = minf(min_x, x)
		max_x = maxf(max_x, x)
		min_y = minf(min_y, y)
		max_y = maxf(max_y, y)
	return {
		"origin": origin,
		"direction": direction,
		"inward": inward,
		"edge_key": StringName(best["key"]),
		"min_x": min_x,
		"max_x": max_x,
		"min_y": min_y,
		"max_y": max_y,
		"width": max_x - min_x,
		"depth": max_y - min_y,
	}


static func _edge_points(edge: Dictionary, street_graph: Dictionary) -> PackedVector2Array:
	var sampled := FrontageLoop.polygon_of(edge.get("points", PackedVector2Array()))
	if sampled.size() >= 2:
		return sampled
	var node_map := {}
	var nodes: Variant = street_graph.get("nodes", [])
	if not (nodes is Array):
		return PackedVector2Array()
	for raw in nodes as Array:
		if raw is Dictionary:
			var node: Dictionary = raw
			var pos: Variant = node.get("pos", null)
			if pos is Vector2:
				node_map[StringName(node.get("key", &""))] = pos
	var a: Variant = edge.get("a", null)
	var b: Variant = edge.get("b", null)
	var pa: Variant = a if a is Vector2 else node_map.get(StringName(a), null)
	var pb: Variant = b if b is Vector2 else node_map.get(StringName(b), null)
	if pa is Vector2 and pb is Vector2:
		return PackedVector2Array([pa, pb])
	return PackedVector2Array()


# --- rectangles -------------------------------------------------------------


## Rect in frame coordinates -> a CCW plan polygon.
static func rect_polygon(
	frame: Dictionary,
	x0: float,
	x1: float,
	y0: float,
	y1: float
) -> PackedVector2Array:
	var origin: Vector2 = frame["origin"]
	var u: Vector2 = frame["direction"]
	var n: Vector2 = frame["inward"]
	return Geom2D.to_ccw(PackedVector2Array([
		origin + u * x0 + n * y0,
		origin + u * x1 + n * y0,
		origin + u * x1 + n * y1,
		origin + u * x0 + n * y1,
	]))


## Largest CCW piece of `rect` inside `zone_polygon`; empty below `min_area_m2`.
static func clip_to_zone(
	rect: PackedVector2Array,
	zone_polygon: PackedVector2Array,
	min_area_m2: float = 0.5
) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in Geometry2D.intersect_polygons(rect, Geom2D.to_ccw(zone_polygon)):
		var ring := FrontageLoop.clean_ring(piece)
		if ring.size() < 3 or Geom2D.signed_area(ring) < 0.0:
			continue
		var piece_area := absf(Geom2D.signed_area(ring))
		if piece_area > best_area + EPSILON:
			best = Geom2D.to_ccw(ring)
			best_area = piece_area
	if best_area < min_area_m2:
		return PackedVector2Array()
	return best


## True when the rectangle sits inside the zone with at most 0.5 % clipped away.
static func fits(rect: PackedVector2Array, zone_polygon: PackedVector2Array) -> bool:
	var rect_area := area(rect)
	if rect_area <= EPSILON:
		return false
	var clipped := clip_to_zone(rect, zone_polygon, rect_area * INSIDE_RATIO)
	return area(clipped) >= rect_area * INSIDE_RATIO - EPSILON


## Area shared by two rings.
static func overlap_area(a: PackedVector2Array, b: PackedVector2Array) -> float:
	var total := 0.0
	for piece in Geometry2D.intersect_polygons(a, b):
		total += absf(Geom2D.signed_area(piece))
	return total


# --- rings ------------------------------------------------------------------


## Largest CCW ring `amount` metres inside `polygon`; empty when it collapses.
static func inset_ring(zone_polygon: PackedVector2Array, amount: float) -> PackedVector2Array:
	if amount <= 0.0:
		return Geom2D.to_ccw(zone_polygon)
	var best := PackedVector2Array()
	var best_area := 0.0
	for ring in Geometry2D.offset_polygon(Geom2D.to_ccw(zone_polygon), -absf(amount)):
		var cleaned := FrontageLoop.clean_ring(ring)
		if cleaned.size() < 3 or Geom2D.signed_area(cleaned) < 0.0:
			continue
		var ring_area := absf(Geom2D.signed_area(cleaned))
		if ring_area > best_area + EPSILON:
			best = Geom2D.to_ccw(cleaned)
			best_area = ring_area
	return best


static func ring_length(points: PackedVector2Array, closed: bool = true) -> float:
	if points.size() < 2:
		return 0.0
	var total := 0.0
	var count := points.size() if closed else points.size() - 1
	for i in count:
		total += points[i].distance_to(points[(i + 1) % points.size()])
	return total


## Closed circle polyline, CCW in plan space, first point not repeated.
static func circle(centre: Vector2, radius: float, segments: int = 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	if radius <= EPSILON or segments < 8:
		return out
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		out.append(centre + Vector2(cos(angle), sin(angle)) * radius)
	return Geom2D.to_ccw(out)
