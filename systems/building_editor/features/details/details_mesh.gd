class_name DetailsMesh
extends RefCounted
## Parametric mesh for one solved Exterior Detail (BC3.3).
##
## The solver publishes parts as plan geometry plus an elevation range; this file
## turns them into one indexed ArrayMesh through DetailSurfaceSet, with one surface
## per palette material. No CSG, no scene tree, no Resources beyond the mesh:
## the Studio can build it on a worker-safe path and a test can assert every
## triangle is non-degenerate.
##
## Winding is owned by DetailSurfaceSet (the details-side accumulator), so a face
## added with its visible normal is stored facing that way. The shared
## MeshSurfaceSet still flips the other way in this checkout, so this path does not
## use it until the assembly handoff fixes that helper.
##
## Part kinds: prism, box, column, rail_run, sloped_slab, sloped_beam.

const EPSILON := 0.0001
const BALUSTER_SPACING := 0.18
const POST_THICKNESS := 0.09
const RAIL_BAR_HEIGHT := 0.07
const RAIL_BAR_THICKNESS := 0.06


static func build(resolved: Dictionary) -> ArrayMesh:
	var surfaces := DetailSurfaceSet.new()
	var parts: Variant = resolved.get("parts", [])
	if parts is Array:
		for raw in parts as Array:
			if raw is Dictionary:
				add_part(surfaces, raw as Dictionary)
	return surfaces.commit(BuildingMaterials.all())


## One solved part into any surface set, also a derived one.
static func add_part(surfaces: DetailSurfaceSet, part: Dictionary) -> void:
	match StringName(str(part.get("kind", ""))):
		&"prism":
			var footprint: Variant = part.get("footprint", null)
			if footprint is PackedVector2Array:
				_prism(
					surfaces,
					footprint as PackedVector2Array,
					float(part.get("base", 0.0)),
					float(part.get("top", 0.0)),
					StringName(str(part.get("material", "concrete")))
				)
		&"box":
			_box(surfaces, part)
		&"column":
			_column(surfaces, part)
		&"rail_run":
			_rail_run(surfaces, part)
		&"sloped_slab":
			var corners: Variant = part.get("corners", null)
			if corners is PackedVector3Array:
				_sloped_slab(
					surfaces,
					corners as PackedVector3Array,
					float(part.get("thickness", 0.1)),
					StringName(str(part.get("material", "concrete")))
				)
		&"sloped_beam":
			_sloped_beam(surfaces, part)


# --- primitives --------------------------------------------------------------


## A vertical prism: two triangulated caps and one quad per side.
static func _prism(
	surfaces: DetailSurfaceSet,
	footprint: PackedVector2Array,
	base: float,
	top: float,
	material: StringName
) -> void:
	if footprint.size() < 3 or top - base <= EPSILON:
		return
	var loop := Geom2D.to_ccw(footprint)
	var indices := Geom2D.triangulate(loop)
	if indices.is_empty():
		return
	for index in range(0, indices.size() - 2, 3):
		var a := loop[indices[index]]
		var b := loop[indices[index + 1]]
		var c := loop[indices[index + 2]]
		surfaces.add_triangle(
			Vector3(a.x, top, a.y), Vector3(b.x, top, b.y), Vector3(c.x, top, c.y),
			Vector3.UP, material
		)
		surfaces.add_triangle(
			Vector3(c.x, base, c.y), Vector3(b.x, base, b.y), Vector3(a.x, base, a.y),
			Vector3.DOWN, material
		)
	for index in loop.size():
		var a := loop[index]
		var b := loop[(index + 1) % loop.size()]
		var edge := b - a
		if edge.length_squared() <= EPSILON * EPSILON:
			continue
		var normal := Vector3(edge.y, 0.0, -edge.x).normalized()
		surfaces.add_quad(
			Vector3(a.x, base, a.y), Vector3(b.x, base, b.y),
			Vector3(b.x, top, b.y), Vector3(a.x, top, a.y),
			normal, material
		)


