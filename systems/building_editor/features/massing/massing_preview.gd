class_name MassingPreview
extends RefCounted
## Optional greybox mesh for a massing evaluation (BC3.5).
##
## The evaluated plan is the source of truth; this builder only makes it visible.
## It draws one band per story, the curved wall runs, split-level pads with their
## skirts or retaining walls, and the stair or ramp of every access anchor. It
## uses the shared MeshSurfaceSet, whose winding correction is already in place.
##
## No scene dependency, no draft, no save. The isolated preview scene calls it.

const STORY_GAP := 0.08
const SLAB_LIFT := 0.04


static func build_mesh(evaluated: Dictionary, footprints: Dictionary, options: Dictionary = {}) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	var facade := StringName(str(options.get("facade", "concrete")))
	var band_material := StringName(str(options.get("band", "trim")))
	var levels: Array = evaluated.get("levels", [])
	var base_by_story: Dictionary = {}
	for raw in levels:
		if not (raw is Dictionary):
			continue
		var level: Dictionary = raw
		var story_id := StringName(str(level["story_id"]))
		base_by_story[String(story_id)] = float(level["base_y"])
		var rect_value: Variant = footprints.get(String(story_id), null)
		if not (rect_value is Rect2):
			continue
		var rect: Rect2 = rect_value
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		var base_y := float(level["base_y"]) + STORY_GAP
		var height := maxf(float(level["height"]) - STORY_GAP * 2.0, 0.2)
		_prism(surfaces, MassingGeom.rect_polygon(rect), base_y, height, facade)
		_band(surfaces, rect, base_y + height, band_material)
		_band(surfaces, rect, base_y, band_material)

	for raw in evaluated.get("curves", []) as Array:
		if not (raw is Dictionary):
			continue
		var curve: Dictionary = raw
		var story_key := str(curve.get("story_id", ""))
		var base_y := float(base_by_story.get(story_key, 0.0)) + STORY_GAP
		var height := maxf(float(curve.get("height", 3.0)) - STORY_GAP * 2.0, 0.2)
		_ribbon(
			surfaces,
			MassingCurve.polyline(curve, int(curve.get("segments", 16))),
			float(curve.get("thickness", 0.2)),
			base_y,
			height,
			&"glass"
		)

	for raw in evaluated.get("platforms", []) as Array:
		if not (raw is Dictionary):
			continue
		var platform: Dictionary = raw
		for part_raw in platform.get("parts", []) as Array:
			if not (part_raw is Dictionary):
				continue
			var part: Dictionary = part_raw
			match StringName(str(part.get("kind", &""))):
				&"slab":
					if part.get("polygon", null) is PackedVector2Array:
						_slab(
							surfaces,
							part["polygon"] as PackedVector2Array,
							float(part["top_y"]),
							float(part["bottom_y"]),
							&"render"
						)
				&"skirt", &"retaining":
					var a: Vector2 = part["a"]
					var b: Vector2 = part["b"]
					var top := float(part["top_y"])
					var bottom := float(part["bottom_y"])
					var normal := _edge_outward(a, b)
					surfaces.add_quad(
						Vector3(a.x, bottom, a.y),
						Vector3(b.x, bottom, b.y),
						Vector3(b.x, top, b.y),
						Vector3(a.x, top, a.y),
						Vector3(normal.x, 0.0, normal.y),
						&"concrete"
					)

	for raw in evaluated.get("access", []) as Array:
		if not (raw is Dictionary):
			continue
		var access: Dictionary = raw
		if access.get("anchor", null) == null:
			continue
		_access(surfaces, access, float(options.get("ground_y", 0.0)))
	return surfaces.commit(BuildingMaterials.all())


static func _prism(
	surfaces: MeshSurfaceSet,
	footprint: PackedVector2Array,
	base_y: float,
	height: float,
	material: StringName
) -> void:
	if footprint.size() < 3 or height <= 0.0:
		return
	var top := base_y + height
	for index in footprint.size():
		var a := footprint[index]
		var b := footprint[(index + 1) % footprint.size()]
		var normal := _edge_outward(a, b)
		surfaces.add_quad(
			Vector3(a.x, base_y, a.y),
			Vector3(b.x, base_y, b.y),
			Vector3(b.x, top, b.y),
			Vector3(a.x, top, a.y),
			Vector3(normal.x, 0.0, normal.y),
			material
		)
	var indices := Geom2D.triangulate(footprint)
	_append_cap(surfaces, footprint, indices, top, material)


static func _slab(
	surfaces: MeshSurfaceSet,
	polygon: PackedVector2Array,
	top_y: float,
	bottom_y: float,
	material: StringName
) -> void:
	if polygon.size() < 3:
		return
	var indices := Geom2D.triangulate(polygon)
	_append_cap(surfaces, polygon, indices, top_y, material)
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var normal := _edge_outward(a, b)
		surfaces.add_quad(
			Vector3(a.x, bottom_y, a.y),
			Vector3(b.x, bottom_y, b.y),
			Vector3(b.x, top_y, b.y),
			Vector3(a.x, top_y, a.y),
			Vector3(normal.x, 0.0, normal.y),
			material
		)


static func _append_cap(
	surfaces: MeshSurfaceSet,
	polygon: PackedVector2Array,
	indices: PackedInt32Array,
	y: float,
	material: StringName
) -> void:
	for index in range(0, indices.size() - 2, 3):
		var a := polygon[indices[index]]
		var b := polygon[indices[index + 1]]
		var c := polygon[indices[index + 2]]
		surfaces.add_triangle(
			Vector3(a.x, y, a.y),
			Vector3(b.x, y, b.y),
			Vector3(c.x, y, c.y),
			Vector3.UP,
			material
		)


