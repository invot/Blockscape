class_name AlleyCarver
extends RefCounted
## CP1.4 - rear alley carving (DESIGN.md §6.4 step 2).
##
## A block with `rear_alley` is split along its spine - the medial line between its two
## opposing frontages - by an alley band `profile_half_widths.alley` wide (3.0 m by
## default). The two half-blocks come back with the alley as a frontage, plus the
## alley centreline as a street-graph edge of class &"alley" whose key is derived from
## the block key. Either half shallower than the minimum lot depth refuses the alley
## with an issue instead of producing unusable lots.
##
## Pure static functions; no scene access.

const DEFAULT_ALLEY_HALF_WIDTH_M := 3.0
const DEFAULT_MIN_LOT_DEPTH_M := 15.0
const MIN_HALF_AREA_M2 := 40.0


## Returns {ok, reason, halves, alley, issues}. `halves` is an Array[Dictionary] of
## block-shaped dictionaries (key, polygon, holes, loop, alley, rear_line, street_graph).
static func carve(block: Dictionary, params: Dictionary = {}) -> Dictionary:
	var loop := LotTiler.loop_for(block, params)
	if loop.is_empty() or float(loop.get("length", 0.0)) <= 0.0:
		return _refused("no_loop", block)
	var half_width := _alley_half_width(params)
	var min_depth := float(params.get("min_lot_depth_m", DEFAULT_MIN_LOT_DEPTH_M))
	var pair := _opposing_pair(loop)
	if pair.is_empty():
		return _refused("no_opposing_frontages", block)
	var spine := _spine(loop, pair)
	if spine.size() < 2:
		return _refused("no_spine", block)

	var band := BlockExtractor.band_polygon(spine, half_width)
	if band.size() < 3:
		return _refused("no_alley_band", block)

	var block_polygon := LotTiler.block_polygon(block)
	var pieces := _subtract(block_polygon, band)
	var halves: Array[PackedVector2Array] = []
	for piece in pieces:
		if Geom2D.signed_area(piece) <= 0.0:
			continue
		if absf(Geom2D.signed_area(piece)) < MIN_HALF_AREA_M2:
			continue
		halves.append(Geom2D.to_ccw(piece))
	if halves.size() != 2:
		return _refused("split_not_clean", block)

	var depth_a := _frontage_depth(halves[0], spine)
	var depth_b := _frontage_depth(halves[1], spine)
	if minf(depth_a, depth_b) < min_depth:
		return _refused("alley_too_shallow", block)

	var alley_key := StringName("a:%s" % String(block.get("key", &"block")))
	var alley_edge := _alley_edge(alley_key, spine, half_width)
	var graph := _augmented_graph(block, alley_edge)

	var out_halves: Array[Dictionary] = []
	var labels := [&"alley_a", &"alley_b"]
	for i in halves.size():
		var half := {
			"key": StringName("%s/%s" % [String(block.get("key", &"block")), String(labels[i])]),
			"polygon": halves[i],
			"holes": _holes_for(block, halves[i]),
			"street_graph": graph,
			"alley": true,
			"source_block_key": StringName(block.get("key", &"")),
			"alley_edge_key": alley_key,
		}
		half["loop"] = FrontageLoop.build(half, graph, params)
		half["rear_line"] = FrontageLoop.rear_line(half["loop"])
		out_halves.append(half)

	return {
		"ok": true,
		"reason": "",
		"halves": out_halves,
		"alley": alley_edge,
		"issues": [],
	}


