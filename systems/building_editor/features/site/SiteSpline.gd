class_name SiteSpline
extends RefCounted
## Editable driveway and drive-through splines (BC3.4).
##
## A spline is a PackedVector2Array of plan-space knots. Geometry is sampled from
## a Curve2D baked by arc length (skills/03 §2), so a preview ribbon has even
## spacing; turn and clearance checks read the control polygon, which is the shape
## the player edits. Every edit returns a new array and never touches its input.

const BAKE_INTERVAL := 0.25
const SAMPLE_SPACING := 0.5
const MIN_SEGMENT_M := 1.0
const MIN_PATH_LENGTH_M := 4.0
const MAX_TURN_DEG := 179.5
const MITER_LIMIT := 4.0


static func curve(points: PackedVector2Array) -> Curve2D:
	var result := Curve2D.new()
	result.bake_interval = BAKE_INTERVAL
	for point in points:
		result.add_point(point)
	return result


static func length(points: PackedVector2Array) -> float:
	if points.size() < 2:
		return 0.0
	return curve(points).get_baked_length()


static func control_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for index in range(1, points.size()):
		total += points[index - 1].distance_to(points[index])
	return total


## Evenly spaced samples along the baked arc. The first and last samples are the
## first and last knots, so a caller can connect an apron to them.
static func sample(points: PackedVector2Array, spacing: float = SAMPLE_SPACING) -> PackedVector2Array:
	if points.size() < 2:
		return PackedVector2Array()
	var baked := curve(points)
	var total := baked.get_baked_length()
	if total <= 0.0001:
		return PackedVector2Array([points[0]])
	var step := maxf(spacing, 0.05)
	var count := maxi(2, int(ceil(total / step)) + 1)
	var out := PackedVector2Array()
	out.resize(count)
	for index in count:
		var distance := total * float(index) / float(count - 1)
		out[index] = baked.sample_baked(distance)
	out[0] = points[0]
	out[count - 1] = points[points.size() - 1]
	return out


