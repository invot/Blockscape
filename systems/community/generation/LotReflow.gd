class_name LotReflow
extends RefCounted
## CP1.4 + CP3.3 - pure edit helpers for the Wave 3 modules (DESIGN.md §6.4 step 6,
## §6.6).
##
## Every helper takes the block, applies one edit, re-flows the unpinned stations
## between the surrounding pins and re-tiles. It changes nothing in place: it returns
##   {ok: bool, reason: String, overrides: Array, lots: Array, stations: Array, coverage: Dictionary}
## so the session can record the override (one history entry per gesture) and keep the
## generated geometry out of the save. A station is anchored as (edge_key, t), so a
## pinned station survives the fronting street moving.
##
## `block["params"]` carries the PlanParams dictionary (DESIGN §6.1) and
## `block["overrides"]` (optional) the plan's stored records, so a helper preview and
## the committed `LotTiler.tile(block, params, stored + new)` can be compared exactly.
## A block that already has `stations` (for example a previous helper's returned
## `stations`) is the base state; otherwise LotTiler.default_stations() seeds it.
##
## Record payloads match `PlanRecords` (§6.6): `place_lot` carries `t_center`,
## `move_station` carries `edge_key` + `t`, `add_gap` carries `gap_kind`, and
## `split_lot` carries an Array of cuts in (0, 1). `merge_lots` and `split_lot` also
## carry `station_index`, the replay hint that resolves a lot key to its station
## without guessing from a position or a loop index.

const QUANTUM_M := 0.5
const EPSILON := 0.0001
## Hover/drag radius for a lot line, in metres.
const DIVIDER_TOLERANCE_M := 1.5
## Every record kind that changes a block's lots (mirrors PlanEvaluator's cache list).
const LOT_OVERRIDE_KINDS: Array[StringName] = [
	&"pin_station", &"unpin_station", &"move_station", &"place_lot", &"freeform_lot",
	&"merge_lots", &"split_lot", &"add_gap", &"remove_gap", &"set_lot_garage",
	&"set_block_depth",
]


# --- helpers ----------------------------------------------------------------


static func place_lot(block: Dictionary, s_center: float, width: float) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	var resolved := LotTiler.resolve_params(params)
	if length <= EPSILON:
		return _fail("no_loop")
	if width <= resolved.min_width_m:
		return _fail("too_narrow")
	if width > length * 0.9:
		return _fail("too_wide")
	var snapped_width := snappedf(width, QUANTUM_M)
	var center := FrontageLoop.wrap_s(loop, snappedf(s_center, QUANTUM_M))
	var start := FrontageLoop.wrap_s(loop, center - snapped_width * 0.5)
	var end := FrontageLoop.wrap_s(loop, center + snapped_width * 0.5)
	var stations := _base_stations(block, params)
	stations = _drop_inside(loop, stations, start, end, snapped_width)
	var centre_anchor := FrontageLoop.anchor_for(loop, center)
	stations = _insert_pinned(loop, stations, start, &"lot", LotTiler.place_key_id(centre_anchor))
	stations = _insert_pinned(loop, stations, end, &"lot")
	# The anchor is the lot's centre, which is what `t_center` means; replay resolves the
	# record back to the same centre.
	var record := {
		"kind": &"place_lot",
		"block_key": StringName(block.get("key", &"")),
		"edge_key": StringName(centre_anchor["edge_key"]),
		"t_center": float(centre_anchor["t"]),
		"s_center": center,
		"width": snapped_width,
	}
	var result := _finish(block, params, stations, [record])
	var placed := _placed_lot(result["lots"], center, snapped_width, loop)
	if placed.is_empty():
		result["ok"] = false
		result["reason"] = "no_room"
	else:
		result["placed"] = placed
	return result


