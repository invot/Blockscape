extends SceneTree
## W5-FAIL-DIAG (read-only): rebuild the named failing fuzz cases from their case index and
## dump the full geometry behind each `check_coverage()` failure.
##
## Uses the exact shipped builder from `tests/test_cp55_invariants.gd`
## (`_random_boundary()` / `_edge_rows()` seeded with `FUZZ_SEED + index * 7919`, arcs when
## the index is even, `perimeter_street = false`), so no generic fixture stands in.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/W5-FAIL-DIAG.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/W5-FAIL-DIAG.probe.log"
const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED
const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const CASES := [1, 3, 19, 31, 61, 68, 76, 112, 129]


func _initialize() -> void:
	_note("start")
	for index in CASES:
		for pattern in PATTERNS:
			for alleys in [false, true]:
				_scan(int(index), pattern, bool(alleys))
	_note("done")
	quit()


func _scan(index: int, pattern: StringName, alleys: bool) -> void:
	var plan := _case_plan(index, pattern, alleys)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", []) as Array
	for raw_block in result.get("blocks", []) as Array:
		var block: Dictionary = raw_block
		var key := StringName(str(block.get("key", &"")))
		var rows: Array = []
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if StringName(str(lot.get("block_key", &""))) == key:
				rows.append(lot)
		if rows.is_empty():
			continue
		if String(key).begins_with("remnant"):
			# The remnant invariant: every row a remnant emits is `commons`, whatever the
			# final pass did to it. Checked on the actual rows, not the emitter's intent.
			var kinds := {}
			for raw_lot in rows:
				var kind := StringName(str((raw_lot as Dictionary).get("kind", &"")))
				kinds[kind] = int(kinds.get(kind, 0)) + 1
			_note("REMNANT case %d %s alleys=%s block %s rows=%d kinds=%s" % [
				index, pattern, alleys, key, rows.size(), str(kinds)])
		var coverage := LotTiler.check_coverage(block, rows)
		# `check_coverage()` reports an overlap above 0.05 m²; the QA sweep reports above
		# 0.01 m², so case 3 is forced through even while the oracle calls it ok.
		if bool(coverage.get("ok", true)) and not (index == 3 and pattern == &"courts"):
			continue
		_report(index, pattern, alleys, key, block, rows, coverage)


