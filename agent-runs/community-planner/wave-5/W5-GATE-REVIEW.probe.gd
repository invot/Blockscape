extends SceneTree
## W5 GATE-REVIEW probe (evidence only, not a gate).
##
## Answers the CP5.5 Bug 2 owner question with numbers: for every block of the fuzz repro,
## the alley release scenario and the three CP5.3 fixtures, what does the kernel say
## (`LotTiler.check_coverage`), what does Gate 4 refuse after the slack fix, and what is
## the leftover actually made of (a typed `commons` item, an uncovered Clipper piece, or
## an item whose kind is missing/unknown)?
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/W5-GATE-REVIEW.probe.gd

const OUT_PATH := "res://agent-runs/community-planner/wave-5/evidence/w5_gate_review.json"
const WORLD := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)


func _initialize() -> void:
	var cp55 := load("res://tests/test_cp55_invariants.gd") as GDScript
	var cp55_suite: Variant = cp55.new()
	var cp53 := load("res://tests/test_cp53_perf.gd") as GDScript
	var cp53_suite: Variant = cp53.new()

	var cases: Array = []
	cases.append({
		"label": "cp55_bug2_case3_mixed_alleys",
		"snapshot": cp55_suite.call("_snapshot", cp55_suite.call("_case_plan", 3, &"mixed", true)),
	})
	var rng := RandomNumberGenerator.new()
	rng.seed = 202
	var scenario_two: CommunityPlan = cp55_suite.call("_plan", PackedVector2Array([
		Vector2(-70.0, -50.0), Vector2(70.0, -50.0), Vector2(70.0, 50.0), Vector2(-70.0, 50.0),
	]), &"grid", true, 9, rng, false)
	scenario_two.id = &"cp55_scenario_2"
	scenario_two.params.greenway = true
	cases.append({"label": "cp55_scenario2_alleys", "snapshot": cp55_suite.call("_snapshot", scenario_two)})
	for name in ["grid_150", "mixed_400", "courts"]:
		cases.append({"label": name, "snapshot": cp53_suite.call("_snapshot", name)})

	var report := {"slack_ratio": ValidationGates.COVERAGE_TOLERANCE_RATIO, "cases": {}}
	for raw in cases:
		var row: Dictionary = raw
		var label := String(row["label"])
		var result := PlanEvaluator.evaluate(row["snapshot"] as Dictionary)
		var measured := _measure(result, label)
		report["cases"][label] = measured
		print("W5GR %s: blocks=%d kernel_fail=%d gate_fail=%d tolerated=%d untyped_kind_blocks=%d tolerated_gap=%.2f m2" % [
			label, int(measured["blocks"]), int(measured["kernel_failed"]),
			int(measured["gate_failed"]), int(measured["tolerated"]),
			int(measured["untyped_kind_blocks"]), float(measured["tolerated_gap_m2"]),
		])
		for failure in (measured["failures"] as Array):
			var f: Dictionary = failure
			print("  %s kernel=%s gate=%s err=%.4f uncovered=%.2f m2 (%.3f%%) commons=%.1f m2 items=%d outside=%d/%.2f m2 overlaps=%d/%.2f m2 reasons=%s" % [
				str(f["key"]), str(f["kernel_blocking"]), str(f["gate_blocking"]),
				float(f["area_error_ratio"]), float(f["uncovered_m2"]),
				float(f["uncovered_ratio"]) * 100.0, float(f["commons_m2"]),
				int(f["items"]), int(f["outside"]), float(f["outside_m2"]),
				int(f["overlaps"]), float(f["overlap_m2"]),
				str(f["untyped_reasons"]),
			])
	# A fuzz sample, so the answer is not one lucky repro: the same generator the CP5.5
	# fuzz uses, 60 boundaries x 4 patterns x alleys on/off.
	var sweep := _sweep(cp55_suite)
	report["sweep"] = sweep
	print("W5GR sweep: cases=%d blocks=%d kernel_fail=%d gate_fail=%d tolerated=%d uncovered_within_slack=%d uncovered_over_slack=%d tolerated_with_commons=%d tolerated_without_commons=%d untyped_kind_blocks=%d" % [
		int(sweep["cases"]), int(sweep["blocks"]), int(sweep["kernel_failed"]),
		int(sweep["gate_failed"]), int(sweep["tolerated"]),
		int(sweep["uncovered_within_slack"]), int(sweep["uncovered_over_slack"]),
		int(sweep["tolerated_with_commons"]), int(sweep["tolerated_without_commons"]),
		int(sweep["untyped_kind_blocks"]),
	])
	for row in (sweep["cases_with_tolerated"] as Array):
		print("  tolerated case %s: %s" % [str((row as Dictionary)["case"]), str((row as Dictionary)["blocks"])])
	_write(OUT_PATH, report)
	print("PROBE OK -> %s" % OUT_PATH)
	quit(0)


func _sweep(cp55_suite: Variant) -> Dictionary:
	var total := {
		"cases": 0, "blocks": 0, "kernel_failed": 0, "gate_failed": 0, "tolerated": 0,
		"uncovered_within_slack": 0, "uncovered_over_slack": 0,
		"tolerated_with_commons": 0, "tolerated_without_commons": 0,
		"untyped_kind_blocks": 0, "tolerated_gap_m2": 0.0,
		"tolerated_max_ratio": 0.0, "cases_with_tolerated": [],
	}
	for index in 60:
		for pattern in [&"grid", &"curving", &"courts", &"mixed"]:
			for alleys in [false, true]:
				total["cases"] = int(total["cases"]) + 1
				var snapshot: Dictionary = cp55_suite.call(
					"_snapshot", cp55_suite.call("_case_plan", index, pattern, alleys)
				)
				var measured := _measure(PlanEvaluator.evaluate(snapshot), "sweep_%d_%s_%s" % [
					index, str(pattern), str(alleys),
				])
				for key in ["blocks", "kernel_failed", "gate_failed", "tolerated", "untyped_kind_blocks"]:
					total[key] = int(total[key]) + int(measured[key])
				for failure in (measured["failures"] as Array):
					var f: Dictionary = failure
					var uncovered_only := float(f["uncovered_m2"]) > 0.0 \
						and int(f["overlaps"]) == 0 and int(f["outside"]) == 0 \
						and not _has_untyped_kind(f)
					if uncovered_only:
						if float(f["uncovered_ratio"]) <= ValidationGates.COVERAGE_TOLERANCE_RATIO:
							total["uncovered_within_slack"] = int(total["uncovered_within_slack"]) + 1
						else:
							total["uncovered_over_slack"] = int(total["uncovered_over_slack"]) + 1
					if bool(f["kernel_blocking"]) and not bool(f["gate_blocking"]):
						total["tolerated_gap_m2"] = float(total["tolerated_gap_m2"]) + float(f["uncovered_m2"])
						total["tolerated_max_ratio"] = maxf(
							float(total["tolerated_max_ratio"]), float(f["uncovered_ratio"])
						)
						if float(f["commons_m2"]) > 0.0:
							total["tolerated_with_commons"] = int(total["tolerated_with_commons"]) + 1
						else:
							total["tolerated_without_commons"] = int(total["tolerated_without_commons"]) + 1
						(total["cases_with_tolerated"] as Array).append({
							"case": "%d_%s_%s" % [index, str(pattern), str(alleys)],
							"blocks": "%s uncovered=%.3f m2 (%.4f%%) commons=%.1f m2 area=%.1f m2" % [
								str(f["key"]), float(f["uncovered_m2"]),
								float(f["uncovered_ratio"]) * 100.0, float(f["commons_m2"]),
								float(f["area_m2"]),
							],
						})
	return total


func _sum_area(rows: Variant) -> float:
	var total := 0.0
	for raw in (rows as Array) if rows is Array else []:
		if raw is Dictionary:
			total += absf(float((raw as Dictionary).get("area_m2", 0.0)))
	return total


func _has_untyped_kind(failure: Dictionary) -> bool:
	for raw in (failure.get("untyped_reasons", []) as Array):
		if not str(raw).begins_with("uncovered/"):
			return true
	return false


