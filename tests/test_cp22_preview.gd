extends "res://tests/TestCase.gd"
## CP2.2 - preview pipeline, blueprint overlay and live quote.
##
## Acceptance from the prompt: evaluate is deterministic; the quote total is the sum of its
## integer-cent lines with existing streets at 0; submitting two snapshots emits only the
## latest; `evaluate_now()` equals the threaded result; an orphaned override survives and is
## reported; every overlay surface's first triangle faces up and there is one mesh per layer;
## a 150 x 150 m plan evaluates inside the 33 ms advisory budget (the measured number is
## printed, and a miss warns instead of failing, per skills/08 §7).

const FIXTURE_REVISION := 1


# --- fixtures ------------------------------------------------------------------------------

func _edge(start: Vector2, end: Vector2, bulge := 0.0) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = start
	edge.end = end
	edge.bulge_h = bulge
	return edge


func _entry(id: StringName, edge_index: int, t: float, mode: int) -> EntryNode:
	var entry := EntryNode.new()
	entry.id = id
	entry.edge_index = edge_index
	entry.t_along_edge = t
	entry.mode = mode
	return entry


func _fixture_plan(width := 150.0, depth := 150.0, params := {}) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"plan_cp22"
	plan.name = "CP2.2 fixture"
	plan.edges = [
		_edge(Vector2(0, 0), Vector2(width, 0)),
		_edge(Vector2(width, 0), Vector2(width, depth)),
		_edge(Vector2(width, depth), Vector2(0, depth)),
		_edge(Vector2(0, depth), Vector2(0, 0)),
	]
	plan.entries = [
		_entry(&"entry_south", 0, 0.3, EntryNode.Mode.ROAD),
		_entry(&"entry_north", 2, 0.7, EntryNode.Mode.ROAD),
	]
	plan.params = PlanParams.from_dict(params)
	return plan


func _snapshot(width := 150.0, depth := 150.0, params := {}) -> Dictionary:
	var snapshot := _fixture_plan(width, depth, params).to_snapshot()
	snapshot["revision"] = FIXTURE_REVISION
	return snapshot


func _hand_graph(disconnected := false) -> Dictionary:
	var nodes: Array[Dictionary] = [
		{"key": &"n1", "pos": Vector2(0, 0), "kind": &"entry", "entry_id": &"entry_south",
			"external_node_id": &"", "pinned": false},
		{"key": &"n2", "pos": Vector2(40, 0), "kind": &"junction", "entry_id": &"",
			"external_node_id": &"", "pinned": false},
		{"key": &"n3", "pos": Vector2(40, 30), "kind": &"junction", "entry_id": &"",
			"external_node_id": &"", "pinned": false},
	]
	var edges: Array[Dictionary] = [
		_hand_edge(&"e0", &"n1", &"n2"),
		_hand_edge(&"e1", &"n2", &"n3"),
		_hand_edge(&"e2", &"n3", &"n1"),
	]
	if disconnected:
		nodes.append({"key": &"n4", "pos": Vector2(200, 200), "kind": &"junction", "entry_id": &"",
			"external_node_id": &"", "pinned": false})
		nodes.append({"key": &"n5", "pos": Vector2(240, 200), "kind": &"junction", "entry_id": &"",
			"external_node_id": &"", "pinned": false})
		edges.append(_hand_edge(&"e9", &"n4", &"n5"))
	return {"version": 1, "nodes": nodes, "edges": edges, "issues": []}


func _hand_edge(key: StringName, a: StringName, b: StringName) -> Dictionary:
	return {
		"key": key, "a": a, "b": b, "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array([Vector2.ZERO, Vector2.ZERO]),
		"half_width": 6.0, "source": &"generated", "existing_segment_id": &"",
	}