static func _subtract(polygon: PackedVector2Array, cutter: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for result in Geometry2D.clip_polygons(polygon, cutter):
		var cleaned := FrontageLoop.clean_ring(result)
		if cleaned.size() >= 3 and absf(Geom2D.signed_area(cleaned)) > 0.01:
			out.append(cleaned)
	return out


static func _alley_half_width(params: Dictionary) -> float:
	var widths: Variant = params.get("profile_half_widths", {})
	if widths is Dictionary and (widths as Dictionary).has("alley"):
		return float((widths as Dictionary)["alley"])
	return float(params.get("alley_half_width_m", DEFAULT_ALLEY_HALF_WIDTH_M))


static func _refused(reason: String, block: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"reason": reason,
		"halves": [],
		"alley": {},
		"issues": [{
			"code": StringName(reason),
			"severity": &"advisory",
			"reason": "Rear alley refused: %s." % reason.replace("_", " "),
			"target_key": StringName(block.get("key", &"")),
		}],
	}


## The two longest, most opposed buildable frontage stretches.
static func _opposing_pair(loop: Dictionary) -> Dictionary:
	var stretches: Array = loop.get("stretches", []) as Array
	var best_score := 0.0
	var best := {}
	for i in stretches.size():
		var first: Dictionary = stretches[i]
		if not _buildable(StringName(first.get("kind", &""))):
			continue
		var first_len := float(first["s1"]) - float(first["s0"])
		var first_mid := FrontageLoop.point_at(loop, (float(first["s0"]) + float(first["s1"])) * 0.5)
		var first_normal := FrontageLoop.inward_normal_at(loop, (float(first["s0"]) + float(first["s1"])) * 0.5)
		for j in range(i + 1, stretches.size()):
			var second: Dictionary = stretches[j]
			if not _buildable(StringName(second.get("kind", &""))):
				continue
			var second_mid := FrontageLoop.point_at(loop, (float(second["s0"]) + float(second["s1"])) * 0.5)
			var second_normal := FrontageLoop.inward_normal_at(loop, (float(second["s0"]) + float(second["s1"])) * 0.5)
			var opposing := -first_normal.dot(second_normal)
			if opposing < 0.2:
				continue
			var second_len := float(second["s1"]) - float(second["s0"])
			var score := minf(first_len, second_len) * opposing
			if score <= best_score:
				continue
			best_score = score
			best = {"a": i, "b": j, "a_mid": first_mid, "b_mid": second_mid}
	return best


static func _spine(loop: Dictionary, pair: Dictionary) -> PackedVector2Array:
	var stretches: Array = loop.get("stretches", []) as Array
	var first: Dictionary = stretches[int(pair["a"])]
	var second: Dictionary = stretches[int(pair["b"])]
	var first_len := float(first["s1"]) - float(first["s0"])
	var second_len := float(second["s1"]) - float(second["s0"])
	var samples := maxi(4, int(ceil(minf(first_len, second_len) / 4.0)))
	var forward := _midpoints(loop, first, second, samples, false)
	var reversed := _midpoints(loop, first, second, samples, true)
	var forward_cost := _pair_cost(loop, first, second, samples, false)
	var reverse_cost := _pair_cost(loop, first, second, samples, true)
	return forward if forward_cost <= reverse_cost else reversed


static func _midpoints(
	loop: Dictionary,
	first: Dictionary,
	second: Dictionary,
	samples: int,
	reversed_pairing: bool
) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in samples + 1:
		var t := float(i) / float(samples)
		var a := FrontageLoop.point_at(loop, float(first["s0"]) + (float(first["s1"]) - float(first["s0"])) * t)
		var partner_t := 1.0 - t if reversed_pairing else t
		var b := FrontageLoop.point_at(loop, float(second["s0"]) + (float(second["s1"]) - float(second["s0"])) * partner_t)
		out.append((a + b) * 0.5)
	return out


static func _pair_cost(
	loop: Dictionary,
	first: Dictionary,
	second: Dictionary,
	samples: int,
	reversed_pairing: bool
) -> float:
	var total := 0.0
	for i in samples + 1:
		var t := float(i) / float(samples)
		var a := FrontageLoop.point_at(loop, float(first["s0"]) + (float(first["s1"]) - float(first["s0"])) * t)
		var partner_t := 1.0 - t if reversed_pairing else t
		var b := FrontageLoop.point_at(loop, float(second["s0"]) + (float(second["s1"]) - float(second["s0"])) * partner_t)
		total += a.distance_to(b)
	return total


static func _buildable(kind: StringName) -> bool:
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY or kind == FrontageLoop.KIND_BOUNDARY


static func _frontage_depth(half: PackedVector2Array, spine: PackedVector2Array) -> float:
	var deepest := 0.0
	for point in half:
		var best := INF
		for i in spine.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(point, spine[i], spine[i + 1])
			best = minf(best, point.distance_to(closest))
		if best < INF:
			deepest = maxf(deepest, best)
	return deepest


static func _holes_for(block: Dictionary, half: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for hole in LotTiler.block_holes(block):
		for point in hole:
			if Geom2D.point_in_polygon(point, half):
				out.append(hole)
				break
	return out


static func _alley_edge(alley_key: StringName, spine: PackedVector2Array, half_width: float) -> Dictionary:
	var first := spine[0]
	var last := spine[spine.size() - 1]
	return {
		"key": alley_key,
		"a": StringName("%s:a" % String(alley_key)),
		"b": StringName("%s:b" % String(alley_key)),
		"class": &"alley",
		"profile_id": &"alley",
		"is_curve": false,
		"bulge": 0.0,
		"points": spine,
		"half_width": half_width,
		"source": &"generated",
		"existing_segment_id": &"",
		"start": first,
		"end": last,
	}


static func _augmented_graph(block: Dictionary, alley_edge: Dictionary) -> Dictionary:
	var source: Variant = block.get("street_graph", {})
	var graph: Dictionary = (source as Dictionary).duplicate(true) if source is Dictionary else {"version": 1, "nodes": [], "edges": [], "issues": []}
	if not graph.has("nodes"):
		graph["nodes"] = []
	if not graph.has("edges"):
		graph["edges"] = []
	(graph["edges"] as Array).append(alley_edge)
	(graph["nodes"] as Array).append({
		"key": alley_edge["a"],
		"pos": alley_edge["start"],
		"kind": &"end",
		"entry_id": &"",
		"external_node_id": &"",
		"pinned": false,
	})
	(graph["nodes"] as Array).append({
		"key": alley_edge["b"],
		"pos": alley_edge["end"],
		"kind": &"end",
		"entry_id": &"",
		"external_node_id": &"",
		"pinned": false,
	})
	return graph
