class_name BlockExtractor
extends RefCounted
## CP1.4 - block extraction (DESIGN.md §6.4 step 1).
##
## `extract()` subtracts every street's right-of-way band (centreline buffered by
## half_width, plus a junction disc at every node) and every custom zone from the
## community boundary. Each remaining outer polygon is one block; interior rings are
## carried as explicit `holes`. The block key is deterministic: a stable FNV-1a hash of
## its sorted frontage edge keys, so equal input always produces equal keys.

const MIN_BLOCK_AREA_M2 := 200.0
const JUNCTION_SEGMENTS := 20
const EPSILON := 0.0001


## Stable 32-bit FNV-1a over a UTF-8 string. Deliberately not hash(): a key must not
## move between engine builds, because overrides and pins are stored against it.
static func stable_hash(text: String) -> String:
	var value := 2166136261
	for i in text.length():
		value = (value ^ text.unicode_at(i)) & 0xffffffff
		value = (value * 16777619) & 0xffffffff
	return "%08x" % value


## Plan-space polygon of the right-of-way band around an open centreline.
static func band_polygon(points: PackedVector2Array, half_width: float) -> PackedVector2Array:
	var count := points.size()
	if count < 2 or half_width <= EPSILON:
		return PackedVector2Array()
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in count:
		var tangent: Vector2
		if i == 0:
			tangent = points[1] - points[0]
		elif i == count - 1:
			tangent = points[i] - points[i - 1]
		else:
			tangent = points[i + 1] - points[i - 1]
		if tangent.length_squared() <= EPSILON:
			tangent = Vector2.RIGHT
		tangent = tangent.normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		left.append(points[i] + normal * half_width)
		right.append(points[i] - normal * half_width)
	right.reverse()
	var out := PackedVector2Array()
	for point in left:
		out.append(point)
	for point in right:
		out.append(point)
	return Geom2D.to_ccw(FrontageLoop.clean_ring(out))


static func circle_polygon(center: Vector2, radius: float, segments: int = JUNCTION_SEGMENTS) -> PackedVector2Array:
	var out := PackedVector2Array()
	if radius <= EPSILON:
		return out
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		out.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return Geom2D.to_ccw(out)