func _measure(result: Dictionary, label: String) -> Dictionary:
	var by_block := {}
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		var key := StringName(str(lot.get("block_key", &"")))
		if key == &"":
			continue
		if not by_block.has(key):
			by_block[key] = []
		(by_block[key] as Array).append(lot)

	var world := {
		"bounds": WORLD,
		"plan_id": StringName("w5gr_" + label),
		"lot_width_m": 15.2,
		"lot_depth_m": 33.5,
		"communities": [],
		"community_polygons": [],
		"parcel_polygons": [],
		"parcel_ids": [],
		"exclude_parcel_ids": [],
	}
	var gate_keys := {}
	var gate_reasons := {}
	for raw in ValidationGates.blocking(ValidationGates.run(result, world)):
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) != &"coverage_incomplete":
			continue
		var target := StringName(str(issue.get("target_key", &"")))
		gate_keys[target] = true
		gate_reasons[target] = str(issue.get("reason", ""))

	var failures: Array = []
	var kernel_failed := 0
	var gate_failed := 0
	var tolerated := 0
	var tolerated_gap := 0.0
	var untyped_kind_blocks := 0
	for raw in (result.get("blocks", []) as Array):
		var block: Dictionary = raw
		var key := StringName(str(block.get("key", &"")))
		var rows: Array = by_block.get(key, [])
		if rows.is_empty():
			continue
		var coverage := LotTiler.check_coverage(block, rows)
		var kernel_blocking := not bool(coverage.get("ok", false))
		var gate_blocking := gate_keys.has(key)
		if kernel_blocking:
			kernel_failed += 1
		if gate_blocking:
			gate_failed += 1
		var uncovered := 0.0
		var reasons: Array = []
		var has_untyped_kind := false
		for raw_untyped in (coverage.get("untyped", []) as Array):
			var entry: Dictionary = raw_untyped
			var reason := StringName(str(entry.get("reason", &"")))
			reasons.append("%s/%s/%.2f" % [
				str(reason), str(entry.get("kind", "")), float(entry.get("area_m2", 0.0)),
			])
			if reason == &"uncovered":
				uncovered += absf(float(entry.get("area_m2", 0.0)))
			else:
				has_untyped_kind = true
		if has_untyped_kind:
			untyped_kind_blocks += 1
		var commons_area := 0.0
		for raw_lot in rows:
			var lot: Dictionary = raw_lot
			if StringName(str(lot.get("kind", &""))) == &"commons":
				commons_area += absf(Geom2D.signed_area(
					FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
				))
		var block_area := absf(Geom2D.signed_area(
			FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))
		))
		if kernel_blocking and not gate_blocking:
			tolerated += 1
			tolerated_gap += uncovered
		if kernel_blocking or gate_blocking:
			failures.append({
				"key": String(key),
				"area_m2": block_area,
				"items": rows.size(),
				"area_error_ratio": float(coverage.get("area_error_ratio", 0.0)),
				"uncovered_m2": uncovered,
				"uncovered_ratio": 0.0 if block_area <= 0.0 else uncovered / block_area,
				"commons_m2": commons_area,
				"untyped_reasons": reasons,
				"outside": (coverage.get("outside", []) as Array).size(),
				"outside_m2": _sum_area(coverage.get("outside", [])),
				"overlaps": (coverage.get("overlaps", []) as Array).size(),
				"overlap_m2": _sum_area(coverage.get("overlaps", [])),
				"kernel_blocking": kernel_blocking,
				"gate_blocking": gate_blocking,
				"gate_reason": str(gate_reasons.get(key, "")),
			})
	failures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["area_error_ratio"]) > float(b["area_error_ratio"])
	)
	return {
		"blocks": (result.get("blocks", []) as Array).size(),
		"kernel_failed": kernel_failed,
		"gate_failed": gate_failed,
		"tolerated": tolerated,
		"tolerated_gap_m2": tolerated_gap,
		"untyped_kind_blocks": untyped_kind_blocks,
		"failures": failures,
	}


func _write(path: String, report: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("W5-GATE-REVIEW.probe: cannot write %s" % path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
