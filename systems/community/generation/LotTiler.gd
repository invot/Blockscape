class_name LotTiler
extends RefCounted
## CP1.4 - block, gap-free lot tiling and the coverage invariant (DESIGN.md §6.4-§6.6).
##
## Stations are perimeter positions. A wedge is the strip between two consecutive
## stations, closed by the two divider rays and the rear line. Wedges are built from
## the perimeter chain and offset inward by the locally clamped depth, then clipped to
## the block and against the lots already placed, so the result partitions the block
## exactly: no gaps, no overlaps, by construction. Whatever is left over becomes an
## explicit `commons` item (or a `block_too_deep` issue with a suggested cut), never
## untyped area.
##
## All functions are static and pure: plain Dictionaries in, plain Dictionaries out.

const DEFAULT_LOT_WIDTH_M := 15.2
const DEFAULT_LOT_DEPTH_M := 33.5
const HARD_MIN_WIDTH_M := 9.1
const DEFAULT_MIN_DEPTH_M := 15.2
const DEFAULT_SETBACKS := Vector3(7.6, 1.5, 6.1)
const COVERAGE_TOLERANCE := 0.005
const OVERLAP_TOLERANCE_M2 := 0.05
const CORE_EPSILON_M2 := 0.5
const CORE_MERGE_M2 := 2.0
const STATION_EPSILON := 0.05
const STRIP_STEP_M := 3.0


# --- parameters -------------------------------------------------------------


static func resolve_params(params: Dictionary) -> Dictionary:
	var width := float(params.get("lot_width_m", DEFAULT_LOT_WIDTH_M))
	var out := {
		"lot_width_m": width,
		"lot_depth_m": float(params.get("lot_depth_m", DEFAULT_LOT_DEPTH_M)),
		"min_width_m": float(params.get("min_width_m", maxf(0.6 * width, HARD_MIN_WIDTH_M))),
		"min_depth_m": float(params.get("min_depth_m", DEFAULT_MIN_DEPTH_M)),
		"setbacks_m": params.get("setbacks_m", DEFAULT_SETBACKS),
		"garage": StringName(params.get("garage", &"front")),
		"rear_alleys": bool(params.get("rear_alleys", false)),
		"zone": int(params.get("zone", 0)),
		"corner_lot_width_m": float(params.get("corner_lot_width_m", width)),
		"alley_access_tolerance_m": float(params.get("alley_access_tolerance_m", 4.0)),
		"max_depth_m": float(params.get("max_depth_m", params.get("lot_depth_m", DEFAULT_LOT_DEPTH_M))),
	}
	return out


static func loop_for(block: Dictionary, params: Dictionary = {}) -> Dictionary:
	var loop: Variant = block.get("loop", null)
	if loop is Dictionary and not (loop as Dictionary).is_empty():
		return loop
	var loop_params := params.duplicate()
	if not loop_params.has("zones"):
		loop_params["zones"] = block.get("zones", [])
	return FrontageLoop.build(block, block.get("street_graph", {}), loop_params)


static func block_polygon(block: Dictionary) -> PackedVector2Array:
	return FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))