## Extract blocks from a community boundary.
##   boundary      - CCW plan-space polygon (Geom2D.to_ccw is applied regardless)
##   street_graph  - DESIGN §6.3; edges with a half_width carve, bike/walk do not
##   zones         - Array[Dictionary] with `polygon` (and optionally `key`, `zone`)
##   params        - `min_block_area_m2`, `tag_tolerance_m`, `rear_alleys`, `zones`
static func extract(
	boundary: PackedVector2Array,
	street_graph: Dictionary,
	zones: Array,
	params: Dictionary = {}
) -> Array[Dictionary]:
	var area_poly := Geom2D.to_ccw(FrontageLoop.clean_ring(boundary))
	if area_poly.size() < 3 or Geom2D.signed_area(area_poly) <= EPSILON:
		return []
	if not Geom2D.is_simple(area_poly):
		return []

	var pieces: Array[PackedVector2Array] = [area_poly]
	var cutters: Array[PackedVector2Array] = []

	var node_map := {}
	var nodes: Array = street_graph.get("nodes", []) as Array
	for raw in nodes:
		var node: Dictionary = raw
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2:
			node_map[StringName(node.get("key", &""))] = pos

	var edges: Array = street_graph.get("edges", []) as Array
	var node_radius := {}
	for raw in edges:
		var edge: Dictionary = raw
		var edge_class := StringName(edge.get("class", &"local"))
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var half_width := float(edge.get("half_width", 0.0))
		if half_width <= EPSILON:
			continue
		var points := FrontageLoop.polygon_of(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			points = _edge_endpoints(edge, node_map)
		var band := band_polygon(points, half_width)
		if band.size() >= 3:
			cutters.append(band)
		for endpoint in [edge.get("a", &""), edge.get("b", &"")]:
			var node_key := StringName(endpoint) if not (endpoint is Vector2) else &""
			if node_key != &"":
				node_radius[node_key] = maxf(float(node_radius.get(node_key, 0.0)), half_width)

	for raw in node_radius.keys():
		var pos: Variant = node_map.get(raw, null)
		if pos is Vector2:
			var disc := circle_polygon(pos, float(node_radius[raw]))
			if disc.size() >= 3:
				cutters.append(disc)

	var all_zones: Array = zones
	var param_zones: Array = params.get("zones", []) as Array
	if not param_zones.is_empty():
		all_zones = param_zones
	for raw in all_zones:
		var zone: Dictionary = raw
		var zone_poly := FrontageLoop.polygon_of(zone.get("polygon", PackedVector2Array()))
		if zone_poly.size() >= 3:
			cutters.append(Geom2D.to_ccw(FrontageLoop.clean_ring(zone_poly)))

	for cutter in cutters:
		pieces = _subtract(pieces, cutter)

	var outers: Array[PackedVector2Array] = []
	var holes: Array[PackedVector2Array] = []
	for piece in pieces:
		if Geom2D.signed_area(piece) >= 0.0:
			outers.append(piece)
		else:
			holes.append(piece)

	var min_area := float(params.get("min_block_area_m2", MIN_BLOCK_AREA_M2))
	var blocks: Array[Dictionary] = []
	for outer in outers:
		if absf(Geom2D.signed_area(outer)) < min_area:
			continue
		var block_holes: Array[PackedVector2Array] = []
		for hole in holes:
			if hole.size() >= 3 and Geom2D.point_in_polygon(hole[0], outer):
				block_holes.append(hole)
		var candidate := {
			"key": &"",
			"polygon": outer,
			"holes": block_holes,
			"street_graph": street_graph,
			"alley": bool(params.get("rear_alleys", false)),
		}
		var loop_params := params.duplicate()
		loop_params["zones"] = all_zones
		var loop := FrontageLoop.build(candidate, street_graph, loop_params, area_poly)
		candidate["loop"] = loop
		candidate["key"] = _block_key(loop)
		candidate["rear_line"] = FrontageLoop.rear_line(loop)
		blocks.append(candidate)

	blocks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["key"]) < String(b["key"]))
	return blocks


static func _edge_endpoints(edge: Dictionary, node_map: Dictionary) -> PackedVector2Array:
	var a: Variant = edge.get("a", null)
	var b: Variant = edge.get("b", null)
	var pa: Variant = a if a is Vector2 else node_map.get(StringName(a), null)
	var pb: Variant = b if b is Vector2 else node_map.get(StringName(b), null)
	if pa is Vector2 and pb is Vector2:
		return PackedVector2Array([pa, pb])
	return PackedVector2Array()


static func _block_key(loop: Dictionary) -> StringName:
	var keys: Array[String] = []
	var streets: Array = loop.get("stretches", []) as Array
	for raw in streets:
		var stretch: Dictionary = raw
		var key := StringName(stretch.get("edge_key", &""))
		if key == &"":
			continue
		var label := String(key)
		if not keys.has(label):
			keys.append(label)
	keys.sort()
	var joined := ",".join(keys)
	if joined.is_empty():
		var points: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
		var centroid := Vector2.ZERO
		for point in points:
			centroid += point
		if points.size() > 0:
			centroid /= float(points.size())
		joined = "centroid:%.3f,%.3f" % [centroid.x, centroid.y]
	return StringName("block_%s" % stable_hash(joined))


## Subtract one polygon from every piece. Geometry2D.clip_polygons returns the
## subject minus the clip polygon, with each hole ring wound opposite to its outer
## ring, which is exactly the explicit-hole representation this module keeps.
static func _subtract(pieces: Array[PackedVector2Array], cutter: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for piece in pieces:
		for result in Geometry2D.clip_polygons(piece, cutter):
			var cleaned := FrontageLoop.clean_ring(result)
			if cleaned.size() >= 3 and absf(Geom2D.signed_area(cleaned)) > 0.01:
				out.append(cleaned)
	return out
