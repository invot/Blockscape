class_name FrontageLoop
extends RefCounted
## CP1.4 - frontage ring parameterisation (DESIGN.md §6.4 step 3).
##
## Pure static functions over plain data: a block Dictionary in, plain data out. Plan
## space is (x, z) and CCW means Geom2D.signed_area() > 0 (skills/12 §2.1). The block's
## outer ring is one closed loop parameterised by arc length s. Every stretch of the
## loop is tagged by what it faces (street | alley | boundary | zone | gap) plus the
## street-graph edge key, so a station is anchored as (edge_key, t) and survives a
## street moving by 5 m without re-deriving anything from world positions.

const KIND_STREET := &"street"
const KIND_ALLEY := &"alley"
const KIND_BOUNDARY := &"boundary"
const KIND_ZONE := &"zone"
const KIND_GAP := &"gap"

const CORNER_RADIUS := 4.0
const EPSILON := 0.0001
const EXIT_RAY_LENGTH := 500.0


# --- plain-data helpers -----------------------------------------------------


## Accept either a PackedVector2Array or an Array of Vector2 (snapshots use both).
static func polygon_of(value: Variant) -> PackedVector2Array:
	if value is PackedVector2Array:
		return value
	var out := PackedVector2Array()
	if value is Array:
		for raw in value as Array:
			if raw is Vector2:
				out.append(raw)
	return out