static func block_holes(block: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var raw: Variant = block.get("holes", [])
	if raw is Array:
		for entry in raw as Array:
			var poly := FrontageLoop.polygon_of(entry)
			if poly.size() >= 3:
				out.append(poly)
	return out


# --- stations ---------------------------------------------------------------


static func stations_for(block: Dictionary, params: Dictionary = {}) -> Array[Dictionary]:
	var loop := loop_for(block, params)
	var raw: Variant = block.get("stations", null)
	if raw is Array and not (raw as Array).is_empty():
		return normalise_stations(raw, loop, params)
	return default_stations(block, params)


static func normalise_stations(raw_stations: Array, loop: Dictionary, _params: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in raw_stations:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = (raw as Dictionary).duplicate()
		var s := -1.0
		if entry.has("s"):
			s = float(entry["s"])
		var edge_key := StringName(entry.get("edge_key", &""))
		if edge_key != &"" and StringName(entry.get("kind", &"")) != &"anchor_only":
			var anchored := FrontageLoop.s_for(loop, edge_key, float(entry.get("t", 0.0)))
			if anchored >= 0.0:
				s = anchored
		if s < 0.0:
			continue
		entry["s"] = FrontageLoop.wrap_s(loop, s)
		entry["edge_key"] = edge_key
		entry["t"] = float(entry.get("t", 0.0))
		entry["pinned"] = bool(entry.get("pinned", false))
		entry["kind"] = StringName(entry.get("kind", &"lot"))
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return _dedupe_stations(out)


static func _dedupe_stations(stations: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for station in stations:
		if not out.is_empty() and absf(float(out[out.size() - 1]["s"]) - float(station["s"])) <= 0.2:
			continue
		out.append(station)
	return out


static func default_stations(block: Dictionary, params: Dictionary = {}) -> Array[Dictionary]:
	var p := resolve_params(params)
	var loop := loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	var out: Array[Dictionary] = []
	if length <= STATION_EPSILON:
		return out

	var stretches: Array = loop.get("stretches", []) as Array
	var count := stretches.size()
	if count == 0:
		return out

	var corner_width := float(p.get("corner_lot_width_m", DEFAULT_LOT_WIDTH_M))
	var seeds: Array[Dictionary] = []
	var corner_id := 0
	for i in count:
		var current: Dictionary = stretches[i]
		var previous: Dictionary = stretches[(i - 1 + count) % count]
		var boundary_s := float(current.get("s0", 0.0))
		var current_len := float(current.get("s1", 0.0)) - boundary_s
		var previous_len := float(previous.get("s1", 0.0)) - float(previous.get("s0", 0.0))
		var buildable_pair := _buildable(StringName(previous.get("kind", &"gap"))) \
			and _buildable(StringName(current.get("kind", &"gap"))) \
			and StringName(previous.get("edge_key", &"")) != StringName(current.get("edge_key", &""))
		if buildable_pair \
			and previous_len >= corner_width * 2.0 \
			and current_len >= corner_width * 2.0 \
			and FrontageLoop.is_convex_corner(loop, boundary_s) \
			and FrontageLoop.corner_turn_deg(loop, boundary_s) >= 20.0:
			corner_id += 1
			var before := FrontageLoop.wrap_s(loop, boundary_s - corner_width)
			var after := FrontageLoop.wrap_s(loop, boundary_s + corner_width)
			seeds.append(_seed(loop, before, corner_id))
			seeds.append(_seed(loop, after, corner_id))
		else:
			seeds.append(_seed(loop, boundary_s, 0))
	seeds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	seeds = _dedupe_seeds(seeds)
	if seeds.is_empty():
		return out

	var width := float(p.get("lot_width_m", DEFAULT_LOT_WIDTH_M))
	var min_width := float(p.get("min_width_m", HARD_MIN_WIDTH_M))
	seeds = _absorb_short_walls(loop, seeds, min_width)
	var fill: Array[Dictionary] = []
	for i in seeds.size():
		var a: Dictionary = seeds[i]
		var b: Dictionary = seeds[(i + 1) % seeds.size()]
		if int(a.get("corner_id", 0)) != 0 and int(a.get("corner_id", 0)) == int(b.get("corner_id", 0)):
			continue
		# An absorbed end wall joins two corner lots; neither side gets interior lots.
		if bool(a.get("wall_join", false)) or bool(b.get("wall_join", false)):
			continue
		var start := float(a["s"])
		var span := float(b["s"]) - start
		if span <= 0.0:
			span += length
		if span <= STATION_EPSILON:
			continue
		var lots := maxi(1, int(round(span / width)))
		if lots > 1 and span / float(lots) < min_width:
			lots = maxi(1, int(span / min_width))
		for k in range(1, lots):
			fill.append(_seed(loop, FrontageLoop.wrap_s(loop, start + span * float(k) / float(lots)), 0))

	out.append_array(seeds)
	out.append_array(fill)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return _dedupe_stations(out)


## A wall between two corner lots shorter than min_width would otherwise be one sliver
## lot. Absorb it into the earlier corner lot: that lot's frontage grows across the wall
## and the divider disappears, so the block keeps a partition with no sub-width item.
## Only freshly generated (unpinned) stations are touched - an edited plan's stations
## never reach this function, so no pin can be lost.
static func _absorb_short_walls(
	loop: Dictionary,
	seeds: Array[Dictionary],
	min_width: float
) -> Array[Dictionary]:
	var count := seeds.size()
	if count < 2:
		return seeds
	var length := float(loop.get("length", 0.0))
	var keep: Array[bool] = []
	keep.resize(count)
	for i in count:
		keep[i] = true
	for i in count:
		var j := (i + 1) % count
		if not keep[i] or not keep[j]:
			continue
		var first: Dictionary = seeds[i]
		var second: Dictionary = seeds[j]
		var first_corner := int(first.get("corner_id", 0))
		var second_corner := int(second.get("corner_id", 0))
		if first_corner == 0 or second_corner == 0 or first_corner == second_corner:
			continue
		var span := float(second["s"]) - float(first["s"])
		if span <= 0.0:
			span += length
		if span <= STATION_EPSILON or span >= min_width:
			continue
		first["s"] = FrontageLoop.wrap_s(loop, float(second["s"]))
		var anchor := FrontageLoop.anchor_for(loop, float(first["s"]))
		first["edge_key"] = StringName(anchor["edge_key"])
		first["t"] = float(anchor["t"])
		first["wall_join"] = true
		keep[j] = false
	var out: Array[Dictionary] = []
	for i in count:
		if keep[i]:
			out.append(seeds[i])
	return out


static func _seed(loop: Dictionary, s: float, corner_id: int) -> Dictionary:
	var stretched := FrontageLoop.stretch_at(loop, s)
	var kind := _kind_for_stretch(stretched)
	var anchor := FrontageLoop.anchor_for(loop, s)
	return {
		"s": s,
		"pinned": false,
		"kind": kind,
		"edge_key": StringName(anchor["edge_key"]),
		"t": float(anchor["t"]),
		"corner_id": corner_id,
	}


static func _dedupe_seeds(seeds: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for seed in seeds:
		if not out.is_empty() and absf(float(out[out.size() - 1]["s"]) - float(seed["s"])) <= 0.2:
			if int(seed.get("corner_id", 0)) > int(out[out.size() - 1].get("corner_id", 0)):
				out[out.size() - 1] = seed
			continue
		out.append(seed)
	return out


static func _buildable(kind: StringName) -> bool:
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY or kind == FrontageLoop.KIND_BOUNDARY


static func _kind_for_stretch(stretch: Dictionary) -> StringName:
	var kind := StringName(stretch.get("kind", FrontageLoop.KIND_GAP))
	if _buildable(kind):
		return &"lot"
	return &"gap"


# --- tiling -----------------------------------------------------------------


## Tile a block. `overrides` are the DESIGN §6.6 records; they are applied in order
## before tiling, and `set_lot_garage` / `freeform_lot` are honoured after.
static func tile(block: Dictionary, params: Dictionary = {}, overrides: Array = []) -> Array[Dictionary]:
	var p := resolve_params(params)
	var loop := loop_for(block, params)
	var stations := stations_for(block, params)
	stations = _apply_overrides(block, loop, stations, overrides, p)
	var freeform: Array[Dictionary] = []
	for raw in overrides:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"freeform_lot":
			if _matches_block(raw, block):
				freeform.append(raw)
	var lots := tile_with_stations(block, params, stations, freeform)
	var garage_by_key := {}
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if StringName(record.get("kind", &"")) != &"set_lot_garage" or not _matches_block(record, block):
			continue
		garage_by_key[StringName(record.get("lot_key", &""))] = StringName(record.get("garage", &"front"))
	if not garage_by_key.is_empty():
		for lot in lots:
			var lot_key := StringName(lot["key"])
			if garage_by_key.has(lot_key):
				lot["garage"] = garage_by_key[lot_key]
				lot["pinned"] = true
	return lots


static func tile_with_stations(
	block: Dictionary,
	params: Dictionary,
	stations: Array[Dictionary],
	freeform_lots: Array = []
) -> Array[Dictionary]:
	var p := resolve_params(params)
	# A half-block produced by the alley carver measures depth to the alley edge, not
	# to its own spine: `alley` blocks use the full chord to the far frontage.
	p["full_depth"] = bool(block.get("alley", false))
	var loop := loop_for(block, params)
	var outer := block_polygon(block)
	var holes := block_holes(block)
	var block_key := StringName(block.get("key", &"block"))
	var length := float(loop.get("length", 0.0))
	var lots: Array[Dictionary] = []
	var placed: Array[PackedVector2Array] = []
	if outer.size() < 3 or length <= STATION_EPSILON or stations.size() < 1:
		return lots

	for raw in freeform_lots:
		var record: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(record.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		var pieces := _subtract_pieces([outer], holes, false)
		pieces = _subtract_pieces(pieces, placed, false)
		var cut := _intersect_with(polygon, pieces)
		if cut.is_empty():
			continue
		var freeform_poly := _largest(cut)
		if absf(Geom2D.signed_area(freeform_poly)) <= CORE_EPSILON_M2:
			continue
		var lot := _make_lot(
			block_key,
			loop,
			record,
			0.0,
			0.0,
			freeform_poly,
			p,
			lots.size(),
			freeform_key(block_key, record)
		)
		lot["kind"] = &"lot"
		lot["pinned"] = true
		lots.append(lot)
		placed.append(freeform_poly)

	var count := stations.size()
	for i in count:
		var station: Dictionary = stations[i]
		var next: Dictionary = stations[(i + 1) % count]
		var s0 := float(station["s"])
		var s1 := float(next["s"])
		if s1 <= s0 + STATION_EPSILON:
			s1 += length
		if s1 - s0 <= 0.2:
			continue
		var kind := StringName(station.get("kind", &"lot"))
		var strip := _strip(loop, s0, s1, p)
		if strip.size() < 3:
			continue
		var pieces := _intersect_with(strip, [outer])
		pieces = _subtract_pieces(pieces, holes, false)
		pieces = _subtract_pieces(pieces, placed, false)
		if pieces.is_empty():
			continue
		var polygon := _largest(pieces)
		if absf(Geom2D.signed_area(polygon)) <= CORE_EPSILON_M2:
			continue
		var lot := _make_lot(block_key, loop, station, s0, s1, polygon, p, lots.size())
		lot["kind"] = kind if kind != &"" else &"lot"
		lots.append(lot)
		placed.append(polygon)

	return _append_core(block_key, block, loop, lots, p)


static func _strip(loop: Dictionary, s0: float, s1: float, p: Dictionary) -> PackedVector2Array:
	var chain := FrontageLoop.chain(loop, s0, s1, STRIP_STEP_M)
	if chain.size() < 2:
		return PackedVector2Array()
	var polygon := PackedVector2Array()
	for entry in chain:
		polygon.append(entry["p"] as Vector2)
	for i in range(chain.size() - 1, -1, -1):
		var entry: Dictionary = chain[i]
		var point: Vector2 = entry["p"]
		var ray := FrontageLoop.inward_ray(loop, float(entry["s"]))
		var direction: Vector2 = ray["direction"]
		polygon.append(point + direction * _depth_at(loop, float(entry["s"]), p))
	return Geom2D.to_ccw(FrontageLoop.clean_ring(polygon))


static func _depth_at(loop: Dictionary, s: float, p: Dictionary) -> float:
	var ray := FrontageLoop.inward_ray(loop, s)
	var chord := FrontageLoop.ray_exit_distance(loop, ray["origin"], ray["direction"])
	var available := chord if bool(p.get("full_depth", false)) else chord * 0.5
	var nominal := float(p.get("lot_depth_m", DEFAULT_LOT_DEPTH_M))
	var floor_depth := float(p.get("min_depth_m", DEFAULT_MIN_DEPTH_M)) * 0.5
	return minf(nominal, maxf(available, floor_depth))


## Stable identity for a freehand lot: the override id when it has one, otherwise a hash
## of the ring's rotation-canonical vertex labels. Starting the same ring at a different
## vertex therefore keeps the identity, and an explicit id always wins over geometry.
static func freeform_identity(polygon: PackedVector2Array) -> String:
	var labels := PackedStringArray()
	for point in polygon:
		labels.append("%.3f,%.3f" % [point.x, point.y])
	var count := labels.size()
	if count == 0:
		return "h%s" % BlockExtractor.stable_hash("")
	var first := 0
	for offset in range(1, count):
		if _rotation_before(labels, offset, first):
			first = offset
	var ordered := PackedStringArray()
	for k in count:
		ordered.append(labels[(first + k) % count])
	return "h%s" % BlockExtractor.stable_hash(";".join(ordered))


## True when the rotation starting at `candidate` sorts before the one at `current`.
## Equal rotations keep the earlier candidate, so the choice is deterministic.
static func _rotation_before(labels: PackedStringArray, candidate: int, current: int) -> bool:
	var count := labels.size()
	for k in count:
		var left := labels[(candidate + k) % count]
		var right := labels[(current + k) % count]
		if left == right:
			continue
		return left < right
	return false


static func freeform_key(block_key: StringName, record: Dictionary) -> StringName:
	var identity := String(record.get("id", ""))
	if identity.is_empty():
		identity = freeform_identity(FrontageLoop.polygon_of(record.get("polygon", PackedVector2Array())))
	return StringName("%s/freeform_%s" % [String(block_key), identity])


static func _make_lot(
	block_key: StringName,
	loop: Dictionary,
	station: Dictionary,
	s0: float,
	s1: float,
	polygon: PackedVector2Array,
	p: Dictionary,
	index: int,
	key_override: StringName = &""
) -> Dictionary:
	var lot_key := key_override if key_override != &"" else StringName("%s/lot_%d" % [String(block_key), index])
	var midpoint_s := s0 + (s1 - s0) * 0.5
	var spans: Array[Dictionary] = []
	if s1 > s0:
		spans = FrontageLoop.spans(loop, s0, s1)
	var frontage_edge := StringName(station.get("edge_key", &""))
	var best_span := 0.0
	var frontage_stretches: Array[Dictionary] = []
	var corner := false
	for raw in spans:
		var span: Dictionary = raw
		var span_len := float(span["s1"]) - float(span["s0"])
		if _buildable(StringName(span["kind"])):
			frontage_stretches.append({
				"edge_key": StringName(span.get("edge_key", &"")),
				"kind": StringName(span.get("kind", &"")),
				"length_m": span_len,
			})
			if span_len > best_span:
				best_span = span_len
				frontage_edge = StringName(span.get("edge_key", frontage_edge))
	var distinct_edges := {}
	for entry in frontage_stretches:
		distinct_edges[StringName(entry["edge_key"])] = true
	corner = distinct_edges.size() >= 2

	var depth := _depth_at(loop, midpoint_s, p) if s1 > s0 else float(p.lot_depth_m)
	var ray := FrontageLoop.inward_ray(loop, midpoint_s)
	var rear_point: Vector2 = (ray["origin"] as Vector2) + (ray["direction"] as Vector2) * depth
	var alley_key := _nearest_alley(loop, rear_point, float(p.get("alley_access_tolerance_m", 3.0)))
	var access_edge := frontage_edge
	var garage := StringName(p.garage)
	if alley_key != &"":
		access_edge = alley_key
		if not bool(station.get("garage_pinned", false)):
			garage = &"rear_alley"
	elif corner and StringName(p.garage) == &"side_turn":
		garage = &"side_turn"

	var area := absf(Geom2D.signed_area(polygon))
	var lot := {
		"key": lot_key,
		"block_key": block_key,
		"kind": &"lot",
		"polygon": Geom2D.to_ccw(polygon),
		"s0": s0,
		"s1": s1,
		"frontage_m": maxf(0.0, s1 - s0),
		"depth_m": depth,
		"area_m2": area,
		"frontage_edge": frontage_edge,
		"access_edge": access_edge,
		"garage": garage,
		"setbacks_m": p.setbacks_m,
		"zone": int(p.zone),
		"pinned": bool(station.get("pinned", false)),
		"issues": [],
		"corner": corner,
		"frontage_stretches": frontage_stretches,
		"anchor": {"edge_key": StringName(station.get("edge_key", &"")), "t": float(station.get("t", 0.0))},
	}
	var width := float(p.lot_width_m)
	if lot["frontage_m"] > width * 2.0 + 0.01:
		lot["issues"].append({
			"code": &"lot_oversized",
			"severity": &"advisory",
			"reason": "Lot is wider than twice the target lot width.",
			"target_key": lot_key,
			"fix": {"action": &"split", "parts": 2},
		})
	return lot


static func _nearest_alley(loop: Dictionary, rear_point: Vector2, tolerance: float) -> StringName:
	var best := tolerance
	var best_key := &""
	var stretches: Array = loop.get("stretches", []) as Array
	for raw in stretches:
		var stretch: Dictionary = raw
		if StringName(stretch.get("kind", &"")) != FrontageLoop.KIND_ALLEY:
			continue
		var s0 := float(stretch["s0"])
		var s1 := float(stretch["s1"])
		var samples := maxi(2, int(ceil((s1 - s0) / 4.0)))
		for i in samples + 1:
			var point := FrontageLoop.point_at(loop, s0 + (s1 - s0) * float(i) / float(samples))
			var distance := rear_point.distance_to(point)
			if distance <= best:
				best = distance
				best_key = StringName(stretch.get("edge_key", &""))
	return best_key


static func _append_core(
	block_key: StringName,
	block: Dictionary,
	loop: Dictionary,
	lots: Array[Dictionary],
	p: Dictionary
) -> Array[Dictionary]:
	var outer := block_polygon(block)
	var holes := block_holes(block)
	var cutters: Array[PackedVector2Array] = []
	for lot in lots:
		cutters.append(FrontageLoop.polygon_of(lot["polygon"]))
	var remaining := _subtract_pieces([outer], holes, false)
	remaining = _subtract_pieces(remaining, cutters, false)
	for piece in remaining:
		var signed := Geom2D.signed_area(piece)
		if signed <= CORE_EPSILON_M2:
			continue
		if _inside_hole(_centroid(piece), holes):
			continue
		var area := signed
		if area <= CORE_EPSILON_M2:
			continue
		if area <= CORE_MERGE_M2 and not lots.is_empty():
			var target := _nearest_lot(lots, _centroid(piece))
			if target >= 0:
				var merged := Geometry2D.merge_polygons(FrontageLoop.polygon_of(lots[target]["polygon"]), piece)
				if merged.size() == 1:
					var polygon := Geom2D.to_ccw(FrontageLoop.clean_ring(merged[0]))
					lots[target]["polygon"] = polygon
					lots[target]["area_m2"] = absf(Geom2D.signed_area(polygon))
					continue
		var commons_key := StringName("%s/commons_%d" % [String(block_key), lots.size()])
		var centroid := _centroid(piece)
		var depth := 0.0
		for point in piece:
			depth = maxf(depth, point.distance_to(centroid))
		var issue := {
			"code": &"block_too_deep",
			"severity": &"advisory",
			"reason": "The block core is deeper than the maximum lot depth; add a cross street or keep it as commons.",
			"target_key": commons_key,
			"suggested_cut": _suggested_cut(piece, centroid),
		}
		lots.append({
			"key": commons_key,
			"block_key": block_key,
			"kind": &"commons",
			"polygon": Geom2D.to_ccw(piece),
			"s0": 0.0,
			"s1": 0.0,
			"frontage_m": 0.0,
			"depth_m": depth,
			"area_m2": area,
			"frontage_edge": &"",
			"access_edge": &"",
			"garage": &"",
			"setbacks_m": p.setbacks_m,
			"zone": int(p.zone),
			"pinned": false,
			"issues": [issue],
			"corner": false,
			"frontage_stretches": [],
			"anchor": {"edge_key": &"", "t": 0.0},
		})
	return lots


static func _suggested_cut(piece: PackedVector2Array, centroid: Vector2) -> PackedVector2Array:
	var bounds := Rect2(piece[0], Vector2.ZERO)
	for point in piece:
		bounds = bounds.expand(point)
	var axis := bounds.size
	var direction := Vector2.RIGHT if axis.x >= axis.y else Vector2.DOWN
	var normal := Vector2(-direction.y, direction.x)
	var reach := maxf(axis.x, axis.y) * 0.75 + 5.0
	return PackedVector2Array([
		centroid - normal * reach,
		centroid + normal * reach,
	])


static func _inside_hole(point: Vector2, holes: Array[PackedVector2Array]) -> bool:
	for hole in holes:
		if Geom2D.point_in_polygon(point, hole):
			return true
	return false


static func _nearest_lot(lots: Array[Dictionary], point: Vector2) -> int:
	var best := -1
	var best_distance := INF
	for i in lots.size():
		var polygon := FrontageLoop.polygon_of(lots[i]["polygon"])
		if polygon.size() < 3:
			continue
		var distance := point.distance_to(_centroid(polygon))
		if distance < best_distance:
			best_distance = distance
			best = i
	return best


static func _centroid(polygon: PackedVector2Array) -> Vector2:
	if polygon.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for point in polygon:
		sum += point
	return sum / float(polygon.size())


# --- boolean helpers --------------------------------------------------------


static func _intersect_with(polygon: PackedVector2Array, subjects: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for subject in subjects:
		for result in Geometry2D.intersect_polygons(polygon, subject):
			var cleaned := FrontageLoop.clean_ring(result)
			if cleaned.size() >= 3 and absf(Geom2D.signed_area(cleaned)) > 0.01:
				out.append(cleaned)
	return out


## Subtract every cutter from every piece. Hole rings are kept (clockwise winding),
## because a caller that needs the region's true area sums signed areas: an outer plus
## its holes is the correct region, dropping a hole ring would leave a phantom patch.
static func _subtract_pieces(
	pieces: Array[PackedVector2Array],
	cutters: Array[PackedVector2Array],
	_keep_holes: bool = true
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = pieces.duplicate()
	for cutter in cutters:
		var next: Array[PackedVector2Array] = []
		for piece in out:
			for result in Geometry2D.clip_polygons(piece, cutter):
				var cleaned := FrontageLoop.clean_ring(result)
				if cleaned.size() < 3:
					continue
				if absf(Geom2D.signed_area(cleaned)) > 0.01:
					next.append(cleaned)
		out = next
		if out.is_empty():
			break
	return out


static func _largest(pieces: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		var area := absf(Geom2D.signed_area(piece))
		if area > best_area:
			best_area = area
			best = piece
	return best


static func _region_area(outer: PackedVector2Array, holes: Array[PackedVector2Array]) -> float:
	var total := Geom2D.signed_area(outer)
	for hole in holes:
		total += Geom2D.signed_area(hole)
	return absf(total)


# --- overrides --------------------------------------------------------------


static func _matches_block(record: Dictionary, block: Dictionary) -> bool:
	var record_key := StringName(record.get("block_key", &""))
	if record_key == &"":
		return true
	return record_key == StringName(block.get("key", &""))


static func _apply_overrides(
	block: Dictionary,
	loop: Dictionary,
	stations: Array[Dictionary],
	overrides: Array,
	p: Dictionary
) -> Array[Dictionary]:
	var working := stations.duplicate()
	var length := float(loop.get("length", 0.0))
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if not _matches_block(record, block):
			continue
		var kind := StringName(record.get("kind", &""))
		if kind == &"pin_station":
			var pin_index := nearest_station(loop, working, _record_s(loop, record, length))
			if pin_index >= 0:
				working[pin_index]["pinned"] = true
		elif kind == &"unpin_station":
			var unpin_index := int(record.get("index", -1))
			if unpin_index >= 0 and unpin_index < working.size():
				working[unpin_index]["pinned"] = false
		elif kind == &"move_station":
			var move_index := int(record.get("index", -1))
			if move_index >= 0 and move_index < working.size():
				var target_s := snappedf(_record_s(loop, record, length), 0.5)
				working[move_index]["s"] = FrontageLoop.wrap_s(loop, target_s)
				working[move_index]["pinned"] = true
				var anchor := FrontageLoop.anchor_for(loop, working[move_index]["s"])
				working[move_index]["edge_key"] = StringName(anchor["edge_key"])
				working[move_index]["t"] = float(anchor["t"])
		elif kind == &"place_lot":
			var center := _record_s(loop, record, length)
			var width := float(record.get("width", p.lot_width_m))
			working = _insert_pair(loop, working, center - width * 0.5, center + width * 0.5, &"lot", p)
		elif kind == &"merge_lots":
			var merge_index := int(record.get("station_index", -1))
			if merge_index >= 0 and merge_index < working.size():
				working.remove_at(merge_index)
		elif kind == &"split_lot":
			var lot_index := int(record.get("lot_index", -1))
			var parts := maxi(2, int(record.get("parts", 2)))
			if lot_index >= 0 and lot_index < working.size():
				var next: Dictionary = working[(lot_index + 1) % working.size()]
				var start := float(working[lot_index]["s"])
				var span := float(next["s"]) - start
				if span <= 0.0:
					span += length
				var added: Array[Dictionary] = []
				for k in range(1, parts):
					added.append(_station_at(loop, FrontageLoop.wrap_s(loop, start + span * float(k) / float(parts)), p))
				working.append_array(added)
		elif kind == &"add_gap":
			var gap_start := _record_s(loop, record, length, "s0")
			var gap_end := _record_s(loop, record, length, "s1")
			working = _insert_pair(loop, working, gap_start, gap_end, StringName(record.get("kind_after", &"gap")), p)
		elif kind == &"remove_gap":
			var keep: Array[Dictionary] = []
			for station in working:
				if StringName(station.get("kind", &"lot")) != &"gap":
					keep.append(station)
			working = keep
	working.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return _dedupe_stations(working)


static func _record_s(loop: Dictionary, record: Dictionary, length: float, key: String = "s") -> float:
	if record.has(key):
		return float(record[key])
	if record.has("t") and record.has("edge_key"):
		var anchored := FrontageLoop.s_for(loop, StringName(record["edge_key"]), float(record["t"]))
		if anchored >= 0.0:
			return anchored
	if record.has("s_center"):
		return float(record["s_center"])
	return 0.0


static func nearest_station(loop: Dictionary, stations: Array[Dictionary], s: float) -> int:
	var best := -1
	var best_distance := INF
	for i in stations.size():
		var distance := absf(FrontageLoop.cyclic_delta(loop, float(stations[i]["s"]) - s))
		if distance < best_distance:
			best_distance = distance
			best = i
	return best


static func _station_at(loop: Dictionary, s: float, p: Dictionary) -> Dictionary:
	var anchor := FrontageLoop.anchor_for(loop, s)
	return {
		"s": FrontageLoop.wrap_s(loop, s),
		"pinned": false,
		"kind": &"lot",
		"edge_key": StringName(anchor["edge_key"]),
		"t": float(anchor["t"]),
		"corner_id": 0,
	}


static func _insert_pair(
	loop: Dictionary,
	stations: Array[Dictionary],
	start_s: float,
	end_s: float,
	kind: StringName,
	p: Dictionary
) -> Array[Dictionary]:
	var out := stations.duplicate()
	var a := _station_at(loop, start_s, p)
	var b := _station_at(loop, FrontageLoop.wrap_s(loop, end_s), p)
	a["pinned"] = true
	b["pinned"] = true
	a["kind"] = kind
	a["garage_pinned"] = false
	out.append(a)
	out.append(b)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["s"]) < float(y["s"]))
	return out


# --- coverage invariant -----------------------------------------------------


# The four wedge kinds DESIGN §6.4 step 5 allows. Anything else is a schema mistake.
const VALID_ITEM_KINDS := [&"lot", &"gap", &"path", &"commons"]


## `ok` is true when the block's area is the sum of its items within 0.5 %, no two
## items overlap by more than 0.05 m², no area is left untyped, and every item lies
## inside the block's buildable area (outer minus holes). Off-block occupancy is
## reported separately in `outside`, so a strip smaller than the 0.5 % area slack
## cannot hide behind a matching total.
static func check_coverage(block: Dictionary, lots: Array) -> Dictionary:
	var outer := block_polygon(block)
	var holes := block_holes(block)
	var typed_area := 0.0
	var polygons: Array[PackedVector2Array] = []
	var keys: Array[StringName] = []
	var untyped: Array[Dictionary] = []
	var outside: Array[Dictionary] = []
	var block_area := _region_area(outer, holes)
	if block_area <= 0.0:
		return {
			"ok": false,
			"area_error_ratio": 1.0,
			"overlaps": [],
			"untyped": [{"area_m2": 0.0}],
			"outside": [],
		}

	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		polygons.append(polygon)
		keys.append(StringName(lot.get("key", &"")))
		var area := absf(Geom2D.signed_area(polygon))
		var kind := StringName(lot.get("kind", &""))
		if kind == &"":
			untyped.append({"area_m2": area, "reason": &"untyped_kind", "polygon": polygon})
		elif not VALID_ITEM_KINDS.has(kind):
			# A non-empty kind is not a licence: DESIGN §6.4 step 5 names four kinds.
			untyped.append({"area_m2": area, "reason": &"unknown_kind", "kind": kind, "polygon": polygon})
		else:
			typed_area += area

	var area_error := absf(typed_area - block_area) / block_area
	var overlaps: Array[Dictionary] = []
	for i in polygons.size():
		var box_a := _bounds(polygons[i])
		for j in range(i + 1, polygons.size()):
			var box_b := _bounds(polygons[j])
			if not box_a.intersects(box_b):
				continue
			var overlap_area := 0.0
			for piece in Geometry2D.intersect_polygons(polygons[i], polygons[j]):
				overlap_area += Geom2D.signed_area(piece)
			if absf(overlap_area) > OVERLAP_TOLERANCE_M2:
				overlaps.append({"a": i, "b": j, "area_m2": absf(overlap_area)})

	# Direct containment check, independent of the area total: every item must sit in
	# the buildable area, so a lot that leaves the block (or covers a zone hole) is
	# named on its own instead of being averaged away.
	for i in polygons.size():
		var total := absf(Geom2D.signed_area(polygons[i]))
		var hole_area := _intersection_area(polygons[i], holes)
		var buildable := _net_area_inside(polygons[i], outer, holes)
		if hole_area > OVERLAP_TOLERANCE_M2:
			outside.append({"index": i, "key": keys[i], "area_m2": hole_area, "reason": &"in_hole"})
		elif total - buildable > OVERLAP_TOLERANCE_M2:
			outside.append({"index": i, "key": keys[i], "area_m2": total - buildable, "reason": &"outside_block"})

	var remaining := _subtract_pieces([outer], holes, false)
	remaining = _subtract_pieces(remaining, polygons, false)
	for piece in remaining:
		var signed := Geom2D.signed_area(piece)
		# A clockwise ring is a hole in a covered piece, not uncovered area.
		if signed <= CORE_EPSILON_M2:
			continue
		# Godot returns an interior hole as [outer, hole-ring]; the outer twin still
		# spans the hole. The hole is not covered by a lot, but it is not block area
		# either, so it must not be reported as an untyped patch.
		if _inside_hole(_centroid(piece), holes):
			continue
		untyped.append({"area_m2": signed, "polygon": piece, "reason": &"uncovered"})

	return {
		"ok": area_error <= COVERAGE_TOLERANCE \
			and overlaps.is_empty() \
			and untyped.is_empty() \
			and outside.is_empty(),
		"area_error_ratio": area_error,
		"overlaps": overlaps,
		"untyped": untyped,
		"outside": outside,
	}


## Area of `polygon` that lies in the buildable region (outer minus holes).
static func _net_area_inside(
	polygon: PackedVector2Array,
	outer: PackedVector2Array,
	holes: Array[PackedVector2Array]
) -> float:
	var pieces := _intersect_with(polygon, [outer])
	pieces = _subtract_pieces(pieces, holes, false)
	var total := 0.0
	for piece in pieces:
		total += Geom2D.signed_area(piece)
	return absf(total)


static func _intersection_area(polygon: PackedVector2Array, others: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for other in others:
		for piece in Geometry2D.intersect_polygons(polygon, other):
			total += absf(Geom2D.signed_area(piece))
	return total


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds
