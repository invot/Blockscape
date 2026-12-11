extends SceneTree
## CP55-LAND-MATRIX - read-only land-geometry diagnostic for the CP5.5 seeded fuzz.
##
## Reuses `tests/test_cp55_invariants.gd` itself (its `_case_plan()` builder, its
## `_snapshot()` and the shipped oracles `_land_failures()` / `_overlap_failures()`), so
## this runner cannot drift from the suite it diagnoses. Nothing is edited: the test file,
## the production kernels and the saved data are only read.
##
## Differences from the full invariant test, on purpose:
##   * ONE `PlanEvaluator.evaluate()` per case (the suite evaluates twice for determinism);
##   * only the four land-geometry checks (coverage, overlaps, outside, untyped/uncovered);
##     crossing, junctions, access, garages and determinism stay in the suite;
##   * every failure is printed, not the first 8;
##   * every distinct (seed, pattern, alleys) that failed is printed once as a FIXTURE
##     line, with the exact command that replays just that case.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd
##
## Replay one fixture (the arguments a FIXTURE line prints):
##   ... -s res://agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd \
##       -- case=17 pattern=mixed alleys=1
##
## Exit 0 = no land-geometry failure; 1 = failures (a finding, not a crash); 2 = bad input.

const SUITE_PATH := "res://tests/test_cp55_invariants.gd"
const RUNNER_PATH := "res://agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd"
## The fixture is the test file plus every production kernel the evaluation runs through.
## A fingerprint before the run pins what these numbers belong to.
const FINGERPRINT_PATHS: Array[String] = [
	SUITE_PATH,
	"res://systems/community/pipeline/PlanEvaluator.gd",
	"res://systems/community/generation/StreetSynth.gd",
	"res://systems/community/generation/BlockExtractor.gd",
	"res://systems/community/generation/LotTiler.gd",
	"res://systems/community/generation/AlleyCarver.gd",
	"res://systems/community/geometry/ArcEdgeMath.gd",
	"res://core/Geom2D.gd",
]
const CHECKS: Array[String] = ["coverage", "overlaps", "outside", "untyped"]


func _initialize() -> void:
	# Same one-frame delay as tests/run_tests.gd: autoloads live at /root and the
	# evaluation paths read them lazily.
	await process_frame
	_print_fingerprint()

	var script := load(SUITE_PATH) as GDScript
	if script == null or not script.can_instantiate():
		push_error("land_matrix: cannot load %s" % SUITE_PATH)
		quit(2)
		return
	var constants := script.get_script_constant_map()
	var patterns: Array = constants.get("PATTERNS", [])
	var boundaries := int(constants.get("FUZZ_BOUNDARIES", 0))
	var fuzz_seed := int(constants.get("FUZZ_SEED", 0))
	if patterns.is_empty() or boundaries <= 0:
		push_error("land_matrix: %s no longer exposes PATTERNS/FUZZ_BOUNDARIES" % SUITE_PATH)
		quit(2)
		return

	var replay := _parse_args()
	if bool(replay.get("invalid", false)):
		quit(2)
		return
	var suite: Object = script.new()
	var totals := {&"coverage": 0, &"overlaps": 0, &"outside": 0, &"untyped": 0}
	var fixtures: Dictionary = {}
	var cases := 0
	var started := Time.get_ticks_msec()

	for index in boundaries:
		for raw_pattern in patterns:
			var pattern := StringName(str(raw_pattern))
			for alleys in [false, true]:
				if not replay.is_empty():
					if int(replay.get("case", index)) != index \
							or StringName(str(replay.get("pattern", pattern))) != pattern \
							or bool(replay.get("alleys", alleys)) != bool(alleys):
						continue
				var plan: CommunityPlan = suite.call("_case_plan", index, pattern, bool(alleys))
				var result: Dictionary = PlanEvaluator.evaluate(suite.call("_snapshot", plan))
				cases += 1
				var land: Dictionary = suite.call("_land_failures", result)
				var found: Array[String] = []
				for cat in CHECKS:
					for row in land[cat] as Array:
						found.append("%s %s" % [cat, str(row)])
				# The standalone lot overlap sweep is the second oracle the suite also runs.
				for row in suite.call("_overlap_failures", result.get("lots", [])) as Array:
					found.append("overlaps %s" % str(row))
				if found.is_empty():
					continue
				var cats: Array[String] = []
				for row in found:
					var cat := row.get_slice(" ", 0)
					totals[StringName(cat)] = int(totals[StringName(cat)]) + 1
					if not cats.has(cat):
						cats.append(cat)
				var head := "index=%d seed=%d rng_seed=%d pattern=%s alleys=%d" % [
					index, index, fuzz_seed + index * 7919, str(pattern), 1 if alleys else 0,
				]
				for row in found:
					print("FAIL %s %s :: %s" % [row.get_slice(" ", 0), head, row])
				var key := "%d|%s|%d" % [index, str(pattern), 1 if alleys else 0]
				if not fixtures.has(key):
					fixtures[key] = {
						"index": index,
						"pattern": str(pattern),
						"alleys": 1 if alleys else 0,
						"head": head,
						"cats": cats,
						"failures": 0,
					}
				var fixture: Dictionary = fixtures[key]
				fixture["failures"] = int(fixture["failures"]) + found.size()
				fixtures[key] = fixture

	var elapsed := Time.get_ticks_msec() - started
	# Compact, replayable fixture list: one line per distinct (seed, pattern, alleys).
	var keys: Array = fixtures.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		return _fixture_order(fixtures[a]) < _fixture_order(fixtures[b]))
	for key in keys:
		var fixture: Dictionary = fixtures[key]
		var replay_args := "case=%d pattern=%s alleys=%d" % [
			int(fixture["index"]), str(fixture["pattern"]), int(fixture["alleys"]),
		]
		print("FIXTURE %s checks=%s failures=%d replay=\"%s\"" % [
			str(fixture["head"]), ",".join(fixture["cats"]),
			int(fixture["failures"]), replay_args,
		])
		print("  REPLAY %s" % _replay_command(replay_args))
	print("SUMMARY %s cases=%d fixtures=%d elapsed_ms=%d" % [
		" ".join(CHECKS.map(func(c: String) -> String: return "%s=%d" % [c, int(totals[StringName(c)])])),
		cases, fixtures.size(), elapsed,
	])
	var failures := 0
	for cat in CHECKS:
		failures += int(totals[StringName(cat)])
	quit(0 if failures == 0 else 1)


func _fixture_order(fixture: Dictionary) -> String:
	return "%06d|%s|%d" % [int(fixture["index"]), str(fixture["pattern"]), int(fixture["alleys"])]


func _replay_command(replay: String) -> String:
	return "\"$(bash scripts/godot.sh)\" --headless --path . -s %s -- %s" % [RUNNER_PATH, replay]


## No arguments = every case. Otherwise all three of case=/pattern=/alleys= are required,
## so a replay can never silently widen or narrow the run.
func _parse_args() -> Dictionary:
	var out: Dictionary = {}
	for raw in OS.get_cmdline_user_args():
		var arg := str(raw)
		if not arg.contains("="):
			continue
		var key := arg.get_slice("=", 0)
		var value := arg.get_slice("=", 1)
		match key:
			"case":
				out["case"] = int(value)
			"pattern":
				out["pattern"] = value
			"alleys":
				out["alleys"] = value == "1" or value.to_lower() == "true"
	if out.is_empty():
		return out
	if not out.has("case") or not out.has("pattern") or not out.has("alleys"):
		push_error("land_matrix: replay needs all of case=, pattern=, alleys= (got %s)" % str(out))
		out["invalid"] = true
	return out


func _print_fingerprint() -> void:
	for path in FINGERPRINT_PATHS:
		var hash := FileAccess.get_md5(path)
		print("FP %s md5=%s" % [path, hash if not hash.is_empty() else "missing"])
	print("FP runner=%s" % RUNNER_PATH.get_file())
