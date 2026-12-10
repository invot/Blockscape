extends "res://tests/TestCase.gd"
## BC3.3 — Exterior Details: porches, balconies, rails, columns, stairs, ramps,
## awnings and skybridges.
##
## The suite drives the public seam (ExteriorDetails) with the story rows the
## assembly already publishes. It covers the acceptance points: moving an anchor
## moves a porch and its posts, a split elevation yields readable stair and ramp
## options, rails reflow after a resize, usable and invalid balcony/bridge spans
## differ, costs are exact integer cents from the quantities, and anchoring is
## deterministic.

const FLOOR := 2.8

var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- catalog -----------------------------------------------------------------


func test_catalog_covers_every_exterior_detail_family() -> void:
	var docs := ExteriorDetails.descriptors()
	check_eq(docs.size(), 10, "ten exterior detail descriptors")
	var rows := ExteriorDetails.catalog_entries()
	check_eq(rows.size(), 10, "ten catalog rows")
	var seen: Dictionary = {}
	for descriptor in docs:
		check_true(descriptor.is_valid(), "%s descriptor is valid" % String(descriptor.id))
		seen[descriptor.id] = true
	for expected in [&"porch", &"deck", &"balcony", &"loggia", &"rail", &"column", &"stair", &"ramp", &"awning", &"bridge"]:
		check_true(seen.has(expected), "the catalog lists %s" % String(expected))
	check_eq(seen.size(), 10, "every descriptor id is unique")

	var normalized := CreatorCatalog.entries_for({&"details": rows}, &"details")
	check_eq(normalized.size(), 10, "the rows normalize through the Studio catalog")
	for row in rows:
		check_eq(StringName(str(row["tab"])), &"details", "%s is in the details tab" % str(row["id"]))
		var anchors: Array = row["anchors"]
		check_true(anchors.size() > 0, "%s names an anchor" % str(row["id"]))
		var controls: Array = row["controls"]
		for control_value in controls:
			var control: Dictionary = control_value
			var kind := str(control["kind"])
			if kind == "slider" or kind == "stepper":
				check_true(not str(control["unit"]).is_empty(), "%s.%s names its unit" % [str(row["id"]), str(control["id"])])
				check_true(
					float(control["default"]) >= float(control["min"]) - 0.0001
					and float(control["default"]) <= float(control["max"]) + 0.0001,
					"%s.%s default is inside its range" % [str(row["id"]), str(control["id"])]
				)
				check_lt(0.0, float(control["step"]), "%s.%s has a positive step" % [str(row["id"]), str(control["id"])])
			elif kind == "select":
				var options: PackedStringArray = control["options"]
				check_true(options.has(str(control["default"])), "%s.%s default is an option" % [str(row["id"]), str(control["id"])])
		var slots: Array = row["material_slots"]
		for slot_value in slots:
			var slot: Dictionary = slot_value
			check_true(
				BuildingMaterials.IDS.has(StringName(str(slot["material"]))),
				"%s slot %s names a palette material" % [str(row["id"]), str(slot["id"])]
			)
	check_true(ExteriorDetails.descriptor(&"porch") != null, "a descriptor resolves by id")
	check_true(ExteriorDetails.descriptor(&"nope") == null, "an unknown id resolves to null")
	check_eq(ExteriorDetails.make_placement(&"nope", &"story_1", &"slab", Vector2.ZERO), null, "an unknown type is refused")


# --- anchoring ---------------------------------------------------------------


func test_moving_a_porch_anchor_moves_the_platform_and_its_posts() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "a porch placement is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var first := ExteriorDetails.evaluate(porch, context)
	check_true(bool(first["ok"]), "the porch solves")
	check_false(bool(first["blocking"]), "a 3 x 1.8 m stoop is usable")
	check_eq(StringName(str(first["anchor"]["kind"])), &"slab", "the porch is on a slab edge")
	var footprint: PackedVector2Array = first["footprint"]
	check_eq(footprint.size(), 4, "four plan corners")
	_check_rect(_bounds(footprint), Rect2(2.5, 6.0, 3.0, 1.8), "the porch projects 1.8 m from the edge")
	var columns: Array = first["columns"]
	check_eq(columns.size(), 2, "two corner posts")
	check_true(_has_point(columns, Vector2(2.5, 7.8)), "a post stands at the outer left corner")
	check_true(_has_point(columns, Vector2(5.5, 7.8)), "a post stands at the outer right corner")

	porch.anchor_point = Vector2(7.0, 6.0)
	var moved := ExteriorDetails.evaluate(porch, context)
	_check_rect(_bounds(moved["footprint"] as PackedVector2Array), Rect2(5.5, 6.0, 3.0, 1.8), "the platform follows its anchor")
	check_true(_has_point(moved["columns"] as Array, Vector2(5.5, 7.8)), "the posts follow the platform")
	check_false(_has_point(moved["columns"] as Array, Vector2(2.5, 7.8)), "no post is left at the old corner")

	porch.anchor_point = Vector2(8.0, 3.0)
	var turned := ExteriorDetails.evaluate(porch, context)
	_check_rect(_bounds(turned["footprint"] as PackedVector2Array), Rect2(8.0, 1.5, 1.8, 3.0), "a side edge turns the platform")

	var again := ExteriorDetails.evaluate(porch, context)
	check_eq(again["footprint"], turned["footprint"], "the same anchor gives the same plan")
	check_eq(int(again["cost_cents"]), int(turned["cost_cents"]), "the same anchor gives the same price")
	check_eq(_keys(again["quantities"] as Dictionary), _keys(turned["quantities"] as Dictionary), "the same quantities")