static func tangents(samples: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	if samples.size() < 2:
		return out
	out.resize(samples.size())
	for index in samples.size():
		var direction := Vector2.RIGHT
		if index == 0:
			direction = samples[1] - samples[0]
		elif index == samples.size() - 1:
			direction = samples[index] - samples[index - 1]
		else:
			direction = samples[index + 1] - samples[index - 1]
		if direction.length_squared() <= 0.0000000001:
			direction = Vector2.RIGHT
		out[index] = direction.normalized()
	return out


## Direction of travel leaving one end, pointing into the path. Used for the curb
## apron: at the start the tangent points away from the curb.
static func end_tangent(points: PackedVector2Array, at_start: bool) -> Vector2:
	if points.size() < 2:
		return Vector2.ZERO
	var direction := Vector2.ZERO
	if at_start:
		direction = points[1] - points[0]
	else:
		direction = points[points.size() - 2] - points[points.size() - 1]
	if direction.length_squared() <= 0.0000000001:
		return Vector2.ZERO
	return direction.normalized()


## Fillet-fit radius at every interior knot. A vehicle needs a circular arc
## tangent to both legs; a fillet of deflection d and radius R uses a tangent
## length R * tan(d/2), so the largest arc the shorter leg can hold has
## R = min(leg_in, leg_out) / tan(d/2). A straight knot reports an infinite radius.
static func turns(points: PackedVector2Array, required_m: float = 0.0) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in range(1, points.size() - 1):
		var incoming := points[index - 1] - points[index]
		var outgoing := points[index + 1] - points[index]
		var leg_in := incoming.length()
		var leg_out := outgoing.length()
		if leg_in <= 0.0001 or leg_out <= 0.0001:
			continue
		var interior := rad_to_deg(acos(clampf(incoming.normalized().dot(outgoing.normalized()), -1.0, 1.0)))
		var deflection := clampf(180.0 - interior, 0.0, MAX_TURN_DEG)
		var radius := INF
		if deflection > 0.5:
			radius = minf(leg_in, leg_out) / tan(deg_to_rad(deflection * 0.5))
		rows.append({
			"index": index,
			"point": points[index],
			"interior_deg": interior,
			"deflection_deg": deflection,
			"leg_in_m": leg_in,
			"leg_out_m": leg_out,
			"radius_m": radius,
			"required_m": required_m,
			"ok": required_m <= 0.0 or radius >= required_m,
		})
	return rows


static func min_turn_radius(points: PackedVector2Array) -> float:
	var best := INF
	for row in turns(points):
		best = minf(best, float(row["radius_m"]))
	return best


## True when two non-adjacent control segments cross or touch. A shared endpoint
## between adjacent segments is normal and skipped.
static func self_intersects(points: PackedVector2Array) -> bool:
	var count := points.size()
	if count < 4:
		return false
	for left in range(count - 1):
		for right in range(left + 2, count - 1):
			var hit: Variant = Geometry2D.segment_intersects_segment(
				points[left],
				points[left + 1],
				points[right],
				points[right + 1]
			)
			if hit != null:
				return true
	return false


## The paved ribbon around the control polygon, with mitred joins. The pavement
## follows the knots the player edits; the sampled curve is the display centreline.
## A mitre keeps a square corner square instead of folding the inner offset, which
## is what a sampled spline does at a tight corner. `ok` is false only when the
## offset polygon is not simple; the polygon is still returned so a preview can
## show the problem.
static func ribbon(points: PackedVector2Array, width: float, spacing: float = SAMPLE_SPACING) -> Dictionary:
	var path_length := control_length(points)
	var result := {
		"ok": false,
		"polygon": PackedVector2Array(),
		"left": PackedVector2Array(),
		"right": PackedVector2Array(),
		"centerline": PackedVector2Array(),
		"length_m": path_length,
		"width_m": maxf(width, 0.0),
		"reason": "",
	}
	if points.size() < 2 or path_length <= 0.0001 or width <= 0.0:
		result["reason"] = "The path needs two knots and a positive width."
		return result
	var samples := sample(points, spacing)
	if samples.size() < 2:
		result["reason"] = "The path could not be sampled."
		return result
	var half := width * 0.5
	var left := _offset_side(points, half, 1.0)
	var right := _offset_side(points, half, -1.0)
	var loop := PackedVector2Array()
	loop.append_array(left)
	for index in range(right.size() - 1, -1, -1):
		loop.append(right[index])
	var polygon := Geom2D.to_ccw(loop)
	var simple := Geom2D.is_simple(polygon)
	result["ok"] = simple
	result["polygon"] = polygon
	result["left"] = left
	result["right"] = right
	result["centerline"] = samples
	result["reason"] = "" if simple else "The path folds on itself at this width."
	return result


## One side of the ribbon. Interior knots use the intersection of the two offset
## lines (a mitre), clamped so a very sharp corner cannot shoot to infinity.
static func _offset_side(points: PackedVector2Array, half: float, side: float) -> PackedVector2Array:
	var count := points.size()
	var out := PackedVector2Array()
	out.resize(count)
	for index in count:
		var direction_in := Vector2.ZERO
		var direction_out := Vector2.ZERO
		if index > 0:
			direction_in = (points[index] - points[index - 1]).normalized()
		if index < count - 1:
			direction_out = (points[index + 1] - points[index]).normalized()
		if index == 0:
			out[index] = points[index] + _left_normal(direction_out) * half * side
		elif index == count - 1:
			out[index] = points[index] + _left_normal(direction_in) * half * side
		else:
			var normal_in := _left_normal(direction_in) * half * side
			var normal_out := _left_normal(direction_out) * half * side
			var a := points[index] + normal_in
			var b := points[index] + normal_out
			var fallback := points[index] + (normal_in + normal_out).normalized() * half * side
			var hit: Variant = _line_intersection(a, direction_in, b, direction_out)
			if hit is Vector2:
				var miter: Vector2 = hit
				if miter.distance_to(points[index]) <= half * MITER_LIMIT:
					out[index] = miter
				else:
					out[index] = fallback
			else:
				out[index] = fallback
	return out


static func _left_normal(direction: Vector2) -> Vector2:
	return Vector2(-direction.y, direction.x)


static func _line_intersection(a: Vector2, direction_a: Vector2, b: Vector2, direction_b: Vector2) -> Variant:
	var denominator := direction_a.cross(direction_b)
	if absf(denominator) < 0.000001:
		return null
	var t := (b - a).cross(direction_b) / denominator
	return a + direction_a * t


## New arrays for the three edits. A bad index returns an unchanged copy, so an
## editor can treat every call as safe.
static func insert_point(points: PackedVector2Array, index: int, point: Vector2) -> PackedVector2Array:
	var out := points.duplicate()
	if not SiteGeom.finite_point(point) or index < 0 or index > out.size():
		return out
	out.insert(index, point)
	return out


static func move_point(points: PackedVector2Array, index: int, point: Vector2) -> PackedVector2Array:
	var out := points.duplicate()
	if not SiteGeom.finite_point(point) or index < 0 or index >= out.size():
		return out
	out[index] = point
	return out


static func remove_point(points: PackedVector2Array, index: int) -> PackedVector2Array:
	var out := points.duplicate()
	if index < 0 or index >= out.size() or out.size() <= 2:
		return out
	out.remove_at(index)
	return out


## Shortest leg in the control polygon. A preview uses it to warn before a knot is
## dragged so close that the fillet has no room.
static func shortest_leg(points: PackedVector2Array) -> float:
	var best := INF
	for index in range(1, points.size()):
		best = minf(best, points[index - 1].distance_to(points[index]))
	return 0.0 if best == INF else best
