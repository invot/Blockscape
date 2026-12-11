extends SceneTree
## Exact measurement of the cp55 case-162 base overlap (read-only, no gate, no test edit).
##
## Replays the exact fixture with the same builder the oracle uses
## (`tests/test_cp55_invariants.gd::_case_plan`) and prints the failing block's items, the
## land they were clipped against, and every overlapping pair, so the residual emission that
## produced `commons_98` on top of `commons_96` is named.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/CP162-OVERLAP-PROBE.probe.gd
##   ... -- case=162 pattern=mixed alleys=0

const BLOCK := "block_0ef01fb2"


func _initialize() -> void:
	await process_frame
	var test_script := load("res://tests/test_cp55_invariants.gd") as GDScript
	var evaluator := load("res://systems/community/pipeline/PlanEvaluator.gd") as GDScript
	var suite: Variant = test_script.new()
	var index := 162
	var pattern := &"mixed"
	var alleys := false
	for raw in OS.get_cmdline_user_args():
		var arg := str(raw)
		if arg.begins_with("case="):
			index = int(arg.get_slice("=", 1))
		elif arg.begins_with("pattern="):
			pattern = StringName(arg.get_slice("=", 1))
		elif arg.begins_with("alleys="):
			alleys = arg.get_slice("=", 1) == "1"
	var plan: CommunityPlan = suite.call("_case_plan", index, pattern, alleys)
	var result: Dictionary = evaluator.call("evaluate", suite.call("_snapshot", plan))
	var block_row := {}
	var lots: Array = []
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
	print("BLOCK %s outer_n=%d simple=%s area=%.4f holes=%d region=%.4f remnant=%s" % [
		BLOCK, outer.size(), str(Geom2D.is_simple(outer)),
		absf(Geom2D.signed_area(outer)), holes.size(),
		LotTiler._region_area(outer, holes), str(block_row.get("remnant", false)),
	])
	var typed := 0.0
	var items: Array[PackedVector2Array] = []
	for raw in lots:
		var lot: Dictionary = raw
		var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		var area := absf(Geom2D.signed_area(ring))
		typed += area
		items.append(ring)
		print("  ITEM %-38s kind=%-8s area=%9.4f n=%3d simple=%s pinned=%s" % [
			str(lot.get("key", "")), str(lot.get("kind", "")), area, ring.size(),
			str(Geom2D.is_simple(ring)), str(lot.get("pinned", false)),
		])
	print("TYPED items=%d sum=%.4f block=%.4f diff=%.4f" % [
		lots.size(), typed, LotTiler._region_area(outer, holes),
		LotTiler._region_area(outer, holes) - typed,
	])
	for i in items.size():
		for j in range(i + 1, items.size()):
			var hit := 0.0
			var part_count := 0
			for piece in Geometry2D.intersect_polygons(items[i], items[j]):
				hit += absf(Geom2D.signed_area(piece))
				part_count += 1
			if hit > 0.0001:
				print("  PAIR %d/%d (%s x %s) overlap=%.4f parts=%d simple=%s/%s" % [
					i, j, str(lots[i].get("key", "")), str(lots[j].get("key", "")),
					hit, part_count, str(Geom2D.is_simple(items[i])),
					str(Geom2D.is_simple(items[j])),
				])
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
	var residual: Array[PackedVector2Array] = LotTiler._residual_parts(outer, holes, items)
	var residual_area := 0.0
	for piece in residual:
		residual_area += absf(Geom2D.signed_area(piece))
		print("  RESIDUAL piece area=%.4f n=%d simple=%s" % [
			absf(Geom2D.signed_area(piece)), piece.size(), str(Geom2D.is_simple(piece)),
		])
	print("RESIDUAL pieces=%d area=%.4f" % [residual.size(), residual_area])
	quit(0)
