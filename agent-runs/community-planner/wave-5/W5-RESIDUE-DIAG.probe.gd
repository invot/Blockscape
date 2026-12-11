extends SceneTree
## W5-RESIDUE-DIAG (read-only): why does the residue pass miss case 3's 11.18 m² gap?
## Evaluates fuzz case 3 courts, then reproduces the residue arithmetic step by step.

const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED


func _initialize() -> void:
	var plan := _case_plan(3, &"courts", false)
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	var result := PlanEvaluator.evaluate(snapshot)
	var lots: Array = result.get("lots", []) as Array
	for raw_block in result.get("blocks", []) as Array:
		var block: Dictionary = raw_block
		if String(str(block.get("key", &""))) != "block_2ac50503":
			continue
		var outer := LotTiler.block_polygon(block)
		var holes := LotTiler.block_holes(block)
		var items: Array[PackedVector2Array] = []
		var typed := 0.0
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if String(str(lot.get("block_key", &""))) != "block_2ac50503":
				continue
			var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
			items.append(ring)
			typed += absf(Geom2D.signed_area(ring))
		print("items=%d typed=%.4f block=%.4f diff=%.4f" % [
			items.size(), typed, absf(Geom2D.signed_area(outer)),
			absf(Geom2D.signed_area(outer)) - typed])
		var union: Array[PackedVector2Array] = LotTiler._union_rings(items)
		var union_area := 0.0
		var union_text: Array[String] = []
		for ring in union:
			union_area += absf(Geom2D.signed_area(ring))
			union_text.append("%.3f/%d/%s" % [
				Geom2D.signed_area(ring), ring.size(), str(Geom2D.is_simple(ring))])
		print("union rings=%d area=%.4f [%s]" % [
			union.size(), union_area, ", ".join(PackedStringArray(union_text))])
		var residual: Array[PackedVector2Array] = LotTiler._residual_parts(outer, holes, items)
		var residual_text: Array[String] = []
		var residual_area := 0.0
		for piece in residual:
			residual_area += absf(Geom2D.signed_area(piece))
			residual_text.append("%.4f/%d" % [Geom2D.signed_area(piece), piece.size()])
		print("residual pieces=%d area=%.4f [%s]" % [
			residual.size(), residual_area, ", ".join(PackedStringArray(residual_text))])
		var remaining: Array[PackedVector2Array] = LotTiler._subtract_pieces(
			[outer], LotTiler._union_rings(items), false)
		var remaining_text: Array[String] = []
		for piece in remaining:
			remaining_text.append("%.4f/%d/%s" % [
				Geom2D.signed_area(piece), piece.size(), str(Geom2D.is_simple(piece))])
		print("remaining after union subtract=%d [%s]" % [
			remaining.size(), ", ".join(PackedStringArray(remaining_text))])
		var covered: Array[PackedVector2Array] = LotTiler._cover_parts(remaining, holes)
		print("cover_parts=%d" % covered.size())
		var gap := PackedVector2Array()
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if String(str(lot.get("key", &""))) == "block_2ac50503/commons_28":
				gap = FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		for raw_lot in lots:
			var lot: Dictionary = raw_lot
			if String(str(lot.get("block_key", &""))) != "block_2ac50503":
				continue
			if String(str(lot.get("key", &""))) != "block_2ac50503/lot_15":
				continue
			var other := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
			var hit := 0.0
			for part in Geometry2D.intersect_polygons(gap, other):
				hit += absf(Geom2D.signed_area(part))
			var subtracted: Array[PackedVector2Array] = LotTiler._subtract_pieces([gap], [other], false)
			var left := 0.0
			for part in subtracted:
				left += absf(Geom2D.signed_area(part))
			print("gap=%.4f lot15: intersect=%.4f subtract_left=%.4f parts=%d" % [
				absf(Geom2D.signed_area(gap)), hit, left, subtracted.size()])
			var trimmed: Array[PackedVector2Array] = [gap]
			for sliver in Geometry2D.intersect_polygons(gap, other):
				if absf(Geom2D.signed_area(sliver)) > 0.000001:
					trimmed = LotTiler._subtract_pieces(trimmed, [sliver], false)
			var area_left := 0.0
			var after := 0.0
			for part in trimmed:
				area_left += absf(Geom2D.signed_area(part))
				for piece2 in Geometry2D.intersect_polygons(part, other):
					after += absf(Geom2D.signed_area(piece2))
			print("sliver trim: parts=%d area=%.4f reintersect=%.4f" % [
				trimmed.size(), area_left, after])
		quit()
		return
	print("block not found")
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
	plan.id = &"w5_residue_diag"
	plan.name = "W5-RESIDUE-DIAG fixture"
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
