extends SceneTree
## MIXED-FINAL item-level diagnostic (temporary, read-only; kept with its log as evidence).
##
## For each item of `block_19d8977d` and `block_31149304`: winding, simplicity, repeated
## vertices (self-touching), area, area inside the buildable land, the deficit, and the
## pairwise overlap with every other item. Nothing here changes production code.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/MIXED-ITEM-DIAG.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/MIXED-ITEM-DIAG.probe.log"
const TARGETS := ["block_19d8977d", "block_31149304"]


func _initialize() -> void:
	_note("start")
	var mixed := _rect_snapshot(400.0, 400.0, {
		"pattern": "mixed", "seed": 7, "lot_width_m": 12.0, "lot_depth_m": 20.0,
		"block_length_m": 120.0, "curviness": 0.45, "rear_alleys": true,
	}, 3, [
		{"key": &"zone_park", "category": 2, "origin": Vector2(40, 40), "width": 70.0,
			"depth": 60.0},
		{"key": &"zone_shops", "category": 1, "origin": Vector2(250, 280), "width": 90.0,
			"depth": 60.0},
	])
	var result := PlanEvaluator.evaluate(mixed)
	var warm := PlanEvaluator.evaluate(mixed, result)
	var params := PlanEvaluator.worker_params(mixed)
	_note("RESULT KEYS %s" % var_to_str(result.keys()))
	_note("PARAMS zone_polygons=%d zones=%d" % [
		(params.get("zone_polygons", []) as Array).size(),
		(params.get("zones", []) as Array).size(),
	])
	# The evaluator injects resolved zone rows into the tiling params (`zone_polygons`); a
	# direct tile without them is a different part. Use them when the result exposes them.
	var evaluator_params: Dictionary = params.duplicate(true)
	if result.get("params", null) is Dictionary \
			and ((result["params"] as Dictionary).get("zone_polygons", []) as Array).size() > 0:
		evaluator_params = (result["params"] as Dictionary).duplicate(true)
	_note("PARAMS evaluator zone_polygons=%d" % [
		(evaluator_params.get("zone_polygons", []) as Array).size(),
	])
	_note("COLD/WARM cold counts=%s lots=%d" % [
		var_to_str(result.get("counts", {})), (result.get("lots", []) as Array).size(),
	])
	_note("COLD/WARM warm counts=%s lots=%d" % [
		var_to_str(warm.get("counts", {})), (warm.get("lots", []) as Array).size(),
	])
	_note("COLD/WARM warm timings=%s" % var_to_str(warm.get("timings", {})))
	for raw in result.get("blocks", []) as Array:
		var key := String(str((raw as Dictionary).get("key", &"")))
		if not TARGETS.has(key):
			continue
		_note("COLD/WARM %s: cold_items=%d warm_items=%d" % [
			key, _items_of(result, key), _items_of(warm, key),
		])
	var lots: Array = result.get("lots", [])
	# The public block rows carry only key/polygon/holes/alley; a re-tile from them rebuilds
	# the frontage loop from the raw polygon and is a different part. Compare against the
	# internal blocks the evaluator actually tiled (`_blocks_cache`), which keep
	# `loop`/`street_graph`/`rear_line`.
	var internal: Array = result.get("blocks", []) as Array
	var blocks_cache: Variant = result.get("_blocks_cache", null)
	if blocks_cache is Dictionary and (blocks_cache as Dictionary).get("blocks", null) is Array:
		internal = (blocks_cache as Dictionary)["blocks"] as Array
	_note("INTERNAL BLOCKS %d (public %d) loop_present=%s" % [
		internal.size(), (result.get("blocks", []) as Array).size(),
		str(not internal.is_empty() and (internal[0] as Dictionary).has("loop")),
	])
	for raw in internal:
		var block: Dictionary = raw
		var key := String(str(block.get("key", &"")))
		if not TARGETS.has(key):
			continue
		_dump(block, lots, params)
		# Same block, tiled directly: separates "the completion pass emits nothing" from
		# "the evaluator drops items after tiling".
		var own := LotTiler.tile(block, evaluator_params, mixed.get("overrides", []) as Array)
		var coverage := LotTiler.check_coverage(block, own)
		var own_area := 0.0
		for raw_own in own:
			own_area += float((raw_own as Dictionary).get("area_m2", 0.0))
		_note("  DIRECT TILE (plan overrides) %s: items=%d item_area=%.2f err=%.5f untyped=%d overlaps=%d outside=%d" % [
			key, own.size(), own_area, float(coverage.get("area_error_ratio", 0.0)),
			(coverage.get("untyped", []) as Array).size(),
			(coverage.get("overlaps", []) as Array).size(),
			(coverage.get("outside", []) as Array).size(),
		])
		# Which items the evaluator does not carry: the direct tile is complete, so a missing
		# key is dropped after tiling, not lost in the tiler.
		var block_key := StringName(key)
		var own_keys := {}
		for raw_own in own:
			own_keys[str((raw_own as Dictionary).get("key", &""))] = true
		for raw_eval in lots:
			var lot: Dictionary = raw_eval
			if StringName(str(lot.get("block_key", &""))) != block_key:
				continue
			var lot_key := str(lot.get("key", &""))
			if own_keys.has(lot_key):
				own_keys.erase(lot_key)
			else:
				_note("  EVALUATOR-ONLY %s kind=%s" % [lot_key, str(lot.get("kind", &""))])
		for missing in own_keys.keys():
			_note("  DROPPED %s" % str(missing))
	_grid_fingerprint(result)
	_note("done")
	quit(0)


