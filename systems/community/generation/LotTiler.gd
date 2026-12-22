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

## cos 45 degrees: one of a lot's four sides is always at least this close to its front.
const FRONT_SQUARE_DOT := 0.7
const DEFAULT_LOT_WIDTH_M := 15.2
const DEFAULT_LOT_DEPTH_M := 33.5
const HARD_MIN_WIDTH_M := 9.1
const DEFAULT_MIN_DEPTH_M := 15.2
## Lots may run this much past the target depth so the land behind them is not left over.
const MAX_DEPTH_RATIO := 1.6
const DEFAULT_SETBACKS := Vector3(7.6, 1.5, 6.1)
const COVERAGE_TOLERANCE := 0.005
const OVERLAP_TOLERANCE_M2 := 0.05
## The largest overlap two EMITTED items may share. The independent QA gate reports any
## overlap above 0.01 m², so emission keeps a 2x margin instead of borrowing the 0.05 m²
## reporting tolerance of `check_coverage()`. This is an emission epsilon, never a test
## tolerance: it only decides whether a candidate still has to be split before it becomes
## an item. Measured before it: fuzz case 1 (`lot_11` x `commons_36`) 0.0483 m² and case 3
## (`lot_15` x `commons_28`) 0.0343 m² through the merge branch, both above the QA gate.
const EMIT_OVERLAP_M2 := 0.005
const CORE_EPSILON_M2 := 0.5
## The completion path's own floor. `CORE_EPSILON_M2` is the "small enough to ignore" area
## for a *decision* (merge this sliver into a neighbour), not for typing: a block can be
## 0.59 m² short in pieces of 0.2 m² each, and every stage that dropped those left an area
## error with no untyped row to explain it (measured: fuzz case 112, `remnant_da1e4f05`,
## err 0.0081 in every pattern while `check_coverage()` reported nothing uncovered).
const RESIDUE_MIN_M2 := 0.01
const CORE_MERGE_M2 := 2.0
## CP5.3 review-fix: the hairline slit that frees an island from a leftover region, the
## minimum y-distance between two slits (closer islands share one), and the split bound.
const SLIT_HALF_M := 0.0005
const SPUR_HALF_M := 0.01
## Two sides of a ring nearer than this touch. Below the 1 mm slits, above float noise.
const TOUCH_M := 0.0001

const SLIT_SPACING_M := 0.5
const FAN_PARTS := 2
const SPLIT_LIMIT := 64
## Items the sliver clean-up may re-tile per block, over all its attempts.
const SLIVER_RETILE_BUDGET := 450
const STATION_EPSILON := 0.05
const STRIP_STEP_M := 3.0
## Two frontage stretches this close in length are a tie; a real street or alley wins it.
const FRONTAGE_TIE_M := 0.001


# --- parameters -------------------------------------------------------------


