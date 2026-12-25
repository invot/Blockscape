class_name SitePreview
extends RefCounted
## Shared Studio, district and runtime site geometry. Keep textured pavement
## separate from the palette builder because its vertices carry page UVs.

const Paving := preload("res://systems/building_editor/features/site/SitePaving.gd")
const GARAGE_HEIGHT_M := 3.0
const GARAGE_ROOF_LIFT := 0.15
const SIGN_PLATE_HEIGHT_M := 0.7
const SIGN_POST_M := 0.1


static func build_mesh(preview: Dictionary) -> ArrayMesh:
	var surfaces := _Builder.new()
	var paving := Paving.new()
	paving.local_space = bool(preview.get("local_space", false))
	var items: Array = preview.get("items", [])
	for raw in items:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var world: Dictionary = entry.get("world", {})
		var kind := StringName(entry.get("kind", &""))
		if kind == &"garage":
			_garage(surfaces, world)
		paving.add_item(kind, world)
		var marker_rows: Array = world.get("markers", [])
		for raw_marker in marker_rows:
			if raw_marker is Dictionary:
				_marker(surfaces, raw_marker as Dictionary)
	var curb: Dictionary = preview.get("curb", {})
	var apron: Dictionary = curb.get("apron", {})
	if bool(apron.get("ok", false)):
		paving.patch(SiteGeom.as_points(apron.get("polygon", [])), "driveway", &"concrete")
	var mesh := surfaces.commit(BuildingMaterials.all())
	paving.commit(mesh)
	return mesh


## A cached blueprint is shared. Adjust a private copy only when its lot
## has elevation differences. Never move the building or its collision shell.
static func at_grade(source: ArrayMesh, placement: Transform3D) -> ArrayMesh:
	if source == null or TerrainService.get_canvas() == null:
		return source
	var changed := false
	var rows: Array[Array] = []
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		rows.append(arrays)
		var mat := source.surface_get_material(surface)
		if mat == null or not mat.has_meta("recipe_key"):
			continue
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in points.size():
			var world := placement * points[i]
			var delta := Paving.contact(Vector2(world.x, world.z)) - world.y
			if absf(delta) > 0.001:
				points[i].y += delta
				changed = true
		arrays[Mesh.ARRAY_VERTEX] = points
	if not changed:
		return source
	var result := ArrayMesh.new()
	for i in rows.size():
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rows[i])
		result.surface_set_material(i, source.surface_get_material(i))
	return result


static func _garage(surfaces: _Builder, world: Dictionary) -> void:
	var details: Dictionary = world.get("details", {})
	var footprint := SiteGeom.as_points(world.get("footprint", []))
	var wall_material := _material_id(str(details.get("material", "concrete")))
	_prism(surfaces, footprint, 0.0, GARAGE_HEIGHT_M, wall_material)
	_roof(surfaces, footprint, GARAGE_HEIGHT_M + GARAGE_ROOF_LIFT)


static func _marker(surfaces: _Builder, marker: Dictionary) -> void:
	var shape := StringName(marker.get("shape", &"box"))
	var position: Vector3 = marker.get("position", Vector3.ZERO)
	var rotation := float(marker.get("rotation", 0.0))
	match shape:
		&"cylinder":
			var radius := float(marker.get("radius_m", 0.1))
			var height := float(marker.get("height_m", 1.0))
			var footprint := SiteGeom.transform_polygon(
				SiteGeom.circle(Vector2(position.x, position.z), radius, 8),
				SiteGeom.xform(0.0, Vector2.ZERO)
			)
			_prism(surfaces, footprint, position.y, height, &"trim")
		&"sign":
			var width := float(marker.get("width_m", 0.6))
			var height := float(marker.get("height_m", 2.1))
			var post := _box_footprint(Vector2(position.x, position.z), SIGN_POST_M, SIGN_POST_M, rotation)
			_prism(surfaces, post, position.y, height, &"trim")
			var plate := _box_footprint(
				Vector2(position.x, position.z),
				width,
				0.06,
				rotation
			)
			_prism(surfaces, plate, position.y + height - SIGN_PLATE_HEIGHT_M, SIGN_PLATE_HEIGHT_M, &"roof")
		&"portal":
			var portal_width := float(marker.get("width_m", 4.0))
			var portal_height := float(marker.get("height_m", 3.2))
			var side := Vector2(cos(rotation), sin(rotation))
			var half := portal_width * 0.5
			for sign_value in [-1.0, 1.0]:
				var centre := Vector2(position.x, position.z) + side * half * float(sign_value)
				var post := _box_footprint(centre, 0.2, 0.2, rotation)
				_prism(surfaces, post, position.y, portal_height, &"trim")
		_:
			var size: Vector3 = marker.get("size", Vector3(1.0, 0.2, 0.2))
			var footprint := _box_footprint(
				Vector2(position.x, position.z),
				size.x,
				size.z,
				rotation
			)
			_prism(surfaces, footprint, position.y, maxf(size.y, 0.05), &"trim")


