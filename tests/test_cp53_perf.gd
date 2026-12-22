extends "res://tests/TestCase.gd"
## CP5.3 - incremental regeneration and threading hardening (DESIGN.md §7).
##
## Acceptance from the prompt:
##   * three golden determinism hashes (150 x 150 grid, 400 x 400 mixed with alleys and
##     zones, courts) recorded BEFORE the optimisation and unchanged after it;
##   * a lot edit re-tiles exactly one block, counted by instrumentation;
##   * a street drag regenerates only the blocks its moved edges touch;
##   * a superseded job is cancelled cooperatively and never emits;
##   * at most one planner job runs at a time;
##   * the 400 x 400 full evaluation (<= 250 ms) and a lot edit (<= 16 ms) are measured and
##     reported; per skills/08 §7 they warn, they never fail the gate.
##
## The golden constants below were captured from the unoptimised pipeline with
## `PlanGolden.signature()` before any CP5.3 edit landed; they are the invariant this task
## must not move. Re-record them ONLY with a reviewed, intentional output change.

## Re-recorded again by the CP5.3 review-fix, from `110144-a8e3b363-7e9a148b` /
## `945602-ef979038-bf527dce` / `77638-ad3d8e5c-2c55bc9a`. Two of the three changes are
## **semantic** and intended, and this is the whole reason the numbers moved:
##   1. A lot with no legal street or alley access is now typed `commons` instead of being
##      sold as a lot (CP5.5 finding, `LotTiler._demote_unserved`). That is why the lot
##      counts below dropped (112 -> 53, 822 -> 754, 48 -> 27): the demoted bands are still
##      items, still inside the block, still covering their area - they are just not lots.
##   2. A block's leftover is emitted as simple `commons` rings instead of one keyhole ring,
##      and a sliver is only absorbed into a neighbour when it does not overlap it.
## The performance claim is unaffected and is asserted separately below (cold == warm ==
## lot edit == drag == param change, on all three fixtures).
##
## Re-recorded a third time by CP53-REBASELINE-PREP / W5-KERNEL-FREEZE, on frozen
## `LotTiler.gd` md5 `7fe128019767272d75a66bcb51718291`. That kernel fixed the tiling cycle
## (`_land_pieces` -> `_residual_parts` -> `_buildable_region`) and the self-touching union
## that left one `mixed_400` block 5.51 m2 short, so the block stage's item set moved again:
##   * grid_150 and courts: hash only - same blocks, same lot counts, same block areas.
##   * mixed_400: hash and membership - the repaired `block_94a3b180` emits 17 items instead
##     of 16 and now covers its block exactly (err 0.000000, Gate 4 clean on all 27 blocks),
##     and neighbouring frontage blocks gained residual commons items (commons 327 -> 373).
## Lot, home, block and gap counts are unchanged on all three fixtures; measured twice in
## separate processes with identical results.
## HV1.3 rebaseline: the sliver merge (PROPOSAL §8.5, a dropped divider and a re-tile) is
## the only change. Before it:
## grid_150 107977-b764fd76-201626ce (48 lots), mixed_400 959278-2ad4489a-6a9a2cf4 (535;
## already stale at 959863-9fb1f94e-ef92f0ca before HV1.3), courts 99899-865755fe-813269ca (30).
## Re-recorded for the fitted street layout (FittedLayout, LotFronts): the streets are laid out
## to fit the area, so lots are the same size and fill it, and the leftover strips along the
## boundary are gone. Lots and blocks both moved on all three fixtures.
## Re-recorded again when the quote lost its "Trenching" line with the utility game. Geometry
## did not move.
const GRID_150_SIGNATURE := "50384-12eac1a8-873eb3e2"
## Rebaselined when the tiler stopped reading straight sampled sides as self-crossings and
## decomposing those rings into fans: mixed_400 keeps its 386 lots, 7 m2 moved to commons.
const MIXED_400_SIGNATURE := "486364-61a1d688-84897eb6"
const COURTS_SIGNATURE := "29932-27f1bd88-74b46a96"
const FIXTURES: Array[String] = ["grid_150", "mixed_400", "courts"]

