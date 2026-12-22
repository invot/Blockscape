class_name Geom2D
extends RefCounted
## Shared plan-space geometry. Pure static functions, no tree access.
## Plan coordinates are Vector2(x, z); +Y is up. One winding authority:
## signed_area() > 0 means CCW in plan space. Contract §2; skills/04 §2.
##
## "Faces up" uses Godot's front-face rule, not the right-hand rule: Godot draws a
## triangle's front when its vertices run CLOCKWISE as seen by the viewer, so its face
## normal is Plane(a, b, c).normal == (c - a).cross(b - a), the NEGATED right-hand
## cross. A triangle visible from above therefore has (b - a).cross(c - a).y < 0.
## Verified on 4.8-beta3: PlaneMesh (drawn from above) has right-hand cross.y = -4 and
## SurfaceTool.generate_normals() gives +Y. Use faces_up(); never hand-roll the test.
## A CCW plan triangle (x, z) lifted to (x, 0, z) already faces up by this rule.

const EPSILON := 0.000001
## Sides of a ring nearer than this (metres) touch, in is_simple(). Below the lot tiler's 1 mm
## slits, above float noise.
const TOUCH_M := 0.0001


## Godot face-normal Y of triangle a, b, c: > 0 means its front face is seen from
## above (+Y). Equals Plane(a, b, c).normal.y before normalisation.
static func face_normal_y(a: Vector3, b: Vector3, c: Vector3) -> float:
	return (c - a).cross(b - a).y


## True when Godot renders the triangle's front face to a camera above it.
static func faces_up(a: Vector3, b: Vector3, c: Vector3) -> bool:
	return face_normal_y(a, b, c) > 0.0


## Shoelace area. Positive = CCW in (x, z). Matches Geometry2D.is_polygon_clockwise()
## == (signed_area < 0), but names the orientation instead of guessing it.
static func signed_area(poly: PackedVector2Array) -> float:
	var n := poly.size()
	if n < 3:
		return 0.0
	var total := 0.0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		total += a.x * b.y - b.x * a.y
	return total * 0.5


static func to_ccw(poly: PackedVector2Array) -> PackedVector2Array:
	var out := poly.duplicate()
	if signed_area(out) < 0.0:
		out.reverse()
	return out


## No self-intersection, no zero-length edges, non-zero area.
## Not built on Geometry2D.segment_intersects_segment(): it can report two stretches of one
## straight line as crossing although they are apart, and a boundary sampled every metre is
## full of those. Sides are swept by their left ends, so a long ring is not compared pair by
## pair. An edge shorter than TOUCH_M (resampling a closed ring leaves one) is welded first,
## or the sides on either side of it would read as touching.
static func is_simple(poly: PackedVector2Array) -> bool:
	var n := poly.size()
	if n < 3 or absf(signed_area(poly)) <= EPSILON:
		return false
	var ring := PackedVector2Array()
	for i in n:
		if poly[i].distance_squared_to(poly[(i + 1) % n]) <= EPSILON * EPSILON:
			return false
		if ring.is_empty() or poly[i].distance_to(ring[ring.size() - 1]) > TOUCH_M:
			ring.append(poly[i])
	while ring.size() > 1 and ring[ring.size() - 1].distance_to(ring[0]) <= TOUCH_M:
		ring.remove_at(ring.size() - 1)
	n = ring.size()
	if n < 3:
		return false
	var order: Array[Vector2] = []
	for i in n:
		order.append(Vector2(minf(ring[i].x, ring[(i + 1) % n].x), i))
	order.sort()
	for k in n:
		var i := int(order[k].y)
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var right := maxf(a.x, b.x) + TOUCH_M
		var low := minf(a.y, b.y) - TOUCH_M
		var high := maxf(a.y, b.y) + TOUCH_M
		for m in range(k + 1, n):
			if order[m].x > right:
				break
			var j := int(order[m].y)
			var gap := absi(i - j)
			if gap == 1 or gap == n - 1:
				continue # adjacent sides share a vertex
			var c := ring[j]
			var d := ring[(j + 1) % n]
			if maxf(c.y, d.y) < low or minf(c.y, d.y) > high:
				continue
			if _sides_touch(a, b, c, d):
				return false
	return true


static func _sides_touch(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	if _straddles(a, b, c, d) and _straddles(c, d, a, b):
		return true
	return Geometry2D.get_closest_point_to_segment(a, c, d).distance_to(a) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(b, c, d).distance_to(b) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) <= TOUCH_M \
		or Geometry2D.get_closest_point_to_segment(d, a, b).distance_to(d) <= TOUCH_M