func test_a_missing_host_falls_back_and_says_so() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_missing", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the placement is made")
	if porch == null:
		return
	var result := ExteriorDetails.evaluate(porch, context)
	check_eq(StringName(str(result["anchor"]["status"])), &"fallback", "the missing story falls back")
	check_true(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_ATTACHMENT_FALLBACK), "the fallback is reported")
	check_true(bool(result["usable"]), "a fallback is advisory, not blocking")

	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_1", &"wall", Vector2(4.0, 6.0))
	check_true(balcony != null, "a balcony placement is made")
	if balcony == null:
		return
	balcony.story_id = &"story_1"
	var wall_result := ExteriorDetails.evaluate(_with_wall_source(balcony, &"wall_missing"), context)
	check_eq(StringName(str(wall_result["anchor"]["fallback"])), &"slab_edge", "a missing wall falls back to the slab edge")
	check_true(_has_issue(wall_result["issues"] as Array, DetailsSolver.ISSUE_ATTACHMENT_FALLBACK), "the wall fallback is reported")

	var empty := ExteriorDetails.evaluate(porch, _context([]))
	check_eq(StringName(str(empty["anchor"]["kind"])), &"terrain", "with no story the detail stands on the terrain")
	check_true(bool(empty["usable"]), "a terrain fallback is still usable")

	var bridge := ExteriorDetails.make_placement(&"bridge", &"story_1", &"wall", Vector2(8.0, 3.0))
	check_true(bridge != null, "a bridge placement is made")
	if bridge == null:
		return
	var no_span := ExteriorDetails.evaluate(bridge, context)
	check_true(bool(no_span["blocking"]), "a bridge without a far anchor is blocking")
	check_true(_has_issue(no_span["issues"] as Array, DetailsSolver.ISSUE_MISSING_ANCHOR), "the missing anchor is named")


# --- stairs and ramps --------------------------------------------------------


func test_a_split_elevation_yields_readable_stair_and_ramp_options() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)), _story(&"story_2", FLOOR, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_2", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the upper porch is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.0
	var result := ExteriorDetails.evaluate(porch, context)
	check_almost(float(result["walk_y"]), FLOOR, 0.001, "the porch floor is at the upper story")
	var options: Array = result["connections"]
	check_eq(options.size(), 2, "a stair and a ramp are offered")
	var stair: Dictionary = options[0]
	var ramp: Dictionary = options[1]
	check_eq(StringName(str(stair["kind"])), &"stair", "the first option is a stair")
	check_eq(int(stair["steps"]), 16, "2.8 m at 0.18 m risers is 16 steps")
	check_eq(int(ramp["steps"]), 0, "the ramp is not a stair")
	check_lt(float(stair["riser_m"]), 0.1801, "no riser is over 0.18 m")
	check_almost(float(stair["run_m"]), 4.48, 0.001, "16 treads of 0.28 m")
	check_true(bool(stair["valid"]), "the stair fits an unknown run")
	check_true(bool(stair["recommended"]), "the stair is recommended for a tall rise")
	check_false(bool(ramp["recommended"]), "the 1:12 ramp is the alternative here")
	check_almost(float(ramp["run_m"]), 33.6, 0.01, "a 2.8 m rise needs 33.6 m of ramp")
	check_true(str(stair["label"]).contains("16 steps"), "the stair label says the step count")
	check_true(str(ramp["label"]).contains("Ramp"), "the ramp label names the ramp")
	check_eq(StringName(str(result["chosen_connection"]["kind"])), &"stair", "the stair is built")
	check_eq(int(result["quantities"]["step_count"]), 16, "sixteen steps are counted")
	check_eq((result["walk_surfaces"] as Array).size(), 2, "the deck and the stair publish walk surfaces")
	check_true(_has_walk_surface(result["walk_surfaces"] as Array, &"stair"), "the stair walk surface is named")

	var tight := context.duplicate(true)
	tight["available_run"] = 3.0
	var refused := ExteriorDetails.evaluate(porch, tight)
	check_true(bool(refused["blocking"]), "a 3 m run cannot hold the stair or the ramp")
	check_false(bool(refused["usable"]), "the impossible connection is not usable")
	check_true(_has_issue(refused["issues"] as Array, DetailsSolver.ISSUE_IMPOSSIBLE_SPAN), "the impossible span is named")
	check_true((refused["chosen_connection"] as Dictionary).is_empty(), "nothing impossible is built")

	var stoop := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(stoop != null, "a ground stoop is made")
	if stoop == null:
		return
	stoop.width = 3.0
	stoop.depth = 1.8
	stoop.elevation_offset = 0.4
	var wide := context.duplicate(true)
	wide["available_run"] = 8.0
	var low := ExteriorDetails.evaluate(stoop, wide)
	check_eq(StringName(str(low["chosen_connection"]["kind"])), &"ramp", "a low stoop prefers the accessible ramp")
	check_false(bool(low["blocking"]), "the ramp fits 8 m")


func test_a_direct_stair_builds_steps_and_a_sloped_walk_surface() -> void:
	var context := _context([_story(&"story_1", 1.4, Rect2(0.0, 0.0, 8.0, 6.0))])
	var stair := ExteriorDetails.make_placement(&"stair", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(stair != null, "a stair placement is made")
	if stair == null:
		return
	stair.width = 1.2
	var result := ExteriorDetails.evaluate(stair, context)
	check_true(bool(result["ok"]), "the stair solves")
	check_false(bool(result["blocking"]), "1.4 m is one valid flight")
	check_eq(int(result["quantities"]["step_count"]), 8, "1.4 m at 0.18 m risers is 8 steps")
	var parts: Array = result["parts"]
	var boxes := 0
	for part_value in parts:
		var part: Dictionary = part_value
		if StringName(str(part["kind"])) == &"box":
			boxes += 1
	check_eq(boxes, 9, "eight steps plus the bottom landing pad")
	var surfaces: Array = result["walk_surfaces"]
	check_eq(surfaces.size(), 1, "one stair walk surface")
	var surface: Dictionary = surfaces[0]
	check_eq(StringName(str(surface["kind"])), &"stair", "the walk surface is a stair")
	check_almost(float(surface["elevation"]), 1.4, 0.001, "the stair starts at the slab")
	check_almost(float(surface["bottom_y"]), 0.0, 0.001, "the stair reaches the ground")
	check_almost(float(surface["run_m"]), 2.24, 0.001, "8 treads of 0.28 m")


# --- rails -------------------------------------------------------------------


func test_rail_lengths_reflow_after_a_resize() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the porch is made")
	if porch == null:
		return
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	porch.width = 4.0
	var small := ExteriorDetails.evaluate(porch, context)
	check_almost(float(small["quantities"]["rail_length_m"]), 7.6, 0.001, "4 m front plus two 1.8 m sides")
	check_eq(int(small["quantities"]["rail_post_count"]), 10, "4 + 3 + 3 posts")
	check_eq((small["rails"] as Array).size(), 3, "front and two sides")

	porch.width = 6.0
	var large := ExteriorDetails.evaluate(porch, context)
	check_almost(float(large["quantities"]["rail_length_m"]), 9.6, 0.001, "the front rail grew by 2 m")
	check_eq(int(large["quantities"]["rail_post_count"]), 11, "the longer run takes one more post")
	check_true(
		float(large["quantities"]["rail_length_m"]) > float(small["quantities"]["rail_length_m"]),
		"the rail reflow follows the resize"
	)

	porch.width = 6.0
	porch.params["connection"] = "auto"
	var with_stair := ExteriorDetails.evaluate(porch, _with_run(context, 6.0))
	check_eq((with_stair["rails"] as Array).size(), 4, "the front rail splits around the stair")
	check_almost(float(with_stair["quantities"]["rail_length_m"]), 8.4, 0.001, "two 2.4 m halves plus two sides")
	check_eq((with_stair["chosen_connection"] as Dictionary).size() > 0, true, "the stair is built")


func test_a_standalone_rail_shortens_to_fit_its_edge() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 4.0, 6.0))])
	var rail := ExteriorDetails.make_placement(&"rail", &"story_1", &"slab", Vector2(2.0, 6.0))
	check_true(rail != null, "a rail placement is made")
	if rail == null:
		return
	rail.width = 9.0
	var result := ExteriorDetails.evaluate(rail, context)
	check_almost(float(result["quantities"]["rail_length_m"]), 4.0, 0.001, "the rail fits the 4 m edge")
	check_true(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_OUT_OF_RANGE), "the shortening is reported")
	check_true(bool(result["usable"]), "a shortened rail is still usable")


