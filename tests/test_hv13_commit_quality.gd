extends "res://tests/TestCase.gd"
## HUD v2 HV1.3: a readable commit review (PROPOSAL §4 items 1-3, §8.5). Sliver lots merge
## into a frontage neighbour, issues carry a group and a focus and no internal ids, the
## pruned-branch note is one info line, and the confirm groups advisories with counts.

const ID_PATTERN := "(block|lot)_[0-9a-f]"


func _lot(key: String, s0: float, s1: float, x0: float, x1: float, pinned: bool = false) -> Dictionary:
	var depth := 30.0
	var polygon := PackedVector2Array([Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, depth), Vector2(x0, depth)])
	return {
		"key": StringName("block_test/" + key), "block_key": &"block_test", "kind": &"lot",
		"polygon": polygon, "s0": s0, "s1": s1, "frontage_m": s1 - s0, "depth_m": depth,
		"area_m2": absf(Geom2D.signed_area(polygon)), "pinned": pinned, "corner": false,
		"frontage_stretches": [], "issues": [],
	}


func _stations(cuts: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cut in cuts:
		out.append({"s": float(cut[0]), "pinned": bool(cut[1]), "kind": &"lot"})
	return out


func test_a_sliver_drops_the_station_to_its_smaller_neighbour() -> void:
	var params := {"lot_width_m": 12.0, "lot_depth_m": 30.0}
	var lots: Array[Dictionary] = [
		_lot("lot_0", 0.0, 12.0, 0.0, 12.0),
		_lot("lot_1", 12.0, 12.5, 12.0, 12.5),
		_lot("lot_2", 12.5, 22.0, 12.5, 22.0),
	]
	var stations := _stations([[0.0, false], [12.0, false], [12.5, false]])
	check_eq(LotTiler._sliver_station(lots, stations, params), 2, "the station between the sliver and lot_2 (the smaller) goes")
	var whole: Array[Dictionary] = [_lot("lot_0", 0.0, 12.0, 0.0, 12.0), _lot("lot_1", 12.0, 24.0, 12.0, 24.0)]
	check_eq(LotTiler._sliver_station(whole, _stations([[0.0, false], [12.0, false]]), params), -1, "no sliver, no merge")


func test_a_pinned_sliver_is_kept_and_raises_one_advisory() -> void:
	var params := {"lot_width_m": 12.0, "lot_depth_m": 30.0}
	var lots: Array[Dictionary] = [
		_lot("lot_0", 0.0, 12.0, 0.0, 12.0),
		_lot("lot_1", 12.0, 13.0, 12.0, 13.0, true),
		_lot("lot_2", 13.0, 25.0, 13.0, 25.0),
	]
	var stations := _stations([[0.0, false], [12.0, true], [13.0, true]])
	check_eq(LotTiler._sliver_station(lots, stations, params), -1, "a pinned sliver is never merged")
	var ring := PackedVector2Array([Vector2(-5, -10), Vector2(30, -10), Vector2(30, 40), Vector2(-5, 40)])
	var issues := ValidationGates.run({"lots": lots, "boundary": ring}, {})
	var narrow := 0
	for issue in issues:
		if StringName(issue["target_key"]) == &"block_test/lot_1" and StringName(issue["code"]) == &"lot_too_narrow":
			narrow += 1
			check_eq(StringName(issue["severity"]), &"advisory", "it stays an advisory")
	check_eq(narrow, 1, "one narrow-lot advisory for the pinned sliver")


func test_generated_plans_keep_no_slivers_and_name_no_ids() -> void:
	var regex := RegEx.create_from_string(ID_PATTERN)
	# The library's real ids (an unknown id builds no plan and would test nothing).
	for preset in [&"courts", &"alley_grid"]:
		var snapshot := PresetLibrary.plan_snapshot(preset)
		check_false(snapshot.is_empty(), "%s: the preset builds a plan" % preset)
		if snapshot.is_empty():
			continue
		snapshot["revision"] = 1
		var result := PlanEvaluator.evaluate(snapshot)
		var issues: Array = (result.get("issues", []) as Array).duplicate(true)
		issues.append_array(ValidationGates.run(result, {}))
		for issue in ValidationGates.annotate(issues, result):
			check_true(
				regex.search(str(issue.get("reason", ""))) == null,
				"%s: no internal id in \"%s\"" % [preset, issue.get("reason", "")]
			)
			check_true(issue.has("group") and issue.has("group_label") and issue.has("focus"), "%s: grouped and focused" % preset)
		var pruned := 0
		for issue in issues:
			if StringName(str(issue.get("code", &""))) == &"street_acute_junction_pruned":
				pruned += 1
				check_eq(StringName(issue["severity"]), &"info", "the pruned note is info")
		check_true(pruned <= 1, "%s: the pruned note appears at most once (%d)" % [preset, pruned])
		# A sliver whose merge would leave untyped land stays (an advisory); the rest merge.
		var params: Dictionary = (snapshot.get("params", {}) as Dictionary) if snapshot.get("params", {}) is Dictionary else {}
		var floor_area := LotTiler.SLIVER_AREA_RATIO * float(params.get("lot_width_m", 15.0)) * float(params.get("lot_depth_m", 30.0))
		var left := 0
		for lot in result.get("lots", []):
			if StringName(str(lot.get("kind", &"lot"))) == &"lot" and float(lot.get("area_m2", 0.0)) < floor_area:
				left += 1
		check_true(left <= 2, "%s: at most two slivers left unmerged (%d)" % [preset, left])
		var again := PlanEvaluator.evaluate(snapshot)
		check_eq(PlanGolden.signature(again), PlanGolden.signature(result), "%s: same seed, same lots" % preset)


# --- the prompt's 1/5/34 m² fixture and the CP55 matrix (review) ----------------------

const FIXTURE_HW := 6.0


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z), Vector2(x + width, z + height), Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2, half_width: float) -> Dictionary:
	return {
		"key": key, "a": &"", "b": &"", "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0, "points": PackedVector2Array([a, b]),
		"half_width": half_width, "source": &"generated", "existing_segment_id": &"",
	}


