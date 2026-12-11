extends SceneTree
## STREET-LOOP-DIAG (read-only): does an enclosed manual road loop carve anything?
##
## S2-PLAYABLE reproduces a whole-boundary block with all-boundary frontage from manual road
## loops that ARE in the graph with valid widths. This probe drives the real entry point,
## `BlockExtractor.extract()`, with the smallest possible inputs: one straight street as a
## control, then closed loops of 4 and 12 edges, a single self-loop edge, and two loops.
## It also reports the cutter geometry itself (band winding, simplicity, union positives and
## negatives) so "road union orientation" and "empty outers" can be answered instead of guessed.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/STREET-LOOP-DIAG.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/STREET-LOOP-DIAG.probe.log"
const HALF := 6.0


func _initialize() -> void:
	_note("start")
	var boundary := PackedVector2Array([
		Vector2(0, 0), Vector2(200, 0), Vector2(200, 200), Vector2(0, 200),
	])
	var boundary_area := absf(Geom2D.signed_area(Geom2D.to_ccw(boundary)))
	_note("boundary area=%.2f" % boundary_area)

	_case("A straight street (control)", boundary, boundary_area, _straight(boundary))
	_case("B closed square loop, 4 edges", boundary, boundary_area, _square_loop(90.0, 110.0))
	_case("C closed circular loop, 12 edges", boundary, boundary_area, _circle_loop(Vector2(100, 100), 35.0))
	_case("D single self-loop edge (a == b)", boundary, boundary_area, _self_loop())
	_case("E two square loops", boundary, boundary_area,
		_merge(_square_loop(50.0, 70.0, &"l"), _square_loop(130.0, 150.0, &"m")))
	_case("F one large loop (interior above the block cutoff)", boundary, boundary_area,
		_square_loop(40.0, 160.0, &"g"))
	_case("G large loop crossed by a later street", boundary, boundary_area,
		_merge(_square_loop(40.0, 160.0, &"g"), _straight_band(Vector2(0, 100), Vector2(200, 100))))
	_case("H loop clipped by a concave boundary", _concave(),
		absf(Geom2D.signed_area(Geom2D.to_ccw(_concave()))), _square_loop(70.0, 110.0, &"q"))
	_union_trace(boundary, _square_loop(90.0, 110.0))
	_note("done")
	quit()


## The production merge, step by step: what `_union_parts()` ends up with for a closed loop,
## and what `clip_polygons()` does with it.
func _union_trace(boundary: PackedVector2Array, graph: Dictionary) -> void:
	var rings: Array[PackedVector2Array] = []
	for raw_edge in graph.get("edges", []) as Array:
		var edge: Dictionary = raw_edge
		var points := FrontageLoop.polygon_of(edge.get("points", PackedVector2Array()))
		rings.append(BlockExtractor.band_polygon(points, float(edge.get("half_width", 0.0))))
	var outers: Array[PackedVector2Array] = []
	var islands: Array[PackedVector2Array] = []
	for ring in rings:
		var current := ring
		var merged_into := true
		while merged_into:
			merged_into = false
			for i in outers.size():
				var positives: Array[PackedVector2Array] = []
				var negatives: Array[PackedVector2Array] = []
				for part in Geometry2D.merge_polygons(outers[i], current):
					var cleaned := FrontageLoop.clean_ring(part)
					if cleaned.size() < 3:
						continue
					var area := Geom2D.signed_area(cleaned)
					if area > 0.01:
						positives.append(cleaned)
					elif area < -0.01:
						negatives.append(Geom2D.to_ccw(cleaned))
				if positives.size() != 1:
					continue
				current = positives[0]
				islands.append_array(negatives)
				outers.remove_at(i)
				merged_into = true
				break
		outers.append(current)
	_note("TRACE outers=%d islands=%d" % [outers.size(), islands.size()])
	for outer in outers:
		_note("  outer n=%d signed=%.2f simple=%s ccw=%s" % [
			outer.size(), Geom2D.signed_area(outer), str(Geom2D.is_simple(outer)),
			str(Geom2D.signed_area(outer) > 0.0)])
		var pieces := Geometry2D.clip_polygons(boundary, outer)
		var desc: Array[String] = []
		for piece in pieces:
			desc.append("%.1f" % Geom2D.signed_area(piece))
		_note("  clip(boundary, outer) -> %d pieces [%s]" % [
			pieces.size(), ",".join(PackedStringArray(desc))])
	for island in islands:
		_note("  island n=%d signed=%.2f" % [island.size(), Geom2D.signed_area(island)])


