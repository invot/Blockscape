extends SceneTree
## Per-block frontage-loop drill for the release-fixture review, current tree.
## For every block: the frontage stretch kinds the alley must join, the chosen
## opposing pair, the spine's two ends and what `validate_alley_line` says about
## them. This is what decides whether a layout can carry a legitimate rear alley.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.drill.gd

var _evaluator: GDScript = null
var _tiler: GDScript = null
var _carver: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_tiler = load("res://systems/community/generation/LotTiler.gd") as GDScript
	_carver = load("res://systems/community/generation/AlleyCarver.gd") as GDScript
	if _evaluator == null or _tiler == null or _carver == null:
		push_error("drill: cannot load the planner pipeline")
		quit(1)
		return
	_drill("s2_180x120_grid_3", _rect(180.0, 120.0, {
		"pattern": "grid", "seed": 9, "rear_alleys": true, "greenway": true,
	}, [[0, 0.2, 0], [0, 0.5, 0], [0, 0.8, 0], [2, 0.2, 0], [2, 0.5, 0], [2, 0.8, 0]]))
	quit(0)


func _drill(name: String, snapshot: Dictionary) -> void:
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	var params: Dictionary = snapshot.get("params", {}) as Dictionary
	print("DRILL %s: blocks=%d lots=%d" % [
		name, (result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
	])
	var graph_rows: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	var first_key := "none"
	if not graph_rows.is_empty():
		first_key = str((graph_rows[0] as Dictionary).get("key", &""))
	print("DRILL graph edges=%d first=%s" % [graph_rows.size(), first_key])
	var extractor: GDScript = load("res://systems/community/generation/BlockExtractor.gd") as GDScript
	var direct: Array = extractor.call("extract", result.get("boundary", PackedVector2Array()),
		result.get("street_graph", {}), [], params)
	if not direct.is_empty():
		var direct_kinds: Array = []
		var direct_loop: Dictionary = (direct[0] as Dictionary).get("loop", {})
		for stretch_raw in direct_loop.get("stretches", []) as Array:
			var stretch: Dictionary = stretch_raw
			direct_kinds.append("%s %.1fm" % [str(stretch.get("kind", &"")),
				float(stretch["s1"]) - float(stretch["s0"])])
		print("DRILL direct extract blocks=%d first kinds=[%s]" % [direct.size(), ", ".join(direct_kinds)])
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var kinds: Array = []
		for stretch_raw in loop.get("stretches", []) as Array:
			var stretch: Dictionary = stretch_raw
			kinds.append("%s %.1fm" % [str(stretch.get("kind", &"")),
				float(stretch["s1"]) - float(stretch["s0"])])
		var pair: Dictionary = _carver.call("_opposing_pair", loop)
		var spine := PackedVector2Array()
		var code := "no_pair"
		var ends := ""
		if not pair.is_empty():
			spine = _carver.call("_spine", loop, pair)
			var validate: Dictionary = _carver.call("validate_alley_line", block,
				PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
			code = "%s/%s" % [str(validate.get("code", &"")), str(validate.get("reason", ""))]
			var midpoint_a := Vector2(spine[0])
			var midpoint_b := Vector2(spine[spine.size() - 1])
			ends = "a=%s b=%s" % [str(midpoint_a.round()), str(midpoint_b.round())]
		elif (loop.get("stretches", []) as Array).is_empty():
			code = "no_stretches"
		print("DRILL   %s alley=%s kinds=[%s] pair=%s ends=%s -> %s" % [
			str(block.get("key", &"")), str(block.get("alley", false)),
			", ".join(kinds), str(pair.get("a", "-")) + "/" + str(pair.get("b", "-")),
			ends, code,
		])
		if raw == (result.get("blocks", []) as Array)[0]:
			_ring_probe(block, result)


## For the first block, compare its ring to the graph: how far each ring edge
## midpoint is from the nearest street centreline and what half width that edge has.
func _ring_probe(block: Dictionary, result: Dictionary) -> void:
	var ring: PackedVector2Array = block.get("polygon", PackedVector2Array())
	var edges: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	print("DRILL   ring points=%d graph edges=%d" % [ring.size(), edges.size()])
	for index in mini(edges.size(), 3):
		var edge: Dictionary = edges[index]
		print("DRILL   edge %s points=%d half=%.1f" % [str(edge.get("key", &"")),
			(edge.get("points", PackedVector2Array()) as PackedVector2Array).size(),
			float(edge.get("half_width", 0.0))])
	var frontage: GDScript = load("res://systems/community/generation/FrontageLoop.gd") as GDScript
	var rebuilt: Dictionary = frontage.call("build", {"polygon": ring},
		result.get("street_graph", {}), {})
	var fresh_kinds: Array = []
	for stretch_raw in rebuilt.get("stretches", []) as Array:
		var stretch: Dictionary = stretch_raw
		fresh_kinds.append("%s %.1fm" % [str(stretch.get("kind", &"")),
			float(stretch["s1"]) - float(stretch["s0"])])
	print("DRILL   rebuilt kinds=[%s]" % ", ".join(fresh_kinds))
	for index in mini(ring.size(), 6):
		var midpoint := (ring[index] + ring[(index + 1) % ring.size()]) * 0.5
		var best := INF
		var best_key := "-"
		var best_half := 0.0
		for edge_raw in edges:
			var edge: Dictionary = edge_raw
			var points: PackedVector2Array = edge.get("points", PackedVector2Array())
			for i in maxi(points.size() - 1, 0):
				var closest := Geometry2D.get_closest_point_to_segment(midpoint, points[i], points[i + 1])
				var distance := midpoint.distance_to(closest)
				if distance < best:
					best = distance
					best_key = str(edge.get("key", &""))
					best_half = float(edge.get("half_width", 0.0))
		print("DRILL   ring[%d] %s nearest=%s d=%.2f half=%.2f" % [index, str(midpoint.round()), best_key, best, best_half])


func _rect(width: float, depth: float, params: Dictionary, entries: Array) -> Dictionary:
	var plan_script := load("res://data/community/CommunityPlan.gd") as GDScript
	var edge_script := load("res://data/community/CommunityEdge.gd") as GDScript
	var entry_script := load("res://data/community/EntryNode.gd") as GDScript
	var params_script := load("res://data/community/PlanParams.gd") as GDScript
	var plan: Resource = plan_script.new()
	plan.set("id", &"release_drill")
	plan.set("name", "Release drill")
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