## Result with the per-frame timing and the revision stamp removed, so two runs compare equal.
func _comparable(result: Dictionary) -> Dictionary:
	var copy := result.duplicate(true)
	copy.erase("timings_usec")
	copy.erase("revision")
	copy.erase("_block_cache")
	copy.erase("_blocks_cache")
	copy.erase("reused_blocks")
	copy.erase("reused_block_stage")
	if copy.get("quote") is Dictionary:
		var quote: Dictionary = (copy["quote"] as Dictionary).duplicate(true)
		quote.erase("revision")
		copy["quote"] = quote
	return copy


func _has_issue(result: Dictionary, code: StringName, severity: StringName) -> bool:
	for raw in (result.get("issues", []) as Array):
		if not (raw is Dictionary):
			continue
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) == code \
				and StringName(str(issue.get("severity", &""))) == severity:
			return true
	return false


func _run_pipeline(snapshot: Dictionary) -> Dictionary:
	var pipeline := PreviewPipeline.new()
	var revision := pipeline.submit(snapshot)
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		pipeline.poll()
		if pipeline.get_latest_revision() >= revision:
			break
		OS.delay_msec(2)
	pipeline.deliver_pending()
	var result := pipeline.get_latest().duplicate(true)
	pipeline.shutdown()
	return result


# --- evaluate ------------------------------------------------------------------------------

func test_evaluate_is_deterministic() -> void:
	var snapshot := _snapshot()
	var first := PlanEvaluator.evaluate(snapshot)
	var second := PlanEvaluator.evaluate(snapshot)
	check_true(bool(first.get("ok", false)), "the fixture plan evaluates")
	check_true((first.get("lots", []) as Array).size() > 0, "lots are generated")
	check_eq(
		var_to_str(_comparable(first)), var_to_str(_comparable(second)),
		"two evaluations of one snapshot are byte-identical"
	)
	var first_count := int((first.get("counts", {}) as Dictionary).get("lots", -1))
	var second_count := int((second.get("counts", {}) as Dictionary).get("lots", -1))
	check_eq(first_count, second_count, "the lot count is stable")


func test_result_publishes_the_design_keys() -> void:
	var result := PlanEvaluator.evaluate(_snapshot())
	for key in ["street_graph", "blocks", "lots", "zones", "paths", "counts", "quote", "issues", "revision"]:
		check_true(result.has(key), "result has '%s'" % key)
	check_eq(int(result.get("revision", -1)), FIXTURE_REVISION, "the revision stamp is carried")


func test_quote_sums_items_and_uses_integer_cents() -> void:
	var result := PlanEvaluator.evaluate(_snapshot())
	var quote: Dictionary = result.get("quote", {})
	var items: Array = quote.get("items", [])
	check_true(items.size() > 0, "a non-empty plan quotes at least one line")
	var total := 0
	for raw in items:
		var item: Dictionary = raw
		check_eq(typeof(item.get("cents")), TYPE_INT, "line '%s' is integer cents" % item.get("label", "?"))
		check_true(int(item.get("cents", 0)) >= 0, "line '%s' is not negative" % item.get("label", "?"))
		total += int(item.get("cents", 0))
	check_eq(int(quote.get("total_cents", -1)), total, "total_cents equals the sum of the lines")
	check_eq(typeof(quote.get("total_cents")), TYPE_INT, "total_cents is an int")


func test_existing_streets_cost_zero() -> void:
	var existing := {
		"key": &"g:existing:seg", "a": &"n1", "b": &"n2", "class": &"existing",
		"profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]),
		"half_width": 6.0, "source": &"existing", "existing_segment_id": &"seg",
	}
	var quote := QuoteEstimator.quote({
		"revision": 1, "lots": [], "street_graph": {"edges": [existing]},
	})
	check_eq(int(quote.get("total_cents", -1)), 0, "an existing street adds no cost")
	check_eq((quote.get("items", []) as Array).size(), 0, "and produces no line")
	var fresh := existing.duplicate(true)
	fresh["key"] = &"g:local:1"
	fresh["class"] = &"local"
	fresh["source"] = &"generated"
	fresh["existing_segment_id"] = &""
	var fresh_quote := QuoteEstimator.quote({
		"revision": 1, "lots": [], "street_graph": {"edges": [fresh]},
	})
	check_true(int(fresh_quote.get("total_cents", 0)) > 0, "the same street as new work costs money")