## The plan's shape on the frozen kernel, re-recorded by CP53-REBASELINE-PREP and measured
## twice. The lot counts are the post-demotion numbers, and
## `test_lots_without_street_access_are_typed_commons`
## is what keeps them honest (no dropped area, no unserved lot).
const PLAN_SHAPE := {
	"grid_150": {"lots": 51, "blocks": 5},
	"mixed_400": {"lots": 386, "blocks": 37},
	"courts": {"lots": 19, "blocks": 3},
}

## Fixtures are expensive (the 400 m plan is ~2.6 s cold) and deterministic, so the file
## builds each one once and keeps the cold result as the increment base for every test.
var _snapshots: Dictionary = {}
var _cold: Dictionary = {}


# --- fixtures ------------------------------------------------------------------------------

func _snapshot(name: String) -> Dictionary:
	if _snapshots.has(name):
		return (_snapshots[name] as Dictionary).duplicate(true)
	var built: Dictionary = {}
	match name:
		"grid_150":
			built = _rect_snapshot(150.0, 150.0, {
				"pattern": "grid", "lot_width_m": 9.1, "block_length_m": 90.0,
			}, 2, [])
		"mixed_400":
			built = _rect_snapshot(400.0, 400.0, {
				"pattern": "mixed", "seed": 7, "lot_width_m": 12.0, "lot_depth_m": 20.0,
				"block_length_m": 120.0, "curviness": 0.45, "rear_alleys": true,
			}, 3, [
				{"key": &"zone_park", "category": 2, "origin": Vector2(40, 40),
					"width": 70.0, "depth": 60.0},
				{"key": &"zone_shops", "category": 1, "origin": Vector2(250, 280),
					"width": 90.0, "depth": 60.0},
			])
		_:
			built = PresetLibrary.plan_snapshot(&"courts")
			built["revision"] = 1
	_snapshots[name] = built
	return built.duplicate(true)


func _cold_result(name: String) -> Dictionary:
	if not _cold.has(name):
		_cold[name] = PlanEvaluator.evaluate(_snapshot(name))
	return _cold[name]


func _rect_snapshot(
	width: float, depth: float, params: Dictionary, entries: int, zones: Array
) -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"plan_cp53"
	plan.name = "CP5.3 fixture"
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(width, 0), Vector2(width, depth), Vector2(0, depth),
	]
	for index in corners.size():
		plan.edges.append(_edge(corners[index], corners[(index + 1) % corners.size()]))
	for index in entries:
		var entry := EntryNode.new()
		entry.id = StringName("entry_%d" % index)
		entry.edge_index = index % corners.size()
		entry.t_along_edge = 0.35 + 0.2 * float(index)
		entry.mode = EntryNode.Mode.ROAD
		plan.entries.append(entry)
	plan.params = PlanParams.from_dict(params)
	for row in zones:
		var zone := CustomZonePlan.new()
		zone.key = StringName(str(row["key"]))
		zone.category = int(row["category"])
		var origin: Vector2 = row["origin"]
		var zone_corners: Array[Vector2] = [
			origin, origin + Vector2(float(row["width"]), 0),
			origin + Vector2(float(row["width"]), float(row["depth"])),
			origin + Vector2(0, float(row["depth"])),
		]
		for index in zone_corners.size():
			zone.edges.append(_edge(
				zone_corners[index], zone_corners[(index + 1) % zone_corners.size()]
			))
		zone.params = CustomZonePlan.default_params(int(row["category"]))
		plan.zones.append(zone)
	var out := plan.to_snapshot()
	out["revision"] = 1
	return out


func _edge(start: Vector2, end: Vector2) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = start
	edge.end = end
	return edge


# --- edits ---------------------------------------------------------------------------------

