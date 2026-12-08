class_name WallMeshBuilder
extends RefCounted
## Box walls with a 3 x 3 quad grid around each opening - no CSG, no boolean
## geometry, a deterministic vertex count (skills/05 §8).
##
## A wall face is split by every opening's two x boundaries and two y boundaries.
## The cell inside an opening is skipped, so one 1.2 m window in a 6 m wall yields
## 3 columns x 3 rows - 1 hole = 8 quads per face. Two faces plus two end caps and
## one top cap: 19 quads, 38 triangles.
##
## Explicit normals only. generate_normals() is never called: it smooths the
## corners of a closed box.

const EPSILON := 0.0001

## Quads on one face for a wall with a single opening: 3 x 3 cells minus the hole.
const QUADS_PER_OPENING_FACE := 8


## Skills/05 §8 form: build one floor's walls into their own mesh.
static func build(floor: FloorData, materials: Dictionary = {}) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	append_floor(floor, surfaces)
	return surfaces.commit(materials)


## Add a floor's walls into a shared surface set (the shell builder combines
## floors and the roof into one mesh per blueprint).
static func append_floor(
	floor: FloorData,
	surfaces: MeshSurfaceSet,
	y_offset: float = 0.0,
	origin: Vector2 = Vector2.ZERO
) -> void:
	if floor == null:
		return
	for wall in floor.walls:
		if wall == null:
			continue
		for piece in wall.tessellate(WallSegment.ARC_SEGMENTS):
			append_wall(piece, surfaces, y_offset, origin)


static func append_wall(
	wall: WallSegment,
	surfaces: MeshSurfaceSet,
	y_offset: float = 0.0,
	origin: Vector2 = Vector2.ZERO
) -> void:
	var a := wall.start_pt - origin
	var b := wall.end_pt - origin
	var run := a.distance_to(b)
	if run < 0.01:
		return
	var direction := (b - a) / run
	var normal := Vector2(-direction.y, direction.x)
	var half := wall.thickness * 0.5
	var material := wall.material_id
	if String(material).is_empty():
		material = &"brick"

	var cells := _cells(wall)
	for side in [-1.0, 1.0]:
		var face_normal := Vector3(normal.x * side, 0.0, normal.y * side)
		for cell in cells:
			var p00 := _point(a, direction, normal, cell.position.x, cell.position.y, side, half, y_offset)
			var p10 := _point(a, direction, normal, cell.end.x, cell.position.y, side, half, y_offset)
			var p11 := _point(a, direction, normal, cell.end.x, cell.end.y, side, half, y_offset)
			var p01 := _point(a, direction, normal, cell.position.x, cell.end.y, side, half, y_offset)
			surfaces.add_quad(p00, p10, p11, p01, face_normal, material)

	# End caps close the box; the bottom is left open on the slab.
	for end in [0.0, run]:
		var cap_normal := Vector3(-direction.x, 0.0, -direction.y) if is_zero_approx(end) else Vector3(direction.x, 0.0, direction.y)
		var e0 := _point(a, direction, normal, end, 0.0, 1.0, half, y_offset)
		var e1 := _point(a, direction, normal, end, 0.0, -1.0, half, y_offset)
		var e2 := _point(a, direction, normal, end, wall.height, -1.0, half, y_offset)
		var e3 := _point(a, direction, normal, end, wall.height, 1.0, half, y_offset)
		surfaces.add_quad(e0, e1, e2, e3, cap_normal, material)

	var t0 := _point(a, direction, normal, 0.0, wall.height, 1.0, half, y_offset)
	var t1 := _point(a, direction, normal, run, wall.height, 1.0, half, y_offset)
	var t2 := _point(a, direction, normal, run, wall.height, -1.0, half, y_offset)
	var t3 := _point(a, direction, normal, 0.0, wall.height, -1.0, half, y_offset)
	surfaces.add_quad(t0, t1, t2, t3, Vector3.UP, material)


## Solid cells on one face, in (distance-along-wall, height) space.
static func _cells(wall: WallSegment) -> Array[Rect2]:
	var run := wall.chord_length()
	var xs: Array[float] = [0.0, run]
	var ys: Array[float] = [0.0, wall.height]
	var holes: Array[Rect2] = []
	for opening in wall.openings:
		var span := wall.opening_span(opening)
		var sill := clampf(float(opening.get("sill", 0.0)), 0.0, wall.height)
		var top := clampf(sill + float(opening.get("height", 0.0)), 0.0, wall.height)
		if span.y - span.x <= EPSILON or top - sill <= EPSILON:
			continue
		holes.append(Rect2(span.x, sill, span.y - span.x, top - sill))
		xs.append(span.x)
		xs.append(span.y)
		ys.append(sill)
		ys.append(top)

	var sorted_x := _sorted_unique(xs)
	var sorted_y := _sorted_unique(ys)
	var out: Array[Rect2] = []
	for xi in sorted_x.size() - 1:
		for yi in sorted_y.size() - 1:
			var cell := Rect2(
				sorted_x[xi],
				sorted_y[yi],
				sorted_x[xi + 1] - sorted_x[xi],
				sorted_y[yi + 1] - sorted_y[yi]
			)
			if cell.size.x <= EPSILON or cell.size.y <= EPSILON:
				continue
			var centre := cell.get_center()
			var blocked := false
			for hole in holes:
				if hole.has_point(centre):
					blocked = true
					break
			if not blocked:
				out.append(cell)
	return out


## Quads on one face. Exposed for the opening-count test.
static func face_quad_count(wall: WallSegment) -> int:
	return _cells(wall).size()


static func _sorted_unique(values: Array[float]) -> Array[float]:
	values.sort()
	var out: Array[float] = []
	for value in values:
		if out.is_empty() or absf(value - out[out.size() - 1]) > EPSILON:
			out.append(value)
	return out


static func _point(
	a: Vector2,
	direction: Vector2,
	normal: Vector2,
	along: float,
	height: float,
	side: float,
	half_thickness: float,
	base_y: float
) -> Vector3:
	var plan := a + direction * along + normal * (side * half_thickness)
	return Vector3(plan.x, base_y + height, plan.y)
