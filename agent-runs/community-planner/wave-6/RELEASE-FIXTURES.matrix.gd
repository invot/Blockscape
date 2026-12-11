extends SceneTree
## Compact fixture matrix for release scenario 2: which normal-player layout gives a
## block whose rear alley the shipped carver accepts? One line per candidate, only
## evaluation (no commit, no scene), so it runs on a loaded machine.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.matrix.gd

var _evaluator: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	if _evaluator == null:
		push_error("matrix: cannot load PlanEvaluator")
		quit(1)
		return
	var two_opposite := [[0, 0.5, 0], [2, 0.5, 0]]
	var three_streets := [[0, 0.25, 0], [0, 0.5, 0], [0, 0.75, 0],
		[2, 0.25, 0], [2, 0.5, 0], [2, 0.75, 0]]
	var four: Array = [[0, 0.33, 0], [0, 0.67, 0], [2, 0.33, 0], [2, 0.67, 0]]
	# Four and five parallel streets at 60 m spacing: two (or three) interior strips,
	# each with a street on both long sides - the only shape that carved above.
	# Four-edge entries close the grid: every interior cell then has a street on all
	# four sides, which is what the end rule in `AlleyCarver.validate_alley_line`
	# (both spine ends must meet a street or alley frontage) now requires.
	var edges2 := [[0, 0.33, 0], [0, 0.67, 0], [1, 0.33, 0], [1, 0.67, 0],
		[2, 0.33, 0], [2, 0.67, 0], [3, 0.33, 0], [3, 0.67, 0]]
	var edges3 := [[0, 0.25, 0], [0, 0.5, 0], [0, 0.75, 0],
		[1, 0.25, 0], [1, 0.5, 0], [1, 0.75, 0],
		[2, 0.25, 0], [2, 0.5, 0], [2, 0.75, 0],
		[3, 0.25, 0], [3, 0.5, 0], [3, 0.75, 0]]
	var cases := [
		["180x120_grid_edges2", 180.0, 120.0, {"pattern": "grid"}, edges2],
		["200x150_grid_edges2", 200.0, 150.0, {"pattern": "grid"}, edges2],
		["240x180_grid_edges2", 240.0, 180.0, {"pattern": "grid"}, edges2],
		["240x180_mixed_edges2", 240.0, 180.0, {"pattern": "mixed"}, edges2],
		["240x180_courts_edges2", 240.0, 180.0, {"pattern": "courts"}, edges2],
		["300x220_grid_edges2", 300.0, 220.0, {"pattern": "grid"}, edges2],
		["360x240_grid_edges3", 360.0, 240.0, {"pattern": "grid"}, edges3],
		["300x200_mixed_edges3", 300.0, 200.0, {"pattern": "mixed"}, edges3],
	]
	for raw in cases:
		var row: Array = raw
		var params: Dictionary = (row[3] as Dictionary).duplicate()
		params.erase("pattern")
		var pattern: String = str((row[3] as Dictionary).get("pattern", "grid"))
		params["pattern"] = pattern
		params["seed"] = 9
		params["rear_alleys"] = true
		if not params.has("greenway"):
			params["greenway"] = true
		_run(str(row[0]), float(row[1]), float(row[2]), params, row[4] as Array)
	quit(0)


func _run(name: String, width: float, depth: float, params: Dictionary, entries: Array) -> void:
	var result: Dictionary = _evaluator.call("evaluate", _rect(width, depth, params, entries))
	var alley_blocks := 0
	var refused := 0
	var reasons := {}
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		if bool(block.get("alley", false)):
			alley_blocks += 1
	for raw in result.get("issues", []) as Array:
		var issue: Dictionary = raw
		if StringName(str(issue.get("code", &""))) != &"alley_refused":
			continue
		refused += 1
		var reason := str(issue.get("reason", ""))
		reasons[reason] = int(reasons.get(reason, 0)) + 1
	var alley_edge_keys: Array = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		if StringName(str((raw as Dictionary).get("class", &""))) == &"alley":
			alley_edge_keys.append(str((raw as Dictionary).get("key", &"")))
	var lot_tiler := load("res://systems/community/generation/LotTiler.gd") as GDScript
	var outside := 0.0
	var overlaps := 0
	var cover_bad := 0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var rows: Array = []
		for lot_raw in result.get("lots", []) as Array:
			if StringName(str((lot_raw as Dictionary).get("block_key", &""))) == StringName(str(block.get("key", &""))):
				rows.append(lot_raw)
		var coverage: Dictionary = lot_tiler.call("check_coverage", block, rows)
		if not bool(coverage.get("ok", false)):
			cover_bad += 1
		overlaps += (coverage.get("overlaps", []) as Array).size()
		for row_out in coverage.get("outside", []) as Array:
			outside += float((row_out as Dictionary).get("area_m2", 0.0))
	var access_alley := 0
	for raw in result.get("lots", []) as Array:
		if String(str((raw as Dictionary).get("access_edge", &""))).begins_with("a:"):
			access_alley += 1
	print("MATRIX %s: blocks=%d lots=%d alley_blocks=%d alley_edges=%d keys=%s access_alley=%d refusals=%d reasons=%s cover_bad=%d overlaps=%d outside=%.2f" % [
		name, (result.get("blocks", []) as Array).size(),
		(result.get("lots", []) as Array).size(), alley_blocks, alley_edge_keys.size(),
		str(alley_edge_keys), access_alley, refused, str(reasons), cover_bad,
		overlaps, outside,
	])


func _rect(width: float, depth: float, params: Dictionary, entries: Array) -> Dictionary:
	var plan_script := load("res://data/community/CommunityPlan.gd") as GDScript
	var edge_script := load("res://data/community/CommunityEdge.gd") as GDScript
	var entry_script := load("res://data/community/EntryNode.gd") as GDScript
	var params_script := load("res://data/community/PlanParams.gd") as GDScript
	var plan: Resource = plan_script.new()
	plan.set("id", &"release_matrix")
	plan.set("name", "Release matrix")
	var corners: Array[Vector2] = [
		Vector2(-width * 0.5, -depth * 0.5), Vector2(width * 0.5, -depth * 0.5),
		Vector2(width * 0.5, depth * 0.5), Vector2(-width * 0.5, depth * 0.5),
	]
	var plan_edges: Array = plan.get("edges")
	for index in corners.size():
		var edge: Resource = edge_script.new()
		edge.set("start", corners[index])
		edge.set("end", corners[(index + 1) % corners.size()])
		edge.set("bulge_h", 0.0)
		plan_edges.append(edge)
	var plan_entries: Array = plan.get("entries")
	for raw in entries:
		var row: Array = raw
		var entry: Resource = entry_script.new()
		entry.set("id", StringName("entry_%d" % plan_entries.size()))
		entry.set("edge_index", int(row[0]))
		entry.set("t_along_edge", float(row[1]))
		entry.set("mode", int(row[2]))
		plan_entries.append(entry)
	plan.set("params", params_script.call("from_dict", params))
	plan.call("sanitise")
	var out: Dictionary = plan.call("to_snapshot")
	out["revision"] = 1
	return out