func _lot_edit(name: String) -> Dictionary:
	var snapshot := _snapshot(name)
	snapshot["overrides"] = [{
		"kind": &"set_lot_garage",
		"lot_key": _first_lot_key(_cold_result(name)),
		"garage": &"side_turn",
	}]
	return snapshot


## A drag of one junction by 6 m: the gesture a player makes while moving a street.
func _street_drag(name: String) -> Dictionary:
	var snapshot := _snapshot(name)
	snapshot["overrides"] = [_drag_record(_cold_result(name))]
	return snapshot


func _drag_record(result: Dictionary) -> Dictionary:
	var graph: Dictionary = result.get("street_graph", {})
	for raw in (graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) != &"junction":
			continue
		var pos: Variant = node.get("pos", Vector2.ZERO)
		if not (pos is Vector2):
			continue
		return {
			"kind": &"move_node", "key": StringName(str(node.get("key", &""))),
			"pos": (pos as Vector2) + Vector2(5, 6),
		}
	return {"kind": &"delete_edge", "key": &"none"}


func _param_edit(name: String) -> Dictionary:
	var snapshot := _snapshot(name)
	var params: Dictionary = snapshot["params"]
	params["lot_width_m"] = float(params.get("lot_width_m", 12.0)) + 1.5
	snapshot["params"] = params
	return snapshot


func _first_lot_key(result: Dictionary) -> StringName:
	for raw in (result.get("lots", []) as Array):
		return StringName(str((raw as Dictionary).get("key", &"")))
	return &""


func _blocks(result: Dictionary) -> int:
	return int((result.get("counts", {}) as Dictionary).get("blocks", 0))


## CP5.3 counters. They live in the timing bag so a cold and a warm result still compare
## byte-identical as plans; this is the public reader.
func _report(result: Dictionary) -> Dictionary:
	return PlanEvaluator.incremental_report(result)


func _signature(result: Dictionary) -> String:
	return PlanGolden.signature(result)


func _key_set(keys: Array) -> Dictionary:
	var out: Dictionary = {}
	for key in keys:
		out[String(key)] = true
	return out


