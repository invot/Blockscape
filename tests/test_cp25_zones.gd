extends "res://tests/TestCase.gd"
## CP2.5 - custom zone carving and zone layouts.
##
## Fixtures are hand-built plan polygons plus DESIGN §6.3 street graphs, so the
## zone maths is proven without StreetSynth. The street sits just outside the block
## on the tested side, which makes the plan-relative frontage frame exact. Every
## lot, pad and parking ring is checked for CCW winding via Geom2D.signed_area.

const HW := 6.0


# --- fixtures ---------------------------------------------------------------


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2, half_width: float = HW) -> Dictionary:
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


## Streets whose bands sit outside the boundary: the extracted block is the rect.
func _street_rect_graph(width: float, height: float, half_width: float = HW) -> Dictionary:
	return _graph([
		_edge(&"s_bottom", Vector2(-30.0, -half_width), Vector2(width + 30.0, -half_width), half_width),
		_edge(&"s_right", Vector2(width + half_width, height + 30.0), Vector2(width + half_width, -30.0), half_width),
		_edge(&"s_top", Vector2(width + 30.0, height + half_width), Vector2(-30.0, height + half_width), half_width),
		_edge(&"s_left", Vector2(-half_width, -30.0), Vector2(-half_width, height + 30.0), half_width),
	])


func _south_street() -> Dictionary:
	return _graph([_edge(&"s_bottom", Vector2(-30.0, -HW), Vector2(120.0, -HW), HW)])


func _north_street() -> Dictionary:
	return _graph([_edge(&"s_top", Vector2(120.0, 76.0), Vector2(-30.0, 76.0), HW)])


func _zone(key: StringName, category: int, polygon: PackedVector2Array, params: Dictionary = {}) -> Dictionary:
	return {"key": key, "category": category, "polygon": polygon, "params": params}


func _lot_params() -> Dictionary:
	return {"lot_width_m": 15.0, "lot_depth_m": 35.0, "garage": &"front"}


func _block_120x70(zones: Array = []) -> Array[Dictionary]:
	return BlockExtractor.extract(_rect(0, 0, 120, 70), _street_rect_graph(120, 70), zones, _lot_params())


func _zone_areas(block: Dictionary) -> Array:
	var rows: Variant = block.get("zone_areas", [])
	return rows if rows is Array else []