func test_grading_reads_the_worker_terrain_grid() -> void:
	var edge := {
		"key": &"g:local:1", "a": &"n1", "b": &"n2", "class": &"local",
		"profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"points": PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]),
		"half_width": 6.0, "source": &"generated", "existing_segment_id": &"",
	}
	var flat := PackedFloat32Array()
	flat.resize(26 * 26)
	flat.fill(4.0)
	var slope := PackedFloat32Array()
	slope.resize(26 * 26)
	for row in 26:
		for column in 26:
			slope[row * 26 + column] = float(column) * 0.5
	var flat_quote := QuoteEstimator.quote({
		"revision": 1, "lots": [], "street_graph": {"edges": [edge]},
	}, {"terrain_grid": {"rect": Rect2(0, 0, 50, 50), "step": 2.0, "heights": flat}})
	var slope_quote := QuoteEstimator.quote({
		"revision": 1, "lots": [], "street_graph": {"edges": [edge]},
	}, {"terrain_grid": {"rect": Rect2(0, 0, 50, 50), "step": 2.0, "heights": slope}})
	check_eq(_line_cents(flat_quote, "Grading"), 0, "flat ground quotes no grading")
	check_true(_line_cents(slope_quote, "Grading") > 0, "a slope quotes cut and fill")
	check_eq(typeof(_line_cents(slope_quote, "Grading")), TYPE_INT, "grading is integer cents")


func _line_cents(quote: Dictionary, label: String) -> int:
	for raw in (quote.get("items", []) as Array):
		var item: Dictionary = raw
		if str(item.get("label", "")) == label:
			return int(item.get("cents", 0))
	return 0


# --- overrides -----------------------------------------------------------------------------

func test_orphaned_override_survives_and_is_reported() -> void:
	var snapshot := _snapshot()
	snapshot["overrides"] = [{"kind": &"delete_edge", "key": &"g:gone"}]
	var result := PlanEvaluator.evaluate(snapshot)
	var orphaned: Array = result.get("orphaned_overrides", [])
	check_eq(orphaned.size(), 1, "the record is kept as orphaned")
	check_eq(StringName(str((orphaned[0] as Dictionary).get("key", &""))), &"g:gone", "the orphan keeps its key")
	check_true(_has_issue(result, &"override_orphaned", &"advisory"), "an advisory names the orphan")
	check_true((result.get("lots", []) as Array).size() > 0, "the rest of the plan still evaluates")
	check_eq((snapshot["overrides"] as Array).size(), 1, "the snapshot itself is untouched")


func test_street_overrides_apply_every_kind() -> void:
	var graph := _hand_graph()
	var overrides := [
		{"kind": &"move_node", "key": &"n1", "pos": Vector2(0, 12)},
		{"kind": &"set_edge_profile", "key": &"e1", "class": &"collector", "profile_id": &"avenue"},
		{"kind": &"set_edge_curve", "key": &"e2", "bulge": 5.0},
		{"kind": &"add_edge", "key": &"e3", "a": &"n1", "b": &"n2", "class": &"local",
			"profile_id": &"street", "is_curve": false, "bulge": 0.0},
		{"kind": &"delete_edge", "key": &"e0"},
	]
	var out := StreetOverrides.apply(graph, overrides)
	var nodes := _by_key(out.get("nodes", []))
	var edges := _by_key(out.get("edges", []))
	check_eq((nodes["n1"] as Dictionary).get("pos"), Vector2(0, 12), "move_node moved the node")
	check_eq(StringName(str((edges["e1"] as Dictionary).get("class", &""))), &"collector", "set_edge_profile changed the class")
	check_eq(float((edges["e1"] as Dictionary).get("half_width", 0.0)), 10.0, "and took the avenue half width")
	check_true(bool((edges["e2"] as Dictionary).get("is_curve", false)), "set_edge_curve made a curve")
	check_true(absf(float((edges["e2"] as Dictionary).get("bulge", 0.0))) > 0.1, "with a real bulge")
	check_true(edges.has("e3"), "add_edge added the edge")
	check_false(edges.has("e0"), "delete_edge removed the edge")
	check_eq((out.get("orphaned_overrides", []) as Array).size(), 0, "nothing was orphaned")
	check_false(_has_issue(out, &"streets_disconnected", &"blocking"), "the graph is still connected")