func _graph(edges: Array) -> Dictionary:
	return {"version": 1, "nodes": [], "edges": edges, "issues": []}


## Four streets whose bands sit outside the rect, so the block is the rect exactly.
func _street_rect_graph(width: float, height: float, half_width: float = FIXTURE_HW) -> Dictionary:
	return _graph([
		_edge(&"s_bottom", Vector2(-30.0, -half_width), Vector2(width + 30.0, -half_width), half_width),
		_edge(&"s_right", Vector2(width + half_width, height + 30.0), Vector2(width + half_width, -30.0), half_width),
		_edge(&"s_top", Vector2(width + 30.0, height + half_width), Vector2(-30.0, height + half_width), half_width),
		_edge(&"s_left", Vector2(-half_width, -30.0), Vector2(-half_width, height + 30.0), half_width),
	])


func _fixture_params(depth: float) -> Dictionary:
	return {
		"lot_width_m": 30.0, "lot_depth_m": depth, "gear": &"front", "garage": &"front",
		"rear_alleys": false,
	}


## A 60 m front and the given depth, with explicit front stations that make 2, 5 and
## 34 m² lots before the merge (the sizes PROPOSAL §4 measured).
func _sliver_fixture(depth: float) -> Dictionary:
	var blocks := BlockExtractor.extract(
		_rect(0.0, 0.0, 60.0, depth), _street_rect_graph(60.0, depth), [], _fixture_params(depth)
	)
	if blocks.is_empty():
		return {}
	var block: Dictionary = blocks[0]
	var loop := LotTiler.loop_for(block, _fixture_params(depth))
	var start := -1.0
	for stretch in loop.get("stretches", []):
		if StringName(stretch.get("edge_key", &"")) == &"s_bottom" and StringName(stretch.get("kind", &"")) != &"gap":
			start = float(stretch.get("s0", -1.0))
			break
	if start < 0.0:
		return {}
	# Lots run to the middle of the block, so these front widths make 2, 5 and 34 m² lots
	# before the merge.
	var half := depth * 0.5
	var widths := [2.0 / half, 5.0 / half, 34.0 / half]
	var stations: Array = [{"s": start + 1.0, "kind": &"lot"}]
	var s := start + 1.0
	for width in widths:
		s += float(width)
		stations.append({"s": s, "kind": &"lot"})
	stations.append({"s": start + 40.0, "kind": &"lot"})
	block["stations"] = stations
	return block


