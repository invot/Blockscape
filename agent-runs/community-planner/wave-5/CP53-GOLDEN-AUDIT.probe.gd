extends SceneTree
## CP53-GOLDEN-AUDIT — read-only rebaseline audit of the three `test_cp53_perf.gd`
## fixtures against the pins that file still carries.
##
## It answers, from the current tree only:
##   1. exact fixture inputs (params / entries / zones) and boundary area;
##   2. old pin vs current stable signature and counts, with the delta;
##   3. per-block area, holes, items, kinds, Gate 4 and remnant flag;
##   4. exact usable/residual audit (COVERAGE-DIAG's clipped method);
##   5. graph connectivity and lot access;
##   6. cold == second cold, and cold == warm (signature and tile counters).
##
## It loads the perf test's own `_snapshot()` so the fixtures cannot drift from what the
## pinned test actually evaluates. No file is written by this probe.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/CP53-GOLDEN-AUDIT.probe.gd

const FIXTURES: Array[String] = ["grid_150", "mixed_400", "courts"]

## The values `tests/test_cp53_perf.gd` still pins (pre-wave-5 baseline).
const OLD := {
	"grid_150": {"sig": "111826-bd3bcab8-79589cf2", "lots": 53, "blocks": 4},
	"mixed_400": {"sig": "1185655-95c76c02-a160d976", "lots": 754, "blocks": 54},
	"courts": {"sig": "79787-47e3e95f-437d2a27", "lots": 27, "blocks": 2},
}

var _evaluator: Script
var _golden: Script
var _tiler: Script


func _initialize() -> void:
	# Autoload identifiers resolve only after the first frame.
	await process_frame
	_evaluator = load("res://systems/community/pipeline/PlanEvaluator.gd")
	_golden = load("res://systems/community/pipeline/PlanGolden.gd")
	_tiler = load("res://systems/community/generation/LotTiler.gd")
	_run()
	quit(0)


func _run() -> void:
	var test: Object = (load("res://tests/test_cp53_perf.gd") as GDScript).new()
	for name in FIXTURES:
		var snapshot: Dictionary = test.call("_snapshot", name)
		var cold: Dictionary = _evaluator.call("evaluate", snapshot)
		var repeat: Dictionary = _evaluator.call(
			"evaluate", test.call("_snapshot", name))
		var sig := String(_golden.call("signature", cold))
		var sig_repeat := String(_golden.call("signature", repeat))
		var diff := String(_golden.call("first_difference", cold, repeat))
		var old: Dictionary = OLD[name]
		var counts: Dictionary = cold.get("counts", {})
		print("AUDIT fixture=%s sig=%s old_sig=%s sig_stable=%s stage_diff=%s old_lots=%d old_blocks=%d" % [
			name, sig, str(old["sig"]), str(sig == sig_repeat), diff,
			int(old["lots"]), int(old["blocks"]),
		])
		print("COUNTS fixture=%s lots=%d homes=%d gaps=%d commons=%d blocks=%d street_m=%.2f alley_m=%.2f path_m=%.2f area_m2=%.2f junctions=%d" % [
			name, int(counts.get("lots", 0)), int(counts.get("homes", 0)),
			int(counts.get("gaps", 0)), int(counts.get("commons", 0)),
			int(counts.get("blocks", 0)), float(counts.get("street_m", 0.0)),
			float(counts.get("alley_m", 0.0)), float(counts.get("path_m", 0.0)),
			float(counts.get("area_m2", 0.0)), int(counts.get("junctions", 0)),
		])
		print("DELTA fixture=%s lots=%+d blocks=%+d sig_changed=%s" % [
			name, int(counts.get("lots", 0)) - int(old["lots"]),
			int(counts.get("blocks", 0)) - int(old["blocks"]),
			str(sig != String(old["sig"])),
		])
		_inputs(name, snapshot, cold)
		var warm: Dictionary = _evaluator.call("evaluate", snapshot, cold)
		var warm_report: Dictionary = _evaluator.call("incremental_report", warm)
		print("WARM fixture=%s sig_eq=%s sig_vs_repeat=%s tile_calls=%d reused=%d graph_reused=%s" % [
			name, str(String(_golden.call("signature", warm)) == sig),
			str(String(_golden.call("signature", warm)) == sig_repeat),
			int(warm_report.get("tile_calls", -1)),
			int(warm_report.get("reused_blocks", -1)),
			str(bool(warm_report.get("graph_reused", false))),
		])
		_block_table(name, cold)
		_usable(name, cold)
		_connectivity(name, cold)
		print("PROBE fixture_done=%s" % name)
	print("PROBE DONE fixtures=%d" % FIXTURES.size())


