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
