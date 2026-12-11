extends SceneTree
## CP4.5 follow-up - compact, deterministic, machine-readable reproduction of the two
## kernel findings in `CP4.5.report.md`, for the lanes that own them.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s \
##     res://agent-runs/community-planner/wave-4/evidence/cp45_repro.gd
##
## Writes `cp45_repro.json` next to itself and exits 0: this is a report, not a gate.
## Every number is deterministic (fixed fixture, fixed params, fixed seeds, no clock).
## Each case names the owning lane and what the case proves, so it can be lifted into a
## red test by that lane unchanged.
##
## Finding A (`StreetSynth`, lane P / CP4.2): the grid pattern on the canonical 160 x
## 120 m fixture emits blocking `street_disconnected` once `lot_depth_m` reaches ~22 m,
## for every block length and entry layout tried.
## Finding B (`LotTiler`, lane P / CP1.4): the same fixture at `curving` 18 m / 24 m
## tiles cleanly for some seeds and fails coverage (>0.5 % area error, or overlapping
## lots, or items outside the block) for others.
## Finding C (CP4.5 review-fix, lane P / CP4.2): with `rear_alleys` on, the grid emits
## tiny alley halves (e.g. 489 m2) whose lot row leaves ~22 % of the half untyped and
## overlapping, at 18 m depth; 20 m depth is clean for both alley presets, which is why
## the presets were re-authored to 20 m. The 18 m cases stay here as the red fixture.

const OUT_DIR := "res://agent-runs/community-planner/wave-4/evidence"
const PRESET_LIBRARY_PATH := "res://systems/community/generation/PresetLibrary.gd"
## Loaded in `_initialize`, never preloaded: a `-s` script is compiled before the
## autoload globals exist, and the library's dependency chain names them.
var _library: GDScript = null
const GRID_DEPTHS: Array[float] = [18.0, 20.0, 22.0, 24.0, 26.0, 30.0]
const SEEDS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
const MAX_OVERLAP_REPORTS := 6


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_library = load(PRESET_LIBRARY_PATH) as GDScript
	if _library == null:
		print("REPRO FAIL: %s did not load" % PRESET_LIBRARY_PATH)
		quit(1)
		return
	var cases: Array = []
	for depth in GRID_DEPTHS:
		var params := _params({
			"pattern": &"grid", "block_length_m": 120.0, "lot_width_m": 12.0,
			"lot_depth_m": depth, "curviness": 0.0, "rear_alleys": true,
			"garage": &"rear_alley",
		})
		cases.append(_case(
			"grid_depth_%d" % int(depth),
			"A",
			"street grid connectivity on the canonical fixture",
			params
		))
	for seed_value in SEEDS:
		var params := _params({
			"pattern": &"curving", "block_length_m": 120.0, "lot_width_m": 18.0,
			"lot_depth_m": 24.0, "curviness": 0.35, "greenway": true,
			"seed": seed_value,
		})
		cases.append(_case(
			"curving_seed_%d" % seed_value,
			"B",
			"lot coverage on the canonical fixture for one seed",
			params
		))
	var alley_cases := [
		{"id": "alley_grid_depth_18", "block_length_m": 120.0, "lot_width_m": 12.0, "lot_depth_m": 18.0},
		{"id": "alley_grid_depth_20", "block_length_m": 120.0, "lot_width_m": 12.0, "lot_depth_m": 20.0},
		{"id": "row_streets_depth_18", "block_length_m": 60.0, "lot_width_m": 9.1, "lot_depth_m": 18.0},
		{"id": "row_streets_depth_20", "block_length_m": 60.0, "lot_width_m": 9.1, "lot_depth_m": 20.0},
	]
	for raw in alley_cases:
		var entry: Dictionary = raw
		var params := _params({
			"pattern": &"grid", "block_length_m": float(entry["block_length_m"]),
			"lot_width_m": float(entry["lot_width_m"]), "lot_depth_m": float(entry["lot_depth_m"]),
			"curviness": 0.0, "rear_alleys": true, "garage": &"rear_alley",
		})
		cases.append(_case(
			String(entry["id"]),
			"C",
			"alley half-blocks tile: coverage of a split block on the canonical fixture",
			params
		))
	var failing_a := 0
	var failing_b := 0
	var failing_c := 0
	for case in cases:
		if not bool((case as Dictionary)["coverage_ok"]) or not ((case as Dictionary)["blocking"] as Array).is_empty():
			match String((case as Dictionary)["finding"]):
				"A":
					failing_a += 1
				"B":
					failing_b += 1
				_:
					failing_c += 1
	var payload := {
		"probe": "cp45_repro",
		"engine": String(Engine.get_version_info()["string"]),
		"fixture": {
			"id": "canonical_160x120",
			"boundary": "160 x 120 m rectangle centred on the origin, CCW",
			"entries": [
				{"id": "e1", "edge_index": 0, "t_along_edge": 0.25, "mode": 0},
				{"id": "e2", "edge_index": 2, "t_along_edge": 0.35, "mode": 0},
			],
			"source": "PresetLibrary.canonical_snapshot(params, zones) -> PlanEvaluator.evaluate()",
		},
		"reproduce": "\"$(bash scripts/godot.sh)\" --headless --path . -s res://agent-runs/community-planner/wave-4/evidence/cp45_repro.gd",
		"findings": {
			"A": {
				"owner": "lane P - StreetSynth (grid fill / _finalise)",
				"claim": "blocking street_disconnected above ~22 m lot depth",
				"failing_cases": failing_a,
				"total_cases": GRID_DEPTHS.size(),
			},
			"B": {
				"owner": "lane P - LotTiler coverage invariant",
				"claim": "coverage fails for some seeds of an otherwise clean layout",
				"failing_cases": failing_b,
				"total_cases": SEEDS.size(),
			},
			"C": {
				"owner": "lane P - AlleyCarver split + LotTiler coverage (tiny alley halves)",
				"claim": "an alley half at 18 m depth leaves ~22 % untyped with overlapping lots",
				"failing_cases": failing_c,
				"total_cases": alley_cases.size(),
				"preset_note": "alley_grid and row_streets were re-authored to 20 m depth, which tiles cleanly",
			},
		},
		"cases": cases,
	}
	var path := OUT_DIR + "/cp45_repro.json"
	var file := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.WRITE)
	if file == null:
		print("REPRO FAIL: cannot write %s" % path)
		quit(1)
		return
	file.store_string(JSON.stringify(payload, "  ", true) + "\n")
	file.close()
	print("wrote %s" % path)
	print("finding A failing cases: %d/%d" % [failing_a, GRID_DEPTHS.size()])
	print("finding B failing seeds: %d/%d" % [failing_b, SEEDS.size()])
	print("finding C failing alley cases: %d/%d" % [failing_c, alley_cases.size()])
	for case in cases:
		var row: Dictionary = case
		print("%-20s blocking=%-2d overlap_pairs=%-2d err=%.4f ok=%s" % [
			String(row["id"]), (row["blocking"] as Array).size(), int(row["overlap_pairs"]),
			float(row["area_error_ratio"]), str(row["coverage_ok"]),
		])
	quit(0)


func _params(overrides: Dictionary) -> Dictionary:
	var params := PlanParams.default_dict()
	for key in overrides.keys():
		params[String(key)] = overrides[key]
	return PlanParams.from_dict(params).to_dict()


## Plain JSON: StringName becomes String, a Vector3 becomes [x, y, z].
func _json_params(params: Dictionary) -> Dictionary:
	var out := {}
	for key in params.keys():
		var value: Variant = params[key]
		if value is Vector3:
			var vector: Vector3 = value
			out[String(key)] = [vector.x, vector.y, vector.z]
		elif value is StringName:
			out[String(key)] = String(value)
		else:
			out[String(key)] = value
	return out


func _case(id: String, finding: String, what: String, params: Dictionary) -> Dictionary:
	var snapshot: Dictionary = _library.call("canonical_snapshot", params, [])
	var result := PlanEvaluator.evaluate(snapshot)
	var blocking: Array = []
	for raw in result["issues"] as Array:
		var issue: Dictionary = raw
		if StringName(issue.get("severity", &"")) == &"blocking":
			blocking.append({
				"code": String(issue.get("code", &"")),
				"severity": String(issue.get("severity", &"")),
				"reason": String(issue.get("reason", "")),
			})
	var by_block := {}
	for raw in result["lots"] as Array:
		var lot: Dictionary = raw
		var block_key := StringName(lot.get("block_key", &""))
		if not by_block.has(block_key):
			by_block[block_key] = []
		by_block[block_key].append(lot)
	var worst_err := 0.0
	var overlap_pairs := 0
	var untyped := 0
	var outside := 0
	var failures: Array = []
	for raw in result["blocks"] as Array:
		var block: Dictionary = raw
		var rows: Array = by_block.get(StringName(block.get("key", &"")), [])
		var coverage := LotTiler.check_coverage(block, rows)
		worst_err = maxf(worst_err, float(coverage["area_error_ratio"]))
		overlap_pairs += (coverage["overlaps"] as Array).size()
		untyped += (coverage["untyped"] as Array).size()
		outside += (coverage["outside"] as Array).size()
		if not bool(coverage["ok"]) and failures.size() < MAX_OVERLAP_REPORTS:
			var overlaps: Array = []
			for raw_overlap in coverage["overlaps"] as Array:
				overlaps.append({
					"a": int((raw_overlap as Dictionary).get("a", -1)),
					"b": int((raw_overlap as Dictionary).get("b", -1)),
					"area_m2": snappedf(float((raw_overlap as Dictionary).get("area_m2", 0.0)), 0.001),
				})
			failures.append({
				"block": String(block.get("key", &"")),
				"lots": rows.size(),
				"area_error_ratio": snappedf(float(coverage["area_error_ratio"]), 0.000001),
				"untyped_patched": (coverage["untyped"] as Array).size(),
				"outside": (coverage["outside"] as Array).size(),
				"overlaps": overlaps,
			})
	return {
		"id": id,
		"finding": finding,
		"what": what,
		"params": _json_params(params),
		"blocks": (result["blocks"] as Array).size(),
		"lots": (result["lots"] as Array).size(),
		"blocking": blocking,
		"coverage_ok": failures.is_empty() and untyped == 0 and outside == 0,
		"area_error_ratio": snappedf(worst_err, 0.000001),
		"overlap_pairs": overlap_pairs,
		"coverage_failures": failures,
	}
