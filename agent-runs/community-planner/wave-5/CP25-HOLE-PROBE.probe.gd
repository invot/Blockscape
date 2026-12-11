extends SceneTree
## Exact measurement of the cp25 zone-hole failure (read-only, no gate, no test edit).
##
## `tests/test_cp25_zones.gd::test_buffer_over_a_reserved_hole_is_subtracted_once` fails with
## `block_33e43996/commons_22` (907.8825 m2) reported `in_hole`: one emitted commons covering
## the whole carved zone hole. This probe rebuilds that fixture exactly and prints the hole
## windings, the land the items were clipped against, the residual the completion pass sees,
## and the items the tiler finally emits, so the emission path that produced the ring is named
## instead of guessed.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/CP25-HOLE-PROBE.probe.gd

const HW := 6.0


func _initialize() -> void:
	var reserved := _rect(14.0, 15.0, 5.0, 10.0)
	var park := _zone(&"z_park", CustomZonePlan.Category.PARK, _rect(20.0, 18.0, 30.0, 20.0))
	var blocks := BlockExtractor.extract(_rect(0.0, 0.0, 120.0, 70.0), _street_graph(), [], _lot_params())
	var block: Dictionary = blocks[0]
	for piece in Geometry2D.clip_polygons(_rect(0.0, 0.0, 120.0, 70.0), reserved):
		if Geom2D.signed_area(piece) < 0.0:
			block["holes"] = [FrontageLoop.clean_ring(piece)]
			break
	var carved := ZoneCarver.carve([block], [park])
	var out_block: Dictionary = carved[0]
	print("BLOCK key=%s remnant=%s" % [
		str(out_block.get("key", "")), str(out_block.get("remnant", false)),
	])
	var outer := LotTiler.block_polygon(out_block)
	var holes := LotTiler.block_holes(out_block)
	print("OUTER n=%d area=%.4f simple=%s" % [
		outer.size(), Geom2D.signed_area(outer), str(Geom2D.is_simple(outer)),
	])
	var hole_sum := 0.0
	for i in holes.size():
		var signed := Geom2D.signed_area(holes[i])
		hole_sum += signed
		print("  HOLE %d n=%d signed=%.4f simple=%s bounds=%s" % [
			i, holes[i].size(), signed, str(Geom2D.is_simple(holes[i])), str(_bounds(holes[i])),
		])
	print("REGION area=%.4f (outer %.4f + holes %.4f)" % [
		LotTiler._region_area(outer, holes), Geom2D.signed_area(outer), hole_sum,
	])

	# What the residual machinery is handed: the outer, the holes AS STORED, no items yet.
	var naked: Array[PackedVector2Array] = LotTiler._cover_parts(
		LotTiler._subtract_pieces([outer], holes, false), holes
	)
	var naked_area := 0.0
	for piece in naked:
		naked_area += absf(Geom2D.signed_area(piece))
		print("  NAKED piece area=%.4f n=%d simple=%s" % [
			absf(Geom2D.signed_area(piece)), piece.size(), str(Geom2D.is_simple(piece)),
		])
	print("NAKED pieces=%d area=%.4f" % [naked.size(), naked_area])
	var base: Array[PackedVector2Array] = LotTiler._base_land(outer, holes)
	var base_area := 0.0
	for piece in base:
		base_area += absf(Geom2D.signed_area(piece))
	print("BASE pieces=%d area=%.4f short=%.4f" % [
		base.size(), base_area, LotTiler._region_area(outer, holes) - base_area,
	])
	var land: Array[PackedVector2Array] = LotTiler._land_pieces(outer, holes)
	var land_area := 0.0
	for piece in land:
		land_area += absf(Geom2D.signed_area(piece))
	print("LAND pieces=%d area=%.4f short=%.4f" % [
		land.size(), land_area, LotTiler._region_area(outer, holes) - land_area,
	])

	var lots := LotTiler.tile(out_block, _lot_params(), [])
	var typed := 0.0
	for raw in lots:
		var lot: Dictionary = raw
		var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		var area := absf(Geom2D.signed_area(ring))
		typed += area
		if StringName(lot.get("kind", &"")) == &"commons" or area > 400.0:
			var in_hole := LotTiler._intersection_area(ring, holes)
			print("  ITEM %-36s kind=%-8s area=%9.4f in_holes=%9.4f n=%d simple=%s" % [
				str(lot.get("key", "")), str(lot.get("kind", "")), area, in_hole,
				ring.size(), str(Geom2D.is_simple(ring)),
			])
	print("ITEMS items=%d typed=%.4f region=%.4f diff=%.4f" % [
		lots.size(), typed, LotTiler._region_area(outer, holes),
		typed - LotTiler._region_area(outer, holes),
	])

	# The guard `_cover_parts()` uses to drop a residual that IS a reserved hole, measured
	# both as stored (CW by contract) and normalized (CCW).
	for i in holes.size():
		var stored := LotTiler._intersection_area(holes[i], [holes[i]])
		var ccw := LotTiler._intersection_area(
			Geom2D.to_ccw(holes[i]), [Geom2D.to_ccw(holes[i])]
		)
		print("GUARD hole %d area=%.4f intersect_stored=%.4f intersect_ccw=%.4f" % [
			i, absf(Geom2D.signed_area(holes[i])), stored, ccw,
		])
	# Mixed winding: the residual's positives are CCW (a `clip_polygons()` result), the holes
	# are CW by contract.
	for i in holes.size():
		print("MIXED hole %d ccw_vs_stored=%.4f ccw_vs_ccw=%.4f" % [
			i,
			LotTiler._intersection_area(Geom2D.to_ccw(holes[i]), [holes[i]]),
			LotTiler._intersection_area(Geom2D.to_ccw(holes[i]), [Geom2D.to_ccw(holes[i])]),
		])
	var before: Array[PackedVector2Array] = []
	for raw in lots:
		var lot: Dictionary = raw
		var key := str(lot.get("key", ""))
		if key.ends_with("commons_22") or key.ends_with("commons_23"):
			continue
		var ring := FrontageLoop.polygon_of(lot.get("polygon", PackedVector2Array()))
		if ring.size() >= 3:
			before.append(ring)
	var residual: Array[PackedVector2Array] = LotTiler._residual_parts(outer, holes, before)
	var residual_area := 0.0
	for piece in residual:
		residual_area += absf(Geom2D.signed_area(piece))
		print("  RESIDUAL piece area=%.4f n=%d simple=%s in_holes=%.4f" % [
			absf(Geom2D.signed_area(piece)), piece.size(), str(Geom2D.is_simple(piece)),
			LotTiler._intersection_area(piece, holes),
		])
	print("RESIDUAL pieces=%d area=%.4f" % [residual.size(), residual_area])
	var coverage := LotTiler.check_coverage(out_block, lots)
	print("CHECK ok=%s err=%.6f outside=%d untyped=%d" % [
		str(coverage.get("ok", false)), float(coverage.get("area_error_ratio", 0.0)),
		(coverage.get("outside", []) as Array).size(),
		(coverage.get("untyped", []) as Array).size(),
	])
	quit(0)


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z), Vector2(x + width, z),
		Vector2(x + width, z + height), Vector2(x, z + height),
	])