func _case(label: String, boundary: PackedVector2Array, boundary_area: float, graph: Dictionary) -> void:
	var blocks := BlockExtractor.extract(boundary, graph, [], {"rear_alleys": true})
	var total := 0.0
	var biggest := 0.0
	var holes := 0
	var boundary_shaped := 0
	for block in blocks:
		var area := absf(Geom2D.signed_area(FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array()))))
		var block_holes: Array = block.get("holes", []) as Array
		total += area
		biggest = maxf(biggest, area)
		holes += block_holes.size()
		if absf(area - boundary_area) <= 1.0:
			boundary_shaped += 1
	_note("%s: blocks=%d total=%.2f biggest=%.2f holes=%d boundary_shaped=%d" % [
		label, blocks.size(), total, biggest, holes, boundary_shaped,
	])
	for block in blocks:
		var loop: Dictionary = block.get("loop", {}) as Dictionary
		_note("  block %s area=%.2f holes=%d frontage=%.1f remnant=%s" % [
			str(block.get("key", &"")),
			absf(Geom2D.signed_area(FrontageLoop.polygon_of(block.get("polygon", PackedVector2Array())))),
			(block.get("holes", []) as Array).size(), float(loop.get("length", 0.0)),
			str(bool(block.get("remnant", false)))])
	# The cutter geometry the extractor actually builds from this graph.
	var cutters: Array[PackedVector2Array] = []
	for raw_edge in graph.get("edges", []) as Array:
		var edge: Dictionary = raw_edge
		if StringName(edge.get("class", &"local")) == &"bike" \
				or StringName(edge.get("class", &"local")) == &"walk":
			continue
		var points := FrontageLoop.polygon_of(edge.get("points", PackedVector2Array()))
		if points.size() < 2:
			points = _endpoints(edge, graph)
		var band := BlockExtractor.band_polygon(points, float(edge.get("half_width", 0.0)))
		if band.size() < 3:
			_note("  edge %s: band EMPTY (points=%d)" % [
				str(edge.get("key", &"")), points.size()])
			continue
		cutters.append(band)
		_note("  edge %s: points=%d band n=%d signed=%.2f simple=%s ccw=%s" % [
			str(edge.get("key", &"")), points.size(), band.size(),
			Geom2D.signed_area(band), str(Geom2D.is_simple(band)),
			str(Geom2D.signed_area(band) > 0.0)])
	# What the union of those bands looks like: positives are road, negatives are land an
	# enclosed loop hands back.
	var union := PackedVector2Array()
	var merged_ok := true
	for band in cutters:
		if union.is_empty():
			union = band
			continue
		var parts := Geometry2D.merge_polygons(union, band)
		if parts.is_empty():
			merged_ok = false
			continue
		union = FrontageLoop.clean_ring(parts[0])
	var negatives := 0
	for part in Geometry2D.merge_polygons(union, union):
		if Geom2D.signed_area(part) < -0.01:
			negatives += 1
	_note("  union merged=%s n=%d signed=%.2f simple=%s negatives=%d" % [
		str(merged_ok), union.size(), Geom2D.signed_area(union),
		str(Geom2D.is_simple(union)), negatives,
	])


func _straight(boundary: PackedVector2Array) -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	nodes.append({"key": &"a", "pos": Vector2(-10, 100)})
	nodes.append({"key": &"b", "pos": Vector2(210, 100)})
	edges.append({
		"key": &"e0", "a": &"a", "b": &"b", "class": &"local", "half_width": HALF,
	})
	return {"nodes": nodes, "edges": edges}


func _square_loop(x0: float, x1: float, prefix: StringName = &"s") -> Dictionary:
	var y0 := x0
	var y1 := x1
	var corners: Array[Vector2] = [
		Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1),
	]
	var nodes: Array = []
	var edges: Array = []
	for i in corners.size():
		nodes.append({"key": StringName("%s%d" % [prefix, i]), "pos": corners[i]})
	for i in corners.size():
		var j := (i + 1) % corners.size()
		edges.append({
			"key": StringName("%se%d" % [prefix, i]),
			"a": StringName("%s%d" % [prefix, i]), "b": StringName("%s%d" % [prefix, j]),
			"class": &"local", "half_width": HALF,
			"points": PackedVector2Array([corners[i], corners[j]]),
		})
	return {"nodes": nodes, "edges": edges}


func _circle_loop(center: Vector2, radius: float, segments: int = 12) -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	var points: Array[Vector2] = []
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	for i in segments:
		nodes.append({"key": StringName("c%d" % i), "pos": points[i]})
	for i in segments:
		var j := (i + 1) % segments
		edges.append({
			"key": StringName("ce%d" % i), "a": StringName("c%d" % i), "b": StringName("c%d" % j),
			"class": &"local", "half_width": HALF,
			"points": PackedVector2Array([points[i], points[j]]),
		})
	return {"nodes": nodes, "edges": edges}


func _straight_band(from_point: Vector2, to_point: Vector2) -> Dictionary:
	return {
		"nodes": [{"key": &"x0", "pos": from_point}, {"key": &"x1", "pos": to_point}],
		"edges": [{
			"key": &"xe0", "a": &"x0", "b": &"x1", "class": &"local",
			"half_width": HALF, "points": PackedVector2Array([from_point, to_point]),
		}],
	}


## An L-shaped (concave) 200 x 160 boundary, so a loop can be clipped by a reflex corner.
func _concave() -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(0, 0), Vector2(200, 0), Vector2(200, 90), Vector2(110, 90),
		Vector2(110, 160), Vector2(0, 160),
	])


func _self_loop() -> Dictionary:
	var corners: Array[Vector2] = [
		Vector2(90, 90), Vector2(110, 90), Vector2(110, 110), Vector2(90, 110),
	]
	var points := PackedVector2Array(corners)
	points.append(corners[0])
	return {
		"nodes": [{"key": &"loop", "pos": corners[0]}],
		"edges": [{
			"key": &"le0", "a": &"loop", "b": &"loop", "class": &"local",
			"half_width": HALF, "points": points,
		}],
	}


func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var nodes: Array = (a.get("nodes", []) as Array).duplicate()
	var edges: Array = (a.get("edges", []) as Array).duplicate()
	nodes.append_array(b.get("nodes", []) as Array)
	edges.append_array(b.get("edges", []) as Array)
	return {"nodes": nodes, "edges": edges}


func _endpoints(edge: Dictionary, graph: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var map := {}
	for raw in graph.get("nodes", []) as Array:
		var node: Dictionary = raw
		map[StringName(node.get("key", &""))] = node.get("pos", Vector2.ZERO)
	for side in [edge.get("a", null), edge.get("b", null)]:
		var lookup := StringName(side) if not (side is Vector2) else &""
		if lookup != &"" and map.has(lookup):
			out.append(map[lookup] as Vector2)
	return out


func _note(line: String) -> void:
	print(line)
	var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(line)
	file.close()
