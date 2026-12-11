extends SceneTree
## ALLEY-REVIEW probe (read-only evidence, no production write).
##
## Question: when the top-ranked opposing pair cannot be carved, does a LOWER-ranked pair
## exist that satisfies the real alley rules - a clean two-piece split, the minimum lot
## depth on both sides, and both ends on a street/alley at 45 degrees or more? Only a
## fixture that proves such a candidate is missed justifies a ranked fallback in carve().
##
## Every candidate is scored exactly like `AlleyCarver._opposing_pair()` and then run
## through the same kernel the carve uses (spine, band, subtract, depth), plus the drawn
## alley validator for the end connections (DESIGN §6.4 step 2, CP3.4 requirements).
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/ALLEY-REVIEW.probe.gd


func _initialize() -> void:
	var snapshot := _scenario_two_snapshot()
	var params := PlanEvaluator.worker_params(snapshot)
	var result := PlanEvaluator.evaluate(snapshot)
	for raw in result.get("blocks", []) as Array:
		var key := StringName(str((raw as Dictionary).get("key", &"")))
		_report(_full_block(result, key), params, "scenario2")

	var suite: Variant = (load("res://tests/test_cp34_gaps_alleys.gd") as GDScript).new()
	_report(suite.call("_block"), suite.call("_params"), "synthetic_4street")
	var one: Array = BlockExtractor.extract(
		suite.call("_rect", 0.0, 0.0, 120.0, 70.0), suite.call("_one_street_graph"), [],
		suite.call("_params")
	)
	if not one.is_empty():
		_report(one[0] as Dictionary, suite.call("_params"), "synthetic_1street")
	# Two opposing streets, boundary on the other two sides: split and depth pass, but the
	# spine ends land on the boundary. Does carve() notice?
	var two_graph: Dictionary = suite.call("_graph")
	var two_edges: Array = []
	for raw_edge in two_graph["edges"] as Array:
		var edge_key := StringName(str((raw_edge as Dictionary).get("key", &"")))
		if edge_key == &"s_top" or edge_key == &"s_bottom":
			two_edges.append(raw_edge)
	two_graph["edges"] = two_edges
	var two: Array = BlockExtractor.extract(
		suite.call("_rect", 0.0, 0.0, 120.0, 70.0), two_graph, [], suite.call("_params")
	)
	if not two.is_empty():
		_report(two[0] as Dictionary, suite.call("_params"), "synthetic_2street")
	# ONE ring street around the block: every side carries the SAME edge key. If this
	# pair is valid, a categorical same-edge ban would be wrong. The loop is built by hand
	# because the ring band and the block boundary coincide, which `extract()` cannot tag.
	_report(_ring_block(), suite.call("_params"), "synthetic_ring_street")

	for preset in [&"alley_grid", &"courts", &"garden_suburb"]:
		_report_preset(preset)
	quit(0)