func _edge(key: StringName, a: Vector2, b: Vector2) -> Dictionary:
	return {
		"key": key, "a": &"", "b": &"", "class": &"local", "profile_id": &"street",
		"is_curve": false, "bulge": 0.0, "points": PackedVector2Array([a, b]),
		"half_width": HW, "source": &"generated", "existing_segment_id": &"",
	}


func _street_graph() -> Dictionary:
	return {"version": 1, "nodes": [], "issues": [], "edges": [
		_edge(&"s_bottom", Vector2(-30.0, -HW), Vector2(120.0 + 30.0, -HW)),
		_edge(&"s_right", Vector2(120.0 + HW, 70.0 + 30.0), Vector2(120.0 + HW, -30.0)),
		_edge(&"s_top", Vector2(120.0 + 30.0, 70.0 + HW), Vector2(-30.0, 70.0 + HW)),
		_edge(&"s_left", Vector2(-HW, -30.0), Vector2(-HW, 70.0 + 30.0)),
	]}


func _zone(key: StringName, category: int, polygon: PackedVector2Array) -> Dictionary:
	return {"key": key, "category": category, "polygon": polygon, "params": {}}


func _lot_params() -> Dictionary:
	return {"lot_width_m": 15.0, "lot_depth_m": 35.0, "garage": &"front"}


func _bounds(ring: PackedVector2Array) -> Rect2:
	var rect := Rect2(ring[0], Vector2.ZERO)
	for point in ring:
		rect = rect.expand(point)
	return rect