func _issue_codes(block: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	var rows: Variant = block.get("issues", [])
	if rows is Array:
		for raw in rows as Array:
			if raw is Dictionary:
				out.append(StringName((raw as Dictionary).get("code", &"")))
	return out


func _has_issue(block: Dictionary, code: StringName) -> bool:
	return _issue_codes(block).has(code)


func _ccw(polygon: PackedVector2Array) -> bool:
	return Geom2D.signed_area(polygon) > 0.0


func _find_kind(rows: Array, kind: StringName) -> Dictionary:
	for raw in rows:
		if raw is Dictionary:
			var row: Dictionary = raw
			if StringName(row.get("kind", &"")) == kind:
				return row
	return {}


func _count_kind(rows: Array, kind: StringName) -> int:
	var count := 0
	for raw in rows:
		if raw is Dictionary and StringName((raw as Dictionary).get("kind", &"")) == kind:
			count += 1
	return count


func _inside(polygon: PackedVector2Array, container: PackedVector2Array) -> bool:
	return absf(ZoneLayoutCommon.overlap_area(polygon, container) - absf(Geom2D.signed_area(polygon))) <= 0.5


func _block_with_hole(hole: PackedVector2Array) -> Dictionary:
	var blocks := _block_120x70()
	var block: Dictionary = blocks[0]
	var ring := _hole_ring(_rect(0.0, 0.0, 120.0, 70.0), hole)
	check_true(ring.size() >= 3, "fixture hole ring is usable")
	block["holes"] = [ring]
	return block


func _hole_rings(block: Dictionary) -> Array:
	var rows: Variant = block.get("holes", [])
	return rows if rows is Array else []


func _contains_ring(holes: Array, expected: PackedVector2Array) -> bool:
	var expected_area := absf(Geom2D.signed_area(expected))
	if expected_area <= 0.0:
		return false
	for raw in holes:
		var ring := FrontageLoop.polygon_of(raw)
		if ZoneLayoutCommon.overlap_area(ring, expected) >= expected_area * 0.9:
			return true
	return false


func _hole_ring(outer: PackedVector2Array, cutter: PackedVector2Array) -> PackedVector2Array:
	for piece in Geometry2D.clip_polygons(outer, cutter):
		if Geom2D.signed_area(piece) < 0.0:
			return FrontageLoop.clean_ring(piece)
	return PackedVector2Array()


# --- carving ----------------------------------------------------------------


func test_park_carve_keeps_coverage_within_half_percent() -> void:
	var park := _zone(
		&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 18.0, 30.0, 20.0),
		{"trail_density": &"low", "amenities": []}
	)
	var carved := ZoneCarver.carve(_block_120x70(), [park])
	check_eq(carved.size(), 1, "one block survives carving")
	var block: Dictionary = carved[0]
	check_eq(_zone_areas(block).size(), 1, "the park zone is accepted")
	check_true(not _has_issue(block, &"zone_outside"), "an interior park is not outside")
	check_eq((block.get("holes", []) as Array).size(), 1, "the park becomes one explicit hole")
	var zone_area := ZoneCarver.zone_area_for(block, &"z_park")
	check_true(not zone_area.is_empty(), "the zone record is stored on the block")
	var hole := FrontageLoop.polygon_of((block.get("holes", []) as Array)[0])
	check_almost(
		absf(Geom2D.signed_area(hole)), float(zone_area["area_m2"]), 0.5,
		"the hole is exactly the carved zone plus its exterior buffer"
	)
	check_almost(float(zone_area["buffer_m"]), 3.0, 0.001, "park uses its 3 m exterior buffer")

	var lots := LotTiler.tile(block, _lot_params(), [])
	check_true(lots.size() >= 6, "the rest of the block still tiles")
	var coverage := ZoneCarver.check_coverage(block, lots)
	check_true(bool(coverage["ok"]), "coverage holds with zone areas: %s" % str(coverage))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "block area error stays under 0.5 %")
	check_almost(
		float(coverage["zone_area_m2"]), float(zone_area["area_m2"]), 0.5,
		"the carved zone is counted once"
	)
	for raw in lots:
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		var centre := ZoneLayoutCommon.centroid(polygon)
		check_true(
			not Geom2D.point_in_polygon(centre, FrontageLoop.polygon_of(zone_area["polygon"])),
			"no lot is placed inside the park"
		)


func test_overlapping_zones_are_refused() -> void:
	var first := _zone(&"z_a", CustomZonePlan.Category.PARK, _rect(10.0, 10.0, 30.0, 25.0))
	var second := _zone(&"z_b", CustomZonePlan.Category.PARK, _rect(25.0, 20.0, 30.0, 25.0))
	var carved := ZoneCarver.carve(_block_120x70(), [first, second])
	var block: Dictionary = carved[0]
	check_true(_has_issue(block, &"zone_overlap"), "the overlap is a blocking issue")
	check_eq(_zone_areas(block).size(), 1, "only the first key is carved")
	check_eq(StringName(ZoneCarver.zone_area_for(block, &"z_a").get("key", &"")), &"z_a", "z_a wins by key order")
	var issues: Array = block.get("issues", [])
	var blocking := false
	for raw in issues:
		var issue: Dictionary = raw
		if StringName(issue.get("code", &"")) == &"zone_overlap":
			blocking = StringName(issue.get("severity", &"")) == &"blocking"
	check_true(blocking, "zone_overlap is severity blocking")
	var lots := LotTiler.tile(block, _lot_params(), [])
	check_true(bool(ZoneCarver.check_coverage(block, lots)["ok"]), "coverage still holds after refusal")


func test_zone_leaving_the_block_is_refused() -> void:
	var outside := _zone(&"z_out", CustomZonePlan.Category.COMMERCIAL, _rect(100.0, 50.0, 40.0, 40.0))
	var carved := ZoneCarver.carve(_block_120x70(), [outside])
	var block: Dictionary = carved[0]
	check_true(_has_issue(block, &"zone_outside"), "a zone past the boundary is zone_outside")
	check_eq(_zone_areas(block).size(), 0, "nothing is carved")
	check_eq((block.get("holes", []) as Array).size(), 0, "the block keeps no hole")


func test_zone_over_a_reserved_hole_is_refused() -> void:
	var reserved := _rect(30.0, 25.0, 20.0, 20.0)
	var block := _block_with_hole(reserved)
	var park := _zone(&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 20.0, 30.0, 20.0))
	var carved := ZoneCarver.carve([block], [park])
	var out_block: Dictionary = carved[0]
	check_true(
		_has_issue(out_block, &"zone_reserved_overlap"),
		"a zone body over an existing hole is refused"
	)
	check_eq(_zone_areas(out_block).size(), 0, "nothing is carved over reserved area")
	check_eq(_hole_rings(out_block).size(), 1, "the reserved hole is untouched")
	var blocking := false
	for raw in out_block.get("issues", []):
		var issue: Dictionary = raw
		if StringName(issue.get("code", &"")) == &"zone_reserved_overlap":
			blocking = StringName(issue.get("severity", &"")) == &"blocking"
	check_true(blocking, "zone_reserved_overlap is blocking")
	var lots := LotTiler.tile(out_block, _lot_params(), [])
	check_true(bool(ZoneCarver.check_coverage(out_block, lots)["ok"]), "coverage holds after the refusal")


func test_buffer_over_a_reserved_hole_is_subtracted_once() -> void:
	var reserved := _rect(14.0, 15.0, 5.0, 10.0)
	var block := _block_with_hole(reserved)
	var park := _zone(&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 18.0, 30.0, 20.0))
	check_almost(
		ZoneLayoutCommon.overlap_area(_rect(20.0, 18.0, 30.0, 20.0), reserved), 0.0, 0.01,
		"fixture: the zone body does not touch the reserved hole"
	)
	var carved := ZoneCarver.carve([block], [park])
	var out_block: Dictionary = carved[0]
	check_true(not _has_issue(out_block, &"zone_reserved_overlap"), "a buffer-only overlap is accepted")
	check_eq(_zone_areas(out_block).size(), 1, "the park is carved")
	var zone_area := ZoneCarver.zone_area_for(out_block, &"z_park")
	var carved_polygon := FrontageLoop.polygon_of(zone_area.get("carved_polygon", PackedVector2Array()))
	check_almost(
		ZoneLayoutCommon.overlap_area(carved_polygon, reserved), 0.0, 0.01,
		"the carved zone is clipped around the reserved hole"
	)
	check_eq(_hole_rings(out_block).size(), 2, "reserved hole plus one zone hole")
	var first := FrontageLoop.polygon_of((_hole_rings(out_block) as Array)[0])
	var second := FrontageLoop.polygon_of((_hole_rings(out_block) as Array)[1])
	check_almost(
		ZoneLayoutCommon.overlap_area(first, second), 0.0, 0.01,
		"reserved and zone holes do not overlap (no duplicate area)"
	)
	check_almost(
		absf(Geom2D.signed_area(second)), float(zone_area["area_m2"]), 0.01,
		"the zone hole area is the carved area"
	)
	check_true(
		float(zone_area["area_m2"]) > absf(Geom2D.signed_area(_rect(20.0, 18.0, 30.0, 20.0))),
		"the buffer still grows the zone"
	)
	var lots := LotTiler.tile(out_block, _lot_params(), [])
	var coverage := ZoneCarver.check_coverage(out_block, lots)
	check_true(bool(coverage["ok"]), "coverage holds with a reserved hole: %s" % str(coverage))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "coverage within 0.5 %")

	var again := ZoneCarver.carve(carved, [park])
	check_eq(StringName(again[0]["key"]), StringName(out_block["key"]), "the block key is stable")
	check_eq(
		StringName(ZoneCarver.zone_area_for(again[0], &"z_park")["key"]), &"z_park",
		"the zone key is stable"
	)
	check_almost(
		float(ZoneCarver.zone_area_for(again[0], &"z_park")["area_m2"]), float(zone_area["area_m2"]), 0.01,
		"repeat carve keeps the carved area"
	)
	check_eq(_hole_rings(again[0]).size(), 2, "repeat carve keeps both holes")
	var lots_again := LotTiler.tile(again[0], _lot_params(), [])
	check_true(bool(ZoneCarver.check_coverage(again[0], lots_again)["ok"]), "coverage after repeat carve")


func test_enclosed_reserved_hole_forces_the_unbuffered_zone_and_survives_recarve() -> void:
	# A 16 m reserved hole inside a wide exterior buffer: enclosed by the buffered
	# silhouette, yet wider than the 15 m station spacing so no single wedge spans it
	# (CP1.4's documented hole-twin limit needs a hole a wedge fully contains).
	var reserved := _rect(2.0, 20.0, 16.0, 16.0)
	var block := _block_with_hole(reserved)
	var park := _zone(
		&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 18.0, 30.0, 20.0),
		{"exterior_buffer_m": 40.0}
	)
	var carved := ZoneCarver.carve([block], [park])
	var out_block: Dictionary = carved[0]
	check_true(not _has_issue(out_block, &"zone_reserved_overlap"), "the body still misses the hole")
	check_eq(_zone_areas(out_block).size(), 1, "the park is carved")
	var zone_area := ZoneCarver.zone_area_for(out_block, &"z_park")
	check_almost(float(zone_area["buffer_m"]), 0.0, 0.001, "the enclosing buffer falls back to zero")
	var carved_polygon := FrontageLoop.polygon_of(zone_area.get("carved_polygon", PackedVector2Array()))
	check_almost(
		ZoneLayoutCommon.overlap_area(carved_polygon, reserved), 0.0, 0.01,
		"the fallback carve stays off reserved land"
	)
	check_almost(
		absf(Geom2D.signed_area(carved_polygon)),
		absf(Geom2D.signed_area(_rect(20.0, 18.0, 30.0, 20.0))), 0.5,
		"the unbuffered zone body is the carved area"
	)
	check_eq(_hole_rings(out_block).size(), 2, "the reserved hole survives beside the zone hole")
	check_true(_contains_ring(_hole_rings(out_block), reserved), "the reserved hole is still a block hole")
	var coverage := ZoneCarver.check_coverage(out_block, LotTiler.tile(out_block, _lot_params(), []))
	check_true(bool(coverage["ok"]), "coverage holds with the preserved hole: %s" % str(coverage))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "coverage within 0.5 %")

	# Re-carve must not start treating the reserved land as zone land.
	var again := ZoneCarver.carve(carved, [park])
	var again_area := ZoneCarver.zone_area_for(again[0], &"z_park")
	check_eq(StringName(again[0]["key"]), StringName(out_block["key"]), "the block key is stable")
	check_eq(_hole_rings(again[0]).size(), 2, "the reserved hole survives a re-carve")
	check_true(_contains_ring(_hole_rings(again[0]), reserved), "reserved land is preserved across re-carve")
	check_almost(float(again_area["buffer_m"]), 0.0, 0.001, "the re-carve keeps the unbuffered fallback")
	check_almost(
		float(again_area["area_m2"]), float(zone_area["area_m2"]), 0.01,
		"the re-carve keeps the carved area"
	)
	var coverage_again := ZoneCarver.check_coverage(
		again[0], LotTiler.tile(again[0], _lot_params(), [])
	)
	check_true(bool(coverage_again["ok"]), "coverage after the re-carve")
	check_lt(float(coverage_again["area_error_ratio"]), 0.005, "coverage within 0.5 % after re-carve")


func test_explicit_holes_survive_and_recarve_replaces_only_its_own() -> void:
	var blocks := _block_120x70()
	var block: Dictionary = blocks[0]
	var hole := _hole_ring(_rect(0, 0, 120, 70), _rect(80.0, 45.0, 15.0, 15.0))
	check_true(hole.size() >= 3, "fixture hole ring is usable")
	block["holes"] = [hole]
	var park := _zone(&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 18.0, 30.0, 20.0))

	var once := ZoneCarver.carve([block], [park])
	check_eq((once[0].get("holes", []) as Array).size(), 2, "the explicit hole survives beside the zone hole")
	var area_once := float(ZoneCarver.zone_area_for(once[0], &"z_park")["area_m2"])

	var twice := ZoneCarver.carve(once, [park])
	check_eq((twice[0].get("holes", []) as Array).size(), 2, "re-carving replaces its own hole, not the explicit one")
	check_almost(
		float(ZoneCarver.zone_area_for(twice[0], &"z_park")["area_m2"]), area_once, 0.01,
		"re-carve is idempotent"
	)
	var lots := LotTiler.tile(twice[0], _lot_params(), [])
	check_true(bool(ZoneCarver.check_coverage(twice[0], lots)["ok"]), "coverage keeps the explicit hole out")


func test_zone_edges_are_sampled_with_arc_edge_math() -> void:
	var edges: Array = [
		{"start": Vector2(20.0, 18.0), "end": Vector2(50.0, 18.0), "curve_t": 0.5, "bulge_h": 2.0},
		{"start": Vector2(50.0, 18.0), "end": Vector2(50.0, 38.0), "curve_t": 0.5, "bulge_h": 0.0},
		{"start": Vector2(50.0, 38.0), "end": Vector2(20.0, 38.0), "curve_t": 0.5, "bulge_h": 0.0},
		{"start": Vector2(20.0, 38.0), "end": Vector2(20.0, 18.0), "curve_t": 0.5, "bulge_h": 0.0},
	]
	var polygon := ZoneCarver.zone_polygon({"key": &"z_arc", "category": 2, "edges": edges})
	check_true(polygon.size() > 4, "the arc edge is sampled, not chorded")
	check_true(_ccw(polygon), "sampled zone is CCW")
	var zone := {"key": &"z_arc", "category": CustomZonePlan.Category.PARK, "edges": edges}
	var result := ZoneLayouts.layout(zone, _south_street())
	check_true((result["paths"] as Array).size() >= 2, "layout accepts an arc-edged zone")


# --- residential ------------------------------------------------------------


func test_residential_layout_uses_plan_relative_frontage() -> void:
	var zone := _zone(
		&"z_res", CustomZonePlan.Category.RESIDENTIAL, _rect(0.0, 0.0, 90.0, 70.0),
		{"lot_width_m": 12.0, "lot_depth_m": 25.0, "garage": &"rear_alley"}
	)
	var south := ZoneLayouts.layout(zone, _south_street())
	var lots: Array = south["lots"]
	check_true(lots.size() >= 4, "residential zone tiles through LotTiler")
	var first: Dictionary = lots[0]
	var direction: Vector2 = first["frontage_dir"]
	var inward: Vector2 = first["access_dir"]
	check_eq(StringName(first["frontage_edge"]), &"s_bottom", "frontage names the south street")
	check_almost(direction.x, 1.0, 0.01, "frontage direction is plan +x")
	check_almost(direction.y, 0.0, 0.01, "frontage direction has no z component")
	check_almost(inward.y, 1.0, 0.01, "depth runs into the zone (+z) from the south street")

	for raw in lots:
		var lot: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		check_true(_ccw(polygon), "every residential lot is CCW")
		check_eq(int(lot["zone"]), CustomZonePlan.zone_value(CustomZonePlan.Category.RESIDENTIAL), "zone value stamped")
		check_true(_inside(polygon, _rect(0.0, 0.0, 90.0, 70.0)), "every residential lot stays in the zone")

	var overrides := ZoneLayouts.lot_params(zone)
	check_almost(float(overrides["lot_width_m"]), 12.0, 0.001, "lot_params carries the zone width")
	check_almost(float(overrides["lot_depth_m"]), 25.0, 0.001, "lot_params carries the zone depth")
	check_eq(StringName(overrides["garage"]), &"rear_alley", "lot_params carries the zone garage")
	var setbacks: Vector3 = overrides["setbacks_m"]
	check_almost(setbacks.x, 7.6, 0.001, "lot_params carries the front setback")
	check_true(ZoneLayouts.lot_params(_zone(&"z_c", CustomZonePlan.Category.CIVIC, _rect(0, 0, 40, 40))).is_empty(),
		"lot_params is residential-only")

	var north := ZoneLayouts.layout(zone, _north_street())
	var north_first: Dictionary = north["lots"][0]
	var north_inward: Vector2 = north_first["access_dir"]
	check_eq(StringName(north_first["frontage_edge"]), &"s_top", "the same zone fronts the north street")
	check_lt(north_inward.y, -0.9, "frontage is measured from the street that is actually nearest")


# --- commercial -------------------------------------------------------------


func test_residential_zone_tiles_through_lot_tiler_with_typed_remainder() -> void:
	var zone := _zone(
		&"z_res", CustomZonePlan.Category.RESIDENTIAL, _rect(0.0, 0.0, 90.0, 70.0),
		{"lot_width_m": 12.0, "lot_depth_m": 25.0}
	)
	var result := ZoneLayouts.layout(zone, _south_street())
	var lots: Array = result["lots"]
	check_true(lots.size() >= 4, "the zone tiles into street-facing lots")
	var block := ResidentialZoneLayout.synthetic_block(zone, _south_street())
	var items: Array = []
	items.append_array(lots)
	items.append_array(result["paths"])
	items.append_array(result["pads"])
	var coverage := LotTiler.check_coverage(block, items)
	check_true(bool(coverage["ok"]), "the in-zone block keeps the coverage invariant: %s" % str(coverage))
	check_lt(float(coverage["area_error_ratio"]), 0.005, "the in-zone block covers within 0.5 %")
	check_true(bool(result["coverage"]["ok"]), "the layout publishes its own coverage result")
	var total := 0.0
	for raw in items:
		var item: Dictionary = raw
		total += absf(Geom2D.signed_area(FrontageLoop.polygon_of(item["polygon"])))
	check_almost(total, 90.0 * 70.0, 90.0 * 70.0 * 0.005, "every square metre of the zone is typed")
	var remainder_ok := true
	var has_commons := false
	for raw in result["pads"]:
		var pad: Dictionary = raw
		var kind := StringName(pad.get("kind", &""))
		if kind != &"commons" and kind != &"gap":
			remainder_ok = false
		if kind == &"commons":
			has_commons = true
		check_eq(int(pad.get("zone", -1)), 0, "remainder carries the residential zone value")
	check_true(remainder_ok, "the remainder is typed only as gap or commons")
	check_true(has_commons, "the leftover core becomes an explicit commons")
	for raw in lots:
		var lot: Dictionary = raw
		check_eq(StringName(lot.get("frontage_edge", &"")), &"s_bottom", "every lot fronts the real street")
		check_true(_inside(FrontageLoop.polygon_of(lot["polygon"]), _rect(0.0, 0.0, 90.0, 70.0)), "lot stays in the zone")
	check_eq(str(result), str(ZoneLayouts.layout(zone, _south_street())), "the tiled zone is deterministic")


func test_commercial_layout_pads_parking_and_markers() -> void:
	var zone := _zone(
		&"z_com", CustomZonePlan.Category.COMMERCIAL, _rect(0.0, 0.0, 90.0, 70.0),
		{
			"typology": &"strip", "anchor": &"center", "drive_through_max": 2,
			"parking": &"court", "loading_bays": true,
		}
	)
	var result := ZoneLayouts.layout(zone, _south_street())
	var pads: Array = result["pads"]
	check_true(pads.size() >= 3, "a strip centre gets at least three pads")
	check_true(_count_kind(pads, &"loading_bay") >= 1, "loading bays sit at the rear")
	for raw in pads:
		var pad: Dictionary = raw
		check_true(_ccw(FrontageLoop.polygon_of(pad["polygon"])), "every commercial pad is CCW")
		check_eq(int(pad["zone"]), CustomZonePlan.zone_value(CustomZonePlan.Category.COMMERCIAL), "commercial zone value")

	var parking: Dictionary = result["parking"][0]
	check_eq(
		int(parking["stalls"]),
		CommercialZoneLayout.stall_capacity(float(parking["width_m"]), float(parking["depth_m"])),
		"stall count matches the 2.7 x 5.5 m stall and 7.3 m aisle formula"
	)
	check_true(int(parking["stalls"]) > 0, "the court has stalls")
	check_almost(float(parking["module_depth_m"]), 18.3, 0.001, "module depth is 2 x 5.5 + 7.3 m")
	check_eq(int(parking["stalls_per_row"]), int(floor(float(parking["width_m"]) / 2.7)), "stalls per row")
	check_eq((result["markers"] as Array).size(), 2, "two drive-through markers are the maximum")
	check_true(_ccw(FrontageLoop.polygon_of(parking["polygon"])), "parking polygon is CCW")

	var zero := ZoneLayouts.layout(
		_zone(&"z_com0", CustomZonePlan.Category.COMMERCIAL, _rect(0.0, 0.0, 90.0, 70.0),
			{"drive_through_max": 0}),
		_south_street()
	)
	check_eq((zero["markers"] as Array).size(), 0, "no markers when the parameter forbids them")

	var alley := ZoneLayouts.layout(
		_zone(&"z_com2", CustomZonePlan.Category.COMMERCIAL, _rect(0.0, 0.0, 90.0, 70.0),
			{"parking": &"rear_alley", "typology": &"big_box"}),
		_south_street()
	)
	check_true(not _find_kind(alley["paths"], &"service_alley").is_empty(), "rear alley is emitted")
	check_true((alley["pads"] as Array).size() >= 1, "big-box typology emits a box pad")


# --- park -------------------------------------------------------------------


func test_park_layout_density_amenities_and_canopy() -> void:
	var zone := _zone(
		&"z_park", CustomZonePlan.Category.PARK, _rect(0.0, 0.0, 90.0, 70.0),
		{
			"trail_density": &"high", "perimeter_sidewalk": true, "canopy_pct": 0.55,
			"amenities": [&"playground", &"pool", &"tennis", &"gazebo"],
		}
	)
	var result := ZoneLayouts.layout(zone, _south_street())
	check_eq(_count_kind(result["paths"], &"trail_loop"), 3, "high density gives three inward loops")
	check_almost(float(result["canopy_pct"]), 0.55, 0.001, "canopy percentage is passed through")
	var sidewalk := _find_kind(result["paths"], &"perimeter_sidewalk")
	check_true(not sidewalk.is_empty(), "perimeter sidewalk is emitted")
	check_almost(float(sidewalk["width_m"]), 1.8, 0.001, "perimeter sidewalk is 1.8 m")
	check_eq((result["pads"] as Array).size(), 4, "all four amenities fit on the fixture")
	for raw in result["pads"]:
		var pad: Dictionary = raw
		check_eq(int(pad["zone"]), CustomZonePlan.zone_value(CustomZonePlan.Category.PARK), "park zone value")
		check_true(_ccw(FrontageLoop.polygon_of(pad["polygon"])), "every amenity pad is CCW")
		check_true(_inside(FrontageLoop.polygon_of(pad["polygon"]), _rect(0.0, 0.0, 90.0, 70.0)), "amenity stays in the park")

	var low := ZoneLayouts.layout(
		_zone(&"z_park_low", CustomZonePlan.Category.PARK, _rect(0.0, 0.0, 90.0, 70.0),
			{"trail_density": &"low", "perimeter_sidewalk": false}),
		_south_street()
	)
	check_eq(_count_kind(low["paths"], &"trail_loop"), 1, "low density gives one loop")
	check_eq(_count_kind(low["paths"], &"perimeter_sidewalk"), 0, "sidewalk toggle is honoured")


