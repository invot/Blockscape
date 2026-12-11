extends SceneTree
## SEED-CANARY (read-only): the named fuzz canaries, rebuilt from their case index alone.
##
## Uses the exact builder from `tests/test_cp55_invariants.gd` — `_random_boundary()` and
## `_edge_rows()` driven by `RandomNumberGenerator.seed = FUZZ_SEED + index * 7919`, arcs when
## the index is even, `perimeter_street = false` — so no generic fixture stands in for a case.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/SEED-CANARY.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/SEED-CANARY.probe.log"
const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED
const CASES := [
	[25, &"courts", "block_2ac50503"],
	[35, &"courts", "block_59a579e9"],
	[42, &"grid", ""],
]


func _initialize() -> void:
	_note("start")
	for row in CASES:
		for alleys in [false, true]:
			_run(int(row[0]), StringName(row[1]), bool(alleys), String(row[2]))
	_note("done")
	quit()


func _run(index: int, pattern: StringName, alleys: bool, block_key: String) -> void:
	var plan := _case_plan(index, pattern, alleys)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", []) as Array
	var blocks: Array = result.get("blocks", []) as Array
	var label := "case %d %s alleys=%s" % [index, pattern, alleys]
	_note("%s: blocks=%d lots=%d" % [label, blocks.size(), lots.size()])
	for raw_block in blocks:
		var block: Dictionary = raw_block
		var key := String(str(block.get("key", &"")))
		if block_key != "" and key != block_key:
			continue
		var mine: Array = []
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(str(lot.get("block_key", &""))) == StringName(key):
				mine.append(lot)
		var coverage := LotTiler.check_coverage(block, mine)
		var untyped_rows: Array[String] = []
		for raw_untyped in coverage.get("untyped", []) as Array:
			var row: Dictionary = raw_untyped
			untyped_rows.append("%.2f(%s)" % [
				float(row.get("area_m2", 0.0)), str(row.get("reason", &""))])
		var overlap_rows: Array[String] = []
		for raw_overlap in coverage.get("overlaps", []) as Array:
			var row: Dictionary = raw_overlap
			overlap_rows.append("%d x %d %.4f" % [
				int(row.get("a", 0)), int(row.get("b", 0)), float(row.get("area_m2", 0.0))])
		var outside_rows: Array[String] = []
		for raw_outside in coverage.get("outside", []) as Array:
			var row: Dictionary = raw_outside
			outside_rows.append("%s %.2f" % [str(row.get("key", &"")), float(row.get("area_m2", 0.0))])
		_note("  %s err=%.5f items=%d untyped=[%s] overlaps=[%s] outside=[%s]" % [
			key, float(coverage.get("area_error_ratio", 0.0)), mine.size(),
			", ".join(PackedStringArray(untyped_rows)),
			", ".join(PackedStringArray(overlap_rows)),
			", ".join(PackedStringArray(outside_rows)),
		])
		_untyped_detail(key, coverage.get("untyped", []) as Array, mine)
		_overlap_detail(key, coverage.get("overlaps", []) as Array, mine)


## Is an untyped row real independent land, or a phantom? Membership of points inside it
## against every item, and a twin test against the other rows (same bounds and area).
func _untyped_detail(key: String, rows: Array, items: Array) -> void:
	var rings: Array[PackedVector2Array] = []
	for raw in rows:
		var row: Dictionary = raw
		var ring := FrontageLoop.polygon_of(row.get("polygon", PackedVector2Array()))
		rings.append(ring)
	for index in rings.size():
		var ring := rings[index]
		if ring.size() < 3:
			_note("    untyped[%d] has no polygon" % index)
			continue
		var area := absf(Geom2D.signed_area(ring))
		var box := Rect2(ring[0], Vector2.ZERO)
		for point in ring:
			box = box.expand(point)
		var inside_items := 0
		var samples := 0
		var covered_by: Array[String] = []
		for ix in 5:
			for iy in 5:
				var point := box.position + Vector2(
					box.size.x * (float(ix) + 0.5) / 5.0, box.size.y * (float(iy) + 0.5) / 5.0)
				if not Geom2D.point_in_polygon(point, ring):
					continue
				samples += 1
				for raw_item in items:
					var item: Dictionary = raw_item
					var item_ring := FrontageLoop.polygon_of(item.get("polygon", PackedVector2Array()))
					if item_ring.size() >= 3 and Geom2D.point_in_polygon(point, item_ring):
						inside_items += 1
						var item_key := str(item.get("key", &""))
						if not covered_by.has(item_key):
							covered_by.append(item_key)
						break
		var twins: Array[int] = []
		for other in rings.size():
			if other == index:
				continue
			if absf(absf(Geom2D.signed_area(rings[other])) - area) <= 0.001:
				twins.append(other)
		_note("    untyped[%d] n=%d area=%.4f bounds=%s simple=%s samples=%d inside_items=%d twins=%s by=[%s]" % [
			index, ring.size(), area, str(box), str(Geom2D.is_simple(ring)), samples,
			inside_items, str(twins), ",".join(PackedStringArray(covered_by))])