## A thin trim band just outside the footprint, so the story height reads.
static func _band(surfaces: MeshSurfaceSet, rect: Rect2, y: float, material: StringName) -> void:
	var expanded := Rect2(rect.position - Vector2(0.06, 0.06), rect.size + Vector2(0.12, 0.12))
	var height := 0.08
	var top := y + height
	for raw in MassingGeom.rect_sides(expanded):
		var side: Dictionary = raw
		var a: Vector2 = side["a"]
		var b: Vector2 = side["b"]
		var normal: Vector2 = side["outward"]
		surfaces.add_quad(
			Vector3(a.x, y, a.y),
			Vector3(b.x, y, b.y),
			Vector3(b.x, top, b.y),
			Vector3(a.x, top, a.y),
			Vector3(normal.x, 0.0, normal.y),
			material
		)


## A curved wall run as a ribbon along its tessellated centreline.
static func _ribbon(
	surfaces: MeshSurfaceSet,
	points: PackedVector2Array,
	thickness: float,
	base_y: float,
	height: float,
	material: StringName
) -> void:
	if points.size() < 2:
		return
	var top := base_y + height
	var half := thickness * 0.5
	for index in points.size() - 1:
		var a := points[index]
		var b := points[index + 1]
		var delta := b - a
		if delta.length_squared() <= 0.0000001:
			continue
		var normal := Vector2(-delta.y, delta.x).normalized()
		var a_left := a - normal * half
		var b_left := b - normal * half
		var a_right := a + normal * half
		var b_right := b + normal * half
		var side := Vector3(normal.x, 0.0, normal.y)
		surfaces.add_quad(
			Vector3(a_right.x, base_y, a_right.y),
			Vector3(b_right.x, base_y, b_right.y),
			Vector3(b_right.x, top, b_right.y),
			Vector3(a_right.x, top, a_right.y),
			side, material
		)
		surfaces.add_quad(
			Vector3(b_left.x, base_y, b_left.y),
			Vector3(a_left.x, base_y, a_left.y),
			Vector3(a_left.x, top, a_left.y),
			Vector3(b_left.x, top, b_left.y),
			-side, material
		)
		surfaces.add_quad(
			Vector3(a_left.x, top, a_left.y),
			Vector3(b_left.x, top, b_left.y),
			Vector3(b_right.x, top, b_right.y),
			Vector3(a_right.x, top, a_right.y),
			Vector3.UP, material
		)


static func _access(surfaces: MeshSurfaceSet, access: Dictionary, ground_y: float) -> void:
	var anchor: Vector2 = access.get("anchor", Vector2.ZERO)
	var direction: Vector2 = access.get("direction", Vector2.DOWN)
	var quantities: Dictionary = access.get("quantities", {})
	var width := maxf(float(quantities.get("width_m", 1.2)), 0.2)
	var rise := float(quantities.get("rise_m", 0.0))
	var run := float(quantities.get("run_m", 0.0))
	if rise <= 0.0 or run <= 0.0:
		return
	var access_row: Dictionary = access.get("access", {})
	var kind := StringName(str(access_row.get("kind", MassingAccess.KIND_STAIR)))
	var side := Vector2(-direction.y, direction.x) * (width * 0.5)
	if kind == MassingAccess.KIND_RAMP:
		var segments := 10
		for index in segments:
			var t0 := float(index) / float(segments)
			var t1 := float(index + 1) / float(segments)
			var p0 := anchor + direction * (run * t0)
			var p1 := anchor + direction * (run * t1)
			var y0 := ground_y + rise * t0
			var y1 := ground_y + rise * t1
			surfaces.add_quad(
				Vector3(p0.x + side.x, y0, p0.y + side.y),
				Vector3(p1.x + side.x, y1, p1.y + side.y),
				Vector3(p1.x - side.x, y1, p1.y - side.y),
				Vector3(p0.x - side.x, y0, p0.y - side.y),
				Vector3.UP, &"render"
			)
		return
	var steps := maxi(int(quantities.get("steps", 0)), 1)
	var tread := run / float(steps)
	for index in steps:
		var p0 := anchor + direction * (tread * float(index))
		var p1 := anchor + direction * (tread * float(index + 1))
		var y0 := ground_y + rise * float(index) / float(steps)
		var y1 := ground_y + rise * float(index + 1) / float(steps)
		var quad := PackedVector2Array([
			p0 + side, p1 + side, p1 - side, p0 - side,
		])
		_prism(surfaces, quad, y1 - 0.18, 0.18, &"concrete")
		var riser_normal := -direction
		surfaces.add_quad(
			Vector3(p0.x + side.x, y0, p0.y + side.y),
			Vector3(p0.x - side.x, y0, p0.y - side.y),
			Vector3(p0.x - side.x, y1, p0.y - side.y),
			Vector3(p0.x + side.x, y1, p0.y + side.y),
			Vector3(riser_normal.x, 0.0, riser_normal.y),
			&"trim"
		)


static func _edge_outward(a: Vector2, b: Vector2) -> Vector2:
	var delta := b - a
	if delta.length_squared() <= 0.0000001:
		return Vector2.RIGHT
	return Vector2(delta.y, -delta.x).normalized()