# --- balconies and bridges ---------------------------------------------------


func test_balcony_projections_are_usable_or_invalid() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)), _story(&"story_2", FLOOR, Rect2(0.0, 0.0, 8.0, 6.0))])
	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_2", &"wall", Vector2(4.0, 6.0))
	check_true(balcony != null, "a balcony placement is made")
	if balcony == null:
		return
	balcony.width = 2.4
	balcony.depth = 1.2
	var shallow := ExteriorDetails.evaluate(balcony, context)
	check_true(bool(shallow["usable"]), "a 1.2 m projection cantilevers")
	check_eq((shallow["columns"] as Array).size(), 0, "no posts are needed")
	check_eq(StringName(str(shallow["anchor"]["kind"])), &"wall", "the balcony reads as a wall attachment")

	balcony.depth = 2.4
	var deep := ExteriorDetails.evaluate(balcony, context)
	check_true(bool(deep["usable"]), "a 2.4 m projection is allowed")
	check_eq((deep["columns"] as Array).size(), 2, "posts are added past 2 m")
	check_true(_has_issue(deep["issues"] as Array, DetailsSolver.ISSUE_SUPPORT_REQUIRED), "the support fallback is reported")

	balcony.depth = 3.0
	var invalid := ExteriorDetails.evaluate(balcony, context)
	check_false(bool(invalid["usable"]), "a 3 m projection is not usable")
	check_true(_has_issue(invalid["issues"] as Array, DetailsSolver.ISSUE_IMPOSSIBLE_SPAN), "the invalid span is named")

	var ground := ExteriorDetails.make_placement(&"balcony", &"story_1", &"wall", Vector2(4.0, 6.0))
	check_true(ground != null, "a ground-level balcony placement is made")
	if ground == null:
		return
	ground.width = 2.4
	ground.depth = 1.2
	var low := ExteriorDetails.evaluate(ground, context)
	check_false(bool(low["usable"]), "a balcony on the ground story is refused")
	check_true(_has_issue(low["issues"] as Array, DetailsSolver.ISSUE_NOT_ELEVATED), "the reason is that it is not elevated")


