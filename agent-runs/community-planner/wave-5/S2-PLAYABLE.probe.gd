extends SceneTree
## S2-PLAYABLE: a normal-player street setup built from actual StreetEdit `add_edge` records.
## Six nodes, seven streets, two enclosed 80 x 80 m cells whose four sides are all streets, so
## each cell carries a legitimate rear alley (spine between two opposite streets, both ends on
## the other two streets). Also compares the gate's CHORD join with the spine's LOCAL end
## tangent on a curved block, to size the tangent seam.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-5/S2-PLAYABLE.probe.gd

var _evaluator: GDScript = null
var _tiler: GDScript = null
var _carver: GDScript = null
var _frontage: GDScript = null
var _extractor: GDScript = null


func _initialize() -> void:
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	_tiler = load("res://systems/community/generation/LotTiler.gd") as GDScript
	_carver = load("res://systems/community/generation/AlleyCarver.gd") as GDScript
	_frontage = load("res://systems/community/generation/FrontageLoop.gd") as GDScript
	_extractor = load("res://systems/community/generation/BlockExtractor.gd") as GDScript
	if _evaluator == null or _tiler == null or _carver == null or _frontage == null or _extractor == null:
		push_error("probe: cannot load the planner pipeline")
		quit(1)
		return
	# Two 60 x 60 m cells whose four sides are streets, drawn as StreetEdit add_edge records.
	# No road entry yet: Gate 2 stays an advisory, and the alley geometry is what this probe
	# measures. A player would add the connection in the same session.
	# One real road entry (edge 0, middle) so Gate 2 is met and the network is usable.
	var snapshot := _rect(200.0, 120.0, {"rear_alleys": true, "greenway": false}, [[0, 0.5, 0]])
	var base: Dictionary = _evaluator.call("evaluate", snapshot)
	var entry_key := _entry_key(base)
	if entry_key == &"":
		push_error("probe: the road entry did not produce an entry node")
		quit(1)
		return
	var records := _grid_records(entry_key)
	# The generated grid would cut the cells into slivers; the fixture is the player's own
	# drawn streets, so delete every generated `g:` edge by its actual key.
	for raw in (base.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if String(key).begins_with("g:"):
			records.append({"kind": &"delete_edge", "key": key})
	snapshot["overrides"] = records
	var result: Dictionary = _evaluator.call("evaluate", snapshot)
	_report(result, snapshot)
	_control_extract()
	_curved_spine_scan()
	quit(0)


## cp34's known-good control: a 120 x 70 block with four streets 6 m outside it.
func _control_extract() -> void:
	var rect := PackedVector2Array([Vector2(0, 0), Vector2(120, 0), Vector2(120, 70), Vector2(0, 70)])
	var hw := 6.0
	var graph := {
		"version": 1, "nodes": [], "issues": [],
		"edges": [
			_edge(&"s_bottom", PackedVector2Array([Vector2(-30, -hw), Vector2(150, -hw)])),
			_edge(&"s_right", PackedVector2Array([Vector2(120 + hw, 100), Vector2(120 + hw, -30)])),
			_edge(&"s_top", PackedVector2Array([Vector2(150, 70 + hw), Vector2(-30, 70 + hw)])),
			_edge(&"s_left", PackedVector2Array([Vector2(-hw, -30), Vector2(-hw, 100)])),
		],
	}
	var params := {"lot_width_m": 15.0, "lot_depth_m": 35.0, "garage": &"front",
		"rear_alleys": true, "min_lot_depth_m": 15.2}
	var inside := PackedVector2Array([Vector2(-90, -50), Vector2(90, -50), Vector2(90, 50), Vector2(-90, 50)])
	var inside_graph := {
		"version": 1, "nodes": [], "issues": [],
		"edges": [
			_edge(&"v1", PackedVector2Array([Vector2(-76, -36), Vector2(-76, 36)])),
			_edge(&"v2", PackedVector2Array([Vector2(-4, -36), Vector2(-4, 36)])),
			_edge(&"v3", PackedVector2Array([Vector2(4, -36), Vector2(4, 36)])),
			_edge(&"v4", PackedVector2Array([Vector2(76, -36), Vector2(76, 36)])),
			_edge(&"h1", PackedVector2Array([Vector2(-76, 36), Vector2(76, 36)])),
			_edge(&"h2", PackedVector2Array([Vector2(-76, -36), Vector2(76, -36)])),
		],
	}
	var inside_blocks: Array = _extractor.call("extract", inside, inside_graph, [], params)
	print("CONTROL inside_blocks=%d" % inside_blocks.size())
	for raw in inside_blocks:
		var b: Dictionary = raw
		print("  CONTROL-in %s area=%.1f" % [str(b.get("key", &"")),
			absf(Geom2D.signed_area(b.get("polygon", PackedVector2Array())))])
	var single := {
		"version": 1, "nodes": [], "issues": [],
		"edges": [_edge(&"only", PackedVector2Array([Vector2(0, -36), Vector2(0, 36)]))],
	}
	var single_blocks: Array = _extractor.call("extract", inside, single, [], params)
	print("CONTROL single_blocks=%d" % single_blocks.size())
	for raw in single_blocks:
		var b: Dictionary = raw
		print("  CONTROL-single %s area=%.1f" % [str(b.get("key", &"")),
			absf(Geom2D.signed_area(b.get("polygon", PackedVector2Array())))])
	var blocks: Array = _extractor.call("extract", rect, graph, [], params)
	print("CONTROL blocks=%d" % blocks.size())
	for raw in blocks:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var carve: Dictionary = _carver.call("carve", block, params)
		print("  CONTROL %s area=%.1f kinds=%s carve_ok=%s reason=%s" % [str(block.get("key", &"")),
			absf(Geom2D.signed_area(block.get("polygon", PackedVector2Array()))), str(_kinds(loop)),
			str(carve.get("ok", false)), str(carve.get("reason", ""))])


func _entry_key(result: Dictionary) -> StringName:
	for raw in (result.get("street_graph", {}) as Dictionary).get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) == &"entry":
			return StringName(str(node.get("key", &"")))
	return &""


## A full grid with one shared node at every crossing (no coincident unconnected bands):
## verticals at x -76, -4, 4, 76 from boundary y=-60 to y=60, horizontals at y -36, 36 from
## boundary x=-100 to 100, all broken at their shared nodes; plus a connector from the real
## road entry at (0,-60) to the bottom horizontal. Cells: x -76..-4 and 4..76, y -36..36,
## each with a street on all four sides.
func _grid_records(entry_key: StringName) -> Array:
	var xs := [-100.0, -76.0, -4.0, 0.0, 4.0, 76.0, 100.0]
	var verticals := [-76.0, -4.0, 4.0, 76.0]
	var ys := [-60.0, -36.0, 36.0, 60.0]
	var specs: Array = []
	# Horizontals, split at every vertical (and at x=0, where the entry connector joins).
	for y in [-36.0, 36.0]:
		for i in xs.size() - 1:
			specs.append([Vector2(xs[i], y), Vector2(xs[i + 1], y)])
	# Verticals, split at both horizontals.
	for x in verticals:
		for i in ys.size() - 1:
			specs.append([Vector2(x, ys[i]), Vector2(x, ys[i + 1])])
	# Connector: the real entry node to the bottom horizontal's x=0 node.
	var out: Array = []
	var index := 0
	for raw_point in specs:
		var pair: Array = raw_point
		var a: Vector2 = pair[0]
		var b: Vector2 = pair[1]
		out.append(_record(StringName("m:edge:%d" % index), _nk(a), a, _nk(b), b))
		index += 1
	out.append(_record(StringName("m:edge:%d" % index), entry_key, Vector2(0.0, -60.0),
		_nk(Vector2(0.0, -36.0)), Vector2(0.0, -36.0)))
	return out