func _lots_below(lots: Array, floor_area: float) -> int:
	var count := 0
	for lot in lots:
		if StringName(str(lot.get("kind", &"lot"))) == &"lot" and float(lot.get("area_m2", 0.0)) < floor_area:
			count += 1
	return count


func test_the_two_five_thirty_four_square_metre_fixture_merges_to_none() -> void:
	var depth := 12.0
	var params := _fixture_params(depth)
	var block := _sliver_fixture(depth)
	check_false(block.is_empty(), "the fixture block extracts")
	if block.is_empty():
		return
	var loop := LotTiler.loop_for(block, params)
	var stations := LotTiler.normalise_stations(block["stations"], loop, params)
	var before := LotTiler.tile_with_stations(block, params, stations)
	var areas: Array[float] = []
	for lot in before:
		if StringName(str(lot.get("kind", &"lot"))) == &"lot":
			areas.append(float(lot.get("area_m2", 0.0)))
	for want in [2.0, 5.0, 34.0]:
		var found := false
		for area in areas:
			if absf(area - want) <= 0.5:
				found = true
		check_true(found, "the fixture makes a %.0f m² lot before the merge (%s)" % [want, areas])
	var frontage_before := 0.0
	for lot in before:
		frontage_before += float(lot.get("frontage_m", 0.0))

	var after := LotTiler.tile(block, params)
	var floor_area := LotTiler.SLIVER_AREA_RATIO * 30.0 * depth
	# The three named lots are gone: no merged lot has anything like their area.
	for want in [2.0, 5.0, 34.0]:
		var survives := false
		for lot in after:
			if StringName(str(lot.get("kind", &"lot"))) == &"lot" and absf(float(lot.get("area_m2", 0.0)) - want) <= 2.0:
				survives = true
		check_false(survives, "the %.0f m² lot is merged away" % want)
	# A wedge whose merge would leave untyped land may stay; the code's bound is two.
	var left := _lots_below(after, floor_area)
	check_true(left <= 2, "at most two slivers stay unmerged (%d)" % left)
	var coverage := LotTiler.check_coverage(block, after)
	check_true(bool(coverage.get("ok", false)), "the merged block still covers itself")
	check_true((coverage.get("overlaps", []) as Array).is_empty(), "with no overlaps")
	check_true((coverage.get("untyped", []) as Array).is_empty(), "and no untyped land")
	var frontage_after := 0.0
	for lot in after:
		if StringName(str(lot.get("kind", &"lot"))) == &"lot":
			frontage_after += float(lot.get("frontage_m", 0.0))
	check_almost(frontage_after, frontage_before, 0.5, "the total frontage is kept")


func test_a_manual_sliver_is_never_merged() -> void:
	var params := {"lot_width_m": 12.0, "lot_depth_m": 30.0}
	var manual := _lot("lot_1", 12.0, 12.5, 12.0, 12.5)
	manual["manual"] = true
	var lots: Array[Dictionary] = [_lot("lot_0", 0.0, 12.0, 0.0, 12.0), manual, _lot("lot_2", 12.5, 22.0, 12.5, 22.0)]
	check_eq(LotTiler._sliver_station(lots, _stations([[0.0, false], [12.0, false], [12.5, false]]), params), -1,
		"a lot the player placed by hand is never merged")