func _inputs(name: String, snapshot: Dictionary, result: Dictionary) -> void:
	var params: Dictionary = snapshot.get("params", {})
	var selected: Array[String] = []
	for key in [
		"pattern", "seed", "lot_width_m", "lot_depth_m", "block_length_m",
		"curviness", "rear_alleys",
	]:
		if params.has(key):
			selected.append("%s=%s" % [key, str(params[key])])
	var entries: Array[String] = []
	for raw in (snapshot.get("entries", []) as Array):
		var entry: Dictionary = raw
		entries.append("%s/edge%s/t%.2f/mode%s" % [
			str(entry.get("id", "")), str(entry.get("edge_index", "")),
			float(entry.get("t_along_edge", 0.0)), str(entry.get("mode", "")),
		])
	var zones: Array[String] = []
	for raw in (result.get("zones", []) as Array):
		var zone: Dictionary = raw
		var polygon: PackedVector2Array = FrontageLoop.polygon_of(
			zone.get("polygon", PackedVector2Array()))
		zones.append("%s/%s/%.2f" % [
			str(zone.get("key", "")), str(zone.get("category", "")),
			absf(Geom2D.signed_area(polygon)),
		])
	var boundary: PackedVector2Array = result.get("boundary", PackedVector2Array())
	print("INPUT fixture=%s boundary_pts=%d boundary_m2=%.2f entries=%d zones=%d" % [
		name, boundary.size(), absf(Geom2D.signed_area(boundary)),
		entries.size(), zones.size(),
	])
	print("INPUT fixture=%s params=[%s]" % [name, ", ".join(selected)])
	print("INPUT fixture=%s entries=[%s]" % [name, ", ".join(entries)])
	print("INPUT fixture=%s zones=[%s]" % [name, ", ".join(zones)])


func _block_table(name: String, result: Dictionary) -> void:
	var by_block := {}
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		var key := String(lot.get("block_key", &""))
		if key == "":
			continue
		if not by_block.has(key):
			by_block[key] = []
		(by_block[key] as Array).append(lot)
	var internal := {}
	var cached: Dictionary = result.get("_blocks_cache", {})
	for raw in (cached.get("blocks", []) as Array):
		var block: Dictionary = raw
		internal[String(block.get("key", &""))] = block
	var fail_keys: Array[String] = []
	for raw in (result.get("blocks", []) as Array):
		var block: Dictionary = raw
		var key := String(block.get("key", &""))
		var inner: Dictionary = internal.get(key, block)
		var rows: Array = by_block.get(key, [])
		var coverage: Dictionary = _tiler.call("check_coverage", inner, rows)
		var homes := 0
		var gaps := 0
		var commons := 0
		var item_area := 0.0
		var commons_area := 0.0
		for raw_lot in rows:
			var lot: Dictionary = raw_lot
			var area := absf(Geom2D.signed_area(FrontageLoop.polygon_of(
				lot.get("polygon", PackedVector2Array()))))
			item_area += area
			match StringName(str(lot.get("kind", &""))):
				&"lot":
					homes += 1
				&"gap":
					gaps += 1
				&"commons":
					commons += 1
					commons_area += area
		var hole_area := 0.0
		for raw_hole in (block.get("holes", []) as Array):
			hole_area += absf(Geom2D.signed_area(
				FrontageLoop.polygon_of(raw_hole)))
		var outer: PackedVector2Array = FrontageLoop.polygon_of(
			block.get("polygon", PackedVector2Array()))
		var ok := bool(coverage.get("ok", false))
		if not ok:
			fail_keys.append(key)
		print("BLOCK fixture=%s key=%s remnant=%s area=%.2f holes=%d hole_m2=%.2f items=%d homes=%d gaps=%d commons=%d item_m2=%.2f commons_m2=%.2f gate=%s err=%.5f outside=%d overlaps=%d untyped=%d" % [
			name, key, str(bool(inner.get("remnant", false))),
			absf(Geom2D.signed_area(outer)),
			(block.get("holes", []) as Array).size(), hole_area, rows.size(),
			homes, gaps, commons, item_area, commons_area, str(ok),
			float(coverage.get("area_error_ratio", 0.0)),
			(coverage.get("outside", []) as Array).size(),
			(coverage.get("overlaps", []) as Array).size(),
			(coverage.get("untyped", []) as Array).size(),
		])
	fail_keys.sort()
	print("GATE4 fixture=%s failing=%d keys=%s pinned_old_key_present=%s" % [
		name, fail_keys.size(), str(fail_keys), str(fail_keys.has("block_b15f463f")),
	])


func _usable(name: String, result: Dictionary) -> void:
	var boundary: PackedVector2Array = result.get("boundary", PackedVector2Array())
	var boundary_area := absf(Geom2D.signed_area(boundary))
	var block_outer := 0.0
	var hole_total := 0.0
	var usable := 0.0
	for raw in (result.get("blocks", []) as Array):
		var block: Dictionary = raw
		var outer: PackedVector2Array = FrontageLoop.polygon_of(
			block.get("polygon", PackedVector2Array()))
		var outer_area := absf(Geom2D.signed_area(outer))
		block_outer += outer_area
		var holes: Array[PackedVector2Array] = []
		for raw_hole in (block.get("holes", []) as Array):
			var hole: PackedVector2Array = FrontageLoop.polygon_of(raw_hole)
			if hole.size() >= 3:
				holes.append(Geom2D.to_ccw(hole))
		var hole_area := 0.0
		for ring in _merge(holes):
			hole_area += _inside_area(outer, ring)
		hole_total += hole_area
		usable += outer_area - hole_area
	# Exact land equation: boundary = usable (block outer minus holes) + holes + reserve
	# (boundary minus every block outer). The reserve is the only area that needs cutter
	# attribution, and it is sampled because a reserve with interior blocks is a polygon
	# with holes, which Clipper returns as `[outer, -block]` rather than usable pieces.
	var residual_area := boundary_area - block_outer
	var zone_cutters := _zone_cutters(result.get("zones", []))
	var road_cutters := _road_cutters(result.get("street_graph", {}))
	var zone_excluded := 0.0
	for zone in zone_cutters:
		zone_excluded += _inside_area(boundary, zone)
	var sampled := _sample_reserve(boundary, result.get("blocks", []),
		zone_cutters, road_cutters)
	print("AREA fixture=%s boundary=%.2f block_outer=%.2f hole=%.2f usable=%.2f residual=%.2f usable_plus_residual_plus_holes=%.2f" % [
		name, boundary_area, block_outer, hole_total, usable, residual_area,
		usable + residual_area + hole_total,
	])
	print("AREA fixture=%s zone_excluded=%.2f reserve_sampled=%.2f reserve_zone=%.2f reserve_road=%.2f reserve_other=%.2f cells=%d step=%.1f" % [
		name, zone_excluded, float(sampled["reserve"]), float(sampled["zone"]),
		float(sampled["road"]), float(sampled["other"]), int(sampled["cells"]),
		float(sampled["step"]),
	])


