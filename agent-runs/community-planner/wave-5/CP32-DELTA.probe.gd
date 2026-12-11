extends SceneTree
## CP3.2 street-owner probe: is the cp32 committed-node delta (0.334 / 0.128 m vs
## `AngleGuard.project`) a street override bug or changed access geometry?
##
## It replays the exact fixture and gesture from `tests/test_cp32_street_edit.gd`
## (`test_node_drag_through_the_session_is_one_history_entry_and_lots_follow`), prints the raw
## target, the CP5.2 magnetic aim point, the committed position against both, the stored
## override, and the coverage of three independent sessions:
##   A. through the real gesture,
##   B. with the override applied directly at `AngleGuard.project(raw target)`,
##   C. with the override applied directly at `AngleGuard.project(magnetic target)`.
## B/C separate "the pointer moved the node somewhere else" from "the same node position
## covers fewer blocks after the extractor change". Block areas are printed so a merged block
## (areas add up) can be told from a dropped one (area lost).


func _initialize() -> void:
	# Autoload identifiers (`EventBus` in the session) only resolve after the first frame, the
	# same reason `tests/run_tests.gd` awaits before loading any test file.
	await process_frame
	_run_probe()
	quit(0)


func _run_probe() -> void:
	var test: Object = (load("res://tests/test_cp32_street_edit.gd") as GDScript).new()

	# --- A: the real gesture -----------------------------------------------------------------
	var session = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var module = test.call("_active_module", session)
	var before: Dictionary = test.call("_graph_of", session)
	var pick: Dictionary = test.call("_drag_candidate", before)
	if pick.is_empty():
		print("PROBE FAIL no drag candidate")
		return
	var key: StringName = pick["key"]
	var origin: Vector2 = pick["pos"]
	var target: Vector2 = origin + (pick["dir"] as Vector2) * 10.0
	var raw_expected: Vector2 = AngleGuard.project(origin, pick["neighbours"], target)["pos"]

	var snapped: Dictionary = module.snapped_drag_point(target, false)
	var snap_point: Vector2 = snapped["point"]
	var snap_expected: Vector2 = AngleGuard.project(origin, pick["neighbours"], snap_point)["pos"]
	var suspended: Vector2 = module.snapped_drag_point(target, true)["point"]

	var baseline: Dictionary = session.evaluate_preview_now()
	print("PROBE key=%s origin=%s target=%s" % [key, origin, target])
	print("PROBE neighbours=%s" % str(pick["neighbours"]))
	print("PROBE raw_expected=%s clamped=%s" % [
		raw_expected, str(raw_expected.distance_to(target) > 0.0001),
	])
	print("PROBE magnetic=%s snapped=%s offset=%.4f guides=%s" % [
		snap_point, str(snapped["snapped"]), target.distance_to(snap_point),
		_guide_kinds(snapped["guides"]),
	])
	print("PROBE shift_suspended=%s distance_from_target=%.6f" % [suspended, suspended.distance_to(target)])
	print("PROBE snap_matches_committed_candidate=%s" % str(snap_point.is_equal_approx(snap_expected)))
	print("PROBE baseline_coverage=%d" % test.call("_coverage_ok_blocks", baseline))
	_print_blocks("baseline", baseline, test)

	module.press_at(origin)
	module.move_to(target)
	module.release_at(target)
	var after: Dictionary = test.call("_graph_of", session)
	var built = test.call("_street_graph", after)
	var committed: Vector2 = built.node_pos(key)
	print("PROBE committed=%s delta_raw=%.4f delta_snap=%.4f" % [
		committed, committed.distance_to(raw_expected), committed.distance_to(snap_expected),
	])
	print("PROBE overrides=%s" % str(session.get_plan_snapshot()["overrides"]))
	var result_a: Dictionary = session.evaluate_preview_now()
	print("PROBE A coverage_ok=%d" % test.call("_coverage_ok_blocks", result_a))
	_print_blocks("A_gesture", result_a, test)

	# --- B: the override applied at the pure AngleGuard position ----------------------------
	var session_b = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var pick_b: Dictionary = test.call("_drag_candidate", test.call("_graph_of", session_b))
	var ok_b: bool = session_b.apply_edit(
		{"kind": &"move_node", "key": pick_b["key"], "pos": raw_expected}, "Move"
	)
	var result_b: Dictionary = session_b.evaluate_preview_now()
	var pos_b: Vector2 = (test.call("_street_graph", test.call("_graph_of", session_b))).node_pos(pick_b["key"])
	print("PROBE B applied=%s pos=%s coverage=%d" % [
		ok_b, pos_b, test.call("_coverage_ok_blocks", result_b),
	])
	_print_blocks("B_raw_expected", result_b, test)

	# --- C: the override applied at the magnetic position ----------------------------------
	var session_c = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var pick_c: Dictionary = test.call("_drag_candidate", test.call("_graph_of", session_c))
	var ok_c: bool = session_c.apply_edit(
		{"kind": &"move_node", "key": pick_c["key"], "pos": snap_expected}, "Move"
	)
	var result_c: Dictionary = session_c.evaluate_preview_now()
	print("PROBE C applied=%s coverage=%d" % [ok_c, test.call("_coverage_ok_blocks", result_c)])
	_print_blocks("C_snap_expected", result_c, test)

	# --- E: the spur deletion assertion (blocks 3 -> 2, coverage 3 -> 2) --------------------
	var session_e = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var module_e = test.call("_active_module", session_e)
	var base_e: Dictionary = session_e.evaluate_preview_now()
	var graph_e: Dictionary = test.call("_graph_of", session_e)
	var built_e = test.call("_street_graph", graph_e)
	var spur: StringName = &""
	for raw in graph_e.get("edges", []) as Array:
		var edge: Dictionary = raw
		var edge_key := StringName(str(edge["key"]))
		if built_e.degree(StringName(str(edge["a"]))) > 1 and built_e.degree(StringName(str(edge["b"]))) > 1:
			continue
		if test.call("_frontage_count", base_e, edge_key) <= 0:
			continue
		if module_e.apply_delete(edge_key):
			spur = edge_key
			break
	print("PROBE E spur=%s coverage_before=%d" % [spur, test.call("_coverage_ok_blocks", base_e)])
	_print_blocks("E_baseline", base_e, test)
	if spur != &"":
		var result_e: Dictionary = session_e.evaluate_preview_now()
		print("PROBE E coverage_after=%d" % test.call("_coverage_ok_blocks", result_e))
		_print_blocks("E_after_delete", result_e, test)

	# --- F: the same gesture with Shift held (magnetism suspended) --------------------------
	var session_f = test.call("_session", test.call("_fixture_plan", 150.0, 150.0, {}))
	var module_f = test.call("_active_module", session_f)
	var pick_f: Dictionary = test.call("_drag_candidate", test.call("_graph_of", session_f))
	var origin_f: Vector2 = pick_f["pos"]
	var target_f: Vector2 = origin_f + (pick_f["dir"] as Vector2) * 10.0
	var raw_f: Vector2 = AngleGuard.project(origin_f, pick_f["neighbours"], target_f)["pos"]
	module_f.set("_shift", true)
	module_f.press_at(origin_f)
	module_f.move_to(target_f)
	module_f.release_at(target_f)
	var built_f = test.call("_street_graph", test.call("_graph_of", session_f))
	var committed_f: Vector2 = built_f.node_pos(pick_f["key"])
	print("PROBE F shift_committed=%s delta_raw=%.6f delta_magnetic=%.4f" % [
		committed_f, committed_f.distance_to(raw_f), committed_f.distance_to(snap_expected),
	])

	# --- D: identity of the moved node ------------------------------------------------------
	var base_built = test.call("_street_graph", before)
	print("PROBE node_key_existed_before=%s degree_before=%d degree_after=%d" % [
		base_built.nodes.has(key), base_built.degree(key), built.degree(key),
	])
	print("PROBE union_candidate_in_tree=%s" % _union_present())


func _guide_kinds(guides: Variant) -> Array:
	var out: Array = []
	if guides is Array:
		for raw in guides as Array:
			if raw is Dictionary:
				out.append(str((raw as Dictionary).get("kind", &"")))
			elif raw is PackedVector2Array:
				out.append("outline")
	return out


func _print_blocks(label: String, result: Dictionary, test: Object) -> void:
	var lots: Array = result.get("lots", [])
	var area_total := 0.0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		var mine: Array = []
		for entry in lots:
			var lot: Dictionary = entry
			if StringName(str(lot.get("block_key", &""))) == block_key:
				mine.append(lot)
		var report: Dictionary = LotTiler.check_coverage(block, mine)
		var area := absf(Geom2D.signed_area(LotTiler.block_polygon(block)))
		area_total += area
		print("PROBE %s block=%s area=%.2f lots=%d ok=%s ratio=%.5f outside=%d untyped=%d overlaps=%d" % [
			label, block_key, absf(area), mine.size(), str(report.get("ok", false)),
			float(report.get("area_error_ratio", 0.0)),
			(report.get("outside", []) as Array).size(),
			(report.get("untyped", []) as Array).size(),
			(report.get("overlaps", []) as Array).size(),
		])
	print("PROBE %s blocks=%d area_total=%.2f coverage_ok=%d" % [
		label, (result.get("blocks", []) as Array).size(), area_total,
		test.call("_coverage_ok_blocks", result),
	])


func _union_present() -> bool:
	var source: String = FileAccess.get_file_as_string("res://systems/community/generation/BlockExtractor.gd")
	return source.contains("_union_parts")