## The CP5.5 repro fixtures and scenario 2, through the same id and grouping rules.
func test_the_cp55_fixture_matrix_names_no_internal_ids() -> void:
	var script: GDScript = load("res://tests/test_cp55_repro.gd")
	check_true(script != null, "the CP55 repro file loads")
	if script == null:
		return
	var fixture: Object = script.new()
	var constants: Dictionary = script.get_script_constant_map()
	var regex := RegEx.create_from_string(ID_PATTERN)
	var checked := 0
	for name in ["EDGES_0", "EDGES_3", "EDGES_113", "EDGES_163"]:
		var rows: Variant = constants.get(name, [])
		check_true(rows is Array and not (rows as Array).is_empty(), "%s is a fixture" % name)
		if not (rows is Array) or (rows as Array).is_empty():
			continue
		_check_cp55_plan(fixture.call("_plan", rows, &"grid", false), name, regex)
		checked += 1
	_check_cp55_plan(fixture.call("_scenario_two_plan"), "scenario_2", regex)
	checked += 1
	check_eq(checked, 5, "four repro fixtures and scenario 2")


func _check_cp55_plan(plan: CommunityPlan, label: String, regex: RegEx) -> void:
	var snapshot: Dictionary = plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var issues: Array = (result.get("issues", []) as Array).duplicate(true)
	issues.append_array(ValidationGates.run(result, {}))
	var annotated := ValidationGates.annotate(issues, result)
	check_true(not annotated.is_empty(), "%s: the plan raises issues to read" % label)
	for issue in annotated:
		var reason := str(issue.get("reason", ""))
		check_true(regex.search(reason) == null, "%s: no internal id in \"%s\"" % [label, reason])
		check_true(issue.has("group") and issue.has("group_label") and issue.has("focus"), "%s: grouped and focused" % label)


func test_the_pruned_note_is_one_counted_info_line() -> void:
	var graph := StreetGraph.new()
	graph._pruned_count = 3
	graph._note_pruned()
	graph._pruned_count = 3
	graph._note_pruned()
	var notes := 0
	for issue in graph.issues:
		if StringName(issue["code"]) == &"street_acute_junction_pruned":
			notes += 1
			check_eq(str(issue["reason"]), "Pruned 3 branches under 45°.", "with the count")
			check_eq(StringName(issue["severity"]), &"info", "as info")
	check_eq(notes, 1, "once per evaluation")
	check_true(ValidationGates.advisories(graph.issues).is_empty(), "info is never an advisory")
	check_true(ValidationGates.blocking(graph.issues).is_empty(), "or blocking")


func test_advisory_groups_count_and_sort() -> void:
	var issues: Array = [
		{"code": &"lot_too_small", "severity": &"advisory", "reason": "A lot is 5 m².", "target_key": &"a", "focus": Vector2(1, 1)},
		{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 3 m wide.", "target_key": &"b", "focus": Vector2(2, 2)},
		{"code": &"lot_alley_only", "severity": &"advisory", "reason": "A lot faces only an alley.", "target_key": &"c"},
		{"code": &"coverage_incomplete", "severity": &"blocking", "reason": "x", "target_key": &"d"},
		{"code": &"street_acute_junction_pruned", "severity": &"info", "reason": "Pruned 1 branch under 45°."},
	]
	var groups := ValidationGates.advisory_groups(issues)
	check_eq(groups.size(), 2, "two advisory groups; blocking and info are not grouped")
	check_eq(StringName(groups[0]["group"]), &"lot_size", "largest first")
	check_eq(int(groups[0]["count"]), 2, "small and narrow share one group")
	check_eq(str(groups[0]["label"]), "Lots below the minimum size", "with a player sentence")
	check_eq((groups[0]["focus"] as Array).size(), 2, "one focus per issue")
	check_eq(int(groups[1]["count"]), 1, "the alley group")