func _report(
	index: int, pattern: StringName, alleys: bool, key: StringName,
	block: Dictionary, rows: Array, coverage: Dictionary
) -> void:
	var outer := LotTiler.block_polygon(block)
	var holes := LotTiler.block_holes(block)
	var buildable := absf(Geom2D.signed_area(outer))
	for hole in holes:
		buildable += Geom2D.signed_area(hole)
	buildable = absf(buildable)
	_note("== case %d %s alleys=%s block %s err=%.5f items=%d block_area=%.3f" % [
		index, pattern, alleys, key,
		float(coverage.get("area_error_ratio", 0.0)), rows.size(), buildable])
	_note("   block n=%d simple=%s holes=%d remnant=%s alley=%s loop_len=%.2f bounds=%s" % [
		outer.size(), str(Geom2D.is_simple(outer)), holes.size(),
		str(bool(block.get("remnant", false))), str(bool(block.get("alley", false))),
		float((block.get("loop", {}) as Dictionary).get("length", 0.0)) if block.get("loop", null) is Dictionary else -1.0,
		str(_bounds(outer))])
	var typed := 0.0
	for i in rows.size():
		var lot: Dictionary = rows[i]
		var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		var area := absf(Geom2D.signed_area(ring))
		typed += area
		var inside := _intersection_area(ring, [outer])
		var in_hole := _intersection_area(ring, holes)
		_note("   [%d] %s %s area=%.4f n=%d simple=%s s0=%.3f s1=%.3f inside=%.4f holes=%.4f out=%.4f front=%s issues=%s" % [
			i, str(lot.get("key", &"")), str(lot.get("kind", &"")), area, ring.size(),
			str(Geom2D.is_simple(ring)), float(lot.get("s0", 0.0)), float(lot.get("s1", 0.0)),
			inside, in_hole, maxf(area - inside, 0.0), str(lot.get("frontage_edge", &"")),
			str((lot.get("issues", []) as Array).size())])
	_note("   typed_sum=%.4f buildable=%.4f diff=%.4f ratio=%.5f" % [
		typed, buildable, typed - buildable, absf(typed - buildable) / maxf(buildable, 0.001)])
	for raw in coverage.get("overlaps", []) as Array:
		var row: Dictionary = raw
		var a := int(row.get("a", -1))
		var b := int(row.get("b", -1))
		if a < 0 or b < 0 or a >= rows.size() or b >= rows.size():
			continue
		var first: Dictionary = rows[a]
		var second: Dictionary = rows[b]
		var first_ring := FrontageLoop.polygon_of(first.get("polygon", PackedVector2Array()))
		var second_ring := FrontageLoop.polygon_of(second.get("polygon", PackedVector2Array()))
		var parts := Geometry2D.intersect_polygons(first_ring, second_ring)
		var signed := 0.0
		var absolute := 0.0
		var part_text: Array[String] = []
		for part in parts:
			signed += Geom2D.signed_area(part)
			absolute += absf(Geom2D.signed_area(part))
			part_text.append("%.4f/%d" % [Geom2D.signed_area(part), part.size()])
		_note("   OVERLAP %s(%s) x %s(%s) reported=%.4f signed=%.4f abs=%.4f parts=[%s]" % [
			str(first.get("key", &"")), str(first.get("kind", &"")),
			str(second.get("key", &"")), str(second.get("kind", &"")),
			float(row.get("area_m2", 0.0)), signed, absolute,
			", ".join(PackedStringArray(part_text))])
		_note("      a n=%d simple=%s area=%.4f s0/s1=%.3f/%.3f | b n=%d simple=%s area=%.4f s0/s1=%.3f/%.3f | stored area_m2 a=%.4f b=%.4f" % [
			first_ring.size(), str(Geom2D.is_simple(first_ring)),
			absf(Geom2D.signed_area(first_ring)), float(first.get("s0", 0.0)), float(first.get("s1", 0.0)),
			second_ring.size(), str(Geom2D.is_simple(second_ring)),
			absf(Geom2D.signed_area(second_ring)), float(second.get("s0", 0.0)), float(second.get("s1", 0.0)),
			float(first.get("area_m2", 0.0)), float(second.get("area_m2", 0.0))])
	for raw in coverage.get("outside", []) as Array:
		var row: Dictionary = raw
		var i := int(row.get("index", -1))
		_note("   OUTSIDE %s %s %.4f" % [
			str(row.get("key", &"")), str(row.get("reason", &"")), float(row.get("area_m2", 0.0))])
		if i >= 0 and i < rows.size():
			var ring := FrontageLoop.polygon_of((rows[i] as Dictionary).get("polygon", PackedVector2Array()))
			var outer_parts := Geometry2D.intersect_polygons(ring, outer)
			var collect: Array[String] = []
			for part in outer_parts:
				collect.append("%.4f" % absf(Geom2D.signed_area(part)))
			_note("      ring n=%d simple=%s area=%.4f outer_parts=%d [%s] bounds=%s outer_bounds=%s" % [
				ring.size(), str(Geom2D.is_simple(ring)), absf(Geom2D.signed_area(ring)),
				outer_parts.size(), ", ".join(PackedStringArray(collect)),
				str(_bounds(ring)), str(_bounds(outer))])
	for raw in coverage.get("untyped", []) as Array:
		var row: Dictionary = raw
		var ring := FrontageLoop.polygon_of(row.get("polygon", PackedVector2Array()))
		_note("   UNTYPED %.4f %s n=%d simple=%s bounds=%s" % [
			float(row.get("area_m2", 0.0)), str(row.get("reason", &"")),
			ring.size(), str(Geom2D.is_simple(ring)), str(_bounds(ring))])
		var inside := 0
		var samples := 0
		var by: Array[String] = []
		if ring.size() >= 3:
			var box := _bounds(ring)
			for ix in 7:
				for iy in 7:
					var point := box.position + Vector2(
						box.size.x * (float(ix) + 0.5) / 7.0, box.size.y * (float(iy) + 0.5) / 7.0)
					if not Geom2D.point_in_polygon(point, ring):
						continue
					samples += 1
					for raw_lot in rows:
						var lot: Dictionary = raw_lot
						var lot_ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
						if lot_ring.size() >= 3 and Geom2D.point_in_polygon(point, lot_ring):
							inside += 1
							var lot_key := str(lot.get("key", &""))
							if not by.has(lot_key):
								by.append(lot_key)
							break
		_note("      samples=%d inside_items=%d by=[%s]" % [
			samples, inside, ", ".join(PackedStringArray(by))])


func _intersection_area(ring: PackedVector2Array, others: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for other in others:
		for part in Geometry2D.intersect_polygons(ring, other):
			total += absf(Geom2D.signed_area(part))
	return total


func _bounds(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var box := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		box = box.expand(point)
	return box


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
	plan.id = &"w5_fail_diag"
	plan.name = "W5-FAIL-DIAG fixture"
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