## True when `c` and `d` lie clearly on opposite sides of the line through `a` and `b`.
static func _straddles(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var along := (b - a).normalized()
	var first := along.cross(c - a)
	var second := along.cross(d - a)
	return (first > TOUCH_M and second < -TOUCH_M) or (first < -TOUCH_M and second > TOUCH_M)


## Triangulate a simple polygon. Indices always refer to `poly`, whether the input is
## CCW or CW (a CW input is reversed internally and the indices are mapped back).
## Every returned triangle faces up (faces_up()) when lifted to (x, 0, z), so it is
## visible from above with default back-face culling. Empty means invalid.
static func triangulate(poly: PackedVector2Array) -> PackedInt32Array:
	if not is_simple(poly):
		return PackedInt32Array()
	var was_cw := signed_area(poly) < 0.0
	var ccw := to_ccw(poly)
	var indices := Geometry2D.triangulate_polygon(ccw)
	if indices.is_empty():
		return indices
	var i := 0
	while i + 2 < indices.size():
		var a := ccw[indices[i]]
		var b := ccw[indices[i + 1]]
		var c := ccw[indices[i + 2]]
		# Plan cross < 0 is a CW plan triangle, which faces down in Godot (header).
		if (b - a).cross(c - a) < 0.0:
			var swap := indices[i + 1]
			indices[i + 1] = indices[i + 2]
			indices[i + 2] = swap
		i += 3
	if was_cw:
		# ccw[i] == poly[n - 1 - i]; mapping keeps the same geometric triangle.
		var vertex_count := poly.size()
		for j in indices.size():
			indices[j] = vertex_count - 1 - indices[j]
	return indices


## Ensure a generated surface faces up (faces_up()). mesh_arrays is a surface's arrays
## (Mesh.ARRAY_VERTEX at [0]); the corrected indices are written back to
## mesh_arrays[Mesh.ARRAY_INDEX] because PackedInt32Array is passed by value.
## For callers without a mesh-array container, use upward_indices().
static func ensure_upward(mesh_arrays: Array, indices: PackedInt32Array) -> void:
	if mesh_arrays.size() <= Mesh.ARRAY_VERTEX:
		return
	var raw: Variant = mesh_arrays[Mesh.ARRAY_VERTEX]
	if not (raw is PackedVector3Array):
		return
	var vertices: PackedVector3Array = raw
	if vertices.is_empty() or indices.size() < 3:
		return
	var corrected := upward_indices(vertices, indices)
	if corrected == indices:
		return
	if mesh_arrays.size() <= Mesh.ARRAY_INDEX:
		mesh_arrays.resize(Mesh.ARRAY_INDEX + 1)
	mesh_arrays[Mesh.ARRAY_INDEX] = corrected


## Return a copy of indices whose triangles face up (faces_up()), flipping all
## triplets once when the majority face down. Out-of-range indices are returned unchanged.
static func upward_indices(vertices: PackedVector3Array, indices: PackedInt32Array) -> PackedInt32Array:
	var out := indices.duplicate()
	if vertices.is_empty() or out.size() < 3:
		return out
	for index in out:
		if index < 0 or index >= vertices.size():
			return out
	var positive := 0
	var negative := 0
	for i in range(0, out.size() - 2, 3):
		var a := vertices[out[i]]
		var b := vertices[out[i + 1]]
		var c := vertices[out[i + 2]]
		var y := face_normal_y(a, b, c)
		if y > 0.0:
			positive += 1
		elif y < 0.0:
			negative += 1
	if negative > positive:
		for i in range(0, out.size() - 2, 3):
			var swap := out[i + 1]
			out[i + 1] = out[i + 2]
			out[i + 2] = swap
	return out


## Boundary points follow Geometry2D.is_point_in_polygon()'s behaviour.
static func point_in_polygon(point: Vector2, poly: PackedVector2Array) -> bool:
	if poly.size() < 3:
		return false
	if Geometry2D.is_point_in_polygon(point, to_ccw(poly)):
		return true
	# The engine casts one ray and miscounts when it grazes a corner, so a point well inside a
	# finely sampled outline can read as outside. Count the crossings again, leaving the points
	# on the outline itself to the engine's answer.
	return _crosses_odd(point, poly)


static func _crosses_odd(point: Vector2, poly: PackedVector2Array) -> bool:
	var odd := false
	var a := poly[poly.size() - 1]
	for b in poly:
		if (a.y > point.y) != (b.y > point.y):
			if point.x < a.x + (b.x - a.x) * (point.y - a.y) / (b.y - a.y):
				odd = not odd
		a = b
	if not odd:
		return false
	a = poly[poly.size() - 1]
	for b in poly:
		if point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, a, b)) < EPSILON:
			return false
		a = b
	return true


## Shrink toward the centre. Oversized insets collapse to a zero-size rect at the
## centre instead of inverting.
static func rect_inset(rect: Rect2, amount: float) -> Rect2:
	if amount <= 0.0:
		return rect
	var size := Vector2(
		maxf(0.0, rect.size.x - amount * 2.0),
		maxf(0.0, rect.size.y - amount * 2.0)
	)
	return Rect2(rect.get_center() - size * 0.5, size)


## Sample a polyline at approximately `spacing` metres. Includes the first point; for
## an open line includes the last, for a closed loop it does not duplicate the start.
static func resample_polyline(points: PackedVector2Array, spacing: float, closed: bool = false) -> PackedVector2Array:
	if points.size() < 2 or spacing <= 0.0:
		return points.duplicate()

	var out := PackedVector2Array()
	out.append(points[0])
	var carry := 0.0
	var segment_count := points.size() if closed else points.size() - 1
	for i in segment_count:
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		var length := a.distance_to(b)
		if length <= EPSILON:
			continue
		var travelled := spacing - carry
		while travelled <= length + EPSILON:
			out.append(a.lerp(b, clampf(travelled / length, 0.0, 1.0)))
			travelled += spacing
		carry = length - (travelled - spacing)

	if closed:
		if out.size() > 1 and out[out.size() - 1].distance_to(out[0]) <= EPSILON:
			out.remove_at(out.size() - 1)
	else:
		var last := points[points.size() - 1]
		if out[out.size() - 1].distance_to(last) > EPSILON:
			out.append(last)
	return out


## Interior angle at node_pos between the two neighbours, using departure vectors.
## 180 = straight continuation, 90 = right angle, 0 = doubling back.
## Contract C9; skills/03 §5.
static func interior_angle_deg(node_pos: Vector3, a_pos: Vector3, b_pos: Vector3) -> float:
	var da := a_pos - node_pos
	var db := b_pos - node_pos
	if da.length_squared() <= EPSILON or db.length_squared() <= EPSILON:
		return 0.0
	return rad_to_deg(acos(clampf(da.normalized().dot(db.normalized()), -1.0, 1.0)))