func test_disconnected_street_is_blocking() -> void:
	var out := StreetOverrides.apply(_hand_graph(true), [])
	check_true(_has_issue(out, &"streets_disconnected", &"blocking"), "an unreachable edge raises a blocking issue")
	var found := false
	for raw in (out.get("issues", []) as Array):
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) == &"streets_disconnected":
			found = StringName(str(issue.get("target_key", &""))) == &"e9"
	check_true(found, "the issue names the disconnected edge")


func _by_key(rows: Variant) -> Dictionary:
	var out: Dictionary = {}
	for raw in (rows as Array):
		var row: Dictionary = raw
		out[StringName(str(row.get("key", &"")))] = row
	return out


# --- pipeline ------------------------------------------------------------------------------

func test_two_submissions_emit_only_the_latest() -> void:
	var pipeline := PreviewPipeline.new()
	var first := pipeline.submit(_snapshot(120.0, 90.0))
	var second := pipeline.submit(_snapshot(150.0, 150.0))
	check_true(second > first, "each submission gets a fresh revision")
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline and pipeline.get_latest_revision() < second:
		pipeline.poll()
		if pipeline.get_latest_revision() < second:
			OS.delay_msec(2)
	pipeline.deliver_pending()
	check_eq(pipeline.get_latest_revision(), second, "only the latest revision is accepted")
	check_eq(int(pipeline.get_latest().get("revision", -1)), second, "the accepted result is the latest snapshot")
	var delivered := pipeline.get_delivery_log()
	check_eq(delivered.size(), 1, "exactly one revision is delivered")
	check_eq(delivered[0], second, "and it is the latest one")
	check_true(int(pipeline.get_stats().get("jobs_started", 0)) >= 1, "a worker job ran")
	pipeline.shutdown()


func test_evaluate_now_matches_the_threaded_result() -> void:
	var snapshot := _snapshot()
	var threaded := _run_pipeline(snapshot)
	var pipeline := PreviewPipeline.new()
	var synchronous := pipeline.evaluate_now(snapshot)
	pipeline.shutdown()
	check_true(not threaded.is_empty(), "the threaded path produced a result")
	check_eq(
		var_to_str(_comparable(synchronous)), var_to_str(_comparable(threaded)),
		"evaluate_now and the worker agree"
	)


## Review-fix: A is accepted, its deferred delivery is queued, then B is submitted. The
## deferred call must not emit A; only B is delivered.
func test_deferred_delivery_never_emits_a_stale_result() -> void:
	var pipeline := PreviewPipeline.new()
	var emitted: Array[int] = []
	pipeline.result_ready.connect(func(revision: int, _result: Dictionary) -> void: emitted.append(revision))
	var rev_a := pipeline.submit(_snapshot())
	var deadline := Time.get_ticks_msec() + 20000
	while pipeline.get_latest_revision() < rev_a and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	check_eq(pipeline.get_latest_revision(), rev_a, "A is accepted")
	var rev_b := pipeline.submit(_snapshot(150.0, 150.0, {"lot_width_m": 11.0}))
	pipeline.deliver_pending()
	check_eq(emitted.size(), 0, "the deferred delivery of A is suppressed after B is submitted")
	while pipeline.get_latest_revision() < rev_b and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	pipeline.deliver_pending()
	var expected: Array[int] = [rev_b]
	check_eq(emitted, expected, "only B is emitted")
	pipeline.shutdown()


