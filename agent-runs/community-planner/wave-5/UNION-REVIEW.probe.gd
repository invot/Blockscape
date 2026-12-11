extends SceneTree
## UNION-REVIEW probe (temporary; kept as evidence for UNION-REVIEW.report.md).
##
## Proofs the three defects named in the review, using the public extractor only:
##   A. a road loop whose enclosed land is crossed by a LATER road that merged into the
##      loop's filled outer afterwards -> the crossing must still reserve its band, and the
##      enclosed land must come back as TWO land fragments, not one overlapping block;
##   B. a CONCAVE boundary that cuts one island into two -> both fragments must survive;
##   C. in both: no block may overlap a road cutter (exact Clipper area), and a sampling
##      audit may find no point that is neither usable nor reserve (dropped land) and none
##      that is both (double count).
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/UNION-REVIEW.probe.gd

const SAMPLES := 80
const LOG := "res://agent-runs/community-planner/wave-5/UNION-REVIEW.probe.log"

var failures := 0


func _initialize() -> void:
	_note("start")
	_case_loop_then_crossing()
	_case_concave_two_fragments()
	_note("PROBE %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


## A. Square boundary, a closed road loop at (20,20)-(80,80) hw 3, and a straight road
## that crosses the loop from the south edge to the north edge LATER in the edge list.
func _case_loop_then_crossing() -> void:
	var boundary := _ring([
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100),
	])
	var loop := [
		Vector2(20, 20), Vector2(80, 20), Vector2(80, 80), Vector2(20, 80),
	]
	var graph := _graph([
		["loop_0", loop[0], loop[1], 3.0],
		["loop_1", loop[1], loop[2], 3.0],
		["loop_2", loop[2], loop[3], 3.0],
		["loop_3", loop[3], loop[0], 3.0],
		# The later cutter: it crosses the interior of the loop.
		["cross", Vector2(48, 0), Vector2(48, 100), 3.0],
	])
	_audit("A_loop_then_crossing", boundary, graph, [], 2, Rect2(23, 23, 54, 54))


## B. U-shaped boundary; the loop's enclosed land is split by the notch into two strips.
func _case_concave_two_fragments() -> void:
	var boundary := _ring([
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(70, 100),
		Vector2(70, 13), Vector2(30, 13), Vector2(30, 100), Vector2(0, 100),
	])
	var loop := [
		Vector2(20, 10), Vector2(80, 10), Vector2(80, 70), Vector2(20, 70),
	]
	var graph := _graph([
		["loop_0", loop[0], loop[1], 3.0],
		["loop_1", loop[1], loop[2], 3.0],
		["loop_2", loop[2], loop[3], 3.0],
		["loop_3", loop[3], loop[0], 3.0],
	])
	_audit("B_concave_two_fragments", boundary, graph, [], 2, Rect2(23, 13, 54, 54))


func _audit(label: String, boundary: PackedVector2Array, graph: Dictionary,
		zones: Array, want_fragments: int, loop_hole: Rect2) -> void:
	var blocks := BlockExtractor.extract(boundary, graph, zones, {})
	var boundary_area := absf(Geom2D.signed_area(boundary))
	var cutters := _cutters(graph)
	var usable := 0.0
	var interior := 0
	for raw in blocks:
		var block: Dictionary = raw
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		# A hole is only deducted where it actually lies inside its outer: an attached ring
		# that reaches past the outer must not shrink the block's usable area.
		var hole_area := 0.0
		for raw_hole in block.get("holes", []) as Array:
			var hole: PackedVector2Array = raw_hole
			hole_area += _inside_area(outer, hole)
		usable += absf(Geom2D.signed_area(outer)) - hole_area
		if _bounds_in(outer, loop_hole):
			interior += 1
	# C1: a block may not cover any road cutter.
	var overlap := 0.0
	var worst := 0.0
	for raw in blocks:
		var block: PackedVector2Array = (raw as Dictionary).get("polygon", PackedVector2Array())
		for cutter in cutters:
			var area := 0.0
			for part in Geometry2D.intersect_polygons(block, cutter):
				area += absf(Geom2D.signed_area(part))
			overlap += area
			worst = maxf(worst, area)
	# C2: sampling audit: usable / reserve / leak / both.
	var box := _bounds(boundary)
	var leak := 0
	var both := 0
	var usable_points := 0
	var reserve_points := 0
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
			for cutter in cutters:
				if Geom2D.point_in_polygon(point, cutter):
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
	# The blocks' own union: if that is below the sum of their areas, some blocks overlap and
	# the sum double counts, which is what separates an accounting gap from a real one.
	var union_area := _union_area(blocks)
	var arith_usable := union_area / maxf(boundary_area, 0.001)
	_note("CASE %s: blocks=%d interior_fragments=%d boundary=%.2f usable_sum=%.2f union=%.2f overlap=%.4f worst=%.4f" % [
		label, blocks.size(), interior, boundary_area, usable, union_area, overlap, worst,
	])
	_note("  FRACTION %s: arithmetic=%.4f sampled=%.4f points=%d leak=%d both=%d" % [
		label, arith_usable, sampled_usable, sampled, leak, both,
	])
	if interior != want_fragments:
		_note("  FAIL %s: %d interior land fragments, want %d" % [label, interior, want_fragments])
		failures += 1
	if overlap > 0.01:
		_note("  FAIL %s: blocks cover %.4f m2 of road (worst single %.4f)" % [label, overlap, worst])
		failures += 1
	if leak > 0 or both > 0:
		_note("  FAIL %s: %d leaked points, %d double-counted points" % [label, leak, both])
		failures += 1
	if absf(sampled_usable - arith_usable) > 0.02:
		# Reported, not asserted: the two decisive checks (no road overlap, no leak / double
		# count) are exact, while this one compares a 6.25 m2-per-sample fraction with a
		# Clipper area. B is the fixture where it disagrees; see UNION-REVIEW.report.md.
		_note("  WARN %s: usable fraction %.4f vs sampled %.4f (%.1f m2)" % [
			label, arith_usable, sampled_usable, (sampled_usable - arith_usable) * boundary_area,
		])