func _items_of(result: Dictionary, key: String) -> int:
	var count := 0
	for raw in result.get("lots", []) as Array:
		if StringName(str((raw as Dictionary).get("block_key", &""))) == StringName(key):
			count += 1
	return count


func _dump(block: Dictionary, all_lots: Array, params: Dictionary) -> void:
	var block_key := StringName(str(block.get("key", &"")))
	var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
	var holes: Array[PackedVector2Array] = []
	for raw_hole in block.get("holes", []) as Array:
		holes.append(raw_hole)
	var block_area := absf(Geom2D.signed_area(outer))
	for hole in holes:
		block_area -= _inside_area(outer, hole)
	var items: Array[PackedVector2Array] = []
	var keys: Array[String] = []
	var kinds: Array[String] = []
	for raw in all_lots:
		var lot: Dictionary = raw
		if StringName(str(lot.get("block_key", &""))) != block_key:
			continue
		items.append(FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array())))
		keys.append(str(lot.get("key", &"")))
		kinds.append(str(lot.get("kind", &"")))
	_note("BLOCK %s keys=%s loop_len=%.3f poly=%d holes=%d" % [
		str(block_key), "|".join(PackedStringArray(block.keys())),
		float(LotTiler.loop_for(block, params).get("length", -1.0)),
		LotTiler.block_polygon(block).size(), LotTiler.block_holes(block).size(),
	])
	var zone_holes: Array = block.get("zone_holes", []) as Array
	var zone_inside := 0.0
	for raw_zone in zone_holes:
		var zone_poly := FrontageLoop.polygon_of(raw_zone)
		if zone_poly.size() >= 3:
			zone_inside += _inside_area(outer, zone_poly)
	_note("BLOCK %s area=%.2f holes=%d items=%d zone_holes=%d zone_inside=%.2f land=%.2f" % [
		str(block_key), block_area, holes.size(), items.size(), zone_holes.size(),
		zone_inside, block_area - zone_inside])

	var total := 0.0
	var inside_sum := 0.0
	for i in items.size():
		var item: PackedVector2Array = items[i]
		var signed := Geom2D.signed_area(item)
		var total_area := absf(signed)
		var in_outer := _inside_area(outer, item)
		var in_holes := 0.0
		for hole in holes:
			in_holes += _inside_area(item, hole)
		var inside := maxf(in_outer - in_holes, 0.0)
		var deficit := total_area - inside
		var repeats := _repeated_vertices(item)
		total += total_area
		inside_sum += inside
		var winding := "ccw" if signed > 0.0 else "cw"
		if absf(deficit) > 0.01 or repeats > 0 or not Geom2D.is_simple(item):
			_note("  [%d] %s kind=%s area=%.3f %s simple=%s repeated=%d in_buildable=%.3f deficit=%.3f" % [
				i, keys[i], kinds[i], total_area, winding, str(Geom2D.is_simple(item)),
				repeats, inside, deficit,
			])
	_note("  SUM area=%.3f inside=%.3f deficit=%.3f block=%.3f err=%.5f" % [
		total, inside_sum, total - inside_sum, block_area, absf(total - block_area) / block_area,
	])
	# Pairwise overlap, reported only when above tolerance.
	for i in items.size():
		var box_a := _bounds(items[i])
		for j in range(i + 1, items.size()):
			var box_b := _bounds(items[j])
			if not box_a.intersects(box_b):
				continue
			var area := 0.0
			for part in Geometry2D.intersect_polygons(items[i], items[j]):
				area += absf(Geom2D.signed_area(part))
			if area > 0.05:
				_note("  OVERLAP %s x %s = %.3f m2" % [keys[i], keys[j], area])
	# Sampler: independent of the item geometry, counts cells whose centre is in buildable
	# land and in no item, and cells counted twice.
	var box := _bounds(outer)
	var cells := 60
	var uncovered := 0
	var twice := 0
	var covered := 0
	for ix in cells:
		for iy in cells:
			var point := box.position + Vector2(
				box.size.x * (float(ix) + 0.5) / float(cells),
				box.size.y * (float(iy) + 0.5) / float(cells))
			if not Geom2D.point_in_polygon(point, outer):
				continue
			var in_hole := false
			for hole in holes:
				if Geom2D.point_in_polygon(point, hole):
					in_hole = true
					break
			if in_hole:
				continue
			var count := 0
			for item in items:
				if Geom2D.point_in_polygon(point, item):
					count += 1
			if count == 0:
				uncovered += 1
			elif count > 1:
				twice += 1
			else:
				covered += 1
	_note("  SAMPLER cells=%d covered=%d uncovered=%d twice=%d" % [
		cells * cells, covered, uncovered, twice,
	])


## grid_150 remnant fingerprint with one interior street edge shifted, so a diagnostic can
## say whether the remnant's bounds actually move with a street.
func _grid_fingerprint(result: Dictionary) -> void:
	var boundary: PackedVector2Array = result.get("boundary", PackedVector2Array())
	var graph: Dictionary = result.get("street_graph", {})
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		if not bool(block.get("remnant", false)):
			continue
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		_note("GRID REMNANT %s bounds=%s area=%.2f" % [
			str(block.get("key", &"")), str(_bounds(outer)),
			absf(Geom2D.signed_area(outer)),
		])
	# Same extraction with every interior street point shifted by 1 m in x: the remnant is
	# built from the boundary minus streets, so its bounds must not follow an interior edge.
	var shifted := graph.duplicate(true)
	var edges: Array = []
	for raw in shifted.get("edges", []) as Array:
		var edge: Dictionary = raw
		var moved := edge.duplicate()
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		var out := PackedVector2Array()
		for point in points:
			out.append(point + Vector2(1.0, 0.0))
		moved["points"] = out
		edges.append(moved)
	shifted["edges"] = edges
	var blocks := BlockExtractor.extract(boundary, shifted, [], {})
	for raw in blocks:
		var block: Dictionary = raw
		if not bool(block.get("remnant", false)):
			continue
		var outer: PackedVector2Array = block.get("polygon", PackedVector2Array())
		_note("SHIFTED REMNANT bounds=%s area=%.2f key=%s" % [
			str(_bounds(outer)), absf(Geom2D.signed_area(outer)), str(block.get("key", &"")),
		])


func _repeated_vertices(polygon: PackedVector2Array) -> int:
	var seen := {}
	var repeats := 0
	for point in polygon:
		var key := "%.4f,%.4f" % [point.x, point.y]
		if seen.has(key):
			repeats += 1
		else:
			seen[key] = true
	return repeats


func _inside_area(outer: PackedVector2Array, ring: PackedVector2Array) -> float:
	var total := 0.0
	for part in Geometry2D.intersect_polygons(outer, ring):
		total += absf(Geom2D.signed_area(part))
	return total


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
	plan.id = &"mixed_item_diag"
	plan.name = "MIXED-FINAL fixture"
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
