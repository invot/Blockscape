class_name LotStampLayout
extends RefCounted
## Work in frontage/depth coordinates. A single pair of limits is fitted
## before subdivision, so even fractional and diagonal seams match exactly.

const MAX_ROW := 64
const REACH := 6.0
const PARALLEL := 0.99998

var _origin := Vector2.ZERO
var _along := Vector2.RIGHT
var _back := Vector2.DOWN
var _street := false
var _size := Vector2.ZERO
var _low := Vector2.ZERO
var _high := Vector2.ZERO
var _min_wall := Vector2(-INF, -INF)
var _max_wall := Vector2(INF, INF)
var _line_up := Vector2(INF, INF)
var _axis := 0
var _direction := 1


func layout(anchor: Vector2, travel: Vector2, size: Vector2, exact: bool,
		registry: ParcelManager, roads: Object) -> Array[PackedVector2Array]:
	_origin = anchor
	_size = size
	var edges: Array = []
	if not exact:
		var radius := size.length() + REACH
		if roads != null and roads.has_method("query_edges_in_rect"):
			edges = roads.call("query_edges_in_rect", Rect2(anchor, Vector2.ZERO).grow(radius))
		_face_street(edges)
		if not _street and registry != null:
			_face_neighbour(registry.parcels_in_rect(Rect2(anchor, Vector2.ZERO).grow(radius)))
	var movement := Vector2(travel.dot(_along), travel.dot(_back))
	if not _street and absf(movement.y) > absf(movement.x):
		_axis = 1
	_direction = -1 if movement[_axis] < 0.0 else 1
	var count := clampi(1 + roundi(absf(movement[_axis]) / size[_axis]), 1, MAX_ROW)
	_low = -size * 0.5
	_high = size * 0.5
	if _direction < 0:
		_low[_axis] -= (count - 1) * size[_axis]
	else:
		_high[_axis] += (count - 1) * size[_axis]
	if not exact:
		var search := ZoneGeom.bounds(_outline(_low, _high)).grow(REACH + 0.1)
		if registry != null:
			for parcel in registry.parcels_in_rect(search):
				var polygon := parcel.get_polygon()
				for i in polygon.size():
					_consider(polygon[i], polygon[(i + 1) % polygon.size()], true)
		if count > 1 and roads != null and roads.has_method("query_edges_in_rect"):
			edges = roads.call("query_edges_in_rect", search)
		for edge: Dictionary in edges:
			if edge.has("a") and edge.has("b"):
				_consider(edge.a, edge.b, false)
		if _street:
			_min_wall.y = -size.y * 0.5
		for axis in 2:
			_fit(axis)
		count = clampi(roundi((_high[_axis] - _low[_axis]) / size[_axis]), 1, count)
	var lots: Array[PackedVector2Array] = []
	var step := (_high[_axis] - _low[_axis]) / count
	for n in count:
		var i := n if _direction > 0 else count - n - 1
		var a := _low
		var b := _high
		a[_axis] = _low[_axis] + step * i
		b[_axis] = _low[_axis] + step * (i + 1)
		lots.append(_outline(a, b))
	return lots


func _face_street(edges: Array) -> void:
	var nearest := _size.y * 0.5 + REACH
	for edge: Dictionary in edges:
		if not edge.has("side") or not edge.has("a") or not edge.has("b"):
			continue
		var a: Vector2 = edge.a
		var b: Vector2 = edge.b
		var tangent := a.direction_to(b) * float(edge.side)
		var normal := Vector2(-tangent.y, tangent.x)
		var distance := (_origin - a).dot(normal)
		if distance < 0.0 or distance > nearest:
			continue
		var foot := _origin - normal * distance
		if foot.distance_to(Geometry2D.get_closest_point_to_segment(foot, a, b)) > 0.05:
			continue
		nearest = distance
		_along = tangent
		_back = normal
		_street = true
	if _street:
		_origin += _back * (_size.y * 0.5 - nearest)


func _face_neighbour(neighbours: Array[ZoneParcel]) -> void:
	var best := REACH
	for parcel in neighbours:
		var polygon := parcel.get_polygon()
		for i in polygon.size():
			var a := polygon[i]
			var b := polygon[(i + 1) % polygon.size()]
			var tangent := a.direction_to(b)
			var offset := _origin - Geometry2D.get_closest_point_to_segment(_origin, a, b)
			if absf(offset.dot(tangent)) > 0.05:
				continue
			# The closer of the two expected spans identifies a side vs a back.
			var side := absf(a.distance_to(b) - _size.y) < absf(a.distance_to(b) - _size.x)
			var error := absf(offset.length() - (_size.x if side else _size.y) * 0.5)
			if error < best:
				best = error
				_along = Vector2(tangent.y, -tangent.x) if side else tangent
				_back = Vector2(-_along.y, _along.x)


func _consider(a: Vector2, b: Vector2, neighbour: bool) -> void:
	var direction := a.direction_to(b)
	var axis := 0 if absf(direction.dot(_back)) > PARALLEL else 1
	if axis == 1 and absf(direction.dot(_along)) < PARALLEL:
		return
	var cross_axis := 1 - axis
	var normal := _along if axis == 0 else _back
	var tangent := _back if axis == 0 else _along
	var start := (a - _origin).dot(tangent)
	var end := (b - _origin).dot(tangent)
	var lower := minf(start, end)
	var upper := maxf(start, end)
	if minf(upper, _high[cross_axis]) - maxf(lower, _low[cross_axis]) < 0.05:
		return
	var level := (a - _origin).dot(normal)
	var tolerance := minf(REACH, _size[axis] * 0.32)
	if level <= _low[axis] - tolerance or level >= _high[axis] + tolerance:
		return
	# A row may run into a different property. Never jump across it.
	if level < 0 and level <= -_size[axis] * 0.18:
		_min_wall[axis] = maxf(level, _min_wall[axis])
	elif level > 0 and level >= _size[axis] * 0.18:
		_max_wall[axis] = minf(level, _max_wall[axis])
	else:
		return
	if neighbour:
		for delta: float in [lower - _low[cross_axis], upper - _high[cross_axis]]:
			if absf(delta) < minf(absf(_line_up[cross_axis]), REACH):
				_line_up[cross_axis] = delta


func _fit(axis: int) -> void:
	var lo := _min_wall[axis]
	var hi := _max_wall[axis]
	var length := _high[axis] - _low[axis]
	if is_finite(lo) and is_finite(hi):
		if hi - lo >= _size[axis] * 0.70:
			_low[axis] = lo
			_high[axis] = hi
		return
	if not is_finite(lo) and not is_finite(hi):
		if is_finite(_line_up[axis]):
			_low[axis] += _line_up[axis]
			_high[axis] += _line_up[axis]
		return
	# Keep the anchor fixed if a long stroke reaches a wall at its far end.
	if axis == _axis and length > _size[axis] * 1.5:
		if _direction > 0 and is_finite(hi):
			_high[axis] = maxf(hi, _low[axis] + _size[axis] * 0.70)
			return
		if _direction < 0 and is_finite(lo):
			_low[axis] = minf(lo, _high[axis] - _size[axis] * 0.70)
			return
	if is_finite(lo):
		_low[axis] = lo
		_high[axis] = lo + length
	else:
		_high[axis] = hi
		_low[axis] = hi - length


func _outline(low: Vector2, high: Vector2) -> PackedVector2Array:
	return PackedVector2Array([
		_origin + _along * low.x + _back * low.y,
		_origin + _along * high.x + _back * low.y,
		_origin + _along * high.x + _back * high.y,
		_origin + _along * low.x + _back * high.y,
	])
