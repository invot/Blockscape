extends SceneTree
## W5-REMNANT-RING (read-only): is `remnant_da1e4f05`'s polygon's `abs(signed_area)` a
## region an item set can cover? Prints signed vs Clipper-filled area and the split loops.

const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED


func _initialize() -> void:
	var plan := _case_plan(112, &"grid", false)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	for raw_block in result.get("blocks", []) as Array:
		var block: Dictionary = raw_block
		if not String(str(block.get("key", &""))).begins_with("remnant"):
			continue
		var outer := LotTiler.block_polygon(block)
		var holes := LotTiler.block_holes(block)
		print("block=%s n=%d simple=%s signed=%.4f holes=%d remnant_flag=%s" % [
			str(block.get("key", &"")), outer.size(), str(Geom2D.is_simple(outer)),
			Geom2D.signed_area(outer), holes.size(), str(bool(block.get("remnant", false)))])
		var merged := Geometry2D.merge_polygons(outer, outer)
		var filled := 0.0
		var merged_text: Array[String] = []
		for part in merged:
			filled += Geom2D.signed_area(part)
			merged_text.append("%.4f/%d" % [Geom2D.signed_area(part), part.size()])
		print("  clipper merge: %d rings, filled=%.4f [%s]" % [
			merged.size(), filled, ", ".join(PackedStringArray(merged_text))])
		var loops: Array[PackedVector2Array] = LotTiler._split_self_touching(outer)
		for i in loops.size():
			var box := Rect2(loops[i][0], Vector2.ZERO)
			for point in loops[i]:
				box = box.expand(point)
			print("  loop[%d] n=%d signed=%.4f simple=%s bounds=%s" % [
				i, loops[i].size(), Geom2D.signed_area(loops[i]),
				str(Geom2D.is_simple(loops[i])), str(box)])
	print("no remnant block found")
	quit()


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
	plan.id = &"w5_remnant_ring"
	plan.name = "W5-REMNANT-RING fixture"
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