static func _box(surfaces: DetailSurfaceSet, part: Dictionary) -> void:
	var centre: Variant = part.get("center", null)
	var forward: Variant = part.get("forward", null)
	if not (centre is Vector2) or not (forward is Vector2):
		return
	var length := float(part.get("length", 0.0))
	var width := float(part.get("width", 0.0))
	if length <= EPSILON or width <= EPSILON:
		return
	var direction: Vector2 = (forward as Vector2).normalized()
	if direction.length_squared() <= EPSILON:
		return
	var side := Vector2(-direction.y, direction.x)
	var half_length := length * 0.5
	var half_width := width * 0.5
	var loop := PackedVector2Array([
		(centre as Vector2) - direction * half_length - side * half_width,
		(centre as Vector2) + direction * half_length - side * half_width,
		(centre as Vector2) + direction * half_length + side * half_width,
		(centre as Vector2) - direction * half_length + side * half_width,
	])
	_prism(
		surfaces,
		loop,
		float(part.get("base", 0.0)),
		float(part.get("top", 0.0)),
		StringName(str(part.get("material", "concrete")))
	)


static func _column(surfaces: DetailSurfaceSet, part: Dictionary) -> void:
	var point: Variant = part.get("point", null)
	if not (point is Vector2):
		return
	var base := float(part.get("base", 0.0))
	var top := float(part.get("top", 0.0))
	if top - base <= EPSILON:
		return
	var radius := maxf(0.03, float(part.get("radius", 0.14)))
	var profile := str(part.get("profile", "round"))
	var material := StringName(str(part.get("material", "render")))
	var base_material := StringName(str(part.get("base_material", material)))
	var capital_material := StringName(str(part.get("capital_material", material)))
	var base_height := clampf(float(part.get("base_height", 0.12)), 0.0, 0.4)
	var shaft_base := base + base_height
	var shaft_top := top - (0.12 if bool(part.get("capital", true)) else 0.0)
	if bool(part.get("capital", true)) and shaft_top > base + base_height:
		_prism(surfaces, _column_loop(point, radius * 1.15, profile), shaft_top, top, capital_material)
	_prism(surfaces, _column_loop(point, radius, profile), shaft_base, maxf(shaft_base, shaft_top), material)
	if base_height > 0.01:
		_prism(surfaces, _column_loop(point, radius * 1.35, profile), base, shaft_base, base_material)


static func _column_loop(point: Vector2, radius: float, profile: String) -> PackedVector2Array:
	if profile == "square":
		return PackedVector2Array([
			(Vector2(point) + Vector2(-radius, -radius)),
			(Vector2(point) + Vector2(radius, -radius)),
			(Vector2(point) + Vector2(radius, radius)),
			(Vector2(point) + Vector2(-radius, radius)),
		])
	var out := PackedVector2Array()
	var sides := 10
	for index in sides:
		var angle := TAU * float(index) / float(sides)
		out.append(Vector2(point) + Vector2(cos(angle), sin(angle)) * radius)
	return Geom2D.to_ccw(out)


static func _rail_run(surfaces: DetailSurfaceSet, part: Dictionary) -> void:
	var a: Variant = part.get("a", null)
	var b: Variant = part.get("b", null)
	if not (a is Vector2) or not (b is Vector2):
		return
	var start: Vector2 = a
	var end: Vector2 = b
	var length := start.distance_to(end)
	if length <= EPSILON:
		return
	var base := float(part.get("base", 0.0))
	var height := float(part.get("height", 1.05))
	if height <= 0.2:
		return
	var material := StringName(str(part.get("material", "trim")))
	var infill_material := StringName(str(part.get("infill_material", "glass")))
	var spacing := maxf(0.4, float(part.get("post_spacing", 1.5)))
	var direction := (end - start) / length
	var posts := maxi(2, ceili(length / spacing) + 1)
	for index in posts:
		var t := float(index) / float(posts - 1)
		var post := start.lerp(end, t)
		var post_loop := _square_loop(post, POST_THICKNESS * 0.5)
		_prism(surfaces, post_loop, base, base + height, material)
	_beam(surfaces, start, end, base + height - RAIL_BAR_HEIGHT, base + height, RAIL_BAR_THICKNESS, material)
	_beam(surfaces, start, end, base + 0.08, base + 0.15, RAIL_BAR_THICKNESS, material)
	var infill := str(part.get("infill", "balusters"))
	match infill:
		"glass", "panel":
			_beam(surfaces, start, end, base + 0.15, base + height - RAIL_BAR_HEIGHT, 0.03, infill_material)
		"cable":
			for fraction_value in [0.35, 0.6, 0.85]:
				var fraction := float(fraction_value)
				var y := base + 0.15 + (height - 0.22) * fraction
				_beam(surfaces, start, end, y, y + 0.03, 0.02, infill_material)
		_:
			var count := maxi(1, int(length / BALUSTER_SPACING))
			for index in range(1, count):
				var t := float(index) / float(count)
				var centre := start.lerp(end, t)
				var bar := _square_loop(centre, 0.018)
				_prism(surfaces, bar, base + 0.15, base + height - RAIL_BAR_HEIGHT, infill_material)


