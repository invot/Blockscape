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

	# DESIGN §6.4 step 2 fixes the ENDS as well as the sides: the spine's two ends are the
	# alley's junctions, so each must reach a street or another alley. This is the same rule
	# a drawn alley uses (`validate_alley_line`), applied before any geometry is cut. Without
	# it, two opposing streets with boundary on the other two sides split cleanly and are deep
	# enough, and the carve emitted a lane whose both ends open onto the plan boundary.
	# `alley_sliver` is left to the half-based depth check below: the validator measures
	# clearance perpendicular to the chord, which can differ on a curved spine.
	# The whole spine is passed, not just its ends: `validate_alley_line()` measures each join
	# on the line's own segment at that end, so it needs the adjacent spine points to judge a
	# curved spine. For a drawn two-point alley the line is two points and nothing changes.
	var ends := validate_alley_line(block, spine, params)
	var ends_code := StringName(str(ends.get("code", &"")))
	if not bool(ends.get("ok", false)) and ends_code != &"alley_sliver":
		return _refused(String(ends_code), block)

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


## The two longest, most opposed frontage stretches an alley can span.
##
## Only a `street` or an `alley` stretch is eligible. DESIGN §6.4 step 2 makes the alley
## ends join a street at 45 degrees or more, and `validate_alley_line()` enforces the same
## rule for a drawn alley (`_frontage_kind`). A `boundary` stretch carries no edge key, so
## it is not ground to join: pairing a short street stub with the plan boundary produced a
## diagonal spine across the whole block and a false `alley_too_shallow` refusal on the
## release scenario 2 block (28.16 m trunk stub x 460.00 m boundary, 12.91 m shallow half).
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
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY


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


## The parent's holes, each CLIPPED to the half it belongs to. Attaching the whole ring
## because one of its vertices fell inside the half subtracts the hole twice from the
## parent's area (once per half) even though each half only excludes its own part - the
## town_centre preset measured a 7.8 % / 11.3 % area error on its two alley halves.
## Intersecting keeps the hole's winding (clockwise) and its exact area on both sides.
static func _holes_for(block: Dictionary, half: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for hole in LotTiler.block_holes(block):
		for piece in Geometry2D.intersect_polygons(Geom2D.to_ccw(hole), half):
			var cleaned := FrontageLoop.clean_ring(piece)
			if cleaned.size() < 3 or Geom2D.signed_area(cleaned) <= 0.01:
				continue
			cleaned.reverse()
			out.append(cleaned)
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


# --- CP3.4: per-block toggle, garage assignment and drawn alleys ----------------


## The join rule for a drawn alley (DESIGN §6.4 step 2, Gate 3): an alley meets a
## street or another alley at 45 degrees or more and leaves the minimum lot depth on
## both sides.
const MIN_JOIN_DEG := 45.0
const ENDPOINT_TOLERANCE_M := 4.0
const MIN_DRAWN_LENGTH_M := 8.0
const DEFAULT_MIN_LOT_DEPTH_M_CP34 := 15.2


## The block's effective rear-alley decision. The last `set_block_alley` record for
## the block wins, so the "All blocks" toggle (`params.rear_alleys`) never erases a
## per-block override.
static func alley_enabled(block_key: StringName, params: Dictionary, overrides: Array = []) -> bool:
	var on := bool(params.get("rear_alleys", false))
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if StringName(str(record.get("kind", &""))) != &"set_block_alley":
			continue
		var target := StringName(str(record.get("block_key", &"")))
		if target != &"" and target != block_key:
			continue
		on = bool(record.get("on", false))
	return on


## Lots for a block, with its rear alley carved when the toggle is on. This is the
## geometry the garage flip rides on: every lot whose rear point is within
## `alley_access_tolerance_m` of the alley edge comes back with
## `access_edge = alley key` and `garage = &"rear_alley"` (LotTiler), unless the plan
## pins a garage with `set_lot_garage`, which the rekeyed record keeps.
## Returns `{ok, reason, enabled, lots, alley, halves, coverage, issues}`.
static func alley_lots(block: Dictionary, params: Dictionary, overrides: Array = []) -> Dictionary:
	var block_key := StringName(block.get("key", &"block"))
	if not alley_enabled(block_key, params, overrides):
		var plain := LotTiler.tile(_not_an_alley_block(block), params, _parent_only(overrides, block_key))
		return {
			"ok": true, "reason": "", "enabled": false, "lots": plain,
			"alley": {}, "halves": [], "coverage": LotTiler.check_coverage(block, plain), "issues": [],
		}
	var carved := carve(block, params)
	if not bool(carved.get("ok", false)):
		return {
			"ok": false,
			"reason": str(carved.get("reason", "alley_refused")),
			"enabled": true,
			"lots": LotTiler.tile(_not_an_alley_block(block), params, _parent_only(overrides, block_key)),
			"alley": {},
			"halves": [],
			"coverage": {},
			"issues": carved.get("issues", []),
		}
	var lots: Array[Dictionary] = []
	var coverage_ok := true
	var coverage: Dictionary = {}
	var halves: Array = carved.get("halves", []) as Array
	for raw in halves:
		var half: Dictionary = raw
		var half_lots := LotTiler.tile(half, params, _half_garage_records(half, block, params, overrides))
		lots.append_array(half_lots)
		var half_coverage := LotTiler.check_coverage(half, half_lots)
		if not bool(half_coverage.get("ok", false)):
			coverage_ok = false
			coverage = half_coverage
	if coverage.is_empty():
		coverage = {"ok": coverage_ok}
	return {
		"ok": coverage_ok,
		"reason": "" if coverage_ok else "coverage",
		"enabled": true,
		"lots": lots,
		"alley": carved.get("alley", {}),
		"halves": halves,
		"coverage": coverage,
		"issues": [],
	}


## Validate a drawn alley polyline against a block. The line must reach a street or
## alley frontage at both ends, join it at 45 degrees or more, cross the block, and
## leave at least the minimum lot depth on both sides. Returns
## `{ok, code, reason, points, length_m, join_deg_a, join_deg_b, depth_a, depth_b}`.
static func validate_alley_line(
	block: Dictionary,
	points: PackedVector2Array,
	params: Dictionary = {}
) -> Dictionary:
	var out := {
		"ok": false, "code": &"", "reason": "",
		"points": PackedVector2Array(), "length_m": 0.0,
		"join_deg_a": 0.0, "join_deg_b": 0.0, "depth_a": 0.0, "depth_b": 0.0,
	}
	var ring := FrontageLoop.clean_ring(FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array())))
	if ring.size() < 3:
		return _line_refused(out, &"no_block", "There is no block under the line.")
	var line := FrontageLoop.clean_ring(points)
	if line.size() < 2:
		return _line_refused(out, &"too_short", "Draw the alley from a street to a street or an alley.")
	var a: Vector2 = line[0]
	var b: Vector2 = line[line.size() - 1]
	var length := a.distance_to(b)
	if length < MIN_DRAWN_LENGTH_M:
		return _line_refused(out, &"too_short", "A drawn alley needs at least %.1f m." % MIN_DRAWN_LENGTH_M)
	var loop := LotTiler.loop_for(block, params)
	if float(loop.get("length", 0.0)) <= 0.0:
		return _line_refused(out, &"no_loop", "That block has no frontage loop.")
	var s_a := nearest_s(loop, a)
	var s_b := nearest_s(loop, b)
	var point_a := FrontageLoop.point_at(loop, s_a)
	var point_b := FrontageLoop.point_at(loop, s_b)
	if point_a.distance_to(a) > ENDPOINT_TOLERANCE_M or point_b.distance_to(b) > ENDPOINT_TOLERANCE_M:
		return _line_refused(out, &"endpoint_off_frontage", "Both ends of the alley must sit on a frontage.")
	var kind_a := _frontage_kind(StringName(FrontageLoop.stretch_at(loop, s_a).get("kind", &"")))
	var kind_b := _frontage_kind(StringName(FrontageLoop.stretch_at(loop, s_b).get("kind", &"")))
	if kind_a == &"" or kind_b == &"":
		return _line_refused(out, &"endpoint_not_a_street", "An alley joins a street to a street or to another alley.")
	var direction := (b - a).normalized()
	# The junction is the line's OWN segment at that end, not the chord across the whole
	# line. For a drawn two-point alley the two are identical, so its behaviour is unchanged;
	# for a generated curved spine the chord can sit up to the bend angle away from the real
	# end (measured on a 20.6 degree-bend spine: chord 90.0, real end 44.9, below the floor).
	# `direction` stays the chord for `_line_clearance()`, so the depth rule is untouched.
	var dir_a := (line[1] - line[0]).normalized()
	var dir_b := (line[line.size() - 1] - line[line.size() - 2]).normalized()
	var join_a := _join_deg(dir_a, FrontageLoop.tangent_at(loop, s_a))
	var join_b := _join_deg(-dir_b, FrontageLoop.tangent_at(loop, s_b))
	out["join_deg_a"] = join_a
	out["join_deg_b"] = join_b
	if join_a < MIN_JOIN_DEG or join_b < MIN_JOIN_DEG:
		return _line_refused(
			out, &"alley_join_too_sharp",
			"The alley joins at %.0f degrees; junctions must be %.0f degrees or more." % [minf(join_a, join_b), MIN_JOIN_DEG]
		)
	var clearance := _line_clearance(ring, a, direction)
	out["depth_a"] = float(clearance["left"])
	out["depth_b"] = float(clearance["right"])
	var min_depth := float(params.get("min_lot_depth_m", DEFAULT_MIN_LOT_DEPTH_M_CP34))
	if float(clearance["left"]) <= 0.0 or float(clearance["right"]) <= 0.0:
		return _line_refused(out, &"not_across_the_block", "The alley must cross the block.")
	var tight := minf(float(clearance["left"]), float(clearance["right"]))
	if tight < min_depth:
		return _line_refused(
			out, &"alley_sliver",
			"The alley leaves a %.1f m sliver; the minimum lot depth is %.1f m." % [tight, min_depth]
		)
	out["ok"] = true
	out["code"] = &""
	out["reason"] = ""
	out["points"] = PackedVector2Array([point_a, point_b])
	out["length_m"] = point_a.distance_to(point_b)
	return out