func _report(block: Dictionary, params: Dictionary, label: String) -> void:
	if block.is_empty():
		print("REVIEW %s: no block" % label)
		return
	var loop := LotTiler.loop_for(block, params)
	var polygon := LotTiler.block_polygon(block)
	var half_width := AlleyCarver._alley_half_width(params)
	var min_depth := float(params.get("min_lot_depth_m", AlleyCarver.DEFAULT_MIN_LOT_DEPTH_M))
	var stretches: Array = loop.get("stretches", []) as Array
	var rows: Array[Dictionary] = []
	for i in stretches.size():
		var first: Dictionary = stretches[i]
		if not AlleyCarver._buildable(StringName(str(first.get("kind", &"")))):
			continue
		var first_len := float(first["s1"]) - float(first["s0"])
		var first_normal := FrontageLoop.inward_normal_at(
			loop, (float(first["s0"]) + float(first["s1"])) * 0.5
		)
		for j in range(i + 1, stretches.size()):
			var second: Dictionary = stretches[j]
			if not AlleyCarver._buildable(StringName(str(second.get("kind", &"")))):
				continue
			var second_len := float(second["s1"]) - float(second["s0"])
			var second_normal := FrontageLoop.inward_normal_at(
				loop, (float(second["s0"]) + float(second["s1"])) * 0.5
			)
			var opposing := -first_normal.dot(second_normal)
			if opposing < 0.2:
				continue
			var score := minf(first_len, second_len) * opposing
			if score <= 0.0:
				continue
			rows.append({
				"i": i, "j": j, "score": score, "opposing": opposing,
				"len_a": first_len, "len_b": second_len,
				"key_a": StringName(str(first.get("edge_key", &""))),
				"key_b": StringName(str(second.get("edge_key", &""))),
			})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	print("REVIEW %s: block area=%.1f ring=%.1f candidates=%d min_depth=%.2f half_width=%.2f stretches=%s" % [
		label, absf(Geom2D.signed_area(polygon)), float(loop.get("length", 0.0)),
		rows.size(), min_depth, half_width, _stretch_summary(loop),
	])
	var first_valid := 0
	var valid_count := 0
	for rank in rows.size():
		var row: Dictionary = rows[rank]
		var spine := AlleyCarver._spine(loop, {"a": int(row["i"]), "b": int(row["j"])})
		var halves: Array[PackedVector2Array] = []
		var depths: Array[float] = []
		if spine.size() >= 2:
			var band := BlockExtractor.band_polygon(spine, half_width)
			for piece in AlleyCarver._subtract(polygon, band):
				if absf(Geom2D.signed_area(piece)) < AlleyCarver.MIN_HALF_AREA_M2:
					continue
				halves.append(piece)
				depths.append(AlleyCarver._frontage_depth(piece, spine))
		var ends := {}
		if spine.size() >= 2:
			ends = AlleyCarver.validate_alley_line(
				block, PackedVector2Array([spine[0], spine[spine.size() - 1]]), params
			)
		var split_ok := halves.size() == 2
		var shallow := 0.0
		if not depths.is_empty():
			shallow = depths.min()
		var depth_ok := split_ok and shallow >= min_depth
		var ends_ok := bool(ends.get("ok", false))
		var valid := split_ok and depth_ok and ends_ok
		if valid:
			valid_count += 1
			if first_valid == 0:
				first_valid = rank + 1
		print("  rank %d score=%.2f pair=%d/%d len=%.2f/%.2f keys=%s/%s same_edge=%s spine=%.2f pieces=%d depths=%s ends=%s split=%s depth=%s ends_ok=%s VALID=%s" % [
			rank + 1, float(row["score"]), int(row["i"]), int(row["j"]),
			float(row["len_a"]), float(row["len_b"]), str(row["key_a"]), str(row["key_b"]),
			str(row["key_a"] == row["key_b"]), _polyline_length(spine), halves.size(),
			var_to_str(depths), str(ends.get("code", &"")), str(split_ok),
			str(depth_ok), str(ends_ok), str(valid),
		])
	var carve := AlleyCarver.carve(block, params)
	print("  -> valid_candidates=%d first_valid_rank=%d carve_ok=%s reason=%s" % [
		valid_count, first_valid, str(carve.get("ok", false)), str(carve.get("reason", "")),
	])