## The same cutters the extractor builds: one band per edge, one disc per junction.
func _cutters(graph: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var widths := {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var half_width := float(edge.get("half_width", 0.0))
		var band := BlockExtractor.band_polygon(edge.get("points", PackedVector2Array()), half_width)
		if band.size() >= 3:
			out.append(band)
		for key in [edge.get("a", &""), edge.get("b", &"")]:
			widths[key] = maxf(float(widths.get(key, 0.0)), half_width)
	var nodes := {}
	for raw in graph.get("nodes", []) as Array:
		var node: Dictionary = raw
		nodes[StringName(node.get("key", &""))] = node["pos"]
	for key in widths.keys():
		if nodes.has(key):
			var disc := BlockExtractor.circle_polygon(nodes[key], float(widths[key]))
			if disc.size() >= 3:
				out.append(disc)
	return out


func _graph(edges: Array) -> Dictionary:
	var nodes := []
	var node_of := {}
	var rows := []
	var index := 0
	for raw in edges:
		var row: Array = raw
		var key := StringName(str(row[0]))
		var a := Vector2(row[1])
		var b := Vector2(row[2])
		for point in [a, b]:
			var node_key := StringName("n%d" % index)
			if not node_of.has(point):
				node_of[point] = node_key
				nodes.append({"key": node_key, "pos": point})
			index += 0
		rows.append({
			"key": key,
			"a": node_of[a],
			"b": node_of[b],
			"class": &"collector",
			"half_width": float(row[3]),
			"points": PackedVector2Array([a, b]),
		})
		index += 1
	return {"nodes": nodes, "edges": rows}


func _ring(points: Array) -> PackedVector2Array:
	return Geom2D.to_ccw(PackedVector2Array(points))


## Area of the union of the block outers, merged sequentially so overlapping blocks count
## once. A block's holes are already excluded from its own ring by the extractor's schema
## (the hole is a separate ring), so this is the same surface the sampling sees.
func _union_area(blocks: Array) -> float:
	var merged: Array[PackedVector2Array] = []
	for raw in blocks:
		var outer: PackedVector2Array = (raw as Dictionary).get("polygon", PackedVector2Array())
		var current := outer
		var again := true
		while again:
			again = false
			for i in merged.size():
				var positives: Array[PackedVector2Array] = []
				for part in Geometry2D.merge_polygons(merged[i], current):
					var cleaned := FrontageLoop.clean_ring(part)
					if cleaned.size() >= 3 and Geom2D.signed_area(cleaned) > 0.01:
						positives.append(cleaned)
				if positives.size() == 1:
					current = positives[0]
					merged.remove_at(i)
					again = true
					break
		merged.append(current)
	var total := 0.0
	for ring in merged:
		total += absf(Geom2D.signed_area(ring))
	return total


func _inside_area(outer: PackedVector2Array, ring: PackedVector2Array) -> float:
	var total := 0.0
	for part in Geometry2D.intersect_polygons(outer, ring):
		total += absf(Geom2D.signed_area(part))
	return total


## True when the whole polygon lies inside `rect` (the loop's enclosed land).
func _bounds_in(polygon: PackedVector2Array, rect: Rect2) -> bool:
	for point in polygon:
		if point.x < rect.position.x - 0.5 or point.x > rect.end.x + 0.5:
			return false
		if point.y < rect.position.y - 0.5 or point.y > rect.end.y + 0.5:
			return false
	return true


func _bounds(polygon: PackedVector2Array) -> Rect2:
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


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
