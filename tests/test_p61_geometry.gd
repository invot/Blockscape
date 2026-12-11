extends "res://tests/TestCase.gd"
## P6.1 — geometry coverage sweep: the public geometry that the waves never called
## directly. Arcs (analytic length, apex, tessellation, openings), blueprint
## measurements, road cross-section pricing and band spans, the baked-curve cache,
## and the two mesh accumulators' winding contract.
##
## Each expectation is derived by hand in the comment above it, so a failure names
## a real arithmetic disagreement, not a "looks different" golden.

const ARC_CHORD := 4.0
## bulge 0.25 on a 4 m chord: r = 4*(1+4*0.0625)/(8*0.25) = 2.5
const ARC_RADIUS := 2.5


func _arc_wall(bulge: float = 0.25) -> WallSegment:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(ARC_CHORD, 0.0))
	wall.set_arc_bulge(bulge)
	wall.height = 3.2
	return wall


func _box_blueprint(width: float = 20.0, depth: float = 15.0) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"p61_box"
	blueprint.name = "P61 Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var lower := FloorData.new()
	lower.floor_index = 0
	lower.ceiling_height = 3.2
	lower.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	lower.rebuild_slab()
	blueprint.floors.append(lower)
	var upper := FloorData.new()
	upper.floor_index = 1
	upper.ceiling_height = 2.8
	blueprint.floors.append(upper)
	blueprint.rebuild_slabs()
	return blueprint


func test_arc_radius_and_sweep_match_the_sagitta_formula() -> void:
	var wall := _arc_wall()
	check_true(wall.is_arc(), "a positive bulge makes the wall an arc")
	check_almost(wall.chord_length(), ARC_CHORD, 0.0001, "chord is the endpoint distance")
	check_almost(wall.arc_radius(), ARC_RADIUS, 0.0001, "radius from the sagitta ratio")
	check_almost(wall.arc_sweep(), 2.0 * asin(0.8), 0.0001, "sweep is 2 asin(chord / 2r)")
	check_almost(wall.length(), ARC_RADIUS * 2.0 * asin(0.8), 0.0001, "length is r times sweep")
	# An arc is longer than its chord; a straight wall is exactly its chord.
	check_true(wall.length() > wall.chord_length(), "the arc detours past the chord")
	var straight := WallSegment.new()
	straight.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	check_almost(straight.arc_radius(), 0.0, 0.000001, "a straight wall has no radius")
	check_almost(straight.length(), 4.0, 0.0001, "a straight wall is its chord")
	check_false(straight.is_arc(), "no bulge, no arc")


func test_arc_center_and_apex_follow_the_bulge_sign() -> void:
	var wall := _arc_wall()
	# midpoint (2,0) - left normal (0,1) * (2.5 - sagitta 1.0) = (2,-1.5)
	check_true(wall.arc_center().is_equal_approx(Vector2(2.0, -1.5)), "left bulge bends left")
	check_true(wall.point_at(0.5).is_equal_approx(Vector2(2.0, 1.0)), "apex is one sagitta left")
	var mirrored := _arc_wall(-0.25)
	check_true(mirrored.arc_center().is_equal_approx(Vector2(2.0, 1.5)), "a right bulge mirrors the centre")
	check_true(mirrored.point_at(0.5).is_equal_approx(Vector2(2.0, -1.0)), "and the apex mirrors too")
	# Every sampled point sits on the circle the radius describes.
	var centre := wall.arc_center()
	var worst := 0.0
	for step in 33:
		var point := wall.point_at(float(step) / 32.0)
		worst = maxf(worst, absf(point.distance_to(centre) - ARC_RADIUS))
	check_lt(worst, 0.0005, "every point is exactly one radius from the centre")
	check_true(wall.point_at(0.0).is_equal_approx(Vector2.ZERO), "t = 0 is the start point")
	check_true(wall.point_at(1.0).is_equal_approx(Vector2(ARC_CHORD, 0.0)), "t = 1 is the end point")


func test_polyline_and_tessellation_agree_with_arc_length() -> void:
	var wall := _arc_wall()
	var polyline := wall.polyline(8)
	check_eq(polyline.size(), 9, "an arc polyline has segments + 1 points")
	check_true(polyline[0].is_equal_approx(wall.start_pt), "the polyline starts at the wall start")
	check_true(polyline[polyline.size() - 1].is_equal_approx(wall.end_pt), "and ends at the wall end")
	var straight_points := WallSegment.new().polyline()
	check_eq(straight_points.size(), 2, "a straight polyline is two points")

	var pieces := wall.tessellate(8)
	check_eq(pieces.size(), 8, "tessellation returns the requested piece count")
	var total := 0.0
	for piece in pieces:
		total += piece.length()
		check_false(piece.is_arc(), "each tessellated piece is straight")
		check_lt(piece.chord_length(), wall.length(), "each piece is shorter than the whole arc")
	# The chord chain cuts the corner slightly: within 1 % of the analytic length.
	check_almost(total, wall.length(), wall.length() * 0.01, "piece lengths sum to the arc length")
	var as_one := WallSegment.new()
	as_one.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	check_eq(as_one.tessellate(8).size(), 1, "a straight wall is its own one piece")


func test_openings_are_placed_and_sanitised() -> void:
	# Straight wall: run 4 m, so a 1 m door at t = 0.1 spans 0..1.
	var straight := WallSegment.new()
	straight.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	var door := {"kind": "door", "t": 0.1, "width": 1.0, "height": 2.0, "sill": 0.0}
	check_true(straight.opening_span(door).is_equal_approx(Vector2(0.0, 1.0)), "door span at t = 0.1")
	var window1 := {"kind": "window", "t": 0.9, "width": 1.0, "height": 1.0, "sill": 1.0}
	check_true(straight.opening_span(window1).is_equal_approx(Vector2(3.0, 4.0)), "window span at t = 0.9")
	# A width wider than the run clamps to the run; the span stays inside it.
	var huge := {"kind": "window", "t": 0.5, "width": 12.0, "height": 1.0, "sill": 0.5}
	var huge_span := straight.opening_span(huge)
	check_almost(huge_span.x, 0.0, 0.0001, "an over-wide opening starts at 0")
	check_almost(huge_span.y, 4.0, 0.0001, "and ends at the run length")
	straight.openings = [huge]
	check_false(straight.validate(), "a 12 m opening is wider than its 4 m wall: refused")

	straight.openings = [door, window1]
	check_true(straight.validate(), "two non-overlapping openings validate")
	check_eq(straight.opening_count(), 2, "opening_count counts them all")
	check_eq(straight.opening_count("door"), 1, "and filters by kind")

	# Overlap: two 2 m windows at the same t; the later one is dropped.
	var overlapping := WallSegment.new()
	overlapping.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	overlapping.openings = [
		{"kind": "window", "t": 0.5, "width": 2.0, "height": 1.0, "sill": 1.0},
		{"kind": "window", "t": 0.5, "width": 2.0, "height": 1.0, "sill": 1.0},
	]
	check_eq(overlapping.sanitize_openings(), 1, "the overlapping opening is dropped")
	check_eq(overlapping.openings.size(), 1, "one opening survives")
	check_true(overlapping.validate(), "the repaired wall validates")

	# Repair: an unknown kind becomes a window, a door loses its sill, values clamp.
	# The typed array cannot hold a non-dictionary, so every entry here is repair-able.
	var busy := WallSegment.new()
	busy.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	busy.openings = [
		{"kind": "porthole", "t": 4.0, "width": 0.01, "height": 99.0, "sill": -3.0},
		{"kind": "door", "t": -1.0, "width": 1.0, "height": 2.0, "sill": 1.0},
	]
	check_eq(busy.sanitize_openings(), 0, "legal entries are repaired, not dropped")
	check_eq(busy.openings.size(), 2, "both openings survive")
	# sanitize sorts by t: the clamped door (t = 0) comes first, the window (t = 1) second.
	var repaired_door: Dictionary = busy.openings[0]
	check_eq(str(repaired_door.get("kind", "")), "door", "the door stays a door")
	check_almost(float(repaired_door.get("t", -1.0)), 0.0, 0.0001, "t clamps into 0..1")
	check_almost(float(repaired_door.get("sill", -1.0)), 0.0, 0.0001, "a door's sill is forced to 0")
	var repaired: Dictionary = busy.openings[1]
	check_eq(str(repaired.get("kind", "")), "window", "an unknown kind becomes a window")
	check_almost(float(repaired.get("t", -1.0)), 1.0, 0.0001, "t clamps at the far end")
	check_almost(float(repaired.get("width", 0.0)), WallSegment.MIN_OPENING_WIDTH, 0.0001, "width clamps up")
	check_almost(float(repaired.get("sill", -1.0)), 0.0, 0.0001, "a negative sill clamps to 0")


func test_wall_validate_rejects_off_grid_and_degenerate_walls() -> void:
	var good := WallSegment.new()
	good.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	check_true(good.validate(), "a 4 m straight wall on the grid is valid")
	check_true(good.is_on_structural_grid(), "both ends sit on the 0.25 m lattice")

	var off_grid := WallSegment.new()
	off_grid.set_endpoints(Vector2(0.1, 0.0), Vector2(4.1, 0.0))
	check_false(off_grid.is_on_structural_grid(), "0.1 is not a grid point")
	check_false(off_grid.validate(), "an off-grid wall is refused")

	var short := WallSegment.new()
	short.set_endpoints(Vector2.ZERO, Vector2(0.2, 0.0))
	check_false(short.validate(), "a wall shorter than MIN_LENGTH is refused")

	var thick := WallSegment.new()
	thick.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	thick.thickness = 2.0
	check_false(thick.validate(), "a wall thicker than MAX_THICKNESS is refused")

	var tall := WallSegment.new()
	tall.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	tall.height = 20.0
	check_false(tall.validate(), "a wall taller than MAX_HEIGHT is refused")

	var arc := _arc_wall()
	check_true(arc.validate(), "an arc between grid points is valid")
	check_true(arc.wall_area() > 0.0, "an arc has wall area")
	check_almost(arc.wall_area(), arc.length() * arc.height, 0.0001, "wall area is length x height")


func test_wall_bulge_is_clamped_and_changes_emit() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(4.0, 0.0))
	# An Array is captured by reference (a captured int would be a copy).
	var emissions: Array = []
	var count := func() -> void:
		emissions.append(1)
	wall.geometry_changed.connect(count)
	wall.set_arc_bulge(0.9)
	check_almost(wall.arc_bulge, WallSegment.MAX_ARC_BULGE, 0.0001, "the bulge clamps at MAX_ARC_BULGE")
	check_eq(wall.kind, WallSegment.Kind.ARC, "kind follows the bulge")
	check_eq(emissions.size(), 1, "one edit, one signal")
	wall.set_arc_bulge(WallSegment.MAX_ARC_BULGE)
	check_eq(emissions.size(), 1, "a no-op set emits nothing")
	wall.set_arc_bulge(0.0)
	check_eq(wall.kind, WallSegment.Kind.STRAIGHT, "removing the bulge restores STRAIGHT")
	check_eq(emissions.size(), 2, "and emits once")


func test_wall_direction_normal_and_duplicate_are_independent() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2(1.0, 1.0), Vector2(4.0, 5.0))
	check_almost(wall.direction().length(), 1.0, 0.0001, "direction is a unit vector")
	check_almost(wall.direction().dot(wall.left_normal()), 0.0, 0.0001, "the left normal is perpendicular")
	check_almost(wall.left_normal().length(), 1.0, 0.0001, "and unit length")
	# direction (0.6, 0.8) -> left normal (-0.8, 0.6)
	check_almost(wall.left_normal().x, -0.8, 0.0001, "left normal x")
	check_almost(wall.left_normal().y, 0.6, 0.0001, "left normal y")

	wall.openings = [{"kind": "window", "t": 0.5, "width": 1.0, "height": 1.0, "sill": 1.0}]
	var copy := wall.duplicate_wall()
	check_eq(copy.chord_length(), wall.chord_length(), "the copy has the same chord")
	check_eq(copy.opening_count(), 1, "and the same openings")
	copy.openings[0]["t"] = 0.1
	check_almost(float(wall.openings[0]["t"]), 0.5, 0.0001, "the copy's openings are independent")


func test_diagonal_kind_follows_the_endpoints() -> void:
	var wall := WallSegment.new()
	wall.set_endpoints(Vector2.ZERO, Vector2(4.0, 4.0))
	check_eq(wall.kind, WallSegment.Kind.DIAGONAL, "a non-axis wall is DIAGONAL")
	wall.snap_endpoints(0.25)
	check_eq(wall.kind, WallSegment.Kind.DIAGONAL, "snapping keeps the diagonal")
	check_true(wall.is_on_structural_grid(), "and puts it on the grid")
	wall.set_endpoints(Vector2(0.0, 0.0), Vector2(0.0, 4.0))
	check_eq(wall.kind, WallSegment.Kind.STRAIGHT, "an axis wall is STRAIGHT")


