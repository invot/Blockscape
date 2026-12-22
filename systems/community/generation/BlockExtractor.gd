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
## Right-of-way radius of the turning head at the end of a street (a `bulb` node with one arm).
const TURNING_HEAD_RADIUS_M := 12.6
## The property line behind a turning head (`_head_walls`): its half width, and how much land
## there has to be, and may be, between the head and the boundary for one to be drawn.
const STRAIGHT_M := 0.001
const HEAD_WALL_HALF_M := 0.01
const MIN_HEAD_WALL_M := 1.0
const MAX_HEAD_WALL_M := 60.0
const EPSILON := 0.0001
const PINCH_M := 0.005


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
	if FrontageLoop.stands_back(params):
		area_poly = _straightened(area_poly)

	var cutters: Array[PackedVector2Array] = []
	var zone_cutters: Array[PackedVector2Array] = []

	var node_map := {}
	var bulbs := {}
	var nodes: Array = street_graph.get("nodes", []) as Array
	for raw in nodes:
		var node: Dictionary = raw
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if pos is Vector2:
			node_map[StringName(node.get("key", &""))] = pos
			if StringName(node.get("kind", &"")) == &"bulb":
				bulbs[StringName(node.get("key", &""))] = true

	var edges: Array = street_graph.get("edges", []) as Array
	var node_radius := {}
	var arms := {}
	for raw in edges:
		var edge: Dictionary = raw
		var edge_class := StringName(edge.get("class", &"local"))
		var half_width := float(edge.get("half_width", 0.0))
		if edge_class == &"bike" or edge_class == &"walk":
			# A path keeps its own strip of ground, so it runs between lots and never across one.
			if half_width > EPSILON:
				var strip := band_polygon(
					FrontageLoop.polygon_of(edge.get("points", PackedVector2Array())), half_width
				)
				if strip.size() >= 3:
					cutters.append(strip)
			continue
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
				# The circle only rounds the joint. As wide as the widest street, it would push a
				# dome into the lots across a narrower street the wide one ends on.
				var known := float(node_radius.get(node_key, half_width))
				node_radius[node_key] = minf(known, half_width) if FrontageLoop.wraps_heads(params) else maxf(known, half_width)
				arms[node_key] = int(arms.get(node_key, 0)) + 1

	for raw in node_radius.keys():
		var pos: Variant = node_map.get(raw, null)
		if pos is Vector2:
			# A street that ends in a turning head needs the land for the whole circle.
			if bulbs.has(raw) and int(arms[raw]) == 1:
				node_radius[raw] = maxf(float(node_radius[raw]), TURNING_HEAD_RADIUS_M)
			var disc := circle_polygon(pos, float(node_radius[raw]))
			if disc.size() >= 3:
				cutters.append(disc)

	if FrontageLoop.wraps_heads(params):
		cutters.append_array(_head_walls(area_poly, street_graph, edges, node_map))

	var all_zones: Array = zones
	var param_zones: Array = params.get("zones", []) as Array
	if not param_zones.is_empty():
		all_zones = param_zones
	for raw in all_zones:
		var zone: Dictionary = raw
		var zone_poly := FrontageLoop.polygon_of(zone.get("polygon", PackedVector2Array()))
		if zone_poly.size() >= 3:
			zone_cutters.append(Geom2D.to_ccw(FrontageLoop.clean_ring(zone_poly)))

	# Road bands and junction discs of one street overlap each other, and subtracting them
	# one at a time leaves the band as a HOLE in the block (a hole is not frontage: the
	# 140 x 100 m release scenario reported 31.29 m of street frontage on 13845.49 m² and
	# 23 hole fragments). Subtract the road network once, as a union.
	var street := _union_parts(cutters)
	var regions := _regions_after(area_poly, street["outers"])
	# Zones are reserved land and stay separate cutters: they must be excluded even when
	# they sit inside a road-loop island, so they are applied after the street union.
	for raw_zone in zone_cutters:
		var zone_ring: PackedVector2Array = raw_zone
		var kept: Array[Dictionary] = []
		for region in regions:
			kept.append_array(_subtract_region(region, zone_ring))
		regions = kept
	# A negative ring out of the road union is a CANDIDATE land component, not final land.
	# The union treats every outer it has merged so far as filled, so a candidate recorded
	# before a later road merged into that outer can be crossed by that road. Re-subtract
	# the FULL road set and the zones from every candidate, keep EVERY surviving fragment
	# (a concave boundary splits one island in two, and both halves are land), and subtract
	# the land that already exists instead of guessing from one sample point.
	for raw_island in (street["islands"] as Array):
		var island: PackedVector2Array = raw_island
		if island.size() < 3 or Geom2D.signed_area(island) <= 0.01:
			continue
		var parts: Array[Dictionary] = []
		for part in Geometry2D.intersect_polygons(area_poly, island):
			var cleaned := FrontageLoop.clean_ring(part)
			if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > 0.01:
				parts.append({"outer": cleaned, "holes": [] as Array[PackedVector2Array]})
		for raw_cutter in cutters:
			var cutter: PackedVector2Array = raw_cutter
			var next: Array[Dictionary] = []
			for piece in parts:
				next.append_array(_subtract_region(piece, cutter))
			parts = next
		for raw_zone in zone_cutters:
			var zone_ring: PackedVector2Array = raw_zone
			var next: Array[Dictionary] = []
			for piece in parts:
				next.append_array(_subtract_region(piece, zone_ring))
			parts = next
		for region in regions:
			var outer: PackedVector2Array = region["outer"]
			var region_holes: Array = region["holes"] as Array
			var next: Array[Dictionary] = []
			for piece in parts:
				# Emitted land is the region's USABLE geometry: `outer` minus its holes. A
				# closed street loop is normal `[+boundary, -road]` (the road ring is a hole),
				# and the land the loop encloses sits INSIDE that hole - subtracting the raw
				# outer deleted it (measured: a 20 x 20 m manual loop lost its 8 x 8 m
				# interior, and every loop case came back as one whole-boundary block).
				next.append_array(_subtract_region(piece, outer))
				for raw_hole in region_holes:
					var hole: PackedVector2Array = raw_hole
					for part in Geometry2D.intersect_polygons(piece["outer"], hole):
						var cleaned := FrontageLoop.clean_ring(part)
						if cleaned.size() < 3 or Geom2D.signed_area(cleaned) <= 0.01:
							continue
						# The restored piece keeps its OWN holes: a zone reserved out of the
						# loop's interior is a hole in the piece, and dropping it here would
						# hand that land back (measured: a 40 x 40 m zone inside a 108 x 108 m
						# interior came back as buildable land).
						var own_holes: Array[PackedVector2Array] = []
						for raw_own in (piece.get("holes", []) as Array):
							for piece_of_hole in Geometry2D.intersect_polygons(cleaned, raw_own):
								var kept := FrontageLoop.clean_ring(piece_of_hole)
								if kept.size() >= 3 and Geom2D.signed_area(kept) > 0.01:
									own_holes.append(kept)
						next.append({"outer": cleaned, "holes": own_holes})
			parts = next
		for piece in parts:
			if Geom2D.signed_area(piece["outer"]) > 0.01:
				regions.append(piece)

	regions = _unpinched(regions)
	var min_area := float(params.get("min_block_area_m2", MIN_BLOCK_AREA_M2))
	var blocks: Array[Dictionary] = []
	# CP5.3 follow-up: two DIFFERENT components can front the same edge set - the two
	# sides of one street, or two sides of a loop - so an edge-set hash alone is not a
	# unique identity. Measured on the 400 x 400 mixed plan: two pairs of blocks shared a
	# key, which aliased their lot keys (one `set_lot_garage` hit both), their override
	# scoping, the walk-gap index and the per-block coverage bucket. The base key stays
	# exactly what it was (a moved street keeps it, so pins survive, DESIGN §6.4); only a
	# colliding twin is disambiguated, deterministically, by the order the extractor
	# already produces.
	var taken: Dictionary = {}
	var remnants: Array[Dictionary] = []
	for region in regions:
		var outer: PackedVector2Array = region["outer"]
		if absf(Geom2D.signed_area(outer)) < min_area:
			# DESIGN §6.4 keeps every remaining polygon typed. A piece under the block
			# cutoff cannot carry lots, so it leaves as a `commons` remnant block
			# (LotTiler emits exactly one commons item for it) instead of being dropped.
			# Dropped pieces are the whole of the grid_150 leak: 17.84 m2 at
			# (57.2-59.1, 70.3-72.2), gone when `min_block_area_m2` is 0.
			# A region whose holes already cancel it has no land to type (`check_coverage()`
			# reports err 1.0 for a zero buildable area); do not emit a block for it.
			if _buildable_area(outer, region["holes"]) <= 0.5:
				continue
			remnants.append({"outer": outer, "holes": region["holes"]})
			continue
		var block_holes: Array[PackedVector2Array] = []
		for hole in (region["holes"] as Array):
			block_holes.append(_clockwise(hole))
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
		candidate["key"] = _unique_block_key(_block_key(loop), taken)
		candidate["rear_line"] = FrontageLoop.rear_line(loop)
		blocks.append(candidate)

	for region in remnants:
		var outer: PackedVector2Array = region["outer"]
		var centre := Vector2.ZERO
		for point in outer:
			centre += point
		centre /= float(maxi(outer.size(), 1))
		var signature := "%.1f,%.1f,%.1f" % [
			centre.x, centre.y, absf(Geom2D.signed_area(outer)),
		]
		var remnant_holes: Array[PackedVector2Array] = []
		for hole in (region["holes"] as Array):
			remnant_holes.append(_clockwise(hole))
		blocks.append({
			"key": _unique_block_key(
				StringName("remnant_%s" % stable_hash(signature)), taken),
			"polygon": outer,
			"holes": remnant_holes,
			"street_graph": street_graph,
			"alley": false,
			"remnant": true,
			"loop": {},
			"rear_line": {},
		})

	blocks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["key"]) < String(b["key"]))
	return blocks


