extends "res://tests/TestCase.gd"
## CP1.4 - block extraction, gap-free lot tiling and re-flow.
##
## Fixtures are built by hand: plan polygons plus a DESIGN §6.3 street graph. Nothing
## here loads CP1.3 StreetSynth, so the lot maths is proven on its own two waves before
## the generator feeds it. A street centreline that lies on the boundary edge with a
## small half_width gives a block inset by exactly that half_width; a centreline offset
## outside by half_width gives the boundary itself as the block.

const HW := 6.0


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2, half_width: float) -> Dictionary:
	return {
		"key": key,
		"a": &"",
		"b": &"",
		"class": &"local",
		"profile_id": &"street",
		"is_curve": false,
		"bulge": 0.0,
		"points": PackedVector2Array([a, b]),
		"half_width": half_width,
		"source": &"generated",
		"existing_segment_id": &"",
	}


func _graph(edges: Array) -> Dictionary:
	return {"version": 1, "nodes": [], "edges": edges, "issues": []}


## Four streets around a rect boundary whose bands sit outside it, so the extracted
## block is the boundary exactly.
func _street_rect_graph(width: float, height: float, half_width: float = HW) -> Dictionary:
	return _graph([
		_edge(&"s_bottom", Vector2(-30.0, -half_width), Vector2(width + 30.0, -half_width), half_width),
		_edge(&"s_right", Vector2(width + half_width, height + 30.0), Vector2(width + half_width, -30.0), half_width),
		_edge(&"s_top", Vector2(width + 30.0, height + half_width), Vector2(-30.0, height + half_width), half_width),
		_edge(&"s_left", Vector2(-half_width, -30.0), Vector2(-half_width, height + 30.0), half_width),
	])


## Streets that follow the boundary edges exactly with a thin half_width: the block is
## the boundary inset by half_width. Works for any simple polygon (L, curve).
func _edge_hugging_graph(ring: PackedVector2Array, half_width: float = 0.5) -> Dictionary:
	var edges: Array = []
	for i in ring.size():
		edges.append(_edge(
			StringName("e_%d" % i),
			ring[i],
			ring[(i + 1) % ring.size()],
			half_width
		))
	return _graph(edges)


func _params(overrides: Dictionary = {}) -> Dictionary:
	var params := {
		"lot_width_m": 15.0,
		"lot_depth_m": 35.0,
		"gear": &"front",
		"garage": &"front",
		"rear_alleys": false,
	}
	for key in overrides.keys():
		params[key] = overrides[key]
	return params


func _extract_rect(width: float, height: float, overrides: Dictionary = {}) -> Array[Dictionary]:
	var params := _params(overrides)
	return BlockExtractor.extract(_rect(0, 0, width, height), _street_rect_graph(width, height), [], params)


func _lot_with_frontage(lots: Array, edge_key: StringName) -> Dictionary:
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("frontage_edge", &"")) == edge_key and not bool(lot.get("corner", false)):
			return lot
	return {}


func _has_issue(lots: Array, code: StringName) -> bool:
	for raw in lots:
		var lot: Dictionary = raw
		for raw_issue in lot.get("issues", []):
			var issue: Dictionary = raw_issue
			if StringName(issue.get("code", &"")) == code:
				return true
	return false


# --- tiling -----------------------------------------------------------------


func test_rect_block_backs_onto_a_shared_rear_line() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	check_eq(blocks.size(), 1, "a 120 x 70 m block between four streets extracts as one block")
	if blocks.is_empty():
		return
	var block: Dictionary = blocks[0]
	check_true(block.has("loop") and block.has("rear_line"), "the block carries its loop and rear line")
	check_eq((block["holes"] as Array).size(), 0, "no holes on a plain block")

	var lots := LotTiler.tile(block, _params())
	check_true(lots.size() >= 8, "the block tiles into back-to-back lots (got %d)" % lots.size())
	var coverage := LotTiler.check_coverage(block, lots)
	check_true(bool(coverage["ok"]), "coverage passes: %s" % str(coverage["untyped"]))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "area error within 0.5 %")
	check_eq((coverage["overlaps"] as Array).size(), 0, "no two lots overlap")

	var reaching := 0
	for raw in lots:
		var lot: Dictionary = raw
		if bool(lot.get("corner", false)) or StringName(lot.get("kind", &"")) != &"lot":
			continue
		var polygon: PackedVector2Array = lot["polygon"]
		if StringName(lot["frontage_edge"]) == &"s_bottom":
			var highest := -INF
			for point in polygon:
				highest = maxf(highest, point.y)
			if absf(highest - 35.0) <= 0.75:
				reaching += 1
		elif StringName(lot["frontage_edge"]) == &"s_top":
			var lowest := INF
			for point in polygon:
				lowest = minf(lowest, point.y)
			if absf(lowest - 35.0) <= 0.75:
				reaching += 1
	check_true(reaching >= 4, "at least four lots reach the spine at z = 35 (got %d)" % reaching)
	check_false(_has_issue(lots, &"block_too_deep"), "a block exactly two lots deep needs no cross street")


func test_curved_frontage_covers() -> void:
	var curve := PackedVector2Array()
	for i in 41:
		var x := 3.0 * float(i)
		curve.append(Vector2(x, 8.0 * sin(PI * x / 120.0)))
	var ring := PackedVector2Array()
	for point in curve:
		ring.append(point)
	ring.append(Vector2(120.0, 70.0))
	ring.append(Vector2(0.0, 70.0))
	ring = Geom2D.to_ccw(ring)
	# One street edge for the whole curve (a road system segment is a chain: only the
	# four block corners turn more than 20 degrees).
	var graph := _graph([
		_edge(&"s_curve", curve[0], curve[curve.size() - 1], 0.5),
		_edge(&"s_right", Vector2(120.0, 0.0), Vector2(120.0, 70.0), 0.5),
		_edge(&"s_top", Vector2(120.0, 70.0), Vector2(0.0, 70.0), 0.5),
		_edge(&"s_left", Vector2(0.0, 70.0), Vector2(0.0, 0.0), 0.5),
	])
	(graph["edges"] as Array)[0]["points"] = curve
	var blocks := BlockExtractor.extract(ring, graph, [], _params())
	check_eq(blocks.size(), 1, "the curved boundary extracts as one block")
	if blocks.is_empty():
		return
	var block: Dictionary = blocks[0]
	var curve_frontage := 0.0
	for raw in (block["loop"] as Dictionary)["stretches"]:
		var stretch: Dictionary = raw
		if StringName(stretch.get("edge_key", &"")) == &"s_curve" \
			and StringName(stretch.get("kind", &"")) == FrontageLoop.KIND_STREET:
			curve_frontage += float(stretch["s1"]) - float(stretch["s0"])
	check_true(curve_frontage >= 110.0, "the whole curve is one street stretch (%.1f m)" % curve_frontage)
	var lots := LotTiler.tile(block, _params())
	var curve_lots := 0
	for raw in lots:
		if StringName((raw as Dictionary).get("frontage_edge", &"")) == &"s_curve":
			curve_lots += 1
	check_true(curve_lots >= 4, "lots front the curve (got %d)" % curve_lots)
	var coverage := LotTiler.check_coverage(block, lots)
	check_true(bool(coverage["ok"]), "a curved frontage still covers exactly: %s" % str(coverage["untyped"]))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "curved area error within 0.5 %")


func test_l_block_and_zone_hole() -> void:
	var l_ring := Geom2D.to_ccw(PackedVector2Array([
		Vector2(0, 0), Vector2(120, 0), Vector2(120, 30),
		Vector2(40, 30), Vector2(40, 70), Vector2(0, 70),
	]))
	var l_blocks := BlockExtractor.extract(l_ring, _edge_hugging_graph(l_ring, 0.5), [], _params())
	check_eq(l_blocks.size(), 1, "an L boundary is one block")
	if not l_blocks.is_empty():
		var l_lots := LotTiler.tile(l_blocks[0], _params())
		var l_coverage := LotTiler.check_coverage(l_blocks[0], l_lots)
		check_true(bool(l_coverage["ok"]), "the L block covers: %s" % str(l_coverage["untyped"]))

	var zones: Array = [{
		"key": &"z_park",
		"polygon": _rect(45, 25, 25, 20),
		"zone": 4,
		"category": &"park",
	}]
	var holed := BlockExtractor.extract(_rect(0, 0, 120, 70), _street_rect_graph(120, 70), zones, _params())
	check_eq(holed.size(), 1, "a zone inside the boundary keeps one block")
	if holed.is_empty():
		return
	var block: Dictionary = holed[0]
	check_eq((block["holes"] as Array).size(), 1, "the zone is an explicit hole")
	var lots := LotTiler.tile(block, _params())
	var coverage := LotTiler.check_coverage(block, lots)
	check_true(bool(coverage["ok"]), "the hole does not break coverage: %s" % str(coverage["untyped"]))
	for raw in lots:
		var lot: Dictionary = raw
		var polygon: PackedVector2Array = lot["polygon"]
		if Geom2D.point_in_polygon(Vector2(57.5, 35.0), polygon):
			check_true(false, "no lot covers the zone hole (lot %s)" % String(lot["key"]))
			break