func _connectivity(name: String, result: Dictionary) -> void:
	var graph: Dictionary = result.get("street_graph", {})
	var nodes := {}
	for raw in (graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		nodes[String(node.get("key", &""))] = node
	var adjacency := {}
	for key in nodes.keys():
		adjacency[key] = []
	for raw in (graph.get("edges", []) as Array):
		var edge: Dictionary = raw
		var a := String(edge.get("a", &""))
		var b := String(edge.get("b", &""))
		if a == "" or b == "":
			continue
		if not adjacency.has(a):
			adjacency[a] = []
		if not adjacency.has(b):
			adjacency[b] = []
		(adjacency[a] as Array).append(b)
		(adjacency[b] as Array).append(a)
	var component := {}
	var sizes: Array[int] = []
	var main_id := -1
	var main_size := -1
	for key in adjacency.keys():
		if component.has(key):
			continue
		var id := sizes.size()
		var stack: Array[String] = [String(key)]
		component[String(key)] = id
		var size := 0
		while not stack.is_empty():
			var current: String = stack.pop_back()
			size += 1
			for next in (adjacency.get(current, []) as Array):
				var next_key := String(next)
				if component.has(next_key):
					continue
				component[next_key] = id
				stack.append(next_key)
		sizes.append(size)
		if size > main_size:
			main_size = size
			main_id = id
	var isolated := 0
	for key in nodes.keys():
		if (adjacency.get(key, []) as Array).is_empty():
			isolated += 1
	var members := {}
	for key in adjacency.keys():
		var id := int(component.get(key, -1))
		if not members.has(id):
			members[id] = []
		(members[id] as Array).append(String(key))
	for id in sizes.size():
		if id == main_id:
			continue
		var node_rows: Array[String] = []
		for key in (members.get(id, []) as Array):
			var node: Dictionary = nodes.get(String(key), {})
			node_rows.append("%s/%s" % [String(key), str(node.get("kind", ""))])
		var edge_rows: Array[String] = []
		for raw in (graph.get("edges", []) as Array):
			var edge: Dictionary = raw
			var a := String(edge.get("a", &""))
			var b := String(edge.get("b", &""))
			if int(component.get(a, -2)) == id and int(component.get(b, -3)) == id:
				edge_rows.append("%s/%s" % [str(edge.get("key", "")), str(edge.get("class", ""))])
		node_rows.sort()
		edge_rows.sort()
		print("CONNECT fixture=%s other_component=%d size=%d nodes=[%s] edges=[%s]" % [
			name, id, int(sizes[id]), ", ".join(node_rows), ", ".join(edge_rows),
		])
	var entries: Array[String] = []
	var entries_main := 0
	for key in nodes.keys():
		var node: Dictionary = nodes[key]
		if StringName(str(node.get("kind", &""))) != &"entry":
			continue
		var id := int(component.get(key, -1))
		if id == main_id:
			entries_main += 1
		entries.append("%s/comp%d/deg%d" % [
			key, id, (adjacency.get(key, []) as Array).size(),
		])
	var homes := 0
	var served := 0
	var unserved: Array[String] = []
	var alley_access := 0
	var rear_alley := 0
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &""))) != &"lot":
			continue
		homes += 1
		var access := StringName(str(lot.get("access_edge", &"")))
		var frontage := StringName(str(lot.get("frontage_edge", &"")))
		var has_access := access != &"" or frontage != &""
		if not has_access:
			for raw_stretch in (lot.get("frontage_stretches", []) as Array):
				if raw_stretch is Dictionary and StringName(str(
						(raw_stretch as Dictionary).get("edge_key", &""))) != &"":
					has_access = true
					break
		if has_access:
			served += 1
		else:
			unserved.append(String(lot.get("key", &"")))
		if String(access).begins_with("a:"):
			alley_access += 1
		if StringName(str(lot.get("garage", &""))) == &"rear_alley":
			rear_alley += 1
	var remnant_blocks := 0
	var frontage_blocks := 0
	var cached: Dictionary = result.get("_blocks_cache", {})
	for raw in (cached.get("blocks", []) as Array):
		var block: Dictionary = raw
		if bool(block.get("remnant", false)):
			remnant_blocks += 1
			continue
		var loop: Variant = block.get("loop", {})
		if loop is Dictionary and not (((loop as Dictionary).get(
				"stretches", []) as Array).is_empty()):
			frontage_blocks += 1
	unserved.sort()
	print("CONNECT fixture=%s graph_components=%d sizes=%s isolated_nodes=%d entries=%d entries_main=%d entry_rows=[%s]" % [
		name, sizes.size(), str(sizes), isolated, entries.size(), entries_main,
		", ".join(entries),
	])
	print("CONNECT fixture=%s homes=%d served=%d unserved=%d unserved_keys=%s alley_access=%d rear_alley=%d frontage_blocks=%d remnant_blocks=%d" % [
		name, homes, served, unserved.size(), str(unserved), alley_access,
		rear_alley, frontage_blocks, remnant_blocks,
	])