static func _sloped_slab(
	surfaces: DetailSurfaceSet,
	corners: PackedVector3Array,
	thickness: float,
	material: StringName
) -> void:
	if corners.size() != 4 or thickness <= EPSILON:
		return
	var top_normal := (corners[1] - corners[0]).cross(corners[2] - corners[0])
	if top_normal.length_squared() <= EPSILON * EPSILON:
		return
	if top_normal.y < 0.0:
		top_normal = -top_normal
	top_normal = top_normal.normalized()
	var drop := Vector3(0.0, thickness, 0.0)
	surfaces.add_quad(corners[0], corners[1], corners[2], corners[3], top_normal, material)
	surfaces.add_quad(corners[3] - drop, corners[2] - drop, corners[1] - drop, corners[0] - drop, -top_normal, material)
	for index in 4:
		var p := corners[index]
		var q := corners[(index + 1) % 4]
		var qb := q - drop
		var pb := p - drop
		var side_normal := (q - p).cross(qb - p)
		if side_normal.length_squared() <= EPSILON * EPSILON:
			continue
		surfaces.add_quad(p, q, qb, pb, side_normal.normalized(), material)


## An oriented 3D box along a to b; used for handrails, brackets and kerbs.
static func _sloped_beam(surfaces: DetailSurfaceSet, part: Dictionary) -> void:
	var a: Variant = part.get("a", null)
	var b: Variant = part.get("b", null)
	if not (a is Vector3) or not (b is Vector3):
		return
	var start: Vector3 = a
	var end: Vector3 = b
	var axis := end - start
	if axis.length_squared() <= EPSILON * EPSILON:
		return
	var direction := axis.normalized()
	var side := direction.cross(Vector3.UP)
	if side.length_squared() <= EPSILON * EPSILON:
		side = direction.cross(Vector3.RIGHT)
	if side.length_squared() <= EPSILON * EPSILON:
		return
	side = side.normalized()
	var up := side.cross(direction).normalized()
	var half_side := maxf(0.01, float(part.get("thickness", 0.06))) * 0.5
	var half_up := maxf(0.01, float(part.get("height", 0.08))) * 0.5
	var material := StringName(str(part.get("material", "trim")))
	var corners: Array[Vector3] = [
		start - side * half_side - up * half_up,
		start + side * half_side - up * half_up,
		start + side * half_side + up * half_up,
		start - side * half_side + up * half_up,
		end - side * half_side - up * half_up,
		end + side * half_side - up * half_up,
		end + side * half_side + up * half_up,
		end - side * half_side + up * half_up,
	]
	_add_quad(surfaces, [corners[0], corners[1], corners[5], corners[4]], -up, material)
	_add_quad(surfaces, [corners[3], corners[2], corners[6], corners[7]], up, material)
	_add_quad(surfaces, [corners[0], corners[3], corners[7], corners[4]], -side, material)
	_add_quad(surfaces, [corners[1], corners[5], corners[6], corners[2]], side, material)
	_add_quad(surfaces, [corners[0], corners[4], corners[5], corners[1]], -direction, material)
	_add_quad(surfaces, [corners[4], corners[5], corners[6], corners[7]], direction, material)


# --- helpers -----------------------------------------------------------------


static func _beam(
	surfaces: DetailSurfaceSet,
	a: Vector2,
	b: Vector2,
	base: float,
	top: float,
	thickness: float,
	material: StringName
) -> void:
	var chord := b - a
	var length := chord.length()
	if length <= EPSILON:
		return
	var direction := chord / length
	var side := Vector2(-direction.y, direction.x) * (thickness * 0.5)
	_prism(surfaces, PackedVector2Array([a - side, b - side, b + side, a + side]), base, top, material)


static func _square_loop(centre: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array([
		centre + Vector2(-half, -half),
		centre + Vector2(half, -half),
		centre + Vector2(half, half),
		centre + Vector2(-half, half),
	])


static func _add_quad(
	surfaces: DetailSurfaceSet,
	corners: Array[Vector3],
	hint: Vector3,
	material: StringName
) -> void:
	if corners.size() != 4:
		return
	var normal := (corners[1] - corners[0]).cross(corners[2] - corners[0])
	if normal.length_squared() <= EPSILON * EPSILON:
		return
	if normal.dot(hint) < 0.0:
		normal = -normal
	surfaces.add_quad(corners[0], corners[1], corners[2], corners[3], normal.normalized(), material)