func test_alley_block_lots_back_onto_the_alley() -> void:
	var blocks := _extract_rect(120.0, 70.0, {"rear_alleys": true})
	check_eq(blocks.size(), 1, "the alley block extracts")
	if blocks.is_empty():
		return
	var block: Dictionary = blocks[0]
	check_true(bool(block["alley"]), "the block is marked for a rear alley")
	var carved := AlleyCarver.carve(block, _params())
	check_true(bool(carved["ok"]), "the alley carves: %s" % String(carved.get("reason", "")))
	var halves: Array = carved["halves"]
	check_eq(halves.size(), 2, "two half-blocks")
	var alley: Dictionary = carved["alley"]
	check_eq(StringName(alley.get("class", &"")), &"alley", "the alley is a street-graph edge of class alley")
	check_true(String(alley.get("key", "")).begins_with("a:%s" % String(block["key"])), "the alley key derives from the block key")

	var alley_backed := 0
	for raw_half in halves:
		var half: Dictionary = raw_half
		var lots := LotTiler.tile(half, _params())
		var coverage := LotTiler.check_coverage(half, lots)
		check_true(bool(coverage["ok"]), "the half-block covers: %s" % str(coverage["untyped"]))
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(lot.get("kind", &"")) != &"lot" or bool(lot.get("corner", false)):
				continue
			if StringName(lot["frontage_edge"]) != &"s_bottom" and StringName(lot["frontage_edge"]) != &"s_top":
				continue
			alley_backed += 1
			check_eq(StringName(lot["access_edge"]), StringName(alley["key"]), "a long-street lot accesses the alley")
			check_eq(StringName(lot["garage"]), &"rear_alley", "and defaults to a rear-alley garage")
	check_true(alley_backed >= 6, "several lots back onto the alley (got %d)" % alley_backed)

	var shallow := BlockExtractor.extract(_rect(0, 0, 120, 24), _street_rect_graph(120, 24), [], _params({
		"rear_alleys": true,
	}))
	if not shallow.is_empty():
		var refused := AlleyCarver.carve(shallow[0], _params({"min_lot_depth_m": 15.0}))
		check_false(bool(refused["ok"]), "a 24 m block is too shallow for a rear alley")
		check_eq(String(refused["reason"]), "alley_too_shallow", "and says why")
		check_eq(((refused["issues"] as Array)[0] as Dictionary)["code"], &"alley_too_shallow", "with an issue")


## DESIGN §6.1: `rear_alley` is forced on an alley lot unless the garage is pinned, and
## `side_turn` belongs to ordinary street corners - it does not survive an alley access.
## `PlanParams.GARAGES` is front/rear_alley/side_turn only, so there is no third option.
func test_alley_access_forces_rear_alley_unless_pinned() -> void:
	var blocks := _extract_rect(120.0, 70.0, {"rear_alleys": true})
	if blocks.is_empty():
		return
	var carved := AlleyCarver.carve(blocks[0], _params({"garage": "side_turn"}))
	if not bool(carved.get("ok", false)):
		return
	var alley_key := StringName((carved["alley"] as Dictionary).get("key", &""))
	var alley_lots := 0
	var street_corners := 0
	for raw_half in carved["halves"] as Array:
		var half: Dictionary = raw_half
		var lots := LotTiler.tile(half, _params({"garage": "side_turn"}))
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(lot.get("kind", &"")) != &"lot":
				continue
			if StringName(lot.get("access_edge", &"")) == alley_key:
				alley_lots += 1
				check_eq(StringName(lot.get("garage", &"")), &"rear_alley",
					"an alley access forces the rear garage even under side_turn")
			elif bool(lot.get("corner", false)) and StringName(lot.get("access_edge", &"")) != alley_key:
				street_corners += 1
				check_eq(StringName(lot.get("garage", &"")), &"side_turn",
					"an ordinary street corner keeps its side-turn garage")
	check_true(alley_lots > 0, "the fixture really has alley-access lots (got %d)" % alley_lots)
	# With an alley every lot backs onto it, so an uncarved block supplies the ordinary corners.
	for lot in LotTiler.tile(_extract_rect(120.0, 70.0)[0], _params({"garage": "side_turn"})):
		if StringName(lot.get("kind", &"")) == &"lot" and bool(lot.get("corner", false)):
			street_corners += 1
			check_eq(StringName(lot.get("garage", &"")), &"side_turn",
				"an ordinary street corner keeps its side-turn garage")
	check_true(street_corners > 0, "and street corners to compare against (got %d)" % street_corners)

	# An explicit pin is the one thing that outranks the rule.
	var pinned_id := StringName("")
	var pinned_block := StringName("")
	for raw_half in carved["halves"] as Array:
		var half: Dictionary = raw_half
		for raw_lot in LotTiler.tile(half, _params({"garage": "side_turn"})):
			var lot: Dictionary = raw_lot
			if StringName(lot.get("kind", &"")) != &"lot":
				continue
			if StringName(lot.get("access_edge", &"")) == alley_key and pinned_id == &"":
				pinned_id = StringName(lot.get("key", &""))
				pinned_block = StringName(half.get("key", &""))
	if pinned_id == &"":
		return
	var pin := {
		"kind": &"set_lot_garage", "block_key": pinned_block,
		"lot_key": pinned_id, "garage": &"front",
	}
	for raw_half in carved["halves"] as Array:
		var half: Dictionary = raw_half
		if StringName(half.get("key", &"")) != pinned_block:
			continue
		for raw_lot in LotTiler.tile(half, _params({"garage": "side_turn"}), [pin]):
			var lot: Dictionary = raw_lot
			if StringName(lot.get("key", &"")) != pinned_id:
				continue
			check_eq(StringName(lot.get("garage", &"")), &"front", "the pin wins over the alley rule")
			check_true(bool(lot.get("pinned", false)), "and the lot reads as pinned")


func test_corner_lots_span_two_street_stretches() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var lots := LotTiler.tile(blocks[0], _params())
	var corners := 0
	for raw in lots:
		var lot: Dictionary = raw
		if not bool(lot.get("corner", false)):
			continue
		corners += 1
		check_eq((lot["frontage_stretches"] as Array).size(), 2, "a corner lot has two street stretches")
		var first := StringName(((lot["frontage_stretches"] as Array)[0] as Dictionary)["edge_key"])
		var second := StringName(((lot["frontage_stretches"] as Array)[1] as Dictionary)["edge_key"])
		check_ne(first, second, "and they are different streets")
	check_eq(corners, 4, "each block corner gets one lot that spans it")


func test_deep_block_becomes_commons_or_suggests_a_cut() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var params := _params({"lot_depth_m": 20.0})
	var lots := LotTiler.tile(blocks[0], params)
	var commons := 0
	var suggested := false
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"commons":
			commons += 1
			for raw_issue in lot.get("issues", []):
				var issue: Dictionary = raw_issue
				if StringName(issue.get("code", &"")) == &"block_too_deep" and issue.has("suggested_cut"):
					suggested = true
	check_true(commons >= 1, "the deep core is an explicit commons, never untyped area")
	check_true(suggested, "and carries a block_too_deep issue with a suggested cut")
	var coverage := LotTiler.check_coverage(blocks[0], lots)
	check_true(bool(coverage["ok"]), "coverage still holds with commons: %s" % str(coverage["untyped"]))


# --- re-flow ----------------------------------------------------------------


func test_place_lot_is_exact_and_reflows() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	block["params"] = _params()
	var loop := LotTiler.loop_for(block, _params())
	var center := FrontageLoop.s_for(loop, &"s_bottom", 0.5)
	var result := LotReflow.place_lot(block, center, 20.0)
	check_true(bool(result["ok"]), "place_lot succeeds: %s" % String(result["reason"]))
	var lots: Array = result["lots"]
	var placed := {}
	for raw in lots:
		var lot: Dictionary = raw
		if StringName(lot.get("frontage_edge", &"")) != &"s_bottom":
			continue
		if bool(lot.get("corner", false)):
			continue
		if absf(float(lot["frontage_m"]) - 20.0) <= 0.01:
			placed = lot
			break
	check_false(placed.is_empty(), "the placed lot is exactly 20 m of frontage")
	if not placed.is_empty():
		check_true(bool(placed["pinned"]), "and is pinned")
		check_almost(float(placed["frontage_m"]), 20.0, 0.01, "frontage is 20 +/- 0.01 m")
	var coverage: Dictionary = result["coverage"]
	check_true(bool(coverage["ok"]), "neighbours re-flow with no gap: %s" % str(coverage["untyped"]))


func test_move_station_quantises_and_keeps_pair_width() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	block["params"] = _params()
	var loop := LotTiler.loop_for(block, _params())
	var stations := LotTiler.stations_for(block, _params())
	var index := 2
	var count := stations.size()
	var before := fposmod(
		float(stations[(index + 1) % count]["s"]) - float(stations[(index - 1 + count) % count]["s"]),
		float(loop["length"])
	)
	var target := float(stations[index]["s"]) + 3.3
	var result := LotReflow.move_station(block, index, target)
	check_true(bool(result["ok"]), "move_station succeeds: %s" % String(result["reason"]))
	var moved: Array = result["stations"]
	var after := fposmod(
		float(moved[(index + 1) % count]["s"]) - float(moved[(index - 1 + count) % count]["s"]),
		float(loop["length"])
	)
	check_almost(after, before, 0.01, "the pair keeps its total width")
	var moved_s := float(moved[index]["s"])
	check_almost(fposmod(moved_s, 0.5), 0.0, 0.0001, "the new station is quantised to 0.5 m")
	check_true(bool(moved[index]["pinned"]), "the dragged station stays pinned")


func test_merge_then_split_restores_count() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	block["params"] = _params()
	var lots := LotTiler.tile(block, _params())
	var count := lots.size()
	check_true(count >= 4, "plenty of lots to merge")
	var first: Dictionary = lots[0]
	var second: Dictionary = lots[1]
	var merged := LotReflow.merge(block, StringName(first["key"]), StringName(second["key"]))
	check_true(bool(merged["ok"]), "merge succeeds: %s" % String(merged["reason"]))
	check_eq((merged["lots"] as Array).size(), count - 1, "merge leaves one fewer lot")

	var next_block: Dictionary = block.duplicate(true)
	next_block["stations"] = merged["stations"]
	var merged_lots: Array = merged["lots"]
	var target_key := StringName((merged_lots[0] as Dictionary)["key"])
	var split := LotReflow.split(next_block, target_key, 2)
	check_true(bool(split["ok"]), "split succeeds: %s" % String(split["reason"]))
	check_eq((split["lots"] as Array).size(), count, "split restores the count")


func test_gap_is_typed_with_its_width() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	block["params"] = _params()
	var loop := LotTiler.loop_for(block, _params())
	var start := FrontageLoop.s_for(loop, &"s_bottom", 0.5) - 3.0
	var result := LotReflow.add_gap(block, start, start + 6.0, &"gap")
	check_true(bool(result["ok"]), "add_gap succeeds: %s" % String(result["reason"]))
	var found := false
	for raw in result["lots"] as Array:
		var lot: Dictionary = raw
		if StringName(lot.get("kind", &"")) == &"gap" and absf(float(lot["frontage_m"]) - 6.0) <= 0.01:
			found = true
	check_true(found, "a 6 m gap is typed gap with width 6")
	var coverage: Dictionary = result["coverage"]
	check_true(bool(coverage["ok"]), "the gap keeps coverage: %s" % str(coverage["untyped"]))


func test_pin_survives_the_street_moving() -> void:
	var before_blocks := _extract_rect(120.0, 70.0)
	var after_blocks := _extract_rect(120.0, 75.0)
	if before_blocks.is_empty() or after_blocks.is_empty():
		check_true(false, "fixture blocks")
		return
	var moved: Dictionary = after_blocks[0]
	moved["params"] = _params()
	var loop := LotTiler.loop_for(moved, _params())
	var anchor_s := FrontageLoop.s_for(loop, &"s_bottom", 0.6)
	var lots := LotTiler.tile(moved, _params(), [{
		"kind": &"pin_station",
		"block_key": StringName(moved["key"]),
		"edge_key": &"s_bottom",
		"t": 0.6,
	}])
	var pinned := false
	for raw in lots:
		var lot: Dictionary = raw
		if not bool(lot.get("pinned", false)) or StringName(lot["frontage_edge"]) != &"s_bottom":
			continue
		# The pin is anchored as (edge_key, t). A lot at the same t on the moved
		# frontage proves the pin was not re-derived from world positions.
		var anchor: Dictionary = lot.get("anchor", {})
		if absf(float(anchor.get("t", -1.0)) - 0.6) <= 0.2:
			pinned = true
	check_true(pinned, "a pin anchored at (s_bottom, 0.6) survives the street moving 5 m (anchor s %.1f of %.0f)" % [anchor_s, float(loop["length"])])
	check_true(bool(LotTiler.check_coverage(moved, lots)["ok"]), "the moved block still covers")


func test_oversized_lot_advisory() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	block["params"] = _params()
	var loop := LotTiler.loop_for(block, _params())
	var result := LotReflow.place_lot(block, FrontageLoop.s_for(loop, &"s_top", 0.5), 40.0)
	check_true(bool(result["ok"]), "a 40 m placement is legal: %s" % String(result["reason"]))
	var advisory := {}
	for raw in result["lots"] as Array:
		var lot: Dictionary = raw
		for raw_issue in lot.get("issues", []):
			var issue: Dictionary = raw_issue
			if StringName(issue.get("code", &"")) == &"lot_oversized":
				advisory = issue
	check_false(advisory.is_empty(), "a lot wider than 2 x lot_width is flagged")
	if not advisory.is_empty():
		check_eq(StringName((advisory["fix"] as Dictionary).get("action", &"")), &"split", "with a split fix")


# --- follow-ups (#2 short end walls, #4 freeform identity) -------------------


## A wall between two corner lots shorter than min_width used to survive as one sliver
## lot. It is absorbed into the earlier corner lot, with pins untouched.
func test_short_end_wall_is_absorbed_without_a_sliver() -> void:
	var blocks := _extract_rect(120.0, 70.0, {"rear_alleys": true})
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var carved := AlleyCarver.carve(blocks[0], _params())
	check_true(bool(carved["ok"]), "the alley halves exist: %s" % String(carved.get("reason", "")))
	if not bool(carved["ok"]):
		return
	var params := _params()
	var min_width := maxf(0.6 * 15.0, 9.1)
	for raw_half in carved["halves"] as Array:
		var half: Dictionary = raw_half
		var lots := LotTiler.tile(half, params)
		var narrow := 0
		var corners := 0
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(lot.get("kind", &"")) != &"lot":
				continue
			if bool(lot.get("corner", false)):
				corners += 1
			if float(lot["frontage_m"]) < min_width - 0.01:
				narrow += 1
		check_eq(narrow, 0, "no sub-min_width sliver remains in %s" % String(half["key"]))
		check_true(corners >= 2, "the end-wall corners survive as corner lots")
		var coverage := LotTiler.check_coverage(half, lots)
		check_true(bool(coverage["ok"]), "absorption keeps coverage: %s" % str(coverage["untyped"]))

		# An edited plan supplies its own stations; absorption only ever touches
		# freshly generated ones, so a pinned divider can never be swallowed.
		var stations := LotTiler.default_stations(half, params)
		check_true(stations.size() >= 4, "the default station set is usable")
		if stations.size() >= 4:
			stations[1]["pinned"] = true
		var pinned_half: Dictionary = half.duplicate(true)
		pinned_half["stations"] = stations
		var pinned_lots := LotTiler.tile(pinned_half, params)
		var pinned := false
		for raw_lot in pinned_lots:
			if bool((raw_lot as Dictionary).get("pinned", false)):
				pinned = true
		check_true(pinned, "a supplied pin survives")
		check_eq((LotTiler.stations_for(pinned_half, params) as Array).size(), stations.size(), "and no station is dropped")
		check_true(bool(LotTiler.check_coverage(pinned_half, pinned_lots)["ok"]), "with coverage intact")


## Freeform lots are keyed by stable override identity, never by their position in the
## lot list, so a merge or split elsewhere cannot re-key them.
func test_freeform_lot_key_is_a_stable_override_identity() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	var params := _params()
	var shape := _rect(40.0, 0.0, 25.0, 30.0)
	var record := {
		"kind": &"freeform_lot",
		"block_key": StringName(block["key"]),
		"polygon": shape,
	}
	var first := LotTiler.tile(block, params, [record])
	var first_key := _freeform_key_in(first)
	check_ne(first_key, &"", "the freehand lot carries a freeform key")
	check_true(String(first_key).begins_with("%s/freeform_" % String(block["key"])), "keyed by block + identity")
	check_false(String(first_key).ends_with("/lot_0"), "not by its position in the lot list")

	var fewer := LotTiler.default_stations(block, params)
	fewer.remove_at(fewer.size() - 1)
	var shorter_block: Dictionary = block.duplicate(true)
	shorter_block["stations"] = fewer
	var second := LotTiler.tile(shorter_block, params, [record])
	check_eq(_freeform_key_in(second), first_key, "the key does not move when the surrounding lots change")
	check_true(bool(LotTiler.check_coverage(shorter_block, second)["ok"]), "coverage holds with a freeform lot")

	var explicit := record.duplicate()
	explicit["id"] = "pick_7"
	var explicit_key := StringName("%s/freeform_pick_7" % String(block["key"]))
	var with_garage: Array = [explicit, {
		"kind": &"set_lot_garage",
		"block_key": StringName(block["key"]),
		"lot_key": explicit_key,
		"garage": &"rear_alley",
	}]
	var found := {}
	for raw_lot in LotTiler.tile(block, params, with_garage):
		if StringName((raw_lot as Dictionary)["key"]) == explicit_key:
			found = raw_lot
	check_false(found.is_empty(), "an explicit override id names the lot")
	if not found.is_empty():
		check_eq(StringName(found["garage"]), &"rear_alley", "set_lot_garage resolves through that key")

	block["params"] = params
	var a := LotReflow.freeform_to_stations(block, shape)
	var b := LotReflow.freeform_to_stations(block, shape)
	check_true(bool(a["ok"]) and bool(b["ok"]), "freeform_to_stations accepts the shape: %s" % String(a["reason"]))
	if bool(a["ok"]) and bool(b["ok"]):
		var id_a := String(((a["overrides"] as Array)[0] as Dictionary).get("id", ""))
		var id_b := String(((b["overrides"] as Array)[0] as Dictionary).get("id", ""))
		check_ne(id_a, "", "the override carries an identity")
		check_eq(id_a, id_b, "and the same polygon gives the same identity")