## Review-fix: an explicit caller revision above the sequence is adopted, so the pending
## older job is discarded and a later submit still delivers.
func test_evaluate_now_explicit_revision_cannot_poison_sequencing() -> void:
	var pipeline := PreviewPipeline.new()
	var snapshot := _snapshot()
	var rev_a := pipeline.submit(snapshot)
	var future := _snapshot()
	future["revision"] = rev_a + 10
	var sync_result := pipeline.evaluate_now(future)
	check_eq(int(sync_result.get("revision", -1)), rev_a + 10, "the explicit revision is carried")
	check_eq(pipeline.get_latest_revision(), rev_a + 10, "the sync result is accepted")
	var deadline := Time.get_ticks_msec() + 20000
	while pipeline.has_pending() and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	check_eq(pipeline.get_latest_revision(), rev_a + 10, "the pending older job cannot regress latest")
	var rev_c := pipeline.submit(snapshot)
	check_true(rev_c > rev_a + 10, "submit continues above the caller's revision")
	while pipeline.get_latest_revision() < rev_c and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	pipeline.deliver_pending()
	check_eq(pipeline.get_latest_revision(), rev_c, "the next submit is delivered")
	var expected: Array[int] = [rev_c]
	check_eq(pipeline.get_delivery_log(), expected, "only the newest revision is delivered")
	pipeline.shutdown()


## Review-fix: snapshots are deep-copied and must be plain data; the worker result is plain.
func test_snapshots_are_plain_copies() -> void:
	var pipeline := PreviewPipeline.new()
	var snapshot := _snapshot()
	check_true(PreviewPipeline.is_plain(snapshot), "a plan snapshot is plain")
	var node := Node.new()
	check_false(PreviewPipeline.is_plain({"node": node}), "an Object is not plain")
	var bad := _snapshot()
	bad["world"] = {"node": node}
	check_eq(pipeline.submit(bad), 0, "submit refuses a non-plain snapshot")
	check_true(pipeline.evaluate_now(bad).is_empty(), "evaluate_now refuses it too")
	node.free()
	var revision := pipeline.submit(snapshot)
	snapshot["params"]["lot_width_m"] = 30.0
	var deadline := Time.get_ticks_msec() + 20000
	while pipeline.get_latest_revision() < revision and Time.get_ticks_msec() < deadline:
		pipeline.poll()
		OS.delay_msec(1)
	var result := pipeline.get_latest()
	check_true(PreviewPipeline.is_plain(result), "the worker result is plain")
	var expected := PlanEvaluator.evaluate(_snapshot())
	check_eq(
		int((result.get("counts", {}) as Dictionary).get("lots", -1)),
		int((expected.get("counts", {}) as Dictionary).get("lots", -2)),
		"the submitted copy, not the caller's later mutation, was evaluated"
	)
	pipeline.shutdown()


## Review-fix: shutdown waits for a running job, never emits, and reports no pending work.
func test_shutdown_with_pending_job_is_clean() -> void:
	var pipeline := PreviewPipeline.new()
	var emitted: Array[int] = []
	pipeline.result_ready.connect(func(revision: int, _result: Dictionary) -> void: emitted.append(revision))
	pipeline.submit(_snapshot())
	pipeline.poll()
	check_true(pipeline.has_pending(), "a job is pending")
	pipeline.shutdown()
	check_false(pipeline.has_pending(), "shutdown clears pending work")
	pipeline.deliver_pending()
	check_eq(emitted.size(), 0, "shutdown never emits")
	check_true(pipeline.get_latest().is_empty(), "no result was accepted")


## Review-fix: freeing a pipeline with a pending job runs the guarded predelete path.
func test_predelete_with_pending_job_is_clean() -> void:
	var before := PreviewPipeline.get_predelete_count()
	var pipeline := PreviewPipeline.new()
	pipeline.submit(_snapshot())
	pipeline.poll()
	pipeline = null
	var deadline := Time.get_ticks_msec() + 20000
	while PreviewPipeline.get_predelete_count() == before and Time.get_ticks_msec() < deadline:
		OS.delay_msec(1)
	check_eq(PreviewPipeline.get_predelete_count(), before + 1, "the guarded predelete path ran")