## The ring without the points that lie on a straight side. The boundary arrives sampled about
## every metre, and on a slanted side rounding makes those points read as touching each other
## once a street has cut the ring: the block then counted as self-crossing and was split into
## triangles before any lot was laid out.
static func _straightened(ring: PackedVector2Array) -> PackedVector2Array:
	var kept := ring.duplicate()
	var i := 0
	while i < kept.size() and kept.size() > 3:
		var before := kept[(i - 1 + kept.size()) % kept.size()]
		var after := kept[(i + 1) % kept.size()]
		if kept[i].distance_to(Geometry2D.get_closest_point_to_segment(kept[i], before, after)) < STRAIGHT_M:
			kept.remove_at(i)
		else:
			i += 1
	return kept if Geom2D.is_simple(kept) else ring


## The property line behind each turning head: a hairline from the head to the boundary along
## the street's own axis. The land behind a cul-de-sac is shared between its two sides, and
## each side stays a block of its own.
static func _head_walls(
	boundary: PackedVector2Array, street_graph: Dictionary, edges: Array, node_map: Dictionary
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for raw in FrontageLoop.turning_heads(street_graph, edges, node_map):
		var head: Dictionary = raw
		var centre: Vector2 = (head["points"] as PackedVector2Array)[0]
		var along: Vector2 = head["along"]
		if not Geom2D.point_in_polygon(centre, boundary):
			continue
		var reach := TURNING_HEAD_RADIUS_M + MAX_HEAD_WALL_M
		for i in boundary.size():
			var hit: Variant = Geometry2D.segment_intersects_segment(
				centre, centre + along * (TURNING_HEAD_RADIUS_M + MAX_HEAD_WALL_M),
				boundary[i], boundary[(i + 1) % boundary.size()])
			if hit is Vector2:
				reach = minf(reach, centre.distance_to(hit))
		var wall := reach - TURNING_HEAD_RADIUS_M
		if wall < MIN_HEAD_WALL_M or wall >= MAX_HEAD_WALL_M - 0.01:
			continue
		var from := centre + along * TURNING_HEAD_RADIUS_M
		var to := centre + along * reach
		var clear := true
		for raw_edge in edges:
			var edge: Dictionary = raw_edge
			if StringName(str(edge.get("key", ""))) == StringName(head["key"]):
				continue
			var points := FrontageLoop.polygon_of(edge.get("points", PackedVector2Array()))
			for i in points.size() - 1:
				var near := Geometry2D.get_closest_points_between_segments(from, to, points[i], points[i + 1])
				clear = clear and near[0].distance_to(near[1]) > float(edge.get("half_width", 0.0)) + 1.0
		if clear:
			out.append(band_polygon(PackedVector2Array([from - along * 0.5, to + along * 0.5]), HEAD_WALL_HALF_M))
	return out


static func _edge_endpoints(edge: Dictionary, node_map: Dictionary) -> PackedVector2Array:
	var a: Variant = edge.get("a", null)
	var b: Variant = edge.get("b", null)
	var pa: Variant = a if a is Vector2 else node_map.get(StringName(a), null)
	var pb: Variant = b if b is Vector2 else node_map.get(StringName(b), null)
	if pa is Vector2 and pb is Vector2:
		return PackedVector2Array([pa, pb])
	return PackedVector2Array()


## `base`, or `base` with the smallest free `_bN` suffix when another component already
## claimed it this pass. Deterministic: the caller walks a deterministic component order.
static func _unique_block_key(base: StringName, taken: Dictionary) -> StringName:
	if not taken.has(base):
		taken[base] = true
		return base
	var index := 2
	while true:
		var candidate := StringName("%s_b%d" % [String(base), index])
		if not taken.has(candidate):
			taken[candidate] = true
			return candidate
		index += 1
	return base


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


# --- subtraction --------------------------------------------------------------------


## The road cutters as one geometry. Overlapping bands and junction discs merge into a
## single outer; a road loop that encloses land hands that land back as a NEGATIVE ring
## (`merge_polygons()` returns `[outer, -island]`), which is kept in `islands` because it
## is buildable land, not road.
static func _union_parts(rings: Array[PackedVector2Array]) -> Dictionary:
	var outers: Array[PackedVector2Array] = []
	var islands: Array[PackedVector2Array] = []
	for ring in rings:
		var current := ring
		var merged_into := true
		while merged_into:
			merged_into = false
			for i in outers.size():
				var positives: Array[PackedVector2Array] = []
				var negatives: Array[PackedVector2Array] = []
				for part in Geometry2D.merge_polygons(outers[i], current):
					var cleaned := FrontageLoop.clean_ring(part)
					if cleaned.size() < 3:
						continue
					var area := Geom2D.signed_area(cleaned)
					if area > 0.01:
						positives.append(cleaned)
					elif area < -0.01:
						negatives.append(Geom2D.to_ccw(cleaned))
				# Two positives means the rings are disjoint: they stay separate outers.
				if positives.size() != 1:
					continue
				current = positives[0]
				islands.append_array(negatives)
				outers.remove_at(i)
				merged_into = true
				break
		outers.append(current)
	return {"outers": outers, "islands": islands}


## A street that just touches the boundary pinches the land beside it to a point, and the ring
## comes back touching itself. That is really two pieces of land, so it leaves as two blocks;
## lots cannot be cut cleanly out of a ring that meets itself.
static func _unpinched(regions: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for region in regions:
		var outer: PackedVector2Array = region["outer"]
		if Geom2D.is_simple(outer):
			out.append(region)
			continue
		var parts: Array[PackedVector2Array] = []
		var kept := 0.0
		for raw in Geometry2D.offset_polygon(outer, -PINCH_M, Geometry2D.JOIN_MITER):
			var part := FrontageLoop.clean_ring(raw)
			if part.size() >= 3 and Geom2D.signed_area(part) > 0.01:
				parts.append(part)
				kept += Geom2D.signed_area(part)
		var clean := not parts.is_empty()
		for part in parts:
			clean = clean and Geom2D.is_simple(part)
		var total := absf(Geom2D.signed_area(outer))
		if not clean or total - kept > maxf(1.0, total * 0.002):
			out.append(region)
			continue
		for part in parts:
			var holes: Array[PackedVector2Array] = []
			for hole in region["holes"] as Array:
				if _hole_belongs(hole, part):
					holes.append(hole)
			out.append({"outer": part, "holes": holes})
	return out


## Lots are only laid along a block's outer ring, so land wrapped round its streets - the strip
## outside a perimeter street - has all its frontage on a hole and none it can use. Such a block
## is opened with a hairline property line across its narrowest point, which joins the street
## side to the outline. `extract()` reports the land as it lies; this is the step before lots.
static func open_to_streets(
	blocks: Array[Dictionary], boundary: PackedVector2Array, street_graph: Dictionary,
	zones: Array, params: Dictionary
) -> Array[Dictionary]:
	var area_poly := Geom2D.to_ccw(FrontageLoop.clean_ring(boundary))
	var loop_params := params.duplicate()
	var param_zones: Array = params.get("zones", []) as Array
	loop_params["zones"] = zones if param_zones.is_empty() else param_zones
	var taken := {}
	for block in blocks:
		taken[block["key"]] = true
	for block in blocks:
		var holes: Array = block["holes"]
		if holes.is_empty() or bool(block.get("remnant", false)) or _has_frontage(block["loop"]):
			continue
		var region := {"outer": block["polygon"], "holes": [] as Array[PackedVector2Array]}
		var kept: Array[PackedVector2Array] = []
		for hole: PackedVector2Array in holes:
			var island := Geom2D.to_ccw(hole)
			var opened := {}
			if _has_frontage(FrontageLoop.build({"polygon": island}, street_graph, loop_params)):
				opened = _cut_into(region, island)
			if opened.is_empty():
				kept.append(hole)
			else:
				region = opened
		if kept.size() == holes.size():
			continue
		block["polygon"] = region["outer"]
		block["holes"] = kept
		var loop := FrontageLoop.build(block, street_graph, loop_params, area_poly)
		block["loop"] = loop
		block["rear_line"] = FrontageLoop.rear_line(loop)
		taken.erase(block["key"])
		block["key"] = _unique_block_key(_block_key(loop), taken)
	blocks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["key"]) < String(b["key"]))
	return blocks