static func _prism(
	surfaces: _Builder,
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
		var edge := b - a
		if edge.length_squared() <= 0.0000000001:
			continue
		var outward := Vector3(edge.y, 0.0, -edge.x).normalized()
		surfaces.add_quad(
			Vector3(a.x, base_y, a.y),
			Vector3(b.x, base_y, b.y),
			Vector3(b.x, top, b.y),
			Vector3(a.x, top, a.y),
			outward,
			material
		)
	var indices := Geom2D.triangulate(footprint)
	for index in range(0, indices.size() - 2, 3):
		var a := footprint[indices[index]]
		var b := footprint[indices[index + 1]]
		var c := footprint[indices[index + 2]]
		surfaces.add_triangle(
			Vector3(a.x, top, a.y),
			Vector3(b.x, top, b.y),
			Vector3(c.x, top, c.y),
			Vector3.UP,
			material
		)


static func _roof(surfaces: _Builder, footprint: PackedVector2Array, height: float) -> void:
	if footprint.size() < 3:
		return
	var indices := Geom2D.triangulate(footprint)
	for index in range(0, indices.size() - 2, 3):
		var a := footprint[indices[index]]
		var b := footprint[indices[index + 1]]
		var c := footprint[indices[index + 2]]
		surfaces.add_triangle(
			Vector3(a.x, height, a.y),
			Vector3(b.x, height, b.y),
			Vector3(c.x, height, c.y),
			Vector3.UP,
			&"roof"
		)


static func _box_footprint(center: Vector2, width: float, depth: float, rotation: float) -> PackedVector2Array:
	var half := Vector2(width * 0.5, depth * 0.5)
	return Geom2D.to_ccw(PackedVector2Array([
		center + Vector2(-half.x, -half.y).rotated(rotation),
		center + Vector2(half.x, -half.y).rotated(rotation),
		center + Vector2(half.x, half.y).rotated(rotation),
		center + Vector2(-half.x, half.y).rotated(rotation),
	]))


static func _material_id(value: String) -> StringName:
	var material_id := StringName(value)
	if BuildingMaterials.IDS.has(material_id):
		return material_id
	return &"render"


## Local surface accumulator with Godot's front-face winding.
##
## MeshSurfaceSet aligns the right-hand cross with the requested normal. Godot's
## front face is the negated cross (Geom2D header), so an up-facing pad built with
## MeshSurfaceSet is culled from above. This builder checks the face normal
## (c - a).cross(b - a) instead, which is the normal Godot renders and lights.
class _Builder:
	const QUANT := 0.0001
	const NORMAL_QUANT := 0.001

	var _order: Array[StringName] = []
	var _vertices: Dictionary = {}
	var _normals: Dictionary = {}
	var _indices: Dictionary = {}
	var _lookup: Dictionary = {}

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void:
		if normal.length_squared() <= 0.0000000001:
			return
		var face := (c - a).cross(b - a)
		if face.dot(normal) < 0.0:
			var swap := b
			b = d
			d = swap
		add_triangle(a, b, c, normal, material)
		add_triangle(a, c, d, normal, material)

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material: StringName) -> void:
		if normal.length_squared() <= 0.0000000001:
			return
		var face := (c - a).cross(b - a)
		if face.length_squared() <= 0.0000000001:
			return
		if face.dot(normal) < 0.0:
			var swap := b
			b = c
			c = swap
		_ensure_bucket(material)
		var unit := normal.normalized()
		var ia := _vertex(material, a, unit)
		var ib := _vertex(material, b, unit)
		var ic := _vertex(material, c, unit)
		var indices: PackedInt32Array = _indices[material]
		indices.append(ia)
		indices.append(ib)
		indices.append(ic)
		_indices[material] = indices

	func commit(materials: Dictionary = {}) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		var ordered := _order.duplicate()
		ordered.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
		for material in ordered:
			var vertices: PackedVector3Array = _vertices[material]
			var normals: PackedVector3Array = _normals[material]
			var indices: PackedInt32Array = _indices[material]
			if indices.is_empty():
				continue
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			for i in vertices.size():
				tool.set_normal(normals[i])
				tool.add_vertex(vertices[i])
			for index in indices:
				tool.add_index(index)
			tool.optimize_indices_for_cache()
			tool.commit(mesh)
			var surface := mesh.get_surface_count() - 1
			var surface_material: Variant = materials.get(material, null)
			if surface_material != null and surface_material is Material:
				mesh.surface_set_material(surface, surface_material)
		return mesh

	func _ensure_bucket(material: StringName) -> void:
		if _indices.has(material):
			return
		_order.append(material)
		_vertices[material] = PackedVector3Array()
		_normals[material] = PackedVector3Array()
		_indices[material] = PackedInt32Array()
		_lookup[material] = {}

	func _vertex(material: StringName, position: Vector3, normal: Vector3) -> int:
		var table: Dictionary = _lookup[material]
		var key := _key(position, normal)
		if table.has(key):
			return int(table[key])
		var vertices: PackedVector3Array = _vertices[material]
		var normals: PackedVector3Array = _normals[material]
		var index := vertices.size()
		vertices.append(position)
		normals.append(normal)
		_vertices[material] = vertices
		_normals[material] = normals
		table[key] = index
		return index

	func _key(position: Vector3, normal: Vector3) -> String:
		return "%d,%d,%d|%d,%d,%d" % [
			roundi(position.x / QUANT),
			roundi(position.y / QUANT),
			roundi(position.z / QUANT),
			roundi(normal.x / NORMAL_QUANT),
			roundi(normal.y / NORMAL_QUANT),
			roundi(normal.z / NORMAL_QUANT),
		]