func _nk(point: Vector2) -> StringName:
	return StringName("m:node:%d_%d" % [int(round(point.x * 10.0)), int(round(point.y * 10.0))])


func _record(key: StringName, a: StringName, a_pos: Vector2, b: StringName, b_pos: Vector2) -> Dictionary:
	return {
		"kind": &"add_edge", "key": key, "a": a, "b": b,
		"class": &"local", "profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"a_pos": a_pos, "a_kind": &"junction", "b_pos": b_pos, "b_kind": &"junction",
	}


func _report(result: Dictionary, snapshot: Dictionary) -> void:
	var params: Dictionary = snapshot.get("params", {}) as Dictionary
	var graph_rows: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	var codes: Array = []
	for raw_issue in result.get("issues", []) as Array:
		codes.append("%s:%s" % [str((raw_issue as Dictionary).get("code", &"")),
			str((raw_issue as Dictionary).get("reason", ""))])
	print("PLAY graph_edges=%d issues=%s" % [graph_rows.size(), str(codes)])
	for raw_edge in graph_rows:
		var edge: Dictionary = raw_edge
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		print("  edge %s class=%s half=%.1f pts=%d at=%s->%s poly=%s" % [str(edge.get("key", &"")),
			str(edge.get("class", &"")), float(edge.get("half_width", 0.0)), points.size(),
			str(edge.get("a", &"")), str(edge.get("b", &"")), str(points)])
	for raw_block in result.get("blocks", []) as Array:
		var block: Dictionary = raw_block
		print("  block_area %s = %.1f m2" % [str(block.get("key", &"")),
			absf(Geom2D.signed_area(block.get("polygon", PackedVector2Array())))])
	var alley_edges: Array = []
	for raw in graph_rows:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			alley_edges.append(edge)
	print("PLAY blocks=%d lots=%d alley_edges=%d keys=%s" % [
		(result.get("blocks", []) as Array).size(), (result.get("lots", []) as Array).size(),
		alley_edges.size(), str(_keys(alley_edges)),
	])
	var mine: Array = _extractor.call("extract", result.get("boundary", PackedVector2Array()),
		result.get("street_graph", {}), [], params)
	var min_join := 180.0
	for raw in mine:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var pair: Dictionary = _carver.call("_opposing_pair", loop)
		var carve: Dictionary = _carver.call("carve", block, params)
		var ends := &"-"
		var joins := {"chord_a": 0.0, "chord_b": 0.0, "local_a": 0.0, "local_b": 0.0}
		if not pair.is_empty():
			var spine: PackedVector2Array = _carver.call("_spine", loop, pair)
			var checked: Dictionary = _carver.call("validate_alley_line", block,
				PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
			ends = StringName(str(checked.get("code", &"")))
			joins = _joins(loop, spine)
			if bool(carve.get("ok", false)):
				min_join = minf(min_join, minf(float(joins["chord_a"]), float(joins["chord_b"])))
		print("  block %s kinds=%s carve_ok=%s reason=%s halves=%d ends=%s join_chord=%.1f/%.1f join_local=%.1f/%.1f" % [
			str(block.get("key", &"")), str(_kinds(loop)), str(carve.get("ok", false)),
			str(carve.get("reason", "")), (carve.get("halves", []) as Array).size(), str(ends),
			float(joins["chord_a"]), float(joins["chord_b"]),
			float(joins["local_a"]), float(joins["local_b"]),
		])
	_gate3(result, params)
	_lots(result)
	_land(result)


## Gate 3 on the carved alleys: re-extract the plan from the graph WITHOUT the alley edges
## (the alley edges are added by the carve), then measure each spine's joins per end.
func _gate3(result: Dictionary, params: Dictionary) -> void:
	var clean: Dictionary = (result.get("street_graph", {}) as Dictionary).duplicate(true)
	var kept: Array = []
	for raw in (clean.get("edges", []) as Array):
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) != &"alley":
			kept.append(edge)
	clean["edges"] = kept
	var blocks: Array = _extractor.call("extract", result.get("boundary", PackedVector2Array()),
		clean, [], params)
	var rows: Array = []
	var min_join := 180.0
	for raw in blocks:
		var block: Dictionary = raw
		var loop: Dictionary = _tiler.call("loop_for", block, params)
		var pair: Dictionary = _carver.call("_opposing_pair", loop)
		if pair.is_empty():
			continue
		var carve: Dictionary = _carver.call("carve", block, params)
		if not bool(carve.get("ok", false)):
			continue
		var spine: PackedVector2Array = _carver.call("_spine", loop, pair)
		var joins := _joins(loop, spine)
		var low := minf(float(joins["local_a"]), float(joins["local_b"]))
		min_join = minf(min_join, low)
		rows.append("%s %.1f/%.1f" % [str(block.get("key", &"")), float(joins["local_a"]),
			float(joins["local_b"])])
	print("PLAY gate3: carved_blocks=%s min_join=%.1f deg (floor 45)" % [str(rows), min_join])


## DESIGN 6.4: a lot whose access is the alley is `rear_alley`; a user pin wins.
func _lots(result: Dictionary) -> void:
	var total := 0
	var by_access := 0
	var rear := 0
	var front := 0
	var pinned := 0
	var mismatch: Array = []
	var by_block := {}
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		total += 1
		var access := str(lot.get("access_edge", ""))
		if not access.begins_with("a:"):
			continue
		by_access += 1
		var garage := str(lot.get("garage", ""))
		var is_pinned := bool(lot.get("pinned", false))
		if is_pinned:
			pinned += 1
		if garage == "rear_alley":
			rear += 1
		else:
			front += 1
			mismatch.append("%s frontage=%s garage=%s pinned=%s" % [
				str(lot.get("key", "")), str(lot.get("frontage_edge", "")), garage, str(is_pinned),
			])
		var row := str(lot.get("block_key", ""))
		if not by_block.has(row):
			by_block[row] = {"access": 0, "rear": 0, "front": 0}
		by_block[row]["access"] += 1
		if garage == "rear_alley":
			by_block[row]["rear"] += 1
		else:
			by_block[row]["front"] += 1
	print("PLAY lots: total=%d alley_access=%d rear_alley=%d front=%d pinned=%d mismatches=%d" % [
		total, by_access, rear, front, pinned, mismatch.size(),
	])
	for key in by_block.keys():
		var row: Dictionary = by_block[key]
		print("  %s access=%d rear=%d front=%d" % [str(key), int(row["access"]),
			int(row["rear"]), int(row["front"])])
	for row in mismatch:
		print("  GARAGE-MISMATCH %s" % str(row))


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
	print("PLAY land: cover_bad=%d overlaps=%d outside=%.2f m2" % [cover_bad, overlaps, outside])


## A family of blocks with a curved top street: the spine bends, so its end segments differ
## from the chord the gate measures. Prints both joins per end for each apex height.
func _curved_spine_scan() -> void:
	for apex in [30.0, 45.0, 60.0, 75.0, 90.0]:
		_curved_spine_case(apex)