## Drop duplicate and zero-length vertices; the ring stays open (no repeated first point).
static func clean_ring(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(point) > 0.01:
			out.append(point)
	while out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= 0.01:
		out.remove_at(out.size() - 1)
	return out


static func wrap_s(loop: Dictionary, s: float) -> float:
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return 0.0
	return fposmod(s, length)


## Shortest signed distance on the ring, in [-length/2, length/2].
static func cyclic_delta(loop: Dictionary, delta: float) -> float:
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return 0.0
	return fposmod(delta + length * 0.5, length) - length * 0.5


# --- build ------------------------------------------------------------------


## Build the tagged ring for a block. `block` must carry `polygon`; `street_graph`
## follows DESIGN §6.3. `boundary` (optional) tags stretches that face the community
## boundary so a perimeter lot stays a lot instead of degrading to an untyped gap.
## Existing streets still carve their full right of way. They can provide
## frontage only if the whole plan has no internal vehicle streets.
static func external_street(edge: Dictionary) -> bool:
	return StringName(str(edge.get("source", ""))) == &"existing" \
		or not str(edge.get("existing_segment_id", "")).is_empty() \
		or str(edge.get("key", "")).begins_with("g:link:")


static func has_internal_street(edges: Array) -> bool:
	for raw in edges:
		if raw is Dictionary and not external_street(raw) and StringName(str(raw.get("class", "local"))) not in [&"bike", &"walk", &"alley"]:
			return true
	return false


static func build(
	block: Dictionary,
	street_graph: Dictionary = {},
	params: Dictionary = {},
	boundary: PackedVector2Array = PackedVector2Array()
) -> Dictionary:
	var ring := Geom2D.to_ccw(clean_ring(polygon_of(block.get("polygon", PackedVector2Array()))))
	var count := ring.size()
	var empty := {
		"perimeter": ring,
		"s_at": PackedFloat32Array(),
		"length": 0.0,
		"stretches": [],
	}
	if count < 3:
		return empty
	if Geom2D.signed_area(ring) <= 0.0:
		return empty

	var s_at := PackedFloat32Array()
	s_at.resize(count + 1)
	var total := 0.0
	for i in count:
		s_at[i] = total
		total += ring[i].distance_to(ring[(i + 1) % count])
	s_at[count] = total
	if total <= EPSILON:
		return empty

	var tolerance := float(params.get("tag_tolerance_m", 1.5))
	var edges: Array = street_graph.get("edges", []) as Array
	var node_map := _node_positions(street_graph)
	var edge_polylines: Array = []
	var internal := has_internal_street(edges)
	for raw in edges:
		var edge: Dictionary = raw
		if internal and external_street(edge):
			continue
		# No lot faces a bike or walk path; its side of the block is a plain fence line.
		var path_class := StringName(edge.get("class", &"local"))
		if path_class == &"bike" or path_class == &"walk":
			continue
		var polyline := _edge_points(edge, node_map)
		if polyline.size() < 2:
			continue
		edge_polylines.append({
			"key": StringName(edge.get("key", &"")),
			"class": StringName(edge.get("class", &"local")),
			"half_width": float(edge.get("half_width", 0.0)),
			"points": polyline,
		})
	var heads := turning_heads(street_graph, edges, node_map)
	var wraps := wraps_heads(params)
	for head in heads:
		head["wraps"] = wraps
	for head in heads:
		if internal:
			var external := false
			for edge in edges:
				if edge.key == head.key and external_street(edge):
					external = true
					break
			if external:
				continue
		edge_polylines.append(head)

	var zone_polygons: Array = []
	var zones: Array = params.get("zones", []) as Array
	for raw in zones:
		var zone: Dictionary = raw
		var zone_poly := polygon_of(zone.get("polygon", PackedVector2Array()))
		if zone_poly.size() >= 3:
			zone_polygons.append(zone_poly)

	var segment_kind: Array[StringName] = []
	var segment_key: Array[StringName] = []
	var segment_class: Array[StringName] = []
	var walls: Array[Dictionary] = []
	for i in count:
		var wall := _head_wall(ring[i], ring[(i + 1) % count], heads) if wraps else -1
		if wall >= 0:
			walls.append({"s0": float(s_at[i]), "s1": float(s_at[i + 1]), "head": wall})
			segment_kind.append(KIND_BOUNDARY)
			segment_key.append(&"")
			segment_class.append(&"boundary")
			continue
		var midpoint := (ring[i] + ring[(i + 1) % count]) * 0.5
		var tag := _classify(midpoint, edge_polylines, zone_polygons, boundary, tolerance)
		segment_kind.append(tag["kind"])
		segment_key.append(tag["edge_key"])
		segment_class.append(tag["class"])

	var stretches: Array[Dictionary] = []
	for i in count:
		if not stretches.is_empty():
			var last: Dictionary = stretches[stretches.size() - 1]
			if last["kind"] == segment_kind[i] and last["edge_key"] == segment_key[i]:
				last["s1"] = float(s_at[i + 1])
				continue
		stretches.append({
			"s0": float(s_at[i]),
			"s1": float(s_at[i + 1]),
			"kind": segment_kind[i],
			"edge_key": segment_key[i],
			"class": segment_class[i],
		})
	# A single-stretch ring has no boundary; keep it as one closed stretch.
	return {
		"perimeter": ring,
		"s_at": s_at,
		"length": total,
		"stretches": stretches,
		"heads": heads,
		"walls": walls,
	}


## A plan with a community type, drawn since turning heads stand back (`PlanParams.layout`).
static func stands_back(params: Dictionary) -> bool:
	return not str(params.get("land_use", "")).is_empty() and int(params.get("layout", 1)) >= 2


## Lots run round the turning heads of a community laid out lots first. Plans from before
## community types, and blocks split by a rear alley, keep the plain ends they were built with.
static func wraps_heads(params: Dictionary) -> bool:
	return stands_back(params) \
		and not bool(params.get("perimeter_street", false)) and not bool(params.get("rear_alleys", false))


## The turning head whose property line (`BlockExtractor._head_walls`) this segment is, or -1.
static func _head_wall(a: Vector2, b: Vector2, heads: Array) -> int:
	if a.distance_to(b) < 0.1:
		return -1
	for i in heads.size():
		var head: Dictionary = heads[i]
		var centre: Vector2 = (head["points"] as PackedVector2Array)[0]
		var along: Vector2 = head["along"]
		if absf((a - centre).cross(along)) < 0.05 and absf((b - centre).cross(along)) < 0.05 \
				and minf((a - centre).dot(along), (b - centre).dot(along)) > float(head["half_width"]) - 0.5:
			return i
	return -1


static func _node_positions(street_graph: Dictionary) -> Dictionary:
	var out := {}
	var nodes: Array = street_graph.get("nodes", []) as Array
	for raw in nodes:
		var node: Dictionary = raw
		var key := StringName(node.get("key", &""))
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2:
			out[key] = pos
	return out


## The turning head at the end of a street faces its lots like the street does.
static func turning_heads(street_graph: Dictionary, edges: Array, node_map: Dictionary) -> Array:
	var out: Array = []
	for raw in street_graph.get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(node.get("kind", &"")) != &"bulb":
			continue
		var key := StringName(node.get("key", &""))
		var owner := {}
		var arms := 0
		for raw_edge in edges:
			var edge: Dictionary = raw_edge
			if StringName(str(edge.get("a", &""))) == key or StringName(str(edge.get("b", &""))) == key:
				owner = edge
				arms += 1
		if arms != 1 or not node_map.has(key):
			continue
		var centre: Vector2 = node_map[key]
		var points := _edge_points(owner, node_map)
		if points.size() < 2:
			continue
		var along := centre - (points[1] if StringName(str(owner.get("a", &""))) == key else points[points.size() - 2])
		out.append({
			"key": StringName(owner.get("key", &"")),
			"class": StringName(owner.get("class", &"local")),
			"half_width": BlockExtractor.TURNING_HEAD_RADIUS_M,
			"street_half": float(owner.get("half_width", 0.0)),
			"along": along.normalized(),
			"points": PackedVector2Array([centre, centre + Vector2(0.01, 0.0)]),
		})
	return out


static func _edge_points(edge: Dictionary, node_map: Dictionary) -> PackedVector2Array:
	var sampled := polygon_of(edge.get("points", PackedVector2Array()))
	if sampled.size() >= 2:
		return sampled
	var a: Variant = edge.get("a", null)
	var b: Variant = edge.get("b", null)
	var pa: Variant = a if a is Vector2 else node_map.get(StringName(a), null)
	var pb: Variant = b if b is Vector2 else node_map.get(StringName(b), null)
	if pa is Vector2 and pb is Vector2:
		return PackedVector2Array([pa, pb])
	return PackedVector2Array()


static func _classify(
	midpoint: Vector2,
	edge_polylines: Array,
	zone_polygons: Array,
	boundary: PackedVector2Array,
	tolerance: float
) -> Dictionary:
	var best_distance := INF
	var best: Dictionary = {}
	for raw in edge_polylines:
		var polyline: Dictionary = raw
		var half_width: float = polyline["half_width"]
		var distance := _distance_to_polyline(midpoint, polyline["points"])
		if distance > half_width + tolerance:
			continue
		if distance < best_distance:
			best_distance = distance
			best = polyline
	if not best.is_empty():
		var kind := KIND_ALLEY if best["class"] == &"alley" else KIND_STREET
		return {"kind": kind, "edge_key": best["key"], "class": best["class"]}

	for raw in zone_polygons:
		var zone_poly: PackedVector2Array = raw
		if Geom2D.point_in_polygon(midpoint, zone_poly):
			return {"kind": KIND_ZONE, "edge_key": &"", "class": &"zone"}

	if boundary.size() >= 3 and _distance_to_ring(midpoint, boundary) <= tolerance:
		return {"kind": KIND_BOUNDARY, "edge_key": &"", "class": &"boundary"}

	return {"kind": KIND_GAP, "edge_key": &"", "class": &"gap"}


static func _distance_to_polyline(point: Vector2, polyline: PackedVector2Array) -> float:
	var best := INF
	for i in polyline.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(point, polyline[i], polyline[i + 1])
		best = minf(best, point.distance_to(closest))
	return best


static func _distance_to_ring(point: Vector2, ring: PackedVector2Array) -> float:
	var best := INF
	var count := ring.size()
	for i in count:
		var closest := Geometry2D.get_closest_point_to_segment(point, ring[i], ring[(i + 1) % count])
		best = minf(best, point.distance_to(closest))
	return best


# --- sampling ---------------------------------------------------------------


static func segment_index_at(loop: Dictionary, s: float) -> int:
	var length := float(loop.get("length", 0.0))
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	if ring.size() < 3 or s_at.size() < 2 or length <= EPSILON:
		return 0
	# `s_at` rises round the ring, and a block ring can run to a thousand points: halve.
	var index := _first_past(s_at, ring.size() + 1, wrap_s(loop, s) + EPSILON) - 1
	return index if index >= 0 and index < ring.size() else ring.size() - 1


## The first of `count` rising positions that lies past `value`, or `count`.
static func _first_past(s_at: PackedFloat32Array, count: int, value: float) -> int:
	var low := 0
	var high := count
	while low < high:
		var middle := (low + high) >> 1
		if s_at[middle] > value:
			high = middle
		else:
			low = middle + 1
	return low


static func point_at(loop: Dictionary, s: float) -> Vector2:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	if ring.size() < 3:
		return Vector2.ZERO
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	var length := float(loop.get("length", 0.0))
	var value := clampf(wrap_s(loop, s), 0.0, length)
	var index := segment_index_at(loop, value)
	var a := ring[index]
	var b := ring[(index + 1) % ring.size()]
	var span := float(s_at[index + 1]) - float(s_at[index])
	if span <= EPSILON:
		return a
	return a.lerp(b, clampf((value - float(s_at[index])) / span, 0.0, 1.0))


static func tangent_at(loop: Dictionary, s: float) -> Vector2:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	if ring.size() < 3:
		return Vector2.RIGHT
	var index := segment_index_at(loop, s)
	var tangent := ring[(index + 1) % ring.size()] - ring[index]
	if tangent.length_squared() <= EPSILON:
		return Vector2.RIGHT
	return tangent.normalized()


## Inward normal of one perimeter segment: for a CCW ring the interior is on the
## left of travel, so the left normal points inward.
static func _segment_normal(ring: PackedVector2Array, index: int) -> Vector2:
	var tangent := ring[(index + 1) % ring.size()] - ring[index]
	if tangent.length_squared() <= EPSILON:
		return Vector2.UP
	var normal := Vector2(-tangent.y, tangent.x)
	return normal.normalized()


static func inward_normal_at(loop: Dictionary, s: float) -> Vector2:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	if ring.size() < 3:
		return Vector2.UP
	return _segment_normal(ring, segment_index_at(loop, s))


## Inward divider ray at s. Within CORNER_RADIUS of a ring vertex the direction is the
## angle bisector of the two adjacent segments (DESIGN §6.4 step 4).
static func inward_ray(loop: Dictionary, s: float, corner_radius: float = CORNER_RADIUS) -> Dictionary:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	var length := float(loop.get("length", 0.0))
	if ring.size() < 3 or length <= EPSILON:
		return {"origin": Vector2.ZERO, "direction": Vector2.UP, "corner": false}
	var value := wrap_s(loop, s)
	var index := segment_index_at(loop, value)
	var direction := _segment_normal(ring, index)
	var corner := false
	for i in ring.size():
		var distance := absf(cyclic_delta(loop, float(s_at[i]) - value))
		if distance > corner_radius:
			continue
		corner = true
		var before := _segment_normal(ring, (i - 1 + ring.size()) % ring.size())
		var after := _segment_normal(ring, i)
		var bisector := before + after
		if bisector.length_squared() > EPSILON:
			direction = bisector.normalized()
		break
	return {"origin": point_at(loop, value), "direction": direction, "corner": corner}


## Distance from an inward point to the far side of the ring along `direction`.
static func ray_exit_distance(loop: Dictionary, origin: Vector2, direction: Vector2) -> float:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	if ring.size() < 3 or direction.length_squared() <= EPSILON:
		return 0.0
	var dir := direction.normalized()
	var far := origin + dir * EXIT_RAY_LENGTH
	var best := EXIT_RAY_LENGTH
	for i in ring.size():
		var hit: Variant = Geometry2D.segment_intersects_segment(origin, far, ring[i], ring[(i + 1) % ring.size()])
		if hit is Vector2:
			var distance := origin.distance_to(hit)
			if distance > 0.05 and distance < best:
				best = distance
	return best


## Ring vertices grouped by corner, for callers that need the corner list.
static func corners(loop: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var stretches: Array = loop.get("stretches", []) as Array
	for raw in stretches:
		var stretch: Dictionary = raw
		out.append(float(stretch.get("s0", 0.0)))
	return out


## Turn angle at the ring vertex at s, in degrees. A chain of segments along one
## curved street bends 1-5 degrees at every sample; that is not a block corner.
static func corner_turn_deg(loop: Dictionary, s: float) -> float:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	if ring.size() < 3:
		return 0.0
	var value := wrap_s(loop, s)
	for i in ring.size():
		if absf(cyclic_delta(loop, float(s_at[i]) - value)) > 0.5:
			continue
		var before := ring[i] - ring[(i - 1 + ring.size()) % ring.size()]
		var after := ring[(i + 1) % ring.size()] - ring[i]
		if before.length_squared() <= EPSILON or after.length_squared() <= EPSILON:
			return 0.0
		return rad_to_deg(absf(before.angle_to(after)))
	return 0.0


static func is_convex_corner(loop: Dictionary, s: float) -> bool:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	if ring.size() < 3:
		return false
	var value := wrap_s(loop, s)
	for i in ring.size():
		if absf(cyclic_delta(loop, float(s_at[i]) - value)) > 0.5:
			continue
		var before := ring[i] - ring[(i - 1 + ring.size()) % ring.size()]
		var after := ring[(i + 1) % ring.size()] - ring[i]
		if before.length_squared() <= EPSILON or after.length_squared() <= EPSILON:
			return false
		return before.cross(after) > 0.0
	return false


# --- stretches --------------------------------------------------------------


static func stretch_at(loop: Dictionary, s: float) -> Dictionary:
	var stretches: Array = loop.get("stretches", []) as Array
	if stretches.is_empty():
		return {}
	var length := float(loop.get("length", 0.0))
	var value := wrap_s(loop, s)
	for raw in stretches:
		var stretch: Dictionary = raw
		if value >= float(stretch["s0"]) - EPSILON and value < float(stretch["s1"]) - EPSILON:
			return stretch
	var last: Dictionary = stretches[stretches.size() - 1]
	if value >= float(last["s0"]) - EPSILON:
		return last
	return stretches[0]


static func stretch_of(loop: Dictionary, edge_key: StringName) -> Dictionary:
	var stretches: Array = loop.get("stretches", []) as Array
	for raw in stretches:
		var stretch: Dictionary = raw
		if StringName(stretch.get("edge_key", &"")) == edge_key:
			return stretch
	return {}


## s for an anchored (edge_key, t) station. Returns -1.0 when the edge is gone.
static func s_for(loop: Dictionary, edge_key: StringName, t: float) -> float:
	var stretch := stretch_of(loop, edge_key)
	if stretch.is_empty():
		return -1.0
	var length := float(stretch["s1"]) - float(stretch["s0"])
	return float(stretch["s0"]) + clampf(t, 0.0, 1.0) * length


## t along its stretch for an s. Empty when the loop has no stretches.
static func anchor_for(loop: Dictionary, s: float) -> Dictionary:
	var stretch := stretch_at(loop, s)
	if stretch.is_empty():
		return {"edge_key": &"", "t": 0.0}
	var span := float(stretch["s1"]) - float(stretch["s0"])
	var t := 0.0 if span <= EPSILON else clampf((wrap_s(loop, s) - float(stretch["s0"])) / span, 0.0, 1.0)
	return {"edge_key": StringName(stretch.get("edge_key", &"")), "t": t}


## Tagged sub-spans of [s0, s1]. s1 may be less than s0 (an interval that wraps s = 0).
static func spans(loop: Dictionary, s0: float, s1: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return out
	var start := wrap_s(loop, s0)
	var span := s1 - s0
	if span <= 0.0:
		span += length
	var cursor := 0.0
	while cursor < span - EPSILON:
		var here := wrap_s(loop, start + cursor)
		var stretch := stretch_at(loop, here)
		if stretch.is_empty():
			break
		var stretch_end := float(stretch["s1"])
		var distance_to_end := fposmod(stretch_end - here, length)
		if distance_to_end <= EPSILON:
			distance_to_end = length
		var take := minf(distance_to_end, span - cursor)
		out.append({
			"s0": start + cursor,
			"s1": start + cursor + take,
			"kind": StringName(stretch.get("kind", KIND_GAP)),
			"edge_key": StringName(stretch.get("edge_key", &"")),
			"class": StringName(stretch.get("class", &"")),
		})
		cursor += take
	if out.is_empty():
		var stretch := stretch_at(loop, start)
		out.append({
			"s0": start,
			"s1": start + span,
			"kind": StringName(stretch.get("kind", KIND_GAP)),
			"edge_key": StringName(stretch.get("edge_key", &"")),
			"class": StringName(stretch.get("class", &"")),
		})
	return out


## Perimeter chain from s0 to s1, ring vertices included, sampled at most max_step
## apart. Each entry carries its own s so offset depth can vary per point.
static func chain(loop: Dictionary, s0: float, s1: float, max_step: float = 2.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var s_at: PackedFloat32Array = loop.get("s_at", PackedFloat32Array())
	var length := float(loop.get("length", 0.0))
	if ring.size() < 3 or length <= EPSILON:
		return out
	var span := s1 - s0
	if span <= 0.0:
		span += length
	var step := maxf(0.1, max_step)
	var start := wrap_s(loop, s0)
	var cursor := 0.0
	out.append({"p": point_at(loop, start), "s": start})
	while cursor < span - EPSILON:
		var next_vertex := INF
		# The next vertex ahead is beside where the cursor falls in `s_at`, or past the seam.
		var near := _first_past(s_at, ring.size(), fposmod(start + cursor, length) + 0.01)
		for i in [near - 1, near, near + 1, 0, 1, 2]:
			if i < 0 or i >= ring.size():
				continue
			var delta := fposmod(float(s_at[i]) - (start + cursor), length)
			if delta > 0.01 and delta < next_vertex:
				next_vertex = delta
		var remaining := span - cursor
		var advance := minf(step, remaining)
		if next_vertex < advance:
			advance = next_vertex
		cursor += advance
		var here := wrap_s(loop, start + cursor)
		out.append({"p": point_at(loop, here), "s": here})
	if out.size() >= 2 and out[out.size() - 1]["p"].distance_to(out[out.size() - 2]["p"]) <= 0.001:
		out.remove_at(out.size() - 1)
	return out


## The block rear line (spine): the midpoints of inward rays around the ring, with
## the median half-width as depth. Used by LotTiler to clamp a lot's depth.
static func rear_line(loop: Dictionary, sample_step: float = 4.0) -> Dictionary:
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return {"points": PackedVector2Array(), "depth_m": 0.0}
	var samples := maxi(4, int(round(length / maxf(1.0, sample_step))))
	var points := PackedVector2Array()
	var depths: Array[float] = []
	for i in samples:
		var s := length * float(i) / float(samples)
		var ray := inward_ray(loop, s)
		var distance := ray_exit_distance(loop, ray["origin"], ray["direction"])
		if distance <= 0.0:
			continue
		var half := distance * 0.5
		points.append(ray["origin"] + (ray["direction"] as Vector2) * half)
		depths.append(half)
	depths.sort()
	var depth := 0.0
	if not depths.is_empty():
		depth = depths[depths.size() / 2]
	return {"points": points, "depth_m": depth}