func test_previous_results_are_reused_by_hash() -> void:
	var snapshot := _snapshot()
	var first := PlanEvaluator.evaluate(snapshot)
	var second := PlanEvaluator.evaluate(snapshot, first)
	check_true(int(second.get("reused_blocks", 0)) > 0, "unchanged blocks reuse their lots")
	check_eq(
		var_to_str(_comparable(first).get("lots", [])),
		var_to_str(_comparable(second).get("lots", [])),
		"a reused block still yields the same lots"
	)


## The follow-up's reuse pass: a warm evaluation and a lot-only edit skip the block stage,
## and the reused result is complete (lots, issues, quote) and identical to a fresh one.
func test_reuse_unchanged_stages() -> void:
	var snapshot := _snapshot(150.0, 150.0, {"lot_width_m": 9.1, "block_length_m": 90.0})
	var cold := PlanEvaluator.evaluate(snapshot)
	var warm := PlanEvaluator.evaluate(snapshot, cold)
	var block_count := int((cold.get("counts", {}) as Dictionary).get("blocks", 0))
	check_true(bool(warm.get("reused_block_stage", false)), "a warm evaluation reuses the block stage")
	check_eq(int(warm.get("reused_blocks", 0)), block_count, "every block's lots are reused")
	check_eq(
		var_to_str(_comparable(warm)), var_to_str(_comparable(cold)),
		"a warm result is complete and identical to the cold one"
	)
	check_eq(
		int((warm.get("quote", {}) as Dictionary).get("total_cents", -1)),
		int((cold.get("quote", {}) as Dictionary).get("total_cents", -2)),
		"the warm quote is unchanged"
	)
	var edited := snapshot.duplicate(true)
	edited["overrides"] = [{
		"kind": &"set_lot_garage", "lot_key": _first_lot_key(cold), "garage": &"side_turn",
	}]
	var incremental := PlanEvaluator.evaluate(edited, warm)
	var fresh := PlanEvaluator.evaluate(edited)
	check_true(bool(incremental.get("reused_block_stage", false)), "a lot edit keeps the block stage")
	check_eq(int(incremental.get("reused_blocks", 0)), block_count - 1, "only the edited block re-tiles")
	check_eq(
		var_to_str(_comparable(incremental)), var_to_str(_comparable(fresh)),
		"the incremental result equals a fresh evaluation"
	)
	check_eq(
		int((incremental.get("quote", {}) as Dictionary).get("total_cents", -1)),
		int((fresh.get("quote", {}) as Dictionary).get("total_cents", -2)),
		"the incremental quote matches the fresh quote"
	)
	check_eq(
		(incremental.get("issues", []) as Array).size(), (fresh.get("issues", []) as Array).size(),
		"per-lot issues survive reuse"
	)


## CP2.1 publishes existing roads inside `world` as `road_edges` (RoadService rows).
func test_world_road_edges_are_adopted() -> void:
	var snapshot := _snapshot()
	snapshot["world"] = {"road_edges": [{
		"segment_id": &"seg_world", "a": Vector2(20, 75), "b": Vector2(130, 75),
		"side": 1, "half_width": 5.0, "sidewalk_width": 1.5,
	}]}
	var result := PlanEvaluator.evaluate(snapshot)
	var adopted := 0
	for raw in ((result.get("street_graph", {}) as Dictionary).get("edges", []) as Array):
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) != &"existing":
			continue
		adopted += 1
		check_eq(StringName(str(edge.get("existing_segment_id", &""))), &"seg_world", "the segment id is carried")
	check_true(adopted >= 1, "world.road_edges rows are adopted as existing streets")


## The CP2.1 handoff, by exact keys: the preview snapshot, the planner snapshot and the
## overlay all agree on the spellings the HUD and the overlay read.
func test_session_snapshot_handoff_keys() -> void:
	var session_script := load("res://systems/community/CommunityPlannerSession.gd") as GDScript
	check_true(session_script != null, "the CP2.1 session script is present")
	if session_script == null:
		return
	var session: Variant = session_script.new()
	session.call("setup")
	check_true(bool(session.call("load_plan", _snapshot())), "the session loads the fixture plan")
	session.call("set_active", true)
	var snapshot: Dictionary = session.call("build_preview_snapshot")
	for key in ["edges", "entries", "params", "zones", "overrides", "revision", "profile_table", "terrain_grid", "world"]:
		check_true(snapshot.has(key), "preview snapshot has '%s'" % key)
	var table: Dictionary = snapshot.get("profile_table", {})
	check_true(not table.is_empty(), "profile_table is populated")
	for profile_key in table.keys():
		var row: Dictionary = table[profile_key]
		check_true(row.has("half_width"), "profile '%s' has half_width" % profile_key)
		check_true(row.has("cost_cents_per_100m"), "profile '%s' has cost_cents_per_100m" % profile_key)
	var grid: Dictionary = snapshot.get("terrain_grid", {})
	check_true(grid.has("rect") and grid.has("step") and grid.has("heights"), "terrain_grid has rect/step/heights")
	var world: Dictionary = snapshot.get("world", {})
	check_true(world.has("road_edges"), "world publishes road_edges")
	var result: Dictionary = session.call("evaluate_preview_now")
	check_true(not result.is_empty(), "the session's pipeline evaluates the snapshot")
	check_true((result.get("lots", []) as Array).size() > 0, "the session result has lots")
	check_eq(
		int((result.get("quote", {}) as Dictionary).get("total_cents", -1)),
		int((session.call("get_quote") as Dictionary).get("total_cents", -2)),
		"the session quote is the pipeline quote"
	)
	var planner: Dictionary = session.call("get_planner_snapshot")
	for key in ["selection", "quote", "counts", "issues", "params", "step"]:
		check_true(planner.has(key), "planner snapshot has '%s'" % key)
	var lot_key := _first_lot_key(result)
	check_true(bool(session.call("request_planner_action", &"focus_item", {"key": lot_key})), "focus_item selects a lot")
	var selection: Dictionary = (session.call("get_planner_snapshot") as Dictionary).get("selection", {})
	check_eq(StringName(str(selection.get("key", &""))), lot_key, "selection.key is the lot key")
	var overlay := PlanOverlay.new()
	overlay.set_result(result, session.call("get_planner_snapshot"))
	check_true(_vertex_total(overlay) > 0, "the overlay accepts the session snapshot")
	overlay.free()
	session.call("teardown")


# --- overlay -------------------------------------------------------------------------------

func test_overlay_has_one_mesh_per_layer() -> void:
	var result := PlanEvaluator.evaluate(_overlay_snapshot())
	var overlay := PlanOverlay.new()
	overlay.set_result(result)
	var names := overlay.get_layer_names()
	check_eq(names.size(), 7, "seven layers")
	for layer_name in names:
		var mesh := overlay.get_layer_mesh(layer_name)
		check_true(mesh != null, "layer '%s' has an ArrayMesh" % layer_name)
		check_true(mesh.get_surface_count() >= 1, "layer '%s' has geometry" % layer_name)
	overlay.free()


func test_every_overlay_surface_first_triangle_faces_up() -> void:
	var result := PlanEvaluator.evaluate(_overlay_snapshot())
	var overlay := PlanOverlay.new()
	overlay.set_result(result)
	var triangles := 0
	for layer_name in overlay.get_layer_names():
		var mesh := overlay.get_layer_mesh(layer_name)
		for surface_index in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface_index)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if arrays.size() <= Mesh.ARRAY_INDEX:
				continue
			var raw_indices: Variant = arrays[Mesh.ARRAY_INDEX]
			if not (raw_indices is PackedInt32Array):
				continue
			var indices: PackedInt32Array = raw_indices
			if indices.size() < 3:
				continue
			check_true(
				Geom2D.faces_up(vertices[indices[0]], vertices[indices[1]], vertices[indices[2]]),
				"'%s' surface %d faces up" % [layer_name, surface_index]
			)
			triangles += 1
	check_true(triangles >= 7, "every layer carried at least one triangle surface (got %d)" % triangles)
	overlay.free()


func test_overlay_highlights_the_session_selection() -> void:
	var result := PlanEvaluator.evaluate(_overlay_snapshot())
	var overlay := PlanOverlay.new()
	overlay.set_result(result)
	var before := _vertex_total(overlay)
	overlay.set_highlights({"selection": {"key": _first_lot_key(result)}})
	check_true(_vertex_total(overlay) > before, "the highlight adds geometry")
	overlay.clear()
	check_true(overlay.get_layer_mesh(&"lots").get_surface_count() == 0, "clear() blanks the layers")
	overlay.free()


func _vertex_total(overlay: PlanOverlay) -> int:
	var total := 0
	for layer_name in overlay.get_layer_names():
		var mesh := overlay.get_layer_mesh(layer_name)
		for surface_index in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface_index)
			total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


func _overlay_snapshot() -> Dictionary:
	var snapshot := _snapshot()
	snapshot["overrides"] = [{"kind": &"delete_edge", "key": &"g:gone"}]
	return snapshot


func _first_lot_key(result: Dictionary) -> StringName:
	for raw in (result.get("lots", []) as Array):
		return StringName(str((raw as Dictionary).get("key", &"")))
	return &""


# --- zones and budget ----------------------------------------------------------------------

func test_zones_are_optional_and_tolerated() -> void:
	var plan := _fixture_plan()
	var zone := CustomZonePlan.new()
	zone.key = &"zone_park"
	zone.category = CustomZonePlan.Category.PARK
	zone.edges = [
		_edge(Vector2(40, 40), Vector2(80, 40)),
		_edge(Vector2(80, 40), Vector2(80, 80)),
		_edge(Vector2(80, 80), Vector2(40, 80)),
		_edge(Vector2(40, 80), Vector2(40, 40)),
	]
	zone.params = CustomZonePlan.default_params(CustomZonePlan.Category.PARK)
	plan.zones = [zone]
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = FIXTURE_REVISION
	var result := PlanEvaluator.evaluate(snapshot)
	check_eq((result.get("zones", []) as Array).size(), 1, "the zone reaches the result")
	check_true((result.get("lots", []) as Array).size() > 0, "the plan still tiles around the zone")
	var modules := PlanEvaluator.zone_modules()
	check_true(modules.has("carver"), "the zone module lookup answers even when CP2.5 is absent")


func test_150_plan_budget_is_advisory() -> void:
	var snapshot := _snapshot(150.0, 150.0, {"lot_width_m": 9.1, "block_length_m": 90.0})
	var started := Time.get_ticks_usec()
	var result := PlanEvaluator.evaluate(snapshot)
	var elapsed_ms := float(Time.get_ticks_usec() - started) / 1000.0
	var counts: Dictionary = result.get("counts", {})
	var lots := int(counts.get("lots", 0))
	print("PERF cp22_150_plan: %.2f ms, %d lots, %d blocks, %.1f m street" % [
		elapsed_ms, lots, int(counts.get("blocks", 0)), float(counts.get("street_m", 0.0)),
	])
	print("PERF cp22_150_plan stages: %s" % str(result.get("timings_usec", {})))
	check_true(lots > 0, "the 150 m plan tiles")
	check_true((result.get("quote", {}) as Dictionary).has("total_cents"), "and quotes")
	if elapsed_ms > 33.0:
		push_warning("PERF cp22_150_plan: %.2f ms > advisory 33 ms" % elapsed_ms)
	check_true(true, "the 33 ms budget is advisory (measured %.2f ms)" % elapsed_ms)