## `region` with `hole` let into its outline through a 2 cm line, or empty if that fails.
static func _cut_into(region: Dictionary, hole: PackedVector2Array) -> Dictionary:
	var line := _shortest_line(hole, region["outer"])
	var along := (line[1] - line[0]).normalized() * 0.5
	var wall := band_polygon(PackedVector2Array([line[0] - along, line[1] + along]), HEAD_WALL_HALF_M)
	if wall.is_empty():
		return {}
	var joined := Geometry2D.merge_polygons(hole, wall)
	if joined.size() != 1:
		return {}
	var pieces := _subtract_region(region, Geom2D.to_ccw(FrontageLoop.clean_ring(joined[0])))
	if pieces.size() != 1 or not (pieces[0]["holes"] as Array).is_empty():
		return {}
	return pieces[0]


static func _has_frontage(loop: Dictionary) -> bool:
	for stretch in loop.get("stretches", []) as Array:
		if StringName(stretch.get("edge_key", &"")) != &"":
			return true
	return false


## The ends of the shortest straight line from ring `a` to ring `b`.
static func _shortest_line(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var best := PackedVector2Array([a[0], b[0]])
	for pair in [[a, b, false], [b, a, true]]:
		var from: PackedVector2Array = pair[0]
		var to: PackedVector2Array = pair[1]
		for point in from:
			for i in to.size():
				var near := Geometry2D.get_closest_point_to_segment(point, to[i], to[(i + 1) % to.size()])
				if point.distance_squared_to(near) < best[0].distance_squared_to(best[1]):
					best = PackedVector2Array([near, point] if pair[2] else [point, near])
	return best


static func _regions_after(
	area_poly: PackedVector2Array,
	cutters: Array[PackedVector2Array]
) -> Array[Dictionary]:
	var regions: Array[Dictionary] = [{"outer": area_poly, "holes": [] as Array[PackedVector2Array]}]
	for cutter in cutters:
		var next: Array[Dictionary] = []
		for region in regions:
			next.append_array(_subtract_region(region, cutter))
		regions = next
		if regions.is_empty():
			break
	return regions


## `region` minus `cutter`, with every hole that survives still attached to the outer
## piece that contains it. The clip is NOT skipped for a disjoint cutter, on purpose:
## `clip_polygons()` re-starts the output ring at a different vertex even when the
## cutter misses the piece (measured: a square comes back rotated, same points), so
## pruning the call would rename every downstream polygon and move the golden hashes.
static func _subtract_region(region: Dictionary, cutter: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var outers: Array[PackedVector2Array] = []
	var fresh_holes: Array[PackedVector2Array] = []
	for result in Geometry2D.clip_polygons(region["outer"], cutter):
		var cleaned := FrontageLoop.clean_ring(result)
		if cleaned.size() < 3:
			continue
		var area := Geom2D.signed_area(cleaned)
		if absf(area) <= 0.01:
			continue
		if area > 0.0:
			outers.append(cleaned)
		else:
			fresh_holes.append(Geom2D.to_ccw(cleaned))
	var kept_holes: Array[PackedVector2Array] = []
	for hole in (region["holes"] as Array):
		for result in Geometry2D.clip_polygons(hole, cutter):
			var cleaned := FrontageLoop.clean_ring(result)
			if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > 0.01:
				kept_holes.append(cleaned)
	for outer in outers:
		var attached: Array[PackedVector2Array] = []
		for hole in kept_holes:
			if _hole_belongs(hole, outer):
				attached.append(hole)
		for hole in fresh_holes:
			if _hole_belongs(hole, outer):
				attached.append(hole)
		out.append({"outer": outer, "holes": attached})
	return out


## The region's area with each hole subtracted where it lies inside. Used to decide whether a
## sub-threshold remnant has any land to type at all.
static func _buildable_area(
	outer: PackedVector2Array, holes: Array
) -> float:
	var area := absf(Geom2D.signed_area(outer))
	for raw in holes:
		var hole: PackedVector2Array = raw
		if hole.size() < 3:
			continue
		for part in Geometry2D.intersect_polygons(outer, hole):
			area -= absf(Geom2D.signed_area(part))
	return area


## A hole belongs to the piece that contains it. Its FIRST vertex is not enough: on a
## crescent the average point (and often the first vertex) sits on the cutter that made
## it, so a one-point test dropped the hole - measured on the 140 x 100 m release
## scenario as a 4.71 m² junction sliver that a lot then covered. Any strictly interior
## vertex decides it.
static func _hole_belongs(hole: PackedVector2Array, outer: PackedVector2Array) -> bool:
	for point in hole:
		if Geom2D.point_in_polygon(point, outer):
			return true
	return false


## The block schema's hole winding: clockwise, i.e. a negative signed area, so a caller
## that sums `signed_area(outer) + signed_area(hole)` gets the region's true area.
static func _clockwise(ring: PackedVector2Array) -> PackedVector2Array:
	var out := ring.duplicate()
	if Geom2D.signed_area(out) > 0.0:
		out.reverse()
	return out


## The AABB of a ring. Empty rings return an inverted rect, which `bounds_overlap()`
## treats as touching nothing.
static func polygon_bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds


## True when two AABBs share any point. Conservative on purpose: a false positive only
## costs a clip that changes nothing.
static func bounds_overlap(a: Rect2, b: Rect2) -> bool:
	return a.position.x <= b.end.x and b.position.x <= a.end.x \
		and a.position.y <= b.end.y and b.position.y <= a.end.y
