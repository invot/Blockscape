extends SceneTree
## CP5.3 coverage investigation probe (evidence only, not a gate).
##
## The preview deliberately skips `LotTiler.check_coverage()` (CP2.2, DESIGN §9): it is
## O(lots²) polygon intersections and Gate 4 at commit owns it (CP4.1). This probe answers
## the question the perf task needs instead - WHICH blocks of the three fixtures would fail
## Gate 4, and is that the same defect CP4.5 pinned as finding C (alley halves)?
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://systems/community/pipeline/dev/cp53_coverage_probe.gd
##
## Note: the result's block rows carry key/polygon/holes/alley but not `zone_holes`, so a
## zone-carved block is measured slightly generously here; the report says so.

const OUT_PATH := "res://agent-runs/community-planner/wave-5/evidence/cp53_coverage.json"
const FIXTURES: Array[String] = ["grid_150", "mixed_400", "courts"]


func _initialize() -> void:
	var test_script := load("res://tests/test_cp53_perf.gd") as GDScript
	var evaluator := load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	var suite: Variant = test_script.new()
	var report := {"fixtures": {}}
	for name in FIXTURES:
		var snapshot: Dictionary = suite.call("_snapshot", name)
		var result: Dictionary = evaluator.call("evaluate", snapshot)
		var rows := _coverage(result)
		report["fixtures"][name] = rows
		print("COVERAGE %s: %d of %d blocks fail, worst area error %.4f, %d overlap pairs" % [
			name, int(rows["failed_blocks"]), int(rows["blocks"]),
			float(rows["worst_area_error"]), int(rows["overlap_pairs"]),
		])
		for row in (rows["failures"] as Array):
			print("  block %s err=%.4f overlaps=%d untyped=%.1f m2 area=%.1f m2" % [
				str((row as Dictionary).get("key", "")),
				float((row as Dictionary).get("area_error_ratio", 0.0)),
				int((row as Dictionary).get("overlaps", 0)),
				float((row as Dictionary).get("untyped_m2", 0.0)),
				float((row as Dictionary).get("area_m2", 0.0)),
			])
	_write(OUT_PATH, report)
	print("PROBE OK -> %s" % OUT_PATH)
	quit(0)


func _coverage(result: Dictionary) -> Dictionary:
	var by_block := {}
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		var key := StringName(str(lot.get("block_key", &"")))
		if not by_block.has(key):
			by_block[key] = []
		(by_block[key] as Array).append(lot)
	var blocks: Array = result.get("blocks", [])
	var failures: Array = []
	var failed := 0
	var worst := 0.0
	var overlap_pairs := 0
	for raw in blocks:
		var row: Dictionary = raw
		var key := StringName(str(row.get("key", &"")))
		var lots: Array = by_block.get(key, [])
		var block := {
			"key": key, "polygon": row.get("polygon", PackedVector2Array()),
			"holes": row.get("holes", []), "alley": bool(row.get("alley", false)),
		}
		var coverage: Dictionary = LotTiler.check_coverage(block, lots)
		var error := float(coverage.get("area_error_ratio", 0.0))
		var overlaps := (coverage.get("overlaps", []) as Array).size()
		worst = maxf(worst, error)
		overlap_pairs += overlaps
		if bool(coverage.get("ok", false)):
			continue
		failed += 1
		var untyped := 0.0
		for raw_piece in (coverage.get("untyped", []) as Array):
			untyped += float((raw_piece as Dictionary).get("area_m2", 0.0))
		failures.append({
			"key": String(key),
			"area_error_ratio": error,
			"overlaps": overlaps,
			"untyped_m2": untyped,
			"area_m2": absf(Geom2D.signed_area(
				FrontageLoop.polygon_of(row.get("polygon", PackedVector2Array()))
			)),
			"lots": lots.size(),
			"alley_half": String(key).contains("/alley_"),
		})
	failures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["area_error_ratio"]) > float(b["area_error_ratio"])
	)
	return {
		"blocks": blocks.size(),
		"failed_blocks": failed,
		"worst_area_error": worst,
		"overlap_pairs": overlap_pairs,
		"failures": failures,
	}


func _write(path: String, report: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("cp53_coverage_probe: cannot write %s" % path)
		return
	file.store_string(JSON.stringify(report, "  "))
	file.close()