func _curved_spine_case(apex: float) -> void:
	var bottom_left := Vector2(-60.0, -35.0)
	var bottom_right := Vector2(60.0, -35.0)
	var top := PackedVector2Array()
	var samples := 12
	for i in samples + 1:
		var t := float(i) / float(samples)
		var x := lerpf(60.0, -60.0, t)
		top.append(Vector2(x, 35.0 + apex * sin(PI * t)))
	var polygon := PackedVector2Array([bottom_left, bottom_right])
	polygon.append(Vector2(60.0, 35.0))
	for i in range(1, top.size() - 1):
		polygon.append(top[i])
	polygon.append(Vector2(-60.0, 35.0))
	var graph := {
		"version": 1,
		"nodes": [],
		"edges": [
			_edge(&"c_bottom", PackedVector2Array([bottom_left, bottom_right])),
			_edge(&"c_top", top),
			_edge(&"c_left", PackedVector2Array([Vector2(-60.0, 35.0), bottom_left])),
			_edge(&"c_right", PackedVector2Array([bottom_right, Vector2(60.0, 35.0)])),
		],
		"issues": [],
	}
	var params := {"lot_width_m": 15.0, "lot_depth_m": 35.0, "garage": &"front",
		"rear_alleys": true, "min_lot_depth_m": 15.2}
	var blocks: Array = _extractor.call("extract", polygon, graph, [], params)
	if blocks.is_empty():
		print("CURVE apex=%.0f blocks=0" % apex)
		return
	var block: Dictionary = blocks[0]
	var loop: Dictionary = _tiler.call("loop_for", block, params)
	var pair: Dictionary = _carver.call("_opposing_pair", loop)
	if pair.is_empty():
		print("CURVE no pair")
		return
	var spine: PackedVector2Array = _carver.call("_spine", loop, pair)
	var checked: Dictionary = _carver.call("validate_alley_line", block,
		PackedVector2Array([spine[0], spine[spine.size() - 1]]), params)
	var joins := _joins(loop, spine)
	var shape := _shape(spine)
	print("CURVE apex=%.0f pts=%d bend=%.1f chord_vs_end=%.1f/%.1f gate_ok=%s code=%s joins chord=%.1f/%.1f local=%.1f/%.1f delta=%.1f/%.1f" % [
		apex, spine.size(), float(shape["bend"]), float(shape["deg_a"]), float(shape["deg_b"]),
		str(checked.get("ok", false)), str(checked.get("code", &"")),
		float(joins["chord_a"]), float(joins["chord_b"]),
		float(joins["local_a"]), float(joins["local_b"]),
		float(joins["local_a"]) - float(joins["chord_a"]),
		float(joins["local_b"]) - float(joins["chord_b"]),
	])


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


func _shape(spine: PackedVector2Array) -> Dictionary:
	var out := {"bend": 0.0, "deg_a": 0.0, "deg_b": 0.0}
	if spine.size() < 3:
		return out
	var chord := (spine[spine.size() - 1] - spine[0]).normalized()
	out["deg_a"] = rad_to_deg(acos(clampf(chord.dot((spine[1] - spine[0]).normalized()), -1.0, 1.0)))
	out["deg_b"] = rad_to_deg(acos(clampf(chord.dot(
		(spine[spine.size() - 1] - spine[spine.size() - 2]).normalized()), -1.0, 1.0)))
	for i in spine.size() - 2:
		var d0 := (spine[i + 1] - spine[i]).normalized()
		var d1 := (spine[i + 2] - spine[i + 1]).normalized()
		out["bend"] = maxf(float(out["bend"]), rad_to_deg(acos(clampf(d0.dot(d1), -1.0, 1.0))))
	return out


func _edge(key: StringName, points: PackedVector2Array) -> Dictionary:
	return {
		"key": key, "a": &"", "b": &"", "class": &"local", "profile_id": &"street",
		"is_curve": points.size() > 2, "bulge": 0.0, "points": points, "half_width": 6.0,
		"source": &"manual", "existing_segment_id": &"",
	}


func _kinds(loop: Dictionary) -> Array:
	var out: Array = []
	for raw in loop.get("stretches", []) as Array:
		var stretch: Dictionary = raw
		out.append("%s %.1f@%s" % [str(stretch.get("kind", &"")),
			float(stretch["s1"]) - float(stretch["s0"]), str(stretch.get("edge_key", &""))])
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
	plan.set("id", &"s2_playable")
	plan.set("name", "S2 playable")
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