## The brush preview. The returned `lots` are exactly what committing `record` gives
## the pipeline, so the ghost cannot promise a re-flow the commit does not produce.
static func place_lot_preview(
	block: Dictionary,
	overrides: Array,
	s_center: float,
	width: float
) -> Dictionary:
	var base := place_lot(block, s_center, width)
	var record: Dictionary = {}
	if not (base.get("overrides", []) as Array).is_empty():
		record = (base["overrides"] as Array)[0].duplicate(true)
	if not bool(base.get("ok", false)):
		return {
			"ok": false,
			"reason": String(base.get("reason", "")),
			"record": record,
			"lots": base.get("lots", []),
			"placed": base.get("placed", {}),
			"coverage": base.get("coverage", {}),
			"stations": base.get("stations", []),
		}
	var params := _params(block)
	var replay: Array = overrides.duplicate()
	replay.append(record)
	var lots := LotTiler.tile(plain_block(block), params, replay)
	var coverage := LotTiler.check_coverage(plain_block(block), lots)
	var loop := LotTiler.loop_for(block, params)
	var placed := _placed_lot(lots, float(record.get("s_center", 0.0)), float(record.get("width", 0.0)), loop)
	var ok := not placed.is_empty() \
		and absf(float(placed.get("frontage_m", 0.0)) - float(record.get("width", 0.0))) <= 0.01 \
		and bool(coverage.get("ok", false))
	var reason := ""
	if not ok:
		reason = "coverage" if not bool(coverage.get("ok", true)) else "no_room"
	return {
		"ok": ok,
		"reason": reason,
		"record": record,
		"lots": lots,
		"placed": placed,
		"coverage": coverage,
		"stations": _base_stations(block, params),
	}


static func move_station(block: Dictionary, index: int, new_s: float) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := _base_stations(block, params)
	if index < 0 or index >= stations.size():
		return _fail("index_out_of_range")
	var quantised := snappedf(float(new_s), QUANTUM_M)
	stations[index]["s"] = FrontageLoop.wrap_s(loop, quantised)
	# A dragged lot line changes only its two lots: every station is frozen, so re-flow
	# cannot re-space the others.
	for i in stations.size():
		stations[i]["pinned"] = true
	_refresh_anchor(loop, stations[index])
	stations = _sorted(stations)
	var anchor := FrontageLoop.anchor_for(loop, float(stations[index]["s"]))
	var overrides := [{
		"kind": &"move_station",
		"block_key": StringName(block.get("key", &"")),
		"index": index,
		"edge_key": StringName(anchor["edge_key"]),
		"t": float(anchor["t"]),
		"s": float(stations[index]["s"]),
	}]
	return _finish(block, params, stations, overrides)


## The lot line nearest `point` on `block`: the divider between the lot that ends at
## that station and the lot that starts there. Empty when nothing is within tolerance.
static func divider_at(
	block: Dictionary,
	lots: Array,
	point: Vector2,
	tolerance_m: float = DIVIDER_TOLERANCE_M
) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return {}
	var block_key := StringName(block.get("key", &""))
	var stations := _base_stations(block, params)
	var runs := LotFronts.build(loop, _resolved(block, params))
	var best := {}
	var best_distance := tolerance_m
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) != block_key:
			continue
		if StringName(lot.get("kind", &"lot")) != &"lot":
			continue
		var s1 := float(lot.get("s1", 0.0))
		if s1 <= 0.0 and float(lot.get("s0", 0.0)) <= 0.0:
			continue
		var divider_point := FrontageLoop.point_at(loop, s1)
		var distance := divider_point.distance_to(point)
		if distance > best_distance:
			continue
		# Where two rows of lots meet is not a line between two lots, so it does not drag.
		var index := LotTiler.nearest_station(loop, stations, s1)
		if index >= 0 and bool(stations[index].get("fixed", false)):
			continue
		best_distance = distance
		var prev_s := _neighbouring_station_s(loop, stations, s1, -1)
		var next_s := _neighbouring_station_s(loop, stations, s1, 1)
		best = {
			"ok": true,
			"block_key": block_key,
			"lot_key": StringName(lot.get("key", &"")),
			"s": s1,
			"position": divider_point,
			"distance": distance,
			"station_index": index,
			"width_a": LotFronts.front_width(loop, runs, prev_s, s1),
			"width_b": LotFronts.front_width(loop, runs, s1, next_s),
			"lot_a": _lot_ending_at(lots, block_key, s1),
			"lot_b": _lot_starting_at(lots, block_key, s1),
		}
	return best


