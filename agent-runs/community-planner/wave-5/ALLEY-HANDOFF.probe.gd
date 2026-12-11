extends SceneTree
## CP3.4 ALLEY-HANDOFF probe (temporary, read-only; deleted after the handoff report).
##
## Reproduces CP5.5 release scenario 2 (140 x 100 m, grid, seed 9, rear alleys on) and
## answers the alley owner's questions with numbers:
##   1. Why does `AlleyCarver.carve()` refuse `block_a4a86021` (exact reason + geometry)?
##   2. Is the 27.6 m2 "lots outside the buildable area" caused by the refused alley, or
##      does the same block fail with alleys off?
##   3. What do the block's frontage stretches look like (the carve's only input)?
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://systems/community/generation/dev/ALLEY-HANDOFF.probe.gd


func _initialize() -> void:
	var snapshot := _scenario_two_snapshot()
	var params := PlanEvaluator.worker_params(snapshot)
	var result := PlanEvaluator.evaluate(snapshot)
	var graph: Dictionary = result.get("street_graph", {})
	result_boundary = result.get("boundary", PackedVector2Array())
	print("PROBE scenario2: rear_alleys=%s greenway=%s blocks=%d lots=%d alley_edges=%d" % [
		str(params.get("rear_alleys", false)), str(params.get("greenway", false)),
		(result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
		_alley_edges(result).size(),
	])
	_print_graph(graph)
	for raw in result.get("blocks", []) as Array:
		var block_key := StringName(str((raw as Dictionary).get("key", &"")))
		_dig(_full_block(result, block_key), graph, params, result, "alleys_on")
		_coverage(result, block_key, "alleys_on")

	# Same plan, rear alleys off: the control that separates the carve from the greenway.
	var plain := _scenario_two_snapshot()
	(plain["params"] as Dictionary)["rear_alleys"] = false
	var plain_params := PlanEvaluator.worker_params(plain)
	var plain_result := PlanEvaluator.evaluate(plain)
	print("PROBE scenario2 alleys_off: blocks=%d lots=%d alley_edges=%d" % [
		(plain_result.get("blocks", []) as Array).size(),
		(plain_result.get("lots", []) as Array).size(), _alley_edges(plain_result).size(),
	])
	for raw in plain_result.get("blocks", []) as Array:
		var block_key := StringName(str((raw as Dictionary).get("key", &"")))
		_coverage(plain_result, block_key, "alleys_off")
		_dig(_full_block(plain_result, block_key), plain_result.get("street_graph", {}),
			plain_params, plain_result, "alleys_off")

	# The same block with the greenway path edges removed from its frontage graph: does
	# the carve succeed when only the street edges tag the ring?
	for raw in result.get("blocks", []) as Array:
		var row: Dictionary = raw
		var block := {
			"key": StringName(str(row.get("key", &""))),
			"polygon": row.get("polygon", PackedVector2Array()),
			"holes": row.get("holes", []),
			"street_graph": _without_greenway(graph),
			"alley": false,
		}
		var carve := AlleyCarver.carve(block, params)
		print("CONTROL %s without g: edges: carve ok=%s reason=%s" % [
			str(block["key"]), str(carve.get("ok", false)), str(carve.get("reason", "")),
		])

	# Is the fixture or the carve the problem? The same plan with a perimeter street:
	# the block then has two real opposing street frontages.
	for perimeter in [false, true]:
		var variant := _scenario_two_snapshot()
		(variant["params"] as Dictionary)["perimeter_street"] = perimeter
		_summarise(variant, "perimeter_street=%s" % str(perimeter))
	quit(0)


func _summarise(snapshot: Dictionary, label: String) -> void:
	var params := PlanEvaluator.worker_params(snapshot)
	var result := PlanEvaluator.evaluate(snapshot)
	var issues := ValidationGates.run(result, _world())
	var blocking := ValidationGates.blocking(issues)
	print("SUMMARY [%s]: blocks=%d lots=%d alley_edges=%d blocking=%d" % [
		label, (result.get("blocks", []) as Array).size(),
		(result.get("lots", []) as Array).size(), _alley_edges(result).size(), blocking.size(),
	])
	for issue in blocking:
		print("  blocking code=%s target=%s reason=%s" % [
			str(issue.get("code", &"")), str(issue.get("target_key", &"")),
			str(issue.get("reason", "")),
		])
	for raw in result.get("blocks", []) as Array:
		var row: Dictionary = raw
		var key := StringName(str(row.get("key", &"")))
		var block := _full_block(result, key)
		var carve := AlleyCarver.carve(block, params)
		var lots := _lots_of(result, key)
		var kinds := {}
		for lot_raw in lots:
			var kind := str((lot_raw as Dictionary).get("kind", &"lot"))
			kinds[kind] = int(kinds.get(kind, 0)) + 1
		var coverage := LotTiler.check_coverage(block, lots)
		var outside := 0.0
		for o in coverage.get("outside", []) as Array:
			outside += float((o as Dictionary).get("area_m2", 0.0))
		var overlap := 0.0
		for o in coverage.get("overlaps", []) as Array:
			overlap += float((o as Dictionary).get("area_m2", 0.0))
		print("  block %s area=%.1f holes=%d alley=%s carve=%s err=%.5f outside=%.2f m2 overlaps=%.2f m2 kinds=%s" % [
			str(key), absf(Geom2D.signed_area(row.get("polygon", PackedVector2Array()))),
			(row.get("holes", []) as Array).size(), str(row.get("alley", false)),
			str(carve.get("reason", "ok")), float(coverage.get("area_error_ratio", 0.0)),
			outside, overlap, var_to_str(kinds),
		])


func _world() -> Dictionary:
	return {
		"bounds": Rect2(-2000.0, -2000.0, 4000.0, 4000.0),
		"plan_id": &"alley_handoff",
		"lot_width_m": 15.2,
		"lot_depth_m": 33.5,
		"communities": [],
		"community_polygons": [],
		"parcel_polygons": [],
		"parcel_ids": [],
		"exclude_parcel_ids": [],
	}


## The full block Dictionary the block stage produced, including its stored `loop`.
## `result["blocks"]` is the public row (key/polygon/holes/alley) and is not enough: the
## carve reads `block["loop"]`, which only the private stage cache still carries.
func _full_block(result: Dictionary, block_key: StringName) -> Dictionary:
	var cache: Dictionary = result.get("_blocks_cache", {})
	for raw in cache.get("blocks", []) as Array:
		var block: Dictionary = raw
		if StringName(str(block.get("key", &""))) == block_key:
			return block
	for raw in result.get("blocks", []) as Array:
		var row: Dictionary = raw
		if StringName(str(row.get("key", &""))) == block_key:
			return {
				"key": block_key,
				"polygon": row.get("polygon", PackedVector2Array()),
				"holes": row.get("holes", []),
				"street_graph": result.get("street_graph", {}),
				"alley": bool(row.get("alley", false)),
			}
	return {}


func _print_graph(graph: Dictionary) -> void:
	var classes := {}
	var widths := {}
	var street_length := 0.0
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var edge_class := str(edge.get("class", &""))
		classes[edge_class] = int(classes.get(edge_class, 0)) + 1
		widths[edge_class] = float(widths.get(edge_class, 0.0)) + float(edge.get("half_width", 0.0))
		if edge_class == "street" or edge_class == "collector" or edge_class == "avenue":
			var points: PackedVector2Array = edge.get("points", PackedVector2Array())
			street_length += _polyline_length(points)
	print("GRAPH edges_by_class=%s half_width_sum=%s street_length=%.2f boundary_area=%.2f" % [
		var_to_str(classes), var_to_str(widths), street_length,
		absf(Geom2D.signed_area(result_boundary)),
	])


var result_boundary := PackedVector2Array()


func _dig(block: Dictionary, graph: Dictionary, params: Dictionary, result: Dictionary,
		label: String) -> void:
	var key := StringName(str(block.get("key", &"")))
	var polygon: PackedVector2Array = block.get("polygon", PackedVector2Array())
	var loop: Dictionary = block.get("loop", {})
	if loop.is_empty():
		loop = FrontageLoop.build(block, graph, params, result_boundary)
	var kinds := {}
	var street_length := 0.0
	var gap_length := 0.0
	print("BLOCK %s [%s] area=%.2f holes=%d ring_vertices=%d loop_len=%.2f flag_alley=%s alley_edges=%d" % [
		str(key), label, absf(Geom2D.signed_area(polygon)), (block["holes"] as Array).size(),
		polygon.size(), float(loop.get("length", 0.0)), str(block.get("alley", false)),
		_alley_edges(result).size(),
	])
	for raw_stretch in loop.get("stretches", []) as Array:
		var stretch: Dictionary = raw_stretch
		var kind := StringName(str(stretch.get("kind", &"")))
		var length := float(stretch["s1"]) - float(stretch["s0"])
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		if kind == FrontageLoop.KIND_STREET:
			street_length += length
		elif kind != FrontageLoop.KIND_ALLEY:
			gap_length += length
		if length >= 1.0:
			print("  stretch %.2f m kind=%s key=%s class=%s" % [
				length, str(kind), str(stretch.get("edge_key", &"")),
				str(stretch.get("class", &"")),
			])
	print("  stretches=%s street_len=%.2f non_street_len=%.2f" % [
		var_to_str(kinds), street_length, gap_length,
	])
	var pair := AlleyCarver._opposing_pair(loop)
	print("  opposing_pair=%s" % var_to_str(pair))
	if not pair.is_empty():
		var spine := AlleyCarver._spine(loop, pair)
		var half_width := AlleyCarver._alley_half_width(params)
		var band := BlockExtractor.band_polygon(spine, half_width)
		print("  spine points=%d length=%.2f band_vertices=%d band_area=%.2f half_width=%.2f" % [
			spine.size(), _polyline_length(spine), band.size(),
			absf(Geom2D.signed_area(band)), half_width,
		])
		var pieces := AlleyCarver._subtract(polygon, band)
		print("  split pieces=%d" % pieces.size())
		for piece in pieces:
			print("    piece area=%.2f depth=%.2f" % [
				absf(Geom2D.signed_area(piece)),
				AlleyCarver._frontage_depth(piece, spine),
			])
	_print_pairs(loop)
	var carve := AlleyCarver.carve(block, params)
	print("  CARVE %s [%s]: ok=%s reason=%s issue=%s" % [
		str(key), label, str(carve.get("ok", false)), str(carve.get("reason", "")),
		var_to_str(carve.get("issues", [])),
	])
	if label == "alleys_on":
		_tile_controls(block, params, result, key)


## What the refused parent block tiles like with the stale `alley` flag on (today) versus
## off (the flag `_carve_alleys` should have left behind). `full_depth` in LotTiler is read
## from that flag, so this isolates the flag's contribution to the lot geometry.
func _tile_controls(block: Dictionary, params: Dictionary, result: Dictionary, key: StringName) -> void:
	for flag in [true, false]:
		var copy: Dictionary = block.duplicate(true)
		copy["alley"] = flag
		var lots := LotTiler.tile(copy, params)
		var kinds := {}
		var access := {}
		for raw in lots:
			var lot: Dictionary = raw
			var kind := str(lot.get("kind", &"lot"))
			kinds[kind] = int(kinds.get(kind, 0)) + 1
			if kind == "lot":
				access[str(lot.get("access_edge", &""))] = int(access.get(str(lot.get("access_edge", &"")), 0)) + 1
		var coverage := LotTiler.check_coverage(copy, lots)
		var outside_area := 0.0
		for raw in coverage.get("outside", []) as Array:
			outside_area += float((raw as Dictionary).get("area_m2", 0.0))
		var overlap_area := 0.0
		for raw in coverage.get("overlaps", []) as Array:
			overlap_area += float((raw as Dictionary).get("area_m2", 0.0))
		print("  TILE alley_flag=%s items=%d kinds=%s access=%s coverage_ok=%s err=%.5f outside=%d/%.2f m2 overlaps=%d/%.2f m2" % [
			str(flag), lots.size(), var_to_str(kinds), var_to_str(access),
			str(coverage.get("ok", false)), float(coverage.get("area_error_ratio", 0.0)),
			(coverage.get("outside", []) as Array).size(), outside_area,
			(coverage.get("overlaps", []) as Array).size(), overlap_area,
		])
	print("  production rows for %s: %d (result bag)" % [
		str(key), _lots_of(result, key).size(),
	])


func _lots_of(result: Dictionary, block_key: StringName) -> Array:
	var out: Array = []
	for raw in result.get("lots", []) as Array:
		if StringName(str((raw as Dictionary).get("block_key", &""))) == block_key:
			out.append(raw)
	return out


## Every buildable pair the carve could choose, with the score it would get: what a rule
## change (boundary no longer buildable) would actually select.
func _print_pairs(loop: Dictionary) -> void:
	var stretches: Array = loop.get("stretches", [])
	for i in stretches.size():
		var first: Dictionary = stretches[i]
		var first_kind := StringName(str(first.get("kind", &"")))
		if not AlleyCarver._buildable(first_kind):
			continue
		var first_len := float(first["s1"]) - float(first["s0"])
		var first_mid := FrontageLoop.point_at(loop, (float(first["s0"]) + float(first["s1"])) * 0.5)
		var first_normal := FrontageLoop.inward_normal_at(loop, (float(first["s0"]) + float(first["s1"])) * 0.5)
		for j in range(i + 1, stretches.size()):
			var second: Dictionary = stretches[j]
			var second_kind := StringName(str(second.get("kind", &"")))
			if not AlleyCarver._buildable(second_kind):
				continue
			var second_len := float(second["s1"]) - float(second["s0"])
			var second_mid := FrontageLoop.point_at(loop, (float(second["s0"]) + float(second["s1"])) * 0.5)
			var second_normal := FrontageLoop.inward_normal_at(loop, (float(second["s0"]) + float(second["s1"])) * 0.5)
			var opposing := -first_normal.dot(second_normal)
			print("  pair %d(%s %.2f m %s) x %d(%s %.2f m %s): opposing=%.3f score=%.2f accepted=%s" % [
				i, str(first_kind), first_len, str(first.get("edge_key", &"")),
				j, str(second_kind), second_len, str(second.get("edge_key", &"")),
				opposing, minf(first_len, second_len) * maxf(opposing, 0.0), str(opposing >= 0.2),
			])


func _coverage(result: Dictionary, block_key: StringName, label: String) -> void:
	var rows: Array = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("block_key", &""))) == block_key:
			rows.append(lot)
	var block := {}
	for raw in result.get("blocks", []) as Array:
		if StringName(str((raw as Dictionary).get("key", &""))) == block_key:
			block = raw
			break
	var kinds := {}
	var access := {}
	for raw in rows:
		var lot: Dictionary = raw
		var kind := str(lot.get("kind", &"lot"))
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		if StringName(str(lot.get("kind", &"lot"))) == &"lot":
			var key := str(lot.get("access_edge", &""))
			access[key] = int(access.get(key, 0)) + 1
	var coverage := LotTiler.check_coverage(block, rows)
	print("COVERAGE %s [%s]: ok=%s err=%.5f kinds=%s sellable_access=%s" % [
		str(block_key), label, str(coverage.get("ok", false)),
		float(coverage.get("area_error_ratio", 0.0)), var_to_str(kinds), var_to_str(access),
	])
	for raw in coverage.get("overlaps", []) as Array:
		var overlap: Dictionary = raw
		print("  overlap items %d x %d = %.2f m2" % [
			int(overlap.get("a", -1)), int(overlap.get("b", -1)),
			float(overlap.get("area_m2", 0.0)),
		])
	for raw in coverage.get("outside", []) as Array:
		var outside: Dictionary = raw
		print("  outside %s (%s) = %.2f m2" % [
			str(outside.get("key", &"")), str(outside.get("reason", &"")),
			float(outside.get("area_m2", 0.0)),
		])
	for raw in coverage.get("untyped", []) as Array:
		var untyped: Dictionary = raw
		print("  untyped %s = %.2f m2" % [
			str(untyped.get("reason", &"")), float(untyped.get("area_m2", 0.0)),
		])


func _alley_edges(result: Dictionary) -> Array:
	var out: Array = []
	for raw in result.get("street_graph", {}).get("edges", []):
		if StringName(str((raw as Dictionary).get("class", &""))) == &"alley":
			out.append(raw)
	return out


func _without_greenway(graph: Dictionary) -> Dictionary:
	var out := graph.duplicate(true)
	var edges: Array = []
	for raw in out.get("edges", []) as Array:
		if not String(str((raw as Dictionary).get("key", &""))).begins_with("g:"):
			edges.append(raw)
	out["edges"] = edges
	return out


func _polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


func _scenario_two_snapshot() -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"alley_handoff"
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