func test_skybridge_spans_are_usable_or_invalid() -> void:
	var stories := [
		_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)),
		_story(&"story_2", FLOOR, Rect2(12.0, 0.0, 8.0, 6.0)),
	]
	var context := _context(stories)
	var bridge := _bridge(&"story_2", Vector2(12.0, 3.0))
	check_true(bridge != null, "a bridge placement is made")
	if bridge == null:
		return
	var result := ExteriorDetails.evaluate(bridge, context)
	check_true(bool(result["usable"]), "a 4 m bridge is usable")
	check_almost(float(result["quantities"]["span_m"]), 4.0, 0.001, "the span is the gap between the anchors")
	check_almost(float(result["walk_y"]), FLOOR, 0.001, "the deck is at the higher end")
	var surfaces: Array = result["walk_surfaces"]
	check_eq(surfaces.size(), 1, "one bridge walk surface")
	var surface: Dictionary = surfaces[0]
	check_eq(StringName(str(surface["kind"])), &"bridge", "the walk surface is a bridge")
	var entry_a: Vector3 = surface["entry_a"]
	var entry_b: Vector3 = surface["entry_b"]
	check_almost(entry_a.x, 8.05, 0.01, "the near entry is at the first anchor")
	check_almost(entry_b.x, 11.95, 0.01, "the far entry is at the second anchor")
	check_almost(entry_a.y, FLOOR, 0.001, "the near entry is on the deck")
	check_true(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_LEVEL_MISMATCH), "the level difference is reported")
	check_eq((surface["connection_options"] as Array).size(), 2, "the lower end gets stair and ramp options")

	var long_stories := stories.duplicate(true)
	long_stories.append(_story(&"story_3", 0.0, Rect2(33.0, 0.0, 8.0, 6.0)))
	var long_bridge := _bridge(&"story_3", Vector2(33.0, 3.0))
	check_true(long_bridge != null, "a long bridge placement is made")
	if long_bridge == null:
		return
	var too_long := ExteriorDetails.evaluate(long_bridge, _context(long_stories))
	check_false(bool(too_long["usable"]), "a 25 m bridge is not usable")
	check_true(_has_issue(too_long["issues"] as Array, DetailsSolver.ISSUE_IMPOSSIBLE_SPAN), "the impossible span is named")

	var short_stories := stories.duplicate(true)
	short_stories.append(_story(&"story_short", 0.0, Rect2(8.6, 0.0, 4.0, 6.0)))
	var short_bridge := _bridge(&"story_short", Vector2(8.6, 3.0))
	check_true(short_bridge != null, "a short bridge placement is made")
	if short_bridge == null:
		return
	var too_short := ExteriorDetails.evaluate(short_bridge, _context(short_stories))
	check_false(bool(too_short["usable"]), "a 0.6 m bridge is not usable")
	check_true(_has_issue(too_short["issues"] as Array, DetailsSolver.ISSUE_SPAN_TOO_SHORT), "the short span is named")

	var low := ExteriorDetails.evaluate(bridge, _context(stories, 1.6))
	check_false(bool(low["usable"]), "a bridge 1.04 m over the ground is not usable")
	check_true(_has_issue(low["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), "the bad clearance is named")

	var caution := ExteriorDetails.evaluate(bridge, _context(stories, 0.3))
	check_true(bool(caution["usable"]), "a 2.34 m clearance stays usable")
	check_true(_has_issue(caution["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), "the clearance is advisory below the target")
	check_eq(_severity_of(caution["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), DetailsSolver.SEVERITY_ADVISORY, "it is an advisory, not a block")


# --- cost, quantities, persistence -------------------------------------------


func test_cost_quantities_are_exact_integer_cents() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the porch is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var result := ExteriorDetails.evaluate(porch, context)
	var quantities: Dictionary = result["quantities"]
	check_almost(float(quantities["deck_area_m2"]), 5.4, 0.0001, "3 x 1.8 m deck")
	check_almost(float(quantities["skirt_area_m2"]), 2.304, 0.0001, "9.6 m perimeter x 0.24 m exposed")
	check_almost(float(quantities["rail_length_m"]), 6.6, 0.0001, "3 m front plus 1.8 m sides")
	check_eq(int(quantities["rail_post_count"]), 9, "nine posts")
	check_eq(int(quantities["column_count"]), 2, "two posts")
	var expected_deck := int(roundf(5.4 * float(DetailsSolver.DECK_CENTS_PER_M2)))
	var expected_skirt := int(roundf(2.304 * float(DetailsSolver.SKIRT_CENTS_PER_M2)))
	var expected_rails := int(roundf(6.6 * float(DetailsSolver.RAIL_CENTS_PER_M)))
	var expected_posts := 9 * DetailsSolver.POST_CENTS
	var expected_columns := int(roundf(5.4 * float(DetailsSolver.COLUMN_CENTS_PER_M)))
	var expected_total := expected_deck + expected_skirt + expected_rails + expected_posts + expected_columns
	check_eq(int(result["cost_cents"]), expected_total, "the total is the hand-computed sum")
	check_eq(expected_total, 348_936, "the fixture costs $3,489.36")
	var items: Array = result["cost_items"]
	check_eq(items.size(), 5, "five cost lines")
	var summed := 0
	for item_value in items:
		var item: Dictionary = item_value
		check_eq(typeof(item["cents"]), TYPE_INT, "every line is integer cents")
		check_true(int(item["cents"]) > 0, "every line is positive")
		summed += int(item["cents"])
	check_eq(summed, int(result["cost_cents"]), "the lines sum to the total")

	var assembled := ExteriorDetails.assemble_bucket([porch], context)
	check_eq(int(assembled["cost_cents"]), expected_total, "the bucket total matches")
	check_eq(int(assembled["placement_count"]), 1, "one detail is assembled")
	check_almost(float(assembled["quantities"]["deck_area_m2"]), 5.4, 0.0001, "the bucket totals the quantities")


func test_placements_and_buckets_round_trip_as_primitives() -> void:
	var placement := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0), &"block_a")
	check_true(placement != null, "a placement is made")
	if placement == null:
		return
	placement.width = 3.25
	placement.depth = 1.75
	placement.elevation_offset = 0.4
	placement.params["rail_height"] = 1.1
	placement.slots["deck"] = &"concrete"
	var encoded := placement.to_dict()
	check_true(_only_primitives(encoded), "the record is primitive-only")
	check_eq(typeof(encoded["size"]["width"]), TYPE_FLOAT, "the width is a number")
	var decoded := DetailPlacement.from_dict(encoded)
	check_true(decoded != null, "the record decodes")
	if decoded == null:
		return
	check_eq(decoded.id, placement.id, "the id survives")
	check_eq(decoded.descriptor_id, placement.descriptor_id, "the descriptor survives")
	check_eq(decoded.anchor_point, placement.anchor_point, "the anchor point survives")
	check_almost(decoded.width, 3.25, 0.0001, "the width survives")
	check_eq(str(decoded.params["rail_height"]), "1.1", "the params survive")
	check_eq(String(decoded.slots["deck"]), "concrete", "the slot override survives")
	check_eq(DetailPlacement.from_dict({"descriptor_id": ""}), null, "a record without a type is refused")

	var bucket := ExteriorDetails.encode_bucket([placement])
	check_eq(bucket.size(), 1, "one record is encoded")
	var decoded_bucket := ExteriorDetails.decode_bucket(bucket)
	check_eq(decoded_bucket.size(), 1, "the bucket decodes")
	check_eq(ExteriorDetails.decode_bucket([{"descriptor_id": ""}]).size(), 0, "a malformed row is skipped")
	check_eq(ExteriorDetails.encode_bucket([]).size(), 0, "an empty bucket encodes to empty")


func test_kits_configure_a_placement_without_moving_it() -> void:
	var kits := ExteriorDetails.kits()
	check_eq(kits.size(), 10, "ten representative kits")
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the porch is made")
	if porch == null:
		return
	var anchor_before := porch.anchor_point
	var story_before := porch.story_id
	check_true(ExteriorDetails.descriptor(&"porch").is_valid(), "the porch descriptor is valid")
	check_true(ExteriorDetails.apply_kit(porch, &"kit_stoop"), "the stoop kit applies")
	check_almost(porch.width, 2.4, 0.0001, "the kit sets the width")
	check_almost(porch.depth, 1.6, 0.0001, "the kit sets the depth")
	check_almost(porch.elevation_offset, 0.4, 0.0001, "the kit sets the height")
	check_eq(str(porch.params["connection"]), "auto", "the kit sets the access")
	check_eq(String(porch.slots["deck"]), "timber", "the kit sets a material slot")
	check_eq(porch.anchor_point, anchor_before, "the kit never moves the anchor")
	check_eq(porch.story_id, story_before, "the kit never changes the story")
	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_1", &"wall", Vector2(4.0, 6.0))
	check_true(balcony != null, "the balcony is made")
	if balcony == null:
		return
	check_false(ExteriorDetails.apply_kit(balcony, &"kit_stoop"), "a kit for another type is refused")
	check_false(ExteriorDetails.apply_kit(porch, &"kit_missing"), "an unknown kit is refused")


# --- geometry ----------------------------------------------------------------


func test_column_anchor_and_headroom() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var column := ExteriorDetails.make_placement(&"column", &"story_1", &"slab", Vector2(2.0, 6.0))
	check_true(column != null, "a column placement is made")
	if column == null:
		return
	column.width = 0.28
	var first := ExteriorDetails.evaluate(column, context)
	check_true(bool(first["usable"]), "a 2.7 m column is usable")
	check_eq((first["parts"] as Array).size(), 1, "one column part")
	var part: Dictionary = (first["parts"] as Array)[0]
	check_true(_has_point([{"point": part["point"]}], Vector2(2.0, 6.0)), "the column stands at its anchor")
	check_eq(str(part["profile"]), "round", "the round profile is the default")

	column.anchor_point = Vector2(5.0, 6.0)
	column.params["profile"] = "square"
	var moved := ExteriorDetails.evaluate(column, context)
	var moved_part: Dictionary = (moved["parts"] as Array)[0]
	check_true(_has_point([{"point": moved_part["point"]}], Vector2(5.0, 6.0)), "the column follows its anchor")
	check_eq(str(moved_part["profile"]), "square", "the profile follows the control")

	column.params["height"] = 1.8
	var low := ExteriorDetails.evaluate(column, context)
	check_true(bool(low["usable"]), "1.8 m is still placeable")
	check_true(_has_issue(low["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), "low headroom is reported")
	check_eq(_severity_of(low["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), DetailsSolver.SEVERITY_ADVISORY, "it is an advisory")
	column.params["height"] = 1.5
	var too_low := ExteriorDetails.evaluate(column, context)
	check_false(bool(too_low["usable"]), "1.5 m is refused")
	check_eq(_severity_of(too_low["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), DetailsSolver.SEVERITY_BLOCKING, "the refusal is blocking")


func test_awning_clearance_and_pitch() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var awning := ExteriorDetails.make_placement(&"awning", &"story_1", &"wall", Vector2(4.0, 6.0))
	check_true(awning != null, "an awning placement is made")
	if awning == null:
		return
	awning.width = 4.0
	awning.depth = 1.8
	var clean := ExteriorDetails.evaluate(awning, context)
	check_true(bool(clean["usable"]), "a 2.6 m mount is usable")
	check_false(_has_issue(clean["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), "2.25 m of headroom is fine")
	check_almost(float(clean["quantities"]["pitch_deg"]), rad_to_deg(atan2(0.35, 1.8)), 0.01, "the canopy pitch follows the drop")

	awning.params["mount_height"] = 2.2
	var caution := ExteriorDetails.evaluate(awning, context)
	check_true(bool(caution["usable"]), "2.2 m is placeable")
	check_eq(_severity_of(caution["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), DetailsSolver.SEVERITY_ADVISORY, "1.85 m is an advisory")

	awning.params["mount_height"] = 2.0
	var low := ExteriorDetails.evaluate(awning, context)
	check_false(bool(low["usable"]), "2.0 m is refused")
	check_eq(_severity_of(low["issues"] as Array, DetailsSolver.ISSUE_BAD_CLEARANCE), DetailsSolver.SEVERITY_BLOCKING, "1.65 m is blocking")


func test_meshes_are_finite_and_never_degenerate() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "the porch is made")
	if porch == null:
		return
	porch.width = 3.6
	porch.depth = 2.4
	porch.elevation_offset = 0.4
	porch.params["rail_infill"] = "glass"
	var resolved := ExteriorDetails.evaluate(porch, _with_run(context, 8.0))
	var mesh := ExteriorDetails.build_mesh(resolved)
	check_true(mesh.get_surface_count() >= 3, "the porch uses several material surfaces")
	var bad := 0
	var triangles := 0
	for surface_index in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for vertex in vertices:
			if not (is_finite(vertex.x) and is_finite(vertex.y) and is_finite(vertex.z)):
				bad += 1
		for index in range(0, indices.size() - 2, 3):
			var a := vertices[indices[index]]
			var b := vertices[indices[index + 1]]
			var c := vertices[indices[index + 2]]
			triangles += 1
			if (b - a).cross(c - a).length_squared() <= 0.0000000001:
				bad += 1
	check_true(triangles > 100, "the porch has real geometry")
	check_eq(bad, 0, "no non-finite vertex and no degenerate triangle")
	check_true(typeof(resolved["navigation_available"]) == TYPE_BOOL, "the navigation flag is published")


func test_every_descriptor_solves_with_its_defaults() -> void:
	var stories := [
		_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)),
		_story(&"story_2", FLOOR, Rect2(0.0, 0.0, 8.0, 6.0)),
		_story(&"story_far", FLOOR, Rect2(12.0, 0.0, 8.0, 6.0)),
	]
	var context := _context(stories)
	var order: Array[StringName] = []
	for descriptor in ExteriorDetails.descriptors():
		order.append(descriptor.id)
		var placement := ExteriorDetails.make_placement(descriptor.id, &"story_2", descriptor.default_anchor, Vector2(4.0, 6.0))
		check_true(placement != null, "%s makes a placement" % String(descriptor.id))
		if placement == null:
			continue
		if descriptor.id == &"bridge":
			placement.span = {"kind": "slab", "story_id": "story_far", "point": Vector2(12.0, 3.0), "source_id": "", "t": 0.5, "face": 1}
		var result := ExteriorDetails.evaluate(placement, context)
		check_true(bool(result["ok"]), "%s solves" % String(descriptor.id))
		check_true((result["parts"] as Array).size() > 0, "%s builds parts" % String(descriptor.id))
		check_eq(typeof(result["cost_cents"]), TYPE_INT, "%s prices in integer cents" % String(descriptor.id))
	check_eq(order, DetailsCatalog.DESCRIPTOR_IDS, "the catalog order is the published order")


func test_parapet_and_column_base_controls_are_wired() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)), _story(&"story_2", FLOOR, Rect2(0.0, 0.0, 8.0, 6.0))])
	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_2", &"wall", Vector2(4.0, 6.0))
	check_true(balcony != null, "the balcony is made")
	if balcony == null:
		return
	balcony.width = 3.0
	balcony.depth = 1.4
	balcony.params["parapet"] = true
	var result := ExteriorDetails.evaluate(balcony, context)
	var rails: Array = result["rails"]
	check_true(rails.size() > 0, "the parapet still has a guard")
	if rails.size() > 0:
		var rail: Dictionary = rails[0]
		check_eq(str(rail["infill"]), "panel", "the parapet is a solid panel")
		check_almost(float(rail["height"]), 1.0, 0.001, "the parapet is 1 m high")
	var column := ExteriorDetails.make_placement(&"column", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(column != null, "the column is made")
	if column == null:
		return
	column.params["base_height"] = 0.3
	var column_result := ExteriorDetails.evaluate(column, context)
	var parts: Array = column_result["parts"]
	check_eq(parts.size(), 1, "one column part")
	if parts.size() > 0:
		var part: Dictionary = parts[0]
		check_almost(float(part["base_height"]), 0.3, 0.001, "the base plinth follows the control")


# --- review regressions ------------------------------------------------------


## A detail mesh must face the viewer: deck tops up, undersides down, sides out.
## The review measured 0 of 16 top triangles facing up through MeshSurfaceSet.
func test_detail_mesh_faces_outward() -> void:
	var footprint := PackedVector2Array([
		Vector2(0, 0), Vector2(3, 0), Vector2(3, 1.8), Vector2(0, 1.8),
	])
	var mesh := ExteriorDetails.build_mesh({"parts": [{
		"kind": &"prism",
		"footprint": footprint,
		"base": 0.0,
		"top": 0.16,
		"material": &"timber",
	}]})
	check_eq(mesh.get_surface_count(), 1, "the prism commits one surface")
	if mesh.get_surface_count() != 1:
		return
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var centre := Vector2(1.5, 0.9)
	var top := 0
	var bottom := 0
	var side := 0
	for index in range(0, indices.size() - 2, 3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index + 1]]
		var c := vertices[indices[index + 2]]
		# Godot's front normal is the negated right-hand cross (Geom2D header, CR-009).
		var face := (c - a).cross(b - a)
		if absf(a.y - 0.16) < 0.001 and absf(b.y - 0.16) < 0.001 and absf(c.y - 0.16) < 0.001:
			top += 1
			check_true(face.y > 0.0, "a deck top triangle is seen from above")
		elif absf(a.y) < 0.001 and absf(b.y) < 0.001 and absf(c.y) < 0.001:
			bottom += 1
			check_true(face.y < 0.0, "a deck underside triangle is seen from below")
		elif absf(face.y) < 0.000001:
			side += 1
			var centroid := Vector2((a.x + b.x + c.x) / 3.0, (a.z + b.z + c.z) / 3.0)
			var outward := centroid - centre
			check_true(Vector2(face.x, face.z).dot(outward) > 0.0, "a deck side triangle faces away from the deck")
	check_true(top >= 2, "the deck top is triangulated")
	check_true(bottom >= 2, "the deck underside is triangulated")
	check_eq(side, 8, "four sides, two triangles each")

	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 6.0))
	check_true(porch != null, "a porch placement is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var resolved := ExteriorDetails.evaluate(porch, context)
	check_true(bool(resolved["ok"]), "the porch solves")
	var deck := ExteriorDetails.build_mesh(resolved)
	var deck_y := float(resolved["walk_y"])
	# Posts and columns stand on the deck, so their bottom caps share deck height
	# and correctly face down. The deck top is whatever faces up at that height;
	# with inverted winding there is none.
	var deck_tops := 0
	for surface in deck.get_surface_count():
		var surface_arrays := deck.surface_get_arrays(surface)
		var deck_vertices: PackedVector3Array = surface_arrays[Mesh.ARRAY_VERTEX]
		var deck_indices: PackedInt32Array = surface_arrays[Mesh.ARRAY_INDEX]
		for index in range(0, deck_indices.size() - 2, 3):
			var a := deck_vertices[deck_indices[index]]
			var b := deck_vertices[deck_indices[index + 1]]
			var c := deck_vertices[deck_indices[index + 2]]
			if absf(a.y - deck_y) > 0.002 or absf(b.y - deck_y) > 0.002 or absf(c.y - deck_y) > 0.002:
				continue
			if Geom2D.faces_up(a, b, c):
				deck_tops += 1
	check_true(deck_tops >= 2, "the porch deck top faces up, not its underside")


## A pick on a courtyard wall must stay on that wall and grow into the courtyard
## (review D2). The old solver ignored `courtyard_loops` and jumped to the outer wall.
func test_a_courtyard_wall_pick_stays_in_the_courtyard() -> void:
	var context := _context([_story_with_courtyard()])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(5.0, 10.0))
	check_true(porch != null, "a courtyard porch placement is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var result := ExteriorDetails.evaluate(porch, context)
	check_true(bool(result["usable"]), "the courtyard porch solves")
	check_eq(StringName(str(result["anchor"]["kind"])), &"slab", "the porch is on a slab edge")
	check_eq(StringName(str(result["anchor"]["status"])), &"exact", "the pick lands on the courtyard wall")
	var point: Vector2 = result["anchor"]["point"]
	check_almost(point.x, 5.0, 0.001, "the anchor stays on the courtyard wall (x)")
	check_almost(point.y, 10.0, 0.001, "the anchor stays on the courtyard wall (z)")
	var normal: Vector2 = result["anchor"]["normal"]
	check_almost(normal.x, 1.0, 0.001, "the platform faces into the courtyard (x)")
	check_almost(normal.y, 0.0, 0.001, "the platform faces into the courtyard (z)")
	_check_rect(_bounds(result["footprint"] as PackedVector2Array), Rect2(5.0, 8.5, 1.8, 3.0),
		"the platform grows into the courtyard, not into the street")
	check_false(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_ATTACHMENT_FALLBACK),
		"a courtyard pick is not a fallback")

	porch.anchor_point = Vector2(15.0, 10.0)
	var east := ExteriorDetails.evaluate(porch, context)
	var east_point: Vector2 = east["anchor"]["point"]
	var east_normal: Vector2 = east["anchor"]["normal"]
	check_almost(east_point.x, 15.0, 0.001, "the east pick stays on the east courtyard wall")
	check_almost(east_normal.x, -1.0, 0.001, "the east wall also faces into the courtyard")


## A CCW source loop is reversed before the normal is derived; a future edit that
## stops doing so would turn every courtyard porch around.
func test_a_clockwise_courtyard_loop_is_normalised() -> void:
	var story := _story(&"story_1", 0.0, Rect2(0.0, 0.0, 20.0, 20.0))
	story["courtyard_loops"] = [PackedVector2Array([
		Vector2(5, 5), Vector2(15, 5), Vector2(15, 15), Vector2(5, 15),
	])]
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(5.0, 10.0))
	check_true(porch != null, "a CCW courtyard placement is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var result := ExteriorDetails.evaluate(porch, _context([story]))
	var point: Vector2 = result["anchor"]["point"]
	var normal: Vector2 = result["anchor"]["normal"]
	check_almost(point.x, 5.0, 0.001, "the anchor stays on the courtyard wall")
	check_almost(normal.x, 1.0, 0.001, "a CCW hole still faces into the courtyard")
	check_eq(StringName(str(result["anchor"]["status"])), &"exact", "the pick is still exact")


## A story with blocks but no envelope still offers its outer wall. The courtyard
## candidates must not hide it (audit finding: `out.is_empty()` gated the blocks).
func test_a_block_only_story_keeps_its_outer_wall() -> void:
	var story := _story(&"story_1", 0.0, Rect2(0.0, 0.0, 20.0, 20.0))
	story.erase("exterior_loops")
	story["courtyard_loops"] = [PackedVector2Array([
		Vector2(5, 5), Vector2(5, 15), Vector2(15, 15), Vector2(15, 5),
	])]
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(0.0, 10.0))
	check_true(porch != null, "a block-only placement is made")
	if porch == null:
		return
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.4
	porch.params["connection"] = "none"
	var result := ExteriorDetails.evaluate(porch, _context([story]))
	var point: Vector2 = result["anchor"]["point"]
	var normal: Vector2 = result["anchor"]["normal"]
	check_almost(point.x, 0.0, 0.001, "the block's outer wall is reachable")
	check_almost(point.y, 10.0, 0.001, "the pick stays on the block's west wall")
	check_almost(normal.x, -1.0, 0.001, "the outer wall faces the street")
	check_eq(StringName(str(result["anchor"]["status"])), &"exact", "the block wall is not a far-pick fallback")
	check_false(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_ATTACHMENT_FALLBACK),
		"no fallback issue on the block wall")


func test_a_far_pick_reports_a_fallback() -> void:
	var context := _context([_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0))])
	var porch := ExteriorDetails.make_placement(&"porch", &"story_1", &"slab", Vector2(4.0, 20.0))
	check_true(porch != null, "a distant pick is still a placement")
	if porch == null:
		return
	var result := ExteriorDetails.evaluate(porch, context)
	check_eq(StringName(str(result["anchor"]["status"])), &"fallback", "a pick 14 m from the wall is not exact")
	check_eq(StringName(str(result["anchor"]["fallback"])), &"far_pick", "the fallback is named")
	check_true(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_ATTACHMENT_FALLBACK), "the far pick is reported")
	check_true(bool(result["usable"]), "a far pick is advisory, not blocking")


## `ok` and `usable` share one contract: no blocking issue. A blocked detail is
## never buildable and never charged (review C1).
func test_a_blocked_detail_is_not_ok_and_carries_no_geometry() -> void:
	var context := _context([
		_story(&"story_1", 0.0, Rect2(0.0, 0.0, 8.0, 6.0)),
		_story(&"story_2", FLOOR, Rect2(0.0, 0.0, 8.0, 6.0)),
	])
	var balcony := ExteriorDetails.make_placement(&"balcony", &"story_2", &"wall", Vector2(4.0, 6.0))
	check_true(balcony != null, "a balcony placement is made")
	if balcony == null:
		return
	balcony.width = 2.4
	balcony.depth = 3.0
	var result := ExteriorDetails.evaluate(balcony, context)
	check_false(bool(result["ok"]), "a blocked detail is not ok")
	check_false(bool(result["usable"]), "a blocked detail is not usable")
	check_true(bool(result["blocking"]), "the refusal is blocking")
	check_eq((result["parts"] as Array).size(), 0, "a blocked detail carries no parts")
	check_eq((result["rails"] as Array).size(), 0, "a blocked detail carries no rails")
	check_eq((result["walk_surfaces"] as Array).size(), 0, "a blocked detail publishes no walk surface")
	check_eq((result["footprint"] as PackedVector2Array).size(), 0, "a blocked detail has no footprint")
	check_eq(int(result["cost_cents"]), 0, "a blocked detail is not charged")
	check_eq((result["cost_items"] as Array).size(), 0, "a blocked detail has no cost lines")
	check_true((result["quantities"] as Dictionary).is_empty(), "a blocked detail has no quantities")
	check_true(_has_issue(result["issues"] as Array, DetailsSolver.ISSUE_IMPOSSIBLE_SPAN), "the reason is kept")
	check_eq(_mesh_triangle_count(ExteriorDetails.build_mesh(result)), 0, "a blocked detail builds an empty mesh")
	var bucket := ExteriorDetails.assemble_bucket([balcony], context)
	check_false(bool(bucket["ok"]), "a bucket with a blocked detail is not ok")
	check_false(bool(bucket["usable"]), "a bucket with a blocked detail is not usable")
	check_eq(int(bucket["cost_cents"]), 0, "the bucket does not charge for it")


# --- fixtures ----------------------------------------------------------------


func _story(story_id: StringName, elevation: float, rect: Rect2) -> Dictionary:
	var loop := PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	var loops: Array[PackedVector2Array] = [Geom2D.to_ccw(loop)]
	var blocks: Array[Dictionary] = [{"block_id": StringName("block_%s" % String(story_id)), "rect": rect}]
	return {
		"story_id": story_id,
		"id": story_id,
		"label": "Story %s" % String(story_id),
		"height": FLOOR,
		"elevation": elevation,
		"exterior_loops": loops,
		"blocks": blocks,
		"components": [],
	}


## A 20 x 20 block with a 10 x 10 courtyard, published the way ExteriorAssembly
## does: the courtyard is a separate CW hole loop, not part of exterior_loops.
func _story_with_courtyard() -> Dictionary:
	var story := _story(&"story_1", 0.0, Rect2(0.0, 0.0, 20.0, 20.0))
	story["courtyard_loops"] = [PackedVector2Array([
		Vector2(5, 5), Vector2(5, 15), Vector2(15, 15), Vector2(15, 5),
	])]
	return story


func _context(stories: Array, terrain: float = 0.0) -> Dictionary:
	return ExteriorDetails.context_from_stories(stories, terrain)


func _mesh_triangle_count(mesh: ArrayMesh) -> int:
	var total := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		total += indices.size() / 3
	return total


func _with_run(context: Dictionary, run: float) -> Dictionary:
	var out := context.duplicate(true)
	out["available_run"] = run
	return out


func _with_wall_source(placement: DetailPlacement, source_id: StringName) -> DetailPlacement:
	var out := placement.copy()
	out.anchor_source_id = source_id
	return out


func _bridge(far_story: StringName, far_point: Vector2) -> DetailPlacement:
	var bridge := ExteriorDetails.make_placement(&"bridge", &"story_1", &"wall", Vector2(8.0, 3.0))
	if bridge == null:
		return null
	bridge.width = 2.4
	bridge.depth = 0.3
	bridge.span = {"kind": "slab", "story_id": far_story, "point": far_point, "source_id": "", "t": 0.5, "face": 1}
	return bridge


# --- assertions helpers ------------------------------------------------------


func _bounds(loop: PackedVector2Array) -> Rect2:
	if loop.is_empty():
		return Rect2()
	var low := loop[0]
	var high := loop[0]
	for point in loop:
		low.x = minf(low.x, point.x)
		low.y = minf(low.y, point.y)
		high.x = maxf(high.x, point.x)
		high.y = maxf(high.y, point.y)
	return Rect2(low, high - low)


func _check_rect(got: Rect2, want: Rect2, what: String) -> void:
	check_almost(got.position.x, want.position.x, 0.001, what + " (x)")
	check_almost(got.position.y, want.position.y, 0.001, what + " (z)")
	check_almost(got.size.x, want.size.x, 0.001, what + " (width)")
	check_almost(got.size.y, want.size.y, 0.001, what + " (depth)")


func _has_point(rows: Array, target: Vector2) -> bool:
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var point: Variant = (raw as Dictionary).get("point", null)
		if point is Vector2 and (point as Vector2).distance_to(target) <= 0.001:
			return true
	return false


func _has_issue(issues: Array, code: StringName) -> bool:
	for raw in issues:
		if not (raw is Dictionary):
			continue
		if StringName(str((raw as Dictionary).get("code", ""))) == code:
			return true
	return false


func _severity_of(issues: Array, code: StringName) -> StringName:
	for raw in issues:
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", ""))) == code:
			return StringName(str(issue.get("severity", "")))
	return &""


func _has_walk_surface(surfaces: Array, kind: StringName) -> bool:
	for raw in surfaces:
		if not (raw is Dictionary):
			continue
		if StringName(str((raw as Dictionary).get("kind", ""))) == kind:
			return true
	return false


func _keys(source: Dictionary) -> Array:
	var out: Array = source.keys()
	out.sort()
	return out


## Every leaf is a type the authoring record may store.
func _only_primitives(value: Variant) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return true
		TYPE_ARRAY:
			for row in value as Array:
				if not _only_primitives(row):
					return false
			return true
		TYPE_DICTIONARY:
			for key in (value as Dictionary).keys():
				if not (key is String or key is StringName):
					return false
				if not _only_primitives((value as Dictionary)[key]):
					return false
			return true
	return false
