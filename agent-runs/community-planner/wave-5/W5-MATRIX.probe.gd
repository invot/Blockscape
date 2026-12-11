extends SceneTree
## W5-MATRIX (read-only): the complete failing matrix of the seeded fuzz suite.
##
## Walks index 1..300 x four patterns x rear_alleys false/true with the exact shipped
## builder (`FUZZ_SEED + index * 7919`, arcs on even indices, `perimeter_street = false`)
## and prints EVERY failing block, not the first eight. One line per failure row with the
## item keys, so a repair can be reproduced from the case index alone.
##
##   GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
##     -s res://agent-runs/community-planner/wave-5/W5-MATRIX.probe.gd

const LOG := "res://agent-runs/community-planner/wave-5/W5-MATRIX.probe.log"
const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED
const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const CASE_COUNT := 300


func _initialize() -> void:
	_note("start")
	var counts := {"coverage": 0, "overlaps": 0, "outside": 0, "untyped": 0}
	var started := Time.get_ticks_msec()
	for index in range(1, CASE_COUNT + 1):
		for pattern in PATTERNS:
			for alleys in [false, true]:
				_case(index, pattern, bool(alleys), counts)
		if index % 25 == 0:
			_note("progress %d/%d cases, %d ms, %s" % [
				index, CASE_COUNT, Time.get_ticks_msec() - started, str(counts)])
	_note("summary %s total_ms=%d" % [str(counts), Time.get_ticks_msec() - started])
	_note("done")
	quit()


func _case(index: int, pattern: StringName, alleys: bool, counts: Dictionary) -> void:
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
		var coverage := LotTiler.check_coverage(block, rows)
		if bool(coverage.get("ok", true)):
			continue
		counts["coverage"] = int(counts["coverage"]) + 1
		_note("FAIL case %d %s alleys=%s block %s err=%.5f items=%d" % [
			index, pattern, alleys, key,
			float(coverage.get("area_error_ratio", 0.0)), rows.size()])
		for raw in coverage.get("overlaps", []) as Array:
			var row: Dictionary = raw
			var a := int(row.get("a", -1))
			var b := int(row.get("b", -1))
			counts["overlaps"] = int(counts["overlaps"]) + 1
			var first := _key_kind(rows, a)
			var second := _key_kind(rows, b)
			_note("   overlap %s x %s %.4f" % [
				first, second, float(row.get("area_m2", 0.0))])
		for raw in coverage.get("outside", []) as Array:
			var row: Dictionary = raw
			counts["outside"] = int(counts["outside"]) + 1
			_note("   outside %s %s %.4f" % [
				str(row.get("key", &"")), str(row.get("reason", &"")),
				float(row.get("area_m2", 0.0))])
		for raw in coverage.get("untyped", []) as Array:
			var row: Dictionary = raw
			counts["untyped"] = int(counts["untyped"]) + 1
			_note("   untyped %.4f %s" % [
				float(row.get("area_m2", 0.0)), str(row.get("reason", &""))])


func _key_kind(rows: Array, index: int) -> String:
	if index < 0 or index >= rows.size():
		return "?"
	var lot: Dictionary = rows[index]
	return "%s(%s)" % [str(lot.get("key", &"")), str(lot.get("kind", &""))]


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
	plan.id = &"w5_matrix"
	plan.name = "W5-MATRIX fixture"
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