func _zone_cutters(zones: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for raw in zones:
		if not (raw is Dictionary):
			continue
		var zone: Dictionary = raw
		var polygon: PackedVector2Array = FrontageLoop.polygon_of(
			zone.get("polygon", PackedVector2Array()))
		if polygon.size() >= 3:
			out.append(Geom2D.to_ccw(FrontageLoop.clean_ring(polygon)))
	return out


func _road_cutters(graph: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var widths := {}
	var nodes := {}
	for raw in (graph.get("nodes", []) as Array):
		var node: Dictionary = raw
		if node.get("pos", null) is Vector2:
			nodes[StringName(str(node.get("key", &"")))] = node["pos"]
	for raw in (graph.get("edges", []) as Array):
		var edge: Dictionary = raw
		var edge_class := StringName(str(edge.get("class", &"local")))
		if edge_class == &"bike" or edge_class == &"walk":
			continue
		var half_width := float(edge.get("half_width", 0.0))
		if half_width <= 0.001:
			continue
		var band := BlockExtractor.band_polygon(
			edge.get("points", PackedVector2Array()), half_width)
		if band.size() >= 3:
			out.append(band)
		for key in [edge.get("a", &""), edge.get("b", &"")]:
			widths[key] = maxf(float(widths.get(key, 0.0)), half_width)
	for key in widths.keys():
		if nodes.has(key):
			var disc := BlockExtractor.circle_polygon(
				nodes[key], float(widths[key]))
			if disc.size() >= 3:
				out.append(disc)
	return out


func _contains_any(cutters: Array[PackedVector2Array], point: Vector2) -> bool:
	for cutter in cutters:
		if Geom2D.point_in_polygon(point, cutter):
			return true
	return false


## Reserve = boundary minus every block outer, attributed by a sample at the centre of a
## 3 m cell. A point in a block hole is reserve (the hole is a road or zone cut-out).
func _sample_reserve(
	boundary: PackedVector2Array,
	blocks: Array,
	zone_cutters: Array[PackedVector2Array],
	road_cutters: Array[PackedVector2Array]
) -> Dictionary:
	var step := 3.0
	var rect := _bounds(boundary)
	var out := {"reserve": 0.0, "zone": 0.0, "road": 0.0, "other": 0.0, "cells": 0, "step": step}
	var product := step * step
	var y := rect.position.y + step * 0.5
	while y < rect.end.y:
		var x := rect.position.x + step * 0.5
		while x < rect.end.x:
			var point := Vector2(x, y)
			if Geom2D.point_in_polygon(point, boundary):
				var in_block := false
				for raw in blocks:
					var block: Dictionary = raw
					var outer: PackedVector2Array = FrontageLoop.polygon_of(
						block.get("polygon", PackedVector2Array()))
					if not Geom2D.point_in_polygon(point, outer):
						continue
					var in_hole := false
					for raw_hole in (block.get("holes", []) as Array):
						if Geom2D.point_in_polygon(point, FrontageLoop.polygon_of(raw_hole)):
							in_hole = true
							break
					if not in_hole:
						in_block = true
						break
				if not in_block:
					out["cells"] = int(out["cells"]) + 1
					out["reserve"] = float(out["reserve"]) + product
					if _contains_any(zone_cutters, point):
						out["zone"] = float(out["zone"]) + product
					elif _contains_any(road_cutters, point):
						out["road"] = float(out["road"]) + product
					else:
						out["other"] = float(out["other"]) + product
			x += step
		y += step
	return out


func _bounds(polygon: PackedVector2Array) -> Rect2:
	var rect := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		rect = rect.expand(point)
	return rect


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