## Nearest loop parameter `s` of a world point, by projecting it on every ring edge.
## Public because the editing modules and this file's validation share one answer.
static func nearest_s(loop: Dictionary, point: Vector2) -> float:
	var ring: PackedVector2Array = loop.get("perimeter", PackedVector2Array())
	var count := ring.size()
	if count < 2:
		return 0.0
	var s_at: Variant = loop.get("s_at", null)
	var best := INF
	var best_s := 0.0
	var running := 0.0
	for i in count:
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % count]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		var distance := point.distance_squared_to(closest)
		var segment := a.distance_to(b)
		if distance < best:
			best = distance
			var t := 0.0 if segment <= 0.0001 else a.distance_to(closest) / segment
			var base := running
			if s_at is PackedFloat32Array:
				var rows: PackedFloat32Array = s_at
				if i < rows.size():
					base = rows[i]
			best_s = base + segment * t
		running += segment
	return FrontageLoop.wrap_s(loop, best_s)


static func _line_refused(out: Dictionary, code: StringName, reason: String) -> Dictionary:
	out["ok"] = false
	out["code"] = code
	out["reason"] = reason
	return out


static func _frontage_kind(kind: StringName) -> StringName:
	if kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY:
		return kind
	return &""


## Acute angle between a line direction and a frontage tangent, 0-90 degrees.
static func _join_deg(direction: Vector2, tangent: Vector2) -> float:
	if direction.length_squared() <= 0.0001 or tangent.length_squared() <= 0.0001:
		return 0.0
	return rad_to_deg(acos(clampf(absf(direction.normalized().dot(tangent.normalized())), 0.0, 1.0)))


## Farthest ring vertex on each side of the line through `origin` along `direction`.
## A side with no vertex means the line does not cross the block.
static func _line_clearance(ring: PackedVector2Array, origin: Vector2, direction: Vector2) -> Dictionary:
	var normal := Vector2(-direction.y, direction.x)
	var left := 0.0
	var right := 0.0
	for point in ring:
		var signed := normal.dot(point - origin)
		if signed > 0.0:
			left = maxf(left, signed)
		elif signed < 0.0:
			right = maxf(right, -signed)
	return {"left": left, "right": right}


## A block that is not being carved (alley off, or refused) must tile at ORDINARY depth.
## `LotTiler.tile_with_stations()` reads `block.alley` to reach the far frontage instead of
## the half-depth spine, so a stale `true` here would tile wedges for a lane that does not
## exist. The caller's block is not mutated.
static func _not_an_alley_block(block: Dictionary) -> Dictionary:
	var out := block.duplicate()
	out["alley"] = false
	return out


## Records that already target this block can be handed to `LotTiler.tile()` as-is.
static func _parent_only(overrides: Array, block_key: StringName) -> Array:
	var out: Array = []
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		var target := StringName(str(record.get("block_key", &"")))
		if target == &"" or target == block_key:
			out.append(record)
	return out


## Garage pins survive the carve. A `set_lot_garage` record keyed on the parent
## block names an old lot; the old lot's centre says which half took it, and the half
## lot containing that centre gets the pin, re-keyed to its own `block/alley_x` key.
## The pin is therefore positional, not an index that the carve renumbers.
static func _half_garage_records(
	half: Dictionary,
	parent: Dictionary,
	params: Dictionary,
	overrides: Array
) -> Array:
	var out: Array = []
	var half_key := StringName(half.get("key", &""))
	var parent_key := StringName(parent.get("key", &""))
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if StringName(str(record.get("kind", &""))) != &"set_lot_garage":
			continue
		var target := StringName(str(record.get("block_key", &"")))
		if target == half_key:
			out.append(record)
			continue
		if target != &"" and target != parent_key:
			continue
		var lot_key := StringName(str(record.get("lot_key", &"")))
		var centre: Variant = _lot_centre(parent, params, lot_key)
		if centre == null:
			continue
		var mapped := _lot_key_at(half, params, centre)
		if mapped == &"":
			continue
		out.append({
			"kind": &"set_lot_garage",
			"block_key": half_key,
			"lot_key": mapped,
			"garage": StringName(str(record.get("garage", &"front"))),
		})
	return out


static func _lot_centre(parent: Dictionary, params: Dictionary, lot_key: StringName) -> Variant:
	var before := parent.duplicate()
	before["alley"] = false
	for raw in LotTiler.tile(before, params):
		var lot: Dictionary = raw
		if StringName(lot.get("key", &"")) != lot_key:
			continue
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.is_empty():
			return null
		var sum := Vector2.ZERO
		for point in polygon:
			sum += point
		return sum / float(polygon.size())
	return null


static func _lot_key_at(half: Dictionary, params: Dictionary, point: Vector2) -> StringName:
	for raw in LotTiler.tile(half, params):
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3 and Geom2D.point_in_polygon(point, polygon):
			return StringName(lot.get("key", &""))
	return &""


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
