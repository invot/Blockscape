extends SceneTree
## COVERAGE-FIX diagnostic probe (temporary; kept as evidence for COVERAGE-FIX.report.md).
##
##  1. grid_150 leak coordinates, with the 200 m² block cutoff active and with
##     `min_block_area_m2 = 0`, so an intentional cutoff is told apart from lost pieces.
##  2. mixed_400: every block that fails Gate 4, with its err / outside / untyped / overlaps.
##  3. Exact clipped audit: usable = area(outer) - area(hole union clipped to the outer);
##     residual = boundary - blocks, and the residual must sit in the actual cutters
##     (bands + discs + zones), not in "unexplained" space.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/COVERAGE-DIAG.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/COVERAGE-DIAG.probe.log"

var failures := 0


func _initialize() -> void:
	_note("start")
	var grid := _rect_snapshot(150.0, 150.0, {
		"pattern": "grid", "lot_width_m": 9.1, "block_length_m": 90.0,
	}, 2, [])
	_cutoff_case("grid_150", grid)
	var mixed := _rect_snapshot(400.0, 400.0, {
		"pattern": "mixed", "seed": 7, "lot_width_m": 12.0, "lot_depth_m": 20.0,
		"block_length_m": 120.0, "curviness": 0.45, "rear_alleys": true,
	}, 3, [
		{"key": &"zone_park", "category": 2, "origin": Vector2(40, 40), "width": 70.0,
			"depth": 60.0},
		{"key": &"zone_shops", "category": 1, "origin": Vector2(250, 280), "width": 90.0,
			"depth": 60.0},
	])
	_gate_four_case("mixed_400", mixed)
	var courts := PresetLibrary.plan_snapshot(&"courts")
	courts["revision"] = 1
	_gate_four_case("courts", courts)
	var town := PresetLibrary.plan_snapshot(&"town_centre")
	town["revision"] = 1
	_remnant_case("town_centre", town)
	_note("PROBE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


## 1. Does the 200 m² cutoff explain the leaks on grid_150?
func _cutoff_case(name: String, snapshot: Dictionary) -> void:
	var result := PlanEvaluator.evaluate(snapshot)
	var params := PlanEvaluator.worker_params(snapshot)
	var boundary: PackedVector2Array = result.get("boundary", PackedVector2Array())
	var graph: Dictionary = result.get("street_graph", {})
	var zones: Array = params.get("zones", []) as Array
	var cutters := _cutters(graph, zones)
	var kept := BlockExtractor.extract(boundary, graph, zones, {})
	var zero := BlockExtractor.extract(boundary, graph, zones, {"min_block_area_m2": 0.0})
	for pair in [["cutoff_200", kept], ["cutoff_0", zero]]:
		var blocks: Array = pair[1]
		var leaks := _leak_points(boundary, blocks, cutters)
		_note("CUTOFF %s %s: blocks=%d lots_in_result=%d leak_points=%d" % [
			name, str(pair[0]), blocks.size(), (result.get("lots", []) as Array).size(),
			leaks.size(),
		])
		for point in leaks:
			_note("  leak at (%.2f, %.2f)" % [point.x, point.y])
		if str(pair[0]) == "cutoff_0" and leaks.size() > 0:
			_note("  FAIL %s: leaks survive a zero cutoff, so they are not the 200 m² cutoff"
				% name)
			failures += 1
	_exact_audit(name + " cut200", boundary, kept, cutters)
	_exact_audit(name + " cut0", boundary, zero, cutters)
	# Where an extra region appears at cutoff 0, say exactly why: each block, then any
	# pairwise overlap, so a duplicate is not mistaken for an audit rounding error.
	for i in zero.size():
		var a: Dictionary = zero[i]
		var outer_a: PackedVector2Array = a.get("polygon", PackedVector2Array())
		_note("  cut0 block %s area=%.2f centroid=%s remnant=%s" % [
			str(a.get("key", &"")), absf(Geom2D.signed_area(outer_a)),
			str(_centroid(outer_a)), str(a.get("remnant", false)),
		])
	for raw in zero:
		var block: Dictionary = raw
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		if absf(Geom2D.signed_area(outer)) > 100.0:
			continue
		_note("  remnant containment: in_boundary=%.2f of %.2f outside=%.2f" % [
			_inside_area(boundary, outer), absf(Geom2D.signed_area(outer)),
			absf(Geom2D.signed_area(outer)) - _inside_area(boundary, outer),
		])
		for other in zero:
			var other_outer: PackedVector2Array = (other as Dictionary).get("polygon", PackedVector2Array())
			if other_outer == outer:
				continue
			_note("    vs %s: overlap=%.3f" % [
				str((other as Dictionary).get("key", &"")), _inside_area(other_outer, outer),
			])
	for i in zero.size():
		for j in range(i + 1, zero.size()):
			var outer_a: PackedVector2Array = (zero[i] as Dictionary).get("polygon", PackedVector2Array())
			var outer_b: PackedVector2Array = (zero[j] as Dictionary).get("polygon", PackedVector2Array())
			var area := _inside_area(outer_a, outer_b)
			if area > 0.01:
				_note("  FAIL %s: cut0 blocks %s and %s overlap %.2f m2" % [
					name, str((zero[i] as Dictionary).get("key", &"")),
					str((zero[j] as Dictionary).get("key", &"")), area,
				])
				failures += 1
	_note("CUTOFF %s: extra blocks at cutoff 0 = %d" % [name, zero.size() - kept.size()])


## 2. Gate 4 per block, with the same check the tests use.
func _gate_four_case(name: String, snapshot: Dictionary) -> void:
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", [])
	var bad := 0
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var block_key := StringName(str(block.get("key", &"")))
		var rows: Array = []
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(str(lot.get("block_key", &""))) == block_key:
				rows.append(lot)
		var coverage := LotTiler.check_coverage(block, rows)
		if bool(coverage.get("ok", false)):
			continue
		bad += 1
		var outside := 0.0
		var outside_rows: Array = []
		for raw_out in coverage.get("outside", []) as Array:
			var row: Dictionary = raw_out
			outside += float(row.get("area_m2", 0.0))
			outside_rows.append("%s:%s=%.2f" % [
				str(row.get("key", &"")), str(row.get("reason", &"")),
				float(row.get("area_m2", 0.0)),
			])
		var overlap := 0.0
		for raw_over in coverage.get("overlaps", []) as Array:
			overlap += float((raw_over as Dictionary).get("area_m2", 0.0))
		var untyped := 0.0
		var untyped_rows: Array = []
		for raw_un in coverage.get("untyped", []) as Array:
			var row: Dictionary = raw_un
			untyped += float(row.get("area_m2", 0.0))
			untyped_rows.append("%s kind=%s %.2f" % [
				str(row.get("reason", &"")), str(row.get("kind", &"")),
				float(row.get("area_m2", 0.0)),
			])
		_note("GATE4 %s %s: err=%.5f outside=%.2f overlaps=%.2f untyped=%.2f holes=%d items=%d" % [
			name, str(block_key), float(coverage.get("area_error_ratio", 0.0)), outside,
			overlap, untyped, (block.get("holes", []) as Array).size(), rows.size(),
		])
		for row in outside_rows:
			_note("    outside %s" % str(row))
		for row in untyped_rows:
			_note("    untyped %s" % str(row))
	_note("GATE4 %s: failing blocks=%d of %d" % [
		name, bad, (result.get("blocks", []) as Array).size(),
	])


## Remnant blocks: what they are, what they carry, and what the tiler emits for them.
func _remnant_case(name: String, snapshot: Dictionary) -> void:
	var params := PlanEvaluator.worker_params(snapshot)
	var boundary: PackedVector2Array = PlanEvaluator.evaluate(snapshot).get(
		"boundary", PackedVector2Array())
	var result := PlanEvaluator.evaluate(snapshot)
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		if not bool(block.get("remnant", false)):
			continue
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		var hole_area := 0.0
		for raw_hole in block.get("holes", []) as Array:
			var hole: PackedVector2Array = raw_hole
			hole_area += absf(Geom2D.signed_area(hole))
		var items := LotTiler.tile(block, params)
		var item_area := 0.0
		for raw_item in items:
			item_area += float((raw_item as Dictionary).get("area_m2", 0.0))
		_note("REMNANT %s %s: outer=%.2f holes=%d hole_sum=%.2f items=%d item_area=%.2f simple=%s" % [
			name, str(block.get("key", &"")), absf(Geom2D.signed_area(outer)),
			(block.get("holes", []) as Array).size(), hole_area, items.size(), item_area,
			str(Geom2D.is_simple(outer)),
		])
		for raw_hole in block.get("holes", []) as Array:
			var hole: PackedVector2Array = raw_hole
			_note("  hole %.2f m2 simple=%s in_outer=%d/%d" % [
				absf(Geom2D.signed_area(hole)), str(Geom2D.is_simple(hole)),
				_hole_vertices_inside(outer, hole), hole.size(),
			])


func _hole_vertices_inside(outer: PackedVector2Array, hole: PackedVector2Array) -> int:
	var count := 0
	for point in hole:
		if Geom2D.point_in_polygon(point, outer):
			count += 1
	return count


## 3. Exact clipped audit: no sampling. usable counts each hole once, clipped to its outer;
## the residual (boundary minus blocks) must be covered by the real cutters.
func _exact_audit(name: String, boundary: PackedVector2Array, blocks: Array,
		cutters: Array[PackedVector2Array]) -> void:
	var boundary_area := absf(Geom2D.signed_area(boundary))
	var usable := 0.0
	for raw in blocks:
		var block: Dictionary = raw
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		var holes: Array[PackedVector2Array] = []
		for raw_hole in block.get("holes", []) as Array:
			holes.append(Geom2D.to_ccw(raw_hole))
		var hole_area := 0.0
		for ring in _merge(holes):
			hole_area += _inside_area(outer, ring)
		usable += absf(Geom2D.signed_area(outer)) - hole_area
	var residual := _subtract_rings(boundary, blocks)
	# `clip_polygons()` hands an interior block back as `[subject, -block]`: the hole is the
	# block, so the parts are summed with their sign (a probe that kept only positives
	# double counted every fully-interior block - 17.84 m2 on grid_150).
	var residual_area := 0.0
	var uncovered := 0.0
	for ring in residual:
		var signed := Geom2D.signed_area(ring)
		residual_area += signed
		if signed <= 0.0:
			continue
		var centre := _centroid(ring)
		var covered := false
		for cutter in cutters:
			if Geom2D.point_in_polygon(centre, cutter):
				covered = true
				break
		if not covered and signed > 1.0:
			uncovered += signed
	_note("EXACT %s: boundary=%.2f usable=%.2f residual=%.2f sum=%.2f unused_by_cutters=%.2f" % [
		name, boundary_area, usable, residual_area, usable + residual_area, uncovered,
	])
	if absf(usable + residual_area - boundary_area) > 0.05:
		_note("  FAIL %s: usable + residual != boundary (%.4f)" % [
			name, usable + residual_area - boundary_area,
		])
		failures += 1
	if uncovered > 0.05:
		_note("  FAIL %s: %.2f m2 of residual land is not in any cutter" % [name, uncovered])
		failures += 1


func _leak_points(boundary: PackedVector2Array, blocks: Array,
		cutters: Array[PackedVector2Array]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var rect := _bounds(boundary)
	for ix in 80:
		for iy in 80:
			var point := rect.position + Vector2(
				rect.size.x * (float(ix) + 0.5) / 80.0,
				rect.size.y * (float(iy) + 0.5) / 80.0)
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
			if in_block:
				continue
			var in_cutter := false
			for cutter in cutters:
				if Geom2D.point_in_polygon(point, cutter):
					in_cutter = true
					break
			if not in_cutter:
				out.append(point)
	return out


func _cutters(graph: Dictionary, zones: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var widths := {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var edge_class := StringName(edge.get("class", &"local"))
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var half_width := float(edge.get("half_width", 0.0))
		if half_width <= 0.001:
			continue
		var band := BlockExtractor.band_polygon(edge.get("points", PackedVector2Array()), half_width)
		if band.size() >= 3:
			out.append(band)
		for key in [edge.get("a", &""), edge.get("b", &"")]:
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
	for raw in zones:
		var zone: Dictionary = raw
		var polygon := FrontageLoop.polygon_of(zone.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			out.append(Geom2D.to_ccw(FrontageLoop.clean_ring(polygon)))
	return out


## boundary minus every block outer (each treated as filled: a block's holes are reserve).
## boundary minus every block outer. A negative part is a hole in the remainder (an
## interior block); it is kept aside and never clipped again, because `clip_polygons()`
## would treat that hole as filled and hand it back as land.
func _subtract_rings(boundary: PackedVector2Array, blocks: Array) -> Array[PackedVector2Array]:
	var positives: Array[PackedVector2Array] = [boundary]
	var holes: Array[PackedVector2Array] = []
	for raw in blocks:
		var outer: PackedVector2Array = (raw as Dictionary).get("polygon", PackedVector2Array())
		var next: Array[PackedVector2Array] = []
		for ring in positives:
			for part in Geometry2D.clip_polygons(ring, outer):
				var cleaned := FrontageLoop.clean_ring(part)
				if cleaned.size() < 3:
					continue
				var signed := Geom2D.signed_area(cleaned)
				if signed > 0.01:
					next.append(cleaned)
				elif signed < -0.01:
					holes.append(cleaned)
		positives = next
	var out: Array[PackedVector2Array] = []
	out.append_array(positives)
	out.append_array(holes)
	return out


func _merge(rings: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for ring in rings:
		var current := ring
		var again := true
		while again:
			again = false
			for i in out.size():
				var positives: Array[PackedVector2Array] = []
				for part in Geometry2D.merge_polygons(out[i], current):
					var cleaned := FrontageLoop.clean_ring(part)
					if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > 0.01:
						positives.append(cleaned)
				if positives.size() == 1:
					current = positives[0]
					out.remove_at(i)
					again = true
					break
		out.append(current)
	return out


func _inside_area(outer: PackedVector2Array, ring: PackedVector2Array) -> float:
	var total := 0.0
	for part in Geometry2D.intersect_polygons(outer, ring):
		total += absf(Geom2D.signed_area(part))
	return total


func _centroid(polygon: PackedVector2Array) -> Vector2:
	var total := Vector2.ZERO
	for point in polygon:
		total += point
	return total / float(maxi(polygon.size(), 1))


func _bounds(polygon: PackedVector2Array) -> Rect2:
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


func _edge(start: Vector2, end: Vector2) -> CommunityEdge:
	var edge := CommunityEdge.new()
	edge.start = start
	edge.end = end
	return edge


func _rect_snapshot(width: float, depth: float, params: Dictionary, entries: int,
		zones: Array) -> Dictionary:
	var plan := CommunityPlan.new()
	plan.id = &"coverage_diag"
	plan.name = "COVERAGE-FIX fixture"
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
				zone_corners[index], zone_corners[(index + 1) % zone_corners.size()]))
		zone.params = CustomZonePlan.default_params(int(row["category"]))
		plan.zones.append(zone)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot


func _note(line: String) -> void:
	print(line)
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE
	var file := FileAccess.open(LOG, mode)
	if file == null:
		file = FileAccess.open(LOG, FileAccess.WRITE)
	if file != null:
		file.seek_end()
		file.store_line(line)
		file.close()