func _freeform_key_in(lots: Array) -> StringName:
	for raw in lots:
		var key := StringName((raw as Dictionary).get("key", &""))
		if String(key).contains("/freeform_"):
			return key
	return &""


# --- review fix: coverage must check occupancy, not only areas ---------------


## A lot shifted 2 m out of the block keeps its own area, so the area total still
## matches and only a direct containment check can see the strip (0.36 % of the block).
func test_coverage_rejects_off_block_occupancy() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	var params := _params()
	var lots := LotTiler.tile(block, params)
	var clean := LotTiler.check_coverage(block, lots)
	check_true(bool(clean["ok"]), "the untampered tiling passes")
	check_eq((clean["outside"] as Array).size(), 0, "and reports no off-block item")

	var index := -1
	for i in lots.size():
		var lot: Dictionary = lots[i]
		if StringName(lot.get("kind", &"")) != &"lot" or bool(lot.get("corner", false)):
			continue
		if StringName(lot.get("frontage_edge", &"")) != &"s_bottom":
			continue
		var lowest := INF
		for point in FrontageLoop.polygon_of(lot["polygon"]):
			lowest = minf(lowest, point.y)
		if absf(lowest) <= 0.01:
			index = i
			break
	check_true(index >= 0, "a bottom lot touches z = 0")
	if index < 0:
		return
	var moved: Dictionary = (lots[index] as Dictionary).duplicate(true)
	var outward := PackedVector2Array()
	var span := 0.0
	for point in FrontageLoop.polygon_of(moved["polygon"]):
		outward.append(point + Vector2(0.0, -2.0))
	moved["polygon"] = outward
	span = absf(float(moved["area_m2"]))
	var tampered: Array = lots.duplicate()
	tampered[index] = moved
	var broken := LotTiler.check_coverage(block, tampered)
	check_lt(float(broken["area_error_ratio"]), 0.005, "the area total alone still looks right")
	var outside: Array = broken["outside"]
	check_eq(outside.size(), 1, "the off-block item is reported separately (lot area %.0f m2)" % span)
	if outside.size() == 1:
		var entry: Dictionary = outside[0]
		check_eq(StringName(entry.get("reason", &"")), &"outside_block", "with its own reason")
		check_almost(float(entry.get("area_m2", 0.0)), 30.0, 1.0, "and the strip area (2 m x lot width)")
		check_eq(StringName(entry.get("key", &"")), StringName((lots[index] as Dictionary)["key"]), "keyed to the lot")
	check_false(bool(broken["ok"]), "so coverage fails")

	# Designated non-lot fills stay valid: a gap and a commons are not "off-block".
	var gap_block: Dictionary = block.duplicate(true)
	gap_block["params"] = params
	var gap := LotReflow.add_gap(gap_block, 200.0, 206.0, &"gap")
	check_true(bool(gap["ok"]), "a 6 m gap is still a valid fill: %s" % String(gap["reason"]))
	check_eq(((gap["coverage"] as Dictionary)["outside"] as Array).size(), 0, "gap items are inside the block")
	var deep := LotTiler.tile(block, _params({"lot_depth_m": 20.0}))
	var deep_coverage := LotTiler.check_coverage(block, deep)
	check_true(bool(deep_coverage["ok"]), "commons is still a valid fill")
	check_eq((deep_coverage["outside"] as Array).size(), 0, "commons items are inside the block")


func test_coverage_rejects_a_lot_inside_a_zone_hole() -> void:
	var zones: Array = [{"key": &"z_park", "polygon": _rect(45, 25, 25, 20), "zone": 4}]
	var holed := BlockExtractor.extract(_rect(0, 0, 120, 70), _street_rect_graph(120, 70), zones, _params())
	if holed.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = holed[0]
	var lots := LotTiler.tile(block, _params())
	check_true(bool(LotTiler.check_coverage(block, lots)["ok"]), "the tiling avoids the hole")
	var intruder := {
		"key": &"test/intruder",
		"block_key": StringName(block["key"]),
		"kind": &"lot",
		"polygon": _rect(45, 25, 25, 20),
		"area_m2": 500.0,
	}
	var with_intruder: Array = lots.duplicate()
	with_intruder.append(intruder)
	var broken := LotTiler.check_coverage(block, with_intruder)
	var reasons: Array = []
	for raw_entry in broken["outside"] as Array:
		reasons.append(StringName((raw_entry as Dictionary).get("reason", &"")))
	check_true(reasons.has(&"in_hole"), "a lot occupying a zone hole is reported as in_hole")
	check_false(bool(broken["ok"]), "and fails coverage")


func test_coverage_rejects_an_unknown_nonempty_kind() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	var lots := LotTiler.tile(block, _params())
	check_true(bool(LotTiler.check_coverage(block, lots)["ok"]), "the tiling passes")
	var relabelled: Array = lots.duplicate(true)
	(relabelled[0] as Dictionary)["kind"] = &"parking_apron"
	var broken := LotTiler.check_coverage(block, relabelled)
	var reasons: Array = []
	for raw_entry in broken["untyped"] as Array:
		reasons.append(StringName((raw_entry as Dictionary).get("reason", &"")))
	check_true(reasons.has(&"unknown_kind"), "a non-empty unknown kind is not a licence")
	check_false(bool(broken["ok"]), "and fails coverage")


func test_freeform_identity_is_rotation_canonical() -> void:
	var blocks := _extract_rect(120.0, 70.0)
	if blocks.is_empty():
		check_true(false, "fixture block")
		return
	var block: Dictionary = blocks[0]
	var params := _params()
	var block_key := StringName(block["key"])
	var ring := _rect(40.0, 0.0, 25.0, 30.0)
	var rotated := PackedVector2Array([ring[2], ring[3], ring[0], ring[1]])
	check_eq(
		LotTiler.freeform_identity(ring),
		LotTiler.freeform_identity(rotated),
		"the same ring started at another vertex keeps its identity"
	)
	var base := {"kind": &"freeform_lot", "block_key": block_key, "polygon": ring}
	var turned := {"kind": &"freeform_lot", "block_key": block_key, "polygon": rotated}
	check_eq(LotTiler.freeform_key(block_key, base), LotTiler.freeform_key(block_key, turned), "so their keys match")
	check_eq(_freeform_key_in(LotTiler.tile(block, params, [base])), _freeform_key_in(LotTiler.tile(block, params, [turned])), "tiling either orientation gives one identity")

	var renamed := {"kind": &"freeform_lot", "block_key": block_key, "id": "pick_9", "polygon": _rect(60.0, 0.0, 10.0, 10.0)}
	var renamed_key := LotTiler.freeform_key(block_key, renamed)
	check_eq(String(renamed_key), "%s/freeform_pick_9" % String(block_key), "an explicit id is used verbatim")
	check_eq(
		renamed_key,
		LotTiler.freeform_key(block_key, {"kind": &"freeform_lot", "block_key": block_key, "id": "pick_9"}),
		"and does not depend on the polygon"
	)


# --- determinism and stress -------------------------------------------------


func test_equal_input_gives_equal_output() -> void:
	var boundary := _rect(0, 0, 120, 70)
	var graph := _street_rect_graph(120.0, 70.0)
	var params := _params()
	var first := BlockExtractor.extract(boundary, graph, [], params)
	var second := BlockExtractor.extract(boundary, graph, [], params)
	check_eq(first.size(), second.size(), "the same boundary gives the same block count")
	if first.is_empty() or second.is_empty():
		return
	check_eq(StringName(first[0]["key"]), StringName(second[0]["key"]), "the block key is stable")
	check_eq(str(LotTiler.tile(first[0], params)), str(LotTiler.tile(second[0], params)), "tiling is deterministic")


func test_hundred_seeded_blocks_pass_coverage() -> void:
	var failures: Array[String] = []
	for seed in 100:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var width := rng.randf_range(45.0, 95.0)
		var height := rng.randf_range(45.0, 95.0)
		var half := rng.randf_range(2.0, 6.0)
		var params := _params({
			"lot_width_m": rng.randf_range(10.0, 20.0),
			"lot_depth_m": rng.randf_range(15.0, 30.0),
		})
		var blocks := BlockExtractor.extract(
			_rect(0, 0, width, height),
			_street_rect_graph(width, height, half),
			[],
			params
		)
		if blocks.is_empty():
			failures.append("seed %d: no block (%.1f x %.1f, hw %.1f)" % [seed, width, height, half])
			continue
		for raw in blocks:
			var lots := LotTiler.tile(raw, params)
			var coverage := LotTiler.check_coverage(raw, lots)
			if not bool(coverage["ok"]):
				failures.append("seed %d (%.1f x %.1f): ratio %.4f, overlaps %d, untyped %d" % [
					seed,
					width,
					height,
					float(coverage["area_error_ratio"]),
					(coverage["overlaps"] as Array).size(),
					(coverage["untyped"] as Array).size(),
				])
	check_eq(failures.size(), 0, "100 seeded blocks cover: %s" % str(failures.slice(0, 3)))
