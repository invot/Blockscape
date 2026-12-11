extends SceneTree
## Exact measurement of one cp53 block (evidence only, no gate, no test edit).
##
## Block `block_94a3b180` of `mixed_400` is the only block that fails Gate 4 on the frozen
## kernel: 16 items, 808.80 m2 typed against a 814.31 m2 block. This probe answers "where is
## the 5.51 m2" from the exact cp53 fixture: the emitted items, the checker's own rows, the
## normalized land the items were clipped against, and the residual the completion pass sees.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/CP53-BLOCK-PROBE.probe.gd

const BLOCK := "block_94a3b180"


func _initialize() -> void:
	var test_script := load("res://tests/test_cp53_perf.gd") as GDScript
	var evaluator := load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	var suite: Variant = test_script.new()
	var snapshot: Dictionary = suite.call("_snapshot", "mixed_400")
	var result: Dictionary = evaluator.call("evaluate", snapshot)
	var lots: Array = []
	var block_row := {}
	for raw in (result.get("blocks", []) as Array):
		var row: Dictionary = raw
		if str(row.get("key", "")) == BLOCK:
			block_row = row
			break
	for raw in (result.get("lots", []) as Array):
		var lot: Dictionary = raw
		if str(lot.get("block_key", "")) == BLOCK:
			lots.append(lot)
	if block_row.is_empty():
		print("PROBE FAIL: block %s not in the plan" % BLOCK)
		quit(1)
		return

	var outer := FrontageLoop.polygon_of(block_row.get("polygon", PackedVector2Array()))
	var holes: Array[PackedVector2Array] = []
	for raw in (block_row.get("holes", []) as Array):
		var ring := FrontageLoop.polygon_of(raw)
		if ring.size() >= 3:
			holes.append(ring)
	print("BLOCK %s outer_n=%d simple=%s area=%.4f holes=%d region=%.4f" % [
		BLOCK, outer.size(), str(Geom2D.is_simple(outer)),
		absf(Geom2D.signed_area(outer)), holes.size(),
		LotTiler._region_area(outer, holes),
	])

	var typed := 0.0
	for raw in lots:
		var lot: Dictionary = raw
		var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		var area := absf(Geom2D.signed_area(ring))
		typed += area
		print("  ITEM %-42s kind=%-8s area=%9.4f n=%3d simple=%s pinned=%s issues=%d" % [
			str(lot.get("key", "")), str(lot.get("kind", "")), area, ring.size(),
			str(Geom2D.is_simple(ring)), str(lot.get("pinned", false)),
			(lot.get("issues", []) as Array).size(),
		])
	print("TYPED items=%d sum=%.4f block=%.4f diff=%.4f" % [
		lots.size(), typed, LotTiler._region_area(outer, holes),
		LotTiler._region_area(outer, holes) - typed,
	])

	var land: Array[PackedVector2Array] = LotTiler._buildable_region(outer, holes)
	var land_area := 0.0
	for piece in land:
		land_area += absf(Geom2D.signed_area(piece))
	print("LAND pieces=%d area=%.4f want=%.4f short=%.4f" % [
		land.size(), land_area, LotTiler._region_area(outer, holes),
		LotTiler._region_area(outer, holes) - land_area,
	])
	var base: Array[PackedVector2Array] = LotTiler._base_land(outer, holes)
	var base_area := 0.0
	for piece in base:
		base_area += absf(Geom2D.signed_area(piece))
	print("BASE pieces=%d area=%.4f short=%.4f" % [
		base.size(), base_area, LotTiler._region_area(outer, holes) - base_area,
	])

	var coverage: Dictionary = LotTiler.check_coverage({
		"key": StringName(BLOCK), "polygon": outer, "holes": holes,
	}, lots)
	print("CHECK ok=%s err=%.6f overlaps=%d outside=%d untyped=%d" % [
		str(coverage.get("ok", false)), float(coverage.get("area_error_ratio", 0.0)),
		(coverage.get("overlaps", []) as Array).size(),
		(coverage.get("outside", []) as Array).size(),
		(coverage.get("untyped", []) as Array).size(),
	])
	for raw in (coverage.get("untyped", []) as Array):
		var piece: Dictionary = raw
		print("  UNTYPED area=%.4f reason=%s" % [
			float(piece.get("area_m2", 0.0)), str(piece.get("reason", "")),
		])

	var items: Array[PackedVector2Array] = []
	for raw in lots:
		var ring := FrontageLoop.polygon_of((raw as Dictionary).get("polygon", PackedVector2Array()))
		if ring.size() >= 3:
			items.append(ring)
	var union: Array[PackedVector2Array] = LotTiler._union_rings(items)
	var union_area := 0.0
	for ring in union:
		union_area += absf(Geom2D.signed_area(ring))
		print("  UNION ring area=%.4f n=%d simple=%s" % [
			absf(Geom2D.signed_area(ring)), ring.size(), str(Geom2D.is_simple(ring)),
		])
	print("UNION rings=%d area=%.4f item_sum=%.4f delta=%.4f" % [
		union.size(), union_area, typed, union_area - typed,
	])
	var pair_total := 0.0
	for i in items.size():
		for j in range(i + 1, items.size()):
			var hit := 0.0
			for piece in Geometry2D.intersect_polygons(items[i], items[j]):
				hit += absf(Geom2D.signed_area(piece))
			if hit > 0.001:
				pair_total += hit
				print("  PAIR %d/%d overlap=%.4f" % [i, j, hit])
	print("PAIRS overlap_total=%.4f" % pair_total)
	var residual: Array[PackedVector2Array] = LotTiler._residual_parts(outer, holes, items)
	var residual_area := 0.0
	for piece in residual:
		residual_area += absf(Geom2D.signed_area(piece))
		print("  RESIDUAL piece area=%.4f n=%d simple=%s bounds=%s" % [
			absf(Geom2D.signed_area(piece)), piece.size(), str(Geom2D.is_simple(piece)),
			str(_bounds(piece)),
		])
	print("RESIDUAL pieces=%d area=%.4f" % [residual.size(), residual_area])
	quit(0)


func _bounds(ring: PackedVector2Array) -> Rect2:
	var rect := Rect2(ring[0], Vector2.ZERO)
	for point in ring:
		rect = rect.expand(point)
	return rect
