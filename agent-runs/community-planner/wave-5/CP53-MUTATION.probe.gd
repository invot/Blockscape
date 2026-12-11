extends SceneTree
## CP5.3 test-order probe (read-only): does `PlanEvaluator.evaluate(drag, previous)` mutate
## the `previous` result it was handed?
##
## `test_cp53_perf.gd` memoises one cold result per fixture and every test reads it. If an
## incremental pass mutates that result, the assertions that run AFTER it see different data
## and the suite stops being order-independent. This probe copies the cold `mixed_400`
## result, runs the same drag the perf test runs, and reports exactly which field moved.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/CP53-MUTATION.probe.gd

var _eval: Script
var _golden: Script


func _initialize() -> void:
	await process_frame
	_eval = load("res://systems/community/pipeline/PlanEvaluator.gd")
	_golden = load("res://systems/community/pipeline/PlanGolden.gd")
	_run()
	quit(0)


func _run() -> void:
	var suite: Object = (load("res://tests/test_cp53_perf.gd") as GDScript).new()
	for name in ["grid_150", "mixed_400", "courts"]:
		var cold: Dictionary = suite.call("_cold_result", name)
		var copy: Dictionary = cold.duplicate(true)
		print("MUT %s baseline sig=%s blocks=%d lots=%d worst=%.4f" % [
			name, _golden.call("signature", cold), (cold["blocks"] as Array).size(),
			(cold["lots"] as Array).size(), _worst(cold),
		])
		var drag: Dictionary = suite.call("_street_drag", name)
		var override: Dictionary = (drag["overrides"] as Array)[0]
		if StringName(str(override.get("key", &""))) == &"none":
			print("MUT %s no junction to drag (skipped)" % name)
			continue
		var result: Dictionary = _eval.call("evaluate", drag, cold)
		_report(name, "after_incremental", copy, cold)
		var warm: Dictionary = _eval.call("evaluate", drag, result)
		_report(name, "after_warm", copy, cold)
		var fresh: Dictionary = _eval.call("evaluate", drag)
		_report(name, "after_fresh_cold", copy, cold)


func _report(name: String, label: String, copy: Dictionary, cold: Dictionary) -> void:
	var sig_copy: String = _golden.call("signature", copy)
	var sig_now: String = _golden.call("signature", cold)
	var stage_copy: Dictionary = _golden.call("stage_signatures", copy)
	var stage_now: Dictionary = _golden.call("stage_signatures", cold)
	var moved: Array[String] = []
	for stage in (stage_copy as Dictionary).keys():
		if String(stage_copy[stage]) != String(stage_now[stage]):
			moved.append(String(stage))
	print("MUT %s %s sig=%s same=%s first_diff=%s stages_moved=%s worst=%.4f lots=%d" % [
		name, label, sig_now, str(sig_copy == sig_now),
		_golden.call("first_difference", copy, cold), str(moved), _worst(cold),
		(cold["lots"] as Array).size(),
	])


## The Gate 4 worst area error exactly as `test_items_partition_each_blocks_buildable_area`
## measures it: per block, its own items from the result's `lots`.
func _worst(result: Dictionary) -> float:
	var by_block := {}
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		var key := StringName(str(lot.get("block_key", &"")))
		if not by_block.has(key):
			by_block[key] = []
		(by_block[key] as Array).append(lot)
	var worst := 0.0
	for raw in (result.get("blocks", []) as Array):
		var block: Dictionary = raw
		var key := StringName(str(block.get("key", &"")))
		var coverage: Dictionary = LotTiler.check_coverage(block, by_block.get(key, []))
		worst = maxf(worst, float(coverage.get("area_error_ratio", 0.0)))
	return worst