# --- civic ------------------------------------------------------------------


func test_civic_layout_drop_off_expansion_and_stalls() -> void:
	var zone := _zone(
		&"z_civ", CustomZonePlan.Category.CIVIC, _rect(0.0, 0.0, 90.0, 70.0),
		{"drop_off": &"bus_loop", "parking_ratio": 4.0, "expansion_pct": 0.2}
	)
	var result := ZoneLayouts.layout(zone, _south_street())
	check_eq((result["lots"] as Array).size(), 1, "one institutional lot")
	var lot: Dictionary = result["lots"][0]
	check_eq(int(lot["zone"]), CustomZonePlan.zone_value(CustomZonePlan.Category.CIVIC), "civic zone value")
	check_true(_ccw(FrontageLoop.polygon_of(lot["polygon"])), "the institutional lot is CCW")
	check_true(_inside(FrontageLoop.polygon_of(lot["polygon"]), _rect(0.0, 0.0, 90.0, 70.0)), "lot stays in the zone")

	var loop := _find_kind(result["paths"], &"drop_off_loop")
	check_true(not loop.is_empty(), "a drop-off loop is emitted")
	check_true(float(loop["radius_m"]) >= 12.5, "drop-off loop radius is at least 12.5 m")

	var parking: Dictionary = result["parking"][0]
	check_eq(
		int(parking["stalls"]),
		CivicZoneLayout.stall_capacity(float(parking["gfa_m2"]), float(parking["ratio"])),
		"civic stalls come from the ratio per 100 m² of GFA"
	)
	check_true(int(parking["stalls"]) > 0, "the civic parking takes stalls")

	var expansion := _find_kind(result["pads"], &"expansion")
	check_true(not expansion.is_empty(), "a reserved expansion pad is emitted")
	check_true(float(expansion["pct"]) >= 0.15 and float(expansion["pct"]) <= 0.30, "expansion stays in the 15-30 % band")
	check_true(_ccw(FrontageLoop.polygon_of(expansion["polygon"])), "the expansion pad is CCW")

	var none := ZoneLayouts.layout(
		_zone(&"z_civ0", CustomZonePlan.Category.CIVIC, _rect(0.0, 0.0, 90.0, 70.0), {}),
		_south_street()
	)
	check_true(_find_kind(none["paths"], &"drop_off_loop").is_empty(), "no drop-off is optional, not forced")


# --- determinism ------------------------------------------------------------


func test_layouts_are_deterministic_and_ccw() -> void:
	var categories: Array[int] = [
		CustomZonePlan.Category.RESIDENTIAL,
		CustomZonePlan.Category.COMMERCIAL,
		CustomZonePlan.Category.PARK,
		CustomZonePlan.Category.CIVIC,
	]
	for category in categories:
		var zone := _zone(StringName("z_%d" % category), category, _rect(0.0, 0.0, 90.0, 70.0))
		var first := ZoneLayouts.layout(zone.duplicate(true), _south_street())
		var second := ZoneLayouts.layout(zone.duplicate(true), _south_street().duplicate(true))
		check_eq(str(first), str(second), "layout %d is deterministic" % category)
		check_true(ZoneLayouts.supports(category), "category %d has a layout module" % category)
		for bucket in ["lots", "paths", "pads", "parking"]:
			for raw in first[bucket]:
				var item: Dictionary = raw
				var polygon: Variant = item.get("polygon", null)
				if polygon is PackedVector2Array and (polygon as PackedVector2Array).size() >= 3:
					check_true(
						_ccw(polygon as PackedVector2Array),
						"category %d %s polygon is CCW" % [category, String(bucket)]
					)
