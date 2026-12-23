class_name FenceShape
extends RefCounted
## The plan geometry of a fence line: lengths, posts, sections and strokes. Pure functions.
##
## Posts follow from the drawn line alone, never from its openings. An opening only covers a
## stretch, so the same sections stand there again once it is gone.

const BAY_M := 1.8
const MIN_LENGTH_M := 1.0
## A bend sharper than this gets its own post.
const CORNER_DEG := 24.0
## No section shorter than this is left beside an opening.
const SLIVER_M := 0.3
const STROKE_TOLERANCE_M := 0.3
const SMOOTH_STEP_M := 0.4


static func lengths(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var total := 0.0
	for i in points.size():
		if i > 0:
			total += points[i].distance_to(points[i - 1])
		out.append(total)
	return out


static func length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
	return total


static func is_closed(points: PackedVector2Array) -> bool:
	return points.size() > 3 and points[0].distance_to(points[-1]) < 0.01


static func at(points: PackedVector2Array, distance: float) -> Vector2:
	var left := maxf(distance, 0.0)
	for i in range(1, points.size()):
		var run := points[i].distance_to(points[i - 1])
		if left <= run and run > 0.0:
			return points[i - 1].lerp(points[i], left / run)
		left -= run
	return points[-1] if not points.is_empty() else Vector2.ZERO


static func tangent(points: PackedVector2Array, distance: float) -> Vector2:
	var total := length(points)
	var a := at(points, clampf(distance - 0.1, 0.0, total))
	var b := at(points, clampf(distance + 0.1, 0.0, total))
	return a.direction_to(b) if a.distance_to(b) > 0.0001 else Vector2.RIGHT


## `{"at_m", "at", "distance"}` of the nearest point of the line.
static func nearest(points: PackedVector2Array, point: Vector2) -> Dictionary:
	var best := {"at_m": 0.0, "at": Vector2.INF, "distance": INF}
	var along := 0.0
	for i in range(1, points.size()):
		var spot := Geometry2D.get_closest_point_to_segment(point, points[i - 1], points[i])
		var away := spot.distance_to(point)
		if away < float(best["distance"]):
			best = {"at_m": along + points[i - 1].distance_to(spot), "at": spot, "distance": away}
		along += points[i - 1].distance_to(points[i])
	return best


static func bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var out := Rect2(points[0], Vector2.ZERO)
	for point in points:
		out = out.expand(point)
	return out


## Metres of every post: ends, corners, and evenly between them.
static func posts(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if points.size() < 2:
		return out
	var along := lengths(points)
	var stops := PackedFloat32Array([0.0])
	for i in range(1, points.size() - 1):
		var turn := absf((points[i] - points[i - 1]).angle_to(points[i + 1] - points[i]))
		if rad_to_deg(turn) > CORNER_DEG and along[i] - stops[-1] > 0.2 and along[-1] - along[i] > 0.2:
			stops.append(along[i])
	stops.append(along[-1])
	for i in range(1, stops.size()):
		var bays := maxi(1, ceili((stops[i] - stops[i - 1]) / BAY_M - 0.05))
		for n in bays:
			out.append(lerpf(stops[i - 1], stops[i], float(n) / bays))
	out.append(along[-1])
	return out


## The drawn sections: `{"from_m", "to_m"}`, the bays between the posts less the openings
## (Array of Vector2(from, to), sorted).
static func sections(points: PackedVector2Array, openings: Array[Vector2]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var stops := posts(points)
	for i in range(1, stops.size()):
		var parts: Array[Vector2] = [Vector2(stops[i - 1], stops[i])]
		for hole in openings:
			var rest: Array[Vector2] = []
			for part in parts:
				if hole.y <= part.x or hole.x >= part.y:
					rest.append(part)
					continue
				if hole.x - part.x > 0.02:
					rest.append(Vector2(part.x, hole.x))
				if part.y - hole.y > 0.02:
					rest.append(Vector2(hole.y, part.y))
			parts = rest
		for part in parts:
			out.append({"from_m": part.x, "to_m": part.y})
	return out


## The section between two posts at `distance`, as Vector2(from, to).
static func bay_at(points: PackedVector2Array, distance: float) -> Vector2:
	var stops := posts(points)
	for i in range(1, stops.size()):
		if distance <= stops[i] or i == stops.size() - 1:
			return Vector2(stops[i - 1], stops[i])
	return Vector2.ZERO


## An interval kept on the line. It takes a sliver at an end along.
static func clip(points: PackedVector2Array, from: float, to: float) -> Vector2:
	var total := length(points)
	var a := clampf(from, 0.0, total)
	var b := clampf(to, 0.0, total)
	return Vector2(0.0 if a < SLIVER_M else a, total if total - b < SLIVER_M else b)


## A hand-drawn stroke as a clean line: jitter out, corners kept, bends rounded.
static func smooth(stroke: PackedVector2Array) -> PackedVector2Array:
	var knots := _simplify(stroke, STROKE_TOLERANCE_M)
	if knots.size() < 3:
		return knots
	var out := PackedVector2Array([knots[0]])
	for i in range(1, knots.size()):
		var a := knots[i - 1]
		var b := knots[i]
		var run := a.distance_to(b)
		var into := _slope(knots, i - 1, b - a) * run
		var away := _slope(knots, i, b - a) * run
		var steps := maxi(1, ceili(run / SMOOTH_STEP_M))
		for n in range(1, steps + 1):
			var t := float(n) / steps
			out.append(a.bezier_interpolate(a + into / 3.0, b - away / 3.0, b, t))
	return _simplify(out, 0.02)


## The direction of the line at a knot. A sharp knot is a corner: straight on both sides.
static func _slope(knots: PackedVector2Array, i: int, side: Vector2) -> Vector2:
	if i == 0 or i == knots.size() - 1:
		return side.normalized()
	var before := (knots[i] - knots[i - 1]).normalized()
	var after := (knots[i + 1] - knots[i]).normalized()
	if absf(rad_to_deg(before.angle_to(after))) > 60.0:
		return side.normalized()
	return (before + after).normalized()


static func _simplify(line: PackedVector2Array, tolerance: float) -> PackedVector2Array:
	if line.size() < 3:
		return line.duplicate()
	var far := 0.0
	var index := 0
	for i in range(1, line.size() - 1):
		var away := line[i].distance_to(Geometry2D.get_closest_point_to_segment(line[i], line[0], line[-1]))
		if away > far:
			far = away
			index = i
	if far <= tolerance:
		return PackedVector2Array([line[0], line[-1]])
	var out := _simplify(line.slice(0, index + 1), tolerance)
	out.remove_at(out.size() - 1)
	out.append_array(_simplify(line.slice(index), tolerance))
	return out