## Drag one lot line. The value is clamped so neither neighbour drops under
## `min_width`, quantised to 0.5 m, and returned as one `move_station` record.
static func move_divider(block: Dictionary, station_s: float, new_s: float, overrides: Array = []) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	var stations := _base_stations(block, params)
	if length <= EPSILON or stations.size() < 2:
		return _fail("unknown_lot_line")
	var index := LotTiler.nearest_station(loop, stations, station_s)
	if index < 0 or absf(FrontageLoop.cyclic_delta(loop, float(stations[index]["s"]) - station_s)) > 0.25:
		return _fail("unknown_lot_line")
	var count := stations.size()
	var prev_s := float(stations[(index - 1 + count) % count]["s"])
	var next_s := float(stations[(index + 1) % count]["s"])
	var min_width := float(LotTiler.resolve_params(params).min_width_m)
	if bool(stations[index].get("fixed", false)):
		return _fail("unknown_lot_line")
	var span := fposmod(next_s - prev_s, length)
	# An end lot also covers the flank round the corner; that part is not street frontage.
	var runs := LotFronts.build(loop, _resolved(block, params))
	var own_s := float(stations[index]["s"])
	var flank_a := fposmod(own_s - prev_s, length) - LotFronts.front_width(loop, runs, prev_s, own_s)
	var flank_b := fposmod(next_s - own_s, length) - LotFronts.front_width(loop, runs, own_s, next_s)
	if span - flank_a - flank_b <= min_width * 2.0 + EPSILON:
		return _fail("no_room")
	# Snap the offset from the previous station: steps stay 0.5 m apart, and because the
	# window itself is snapped the clamp lands exactly on min_width instead of up to one
	# step above it (an absolute grid leaves a sub-minimal sliver).
	var low := flank_a + min_width
	var high := span - flank_b - min_width
	var requested := fposmod(new_s - prev_s, length)
	var chosen := clampf(snappedf(requested, QUANTUM_M), low, high)
	var final_s := FrontageLoop.wrap_s(loop, prev_s + chosen)
	stations[index]["s"] = final_s
	_refresh_anchor(loop, stations[index])
	for i in stations.size():
		stations[i]["pinned"] = true
	var anchor := FrontageLoop.anchor_for(loop, final_s)
	var record := {
		"kind": &"move_station",
		"block_key": StringName(block.get("key", &"")),
		"index": index,
		"edge_key": StringName(anchor["edge_key"]),
		"t": float(anchor["t"]),
		"s": final_s,
	}
	var result := _finish(block, params, stations, [record], overrides)
	if not bool(result.get("ok", false)):
		return result
	result["width_a"] = LotFronts.front_width(loop, runs, prev_s, final_s)
	result["width_b"] = LotFronts.front_width(loop, runs, final_s, next_s)
	result["clamped"] = absf(final_s - FrontageLoop.wrap_s(loop, new_s)) > 0.01
	result["min_s"] = FrontageLoop.wrap_s(loop, prev_s + low)
	result["max_s"] = FrontageLoop.wrap_s(loop, prev_s + high)
	return result


static func merge(
	block: Dictionary,
	lot_a: StringName,
	lot_b: StringName,
	overrides: Array = []
) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := _base_stations(block, params)
	var index_a := _station_index_of_lot(block, params, stations, lot_a)
	var index_b := _station_index_of_lot(block, params, stations, lot_b)
	if index_a < 0 or index_b < 0 or stations.is_empty():
		return _fail("unknown_lot")
	var count := stations.size()
	if (index_a + 1) % count != index_b:
		return _fail("not_adjacent")
	var remove_index := (index_a + 1) % count
	stations.remove_at(remove_index)
	if stations.is_empty():
		return _fail("nothing_left")
	stations[index_a % stations.size()]["pinned"] = true
	stations[(index_a + 1) % stations.size()]["pinned"] = true
	var record := {
		"kind": &"merge_lots",
		"block_key": StringName(block.get("key", &"")),
		"lot_a": lot_a,
		"lot_b": lot_b,
		"station_index": index_a,
	}
	return _finish(block, params, stations, [record], overrides)


