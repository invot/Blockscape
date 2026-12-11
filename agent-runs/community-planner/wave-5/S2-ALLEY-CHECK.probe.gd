extends SceneTree
## Read-only check of the wave-6 S2-R2 release fixture under the ALLEY-ENDS gate.
## Reproduces the exact fixture (180 x 120, edge0/edge2 t=0.2/0.5/0.8 road entries,
## grid, seed 9, rear_alleys + greenway) and reports, per block: the ranked pair, the
## spine, `carve()` after the endpoint gate, the end rule, and whether the join was
## measured on the chord or on the spine's local end tangent. Then it splits the
## "alley access" lots into lots whose FRONTAGE is the alley and lots whose REAR
## reaches the alley - only the second group owes `garage = rear_alley`.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-5/S2-ALLEY-CHECK.probe.gd

var _evaluator: GDScript = null
var _tiler: GDScript = null
var _carver: GDScript = null
var _frontage: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_tiler = load("res://systems/community/generation/LotTiler.gd") as GDScript
	_carver = load("res://systems/community/generation/AlleyCarver.gd") as GDScript
	_frontage = load("res://systems/community/generation/FrontageLoop.gd") as GDScript
	if _evaluator == null or _tiler == null or _carver == null or _frontage == null:
		push_error("probe: cannot load the planner pipeline")
		quit(1)
		return
	var entries := [[0, 0.2, 0], [0, 0.5, 0], [0, 0.8, 0],
		[2, 0.2, 0], [2, 0.5, 0], [2, 0.8, 0]]
	var snapshot := _rect(180.0, 120.0, {
		"pattern": "grid", "seed": 9, "rear_alleys": true, "greenway": true,
	}, entries)
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	_report(result, snapshot)
	# Normal-player candidates: roads through the area on all four sides so the blocks
	# between them front streets on every side (the canonical four-street block).
	_candidate("C1_180x120_2x2", 180.0, 120.0, [[0, 0.34, 0], [0, 0.66, 0], [2, 0.34, 0], [2, 0.66, 0],
		[3, 0.34, 0], [3, 0.66, 0], [1, 0.34, 0], [1, 0.66, 0]])
	_candidate("C2_180x120_cross", 180.0, 120.0, [[0, 0.25, 0], [0, 0.75, 0], [2, 0.25, 0], [2, 0.75, 0],
		[3, 0.5, 0], [1, 0.5, 0]])
	_candidate("C3_160x120_2x2", 160.0, 120.0, [[0, 0.34, 0], [0, 0.66, 0], [2, 0.34, 0], [2, 0.66, 0],
		[3, 0.34, 0], [3, 0.66, 0], [1, 0.34, 0], [1, 0.66, 0]])
	_candidate("C4_240x160_3x3", 240.0, 160.0, [[0, 0.25, 0], [0, 0.5, 0], [0, 0.75, 0],
		[2, 0.25, 0], [2, 0.5, 0], [2, 0.75, 0],
		[3, 0.25, 0], [3, 0.5, 0], [3, 0.75, 0],
		[1, 0.25, 0], [1, 0.5, 0], [1, 0.75, 0]])
	var plain := {"greenway": false}
	_candidate("C5_180x120_2x2_nogreen", 180.0, 120.0, [[0, 0.34, 0], [0, 0.66, 0], [2, 0.34, 0], [2, 0.66, 0],
		[3, 0.34, 0], [3, 0.66, 0], [1, 0.34, 0], [1, 0.66, 0]], plain)
	_candidate("C6_120x90_2x2_nogreen", 120.0, 90.0, [[0, 0.34, 0], [0, 0.66, 0], [2, 0.34, 0], [2, 0.66, 0],
		[3, 0.34, 0], [3, 0.66, 0], [1, 0.34, 0], [1, 0.66, 0]], plain)
	quit(0)


func _candidate(name: String, width: float, depth: float, entries: Array, overrides: Dictionary = {}) -> void:
	var base := {"pattern": "grid", "seed": 9, "rear_alleys": true, "greenway": true}
	for key in overrides.keys():
		base[key] = overrides[key]
	var snapshot := _rect(width, depth, base, entries)
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	var params: Dictionary = snapshot.get("params", {}) as Dictionary
	var alley_edges: Array = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(str(edge.get("key", &"")))
	var extractor: GDScript = load("res://systems/community/generation/BlockExtractor.gd") as GDScript
	var blocks: Array = extractor.call("extract", result.get("boundary", PackedVector2Array()),
		result.get("street_graph", {}), [], params)
	var rows: Array = []
	var pre_gate := 0
	var four_sided := 0
	for raw in blocks:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var carve: Dictionary = _carver.call("carve", block, params)
		var pair: Dictionary = _carver.call("_opposing_pair", loop)
		var killer := false
		if not pair.is_empty():
			var spine: PackedVector2Array = _carver.call("_spine", loop, pair)
			killer = _would_carve_before_gate(block, loop, spine, params)
			if killer:
				pre_gate += 1
		var kinds := _kinds(loop)
		var street_sides := 0
		for entry in kinds:
			if str(entry).begins_with("street"):
				street_sides += 1
		if street_sides >= 4:
			four_sided += 1
		rows.append("%s ok=%s reason=%s pre_gate=%s sides=%d kinds=%s" % [str(block.get("key", &"")),
			str(carve.get("ok", false)), str(carve.get("reason", "")), str(killer), street_sides, str(kinds)])
	print("CAND %s: blocks=%d lots=%d alley_edges=%d four_sided=%d pre_gate_would_carve=%d %s" % [name,
		blocks.size(), (result.get("lots", []) as Array).size(), alley_edges.size(), four_sided,
		pre_gate, str(alley_edges)])
	for row in rows:
		print("  CAND %s %s" % [name, str(row)])


func _report(result: Dictionary, snapshot: Dictionary) -> void:
	var params: Dictionary = snapshot.get("params", {}) as Dictionary
	var graph_edges: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	var alley_edges: Array = []
	for raw in graph_edges:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(edge)
	print("S2 blocks=%d lots=%d graph_edges=%d alley_edges=%d keys=%s" % [
		(result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
		graph_edges.size(), alley_edges.size(),
		str(_keys(alley_edges)),
	])
	var carved := 0
	var refused := 0
	var pre_gate_carves := 0
	# `result["blocks"]` is the post-tiling core/remnant list; the carve stage runs on the
	# blocks extracted from the boundary, so reproduce that extraction for the check.
	var extractor: GDScript = load("res://systems/community/generation/BlockExtractor.gd") as GDScript
	var raw_blocks: Array = extractor.call("extract", result.get("boundary", PackedVector2Array()),
		result.get("street_graph", {}), [], params)
	for raw in raw_blocks:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var pair: Dictionary = _carver.call("_opposing_pair", loop)
		var spine := PackedVector2Array()
		var pair_text := "-"
		if not pair.is_empty():
			spine = _carver.call("_spine", loop, pair)
			pair_text = "%d/%d" % [int(pair["a"]), int(pair["b"])]
		var carve: Dictionary = _carver.call("carve", block, params)
		if bool(carve.get("ok", false)):
			carved += 1
		else:
			refused += 1
		var shape := _spine_shape(spine)
		var pre_gate := false
		var end_code := &""
		var join := {"chord_a": 0.0, "chord_b": 0.0, "local_a": 0.0, "local_b": 0.0}
		if not pair.is_empty():
			var ends: Dictionary = _carver.call("validate_alley_line", block,
				PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
			end_code = StringName(str(ends.get("code", &"")))
			join = _joins(loop, spine)
			pre_gate = _would_carve_before_gate(block, loop, spine, params)
			if pre_gate and not bool(carve.get("ok", false)):
				pre_gate_carves += 1
		print("  block %s alley_flag=%s kinds=%s pair=%s carve_ok=%s reason=%s pre_gate=%s ends=%s spine=%d bend=%.1f chord_vs_end=%.1f/%.1f" % [
			str(block.get("key", &"")), str(block.get("alley", false)), str(_kinds(loop)), pair_text,
			str(carve.get("ok", false)), str(carve.get("reason", "")), str(pre_gate), str(end_code),
			spine.size(), float(shape["bend"]), float(shape["deg_a"]), float(shape["deg_b"]),
		])
		if not pair.is_empty():
			print("    join_chord=%.1f/%.1f join_local=%.1f/%.1f" % [
				float(join["chord_a"]), float(join["chord_b"]),
				float(join["local_a"]), float(join["local_b"]),
			])
	print("S2 carve: ok=%d refused=%d pre_gate_would_carve_but_refused=%d" % [carved, refused, pre_gate_carves])
	_classify_lots(result)
	_land(result)


## frontage-on-alley vs rear-on-alley. `access_edge` starts `a:` for BOTH: a lot whose
## frontage is the alley copies it from `frontage_edge`; a lot whose rear reaches the
## alley has a street frontage. Only the second group owes `garage = rear_alley`.
func _classify_lots(result: Dictionary) -> void:
	var front_on_alley := 0
	var rear_on_alley := 0
	var front_wrong: Array = []
	var rear_wrong: Array = []
	var by_block := {}
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		var access := str(lot.get("access_edge", ""))
		var frontage := str(lot.get("frontage_edge", ""))
		if not access.begins_with("a:") and not frontage.begins_with("a:"):
			continue
		var garage := str(lot.get("garage", ""))
		var pinned := bool(lot.get("pinned", false))
		var row := "%s frontage=%s access=%s garage=%s pinned=%s" % [
			str(lot.get("key", "")), frontage, access, garage, str(pinned),
		]
		var block_key := str(lot.get("block_key", ""))
		if not by_block.has(block_key):
			by_block[block_key] = {"front": 0, "rear": 0, "front_bad": 0, "rear_bad": 0}
		if frontage.begins_with("a:"):
			front_on_alley += 1
			by_block[block_key]["front"] += 1
			# A lot fronting the lane parks on its frontage; `front` is correct.
			if garage == "rear_alley":
				front_wrong.append(row)
				by_block[block_key]["front_bad"] += 1
		else:
			rear_on_alley += 1
			by_block[block_key]["rear"] += 1
			if garage != "rear_alley" or pinned:
				rear_wrong.append(row)
				by_block[block_key]["rear_bad"] += 1
	print("S2 lots: frontage_on_alley=%d (garage rear_alley: %d) rear_on_alley=%d (garage != rear_alley or pinned: %d)" % [
		front_on_alley, front_wrong.size(), rear_on_alley, rear_wrong.size(),
	])
	for key in by_block.keys():
		var row: Dictionary = by_block[key]
		print("  %s front_on_alley=%d rear_on_alley=%d rear_bad=%d" % [
			str(key), int(row["front"]), int(row["rear"]), int(row["rear_bad"]),
		])
	for row in rear_wrong:
		print("  REAR-BAD %s" % str(row))
	for row in front_wrong:
		print("  FRONT-ANOMALY %s" % str(row))


func _land(result: Dictionary) -> void:
	var cover_bad := 0
	var overlaps := 0
	var outside := 0.0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var rows: Array = []
		for lot_raw in result.get("lots", []) as Array:
			var lot: Dictionary = lot_raw
			if StringName(str(lot.get("block_key", &""))) == StringName(str(block.get("key", &""))):
				rows.append(lot)
		var coverage: Dictionary = _tiler.call("check_coverage", block, rows)
		if not bool(coverage.get("ok", false)):
			cover_bad += 1
		overlaps += (coverage.get("overlaps", []) as Array).size()
		for row_out in coverage.get("outside", []) as Array:
			outside += float((row_out as Dictionary).get("area_m2", 0.0))
	print("S2 land: cover_bad=%d overlaps=%d outside=%.2f m2" % [cover_bad, overlaps, outside])


## The split+depth half of `carve()`, without the endpoint gate: exactly the blocks the
## gate newly refuses but the old carve would have accepted.
func _would_carve_before_gate(
	block: Dictionary, _loop: Dictionary, spine: PackedVector2Array, params: Dictionary
) -> bool:
	var half_width := float(_carver.call("_alley_half_width", params))
	var min_depth := float(params.get("min_lot_depth_m", 15.0))
	var band: PackedVector2Array = _carver.call("_make_band", spine, half_width) if false else PackedVector2Array()
	var block_script: GDScript = load("res://systems/community/generation/BlockExtractor.gd") as GDScript
	band = block_script.call("band_polygon", spine, half_width)
	if band.size() < 3:
		return false
	var outer: PackedVector2Array = _frontage.call("polygon_of", block.get("polygon", PackedVector2Array()))
	var pieces: Array = _carver.call("_subtract", outer, band)
	var halves: Array[PackedVector2Array] = []
	for piece in pieces:
		if Geom2D.signed_area(piece) <= 0.0:
			continue
		if absf(Geom2D.signed_area(piece)) < 40.0:
			continue
		halves.append(piece)
	if halves.size() != 2:
		return false
	var depth_a := float(_carver.call("_frontage_depth", halves[0], spine))
	var depth_b := float(_carver.call("_frontage_depth", halves[1], spine))
	return minf(depth_a, depth_b) >= min_depth


func _kinds(loop: Dictionary) -> Array:
	var out: Array = []
	for raw in loop.get("stretches", []) as Array:
		var stretch: Dictionary = raw
		out.append("%s %.1f" % [str(stretch.get("kind", &"")), float(stretch["s1"]) - float(stretch["s0"])])
	return out


## Chord direction vs each end segment's own direction, and total bend.
func _spine_shape(spine: PackedVector2Array) -> Dictionary:
	var out := {"bend": 0.0, "deg_a": 0.0, "deg_b": 0.0}
	if spine.size() < 3:
		return out
	var chord := (spine[spine.size() - 1] - spine[0]).normalized()
	var first := (spine[1] - spine[0]).normalized()
	var last := (spine[spine.size() - 1] - spine[spine.size() - 2]).normalized()
	out["deg_a"] = rad_to_deg(acos(clampf(chord.dot(first), -1.0, 1.0)))
	out["deg_b"] = rad_to_deg(acos(clampf(chord.dot(last), -1.0, 1.0)))
	for i in spine.size() - 2:
		var d0 := (spine[i + 1] - spine[i]).normalized()
		var d1 := (spine[i + 2] - spine[i + 1]).normalized()
		out["bend"] = maxf(float(out["bend"]), rad_to_deg(acos(clampf(d0.dot(d1), -1.0, 1.0))))
	return out


## The join angle `validate_alley_line` measures (chord) vs the one the real spine ends
## make (local end segment).
func _joins(loop: Dictionary, spine: PackedVector2Array) -> Dictionary:
	var out := {"chord_a": 0.0, "chord_b": 0.0, "local_a": 0.0, "local_b": 0.0}
	if spine.size() < 2:
		return out
	var s_a := float(_carver.call("nearest_s", loop, spine[0]))
	var s_b := float(_carver.call("nearest_s", loop, spine[spine.size() - 1]))
	var tan_a := _frontage.call("tangent_at", loop, s_a) as Vector2
	var tan_b := _frontage.call("tangent_at", loop, s_b) as Vector2
	var chord := (spine[spine.size() - 1] - spine[0]).normalized()
	var local_a := (spine[1] - spine[0]).normalized()
	var local_b := (spine[spine.size() - 1] - spine[spine.size() - 2]).normalized()
	out["chord_a"] = float(_carver.call("_join_deg", chord, tan_a))
	out["chord_b"] = float(_carver.call("_join_deg", -chord, tan_b))
	out["local_a"] = float(_carver.call("_join_deg", local_a, tan_a))
	out["local_b"] = float(_carver.call("_join_deg", -local_b, tan_b))
	return out


func _keys(rows: Array) -> Array:
	var out: Array = []
	for raw in rows:
		out.append(str((raw as Dictionary).get("key", &"")))
	return out


func _rect(width: float, depth: float, params: Dictionary, entries: Array) -> Dictionary:
	var plan_script := load("res://data/community/CommunityPlan.gd") as GDScript
	var edge_script := load("res://data/community/CommunityEdge.gd") as GDScript
	var entry_script := load("res://data/community/EntryNode.gd") as GDScript
	var params_script := load("res://data/community/PlanParams.gd") as GDScript
	var plan: Resource = plan_script.new()
	plan.set("id", &"s2_alley_check")
	plan.set("name", "S2 alley check")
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