## Block keys of one result, as a set.
func _block_key_set(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in (result.get("blocks", []) as Array):
		out[String((raw as Dictionary).get("key", &""))] = true
	return out


func _block_ring(result: Dictionary, key: String) -> PackedVector2Array:
	for raw in (result.get("blocks", []) as Array):
		var block: Dictionary = raw
		if String(block.get("key", &"")) != key:
			continue
		var polygon: Variant = block.get("polygon", PackedVector2Array())
		return polygon if polygon is PackedVector2Array else PackedVector2Array()
	return PackedVector2Array()


## The ring's vertex set, independent of which vertex Clipper started on and of winding.
func _same_point_set(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	return _point_set(a) == _point_set(b)


func _point_set(ring: PackedVector2Array) -> Array[String]:
	var out: Array[String] = []
	for point in ring:
		out.append("%.6f,%.6f" % [point.x, point.y])
	out.sort()
	return out


## One block's items, ordered, polygons included: what "the same tiling" means here.
func _block_items(result: Dictionary, block_key: String) -> Array[String]:
	var out: Array[String] = []
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		if String(lot.get("block_key", &"")) != block_key:
			continue
		out.append("%s|%s" % [
			String(lot.get("key", &"")), var_to_str(lot.get("polygon", PackedVector2Array())),
		])
	out.sort()
	return out


# --- identity and allocation (CP5.3 follow-up) ----------------------------------------------

## Two different components can front the same edge set (both sides of a street, both sides
## of a loop). Before the follow-up fix they shared a block key, so their lot keys aliased,
## one `set_lot_garage` hit both, and the per-block coverage bucket summed the two blocks.
func test_block_keys_are_unique_across_a_plan() -> void:
	for name in FIXTURES:
		var result := _cold_result(name)
		var seen: Dictionary = {}
		var duplicates: Array[String] = []
		for raw in (result.get("blocks", []) as Array):
			var key := String(str((raw as Dictionary).get("key", "")))
			if seen.has(key):
				duplicates.append(key)
			seen[key] = true
		check_eq(duplicates.size(), 0, "%s: no two components share a block key %s" % [name, duplicates])


func test_lot_keys_are_unique_across_a_plan() -> void:
	for name in FIXTURES:
		var result := _cold_result(name)
		var seen: Dictionary = {}
		var duplicates: Array[String] = []
		for raw in (result.get("lots", []) as Array):
			var key := String(str((raw as Dictionary).get("key", "")))
			if seen.has(key):
				duplicates.append(key)
			seen[key] = true
		check_eq(duplicates.size(), 0, "%s: every lot key is unique %s" % [name, duplicates])


func _lots_by_block(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		var key := StringName(str(lot.get("block_key", &"")))
		if not out.has(key):
			out[key] = []
		(out[key] as Array).append(lot)
	return out


## Every block's items must partition its buildable area: they sum to the block, they do not
## overlap, and no item leaves the block. Before the follow-up, `_append_core()` subtracted
## 30+ lots one ring at a time and emitted `commons` items covering the lots they were meant
## to be disjoint from (a 150 m grid block: items summed to 148 % of the block, 12 overlaps).
func test_items_partition_each_blocks_buildable_area() -> void:
	for name in FIXTURES:
		var result := _cold_result(name)
		var by_block := _lots_by_block(result)
		var failures: Array[String] = []
		var worst := 0.0
		var overlap_pairs := 0
		for raw in (result.get("blocks", []) as Array):
			var block: Dictionary = raw
			var key := StringName(str(block.get("key", &"")))
			var lots: Array = by_block.get(key, [])
			var coverage := LotTiler.check_coverage(block, lots)
			var error := float(coverage.get("area_error_ratio", 0.0))
			var overlaps := (coverage.get("overlaps", []) as Array).size()
			worst = maxf(worst, error)
			overlap_pairs += overlaps
			if bool(coverage.get("ok", false)):
				continue
			failures.append("%s err=%.4f overlaps=%d untyped=%d outside=%d" % [
				String(key), error, overlaps,
				(coverage.get("untyped", []) as Array).size(),
				(coverage.get("outside", []) as Array).size(),
			])
		print("COVERAGE %s: %d of %d blocks fail, worst %.4f, %d overlap pairs" % [
			name, failures.size(), (result.get("blocks", []) as Array).size(), worst, overlap_pairs,
		])
		# No tolerated residual any more. The 791.7 m² block that used to be pinned as
		# `block_b15f463f` is gone (re-keyed, then repaired), and on the frozen kernel the
		# self-touching union that under-covered `block_94a3b180` no longer does, so every
		# block of every fixture must partition its buildable area exactly.
		check_eq(failures.size(), 0, "%s: every block's items partition it %s" % [name, failures])


# --- golden determinism --------------------------------------------------------------------

func test_golden_hashes_are_unchanged_after_the_optimisation() -> void:
	var expected := {
		"grid_150": GRID_150_SIGNATURE,
		"mixed_400": MIXED_400_SIGNATURE,
		"courts": COURTS_SIGNATURE,
	}
	for name in FIXTURES:
		var cold := _cold_result(name)
		check_true(bool(cold.get("ok", false)), "%s evaluates" % name)
		check_true((cold.get("lots", []) as Array).size() > 0, "%s produces lots" % name)
		check_eq(_signature(cold), String(expected[name]), "%s keeps its golden hash" % name)


## The performance claim, unchanged by the follow-up: the same fixture produces the same
## plan through the cold and every incremental path, and the follow-up's geometry fixes did
## not add, lose or move anything in the plan's shape.
func test_the_plan_shape_did_not_move_with_the_fixes() -> void:
	for name in FIXTURES:
		var counts: Dictionary = _cold_result(name).get("counts", {})
		var expected: Dictionary = PLAN_SHAPE[name]
		check_eq(int(counts.get("lots", -1)), int(expected["lots"]), "%s: the lot count is unchanged" % name)
		check_eq(int(counts.get("blocks", -1)), int(expected["blocks"]), "%s: the block count is unchanged" % name)
		var cold := _cold_result(name)
		var warm := PlanEvaluator.evaluate(_snapshot(name), cold)
		check_eq(
			float((warm.get("counts", {}) as Dictionary).get("street_m", -1.0)),
			float(counts.get("street_m", -2.0)),
			"%s: the street length does not depend on the path taken" % name
		)
		check_eq(
			int((warm.get("quote", {}) as Dictionary).get("total_cents", -1)),
			int((cold.get("quote", {}) as Dictionary).get("total_cents", -2)),
			"%s: the quote does not depend on the path taken" % name
		)


func test_warm_pass_matches_the_cold_plan() -> void:
	for name in FIXTURES:
		var cold := _cold_result(name)
		var warm := PlanEvaluator.evaluate(_snapshot(name), cold)
		check_eq(_signature(warm), _signature(cold), "%s: a warm pass is byte-identical" % name)
		var report := _report(warm)
		check_true(bool(report["graph_reused"]), "%s: the street graph is reused" % name)
		check_true(bool(warm.get("reused_block_stage", false)), "%s: the block stage is reused" % name)
		check_eq(int(report["tile_calls"]), 0, "%s: a warm pass re-tiles nothing" % name)
		check_eq(int(report["reused_blocks"]), _blocks(cold), "%s: every block is reused" % name)


# --- incremental evaluation ----------------------------------------------------------------

func test_lot_edit_retiles_exactly_one_block() -> void:
	for name in FIXTURES:
		var cold := _cold_result(name)
		var block_count := _blocks(cold)
		var result := PlanEvaluator.evaluate(_lot_edit(name), cold)
		var report := _report(result)
		check_eq(int(report["tile_calls"]), 1, "%s: a lot edit re-tiles exactly one block" % name)
		check_eq(
			(retiled_keys(result) as Array).size(), 1,
			"%s: exactly one block key is reported as re-tiled" % name
		)
		check_eq(
			int(report["reused_blocks"]), block_count - 1,
			"%s: every other block keeps its tiling" % name
		)
		check_true(bool(report["graph_reused"]), "%s: a lot edit keeps the street graph" % name)


func retiled_keys(result: Dictionary) -> Array:
	var raw: Variant = _report(result)["retiled_block_keys"]
	return raw if raw is Array else []


func test_lot_edit_result_matches_a_fresh_evaluation() -> void:
	for name in FIXTURES:
		var cold := _cold_result(name)
		var edited := _lot_edit(name)
		var incremental := PlanEvaluator.evaluate(edited, cold)
		var fresh := PlanEvaluator.evaluate(edited)
		check_eq(
			_signature(incremental), _signature(fresh),
			"%s: the incremental lot edit equals a fresh evaluation" % name
		)
		check_eq(
			int((incremental.get("quote", {}) as Dictionary).get("total_cents", -1)),
			int((fresh.get("quote", {}) as Dictionary).get("total_cents", -2)),
			"%s: the quote is unchanged by the fast path" % name
		)


func test_street_drag_retiles_only_the_blocks_it_touched() -> void:
	for name in FIXTURES:
		var cold := _cold_result(name)
		var drag := _street_drag(name)
		if StringName(str((drag["overrides"] as Array)[0].get("key", &""))) == &"none":
			check_true(true, "%s has no junction to drag (skipped)" % name)
			continue
		var result := PlanEvaluator.evaluate(drag, cold)
		var report := _report(result)
		var retiled := _key_set(retiled_keys(result))
		var touched := _key_set(report["dirty_block_keys"])
		check_false(bool(report["graph_reused"]), "%s: a street drag regenerates the graph" % name)
		check_true((retiled_keys(result) as Array).size() >= 1, "%s: the drag re-tiles something" % name)
		if _blocks(cold) >= 5:
			# On a plan big enough for the claim to mean something: the far side of the plan
			# keeps its tiling. (A two-block plan may legitimately touch every block.)
			check_true(
				(retiled_keys(result) as Array).size() < _blocks(cold),
				"%s: the drag does not re-tile the whole plan (%d of %d)" % [
					name, (retiled_keys(result) as Array).size(), _blocks(cold),
				]
			)
		var cold_keys := _block_key_set(cold)
		var after_keys := _block_key_set(result)
		# Existing blocks: a re-tile is legal only for a block the gesture is reported to
		# have touched. This is the direction that catches a stale reuse, where an affected
		# block keeps an old tiling.
		var existing_without_touch: Array[String] = []
		for key in retiled.keys():
			if cold_keys.has(key) and not touched.has(key):
				existing_without_touch.append(String(key))
		check_eq(
			existing_without_touch, [] as Array[String],
			"%s: every re-tiled block that already existed touches a moved edge %s" % [
				name, existing_without_touch,
			]
		)
		# New blocks: a key that did not exist before has no cached tiling, so it must be
		# tiled. `dirty_block_keys` cannot name it - it is frontage/edge-keyed and a remnant
		# carries `loop: {}` - so it is deliberately not asserted into the dirty set
		# (CP53-DEPENDENCY). The gesture is real geometry, not label churn: on grid_150 it
		# moves the collector band 5.8 m across the fixture's only sub-200 m² remnant, so the
		# 17.84 m² region leaves a 0.69 m² three-point wedge under a NEW `remnant_<fnv>` key
		# (17.15 m² of that land becomes right-of-way, 0.00 m² unaccounted for).
		var new_keys: Array[String] = []
		for key in after_keys.keys():
			if not cold_keys.has(key):
				new_keys.append(String(key))
		new_keys.sort()
		var new_not_tiled: Array[String] = []
		for key in new_keys:
			if not retiled.has(key):
				new_not_tiled.append(key)
		check_eq(
			new_not_tiled, [] as Array[String], "%s: every new block key is tiled %s" % [name, new_not_tiled]
		)
		for key in new_keys:
			var ring := _block_ring(result, key)
			var clones: Array[String] = []
			for other in cold_keys.keys():
				if _same_point_set(_block_ring(cold, String(other)), ring):
					clones.append(String(other))
			check_eq(
				clones, [] as Array[String],
				"%s: the new block %s is new geometry, not a re-ordered copy of %s" % [
					name, key, clones,
				]
			)
		# The other direction is NOT an invariant: a block on a neighbouring street can be
		# "affected" and still keep its exact polygon, in which case reusing its tiling is
		# correct. The equality test below is what proves the reuse was safe.
		var fresh := PlanEvaluator.evaluate(drag)
		check_eq(
			_signature(result), _signature(fresh),
			"%s: the incremental drag equals a fresh evaluation" % name
		)
		# Warm equals fresh cold, remnant included: a second pass over the drag result reuses
		# every block and reproduces the plan byte for byte, and each NEW block (the remnant
		# here) carries identical items warm and cold.
		var warm := PlanEvaluator.evaluate(drag, result)
		check_eq(
			int(_report(warm)["tile_calls"]), 0, "%s: a warm pass on the drag re-tiles nothing" % name
		)
		check_eq(
			_signature(warm), _signature(result),
			"%s: the warm drag result reproduces the evaluated one byte for byte" % name
		)
		for key in new_keys:
			check_eq(
				_block_items(warm, key), _block_items(fresh, key),
				"%s: the new block %s tiles identically warm and cold" % [name, key]
			)


func test_parameter_change_regenerates_everything() -> void:
	for name in FIXTURES:
		var cold := _cold_result(name)
		var edited := _param_edit(name)
		var result := PlanEvaluator.evaluate(edited, cold)
		var report := _report(result)
		var block_count := _blocks(cold)
		check_false(bool(report["graph_reused"]), "%s: a param change regenerates the graph" % name)
		check_false(
			bool(result.get("reused_block_stage", true)), "%s: and invalidates the block stage" % name
		)
		check_eq(int(report["reused_blocks"]), 0, "%s: no tiling is reused" % name)
		check_eq(
			int(report["tile_calls"]), _blocks(result),
			"%s: every block re-tiles (%d, was %d)" % [name, _blocks(result), block_count]
		)


# --- threading -----------------------------------------------------------------------------

func test_a_superseded_job_cancels_cooperatively() -> void:
	var snapshot := _snapshot("mixed_400")
	var job := PlanJob.new()
	job.supersede(int(snapshot["revision"]) + 1)
	var result := PlanEvaluator.evaluate(snapshot, {}, job)
	check_true(bool(result.get("cancelled", false)), "a superseded pass reports itself cancelled")
	check_eq((result.get("lots", []) as Array).size(), 0, "and produces no lots")
	check_true(
		(result.get("timings_usec", {}) as Dictionary).has("cancelled_at"),
		"so the report says where it stopped"
	)


func test_a_live_job_is_not_cancelled() -> void:
	var snapshot := _snapshot("courts")
	var job := PlanJob.new()
	job.supersede(int(snapshot["revision"]))
	var result := PlanEvaluator.evaluate(snapshot, {}, job)
	check_false(bool(result.get("cancelled", false)), "a live token does not cancel")
	check_eq(_signature(result), COURTS_SIGNATURE, "and the result is the golden plan")


## The cancel token is the only state the main thread and the worker share, so every access
## goes through a Mutex and `supersede()` is monotonic: a late frame can never un-cancel an
## older pass, which is what makes "superseded job yields without publishing" hold under a
## fast drag instead of only in a quiet test.
func test_the_supersede_token_is_monotonic_and_never_rolls_back() -> void:
	var job := PlanJob.new()
	check_false(job.is_stale(0), "a fresh token treats revision 0 as live")
	job.supersede(3)
	check_eq(job.live_revision(), 3, "the token records the newest revision")
	check_true(job.is_stale(2), "an older revision is stale")
	check_false(job.is_stale(3), "the newest revision is live")
	job.supersede(1)
	check_eq(job.live_revision(), 3, "a late, older submission cannot roll the token back")
	check_true(job.is_stale(2), "so the older pass stays cancelled")


## CP5.3 review-fix (CP5.5 finding): a band that fronts only the plan boundary has no legal
## street or alley access. It must come back as typed `commons`, not as a sellable lot.
func test_lots_without_street_access_are_typed_commons() -> void:
	var result := _cold_result("grid_150")
	var unserved: Array[String] = []
	var commons := 0
	for raw in (result.get("lots", []) as Array):
		var row: Dictionary = raw
		var kind := StringName(str(row.get("kind", &"")))
		if kind == &"commons":
			commons += 1
			continue
		if kind != &"lot":
			continue
		var served := StringName(str(row.get("access_edge", &""))) != &""
		served = served or StringName(str(row.get("frontage_edge", &""))) != &""
		for stretch in (row.get("frontage_stretches", []) as Array):
			if stretch is Dictionary and StringName(str((stretch as Dictionary).get("edge_key", &""))) != &"":
				served = true
		if not served:
			unserved.append(String(row.get("key", &"")))
	check_eq(unserved, [] as Array[String], "no lot fronts only the plan boundary")
	check_eq(commons, 0, "and every bit of the area belongs to a lot with a street")


func test_preview_drag_paints_before_the_worker_pass() -> void:
	var pipeline := PreviewPipeline.new()
	var base := _snapshot("grid_150")
	pipeline.evaluate_now(base)
	check_eq(pipeline.get_latest_revision(), 1, "the base evaluation is accepted")
	var partial := pipeline.preview_drag(_lot_edit("grid_150"))
	check_true(not partial.is_empty(), "the drag fast path returns a frame to paint")
	check_eq(int(_report(partial)["tile_calls"]), 1, "the frame re-tiles only the edited block")
	check_eq(pipeline.get_latest_revision(), 1, "the partial frame is not accepted as the result")
	var deadline := Time.get_ticks_msec() + 20000
	while pipeline.get_latest_revision() < 2 and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	pipeline.deliver_pending()
	check_eq(pipeline.get_latest_revision(), 2, "the worker pass delivers its revision")
	check_eq(
		_signature(pipeline.get_latest()), _signature(partial),
		"the worker confirms the frame the drag painted"
	)
	pipeline.shutdown()


func test_one_planner_job_at_a_time_and_stale_results_never_emit() -> void:
	check_eq(PreviewPipeline.MAX_CONCURRENT_JOBS, 1, "the pipeline caps itself at one job")
	var pipeline := PreviewPipeline.new()
	var emitted: Array[int] = []
	pipeline.result_ready.connect(func(revision: int, _result: Dictionary) -> void:
		emitted.append(revision)
	)
	var first := pipeline.submit(_snapshot("grid_150"))
	var second := pipeline.submit(_snapshot("grid_150"))
	check_true(second > first, "a burst gets increasing revisions")
	var deadline := Time.get_ticks_msec() + 20000
	while pipeline.get_latest_revision() < second and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	pipeline.deliver_pending()
	var expected: Array[int] = [second]
	check_eq(emitted, expected, "only the newest revision is emitted")
	check_eq(pipeline.get_delivery_log(), expected, "and only once")
	var stats := pipeline.get_stats()
	check_true(
		int(stats.get("concurrent_peak", 99)) <= PreviewPipeline.MAX_CONCURRENT_JOBS,
		"never more than one planner job at a time (peak %d)" % int(stats.get("concurrent_peak", -1))
	)
	check_true(int(stats.get("jobs_started", 0)) >= 1, "the burst still ran a job")
	pipeline.shutdown()


# --- budgets -------------------------------------------------------------------------------

func test_budgets_are_advisory_and_reported() -> void:
	var cold := _cold_result("mixed_400")
	var cold_ms := float(_report(cold)["total_usec"]) / 1000.0
	var block_count := _blocks(cold)
	var started := Time.get_ticks_usec()
	var lot_edit := PlanEvaluator.evaluate(_lot_edit("mixed_400"), cold)
	var lot_ms := float(Time.get_ticks_usec() - started) / 1000.0
	print("PERF cp53_400_full: %.1f ms (%d lots, %d blocks)" % [
		cold_ms, int((cold.get("counts", {}) as Dictionary).get("lots", 0)), block_count,
	])
	print("PERF cp53_400_lot_edit: %.2f ms (%d of %d blocks re-tiled)" % [
		lot_ms, int(_report(lot_edit)["tile_calls"]), block_count,
	])
	if cold_ms > 250.0:
		push_warning("PERF cp53_400_full: %.1f ms > DESIGN §7 budget 250 ms" % cold_ms)
	if lot_ms > 16.0:
		push_warning("PERF cp53_400_lot_edit: %.2f ms > DESIGN §7 budget 16 ms" % lot_ms)
	check_true(cold_ms > 0.0, "the full evaluation was measured (%.1f ms)" % cold_ms)
	check_true(lot_ms > 0.0, "the lot edit was measured (%.2f ms)" % lot_ms)
	check_eq(int(_report(lot_edit)["tile_calls"]), 1, "the measured lot edit re-tiles one block")
	check_eq(
		_signature(lot_edit), _signature(PlanEvaluator.evaluate(_lot_edit("mixed_400"))),
		"the fast path still equals a fresh evaluation on the big plan"
	)
	check_true(true, "budgets are advisory (cold %.1f ms, lot edit %.2f ms)" % [cold_ms, lot_ms])