static func split(
	block: Dictionary,
	lot: StringName,
	parts: int = 2,
	overrides: Array = []
) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := _base_stations(block, params)
	var pieces := maxi(2, parts)
	var resolved := _resolved(block, params)
	if stations.is_empty():
		return _fail("unknown_lot")
	var index := _station_index_of_lot(block, params, stations, lot)
	if index < 0:
		return _fail("unknown_lot")
	var count := stations.size()
	var start := float(stations[index]["s"])
	var span := float(stations[(index + 1) % count]["s"]) - start
	var length := float(loop.get("length", 0.0))
	if span <= 0.0:
		span += length
	if span <= EPSILON:
		return _fail("zero_width")
	var cuts: Array = []
	for k in range(1, pieces):
		cuts.append(float(k) / float(pieces))
	var added: Array[Dictionary] = []
	for cut in cuts:
		var station := _station(loop, LotTiler.split_s(loop, resolved, start, start + span, float(cut)), &"lot")
		station["pinned"] = true
		added.append(station)
	stations.append_array(added)
	stations[index % stations.size()]["pinned"] = true
	stations = _sorted(stations)
	var record := {
		"kind": &"split_lot",
		"block_key": StringName(block.get("key", &"")),
		"lot_key": lot,
		"parts": cuts,
		"station_index": index,
	}
	return _finish(block, params, stations, [record], overrides)


static func add_gap(block: Dictionary, s0: float, s1: float, kind: StringName = &"gap") -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return _fail("no_loop")
	var start := FrontageLoop.wrap_s(loop, minf(s0, s1))
	var end := FrontageLoop.wrap_s(loop, maxf(s0, s1))
	if absf(end - start) <= EPSILON:
		return _fail("zero_width")
	var stations := _base_stations(block, params)
	stations = _drop_inside(loop, stations, start, end, end - start)
	stations = _insert_pinned(loop, stations, start, kind)
	stations = _insert_pinned(loop, stations, end, &"lot")
	var anchor := FrontageLoop.anchor_for(loop, start)
	var gap_kind := kind if PlanRecords.GAP_KINDS.has(kind) else &"green"
	var overrides := [{
		"kind": &"add_gap",
		"block_key": StringName(block.get("key", &"")),
		"edge_key": StringName(anchor["edge_key"]),
		"t0": float(anchor["t"]),
		"t1": float(FrontageLoop.anchor_for(loop, end)["t"]),
		"s0": start,
		"s1": end,
		"gap_kind": gap_kind,
		"kind_after": kind,
	}]
	return _finish(block, params, stations, overrides)


static func remove_gap(block: Dictionary, gap_key: StringName) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := _base_stations(block, params)
	# Resolve by the gap's own start station, not by its position in the lot list: freeform
	# lots are emitted first, so a list index is not a station index. Any gap-ish item
	# (gap, plus the path/walk wedges its kind maps to) can be closed this way.
	var lots := LotTiler.tile_with_stations(plain_block(block), params, stations)
	var index := -1
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("key", &"")) != gap_key:
			continue
		if not _is_gap_item(StringName(lot.get("kind", &""))):
			break
		var s0 := float(lot.get("s0", 0.0))
		var candidate := LotTiler.nearest_station(loop, stations, s0)
		if candidate >= 0 and absf(FrontageLoop.cyclic_delta(loop, float(stations[candidate]["s"]) - s0)) <= 0.6:
			index = candidate
		break
	if index < 0:
		return _fail("unknown_gap")
	stations.remove_at(index)
	stations = _sorted(stations)
	var overrides := [{
		"kind": &"remove_gap",
		"block_key": StringName(block.get("key", &"")),
		"gap_key": gap_key,
	}]
	return _finish(block, params, stations, overrides)


