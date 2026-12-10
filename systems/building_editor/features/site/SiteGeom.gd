class_name SiteGeom
extends RefCounted
## Plan-space helpers for the Site feature package (BC3.4).
##
## Plan coordinates are Vector2(x, z) in metres (contract §8). A transform is a
## plain Dictionary {rotation: float, translation: Vector2}, so a preview value is
## serialisable and no node or Resource is involved.

const EPSILON := 0.0001
const CIRCLE_SEGMENTS := 12


## A value transform: rotate about the plan origin, then translate.
static func xform(rotation: float, translation: Vector2) -> Dictionary:
	return {"rotation": rotation, "translation": translation}


## `outer` applied after `inner`: world = outer.rotation * inner.point + outer.translation.
static func compose(outer: Dictionary, inner: Dictionary) -> Dictionary:
	var outer_rotation := float(outer.get("rotation", 0.0))
	var outer_translation := as_vector2(outer.get("translation", Vector2.ZERO))
	var inner_rotation := float(inner.get("rotation", 0.0))
	var inner_translation := as_vector2(inner.get("translation", Vector2.ZERO))
	return {
		"rotation": outer_rotation + inner_rotation,
		"translation": outer_translation + inner_translation.rotated(outer_rotation),
	}


static func rotation_of(value: Dictionary) -> float:
	return float(value.get("rotation", 0.0))


static func translation_of(value: Dictionary) -> Vector2:
	return as_vector2(value.get("translation", Vector2.ZERO))


static func as_vector2(value: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if value is Vector2:
		var point: Vector2 = value
		if _finite_point(point):
			return point
	return fallback


static func finite_point(point: Vector2) -> bool:
	return _finite_point(point)


static func _finite_point(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y)


## Tolerant point-list reader. Accepts a PackedVector2Array, an Array of Vector2,
## or an Array of [x, y] pairs (the serialised form). Non-finite points are dropped.
static func as_points(value: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if value is PackedVector2Array:
		var packed: PackedVector2Array = value
		for point in packed:
			if _finite_point(point):
				out.append(point)
		return out
	if value is Array:
		var rows: Array = value
		for raw in rows:
			var point := Vector2.ZERO
			if raw is Vector2:
				point = raw
			elif raw is Array:
				var pair: Array = raw
				if pair.size() < 2:
					continue
				point = Vector2(float(pair[0]), float(pair[1]))
			else:
				continue
			if _finite_point(point):
				out.append(point)
	return out


static func transform_points(points: PackedVector2Array, value: Dictionary) -> PackedVector2Array:
	var rotation := rotation_of(value)
	var translation := translation_of(value)
	var cosine := cos(rotation)
	var sine := sin(rotation)
	var out := PackedVector2Array()
	out.resize(points.size())
	for index in points.size():
		var point := points[index]
		out[index] = Vector2(
			point.x * cosine - point.y * sine + translation.x,
			point.x * sine + point.y * cosine + translation.y
		)
	return out


## Transformed and normalised to CCW, so every generated surface keeps one winding.
static func transform_polygon(points: PackedVector2Array, value: Dictionary) -> PackedVector2Array:
	var transformed := transform_points(points, value)
	if transformed.size() < 3:
		return PackedVector2Array()
	return Geom2D.to_ccw(transformed)


## Axis-aligned rectangle in plan space, CCW. Rect2.abs() first.
static func rect_polygon(rect_value: Rect2) -> PackedVector2Array:
	var rect := rect_value.abs()
	if rect.size.x <= EPSILON or rect.size.y <= EPSILON:
		return PackedVector2Array()
	var origin := rect.position
	var size := rect.size
	return Geom2D.to_ccw(PackedVector2Array([
		origin,
		origin + Vector2(size.x, 0.0),
		origin + size,
		origin + Vector2(0.0, size.y),
	]))


static func rect_xf(rect_value: Rect2, value: Dictionary) -> PackedVector2Array:
	return transform_polygon(rect_polygon(rect_value), value)


static func circle(center: Vector2, radius: float, segments: int = CIRCLE_SEGMENTS) -> PackedVector2Array:
	var count := maxi(segments, 3)
	var out := PackedVector2Array()
	out.resize(count)
	for index in count:
		var angle := TAU * float(index) / float(count)
		out[index] = center + Vector2(cos(angle), sin(angle)) * radius
	return out


static func circle_xf(center: Vector2, radius: float, value: Dictionary, segments: int = CIRCLE_SEGMENTS) -> PackedVector2Array:
	return transform_polygon(circle(center, radius, segments), value)


static func bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var min_point := points[0]
	var max_point := points[0]
	for point in points:
		min_point.x = minf(min_point.x, point.x)
		min_point.y = minf(min_point.y, point.y)
		max_point.x = maxf(max_point.x, point.x)
		max_point.y = maxf(max_point.y, point.y)
	return Rect2(min_point, max_point - min_point)


static func area(points: PackedVector2Array) -> float:
	if points.size() < 3:
		return 0.0
	return absf(Geom2D.signed_area(points))


static func centroid(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var total := Vector2.ZERO
	for point in points:
		total += point
	return total / float(points.size())


## Union of many ground pads. Non-overlapping loops stay separate. Any merge that
## produces a hole loop keeps both entries, so the result is the full cover.
static func union(loops: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for raw in loops:
		if raw.size() < 3:
			continue
		var polygon := Geom2D.to_ccw(raw)
		if area(polygon) <= EPSILON:
			continue
		var merged := false
		for index in result.size():
			var pieces := Geometry2D.merge_polygons(result[index], polygon)
			if pieces.size() == 1:
				result[index] = pieces[0]
				merged = true
				break
		if not merged:
			result.append(polygon)
	var changed := true
	while changed:
		changed = false
		for left in result.size():
			for right in range(left + 1, result.size()):
				var pieces := Geometry2D.merge_polygons(result[left], result[right])
				if pieces.size() == 1:
					result[left] = pieces[0]
					result.remove_at(right)
					changed = true
					break
			if changed:
				break
	return result


static func total_area(loops: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for loop in loops:
		total += area(loop)
	return total


static func overlap_area(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if a.size() < 3 or b.size() < 3:
		return 0.0
	var pieces := Geometry2D.intersect_polygons(Geom2D.to_ccw(a), Geom2D.to_ccw(b))
	var total := 0.0
	for piece in pieces:
		total += area(piece)
	return total


static func distance_to_polygon(point: Vector2, polygon: PackedVector2Array) -> float:
	if polygon.size() < 3:
		return INF
	var poly := Geom2D.to_ccw(polygon)
	if Geom2D.point_in_polygon(point, poly):
		return 0.0
	var best := INF
	for index in poly.size():
		var a := poly[index]
		var b := poly[(index + 1) % poly.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		best = minf(best, point.distance_to(closest))
	return best


static func distance_between_polygons(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if a.size() < 3 or b.size() < 3:
		return INF
	if overlap_area(a, b) > EPSILON:
		return 0.0
	var best := INF
	for point in a:
		best = minf(best, distance_to_polygon(point, b))
		if best <= EPSILON:
			return 0.0
	for point in b:
		best = minf(best, distance_to_polygon(point, a))
		if best <= EPSILON:
			return 0.0
	return best


static func nearest_on_segment(point: Vector2, a: Vector2, b: Vector2) -> Dictionary:
	var span := b - a
	var length_squared := span.length_squared()
	var t := 0.0
	if length_squared > EPSILON:
		t = clampf((point - a).dot(span) / length_squared, 0.0, 1.0)
	var closest := a + span * t
	return {
		"point": closest,
		"t": t,
		"distance": point.distance_to(closest),
	}
