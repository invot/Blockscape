class_name MeshSurfaceSet
extends RefCounted
## Accumulates triangles per material with explicit normals and vertex dedupe,
## then commits one indexed surface per material (skills/05 §8).
##
## Winding is fixed here: callers pass a quad/triangle plus the normal they want,
## and the stored order is corrected to Godot's front face (the negated right-hand
## cross, CR-009/CR-055) before the vertices are stored. That is what keeps
## generated ground faces and wall faces visible without a second "make it face
## up" pass at every call site.

const QUANT := 0.0001
const NORMAL_QUANT := 0.001

var _order: Array[StringName] = []
var _vertices: Dictionary = {} ## StringName -> PackedVector3Array
var _normals: Dictionary = {} ## StringName -> PackedVector3Array
var _indices: Dictionary = {} ## StringName -> PackedInt32Array
var _lookup: Dictionary = {} ## StringName -> Dictionary[String, int]


func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void:
	if normal.length_squared() <= 0.0000000001:
		return
	var cross := (b - a).cross(c - a)
	if cross.dot(normal) > 0.0:
		var swap := b
		b = d
		d = swap
	add_triangle(a, b, c, normal, material)
	add_triangle(a, c, d, normal, material)


func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material: StringName) -> void:
	if normal.length_squared() <= 0.0000000001:
		return
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001:
		return
	if cross.dot(normal) > 0.0:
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


## A triangle whose three corners already carry their own normals. Curved roof
## and detail meshes keep smooth shading when they are merged into the assembly;
## add_triangle() stores one normal for all three corners.
func add_triangle_normals(
	a: Vector3, b: Vector3, c: Vector3,
	na: Vector3, nb: Vector3, nc: Vector3,
	material: StringName
) -> void:
	if na.length_squared() <= 0.0000000001:
		return
	if nb.length_squared() <= 0.0000000001:
		return
	if nc.length_squared() <= 0.0000000001:
		return
	var cross := (b - a).cross(c - a)
	if cross.length_squared() <= 0.0000000001:
		return
	var average := (na + nb + nc).normalized()
	if average.length_squared() <= 0.0000000001:
		return
	if cross.dot(average) > 0.0:
		var point := b
		b = c
		c = point
		var normal := nb
		nb = nc
		nc = normal
	_ensure_bucket(material)
	var ia := _vertex(material, a, na.normalized())
	var ib := _vertex(material, b, nb.normalized())
	var ic := _vertex(material, c, nc.normalized())
	var indices: PackedInt32Array = _indices[material]
	indices.append(ia)
	indices.append(ib)
	indices.append(ic)
	_indices[material] = indices


## One SurfaceTool per material so optimize_indices_for_cache() runs on real
## indexed geometry. Unassigned materials still get a surface.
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
		if surface_material == null and not materials.is_empty() and String(material).contains("|"):
			surface_material = BuildingMaterials.get_material(material)
		if surface_material != null and surface_material is Material:
			mesh.surface_set_material(surface, surface_material)
	return mesh


## True when nothing has been added yet. The assembly omits empty groups from
## its merged fallback but still publishes them by id.
func is_empty() -> bool:
	return _order.is_empty()


func triangle_count() -> int:
	var total := 0
	for indices in _indices.values():
		total += (indices as PackedInt32Array).size() / 3
	return total


func material_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for material in _order:
		out.append(material)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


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