static func _is_gap_item(kind: StringName) -> bool:
	return kind == &"gap" or kind == &"path" or kind == &"walk" or kind == &"green" or kind == &"easement"


static func pin(block: Dictionary, index: int) -> Dictionary:
	return _set_pinned(block, index, true)


static func unpin(block: Dictionary, index: int) -> Dictionary:
	return _set_pinned(block, index, false)


static func pin_lot(block: Dictionary, lot_key: StringName) -> Dictionary:
	var params := _params(block)
	var stations := _base_stations(block, params)
	var index := _station_index_of_lot(block, params, stations, lot_key)
	if index < 0:
		return _fail("unknown_lot")
	return _set_pinned(block, index, true)


static func unpin_lot(block: Dictionary, lot_key: StringName) -> Dictionary:
	var params := _params(block)
	var stations := _base_stations(block, params)
	var index := _station_index_of_lot(block, params, stations, lot_key)
	if index < 0:
		return _fail("unknown_lot")
	return _set_pinned(block, index, false)


static func _set_pinned(block: Dictionary, index: int, value: bool) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := _base_stations(block, params)
	if index < 0 or index >= stations.size():
		return _fail("index_out_of_range")
	stations[index]["pinned"] = value
	_refresh_anchor(loop, stations[index])
	var anchor: Dictionary = stations[index].get("anchor", {})
	var overrides := [{
		"kind": &"pin_station" if value else &"unpin_station",
		"block_key": StringName(block.get("key", &"")),
		"edge_key": StringName(anchor.get("edge_key", &"")),
		"t": float(anchor.get("t", 0.0)),
		"index": index,
	}]
	return _finish(block, params, stations, overrides)


## `rear_alley` needs an alley behind the lot and `side_turn` a corner lot; `front` is
## always allowed. The refusal is returned, never pushed as a record.
static func set_garage(block: Dictionary, lot_key: StringName, garage: StringName) -> Dictionary:
	var params := _params(block)
	var base_overrides: Array = block.get("overrides", []) if block.get("overrides", []) is Array else []
	var current := LotTiler.tile(plain_block(block), params, base_overrides)
	var lot := _lot_by_key(current, lot_key)
	if lot.is_empty():
		return _fail("unknown_lot")
	if not PlanParams.GARAGES.has(garage):
		return _fail("unknown_garage")
	if garage != &"front" and not garage_allowed(lot, block, garage):
		return _fail("garage_not_allowed")
	var override := {
		"kind": &"set_lot_garage",
		"block_key": StringName(block.get("key", &"")),
		"lot_key": lot_key,
		"garage": garage,
	}
	var replay: Array = base_overrides.duplicate()
	replay.append(override)
	var lots := LotTiler.tile(plain_block(block), params, replay)
	var coverage := LotTiler.check_coverage(plain_block(block), lots)
	return {
		"ok": bool(coverage.get("ok", false)),
		"reason": "" if bool(coverage.get("ok", false)) else "coverage",
		"overrides": [override],
		"lots": lots,
		"stations": _base_stations(block, params),
		"coverage": coverage,
	}


## True when `garage` is legal for this lot: `rear_alley` only when the lot faces an
## alley on its access side, `side_turn` only on a corner lot.
static func garage_allowed(lot: Dictionary, block: Dictionary, garage: StringName) -> bool:
	if garage == &"front":
		return true
	if garage == &"side_turn":
		return bool(lot.get("corner", false))
	if garage != &"rear_alley":
		return false
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var access_edge := StringName(lot.get("access_edge", &""))
	if access_edge != &"":
		var access := FrontageLoop.stretch_of(loop, access_edge)
		if StringName(access.get("kind", &"")) == FrontageLoop.KIND_ALLEY:
			return true
	for raw in lot.get("frontage_stretches", []):
		if not (raw is Dictionary):
			continue
		var stretch: Dictionary = raw
		if StringName(stretch.get("kind", &"")) == FrontageLoop.KIND_ALLEY:
			return true
	return false


## `set_block_depth` (DESIGN §6.6). The tiler honours the record through
## `LotTiler.block_params()`; the requested depth is clamped to the parameter range.
static func set_block_depth(block: Dictionary, depth_m: float, overrides: Array = []) -> Dictionary:
	if not is_finite(depth_m) or depth_m <= 0.0:
		return _fail("invalid_depth")
	var record := {
		"kind": &"set_block_depth",
		"block_key": StringName(block.get("key", &"")),
		"depth_m": snappedf(depth_m, QUANTUM_M),
	}
	var params := _params(block)
	var effective := LotTiler.block_params(block, params, [record])
	var lots := LotTiler.tile(plain_block(block), effective, overrides)
	var coverage := LotTiler.check_coverage(plain_block(block), lots)
	return {
		"ok": bool(coverage.get("ok", false)),
		"reason": "" if bool(coverage.get("ok", false)) else "coverage",
		"overrides": [record],
		"lots": lots,
		"stations": _base_stations(block, effective),
		"coverage": coverage,
	}


## Turn a freehand polygon into pinned stations. The polygon itself becomes one lot,
## clipped to the block so the coverage invariant still holds. Its station bounds are
## snapped to 0.5 m, which is what makes a freehand lot line up with its neighbours.
static func freeform_to_stations(block: Dictionary, polygon: PackedVector2Array) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var shape := FrontageLoop.polygon_of(polygon)
	if shape.size() < 3 or Geom2D.signed_area(shape) <= 0.0:
		return _fail("invalid_polygon")
	var start := -1.0
	var end := -1.0
	for point in shape:
		var s := _nearest_s(loop, point)
		if start < 0.0:
			start = s
			end = s
		start = minf(start, s)
		end = maxf(end, s)
	if end - start <= EPSILON or end - start >= float(loop.get("length", 0.0)) - 0.5:
		return _fail("polygon_does_not_face_the_block")
	start = FrontageLoop.wrap_s(loop, snappedf(start, QUANTUM_M))
	end = FrontageLoop.wrap_s(loop, snappedf(end, QUANTUM_M))
	var stations := _base_stations(block, params)
	stations = _drop_inside(loop, stations, start, end, fposmod(end - start, float(loop.get("length", 1.0))))
	stations = _insert_pinned(loop, stations, start, &"lot")
	stations = _insert_pinned(loop, stations, end, &"lot")
	var override := {
		"kind": &"freeform_lot",
		"block_key": StringName(block.get("key", &"")),
		"id": LotTiler.freeform_identity(Geom2D.to_ccw(shape)),
		"polygon": Geom2D.to_ccw(shape),
	}
	return _finish(block, params, stations, [override])


static func check_coverage(block: Dictionary, lots: Array) -> Dictionary:
	return LotTiler.check_coverage(block, lots)


## True when the lot line sits on an alley, i.e. the lot backs onto one.
static func lot_backs_onto_alley(block: Dictionary, lot: Dictionary) -> bool:
	return garage_allowed(lot, block, &"rear_alley")


## The lot whose station line is nearest `point`, or {}.
static func lot_at(block: Dictionary, lots: Array, point: Vector2) -> Dictionary:
	var block_key := StringName(block.get("key", &""))
	var best := {}
	var best_area := INF
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) != block_key:
			continue
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		if not Geom2D.point_in_polygon(point, polygon):
			continue
		var area := absf(Geom2D.signed_area(polygon))
		if area < best_area:
			best_area = area
			best = lot
	return best


## `overrides` without the lot records that target `lot_key` (every lot record when it
## is empty). Street, plan and zone records are returned untouched.
static func reset_lots_overrides(overrides: Array, lot_key: StringName = &"") -> Array:
	var out: Array = []
	for raw in overrides:
		if not (raw is Dictionary):
			out.append(raw)
			continue
		var record: Dictionary = raw
		var kind := StringName(record.get("kind", &""))
		if not LOT_OVERRIDE_KINDS.has(kind):
			out.append(raw)
			continue
		if lot_key != &"" and not _record_targets_lot(record, lot_key):
			out.append(raw)
	return out


static func _record_targets_lot(record: Dictionary, lot_key: StringName) -> bool:
	for key in [&"lot_key", &"lot_a", &"lot_b", &"gap_key"]:
		if StringName(record.get(key, &"")) == lot_key:
			return true
	var identity := String(record.get("id", ""))
	if identity.is_empty():
		return false
	return String(lot_key).ends_with("/freeform_" + identity)


static func reflow(stations: Array[Dictionary], loop: Dictionary, params: Dictionary) -> Array[Dictionary]:
	return LotTiler.reflow_stations(stations, loop, params)


## A block dictionary without the in-memory stations, so a replay starts from the same
## generated base the pipeline will use.
static func plain_block(block: Dictionary) -> Dictionary:
	var out := block.duplicate()
	out.erase("stations")
	return out


# --- internals --------------------------------------------------------------


## The stations a replay will start from: the block's generated stations with every
## stored record already applied and re-flowed.
static func _base_stations(block: Dictionary, params: Dictionary) -> Array[Dictionary]:
	var stored: Variant = block.get("overrides", [])
	var overrides: Array = stored if stored is Array else []
	return LotTiler.applied_stations(block, params, overrides)


static func _params(block: Dictionary) -> Dictionary:
	var raw: Variant = block.get("params", {})
	if raw is Dictionary:
		return raw
	return {}


static func _resolved(block: Dictionary, params: Dictionary) -> Dictionary:
	var out := LotTiler.resolve_params(LotTiler.block_params(block, params, block.get("overrides", [])))
	out["full_depth"] = bool(block.get("alley", false))
	return out


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "overrides": [], "lots": [], "stations": [], "coverage": {}}


static func _finish(
	block: Dictionary,
	params: Dictionary,
	stations: Array[Dictionary],
	overrides: Array,
	plan_overrides: Array = []
) -> Dictionary:
	var loop := LotTiler.loop_for(block, params)
	var flowed := reflow(stations, loop, params)
	var freeform: Array[Dictionary] = []
	for raw in overrides:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"freeform_lot":
			freeform.append(raw)
	var lots := LotTiler.tile_with_stations(plain_block(block), params, flowed, freeform)
	var coverage := LotTiler.check_coverage(plain_block(block), lots)
	var ok := bool(coverage.get("ok", false))
	if not plan_overrides.is_empty():
		# The replay is the committed result; the in-memory stations only keep a drag
		# responsive between frames.
		var replay: Array = plan_overrides.duplicate()
		replay.append_array(overrides)
		lots = LotTiler.tile(plain_block(block), params, replay)
		coverage = LotTiler.check_coverage(plain_block(block), lots)
		ok = bool(coverage.get("ok", false))
	return {
		"ok": ok,
		"reason": "" if ok else "coverage",
		"overrides": overrides,
		"lots": lots,
		"stations": flowed,
		"coverage": coverage,
	}


static func _sorted(stations: Array[Dictionary]) -> Array[Dictionary]:
	var out := stations.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return out


static func _station(loop: Dictionary, s: float, kind: StringName) -> Dictionary:
	var anchor := FrontageLoop.anchor_for(loop, s)
	return {
		"s": FrontageLoop.wrap_s(loop, s),
		"pinned": false,
		"kind": kind,
		"edge_key": StringName(anchor["edge_key"]),
		"t": float(anchor["t"]),
		"corner_id": 0,
	}


static func _insert_pinned(
	loop: Dictionary,
	stations: Array[Dictionary],
	s: float,
	kind: StringName,
	key_id: String = ""
) -> Array[Dictionary]:
	var out := stations.duplicate()
	var index := LotTiler.nearest_station(loop, out, s)
	if index >= 0 and absf(FrontageLoop.cyclic_delta(loop, float(out[index]["s"]) - s)) <= 0.1:
		out[index]["pinned"] = true
		out[index]["kind"] = kind
		if key_id != "":
			out[index]["key_id"] = key_id
		_refresh_anchor(loop, out[index])
		return _sorted(out)
	var station := _station(loop, s, kind)
	station["pinned"] = true
	if key_id != "":
		station["key_id"] = key_id
	out.append(station)
	return _sorted(out)


static func _drop_inside(
	loop: Dictionary,
	stations: Array[Dictionary],
	start: float,
	end: float,
	span: float
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for station in stations:
		var offset := fposmod(float(station["s"]) - start, float(loop.get("length", 1.0)))
		if offset > 0.1 and offset < span - 0.1:
			continue
		out.append(station)
	return _sorted(out)


static func _refresh_anchor(loop: Dictionary, station: Dictionary) -> void:
	var anchor := FrontageLoop.anchor_for(loop, float(station["s"]))
	station["edge_key"] = StringName(anchor["edge_key"])
	station["t"] = float(anchor["t"])
	station["anchor"] = anchor


static func _neighbouring_station_s(loop: Dictionary, stations: Array[Dictionary], s: float, direction: int) -> float:
	var index := LotTiler.nearest_station(loop, stations, s)
	if index < 0:
		return s
	var count := stations.size()
	return float(stations[(index + int(direction) + count) % count]["s"])


static func _lot_ending_at(lots: Array, block_key: StringName, s: float) -> StringName:
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) != block_key:
			continue
		if StringName(lot.get("kind", &"lot")) != &"lot":
			continue
		if absf(float(lot.get("s1", 0.0)) - s) <= 0.05:
			return StringName(lot.get("key", &""))
	return &""


static func _lot_starting_at(lots: Array, block_key: StringName, s: float) -> StringName:
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("block_key", &"")) != block_key:
			continue
		if StringName(lot.get("kind", &"lot")) != &"lot":
			continue
		if absf(float(lot.get("s0", 0.0)) - s) <= 0.05:
			return StringName(lot.get("key", &""))
	return &""


static func _placed_lot(lots: Array, center: float, width: float, loop: Dictionary) -> Dictionary:
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON or width <= 0.0:
		return {}
	var start := FrontageLoop.wrap_s(loop, center - width * 0.5)
	var best := {}
	var best_offset := INF
	for raw in lots:
		if not (raw is Dictionary):
			continue
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"lot")) != &"lot":
			continue
		if absf(float(lot.get("frontage_m", 0.0)) - width) > 0.01:
			continue
		var offset := absf(FrontageLoop.cyclic_delta(loop, float(lot.get("s0", 0.0)) - start))
		if offset < best_offset:
			best_offset = offset
			best = lot
	if best_offset > 0.6:
		return {}
	return best


static func _lot_by_key(lots: Array, lot_key: StringName) -> Dictionary:
	for raw in lots:
		if raw is Dictionary and StringName((raw as Dictionary).get("key", &"")) == lot_key:
			return raw
	return {}


static func _station_index_of_lot(
	block: Dictionary,
	params: Dictionary,
	stations: Array[Dictionary],
	lot_key: StringName
) -> int:
	var loop := LotTiler.loop_for(block, params)
	var lots := LotTiler.tile_with_stations(plain_block(block), params, stations)
	var lot := _lot_by_key(lots, lot_key)
	if lot.is_empty():
		return -1
	var s0 := float(lot.get("s0", 0.0))
	var index := LotTiler.nearest_station(loop, stations, s0)
	if index < 0:
		return -1
	if absf(FrontageLoop.cyclic_delta(loop, float(stations[index]["s"]) - s0)) > 0.6:
		return -1
	return index


static func _nearest_s(loop: Dictionary, point: Vector2) -> float:
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON:
		return 0.0
	var best_distance := INF
	var best_s := 0.0
	var samples := maxi(8, int(ceil(length)))
	for i in samples:
		var s := length * float(i) / float(samples)
		var distance := point.distance_to(FrontageLoop.point_at(loop, s))
		if distance < best_distance:
			best_distance = distance
			best_s = s
	return best_s
