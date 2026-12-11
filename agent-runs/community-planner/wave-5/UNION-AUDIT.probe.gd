extends SceneTree
## UNION-FIX area oracle (temporary, read-only probe; deleted after the report).
##
## Independent of the tiler. It rebuilds the reserve (road bands + junction discs + zones)
## from the plan itself, then checks two things on a sampling grid inside the boundary:
##
##   usable(arith) = sum over blocks of (outer area - hole area)
##   reserve       = boundary - usable(arith)
##   sampled       = fraction of grid points that are usable / reserve / leak
##   usable(arith) / boundary must agree with the sampled usable fraction, and no point may
##   be both usable and reserve (double count) or neither (leak, i.e. land dropped).
##
## Point membership is what proves "no usable land drops": if the extractor had thrown a
## road-loop island away, its points would be leak, not reserve.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/UNION-AUDIT.probe.gd

const SAMPLES := 60
const AREA_TOLERANCE := 0.03

var failures := 0


func _initialize() -> void:
	_note("start")
	var fixtures := [
		["scenario2", _scenario_two_snapshot()],
		["courts", _rect_snapshot(150.0, 150.0, {"pattern": "courts"})],
		["grid_150", _rect_snapshot(150.0, 150.0, {
			"pattern": "grid", "lot_width_m": 9.1, "block_length_m": 90.0,
		})],
	]
	for pair in fixtures:
		_note("fixture " + str(pair[0]))
		_audit(str(pair[0]), pair[1])
	_note("ORACLE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


## Prints and appends to a file: a killed run still leaves its evidence on disk.
func _note(line: String) -> void:
	print(line)
	var file := FileAccess.open("res://agent-runs/community-planner/wave-5/UNION-AUDIT.probe.log",
		FileAccess.READ_WRITE if FileAccess.file_exists("res://agent-runs/community-planner/wave-5/UNION-AUDIT.probe.log") else FileAccess.WRITE)
	if file == null:
		file = FileAccess.open("res://agent-runs/community-planner/wave-5/UNION-AUDIT.probe.log", FileAccess.WRITE)
	if file != null:
		file.seek_end()
		file.store_line(line)
		file.close()


func _audit(name: String, snapshot: Dictionary) -> void:
	var result := PlanEvaluator.evaluate(snapshot)
	var boundary: PackedVector2Array = result.get("boundary", PackedVector2Array())
	var boundary_area := absf(Geom2D.signed_area(boundary))
	var params := PlanEvaluator.worker_params(snapshot)
	var reserve_rings := _reserve_rings(result, params)
	var blocks: Array = result.get("blocks", [])

	var usable := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		var hole_area := 0.0
		for raw_hole in block.get("holes", []) as Array:
			var hole: PackedVector2Array = raw_hole
			hole_area += absf(Geom2D.signed_area(hole))
		usable += absf(Geom2D.signed_area(outer)) - hole_area
	var reserve := boundary_area - usable

	var box := _bounds(boundary)
	var usable_points := 0
	var reserve_points := 0
	var leak := 0
	var both := 0
	for ix in SAMPLES:
		for iy in SAMPLES:
			var point := box.position + Vector2(
				box.size.x * (float(ix) + 0.5) / float(SAMPLES),
				box.size.y * (float(iy) + 0.5) / float(SAMPLES))
			if not Geom2D.point_in_polygon(point, boundary):
				continue
			var in_block := false
			for raw in blocks:
				var block: Dictionary = raw
				var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
				if not Geom2D.point_in_polygon(point, outer):
					continue
				var in_hole := false
				for raw_hole in block.get("holes", []) as Array:
					var hole: PackedVector2Array = raw_hole
					if Geom2D.point_in_polygon(point, hole):
						in_hole = true
						break
				if not in_hole:
					in_block = true
					break
			var in_reserve := false
			for ring in reserve_rings:
				if Geom2D.point_in_polygon(point, ring):
					in_reserve = true
					break
			if in_block and in_reserve:
				both += 1
			elif in_block:
				usable_points += 1
			elif in_reserve:
				reserve_points += 1
			else:
				leak += 1

	var sampled := usable_points + reserve_points + leak + both
	var sampled_usable := float(usable_points) / float(maxi(sampled, 1))
	var arith_usable := usable / maxf(boundary_area, 0.001)
	var delta := absf(sampled_usable - arith_usable)
	_note("AREA %s: boundary=%.2f usable=%.2f reserve=%.2f blocks=%d" % [
		name, boundary_area, usable, reserve, blocks.size(),
	])
	_note("  FRACTION %s: arithmetic usable=%.4f sampled usable=%.4f delta=%.4f" % [
		name, arith_usable, sampled_usable, delta,
	])
	_note("  POINTS %s: sampled=%d usable=%d reserve=%d leak=%d both=%d" % [
		name, sampled, usable_points, reserve_points, leak, both,
	])
	if leak > 0 or both > 0:
		_note("  FAIL %s: %d leaked points, %d double-counted points" % [name, leak, both])
		failures += 1
	if delta > AREA_TOLERANCE:
		_note("  FAIL %s: usable fraction disagrees with sampled membership (%.4f)" % [name, delta])
		failures += 1


## Road bands, junction discs and zones, rebuilt from the result (no merging needed: a point
## in two overlapping rings is still one reserve point, and the fraction test is sampling).
func _reserve_rings(result: Dictionary, params: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var graph: Dictionary = result.get("street_graph", {})
	var widths := {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var edge_class := StringName(edge.get("class", &"local"))
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var half_width := float(edge.get("half_width", 0.0))
		if half_width <= 0.001:
			continue
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() >= 2:
			var band := BlockExtractor.band_polygon(points, half_width)
			if band.size() >= 3:
				out.append(band)
		for key in [edge.get("a", &""), edge.get("b", &"")]:
			if key is StringName and key != &"":
				widths[key] = maxf(float(widths.get(key, 0.0)), half_width)
	var nodes := {}
	for raw in graph.get("nodes", []) as Array:
		var node: Dictionary = raw
		if node.get("pos", null) is Vector2:
			nodes[StringName(node.get("key", &""))] = node["pos"]
	for key in widths.keys():
		if nodes.has(key):
			var disc := BlockExtractor.circle_polygon(nodes[key], float(widths[key]))
			if disc.size() >= 3:
				out.append(disc)
	for raw in params.get("zones", []) as Array:
		var zone: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(zone.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			out.append(Geom2D.to_ccw(FrontageLoop.clean_ring(polygon)))
	return out


func _bounds(polygon: PackedVector2Array) -> Rect2:
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


func _scenario_two_snapshot() -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"union_audit"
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


func _rect_snapshot(width: float, height: float, overrides: Dictionary) -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"union_rect"
	plan.name = "Union audit rect"
	var corners := [
		Vector2(0, 0), Vector2(width, 0), Vector2(width, height), Vector2(0, height),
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
	for key in overrides.keys():
		plan.params.set(key, overrides[key])
	plan.sanitise()
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot
