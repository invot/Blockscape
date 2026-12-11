class_name LotReflow
extends RefCounted
## CP1.4 - pure edit helpers for the Wave 3 modules (DESIGN.md §6.4 step 6, §6.6).
##
## Every helper takes the block, applies one edit, re-flows the unpinned stations
## between the surrounding pins and re-tiles. It changes nothing in place: it returns
##   {ok: bool, reason: String, overrides: Array, lots: Array, stations: Array}
## so the session can record the override (one history entry per gesture) and keep the
## generated geometry out of the save. A station is anchored as (edge_key, t), so a
## pinned station survives the fronting street moving.
##
## `block["params"]` carries the PlanParams dictionary (DESIGN §6.1). A block that
## already has `stations` (for example a previous helper's returned `stations`) is the
## base state; otherwise LotTiler.default_stations() seeds it.

const QUANTUM_M := 0.5
const EPSILON := 0.0001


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
	var center := FrontageLoop.wrap_s(loop, s_center)
	var start := FrontageLoop.wrap_s(loop, center - width * 0.5)
	var end := FrontageLoop.wrap_s(loop, center + width * 0.5)
	var stations := LotTiler.stations_for(block, params)
	stations = _drop_inside(loop, stations, start, end, width)
	stations = _insert_pinned(loop, stations, start, &"lot")
	stations = _insert_pinned(loop, stations, end, &"lot")
	var overrides := [{
		"kind": &"place_lot",
		"block_key": StringName(block.get("key", &"")),
		"edge_key": FrontageLoop.anchor_for(loop, start)["edge_key"],
		"t": FrontageLoop.anchor_for(loop, start)["t"],
		"s_center": center,
		"width": width,
	}]
	return _finish(block, params, stations, overrides)


static func move_station(block: Dictionary, index: int, new_s: float) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.stations_for(block, params)
	if index < 0 or index >= stations.size():
		return _fail("index_out_of_range")
	var quantised := snappedf(float(new_s), QUANTUM_M)
	stations[index]["s"] = FrontageLoop.wrap_s(loop, quantised)
	stations[index]["pinned"] = true
	_refresh_anchor(loop, stations[index])
	# Pin the two adjacent stations so the pair keeps its total width exactly; only the
	# lots further out re-flow, which is what "drag a lot line" means.
	for offset in [-1, 1]:
		var neighbour := (index + int(offset) + stations.size()) % stations.size()
		stations[neighbour]["pinned"] = true
	stations = _sorted(stations)
	var overrides := [{
		"kind": &"move_station",
		"block_key": StringName(block.get("key", &"")),
		"index": index,
		"s": FrontageLoop.wrap_s(loop, quantised),
	}]
	return _finish(block, params, stations, overrides)


static func merge(block: Dictionary, lot_a: StringName, lot_b: StringName) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.stations_for(block, params)
	var index_a := _lot_index(lot_a)
	var index_b := _lot_index(lot_b)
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
	var overrides := [{
		"kind": &"merge_lots",
		"block_key": StringName(block.get("key", &"")),
		"lot_a": lot_a,
		"lot_b": lot_b,
	}]
	return _finish(block, params, stations, overrides)


static func split(block: Dictionary, lot: StringName, parts: int = 2) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.stations_for(block, params)
	var index := _lot_index(lot)
	var pieces := maxi(2, parts)
	if index < 0 or stations.is_empty():
		return _fail("unknown_lot")
	var count := stations.size()
	var start := float(stations[index]["s"])
	var span := float(stations[(index + 1) % count]["s"]) - start
	var length := float(loop.get("length", 0.0))
	if span <= 0.0:
		span += length
	var added: Array[Dictionary] = []
	for k in range(1, pieces):
		var s := FrontageLoop.wrap_s(loop, start + span * float(k) / float(pieces))
		var station := _station(loop, s, &"lot")
		station["pinned"] = true
		added.append(station)
	stations.append_array(added)
	stations[index % stations.size()]["pinned"] = true
	stations = _sorted(stations)
	var overrides := [{
		"kind": &"split_lot",
		"block_key": StringName(block.get("key", &"")),
		"lot_key": lot,
		"parts": pieces,
	}]
	return _finish(block, params, stations, overrides)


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
	var stations := LotTiler.stations_for(block, params)
	stations = _drop_inside(loop, stations, start, end, end - start)
	stations = _insert_pinned(loop, stations, start, kind)
	stations = _insert_pinned(loop, stations, end, &"lot")
	var overrides := [{
		"kind": &"add_gap",
		"block_key": StringName(block.get("key", &"")),
		"edge_key": FrontageLoop.anchor_for(loop, start)["edge_key"],
		"t0": FrontageLoop.anchor_for(loop, start)["t"],
		"t1": FrontageLoop.anchor_for(loop, end)["t"],
		"s0": start,
		"s1": end,
		"kind_after": kind,
	}]
	return _finish(block, params, stations, overrides)


static func remove_gap(block: Dictionary, gap_key: StringName) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.stations_for(block, params)
	var lots := LotTiler.tile_with_stations(block, params, stations)
	var index := -1
	for i in lots.size():
		if StringName(lots[i].get("key", &"")) == gap_key and StringName(lots[i].get("kind", &"")) == &"gap":
			index = i
			break
	if index < 0:
		return _fail("unknown_gap")
	stations.remove_at(index % stations.size())
	stations = _sorted(stations)
	var overrides := [{
		"kind": &"remove_gap",
		"block_key": StringName(block.get("key", &"")),
		"gap_key": gap_key,
	}]
	return _finish(block, params, stations, overrides)


static func pin(block: Dictionary, index: int) -> Dictionary:
	return _set_pinned(block, index, true)


static func unpin(block: Dictionary, index: int) -> Dictionary:
	return _set_pinned(block, index, false)


static func _set_pinned(block: Dictionary, index: int, value: bool) -> Dictionary:
	var params := _params(block)
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.stations_for(block, params)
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


static func set_garage(block: Dictionary, lot_key: StringName, garage: StringName) -> Dictionary:
	var params := _params(block)
	var stations := LotTiler.stations_for(block, params)
	var override := {
		"kind": &"set_lot_garage",
		"block_key": StringName(block.get("key", &"")),
		"lot_key": lot_key,
		"garage": garage,
	}
	var lots := LotTiler.tile(block, params, [override])
	var found := false
	for lot in lots:
		if StringName(lot.get("key", &"")) == lot_key:
			found = true
			break
	if not found:
		return _fail("unknown_lot")
	var coverage := LotTiler.check_coverage(block, lots)
	return {
		"ok": true,
		"reason": "",
		"overrides": [override],
		"lots": lots,
		"stations": stations,
		"coverage": coverage,
	}


## Turn a freehand polygon into pinned stations. The polygon itself becomes one lot,
## clipped to the block so the coverage invariant still holds.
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
	var stations := LotTiler.stations_for(block, params)
	stations = _drop_inside(loop, stations, start, end, end - start)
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


# --- internals --------------------------------------------------------------


static func _params(block: Dictionary) -> Dictionary:
	var raw: Variant = block.get("params", {})
	if raw is Dictionary:
		return raw
	return {}


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "overrides": [], "lots": [], "stations": []}


static func _finish(
	block: Dictionary,
	params: Dictionary,
	stations: Array[Dictionary],
	overrides: Array
) -> Dictionary:
	var loop := LotTiler.loop_for(block, params)
	var flowed := reflow(stations, loop, params)
	var lots := LotTiler.tile_with_stations(block, params, flowed)
	var coverage := LotTiler.check_coverage(block, lots)
	var ok := bool(coverage.get("ok", false))
	return {
		"ok": ok,
		"reason": "" if ok else "coverage",
		"overrides": overrides,
		"lots": lots,
		"stations": flowed,
		"coverage": coverage,
	}


## DESIGN §6.4 step 6. Pinned stations are fixed; the unpinned stations between two
## pins are spaced evenly by arc length. A slot narrower than min_width absorbs its
## station, so re-flow never leaves a sliver.
static func reflow(stations: Array[Dictionary], loop: Dictionary, params: Dictionary) -> Array[Dictionary]:
	var working := _sorted(stations)
	var length := float(loop.get("length", 0.0))
	if length <= EPSILON or working.size() < 2:
		return working
	var pinned: Array[int] = []
	for i in working.size():
		if bool(working[i].get("pinned", false)):
			pinned.append(i)
	if pinned.size() < 2:
		return working
	var min_width := float(LotTiler.resolve_params(params).min_width_m)
	var drops := {}
	var updates := {}
	for k in pinned.size():
		var a: int = pinned[k]
		var b: int = pinned[(k + 1) % pinned.size()]
		if a == b:
			continue
		var between: Array[int] = []
		var cursor := (a + 1) % working.size()
		while cursor != b and between.size() < working.size():
			between.append(cursor)
			cursor = (cursor + 1) % working.size()
		if between.is_empty():
			continue
		var start := float(working[a]["s"])
		var span := float(working[b]["s"]) - start
		if span <= 0.0:
			span += length
		var slots := between.size()
		var slot := span / float(slots + 1)
		while slots > 0 and slot < min_width - EPSILON:
			drops[between[slots - 1]] = true
			slots -= 1
			slot = span / float(slots + 1)
		for j in slots:
			updates[between[j]] = FrontageLoop.wrap_s(loop, start + slot * float(j + 1))
	var out: Array[Dictionary] = []
	for i in working.size():
		if drops.has(i):
			continue
		var station: Dictionary = working[i].duplicate()
		if updates.has(i):
			station["s"] = updates[i]
			_refresh_anchor(loop, station)
		out.append(station)
	return _sorted(out)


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
	kind: StringName
) -> Array[Dictionary]:
	var out := stations.duplicate()
	var index := LotTiler.nearest_station(loop, out, s)
	if index >= 0 and absf(FrontageLoop.cyclic_delta(loop, float(out[index]["s"]) - s)) <= 0.1:
		out[index]["pinned"] = true
		out[index]["kind"] = kind
		_refresh_anchor(loop, out[index])
		return _sorted(out)
	var station := _station(loop, s, kind)
	station["pinned"] = true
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


static func _lot_index(lot_key: StringName) -> int:
	var text := String(lot_key)
	var slash := text.rfind("/lot_")
	if slash < 0:
		return -1
	return int(text.substr(slash + 5))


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