func test_blueprint_measurements() -> void:
	var blueprint := _box_blueprint()
	check_eq(blueprint.storeys(), 2, "two floors")
	check_almost(blueprint.total_height(), 6.0, 0.0001, "total height sums the ceilings")
	check_almost(blueprint.floor_base_y(0), 0.0, 0.0001, "floor 0 starts at ground")
	check_almost(blueprint.floor_base_y(1), 3.2, 0.0001, "floor 1 starts one ceiling up")
	check_almost(blueprint.floor_base_y(9), 6.0, 0.0001, "an out-of-range index clamps to the top")
	check_almost(blueprint.footprint_area(), 300.0, 0.01, "20 x 15 m footprint")
	check_true(blueprint.footprint_centroid().is_equal_approx(Vector2(10.0, 7.5)), "footprint centroid")
	check_true(blueprint.is_footprint_convex(), "a rectangle is convex")
	check_eq(blueprint.effective_roof_type(), BuildingBlueprint.RoofType.FLAT, "a flat roof stays flat")
	check_eq(blueprint.roof_type_label(), "Flat", "the display label")
	# Perimeter 70 m x 3.2 m of wall on the lower floor; the upper floor has no walls.
	check_almost(blueprint.wall_area_total(), 70.0 * 3.2, 0.01, "wall area is the lower perimeter x height")
	check_eq(blueprint.opening_count(), 0, "no openings")
	check_true(blueprint.validate(), "the blueprint validates")
	check_eq(blueprint.get_floor_slab(1).size(), 4, "an empty upper floor inherits floor 0's slab")
	check_eq(blueprint.get_floor_slab(9).size(), 0, "an out-of-range floor has no slab")
	check_eq(blueprint.compute_footprint_polygon().size(), 4, "the footprint polygon is the slab")


func test_blueprint_roof_fallback_and_signature() -> void:
	var blueprint := _box_blueprint()
	blueprint.roof_type = BuildingBlueprint.RoofType.GABLE
	check_eq(blueprint.effective_roof_type(), BuildingBlueprint.RoofType.GABLE, "a convex footprint keeps the gable")
	check_eq(blueprint.effective_roof_type_name(), &"GABLE", "the enum name")
	# An L-shaped footprint is concave, so a gable falls back to flat (docs/04 C16).
	var concave := BuildingBlueprint.new()
	concave.id = &"p61_concave"
	concave.name = "P61 Concave"
	concave.roof_type = BuildingBlueprint.RoofType.GABLE
	concave.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.add_wall(Vector2(0.0, 0.0), Vector2(20.0, 0.0))
	floor.add_wall(Vector2(20.0, 0.0), Vector2(20.0, 10.0))
	floor.add_wall(Vector2(20.0, 10.0), Vector2(10.0, 10.0))
	floor.add_wall(Vector2(10.0, 10.0), Vector2(10.0, 20.0))
	floor.add_wall(Vector2(10.0, 20.0), Vector2(0.0, 20.0))
	floor.add_wall(Vector2(0.0, 20.0), Vector2(0.0, 0.0))
	floor.rebuild_slab()
	concave.floors.append(floor)
	concave.rebuild_slabs()
	check_eq(concave.compute_footprint_polygon().size(), 6, "the L outline is six points")
	check_false(concave.is_footprint_convex(), "an L footprint is concave")
	check_eq(concave.effective_roof_type(), BuildingBlueprint.RoofType.FLAT, "a gable falls back to flat")

	var flat := _box_blueprint()
	var before := flat.get_signature()
	check_eq(flat.get_signature(), before, "the signature is stable for the same shell")
	flat.name = "Renamed"
	check_ne(flat.get_signature(), before, "a renamed shell has a new signature")
	var copy := flat.duplicate_blueprint()
	check_eq(copy.get_signature(), flat.get_signature(), "a duplicate has the same signature")
	copy.floors[0].ceiling_height = 4.0
	check_ne(copy.get_signature(), flat.get_signature(), "editing the copy changes only its signature")
	check_almost(flat.floors[0].ceiling_height, 3.2, 0.0001, "the original floor is untouched")


func test_blueprint_ensure_id_is_idempotent() -> void:
	var original_ids := Ids.snapshot()
	var blueprint := BuildingBlueprint.new()
	var generated := blueprint.ensure_id()
	check_true(String(generated).begins_with("bp_"), "a missing id is generated with the bp prefix")
	check_eq(blueprint.ensure_id(), generated, "a second call keeps the same id")
	blueprint.id = &"explicit_id"
	check_eq(blueprint.ensure_id(), &"explicit_id", "an authored id is never replaced")
	Ids.restore(original_ids)


func test_road_profile_band_widths_and_cost() -> void:
	var street := RoadProfile.new()
	street.sanitise()
	street.recompute_cost()
	# 2 + 2.4 + 3.4 + 3.4 + 2.4 + 2 = 15.6 m
	check_almost(street.get_total_width(), 15.6, 0.0001, "street total width")
	check_eq(street.get_asphalt_span().size(), 2, "one asphalt span (lo, hi)")
	check_almost(street.get_asphalt_span()[0], -5.8, 0.0001, "asphalt starts after the left parking")
	check_almost(street.get_asphalt_span()[1], 5.8, 0.0001, "and ends before the right parking")
	# asphalt 11.6 x 220 + sidewalk 4.0 x 380 = 2552 + 1520 = 4072
	check_eq(street.cost_per_meter_cents, 4072, "street price per metre")
	check_eq(street.get_cost_cents(10.0), 40_720, "ten metres at the per-metre price")
	check_eq(street.get_cost_cents(-4.0), 0, "a negative length is free, never a refund")
	var bands := street.get_bands()
	check_eq(bands.size(), 6, "street emits six non-zero bands")
	var width_sum := 0.0
	for band in bands:
		width_sum += float(band["b"]) - float(band["a"])
		check_true(float(band["b"]) > float(band["a"]), "no band is degenerate")
	check_almost(width_sum, street.get_total_width(), 0.0001, "the bands cover the total width")

	var avenue := RoadProfile.new()
	avenue.lane_fwd = 2
	avenue.lane_back = 2
	avenue.lane_width = 3.5
	avenue.sidewalk_l = 3.0
	avenue.sidewalk_r = 3.0
	avenue.parking_l = RoadProfile.Parking.NONE
	avenue.parking_r = RoadProfile.Parking.NONE
	avenue.median_type = RoadProfile.Median.PAINTED
	avenue.median_width = 0.6
	avenue.sanitise()
	avenue.recompute_cost()
	# 3 + 7 + 0.6 + 7 + 3 = 20.6; asphalt 14.6 x 220 + sidewalk 6 x 380 = 5492
	check_almost(avenue.get_total_width(), 20.6, 0.0001, "avenue total width")
	check_eq(avenue.cost_per_meter_cents, 5492, "avenue price per metre")
	check_eq(avenue.get_divider_offsets().size(), 2, "two lanes each way means two dashed dividers")
	check_true(avenue.get_marking_bands().size() > 0, "a painted median is drawn as paint")

	var walkway := RoadProfile.new()
	walkway.kind = RoadProfile.Kind.WALKWAY
	walkway.sidewalk_l = 1.6
	walkway.sidewalk_r = 1.6
	walkway.sanitise()
	walkway.recompute_cost()
	check_almost(walkway.get_total_width(), 3.2, 0.0001, "a path is its two sidewalk fields")
	check_eq(walkway.get_asphalt_span().size(), 0, "a path has no asphalt")
	check_eq(walkway.get_bands().size(), 1, "a path is one band")
	check_eq(walkway.get_marking_bands().size(), 0, "and has no paint")
	# 3.2 x 380 = 1216
	check_eq(walkway.cost_per_meter_cents, 1216, "path price per metre")


func test_road_profile_sanitise_clamps_and_copy_is_independent() -> void:
	var wild := RoadProfile.new()
	wild.lane_fwd = 9
	wild.lane_back = -3
	wild.lane_width = 99.0
	wild.sidewalk_l = -1.0
	wild.sidewalk_r = 40.0
	wild.median_type = RoadProfile.Median.RAISED
	wild.median_width = 0.0
	wild.sanitise()
	check_eq(wild.lane_fwd, RoadProfile.LANE_COUNT_MAX, "lane count clamps down")
	check_eq(wild.lane_back, RoadProfile.LANE_COUNT_MIN, "a negative lane count clamps up")
	check_almost(wild.lane_width, RoadProfile.LANE_WIDTH_MAX, 0.0001, "lane width clamps")
	check_almost(wild.sidewalk_l, 0.0, 0.0001, "a negative sidewalk clamps to zero")
	check_almost(wild.sidewalk_r, RoadProfile.SIDEWALK_MAX, 0.0001, "a huge sidewalk clamps")
	check_almost(wild.get_median_width(), RoadProfile.median_floor(RoadProfile.Median.RAISED), 0.0001, "a raised median gets its floor width")
	wild.median_type = RoadProfile.Median.NONE
	wild.sanitise()
	check_almost(wild.median_width, 0.0, 0.0001, "no median means no width")

	var copy := wild.copy()
	copy.lane_width = 2.8
	check_ne(copy.lane_width, wild.lane_width, "the copy has its own width")
	copy.profile_id = &"copy"
	check_eq(wild.profile_id, &"street", "and its own id")
	check_ne(wild.signature(), copy.signature(), "two cross-sections sign differently")

	var parsed := RoadProfile.from_dict({"id": "junk", "lane_fwd": 99, "lane_back": "x", "kind": -5})
	check_true(parsed != null, "from_dict always returns a profile")
	if parsed != null:
		check_eq(parsed.lane_fwd, RoadProfile.LANE_COUNT_MAX, "garbage lane counts clamp")
		check_eq(parsed.lane_back, 1, "a non-numeric lane count falls back to 1")
		check_eq(parsed.kind, RoadProfile.Kind.STREET, "a negative kind clamps to STREET")
		check_true(parsed.cost_per_meter_cents >= 1, "and the price is re-derived")


func test_road_profile_library_order_and_lookup() -> void:
	var library := RoadProfileLibrary.new(false)
	# Seven since CP2.3 appended the alley; the per-profile loop below still covers every one.
	check_eq(library.get_profiles().size(), 7, "seven built-in profiles (CP2.3 adds the alley)")
	check_eq(library.get_labels().size(), 7, "one label each")
	check_eq(library.index_of_id(&"street"), 0, "street is first")
	check_eq(library.index_of_id(&"nope"), -1, "an unknown id is -1")
	check_eq(library.get_at(0).profile_id, &"street", "index 0 is the street")
	check_true(library.get_at(-1) == null, "a negative index is null")
	check_true(library.get_at(99) == null, "an index past the end is null")
	for index in library.get_profiles().size():
		var profile := library.get_at(index)
		check_true(profile.get_total_width() > 0.0, "profile %d has a width" % index)
		check_true(profile.get_cost_cents(1.0) >= 1, "profile %d costs something per metre" % index)


func test_road_segment_curve_cache_and_sampling() -> void:
	var segment := RoadSegment.new()
	segment.control_points = PackedVector3Array([
		Vector3(-20.0, 0.0, 0.0), Vector3(20.0, 0.0, 0.0),
	])
	check_almost(segment.get_length(), 40.0, 0.01, "a straight 40 m segment bakes to 40 m")
	check_true(segment.sample_point(20.0).is_equal_approx(Vector3.ZERO), "the midpoint samples at the centre")
	check_true(segment.sample_point(0.0).is_equal_approx(Vector3(-20.0, 0.0, 0.0)), "distance 0 is the start")
	check_true(segment.sample_point(40.0).is_equal_approx(Vector3(20.0, 0.0, 0.0)), "the baked length is the end")
	check_almost(segment.sample_tangent(20.0).dot(Vector3.RIGHT), 1.0, 0.001, "the tangent points along travel")
	check_true(segment.sample_transform(20.0).origin.is_equal_approx(Vector3.ZERO), "the transform origin samples the point")

	var polyline := segment.get_plan_polyline(2.0)
	check_eq(polyline.size(), 21, "40 m at 2 m: 21 samples")
	check_true(polyline[0].is_equal_approx(Vector2(-20.0, 0.0)), "the plan polyline starts at the start xz")
	check_true(polyline[20].is_equal_approx(Vector2(20.0, 0.0)), "and ends at the end xz")

	# Change the geometry, then drop the derived cache: the new length must win.
	segment.control_points[1] = Vector3(0.0, 0.0, 20.0)
	check_almost(segment.get_length(), 40.0, 0.01, "the stale cache still answers until invalidate()")
	segment.invalidate()
	check_almost(segment.get_length(), sqrt(800.0), 0.01, "invalidate rebuilds the curve")
	var new_polyline := segment.get_plan_polyline(2.0)
	check_almost(new_polyline[new_polyline.size() - 1].x, 0.0, 0.01, "and the plan cache follows the new end")

	var profile := RoadProfile.new()
	profile.sidewalk_l = 0.0
	profile.sidewalk_r = 0.0
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	segment.profile = profile
	check_eq(segment.get_total_width(), profile.get_total_width(), "the segment reports its profile width")
	var box := segment.get_aabb()
	check_true(box.size.x >= 20.0, "the AABB covers the control points")
	check_almost(box.size.z, 20.0 + profile.get_total_width(), 0.01, "and grows by the road half width on each side")


func test_mesh_surface_winds_against_the_requested_normal() -> void:
	var surface := MeshSurface.new()
	check_true(surface.is_empty(), "a new surface is empty")
	# Counter-clockwise as seen from +Z: the geometric normal is +Z, so the stored
	# winding must be the reverse (Godot draws clockwise as front).
	surface.add_quad(
		[Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)],
		Vector3.BACK,
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)],
		[Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
	)
	check_eq(surface.vertices.size(), 4, "four vertices")
	check_eq(surface.indices.size(), 6, "two triangles")
	check_false(surface.is_empty(), "a filled surface is not empty")
	var a: Vector3 = surface.vertices[surface.indices[0]]
	var b: Vector3 = surface.vertices[surface.indices[1]]
	var c: Vector3 = surface.vertices[surface.indices[2]]
	var facing := (b - a).cross(c - a)
	check_lt(facing.dot(Vector3.BACK), 0.0, "the stored front face points along the requested normal")
	var arrays := surface.to_arrays()
	check_eq(arrays.size(), Mesh.ARRAY_MAX, "to_arrays fills the Mesh array slots")
	var stored: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	check_eq(stored.size(), 4, "the vertex array carries the four points")

	var triangle := MeshSurface.new()
	triangle.add_triangle(
		Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 0, 0),
		Vector3.FORWARD, Vector2.ZERO, Vector2.UP, Vector2.RIGHT,
		Vector2.ZERO, Vector2.UP, Vector2.RIGHT
	)
	check_eq(triangle.indices.size(), 3, "one triangle, three indices")
	check_eq(triangle.normals.size(), 3, "one normal per vertex")
	# A short corner list is ignored instead of writing a broken quad.
	var before := surface.vertices.size()
	surface.add_quad([Vector3.ZERO, Vector3.ONE], Vector3.UP, [Vector2.ZERO], [Vector2.ZERO])
	check_eq(surface.vertices.size(), before, "an undersized quad adds nothing")


func test_mesh_surface_set_dedupes_and_commits_per_material() -> void:
	var set := MeshSurfaceSet.new()
	set.add_quad(
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(0, 1, 0),
		Vector3.BACK, &"brick"
	)
	var mesh := set.commit()
	check_eq(mesh.get_surface_count(), 1, "one material, one surface")
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	check_eq(vertices.size(), 4, "four corners dedupe to four vertices")
	check_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 6, "two triangles")

	# The same quad with the corners swapped must still produce one shared 4-vertex set.
	set.add_quad(
		Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0),
		Vector3.BACK, &"brick"
	)
	mesh = set.commit()
	arrays = mesh.surface_get_arrays(0)
	vertices = arrays[Mesh.ARRAY_VERTEX]
	check_eq(vertices.size(), 4, "a reversed duplicate reuses the same vertices")
	check_eq((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 12, "and adds two more triangles")

	set.add_triangle(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.UP, &"glass")
	var two := set.commit()
	check_eq(two.get_surface_count(), 2, "a second material gets its own surface")
	var degenerate := MeshSurfaceSet.new()
	degenerate.add_triangle(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.UP, &"brick")
	check_eq(degenerate.commit().get_surface_count(), 0, "a zero-area triangle is dropped")
	degenerate.add_quad(Vector3.ZERO, Vector3.ONE, Vector3.ONE, Vector3.ZERO, Vector3.ZERO, &"brick")
	check_eq(degenerate.commit().get_surface_count(), 0, "a zero normal is dropped")
