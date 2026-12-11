extends SceneTree
## W5-RING-DIAG (read-only): why a 35 m2 lot ring is rejected as "not simple", tested against
## the exact vertices the finalize trace printed for fuzz case 3 courts.

var RING := PackedVector2Array([
	Vector2(20.583946, -17.594826), Vector2(21.58979, -16.608177),
	Vector2(22.288017, -15.923279), Vector2(22.986275, -15.238342),
	Vector2(23.684555, -14.553375), Vector2(25.08107, -13.183502),
	Vector2(25.779297, -12.498604), Vector2(27.175842, -11.1287),
	Vector2(27.874092, -10.443764), Vector2(28.24559, -10.079346),
	Vector2(28.02578, -9.966148), Vector2(27.750381, -10.565109),
	Vector2(27.175842, -11.1287), Vector2(27.139557, -11.164284),
	Vector2(27.164124, -11.025986), Vector2(27.293518, -9.589066),
	Vector2(23.123901, -7.441887), Vector2(21.975853, -10.213524),
	Vector2(21.051704, -12.444618), Vector2(19.751213, -15.584274),
])


func _initialize() -> void:
	print("ring n=%d signed=%.4f simple=%s" % [
		RING.size(), Geom2D.signed_area(RING), str(Geom2D.is_simple(RING))])
	var loops: Array[PackedVector2Array] = LotTiler._split_self_touching(RING)
	for i in loops.size():
		print("loop[%d] n=%d signed=%.4f simple=%s" % [
			i, loops[i].size(), Geom2D.signed_area(loops[i]),
			str(Geom2D.is_simple(loops[i]))])
	var parts: Array[PackedVector2Array] = LotTiler._simple_parts(RING)
	for i in parts.size():
		print("simple_parts[%d] n=%d signed=%.4f simple=%s" % [
			i, parts[i].size(), Geom2D.signed_area(parts[i]),
			str(Geom2D.is_simple(parts[i]))])
	var clipped: Array[PackedVector2Array] = LotTiler._clipper_parts(RING)
	for i in clipped.size():
		print("clipper_parts[%d] n=%d signed=%.4f simple=%s" % [
			i, clipped[i].size(), Geom2D.signed_area(clipped[i]),
			str(Geom2D.is_simple(clipped[i]))])
	print("crosses ring=%s" % str(_crosses(RING)))
	for i in loops.size():
		print("crosses loop[%d]=%s" % [i, str(_crosses(loops[i]))])
	var convex_src := loop_or_first(loops, RING)
	var raw := Geometry2D.decompose_polygon_in_convex(convex_src)
	print("raw decompose of largest loop (%d verts) -> %d parts" % [convex_src.size(), raw.size()])
	for i in raw.size():
		print("  raw[%d] n=%d signed=%.4f simple=%s" % [
			i, raw[i].size(), Geom2D.signed_area(raw[i]), str(Geom2D.is_simple(raw[i]))])
	quit()


## A proper crossing: non-adjacent segments that meet away from a shared endpoint.
func _crosses(ring: PackedVector2Array) -> bool:
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			var c := ring[j]
			var d := ring[(j + 1) % n]
			if _at(a, c) or _at(a, d) or _at(b, c) or _at(b, d):
				continue
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return true
	return false


func _at(left: Vector2, right: Vector2) -> bool:
	return left.distance_squared_to(right) <= 0.000001


func loop_or_first(loops: Array[PackedVector2Array], fallback: PackedVector2Array) -> PackedVector2Array:
	var best := fallback
	var best_area := 0.0
	for loop in loops:
		if absf(Geom2D.signed_area(loop)) > best_area:
			best_area = absf(Geom2D.signed_area(loop))
			best = loop
	return best