func _overlap_detail(key: String, rows: Array, items: Array) -> void:
	for raw in rows:
		var row: Dictionary = raw
		var a := int(row.get("a", -1))
		var b := int(row.get("b", -1))
		if a < 0 or b < 0 or a >= items.size() or b >= items.size():
			continue
		var first: Dictionary = items[a]
		var second: Dictionary = items[b]
		var first_ring := FrontageLoop.polygon_of(first.get("polygon", PackedVector2Array()))
		var second_ring := FrontageLoop.polygon_of(second.get("polygon", PackedVector2Array()))
		var area := 0.0
		for part in Geometry2D.intersect_polygons(first_ring, second_ring):
			area += absf(Geom2D.signed_area(part))
		_note("    overlap %s x %s: %.4f | a n=%d simple=%s area=%.3f kinds=%s/%s | b n=%d simple=%s area=%.3f" % [
			str(first.get("key", &"")), str(second.get("key", &"")), area,
			first_ring.size(), str(Geom2D.is_simple(first_ring)),
			absf(Geom2D.signed_area(first_ring)), str(first.get("kind", &"")),
			str(second.get("kind", &"")), second_ring.size(),
			str(Geom2D.is_simple(second_ring)), absf(Geom2D.signed_area(second_ring))])


# --- the shipped seed builder, copied verbatim ---------------------------------


func _random_boundary(rng: RandomNumberGenerator, radius_min := 30.0, radius_max := 50.0) -> PackedVector2Array:
	var count := rng.randi_range(3, 9)
	var slot := TAU / float(count)
	var radius := rng.randf_range(radius_min, radius_max)
	var points := PackedVector2Array()
	for index in count:
		var angle := slot * float(index) + rng.randf_range(-0.3, 0.3) * slot
		var reach := radius * rng.randf_range(0.7, 1.0)
		points.append(Vector2(cos(angle), sin(angle)) * reach)
	return points


func _edge_rows(boundary: PackedVector2Array, rng: RandomNumberGenerator, arcs: bool) -> Array:
	var rows: Array = []
	for index in boundary.size():
		rows.append({
			"start": boundary[index],
			"end": boundary[(index + 1) % boundary.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	if not arcs:
		return rows
	for index in rows.size():
		if rng.randf() > 0.34:
			continue
		var row: Dictionary = rows[index]
		var length := (row["start"] as Vector2).distance_to(row["end"] as Vector2)
		var requested := rng.randf_range(-0.22, 0.22) * length
		var clamped := ArcEdgeMath.clamp_bulge(rows, index, requested, {"world_rect": WORLD_RECT})
		row["bulge_h"] = float(clamped.get("h", 0.0))
	return rows


func _case_plan(index: int, pattern: StringName, alleys: bool) -> CommunityPlan:
	var rng := RandomNumberGenerator.new()
	rng.seed = FUZZ_SEED + index * 7919
	var boundary := _random_boundary(rng)
	var arcs := index % 2 == 0
	var plan := CommunityPlan.new()
	plan.id = &"seed_canary"
	plan.name = "SEED-CANARY fixture"
	for row in _edge_rows(boundary, rng, arcs):
		plan.edges.append(CommunityEdge.from_dict(row))
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	plan.entries.append(entry)
	plan.params.pattern = pattern
	plan.params.seed = index
	plan.params.rear_alleys = alleys
	plan.params.perimeter_street = false
	plan.sanitise()
	return plan


func _note(line: String) -> void:
	print(line)
	var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(line)
	file.close()