static func resolve_params(params: Dictionary) -> Dictionary:
	var width := float(params.get("lot_width_m", DEFAULT_LOT_WIDTH_M))
	var configured := not str(params.get("land_use", "")).is_empty()
	var out := {
		"lot_width_m": width,
		"configured": configured,
		# Plans built before this rule keep their leftovers, so edits diff against what stands.
		"absorb": configured and int(params.get("layout", 1)) >= 3,
		"tidy": FrontageLoop.stands_back(params),
		"wedges": FrontageLoop.wraps_heads(params) and str(params.get("pattern", "")) == "courts",
		"lots_first": configured and not bool(params.get("perimeter_street", false)),
		"lot_depth_m": float(params.get("lot_depth_m", DEFAULT_LOT_DEPTH_M)),
		"min_width_m": float(params.get("min_width_m", maxf(0.6 * width, HARD_MIN_WIDTH_M))),
		"min_depth_m": float(params.get("min_depth_m", DEFAULT_MIN_DEPTH_M)),
		"setbacks_m": params.get("setbacks_m", DEFAULT_SETBACKS),
		"garage": StringName(params.get("garage", &"front")),
		"rear_alleys": bool(params.get("rear_alleys", false)),
		"zone": int(params.get("zone", 0)),
		"corner_lot_width_m": float(params.get("corner_lot_width_m", width)),
		"alley_access_tolerance_m": float(params.get("alley_access_tolerance_m", 4.0)),
		"max_depth_m": float(params.get("max_depth_m",
			float(params.get("lot_depth_m", DEFAULT_LOT_DEPTH_M)) * MAX_DEPTH_RATIO)),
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

	p["full_depth"] = bool(block.get("alley", false))
	var runs := LotFronts.build(loop, p)
	for index in runs.size():
		var cuts := LotFronts.divide(loop, runs, index, p)
		for k in cuts.size():
			var station := _seed(loop, FrontageLoop.wrap_s(loop, cuts[k]), 0)
			station["kind"] = &"lot"
			# The ends of a run are where two rows meet, not lines between two lots.
			station["fixed"] = k == 0 or k == cuts.size() - 1
			out.append(station)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	if out.size() > 1 and float(out[0]["s"]) + length - float(out[-1]["s"]) <= 0.2:
		out.remove_at(out.size() - 1)
	return _dedupe_stations(out)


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
	# `set_block_depth` is an override (DESIGN §6.6), so it resolves before the depth is
	# read, and the committed path and PlanEvaluator's `_block_params` agree.
	var effective := block_params(block, params, overrides)
	var p := resolve_params(effective)
	if bool(block.get("remnant", false)):
		return _remnant_items(block, p)
	var stations := applied_stations(block, effective, overrides)
	var freeform: Array[Dictionary] = []
	for raw in overrides:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"freeform_lot":
			if _matches_block(raw, block):
				freeform.append(raw)
	var lots := tile_with_stations(block, effective, stations, freeform)
	# HV1.3: a generated sliver joins its frontage neighbour by dropping the station
	# between them and re-tiling, so the merged lot is the tiler's own exact geometry.
	# A block the player shaped by hand keeps its lots exactly (slivers stay advisories).
	if not _hand_shaped(block, overrides):
		var refused: Array[int] = []
		# Every attempt re-tiles the whole block, about 0.25 s for 70 items on a 1000-point ring.
		# The clean-up is cosmetic and gets a fixed amount of work: at least six attempts there.
		var budget := SLIVER_RETILE_BUDGET
		var cancelled: Callable = params.get("cancelled", Callable())
		for _pass in stations.size() * 2:
			budget -= lots.size()
			if budget < 0 or (cancelled.is_valid() and bool(cancelled.call())):
				break
			var victim := _sliver_station(lots, stations, p, refused)
			if victim < 0:
				break
			var fewer: Array[Dictionary] = stations.duplicate()
			fewer.remove_at(victim)
			var retiled := tile_with_stations(block, effective, fewer, freeform)
			if _sliver_count(retiled, p) >= _sliver_count(lots, p) or not _partitions(block, retiled):
				# Dropping this divider leaves as many slivers, or untyped land: keep it.
				refused.append(int(roundf(float(stations[victim].get("s", 0.0)) * 1000.0)))
				continue
			stations = fewer
			lots = retiled
			refused.clear()
		if bool(p.absorb):
			lots = _absorb_scraps(lots, block_holes(block), p)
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


const HAND_SHAPED_KINDS: Array[StringName] = [
	&"move_station", &"pin_station", &"split_lot", &"merge_lots", &"place_lot",
	&"freeform_lot", &"add_gap", &"remove_gap",
]


static func _hand_shaped(block: Dictionary, overrides: Array) -> bool:
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if HAND_SHAPED_KINDS.has(StringName(str(record.get("kind", &"")))) and _matches_block(record, block):
			return true
	return false


# --- sliver merge (HUD v2 HV1.3, PROPOSAL §8.5) --------------------------------------

## A sliver against the zone's own targets: smaller than a quarter of a target lot, or
## narrower than half the target width and under 60 % of a target lot. A narrow-lot pattern keeps its narrow lots;
## the 1-34 m² remnants PROPOSAL §4 measured are far under both floors.
const SLIVER_WIDTH_RATIO := 0.5
const SLIVER_AREA_RATIO := 0.25
const SLIVER_NARROW_AREA_RATIO := 0.6
## Two lots are frontage neighbours when one's s1 meets the other's s0 within this.
const SLIVER_TOUCH_M := 0.05


## The index of the station to drop so the smallest generated sliver joins its smaller
## frontage neighbour, or -1. Pinned stations and non-lot items (gaps, alleys, paths)
## never go, so a merge never crosses a gap, alley or street.
static func _sliver_station(
	lots: Array[Dictionary], stations: Array[Dictionary], p: Dictionary, refused: Array[int] = []
) -> int:
	var order: Array[int] = []
	for index in lots.size():
		if _is_sliver(lots[index], p) and lots[index].has("s0"):
			order.append(index)
	order.sort_custom(func(a: int, b: int) -> bool:
		return float(lots[a].get("area_m2", 0.0)) < float(lots[b].get("area_m2", 0.0)))
	for index in order:
		var station := _sliver_merge_station(lots, stations, index, refused)
		if station >= 0:
			return station
	return -1


static func _sliver_count(lots: Array[Dictionary], p: Dictionary) -> int:
	var count := 0
	for lot in lots:
		if _is_sliver(lot, p):
			count += 1
	return count


## True when the items still cover the block with no overlap and no untyped land.
static func _partitions(block: Dictionary, lots: Array[Dictionary]) -> bool:
	var coverage := check_coverage(block, lots)
	return bool(coverage.get("ok", false)) \
			and (coverage.get("untyped", []) as Array).is_empty() \
			and (coverage.get("overlaps", []) as Array).is_empty()


static func _sliver_merge_station(
	lots: Array[Dictionary], stations: Array[Dictionary], best_lot: int, refused: Array[int]
) -> int:
	var sliver := lots[best_lot]
	var before := _lot_ending_at(lots, float(sliver["s0"]))
	var after := _lot_starting_at(lots, float(sliver["s1"]))
	var options: Array = []
	if before >= 0:
		options.append([float(lots[before].get("area_m2", 0.0)), _sliver_station_index(stations, float(sliver["s0"]))])
	if after >= 0:
		options.append([float(lots[after].get("area_m2", 0.0)), _sliver_station_index(stations, float(sliver["s1"]))])
	options.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for option in options:
		var station := int(option[1])
		if station >= 0 and refused.has(int(roundf(float(stations[station].get("s", 0.0)) * 1000.0))):
			continue
		if station >= 0 and not bool(stations[station].get("pinned", false)) \
				and not bool(stations[station].get("fixed", false)) \
				and StringName(str(stations[station].get("kind", &"lot"))) in [&"lot", &""]:
			return station
	return -1


static func _lot_ending_at(lots: Array[Dictionary], s: float) -> int:
	for index in lots.size():
		var lot := lots[index]
		if StringName(str(lot.get("kind", &"lot"))) == &"lot" and lot.has("s1") \
				and not _is_manual(lot) and absf(float(lot["s1"]) - s) <= SLIVER_TOUCH_M:
			return index
	return -1


static func _lot_starting_at(lots: Array[Dictionary], s: float) -> int:
	for index in lots.size():
		var lot := lots[index]
		if StringName(str(lot.get("kind", &"lot"))) == &"lot" and lot.has("s0") \
				and not _is_manual(lot) and absf(float(lot["s0"]) - s) <= SLIVER_TOUCH_M:
			return index
	return -1


static func _sliver_station_index(stations: Array[Dictionary], s: float) -> int:
	for index in stations.size():
		if absf(float(stations[index].get("s", -1.0)) - s) <= SLIVER_TOUCH_M:
			return index
	return -1


static func _is_sliver(lot: Dictionary, p: Dictionary) -> bool:
	if StringName(str(lot.get("kind", &"lot"))) != &"lot":
		return false
	if _is_manual(lot):
		return false
	var width := float(lot.get("frontage_m", 0.0))
	var area := float(lot.get("area_m2", 0.0))
	var target_width := float(p.get("lot_width_m", 15.0))
	var target_depth := float(p.get("lot_depth_m", 30.0))
	var target_area := target_width * target_depth
	# Fold a triangle or hooked remnant below the planner's minimum area
	# into its neighbour, provided the new division still covers the block.
	if bool(p.get("configured", false)) and area < 0.4 * width * float(lot.get("depth_m", 0.0)):
		return true
	if area < SLIVER_AREA_RATIO * target_area:
		return true
	# A cul-de-sac wedge is narrow at the street and full-sized behind it: narrow alone
	# is not a sliver, narrow and small is.
	return width > 0.0 and width < SLIVER_WIDTH_RATIO * target_width \
			and area < SLIVER_NARROW_AREA_RATIO * target_area


## Pinned lots and lots the player placed or drew are never merged.
static func _is_manual(lot: Dictionary) -> bool:
	if bool(lot.get("pinned", false)) or bool(lot.get("manual", false)):
		return true
	var key := String(lot.get("key", ""))
	return key.contains("/freeform_") or key.contains("/place_")


## A remnant block - a piece under `min_block_area_m2` - is typed, not tiled: one commons
## item covering its buildable area, no frontage, no access, no lot. DESIGN §6.4 keeps
## every remaining polygon typed, so the piece is visible instead of silently dropped.
static func _remnant_items(block: Dictionary, p: Dictionary) -> Array[Dictionary]:
	var block_key := StringName(str(block.get("key", &"")))
	var polygon := block_polygon(block)
	if polygon.size() < 3:
		return []
	# A remnant can carry a hole (a zone inside it). Emitting the outer would cover reserved
	# land, so the remnant is emitted as one commons item per buildable part instead.
	var lots: Array[Dictionary] = []
	for piece in _subtract_pieces([polygon], block_holes(block), false):
		if Geom2D.signed_area(piece) <= CORE_EPSILON_M2:
			continue
		var parts: Array[PackedVector2Array] = []
		if _is_simple(piece):
			parts.append(piece)
		else:
			parts = _simple_parts(piece)
		for part in parts:
			_emit_commons(block_key, lots, part, p)
	# A remnant is typed, not tiled, so it never reached `_append_core()`: without the same
	# final pass a piece its split could not describe stayed untyped (measured: fuzz case 112,
	# `remnant_da1e4f05` uncovered 0.59 m² in every pattern). The residue is emitted as
	# commons, exactly, from the items that actually exist.
	return _finalize_items(block_key, block, lots, p)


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
	var region := _buildable_region(outer, holes)
	var block_key := StringName(block.get("key", &"block"))
	var length := float(loop.get("length", 0.0))
	var lots: Array[Dictionary] = []
	var placed: Array[PackedVector2Array] = []
	if outer.size() < 3 or length <= STATION_EPSILON:
		return lots
	if stations.is_empty() and freeform_lots.is_empty():
		# Too shallow for a lot on any side: the block is green space, not a hole in the plan.
		return _append_core(block_key, block, loop, lots, p)

	for raw in freeform_lots:
		var record: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(record.get("polygon", PackedVector2Array()))
		if polygon.size() < 3:
			continue
		var pieces := _subtract_pieces(region, holes, false)
		pieces = _subtract_pieces(pieces, placed, false)
		var cut := _intersect_with(polygon, pieces)
		if cut.is_empty():
			continue
		var freeform_chosen := _simple_largest(cut)
		var freeform_poly := _hole_free(freeform_chosen["polygon"], holes)
		if absf(Geom2D.signed_area(freeform_poly)) <= CORE_EPSILON_M2:
			continue
		if _overlaps_placed(placed, freeform_poly):
			var clear := _subtract_pieces([freeform_poly], _union_rings(placed), false)
			if clear.is_empty():
				continue
			freeform_poly = _hole_free(_simple_largest(clear)["polygon"], holes)
			if absf(Geom2D.signed_area(freeform_poly)) <= CORE_EPSILON_M2 \
					or _overlaps_placed(placed, freeform_poly):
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
	var runs := LotFronts.build(loop, p)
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
		var strip := LotFronts.strip(loop, runs, s0, s1, p)
		if strip.size() < 3:
			continue
		var clean := bool(p.get("tidy", false))
		var polygon := _claim(strip, region, holes, placed, clean)
		# Two lots share their whole dividing line, and now and then the clipper loses most of a
		# lot to an edge that coincides. Pulling the outline in by millimetres settles it.
		if absf(Geom2D.signed_area(polygon)) < _claimable(strip, region, holes, placed) * 0.9:
			for step in [0.003, 0.01]:
				for inset in Geometry2D.offset_polygon(strip, -float(step)):
					var retry := _claim(Geom2D.to_ccw(inset), region, holes, placed, clean)
					if absf(Geom2D.signed_area(retry)) > absf(Geom2D.signed_area(polygon)):
						polygon = retry
		if polygon.size() < 3:
			continue
		var lot := _make_lot(block_key, loop, station, s0, s1, polygon, p, lots.size(), &"", runs)
		lot["kind"] = kind if kind != &"" else &"lot"
		if _gap_station_kind(StringName(lot["kind"])):
			# A gap is as wide as it was opened, round a corner included; it faces no one street.
			lot["frontage_m"] = maxf(0.0, s1 - s0)
		lots.append(lot)
		placed.append(polygon)

	_demote_unserved(lots)
	return _append_core(block_key, block, loop, lots, p)


## The land a strip gets: clipped to the block, clear of the lots already placed, or empty.
static func _claim(
	strip: PackedVector2Array,
	region: Array[PackedVector2Array],
	holes: Array[PackedVector2Array],
	placed: Array[PackedVector2Array],
	clean: bool = false
) -> PackedVector2Array:
	var none := PackedVector2Array()
	var pieces := _intersect_with(strip, region)
	pieces = _subtract_pieces(pieces, holes, false)
	pieces = _subtract_pieces(pieces, placed, false)
	if clean:
		pieces = _opened_out(pieces)
	if pieces.is_empty():
		return none
	var chosen := _simple_largest(pieces)
	var polygon := _hole_free(chosen["polygon"], holes)
	if absf(Geom2D.signed_area(polygon)) <= CORE_EPSILON_M2:
		return none
	# The strip is subtracted against the placed rings, but Clipper can hand back a lobe
	# that survives when the two share a nearly-coincident edge: measured on fuzz case 35,
	# `lot_3` (a 4.115 m² triangle) sat wholly inside `lot_15` (11.138 m²). Normalize every
	# candidate before it becomes an item - subtract the placed rings and keep only the
	# clear remainder - so an item can never overlap a placed one, split choice or not.
	if _overlaps_placed(placed, polygon):
		var clear := _subtract_pieces([polygon], _union_rings(placed), false)
		if clear.is_empty():
			return none
		polygon = _hole_free(_simple_largest(clear)["polygon"], holes)
		# A hairline that survives both subtractions is shaved off; the lot is never lost to it.
		polygon = _without_overlap(polygon, placed)
		if polygon.size() < 3 or absf(Geom2D.signed_area(polygon)) <= CORE_EPSILON_M2:
			return none
	return polygon


## Two back lines a few millimetres apart leave a lot joined to hairline spurs at single points.
## Such a ring is not simple, and splitting it would keep one convex part of the lot. Shrinking
## it a touch and growing it back drops the spurs and keeps the lot whole.
static func _opened_out(pieces: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for piece in pieces:
		if _is_simple(piece):
			out.append(piece)
			continue
		var whole := absf(Geom2D.signed_area(piece))
		var kept: Array[PackedVector2Array] = []
		var area := 0.0
		var holed := false
		for core in Geometry2D.offset_polygon(piece, -SPUR_HALF_M, Geometry2D.JOIN_MITER):
			for grown in Geometry2D.offset_polygon(core, SPUR_HALF_M, Geometry2D.JOIN_MITER):
				# A clockwise ring is a hole. Kept as a ring of its own it would count as land.
				holed = holed or Geom2D.signed_area(grown) < 0.0
				var ring := Geom2D.to_ccw(FrontageLoop.clean_ring(grown))
				if ring.size() >= 3 and _is_simple(ring):
					kept.append(ring)
					area += absf(Geom2D.signed_area(ring))
		if holed or kept.is_empty() or area < whole * 0.9:
			out.append(piece)
		else:
			out.append_array(kept)
	return out


## How much land a strip should get, measured one ring at a time.
static func _claimable(
	strip: PackedVector2Array,
	region: Array[PackedVector2Array],
	holes: Array[PackedVector2Array],
	placed: Array[PackedVector2Array]
) -> float:
	return _intersection_area(strip, region) - _intersection_area(strip, holes) \
		- _intersection_area(strip, placed)


static func _demote_unserved(lots: Array[Dictionary]) -> void:
	for lot in lots:
		if StringName(lot.get("kind", &"")) != &"lot":
			continue
		if _has_legal_access(lot):
			continue
		lot["kind"] = &"commons"
		lot["role"] = &"commons"
		lot["access_edge"] = &""
		lot["frontage_edge"] = &""
		lot["garage"] = &""


## A lot is served when its own record names an access edge, or when any of its frontage
## stretches names a real street or alley edge. A `boundary`, `zone` or `gap` stretch
## carries an empty `edge_key` by construction (FrontageLoop.classify), so it cannot serve.
static func _has_legal_access(lot: Dictionary) -> bool:
	if StringName(lot.get("access_edge", &"")) != &"":
		return true
	if StringName(lot.get("frontage_edge", &"")) != &"":
		return true
	for raw in (lot.get("frontage_stretches", []) as Array):
		if raw is Dictionary and StringName((raw as Dictionary).get("edge_key", &"")) != &"":
			return true
	return false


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
	key_override: StringName = &"",
	runs: Array[Dictionary] = []
) -> Dictionary:
	var lot_key := key_override
	if lot_key == &"":
		var key_id := String(station.get("key_id", ""))
		if key_id != "":
			lot_key = StringName("%s/place_%s" % [String(block_key), key_id])
		else:
			lot_key = StringName("%s/lot_%d" % [String(block_key), index])
	# The lot faces the street along [front_a, front_b]. An end lot also runs round the corner
	# and along the next side, which is its flank and never counts as frontage.
	var front := LotFronts.front_span(loop, runs, s0, s1)
	var front_a := s0 if front.is_empty() else float(front["a"])
	var front_b := s1 if front.is_empty() else float(front["b"])
	var midpoint_s := (front_a + front_b) * 0.5
	var spans: Array[Dictionary] = []
	if front_b > front_a:
		spans = FrontageLoop.spans(loop, front_a, front_b)
	var front_spans := spans.size()
	for flank in [[s0, front_a], [front_b, s1]]:
		if float(flank[1]) - float(flank[0]) < 1.0:
			continue
		for raw in FrontageLoop.spans(loop, flank[0], flank[1]):
			if StringName(raw.get("edge_key", &"")) != &"" and float(raw["s1"]) - float(raw["s0"]) >= 1.0:
				spans.append(raw)
	var frontage_edge := StringName(station.get("edge_key", &""))
	var best_span := 0.0
	var best_rank := -1
	var frontage_stretches: Array[Dictionary] = []
	var corner := spans.size() > front_spans
	for span_index in spans.size():
		var span: Dictionary = spans[span_index]
		var span_len := float(span["s1"]) - float(span["s0"])
		if _buildable(StringName(span["kind"])):
			frontage_stretches.append({
				"edge_key": StringName(span.get("edge_key", &"")),
				"kind": StringName(span.get("kind", &"")),
				"length_m": span_len,
			})
			# CP5.5: a corner lot's two frontages can be exactly as long as each other.
			# Measured on repro cases 113 and 163: 15.2 m of `boundary` listed first and
			# 15.2 m of `g:link:1` second; the strict `>` kept the boundary, so the lot kept
			# an empty `frontage_edge` even though it fronts a real street. Length still
			# decides; a real street or alley only breaks an exact tie (1 mm).
			var rank := 0 if StringName(span.get("edge_key", &"")) == &"" else 1
			if span_index >= front_spans:
				continue
			if span_len > best_span + FRONTAGE_TIE_M \
					or (absf(span_len - best_span) <= FRONTAGE_TIE_M and rank > best_rank):
				best_span = span_len
				best_rank = rank
				frontage_edge = StringName(span.get("edge_key", frontage_edge))

	var depth := float(p.lot_depth_m) if front.is_empty() \
		else LotFronts.depth_at(loop, runs, int(front["run"]), midpoint_s, p)
	var ray := FrontageLoop.inward_ray(loop, midpoint_s)
	var rear_point: Vector2 = (ray["origin"] as Vector2) + (ray["direction"] as Vector2) * depth
	var alley_key := _nearest_alley(loop, rear_point, float(p.get("alley_access_tolerance_m", 3.0)))
	var access_edge := frontage_edge
	var garage := StringName(p.garage)
	if alley_key != &"":
		access_edge = alley_key
	# DESIGN §6.1/§6.4.8: `rear_alley` is FORCED on an alley lot unless the garage is pinned,
	# and the access is resolved above (rear-alley proximity, then the lot's own frontage
	# including the serving fallback). One assignment after the access is known: `side_turn`
	# is a street-corner garage and `PlanParams.GARAGES` is front/rear_alley/side_turn only, so
	# a corner's `side_turn` does not survive an alley access (S2-PLAYABLE: 24 lots with
	# genuine alley access, 12 of them left on a front garage).
	if not bool(station.get("garage_pinned", false)) \
			and _serves_from_alley(loop, access_edge, frontage_stretches):
		garage = &"rear_alley"
	elif corner and garage == &"side_turn":
		garage = &"side_turn"

	var area := absf(Geom2D.signed_area(polygon))
	var lot := {
		"key": lot_key,
		"block_key": block_key,
		"kind": &"lot",
		"polygon": Geom2D.to_ccw(polygon),
		"s0": s0,
		"s1": s1,
		# The middle of the street front. An end lot also covers the corner and its flank, so
		# halfway between `s0` and `s1` can be round the corner.
		"front_s": midpoint_s,
		# From the lot straight out to its street: where a building's front door faces.
		"front_dir": _squared_front(polygon, -(ray["direction"] as Vector2)),
		"frontage_m": maxf(0.0, front_b - front_a),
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


## Whether the edge that serves this lot is an alley: the resolved access edge when it names
## one, else the `frontage_stretches` fallback `_has_legal_access()` accepts.
static func _serves_from_alley(
	loop: Dictionary, access_edge: StringName, stretches: Array[Dictionary]
) -> bool:
	if access_edge != &"":
		for raw in loop.get("stretches", []) as Array:
			var stretch: Dictionary = raw
			if StringName(stretch.get("edge_key", &"")) != access_edge:
				continue
			return StringName(stretch.get("kind", &"")) == FrontageLoop.KIND_ALLEY
	for entry in stretches:
		if StringName(entry.get("edge_key", &"")) != &"" \
				and StringName(entry.get("kind", &"")) == FrontageLoop.KIND_ALLEY:
			return true
	return false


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
	_emit_leftover(block_key, block, lots, p)
	# A merge can leave a sliver behind (measured: 0.594 m² on the garden_suburb preset),
	# and the allocator must not leave area that `check_coverage()` will call uncovered.
	# One more pass with the final item set closes it; when nothing is left the second pass
	# finds no piece and costs one subtraction.
	_emit_leftover(block_key, block, lots, p)
	# Final pass: every item leaves as one simple ring, inside the block's land and clear of
	# the items before it; whatever that trims away is emitted as commons exactly.
	lots = _finalize_items(block_key, block, lots, p)
	if bool(p.get("tidy", false)):
		_tidy_commons(lots, block_holes(block), p)
	return lots


## Left-over land the clipper hands back in pieces goes back together as one open space, and
## one too small to be a lot joins the lot beside it.
static func _tidy_commons(
	lots: Array[Dictionary], holes: Array[PackedVector2Array], p: Dictionary
) -> void:
	var merged := true
	while merged:
		merged = false
		for i in lots.size():
			if i >= lots.size():
				break
			if StringName(lots[i]["kind"]) != &"commons" or bool(lots[i].get("pinned", false)):
				continue
			var j := i + 1
			while j < lots.size():
				if StringName(lots[j]["kind"]) == &"commons" and not bool(lots[j].get("pinned", false)):
					var ring := _joined_ring(lots[i]["polygon"], lots[j]["polygon"], holes)
					if ring.size() >= 3 and not _overlaps_other_lots(_without(lots, j), i, ring):
						lots[i]["polygon"] = ring
						lots[i]["area_m2"] = absf(Geom2D.signed_area(ring))
						lots.remove_at(j)
						merged = true
						continue
				j += 1
	var i := lots.size() - 1
	while i >= 0:
		var item := lots[i]
		if StringName(item["kind"]) == &"commons" and not bool(item.get("pinned", false)) \
				and float(item["area_m2"]) <= 0.6 * float(p.lot_width_m) * float(p.lot_depth_m) \
				and _join_neighbour(_without(lots, i), item["polygon"], holes, p):
			lots.remove_at(i)
		i -= 1
	for item in lots:
		if StringName(item["kind"]) == &"commons" and not (item["issues"] as Array).is_empty():
			var centroid := _centroid(item["polygon"])
			((item["issues"] as Array)[0] as Dictionary)["suggested_cut"] = _suggested_cut(item["polygon"], centroid)


static func _without(lots: Array[Dictionary], index: int) -> Array[Dictionary]:
	var out := lots.duplicate()
	out.remove_at(index)
	return out


## Two rings as one simple ring, or empty when they only touch at a point or not at all.
static func _joined_ring(
	first: PackedVector2Array, second: PackedVector2Array, holes: Array[PackedVector2Array]
) -> PackedVector2Array:
	var none := PackedVector2Array()
	if not _bounds(first).grow(0.1).intersects(_bounds(second)):
		return none
	var parts := Geometry2D.merge_polygons(first, second)
	if parts.size() != 1:
		return none
	var ring := Geom2D.to_ccw(FrontageLoop.clean_ring(parts[0]))
	var apart := absf(Geom2D.signed_area(first)) + absf(Geom2D.signed_area(second))
	if ring.size() < 3 or not _is_simple(ring) or _intersection_area(ring, holes) > EMIT_OVERLAP_M2 \
			or absf(absf(Geom2D.signed_area(ring)) - apart) > 0.05:
		return none
	return ring


## The rings an item is clipped against. A simple block ring is used as-is, so every clean
## block keeps the exact clip sequence it had; a self-touching one is normalized first,
## because clipping against it is not well defined: fuzz case 129's 162-vertex outer handed
## back a strip that the next intersection with the same ring placed 0.52 m² outside it.
static func _buildable_region(
	outer: PackedVector2Array, holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	if outer.size() < 3:
		return []
	if _is_simple(outer):
		return [outer]
	return _land_pieces(outer, holes)


## Stage 1 of the land split: the block outer clipped against its holes, each piece described
## as simple rings. No recovery callback anywhere in it - this is the ONLY region work the
## residual path may reach, because the recovery below feeds `_land_pieces()` itself. Calling
## `_buildable_region()` or `_land_pieces()` from `_residual_parts()` closes the cycle
## `_land_pieces -> _residual_parts -> _buildable_region -> _land_pieces`; that measured as a
## stack overflow on 269 of the six-land repro rows.
static func _base_land(
	outer: PackedVector2Array, holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	return _cover_parts(_subtract_pieces([outer], holes, false), holes)


## The block's buildable land as simple, disjoint rings, normalized once.
##
## Clipping against the raw block ring is only well defined while that ring is simple: fuzz
## case 129's 162-vertex outer is not, and an item clipped against it was measured 0.52 m²
## outside the same ring by the next intersection. The split parts are therefore what items
## are clipped against, and anything the split cannot describe is recovered with the exact
## residual `check_coverage()` uses, so the land always spans `outer - holes`.
##
## The recovery is one-way: `_residual_parts()` only ever receives rings, never a region
## query, so no stage below this function can call back into it.
static func _land_pieces(
	outer: PackedVector2Array, holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var land := _base_land(outer, holes)
	var want := _region_area(outer, holes)
	var have := 0.0
	for piece in land:
		have += absf(Geom2D.signed_area(piece))
	if want - have > CORE_EPSILON_M2:
		land.append_array(_residual_parts(outer, holes, land))
	return land


## The largest simple ring among `pieces`, splitting a non-simple one first.
static func _largest_simple(pieces: Array[PackedVector2Array]) -> PackedVector2Array:
	var best := PackedVector2Array()
	var best_area := 0.0
	for piece in pieces:
		if piece.size() < 3:
			continue
		var parts: Array[PackedVector2Array] = []
		if _is_simple(piece):
			parts.append(piece)
		else:
			parts = _simple_parts(piece)
		for part in parts:
			var area := absf(Geom2D.signed_area(part))
			if area > best_area and _is_simple(part):
				best_area = area
				best = part
	return best


## Emission boundary: an item leaves the tiler as ONE simple ring, inside the block's land
## and clear of every item before it. What a repair trims away is not dropped - the exact
## residue pass after it types it as commons, so the block stays fully typed.
##
## Measured before this pass: fuzz case 19 emitted `commons_26` (a 1.206 m² keyhole ring)
## and `commons_28` (0.5164 m², exactly its inner loop), because `intersect_polygons()` on
## the raw ring read the loop as covered while the subtraction read it as two tilted parts;
## case 129's `lot_0` left its block by 0.52 m². Both are emission defects, so they are
## repaired here rather than inside the check.
static func _finalize_items(
	block_key: StringName,
	block: Dictionary,
	lots: Array[Dictionary],
	p: Dictionary
) -> Array[Dictionary]:
	var outer := block_polygon(block)
	var holes := block_holes(block)
	if outer.size() >= 3:
		var land := _land_pieces(outer, holes)
		if not land.is_empty():
			var kept: Array[Dictionary] = []
			var accepted: Array[PackedVector2Array] = []
			# Parts of a non-simple ring that are not kept as the item itself. They are the
			# item's own area, so they are typed as commons below instead of being dropped:
			# dropping them is what left fuzz case 3 with 11.18 m² uncovered.
			var extra: Array[PackedVector2Array] = []
			for lot in lots:
				var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
				var pinned := bool(lot.get("pinned", false))
				if ring.size() < 3:
					# An accepted record is never thrown away: a pinned item with no usable ring
					# is kept as it is, so a user's edit cannot silently vanish from the plan.
					if pinned:
						kept.append(lot)
					continue
				var current := ring
				var damaged := false
				if not _is_simple(current):
					var parts := _simple_parts(current)
					var largest := _largest_simple(parts)
					if largest.is_empty():
						damaged = true
					else:
						for part in parts:
							if part != largest:
								extra.append(part)
						current = largest
				if not damaged:
					var outside := absf(Geom2D.signed_area(current)) \
						- _intersection_area(current, land)
					if outside > EMIT_OVERLAP_M2:
						var clipped := _largest_simple(_intersect_with(current, land))
						if clipped.is_empty():
							damaged = true
						else:
							current = clipped
				if not damaged and _overlaps_placed(accepted, current):
					var clear := _largest_simple(
						_subtract_pieces([current], _union_rings(accepted), false))
					if clear.is_empty():
						damaged = true
					else:
						current = clear
				if damaged:
					if not pinned:
						continue
					current = ring
				if current != ring:
					lot["polygon"] = Geom2D.to_ccw(current)
					lot["area_m2"] = absf(Geom2D.signed_area(current))
				accepted.append(Geom2D.to_ccw(current))
				kept.append(lot)
			lots = kept
			if bool(block.get("remnant", false)):
				# DESIGN §6.4: a remnant block is typed, never tiled - every row it emits is
				# `commons`, through the same contained/disjoint path as any other item.
				for lot in lots:
					lot["kind"] = &"commons"
					lot["role"] = &"commons"
					lot["frontage_edge"] = &""
					lot["access_edge"] = &""
					lot["garage"] = &""
			for part in extra:
				for clear in _isolate(part, accepted, 2):
					_emit_commons(block_key, lots, clear, p)
	_cover_residue(block_key, block, lots, p)
	return lots


## Compare the buildable polygon with the polygons actually emitted and type every uncovered
## simple part as commons.
##
## The absorb branch of `_emit_leftover` can grow a lot without covering the whole sliver it
## took, and a piece can disappear between `_disjoint_parts` passes; both leave a block short
## with no untyped row (`mixed_400` measured 7.28 %, 14.40 % and 4.79 % with outside 0 and
## overlaps 0). This pass works from the emitted set instead of from the leftover pipeline,
## so what is left is by construction disjoint from every item and inside the buildable land.
static func _cover_residue(
	block_key: StringName,
	block: Dictionary,
	lots: Array[Dictionary],
	p: Dictionary
) -> void:
	var outer := block_polygon(block)
	var holes := block_holes(block)
	var buildable := _region_area(outer, holes)
	if buildable <= CORE_EPSILON_M2:
		return
	var typed := 0.0
	for lot in lots:
		typed += absf(Geom2D.signed_area(FrontageLoop.polygon_of(lot["polygon"])))
	# The gate is the CHECK's own reporting floor, not the relative area tolerance: an
	# uncovered piece over `CORE_EPSILON_M2` fails `check_coverage()` however small a share of
	# the block it is. Measured on fuzz case 76: a real 0.96 m² gap was skipped because it was
	# 0.048 % of a 2113 m² block, and the oracle still reported it.
	if absf(typed - buildable) <= CORE_EPSILON_M2:
		return
	for _guard in 3:
		# Everything already in `lots` when the residual is cut is subtracted from it, so a
		# piece can only clash with an item emitted EARLIER IN THIS PASS. Testing it against
		# the pre-existing items as well contradicts the subtraction that produced it:
		# measured on fuzz case 3, a real 11.18 m² gap was dropped by a phantom hit against a
		# self-touching merged ring that did not cover it.
		var base := lots.size()
		var items: Array[PackedVector2Array] = []
		# Items Clipper cannot subtract exactly: a non-simple ring has no well-defined
		# interior, so the residual above was cut against its merged stand-in and a piece can
		# still land on it under the gate's own reading of the raw ring (measured: case 162,
		# `commons_98` 0.0361 m² inside the non-simple `commons_96` while every split-part
		# test read it clear). They are checked against the piece AS STORED.
		var rough: Array[PackedVector2Array] = []
		for lot in lots:
			var ring := FrontageLoop.polygon_of(lot["polygon"])
			if ring.size() >= 3:
				items.append(ring)
				if not _is_simple(ring):
					rough.append(ring)
		var pieces := _residual_parts(outer, holes, items)
		if pieces.is_empty():
			# The union path can report the block as covered while the typed area is short by
			# more than the check's own floor (see `_residual_parts()`): retry item by item
			# once, still clipped and still guarded against every item, instead of leaving
			# the shortfall untyped. Measured on mixed_400/`block_94a3b180`: 6.18 m2 of a
			# 814.31 m2 block, err 0.0076, with `untyped=0` - the gap was invisible.
			pieces = _residual_parts(outer, holes, items, false)
		if pieces.is_empty():
			return
		for piece in pieces:
			# Last check against the CURRENT item set: a commons emitted earlier in this same
			# pass is already in `lots` but was not in the snapshot the residual was cut from.
			# Whatever the piece still touches is subtracted and only the clear remainder is
			# emitted: an item ring that Clipper handed back non-simple can survive the
			# residual subtraction, and a commons on top of a lot is a Gate 4 overlap. Dropping
			# the whole piece was the earlier behaviour and it left `block_31149304` 192.03 m2
			# untyped (its two residuals overlapped `lot_5` by 26.04 m2 and 21.94 m2).
			var fresh: Array[PackedVector2Array] = []
			for index in range(base, lots.size()):
				var ring := FrontageLoop.polygon_of(lots[index]["polygon"])
				if ring.size() >= 3:
					fresh.append(ring)
			if fresh.is_empty() or not _overlaps_placed(fresh, piece):
				# `_without_overlap()` returns the piece unchanged when it is clear of `rough`,
				# so a block without a non-simple item keeps its exact ring.
				var safe := _without_overlap(piece, rough)
				if safe.size() >= 3:
					_emit_commons(block_key, lots, safe, p)
				continue
			for clear in _isolate(piece, fresh, 2):
				var safe := _without_overlap(clear, rough)
				if safe.size() >= 3:
					_emit_commons(block_key, lots, safe, p)


## Every uncovered piece as simple rings that also exclude the block's holes. Nothing is
## dropped except pieces under the core epsilon; a keyhole ring is slit apart first, and a
## hole inside a piece is opened with the same 1 mm corridor `_hole_free` uses, because a
## `clip_polygons()` result keeps the subject filled and would hand the hole back as land.
static func _cover_parts(
	pieces: Array[PackedVector2Array], holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for piece in pieces:
		if Geom2D.signed_area(piece) <= RESIDUE_MIN_M2:
			continue
		var parts: Array[PackedVector2Array] = []
		if _is_simple(piece):
			parts.append(piece)
		else:
			parts = _simple_parts(piece)
		for part in parts:
			var piece_area := absf(Geom2D.signed_area(part))
			if piece_area <= RESIDUE_MIN_M2:
				continue
			# A residual that IS a reserved hole (the items frame it) is not buildable land.
			# `_hole_free()` cannot describe it either: opening a hole out of a ring that
			# equals the hole leaves nothing, so it hands the ring back unchanged and the
			# reserved area would be emitted as commons (cp14 zone-hole fixture).
			if _intersection_area(part, holes) >= piece_area * 0.99:
				continue
			var clipped := _hole_free(Geom2D.to_ccw(part), holes)
			var clipped_area := absf(Geom2D.signed_area(clipped)) if clipped.size() >= 3 else 0.0
			# `_hole_free()` keeps ONE ring, so a hole it cannot open cleanly comes back as the
			# largest piece of its own subtraction - the hole. Reserved land is never an item, so
			# the part is split against every hole at once and each resulting piece kept.
			if clipped.size() >= 3 and clipped_area > RESIDUE_MIN_M2 \
					and _intersection_area(clipped, holes) >= clipped_area * 0.99:
				out.append_array(_open_parts(Geom2D.to_ccw(part), holes))
				continue
			if clipped.size() >= 3 and clipped_area > RESIDUE_MIN_M2:
				out.append(clipped)
	return out


## The buildable land that no item covers, computed from rings that are already known.
##
## CONTRACT: this function is a leaf. It clips the `outer` it is given and touches nothing
## that computes land - no `_buildable_region()`, no `_land_pieces()`, no `_base_land()`.
## `_land_pieces()` calls this to recover what the split could not describe, so any region
## query here would close the cycle and recurse until the stack dies (measured: 269 stack
## overflows across the six-land repro rows before the cycle was cut).
##
## Items are subtracted as ONE merged region, so a positive result is land no item covers and
## a negative result is the merged ring sitting inside the subject, i.e. area already typed:
## the negative is collected into `removed` and opened out of the positive, never re-clipped
## as land (a re-clipped hole reads as land and hands back a phantom piece - measured on
## mixed_400: completion commons overlapping lots by 143.97 m2 and 190.61 m2).
static func _residual_parts(
	outer: PackedVector2Array,
	holes: Array[PackedVector2Array],
	items: Array[PackedVector2Array],
	merged: bool = true
) -> Array[PackedVector2Array]:
	var positives: Array[PackedVector2Array] = [outer]
	# An item fully inside the ring comes back as `[ring, -item]`: the positive is the ring
	# with the item as a hole, and the negative is the item itself. Dropping the negative does
	# NOT subtract the item - the ring keeps spanning it - so both are kept and the item is
	# opened out of the ring afterwards with the same corridor `_hole_free` uses.
	var removed: Array[PackedVector2Array] = []
	# The items are subtracted as ONE merged region, exactly as `check_coverage()` measures
	# what is uncovered. Item by item, a ring of items that encloses a gap leaves the gap
	# inside a keyhole and the residual then reads as covered: measured on fuzz case 3
	# (`block_2ac50503`), 11.18 m² of real land was never typed while the item-by-item
	# residual reported 0.12 m².
	# `merged` is the normal path. The fallback (`false`) subtracts the items one at a time,
	# for the case where the merged union reads as covering ground no item carries: a merge
	# that returns a self-touching ring counts the touched lobe twice (measured on
	# mixed_400/`block_94a3b180`: one 37-vertex union member read 351.29 m2 against 345.79 m2
	# of real items, so the union measured 5.50 m2 larger than the item sum and the residual
	# reported the block as covered while 6.18 m2 carried no item).
	var union: Array[PackedVector2Array] = _union_rings(items) if merged else items
	for cutter in union:
		var next: Array[PackedVector2Array] = []
		for ring in positives:
			for part in Geometry2D.clip_polygons(ring, cutter):
				var cleaned := FrontageLoop.clean_ring(part)
				if cleaned.size() < 3:
					continue
				var signed := Geom2D.signed_area(cleaned)
				if signed > RESIDUE_MIN_M2:
					next.append(cleaned)
				elif signed < -RESIDUE_MIN_M2:
					removed.append(Geom2D.to_ccw(cleaned))
		positives = next
		if positives.is_empty():
			return []
	var excluded: Array[PackedVector2Array] = []
	excluded.append_array(holes)
	excluded.append_array(removed)
	var cut: Array[PackedVector2Array] = []
	for piece in positives:
		cut.append_array(_halved(piece, holes))
	var covered := _cover_parts(cut, excluded)
	# Clearance is already proven by the loop above, but only against the MERGED rings: a
	# merged ring that is self-touching leaves a sliver of its own boundary inside the
	# residual (measured: fuzz case 3, the real 11.18 m² gap carried a 0.0343 m² overlap with
	# `lot_15`). Trimming against each SIMPLE item is exact - `intersect_polygons()` is only
	# untrustworthy for a non-simple ring, and those are left to the merged subtraction
	# instead of being split into parts that invent area.
	var blockers: Array[PackedVector2Array] = []
	for item in items:
		if item.size() >= 3 and _is_simple(item):
			blockers.append(item)
	var out: Array[PackedVector2Array] = []
	for piece in covered:
		var clear: Array[PackedVector2Array] = [piece]
		if not blockers.is_empty():
			clear = _subtract_pieces([piece], blockers, false)
		for candidate in clear:
			out.append(_without_overlap(candidate, blockers))
	return out


## A residue piece that still overlaps an item under `intersect_polygons()` - the operation
## the QA gate reads - is inset by a hairline until it does not.
##
## Clipper's two entry points can disagree on a shared boundary: measured on fuzz case 3, a
## 0.0343 m² patch of `commons_28` read as overlapping `lot_15` while subtracting either the
## lot or the sliver itself (`clip_polygons()`) removed nothing at all. A gap is the wrong
## answer and dropping the piece leaves real land untyped, so the piece is shrunk instead:
## the first step that reads clear wins, and the band it removes is ~0.03 m² - orders below
## the 0.5 % area gate.
static func _without_overlap(
	piece: PackedVector2Array, blockers: Array[PackedVector2Array]
) -> PackedVector2Array:
	if blockers.is_empty() or not _overlaps_placed(blockers, piece):
		return piece
	for step in [0.002, 0.005, 0.01, 0.02]:
		var parts: Array[PackedVector2Array] = []
		for raw in Geometry2D.offset_polygon(piece, -float(step)):
			var cleaned := FrontageLoop.clean_ring(raw)
			if cleaned.size() >= 3 and _is_simple(cleaned) \
					and absf(Geom2D.signed_area(cleaned)) > RESIDUE_MIN_M2:
				parts.append(cleaned)
		var candidate := _largest(parts)
		if candidate.is_empty():
			continue
		if not _overlaps_placed(blockers, candidate):
			return candidate
	# Every inset still reads as overlapping, so this piece is a boundary sliver the item
	# already covers under the gate's own reading: emitting it would BE the overlap, and
	# dropping it loses nothing that the item does not already type.
	return PackedVector2Array()


## One item as simple cutters: a keyhole ring is split first, because clipping against a
## non-simple ring is what leaves covered area behind.
static func _cutters_of(item: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if item.size() < 3:
		return out
	if _is_simple(item):
		out.append(Geom2D.to_ccw(item))
	else:
		out.append_array(_simple_parts(item))
	return out


## Positive-only difference. A negative part is the cutter sitting inside the ring, i.e. that
## area is already covered, and it is dropped instead of being clipped again as land.
static func _subtract_clip(
	pieces: Array[PackedVector2Array], cutter: PackedVector2Array
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for ring in pieces:
		for part in Geometry2D.clip_polygons(ring, cutter):
			var cleaned := FrontageLoop.clean_ring(part)
			if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > CORE_EPSILON_M2:
				out.append(cleaned)
	return out


## `piece` with every item it still touches subtracted, recursively. Returns only simple
## rings that intersect no item, so a completion commons can never land on a lot.
static func _isolate(
	piece: PackedVector2Array, items: Array[PackedVector2Array], depth: int
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if depth < 0 or absf(Geom2D.signed_area(piece)) <= RESIDUE_MIN_M2:
		return out
	# Compare against the item's SIMPLE parts, not its raw ring: a self-intersecting item
	# (`mixed_400/block_31149304/lot_8` measured simple=false) has no well-defined interior, so
	# `intersect_polygons()` against it reports area where the ring does not actually cover,
	# and the guard then rejected a residual that was in fact clear.
	var hits: Array[PackedVector2Array] = []
	for item in items:
		for cutter in _cutters_of(item):
			var area := 0.0
			for part in Geometry2D.intersect_polygons(piece, cutter):
				area += absf(Geom2D.signed_area(part))
			# Strict on purpose: a residual that still touches an item by more than the
			# emission margin is split, not emitted on top of it. The old 0.5 m² epsilon
			# let a whole 0.5164 m² commons through on fuzz case 19.
			if area > EMIT_OVERLAP_M2:
				hits.append(cutter)
				break
	if hits.is_empty():
		if _is_simple(piece):
			out.append(piece)
		else:
			out.append_array(_simple_parts(piece))
		return out
	var remaining: Array[PackedVector2Array] = [piece]
	for hit in hits:
		for cutter in _cutters_of(hit):
			remaining = _subtract_clip(remaining, cutter)
	for part in remaining:
		out.append_array(_isolate(part, items, depth - 1))
	return out


## One typed commons item. The single place that builds the record, so the completion pass
## and a remnant block cannot drift apart.
static func _emit_commons(
	block_key: StringName,
	lots: Array[Dictionary],
	piece: PackedVector2Array,
	p: Dictionary
) -> void:
	var area := absf(Geom2D.signed_area(piece))
	if area <= RESIDUE_MIN_M2:
		return
	var commons_key := StringName("%s/commons_%d" % [String(block_key), lots.size()])
	var centroid := _centroid(piece)
	var depth := 0.0
	for point in piece:
		depth = maxf(depth, point.distance_to(centroid))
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
		"issues": [{
			"code": &"block_too_deep",
			"severity": &"advisory",
			"reason": "Uncovered buildable area kept as commons so the block stays fully typed.",
			"target_key": commons_key,
			"suggested_cut": _suggested_cut(piece, centroid),
		}],
		"corner": false,
		"frontage_stretches": [],
		"anchor": {"edge_key": &"", "t": 0.0},
	})


static func _emit_leftover(
	block_key: StringName,
	block: Dictionary,
	lots: Array[Dictionary],
	p: Dictionary
) -> void:
	var outer := block_polygon(block)
	var holes := block_holes(block)
	var cutters: Array[PackedVector2Array] = []
	for lot in lots:
		var polygon := FrontageLoop.polygon_of(lot["polygon"])
		if polygon.size() >= 3:
			cutters.append(polygon)
	var remaining := _subtract_pieces(_buildable_region(outer, holes), holes, false)
	# CP5.3 follow-up: subtract the lots as ONE merged region, not as 30+ separate
	# cutters. Lots share their divider edges exactly, and subtracting that many rings that
	# touch the subject edge-on leaves self-touching residuals: measured on a 150 m grid
	# block, `remaining` came back with a 1520 m² NON-SIMPLE piece that covered two lots
	# and grew a `commons` item overlapping 12 lot pairs (items summed to 148 % of the
	# block). The union has the same area as its parts and one clean boundary, so what is
	# left over is disjoint from every lot by construction.
	remaining = _subtract_pieces(remaining, _union_rings(cutters), false)
	for piece in _leftover_parts(remaining, holes, cutters):
		var area := Geom2D.signed_area(piece)
		if area <= CORE_EPSILON_M2:
			continue
		if area <= 0.6 * float(p.lot_width_m) * float(p.lot_depth_m) and _join_neighbour(lots, piece, holes, p):
			continue
		if area <= CORE_MERGE_M2 and not lots.is_empty():
			var target := _nearest_lot(lots, _centroid(piece))
			if target >= 0:
				var merged := Geometry2D.merge_polygons(FrontageLoop.polygon_of(lots[target]["polygon"]), piece)
				if merged.size() == 1:
					var polygon := _hole_free(Geom2D.to_ccw(FrontageLoop.clean_ring(merged[0])), holes)
					# A merge of two touching rings can hand back a ring that repeats a vertex.
					# Storing it as a lot leaves an item whose `intersect_polygons()` reading and
					# whose subtraction disagree (measured on fuzz case 3: a 35.43 m² lot ring
					# whose split is 9.89 + 17.35 + 8.11 m²). An item is one simple ring, so the
					# merged ring is split and only a simple result is stored.
					if not _is_simple(polygon):
						polygon = _largest_simple([polygon])
					if polygon.size() < 3:
						polygon = PackedVector2Array()
					if polygon.size() >= 3 and not _overlaps_other_lots(lots, target, polygon):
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
		var commons_polygon := _hole_free(Geom2D.to_ccw(piece), holes)
		if commons_polygon.size() < 3:
			continue
		# The split lots can hand back a keyhole lobe that is one of the placed lots; typing
		# it as commons created an item exactly on top of a lot (alley_grid: 1 overlap).
		var rings: Array[PackedVector2Array] = []
		for lot in lots:
			var ring := FrontageLoop.polygon_of(lot["polygon"])
			if ring.size() >= 3:
				rings.append(ring)
		if _overlaps_placed(rings, commons_polygon):
			continue
		lots.append({
			"key": commons_key,
			"block_key": block_key,
			"kind": &"commons",
			"polygon": commons_polygon,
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


## Give a left-over corner to the lot it shares most of its edge with. A long thin strip that
## touches many lots a little is refused, so no lot grows a tail.
static func _join_neighbour(
	lots: Array[Dictionary], piece: PackedVector2Array, holes: Array[PackedVector2Array], p: Dictionary,
	cap_ratio: float = 2.0, share_ratio: float = 0.2
) -> bool:
	var edge := _perimeter(piece)
	var box := _bounds(piece).grow(0.1)
	var best := -1
	var best_shared := maxf(edge * share_ratio, 0.5)
	var cap := cap_ratio * float(p.lot_width_m) * float(p.lot_depth_m)
	var best_ring := PackedVector2Array()
	for index in lots.size():
		var lot := lots[index]
		if StringName(lot.get("kind", &"")) != &"lot" or _is_manual(lot):
			continue
		var ring := FrontageLoop.polygon_of(lot["polygon"])
		if not box.intersects(_bounds(ring)):
			continue
		var merged := Geometry2D.merge_polygons(ring, piece)
		if merged.size() != 1:
			continue
		var joined := Geom2D.to_ccw(FrontageLoop.clean_ring(merged[0]))
		var shared := (_perimeter(ring) + edge - _perimeter(joined)) * 0.5
		if shared <= best_shared or not _is_simple(joined) or absf(Geom2D.signed_area(joined)) > cap:
			continue
		if _intersection_area(joined, holes) > EMIT_OVERLAP_M2 or _overlaps_other_lots(lots, index, joined):
			continue
		best = index
		best_shared = shared
		best_ring = joined
	if best < 0:
		return false
	lots[best]["polygon"] = best_ring
	lots[best]["area_m2"] = absf(Geom2D.signed_area(best_ring))
	return true


# --- scraps -------------------------------------------------------------------

## Against one target lot: leftover land up to this size, and lots under this size, are
## folded into the neighbour they share the longest line with.
const SCRAP_COMMONS_RATIO := 1.6
const SCRAP_LOT_RATIO := 0.45
## A corner lot that takes in its wedge may run this large, and needs less shared line.
const SCRAP_JOINED_RATIO := 2.8
const SCRAP_SHARE_RATIO := 0.1


## A wedge of open land or a stub lot reads as a mistake on the map. Each one joins the lot
## beside it when the two still make one simple outline no bigger than two target lots;
## anything larger, or cut off from every lot, stays as it is.
static func _absorb_scraps(
	lots: Array[Dictionary], holes: Array[PackedVector2Array], p: Dictionary
) -> Array[Dictionary]:
	var target := float(p.lot_width_m) * float(p.lot_depth_m)
	var out := lots
	var index := out.size() - 1
	while index >= 0:
		var item := out[index]
		var kind := StringName(item.get("kind", &""))
		var ratio := SCRAP_COMMONS_RATIO if kind == &"commons" else SCRAP_LOT_RATIO
		if (kind == &"commons" or kind == &"lot") and not _is_manual(item) \
				and not bool(item.get("pinned", false)):
			var ring := FrontageLoop.polygon_of(item["polygon"])
			if absf(Geom2D.signed_area(ring)) <= target * ratio:
				var rest := _without(out, index)
				if _join_neighbour(rest, ring, holes, p, SCRAP_JOINED_RATIO, SCRAP_SHARE_RATIO):
					out = rest
		index -= 1
	return _deepen_lots(out, holes, p)


## Open land behind a row of lots that no street reaches becomes their back gardens: each
## lot takes what lies straight behind it, between its own side lines, up to one more lot
## depth. Whatever no lot can take stays commons.
static func _deepen_lots(
	lots: Array[Dictionary], holes: Array[PackedVector2Array], p: Dictionary
) -> Array[Dictionary]:
	var cap := SCRAP_JOINED_RATIO * float(p.lot_width_m) * float(p.lot_depth_m)
	var out: Array[Dictionary] = []
	var spare: Array[Dictionary] = []
	for item in lots:
		if StringName(item.get("kind", &"")) == &"commons" and not bool(item.get("pinned", false)) \
				and float(item.get("area_m2", 0.0)) > CORE_MERGE_M2:
			spare.append(item)
		else:
			out.append(item)
	for item in spare:
		var left: Array[PackedVector2Array] = [FrontageLoop.polygon_of(item["polygon"])]
		var box := _bounds(left[0]).grow(0.5)
		var taken := false
		for index in out.size():
			var lot := out[index]
			if StringName(lot.get("kind", &"")) != &"lot" or _is_manual(lot):
				continue
			var ring := FrontageLoop.polygon_of(lot["polygon"])
			var front: Vector2 = lot.get("front_dir", Vector2.ZERO)
			if front.is_zero_approx() or not box.intersects(_bounds(ring)):
				continue
			var swept := ring.duplicate()
			for point in ring:
				swept.append(point - front.normalized() * float(p.lot_depth_m))
			var behind := Geometry2D.convex_hull(swept)
			behind.remove_at(behind.size() - 1)
			for slot in left.size():
				var grown := _take_behind(out, index, left[slot], behind, holes, cap)
				if grown.is_empty():
					continue
				left[slot] = grown["rest"]
				for extra: PackedVector2Array in grown["more"]:
					left.append(extra)
				taken = true
				break
		if not taken:
			out.append(item)
			continue
		var part := 0
		for ring in left:
			var area := absf(Geom2D.signed_area(ring))
			if ring.size() < 3 or area <= RESIDUE_MIN_M2:
				continue
			var rest := item.duplicate(true)
			rest["polygon"] = ring
			rest["area_m2"] = area
			if part > 0:
				rest["key"] = StringName("%s_%d" % [String(item["key"]), part])
			for issue in rest.get("issues", []):
				issue["target_key"] = rest["key"]
			out.append(rest)
			part += 1
	return out


## Grows lot `index` into the part of `spare` inside `behind`. Returns {} when nothing
## clean can be taken, else {"rest": the spare land's largest piece, "more": the others}.
static func _take_behind(
	lots: Array[Dictionary], index: int, spare: PackedVector2Array, behind: PackedVector2Array,
	holes: Array[PackedVector2Array], cap: float
) -> Dictionary:
	if spare.size() < 3:
		return {}
	var ring := FrontageLoop.polygon_of(lots[index]["polygon"])
	for piece: PackedVector2Array in Geometry2D.intersect_polygons(spare, behind):
		if piece.size() < 3 or absf(Geom2D.signed_area(piece)) < CORE_MERGE_M2:
			continue
		var merged := Geometry2D.merge_polygons(ring, piece)
		if merged.size() != 1:
			continue
		var joined := Geom2D.to_ccw(FrontageLoop.clean_ring(merged[0]))
		if absf(Geom2D.signed_area(joined)) > cap or not _is_simple(joined):
			continue
		if _intersection_area(joined, holes) > EMIT_OVERLAP_M2 or _overlaps_other_lots(lots, index, joined):
			continue
		var rest: Array[PackedVector2Array] = []
		var holed := false
		for remain: PackedVector2Array in Geometry2D.clip_polygons(spare, piece):
			if Geometry2D.is_polygon_clockwise(remain):
				holed = true
			elif remain.size() >= 3:
				rest.append(Geom2D.to_ccw(remain))
		if holed:
			continue
		var grown := lots[index].duplicate()
		grown["polygon"] = joined
		grown["area_m2"] = absf(Geom2D.signed_area(joined))
		lots[index] = grown
		var first := PackedVector2Array()
		if not rest.is_empty():
			first = rest.pop_front()
		return {"rest": first, "more": rest}
	return {}


static func _perimeter(ring: PackedVector2Array) -> float:
	var total := 0.0
	for i in ring.size():
		total += ring[i].distance_to(ring[(i + 1) % ring.size()])
	return total


## CP5.3 review-fix: the leftover of a block, as simple rings that nothing else covers.
##
## Clipper returns a region that contains islands as a *keyhole* ring - a non-simple ring
## that walks the outer boundary into each hole and back - and an item is one simple ring,
## so a keyhole cannot be emitted. It also hands back positive twins: on the 400 m mixed
## plan a block whose items already tile it came back with a 318 m² positive ring that was
## exactly `lot_145`'s area, which was then emitted as `commons` on top of the lot (the
## last three Gate 4 failures). Both are the same question - is this piece really
## uncovered? - so a piece is kept only when its centroid is outside every hole and every
## item, and a non-simple piece is split into simple convex parts with
## `Geometry2D.decompose_polygon_in_convex()` (an existing engine helper: the parts are
## simple, disjoint and sum to the ring's area). No schema change, no reserved area lost:
## a genuinely uncovered core is kept whole, and only a piece that something already
## covers is dropped.
static func _leftover_parts(
	pieces: Array[PackedVector2Array],
	holes: Array[PackedVector2Array],
	items: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for piece in pieces:
		if Geom2D.signed_area(piece) <= CORE_EPSILON_M2:
			continue
		var parts: Array[PackedVector2Array] = []
		if _is_simple(piece):
			parts.append(piece)
		else:
			parts = _simple_parts(piece)
		for part in parts:
			# The buildable area is the block minus its holes: a piece that straddles a zone
			# hole keeps the part outside it (that reserved area is still commons) instead
			# of being dropped on a centroid test.
			for buildable_part in _subtract_pieces(_halved(part, holes), holes, false):
				if absf(Geom2D.signed_area(buildable_part)) <= CORE_EPSILON_M2:
					continue
				out.append_array(_disjoint_parts(buildable_part, items, 2))
	return out


## `piece`, cut in two through every hole that lies wholly inside it. Subtracting such a hole
## would hand it back as a second ring, which is then typed as land, and a slit to it can
## pinch shut. Cut through the hole, each half just has a bite out of one side.
static func _halved(
	piece: PackedVector2Array, holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = [piece]
	for hole in holes:
		var next: Array[PackedVector2Array] = []
		for part in out:
			var bounds := _bounds(part)
			if not bounds.encloses(_bounds(hole)) or not _hole_covered(part, hole):
				next.append(part)
				continue
			var middle := _centroid(hole).x
			for side: Vector2 in [Vector2(bounds.position.x - 1.0, middle), Vector2(middle, bounds.end.x + 1.0)]:
				next.append_array(_intersect_with(PackedVector2Array([
					Vector2(side.x, bounds.position.y - 1.0), Vector2(side.y, bounds.position.y - 1.0),
					Vector2(side.y, bounds.end.y + 1.0), Vector2(side.x, bounds.end.y + 1.0),
				]), [part] as Array[PackedVector2Array]))
		out = next
	return out


## Split a keyhole ring into simple, non-overlapping rings.
##
## `decompose_polygon_in_convex()` returns nothing for a self-touching ring (measured: the
## 38 943 m² core of `block_250e5383/alley_a` came back with 0 parts), so the ring is first
## split at its repeated vertices into the loops it is made of - the outer boundary and one
## loop per island - and then each island is cut free of the outer boundary with a hairline
## slit across the region. An annulus is not a simple ring, but an annulus with one slit is,
## so what comes back is a set of simple rings whose areas sum to the original minus the
## slits (1 mm wide: ~0.3 m² on a 300 m region, three orders of magnitude below the 0.5 %
## coverage tolerance). Nothing is dropped here; the caller decides what is covered.
static func _simple_parts(piece: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var islands: Array[PackedVector2Array] = []
	var outer := PackedVector2Array()
	for loop in _split_self_touching(piece):
		var signed := Geom2D.signed_area(loop)
		if signed > CORE_EPSILON_M2 and outer.is_empty():
			outer = loop
		elif signed < -CORE_EPSILON_M2:
			islands.append(loop)
		elif signed > CORE_EPSILON_M2:
			# A second positive loop is a detached lobe: it is already simple.
			out.append_array(_convex_parts(loop))
	if outer.is_empty():
		# No loop of the split was a usable boundary: the ring is self-intersecting rather
		# than self-touching (`mixed_400/block_19d8977d`, 22 vertices, 56.55 m2).
		return _clipper_parts(piece)
	var pieces: Array[PackedVector2Array] = [outer]
	if not islands.is_empty():
		pieces = _slit_apart(outer, islands)
	for part in pieces:
		out.append_array(_convex_parts(part))
	if out.is_empty():
		return _clipper_parts(piece)
	return out


## Last resort for a ring neither the repeated-vertex split nor the island slits describe
## (measured on `mixed_400/block_19d8977d`: a 22-vertex, 56.55 m2 residual came back empty
## and the completion pass then left the block 7.28 % short with no untyped row). Clipper
## normalizes its subject, so intersecting the ring with itself yields the simple rings of
## its filled interior; that partition is exact, not a tolerance.
static func _clipper_parts(piece: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if absf(Geom2D.signed_area(piece)) <= CORE_EPSILON_M2:
		return out
	var subject := Geom2D.to_ccw(piece)
	# Union with itself (not `clip_polygons`, which SUBTRACTS the second polygon and would
	# hand back nothing for `a - a`): Clipper's union normalizes a self-intersecting subject
	# into the simple rings of its filled interior.
	for raw_part in Geometry2D.merge_polygons(subject, subject):
		var cleaned := FrontageLoop.clean_ring(raw_part)
		if cleaned.size() < 3:
			continue
		if Geom2D.signed_area(cleaned) <= CORE_EPSILON_M2:
			continue
		var convex := _convex_parts(cleaned)
		out.append_array(convex if not convex.is_empty() else [cleaned] as Array[PackedVector2Array])
	return out


## Cut every island free of `region` with a 1 mm horizontal slit at the island's centroid.
## The slit spans the region's bounds, so one slit frees every island it crosses.
static func _slit_apart(
	region: PackedVector2Array, islands: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var bounds := _bounds(region)
	var levels: Array[float] = []
	for island in islands:
		var y := _centroid(island).y
		var known := false
		for other in levels:
			if absf(other - y) < SLIT_SPACING_M:
				known = true
				break
		if not known:
			levels.append(y)
	var out: Array[PackedVector2Array] = [region]
	for y in levels:
		var slit := PackedVector2Array([
			Vector2(bounds.position.x - 1.0, y - SLIT_HALF_M),
			Vector2(bounds.end.x + 1.0, y - SLIT_HALF_M),
			Vector2(bounds.end.x + 1.0, y + SLIT_HALF_M),
			Vector2(bounds.position.x - 1.0, y + SLIT_HALF_M),
		])
		out = _subtract_pieces(out, [slit], false)
	return out


## The simple convex parts of a simple ring; the ring itself when it is already simple and
## the decomposition refuses it.
static func _convex_parts(ring: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var cleaned := FrontageLoop.clean_ring(ring)
	if cleaned.size() < 3 or absf(Geom2D.signed_area(cleaned)) <= CORE_EPSILON_M2:
		return out
	if _is_simple(cleaned):
		out.append(Geom2D.to_ccw(cleaned))
		return out
	if Geometry2D.triangulate_polygon(cleaned).is_empty():
		return out
	for part in Geometry2D.decompose_polygon_in_convex(cleaned):
		var piece := FrontageLoop.clean_ring(part)
		if piece.size() < 3 or not _is_simple(piece):
			continue
		if absf(Geom2D.signed_area(piece)) <= CORE_EPSILON_M2:
			continue
		out.append(Geom2D.to_ccw(piece))
	if out.size() > FAN_PARTS:
		var opened := _opened_out([cleaned] as Array[PackedVector2Array])
		if opened.size() < out.size() and opened[0] != cleaned:
			return opened
	return out


## Split a ring at its repeated vertices into the loops it is made of. The signed areas of
## the loops sum to the ring's, so the split loses nothing; a loop that repeats a vertex
## again is split again (bounded by `SPLIT_LIMIT`).
static func _split_self_touching(ring: PackedVector2Array) -> Array[PackedVector2Array]:
	var loops: Array[PackedVector2Array] = []
	var pending := ring.duplicate()
	var guard := 0
	while pending.size() >= 3 and guard < SPLIT_LIMIT:
		guard += 1
		var seen := {}
		var cut := -1
		for i in pending.size():
			var key := Vector2i(roundi(pending[i].x * 100.0), roundi(pending[i].y * 100.0))
			if seen.has(key):
				var start: int = seen[key]
				var loop := PackedVector2Array()
				for j in range(start, i):
					loop.append(pending[j])
				loops.append(FrontageLoop.clean_ring(loop))
				var rest := PackedVector2Array()
				for j in range(0, start):
					rest.append(pending[j])
				for j in range(i, pending.size()):
					rest.append(pending[j])
				pending = rest
				cut = i
				break
			seen[key] = i
		if cut < 0:
			break
	loops.append(FrontageLoop.clean_ring(pending))
	return loops


## A leftover piece minus the items it still touches. Clipper hands back positive twins of
## the items (measured: a 318 m² ring that was exactly `lot_145`'s area, emitted as
## `commons` on top of the lot), and a twin minus its lot is empty, so this both drops the
## twin and guarantees the emitted commons never overlaps an item. `depth` bounds the
## keyhole case: a piece that comes back non-simple is split and cleaned once more.
static func _disjoint_parts(
	piece: PackedVector2Array, items: Array[PackedVector2Array], depth: int
) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if absf(Geom2D.signed_area(piece)) <= CORE_EPSILON_M2:
		return out
	var box := _bounds(piece)
	var hits: Array[PackedVector2Array] = []
	for item in items:
		if box.intersects(_bounds(item)):
			hits.append(item)
	if hits.is_empty():
		out.append(Geom2D.to_ccw(piece))
		return out
	if depth <= 0:
		return out
	for rest in _subtract_pieces([piece], hits, false):
		if absf(Geom2D.signed_area(rest)) <= CORE_EPSILON_M2:
			continue
		if _is_simple(rest):
			out.append(Geom2D.to_ccw(rest))
		else:
			for part in _simple_parts(rest):
				out.append_array(_disjoint_parts(part, items, depth - 1))
	return out


## The items of one block merged into as few *regions* as Clipper can produce, each one an
## outer ring plus the holes it encloses.
##
## CP5.3 review-fix: the previous union kept only merges that came back as a single ring,
## so any group of items that enclosed a hole stayed fragmented (measured: 190 items of
## `block_250e5383/alley_a` merged into 26 rings). Subtracting 26 rings that touch the
## subject edge-on is what left the 38 943 m² keyhole twin in the first place. A merge that
## returns more than one ring is not a failure - the extra rings are the region's holes -
## so they are kept with the outer ring and the subtraction below handles them exactly.
static func _union_regions(rings: Array[PackedVector2Array]) -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	for ring in rings:
		if ring.size() < 3:
			continue
		var pending := FrontageLoop.clean_ring(ring)
		var absorbed := false
		for i in regions.size():
			var merged := Geometry2D.merge_polygons(regions[i]["outer"], pending)
			if merged.is_empty():
				continue
			var holes: Array = regions[i]["holes"]
			for k in range(1, merged.size()):
				holes.append(FrontageLoop.clean_ring(merged[k]))
			regions[i] = {"outer": FrontageLoop.clean_ring(merged[0]), "holes": holes}
			absorbed = true
			break
		if not absorbed:
			regions.append({"outer": pending, "holes": []})
	return regions


## `S - (outer - holes)` is `(S - outer) union (S intersect holes)`, and both halves are
## disjoint, so each subtraction has exactly one cutter and no keyhole can form.
static func _subtract_regions(
	pieces: Array[PackedVector2Array], regions: Array[Dictionary]
) -> Array[PackedVector2Array]:
	var out := pieces
	for region in regions:
		var next: Array[PackedVector2Array] = []
		for piece in out:
			next.append_array(_subtract_pieces([piece], [region["outer"]], false))
			for hole in (region["holes"] as Array):
				next.append_array(_intersect_with(piece, [hole]))
		out = next
	return out


## The lots of one block merged into as few disjoint rings as Clipper can produce. Two
## lots that share a divider edge become one ring, which is exactly what makes the later
## subtraction stable; disjoint lots stay separate rings and are subtracted in turn.
static func _union_rings(rings: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for ring in rings:
		if ring.size() < 3:
			continue
		var pending := ring
		var absorbed := false
		var index := 0
		while index < out.size():
			var merged := Geometry2D.merge_polygons(out[index], pending)
			# A merge that comes back as ONE ring is only a usable union member when that ring
			# is simple. Merging rings that touch at a point can hand back a self-touching ring
			# whose shoelace area counts a lobe twice - measured on mixed_400/`block_94a3b180`:
			# one 37-vertex member read 351.29 m2 against 345.79 m2 of real items, the union
			# measured 813.63 against a 808.12 m2 item sum, and the residual then saw the block
			# as covered while 6.18 m2 carried no item (Gate 4 err 0.00593). The two rings are
			# left separate instead: disjoint members describe the same region exactly.
			if merged.size() == 1:
				out[index] = FrontageLoop.clean_ring(merged[0])
				absorbed = true
				break
			index += 1
		if not absorbed:
			out.append(FrontageLoop.clean_ring(pending))
	return out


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


static func _overlaps_other_lots(
	lots: Array[Dictionary], skip: int, polygon: PackedVector2Array
) -> bool:
	var box := _bounds(polygon)
	for i in lots.size():
		if i == skip:
			continue
		var other := FrontageLoop.polygon_of(lots[i]["polygon"])
		if other.size() < 3 or not box.intersects(_bounds(other)):
			continue
		for part in Geometry2D.intersect_polygons(polygon, other):
			if absf(Geom2D.signed_area(part)) > EMIT_OVERLAP_M2:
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


## `Geom2D.is_simple()` without its false positives. The engine's
## `segment_intersects_segment()` can report two stretches of one straight line as crossing
## although they are apart, and a boundary sampled every metre is full of those: an 825-point
## block ring read as self-intersecting and was cut into 310 convex wedges. Sides are swept
## by their left ends, so a long ring is not compared pair by pair.
static func _is_simple(poly: PackedVector2Array) -> bool:
	var n := poly.size()
	if n < 3 or absf(Geom2D.signed_area(poly)) <= Geom2D.EPSILON:
		return false
	var order: Array[Vector2] = []
	for i in n:
		var next := poly[(i + 1) % n]
		if poly[i].distance_squared_to(next) <= Geom2D.EPSILON * Geom2D.EPSILON:
			return false
		order.append(Vector2(minf(poly[i].x, next.x), i))
	order.sort()
	for k in n:
		var i := int(order[k].y)
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var right := maxf(a.x, b.x) + TOUCH_M
		var low := minf(a.y, b.y) - TOUCH_M
		var high := maxf(a.y, b.y) + TOUCH_M
		for m in range(k + 1, n):
			if order[m].x > right:
				break
			var j := int(order[m].y)
			var gap := absi(i - j)
			if gap == 1 or gap == n - 1:
				continue
			var c := poly[j]
			var d := poly[(j + 1) % n]
			if maxf(c.y, d.y) < low or minf(c.y, d.y) > high:
				continue
			if _sides_touch(a, b, c, d):
				return false
	return true


static func _sides_touch(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	if _straddles(a, b, c, d) and _straddles(c, d, a, b):
		return true
	return Geometry2D.get_closest_point_to_segment(a, c, d).distance_to(a) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(b, c, d).distance_to(b) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(d, a, b).distance_to(d) <= TOUCH_M


## True when `c` and `d` lie clearly on opposite sides of the line through `a` and `b`.
static func _straddles(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var along := (b - a).normalized()
	var first := along.cross(c - a)
	var second := along.cross(d - a)
	return (first > TOUCH_M and second < -TOUCH_M) or (first < -TOUCH_M and second > TOUCH_M)


static func _intersect_with(polygon: PackedVector2Array, subjects: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var polygon_bounds := BlockExtractor.polygon_bounds(polygon)
	for subject in subjects:
		# Disjoint AABBs mean an empty intersection, so the clip can be skipped whole.
		if not BlockExtractor.bounds_overlap(polygon_bounds, BlockExtractor.polygon_bounds(subject)):
			continue
		for result in Geometry2D.intersect_polygons(polygon, subject):
			var cleaned := FrontageLoop.clean_ring(result)
			if cleaned.size() >= 3 and absf(Geom2D.signed_area(cleaned)) > 0.01:
				out.append(cleaned)
	return out


## Subtract every cutter from every piece. Hole rings are kept (clockwise winding),
## because a caller that needs the region's true area sums signed areas: an outer plus
## its holes is the correct region, dropping a hole ring would leave a phantom patch.
## CP5.3: the loop is O(lots²) polygon clips per block because `placed` grows one lot at
## a time, but it is left intact, and measured: skipping a "disjoint" clip (AABB test)
## moved every golden hash even though the shapes were identical, because
## `clip_polygons()` re-starts the output ring at a different vertex and each later clip
## re-rotates it again - the ring's start vertex depends on how MANY clips it has been
## through. Identical output therefore requires the identical clip sequence. The speed
## CP5.3 ships comes from not re-running this stage at all (graph, block and lot reuse).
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


## The largest simple part of a piece set. Subtracting the placed lots can hand back a
## keyhole ring - one non-simple ring that walks around a placed lot and back - and an item
## polygon must be simple. The `split` flag tells the caller that the chosen part came out
## of a keyhole, which is the only case where it can be a placed lot's island twin
## (measured on the mixed repro: `lot_19`, 0.99 m², overlapped `lot_6` by 0.988 m²).
static func _simple_largest(pieces: Array[PackedVector2Array]) -> Dictionary:
	var polygon := _largest(pieces)
	if polygon.size() < 3 or _is_simple(polygon):
		return {"polygon": polygon, "split": false}
	var best := PackedVector2Array()
	var best_area := 0.0
	for part in _simple_parts(polygon):
		var area := Geom2D.signed_area(part)
		if area > best_area:
			best_area = area
			best = part
	return {"polygon": best, "split": true}


## True when `polygon` covers any already placed lot. Only called for a keyhole split, so
## the O(placed) scan stays off the common path.
static func _overlaps_placed(
	placed: Array[PackedVector2Array], polygon: PackedVector2Array
) -> bool:
	var box := _bounds(polygon)
	for other in placed:
		if other.size() < 3 or not box.intersects(_bounds(other)):
			continue
		var area := 0.0
		for piece in Geometry2D.intersect_polygons(polygon, other):
			area += absf(Geom2D.signed_area(piece))
		# The QA gate reports an overlap above 0.01 m², so 0.01 is the exact budget here
		# (stricter than this only re-cuts candidates that already pass, and a re-cut ring is
		# a different polygon for the next stage: measured on fuzz case 31, where 0.005
		# reshaped a clean grid block into a phantom keyhole).
		if area > OVERLAP_TOLERANCE_M2 * 0.2:
			return true
	return false


## The final item polygon, clipped against the block's holes one last time, AFTER every
## transform that shaped it (strip clip, freeform intersection, sliver merge). An item is
## one simple ring, so a hole inside it cannot be stored as a separate ring - the ring would
## simply cover it. A hole that the ring wholly contains is connected to the ring's
## boundary with a 1 mm corridor and the union is subtracted (`SLIT_HALF_M`, the same
## hairline the leftover partition uses); a hole that straddles the edge is a plain
## subtraction. Measured before this clip: `courts` had 5 items on reserved land and the
## 140 x 100 m release scenario 27.6 m².
static func _hole_free(
	polygon: PackedVector2Array, holes: Array[PackedVector2Array]
) -> PackedVector2Array:
	var current := polygon
	if current.size() < 3:
		return current
	for hole in holes:
		if hole.size() < 3:
			continue
		var box := _bounds(current)
		if not box.intersects(_bounds(hole)):
			continue
		var island := Geom2D.to_ccw(hole)
		if _hole_covered(current, island):
			current = _opened(current, island)
			if _hole_covered(current, island):
				# The corridor has to leave the ring through one of its sides; try the four
				# axes before giving up, because the centroid's nearest point can be on a
				# concave notch where the merged cutter does not stay one ring.
				for hint in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
					var attempt := _opened(current, island, hint)
					if not _hole_covered(attempt, island):
						current = attempt
						break
		else:
			var best := PackedVector2Array()
			var best_area := 0.0
			for part in Geometry2D.clip_polygons(current, island):
				var cleaned := FrontageLoop.clean_ring(part)
				var area := Geom2D.signed_area(cleaned)
				if cleaned.size() < 3 or area <= 0.01:
					continue
				# Clipper can hand the hole back as a POSITIVE ring, and it is then the largest
				# piece of its own subtraction. Keeping it types reserved land as an item, which
				# is what `check_coverage()` reports as `in_hole`: measured on cp25
				# `block_33e43996`, a 1027.89 m² piece holding the 50 m² reserved hole and the
				# 907.88 m² zone hole trimmed to the 907.88 m² zone hole and emitted as
				# `commons_22`. Reserved land is never buildable, so the island is never a part of
				# what surrounds it.
				if _intersection_area(cleaned, [island]) >= area * 0.99:
					continue
				if area > best_area:
					best_area = area
					best = cleaned
			if best.is_empty():
				return PackedVector2Array()
			current = best
	return current


## True when `outer` covers the whole hole. Area, not vertices: a hole that touches the
## item's edge has a vertex ON that edge, and a vertex test then reads it as a straddling
## hole and hands the ring back unchanged - which is exactly the case that covered the
## 4.26 m² junction disc twice on the 140 x 100 m release scenario (8.51 m² outside).
static func _hole_covered(outer: PackedVector2Array, hole: PackedVector2Array) -> bool:
	var area := absf(Geom2D.signed_area(hole))
	if area <= 0.0:
		return false
	var covered := 0.0
	for piece in Geometry2D.intersect_polygons(outer, hole):
		covered += absf(Geom2D.signed_area(piece))
	return covered >= area - 0.01


## The cutter that frees `hole` from `ring`: the hole unioned with a `SLIT_HALF_M` corridor
## out to the ring's boundary, so clipping with it hands back simple rings instead of an
## outer-plus-hole pair. Empty when the corridor cannot be built as one ring.
static func _hole_cutter(
	ring: PackedVector2Array,
	hole: PackedVector2Array,
	hint: Vector2 = Vector2.ZERO
) -> PackedVector2Array:
	var centre := _centroid(hole)
	var start := centre
	if not Geom2D.point_in_polygon(start, hole):
		start = hole[0]
	var target := centre
	var best := INF
	for i in ring.size():
		var closest := Geometry2D.get_closest_point_to_segment(
			start, ring[i], ring[(i + 1) % ring.size()])
		var distance := start.distance_to(closest)
		if distance < best:
			best = distance
			target = closest
	var direction := (target - start)
	if hint != Vector2.ZERO:
		direction = hint
		best = maxf(_bounds(ring).size.x, _bounds(ring).size.y) + 1.0
		target = start + direction.normalized() * best
	elif best <= 0.0 or best == INF:
		# The hole already touches the boundary: cut outward from the ring's own centre
		# instead, so the union still connects the hole to the outside.
		direction = centre - _centroid(ring)
		if direction.length_squared() <= 0.000001:
			direction = Vector2.DOWN
		best = maxf(_bounds(ring).size.x, _bounds(ring).size.y) + 1.0
		target = start + direction.normalized() * best
	if direction.length_squared() <= 0.000001:
		return PackedVector2Array()
	direction = direction.normalized()
	var normal := Vector2(-direction.y, direction.x) * SLIT_HALF_M
	var reach := best + 1.0
	var corridor := PackedVector2Array([
		start + normal,
		start + direction * reach + normal,
		start + direction * reach - normal,
		start - normal,
	])
	var merged := Geometry2D.merge_polygons(Geom2D.to_ccw(corridor), hole)
	if merged.size() != 1:
		return PackedVector2Array()
	return Geom2D.to_ccw(FrontageLoop.clean_ring(merged[0]))


## `ring` minus `hole` as one simple ring: a corridor from the hole to the nearest boundary
## point lets Clipper return a single C-shaped ring instead of an outer-plus-hole pair.
static func _opened(
	ring: PackedVector2Array,
	hole: PackedVector2Array,
	hint: Vector2 = Vector2.ZERO
) -> PackedVector2Array:
	var cutter := _hole_cutter(ring, hole, hint)
	if cutter.is_empty():
		return ring
	var best_piece := PackedVector2Array()
	var best_area := 0.0
	for part in Geometry2D.clip_polygons(ring, cutter):
		var cleaned := FrontageLoop.clean_ring(part)
		var area := Geom2D.signed_area(cleaned)
		if cleaned.size() < 3 or area <= 0.01:
			continue
		if area > best_area:
			best_area = area
			best_piece = cleaned
	return best_piece if not best_piece.is_empty() else ring


## `ring` with EVERY hole opened, keeping every piece the split produces instead of only the
## largest one, which is all `_opened()` can return.
##
## A part holding more than one hole can come back as one of them: measured on cp25
## `block_33e43996`, the 1027.89 m² piece holding the 50 m² reserved hole and the 907.88 m²
## zone hole was trimmed to the 907.88 m² zone hole, emitted as `commons_22` and reported
## `in_hole`. A piece that IS a reserved hole is dropped rather than kept - reserved land is
## never buildable - and the corridors are the same 1 mm slits `_hole_free()` uses, three
## orders below the coverage tolerance.
static func _open_parts(
	ring: PackedVector2Array, holes: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = [ring]
	for hole in holes:
		if hole.size() < 3:
			continue
		var island := Geom2D.to_ccw(hole)
		var box := _bounds(island)
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			if not _bounds(piece).intersects(box):
				next.append(piece)
				continue
			var piece_area := absf(Geom2D.signed_area(piece))
			if _intersection_area(piece, [island]) >= piece_area * 0.99:
				continue
			if not _hole_covered(piece, island):
				next.append(piece)
				continue
			var cutter := _hole_cutter(piece, island)
			if cutter.is_empty():
				next.append(piece)
				continue
			# One hole at a time, on to the next hole: `_hole_cutter()` already knows how to cut
			# `piece` free, and every piece of that cut is land - not just the biggest.
			for part in Geometry2D.clip_polygons(piece, cutter):
				var cleaned := FrontageLoop.clean_ring(part)
				if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > RESIDUE_MIN_M2:
					next.append(cleaned)
		if next.is_empty():
			return next
		pieces = next
	return pieces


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
				var target_s := _record_s(loop, record, length)
				# A clamped drag stores its exact clamped position; snapping it again here
				# would walk it back off min_width by up to half a step.
				if not record.has("s"):
					target_s = snappedf(target_s, 0.5)
				working[move_index]["s"] = FrontageLoop.wrap_s(loop, target_s)
				working[move_index]["pinned"] = true
				var anchor := FrontageLoop.anchor_for(loop, working[move_index]["s"])
				working[move_index]["edge_key"] = StringName(anchor["edge_key"])
				working[move_index]["t"] = float(anchor["t"])
				# A dragged lot line changes only its two lots: freeze the rest so re-flow
				# cannot re-space them.
				for i in working.size():
					working[i]["pinned"] = true
		elif kind == &"place_lot":
			var center := _record_s(loop, record, length)
			var width := float(record.get("width", p.lot_width_m))
			var start := center - width * 0.5
			var end := center + width * 0.5
			# Stations that fall inside the placed lot become its interior; keeping them
			# would split the 20 m lot into two and break "exactly 20 m".
			working = _drop_between(loop, working, start, end, width)
			# The start station carries the manual lot's anchor identity, so a later
			# placement elsewhere cannot re-key it from the lot list index.
			var key_id := place_key_id(FrontageLoop.anchor_for(loop, center))
			working = _insert_pair(loop, working, start, end, &"lot", p, key_id)
		elif kind == &"merge_lots":
			# Remove the divider between the two lots, resolved from their stable keys;
			# `station_index` is only the fallback for a record with no usable key.
			var index_a := int(record.get("station_index", -1))
			if index_a < 0 or index_a >= working.size():
				index_a = _station_index_of_lot_key(block, p, working, overrides, record.get("lot_a", &""))
			if index_a < 0 or index_a >= working.size():
				continue
			var index_b := _station_index_of_lot_key(block, p, working, overrides, record.get("lot_b", &""))
			var count := working.size()
			var remove_index := (index_a + 1) % count
			if index_b >= 0 and index_b != (index_a + 1) % count:
				# The keys say these lots are not adjacent, so the record is stale.
				continue
			working.remove_at(remove_index)
		elif kind == &"split_lot":
			# A lot key resolves geometrically, so a split still lands after the new
			# anchor keys; `station_index` remains the fallback.
			var lot_index := _station_index_of_lot_key(block, p, working, overrides, record.get("lot_key", &""))
			if lot_index < 0:
				lot_index = int(record.get("station_index", record.get("lot_index", -1)))
			if lot_index < 0 or lot_index >= working.size():
				continue
			var next: Dictionary = working[(lot_index + 1) % working.size()]
			var start := float(working[lot_index]["s"])
			var span := float(next["s"]) - start
			if span <= 0.0:
				span += length
			# `parts` is an Array of cuts in (0, 1) per PlanRecords; an int still works.
			var cuts: Array = []
			var raw_parts: Variant = record.get("parts", 2)
			if raw_parts is Array:
				cuts = raw_parts
			else:
				var pieces := maxi(2, int(raw_parts))
				for k in range(1, pieces):
					cuts.append(float(k) / float(pieces))
			var added: Array[Dictionary] = []
			for raw_cut in cuts:
				var cut := clampf(float(raw_cut), 0.001, 0.999)
				added.append(_station_at(loop, split_s(loop, p, start, start + span, cut), p))
			working.append_array(added)
			working[lot_index]["pinned"] = true
		elif kind == &"add_gap":
			# A frozen record may carry only (edge_key, t0, t1, gap_kind); the anchored
			# span is resolved to the same two stations either way.
			var gap_start := _record_s(loop, record, length, "s0")
			var gap_end := _record_s(loop, record, length, "s1")
			var gap_span := fposmod(gap_end - gap_start, length)
			if gap_span <= 0.01:
				continue
			# Drop the stations strictly inside the span (across the loop seam too), so the
			# replay is one gap item of the authored width, not a run of re-cut wedges.
			working = _drop_between(loop, working, gap_start, gap_end, gap_span)
			# Only the start station is the gap; the end closes it with a lot, exactly as
			# `LotReflow.add_gap` inserts its pair (a shared kind would give two wedges).
			working = _pin_at(loop, working, gap_start, _gap_item_kind(record), p)
			working = _pin_at(loop, working, gap_end, &"lot", p)
		elif kind == &"remove_gap":
			# Only the targeted gap: its start station goes, the span joins the next lot and
			# the rest of the ring keeps its pins. Never strip every gap station.
			var gap_index := _station_index_of_lot_key(block, p, working, overrides, record.get("gap_key", &""))
			if gap_index < 0:
				var parsed := _key_index(record.get("gap_key", &""))
				if parsed >= 0 and parsed < working.size() \
					and _gap_station_kind(StringName(working[parsed].get("kind", &""))):
					gap_index = parsed
			if gap_index >= 0 and gap_index < working.size():
				working.remove_at(gap_index)
	working.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return _dedupe_stations(working)


## Resolve a record's loop position. `key` is the stored s field (`s`, `s0` or `s1`);
## when it is absent the record's matching `t` (`t`, `t0`, `t1`, `t_center`) anchors to
## its `edge_key`. A frozen `add_gap(edge_key, t0, t1, gap_kind)` therefore replays its
## exact span instead of collapsing both edges onto s = 0.
static func _record_s(loop: Dictionary, record: Dictionary, length: float, key: String = "s") -> float:
	if record.has(key):
		return float(record[key])
	if key == "s" and record.has("s_center"):
		return float(record["s_center"])
	var edge_key := StringName(record.get("edge_key", &""))
	if edge_key != &"" and record.has("edge_key"):
		var t_key := "t"
		match key:
			"s0":
				t_key = "t0"
			"s1":
				t_key = "t1"
			"s":
				if record.has("t_center"):
					t_key = "t_center"
		if record.has(t_key):
			var anchored := FrontageLoop.s_for(loop, edge_key, float(record[t_key]))
			if anchored >= 0.0:
				return anchored
	if key == "s" and record.has("t") and edge_key != &"":
		var bare := FrontageLoop.s_for(loop, edge_key, float(record["t"]))
		if bare >= 0.0:
			return bare
	if record.has("s_center"):
		return float(record["s_center"])
	return 0.0


## The item kind a gap record becomes: a walk is a path wedge, green and easement are
## gaps (DESIGN §6.4 step 5's wedge kinds). Accepts a frozen `gap_kind` field too.
static func _gap_item_kind(record: Dictionary) -> StringName:
	var kind := StringName(record.get("kind_after", &""))
	if kind != &"":
		if kind == &"green" or kind == &"easement" or kind == &"walk":
			return &"path" if kind == &"walk" else &"gap"
		return kind
	var gap_kind := StringName(record.get("gap_kind", &"green"))
	return &"path" if gap_kind == &"walk" else &"gap"


static func _gap_station_kind(kind: StringName) -> bool:
	return kind == &"gap" or kind == &"path" or kind == &"walk" or kind == &"green" or kind == &"easement"


## A `lot_<n>` or `<block>/lot_<n>` key's numeric suffix, or -1.
static func _key_index(value: Variant) -> int:
	var text := str(value)
	var slash := text.rfind("/lot_")
	if slash >= 0:
		return int(text.substr(slash + 5))
	if text.begins_with("lot_"):
		return int(text.substr(4))
	return -1


## The station that starts `lot_key`, resolved from the current station set (so a key
## keeps naming the same lot after new stations arrive). -1 when the lot is gone or is
## not a station item.
static func _station_index_of_lot_key(
	block: Dictionary,
	params: Dictionary,
	stations: Array[Dictionary],
	overrides: Array,
	lot_key: Variant
) -> int:
	var key := StringName(str(lot_key))
	if key == &"" or stations.is_empty():
		return -1
	var loop := loop_for(block, params)
	var lots := tile_with_stations(block, params, stations, _freeform_lots(block, overrides))
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("key", &"")) != key:
			continue
		if StringName(lot.get("kind", &"")) == &"commons":
			return -1
		var s0 := float(lot.get("s0", 0.0))
		var index := nearest_station(loop, stations, s0)
		if index >= 0 and absf(FrontageLoop.cyclic_delta(loop, float(stations[index]["s"]) - s0)) <= 0.6:
			return index
		return -1
	return -1


## The freeform records a replay will add before the station wedges, so a key lookup
## sees the same lot order the committed tiling does.
static func _freeform_lots(block: Dictionary, overrides: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in overrides:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == &"freeform_lot" \
			and _matches_block(raw, block):
			out.append(raw)
	return out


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
	p: Dictionary,
	start_key_id: String = ""
) -> Array[Dictionary]:
	var out := _pin_at(loop, stations, start_s, kind, p, start_key_id)
	return _pin_at(loop, out, end_s, kind, p)


## Pin the station at `s`, reusing one already within 0.1 m instead of stacking a second
## station on it. LotReflow's in-memory helpers do the same, which is what makes a brush
## preview and the committed override produce the same station set.
static func _pin_at(
	loop: Dictionary,
	stations: Array[Dictionary],
	s: float,
	kind: StringName,
	p: Dictionary,
	key_id: String = ""
) -> Array[Dictionary]:
	var out := stations.duplicate()
	var index := nearest_station(loop, out, s)
	if index >= 0 and absf(FrontageLoop.cyclic_delta(loop, float(out[index]["s"]) - s)) <= 0.1:
		out[index]["pinned"] = true
		out[index]["kind"] = kind
		if key_id != "":
			out[index]["key_id"] = key_id
		_refresh_station_anchor(loop, out[index])
		return _sort_stations(out)
	var station := _station_at(loop, s, p)
	station["pinned"] = true
	station["kind"] = kind
	if key_id != "":
		station["key_id"] = key_id
	out.append(station)
	return _sort_stations(out)


## Anchor identity for a manually placed lot: its centre as (edge key, t). Iteration
## order and station count cannot change it, so two sequential placements keep their
## exact keys; a street move re-anchors it like every other pinned station.
static func place_key_id(center_anchor: Dictionary) -> String:
	var edge_key := String(center_anchor.get("edge_key", ""))
	if edge_key.is_empty():
		return ""
	return "%s_%d" % [edge_key, int(round(float(center_anchor.get("t", 0.0)) * 10000.0))]


## Stations strictly inside (start, end) on the ring; the two ends are kept.
static func _drop_between(
	loop: Dictionary,
	stations: Array[Dictionary],
	start: float,
	end: float,
	span: float
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := float(loop.get("length", 1.0))
	for station in stations:
		var offset := fposmod(float(station["s"]) - start, length)
		if offset > 0.1 and offset < span - 0.1:
			continue
		out.append(station)
	return out


static func _sort_stations(stations: Array[Dictionary]) -> Array[Dictionary]:
	var out := stations.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["s"]) < float(b["s"]))
	return out


static func _refresh_station_anchor(loop: Dictionary, station: Dictionary) -> void:
	var anchor := FrontageLoop.anchor_for(loop, float(station["s"]))
	station["edge_key"] = StringName(anchor["edge_key"])
	station["t"] = float(anchor["t"])
	station["anchor"] = anchor


# --- depth and re-flow ------------------------------------------------------


## The ring position that leaves `cut` of a lot's street frontage on its first side.
static func split_s(loop: Dictionary, p: Dictionary, s0: float, s1: float, cut: float) -> float:
	var front := LotFronts.front_span(loop, LotFronts.build(loop, p), s0, s1)
	if front.is_empty():
		return FrontageLoop.wrap_s(loop, lerpf(s0, s1, cut))
	return FrontageLoop.wrap_s(loop, lerpf(float(front["a"]), float(front["b"]), cut))


## The station set of a block after every stored record has been applied and re-flow
## has run. Wave 3's edit helpers resolve an index against this, so a second edit in a
## sequence sees the same stations a replay will.
static func applied_stations(
	block: Dictionary,
	params: Dictionary,
	overrides: Array = []
) -> Array[Dictionary]:
	var effective := block_params(block, params, overrides)
	var p := resolve_params(effective)
	var loop := loop_for(block, effective)
	var stations := stations_for(block, effective)
	stations = _apply_overrides(block, loop, stations, overrides, p)
	# DESIGN §6.4 step 6: pinned stations are fixed and the unpinned stations between
	# them are spaced evenly. With no pin (a fresh block) this is a no-op.
	return reflow_stations(stations, loop, p)


## Block parameters with this block's `set_block_depth` records applied. Returns the
## caller's dictionary unchanged when no record matches, so the tiler keeps sharing it.
static func block_params(block: Dictionary, params: Dictionary, overrides: Array = []) -> Dictionary:
	var out := params
	var depth := NAN
	for raw in overrides:
		if not (raw is Dictionary):
			continue
		var record: Dictionary = raw
		if StringName(record.get("kind", &"")) != &"set_block_depth":
			continue
		if not _matches_block(record, block):
			continue
		depth = float(record.get("depth_m", params.get("lot_depth_m", DEFAULT_LOT_DEPTH_M)))
	if is_nan(depth):
		return out
	out = params.duplicate(true)
	out["lot_depth_m"] = depth
	# The player asked for this depth, so the lots stop there.
	out["max_depth_m"] = depth
	return out


## DESIGN §6.4 step 6. Pinned stations are fixed; the unpinned stations between two
## pins are spaced evenly by arc length. A slot narrower than `min_width` absorbs its
## station, and an absorbed slot still leaves a partition, never an untyped interval.
static func reflow_stations(
	stations: Array[Dictionary],
	loop: Dictionary,
	params: Dictionary
) -> Array[Dictionary]:
	var working := _sort_stations(stations)
	var length := float(loop.get("length", 0.0))
	if length <= STATION_EPSILON or working.size() < 2:
		return working
	var pinned: Array[int] = []
	var has_pin := false
	for i in working.size():
		has_pin = has_pin or bool(working[i].get("pinned", false))
		if bool(working[i].get("pinned", false)) or bool(working[i].get("fixed", false)):
			pinned.append(i)
	if pinned.size() < 2 or not has_pin:
		return working
	var resolved := resolve_params(params)
	resolved["full_depth"] = bool(params.get("full_depth", false))
	var min_width := float(resolved.min_width_m)
	var runs := LotFronts.build(loop, resolved)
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
		# Space along the street: the part of the ring round a corner is the end lot's flank.
		var front := LotFronts.front_span(loop, runs, start, start + span)
		if not front.is_empty():
			start = float(front["a"])
			span = float(front["b"]) - start
		var slots := between.size()
		var slot := span / float(slots + 1)
		# A slot no edit disturbed keeps its equal-area lots.
		var even := true
		var last := start
		for j in slots + 1:
			var end := start + span
			if j < slots:
				end = start + fposmod(float(working[between[j]]["s"]) - start, length)
			even = even and end - last >= slot * 0.8 and end - last <= slot * 1.25
			last = end
		if even and slot >= min_width - 0.0001:
			continue
		while slots > 0 and slot < min_width - 0.0001:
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
			_refresh_station_anchor(loop, station)
		out.append(station)
	return _sort_stations(out)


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
		elif total - buildable > OVERLAP_TOLERANCE_M2 \
				and _area_outside(polygons[i], outer) > OVERLAP_TOLERANCE_M2:
			outside.append({"index": i, "key": keys[i], "area_m2": total - buildable, "reason": &"outside_block"})

	# CP5.3 follow-up: subtract ONE merged region, not N separate rings. Subtracting a
	# ring that lies inside the subject makes Godot return `[outer, hole]`, and the next
	# subtraction then applies to both the outer twin (which still spans the hole) and the
	# hole ring - so with 30+ items the leftover came back as the already-covered lots with
	# their kinds lost. Measured on the 150 m grid: 2856 m² of "untyped" area that was in
	# fact fully tiled, which made Gate 4 fail a correct plan.
	# The subject is the SAME land the items were clipped against, not the raw ring: on a
	# self-touching block outer (`block_3bde6ab7`, grid case 31) subtracting the merged items
	# from the raw ring handed back a 5.04 m² patch that two adjacent commons covered almost
	# exactly, while `intersect_polygons()` against each of them read it as covered. A simple
	# outer is used as-is, so every clean block keeps the exact clip sequence it had.
	var remaining := _subtract_pieces(_buildable_region(outer, holes), _union_rings(holes), false)
	remaining = _subtract_pieces(remaining, _union_rings(polygons), false)
	# CP5.3 review-fix: measure the leftover with the same partition the allocator uses.
	# A raw subtraction hands back keyhole twins of the items, and reporting those as
	# "untyped" failed a correctly tiled preset block (garden_suburb, err 0.0002, one
	# phantom patch). `_leftover_parts()` drops the twins, splits keyholes and keeps only
	# what nothing covers, so the measurement and the allocation agree by construction.
	for piece in _leftover_parts(remaining, holes, polygons):
		var piece_area := absf(Geom2D.signed_area(piece))
		if piece_area <= CORE_EPSILON_M2:
			continue
		# Independent membership test on the reported row itself: a piece that ONE item
		# covers almost entirely is a boolean twin of that item, not uncovered land. The
		# area sum can be exact while the row is phantom - fuzz case 42 reported 2.89 m² as
		# uncovered with `area_error_ratio` 0.000, and every sample point of it lay inside
		# `commons_25`; case 25 reported 0.70 m² twice, both inside `commons_24`.
		var phantom := false
		for polygon in polygons:
			if _intersection_area(piece, [polygon]) >= piece_area * 0.99:
				phantom = true
				break
		if phantom:
			continue
		untyped.append({"area_m2": piece_area, "polygon": piece, "reason": &"uncovered"})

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
	pieces = _subtract_pieces(pieces, _union_rings(holes), false)
	var total := 0.0
	for piece in pieces:
		total += Geom2D.signed_area(piece)
	return absf(total)


## How far an item really leaves the ring. `_net_area_inside()` joins points under a centimetre
## apart, which on a long shallow curve reads as a few hundredths of a square metre missing.
static func _area_outside(polygon: PackedVector2Array, outer: PackedVector2Array) -> float:
	var total := 0.0
	for piece in Geometry2D.clip_polygons(polygon, outer):
		total += Geom2D.signed_area(piece)
	return absf(total)


static func _intersection_area(polygon: PackedVector2Array, others: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for other in others:
		for piece in Geometry2D.intersect_polygons(polygon, other):
			total += absf(Geom2D.signed_area(piece))
	return total


static func _bounds(polygon: PackedVector2Array) -> Rect2:
	# `_cover_residue` can hand an emptied residue to `_overlaps_placed`. An empty
	# box intersects nothing, which is what the out-of-bounds error used to return.
	if polygon.is_empty():
		return Rect2()
	var bounds := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		bounds = bounds.expand(point)
	return bounds


## `out` turned to run along the lot's own sides. Round a turning circle the street's
## normal swings with the curve, and a house set to it would stand askew on a square lot.
static func _squared_front(polygon: PackedVector2Array, out: Vector2) -> Vector2:
	var along := Vector2.ZERO
	for index in polygon.size():
		var edge := polygon[(index + 1) % polygon.size()] - polygon[index]
		if edge.length_squared() > along.length_squared():
			along = edge
	along = along.normalized()
	var best := out.normalized()
	var best_dot := FRONT_SQUARE_DOT
	for axis: Vector2 in [along, -along, along.orthogonal(), -along.orthogonal()]:
		if axis.dot(out) > best_dot:
			best_dot = axis.dot(out)
			best = axis
	return best