func _report_preset(name: StringName) -> void:
	var library := load("res://systems/community/generation/PresetLibrary.gd") as GDScript
	var applied: Dictionary = library.call(
		"apply", name, PlanParams.default_dict(), library.call("canonical_boundary")
	)
	var snapshot: Dictionary = library.call(
		"canonical_snapshot", applied["params"], applied["zones"]
	)
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var params := PlanEvaluator.worker_params(snapshot)
	print("REVIEW preset %s: rear_alleys=%s blocks=%d" % [
		str(name), str((applied["params"] as Dictionary).get("rear_alleys", "<missing>")),
		(result.get("blocks", []) as Array).size(),
	])
	var carving := 0
	var same_edge := 0
	var enumerated := false
	for raw in result.get("blocks", []) as Array:
		var key := StringName(str((raw as Dictionary).get("key", &"")))
		var block := _full_block(result, key)
		if block.is_empty():
			continue
		if not enumerated:
			enumerated = true
			_report(block, params, "preset %s block %s" % [str(name), str(key)])
		var carve := AlleyCarver.carve(block, params)
		if not bool(carve.get("ok", false)):
			var loop := LotTiler.loop_for(block, params)
			var kinds := {}
			for raw_stretch in loop.get("stretches", []) as Array:
				var kind := str((raw_stretch as Dictionary).get("kind", &""))
				kinds[kind] = int(kinds.get(kind, 0)) + 1
			print("REVIEW preset %s block %s: refused reason=%s kinds=%s stretches=%s" % [
				str(name), str(key), str(carve.get("reason", "")), var_to_str(kinds),
				_stretch_summary(loop),
			])
			continue
		carving += 1
		var loop := LotTiler.loop_for(block, params)
		var pair := AlleyCarver._opposing_pair(loop)
		if pair.is_empty():
			print("REVIEW preset %s block %s: carved but no pair?" % [str(name), str(key)])
			continue
		var stretches: Array = loop.get("stretches", []) as Array
		var key_a := StringName(str((stretches[int(pair["a"])] as Dictionary).get("edge_key", &"")))
		var key_b := StringName(str((stretches[int(pair["b"])] as Dictionary).get("edge_key", &"")))
		var ends := AlleyCarver.validate_alley_line(
			block,
			PackedVector2Array([(carve["alley"]["points"] as PackedVector2Array)[0],
				(carve["alley"]["points"] as PackedVector2Array)[-1]]),
			params
		)
		if key_a == key_b:
			same_edge += 1
		print("REVIEW preset %s block %s: pair keys=%s/%s same_edge=%s ends_ok=%s reason=%s" % [
			str(name), str(key), str(key_a), str(key_b), str(key_a == key_b),
			str(ends.get("ok", false)), str(ends.get("code", &"")),
		])
	print("REVIEW preset %s: blocks=%d carving=%d same_edge_pairs=%d" % [
		str(name), (result.get("blocks", []) as Array).size(), carving, same_edge,
	])


## A 120 x 70 block fronted on all four sides by ONE closed ring street: four stretches,
## one edge key (`ring:0`).
func _ring_block() -> Dictionary:
	var rect := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(120.0, 0.0), Vector2(120.0, 70.0), Vector2(0.0, 70.0),
	])
	return {
		"key": &"synthetic_ring",
		"polygon": rect,
		"holes": [],
		"street_graph": {},
		"loop": {
			"perimeter": rect,
			"s_at": PackedFloat32Array([0.0, 120.0, 190.0, 310.0, 380.0]),
			"length": 380.0,
			"stretches": [
				{"s0": 0.0, "s1": 120.0, "kind": &"street", "edge_key": &"ring:0", "class": &"local"},
				{"s0": 120.0, "s1": 190.0, "kind": &"street", "edge_key": &"ring:0", "class": &"local"},
				{"s0": 190.0, "s1": 310.0, "kind": &"street", "edge_key": &"ring:0", "class": &"local"},
				{"s0": 310.0, "s1": 380.0, "kind": &"street", "edge_key": &"ring:0", "class": &"local"},
			],
		},
	}


func _stretch_summary(loop: Dictionary) -> String:
	var parts: PackedStringArray = []
	for raw in loop.get("stretches", []) as Array:
		var stretch: Dictionary = raw
		parts.append("%s:%.1f@%s" % [
			str(stretch.get("kind", &"")), float(stretch["s1"]) - float(stretch["s0"]),
			str(stretch.get("edge_key", &"")),
		])
	return "[" + ", ".join(parts) + "]"


func _full_block(result: Dictionary, block_key: StringName) -> Dictionary:
	var cache: Dictionary = result.get("_blocks_cache", {})
	for raw in cache.get("blocks", []) as Array:
		var block: Dictionary = raw
		if StringName(str(block.get("key", &""))) == block_key:
			return block
	return {}


func _polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


func _scenario_two_snapshot() -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"alley_review"
	plan.name = "Scenario 2"
	var corners := [
		Vector2(-70.0, -50.0), Vector2(70.0, -50.0), Vector2(70.0, 50.0), Vector2(-70.0, 50.0),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = &"grid"
	plan.params.seed = 9
	plan.params.rear_alleys = true
	plan.params.greenway = true
	plan.sanitise()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot
