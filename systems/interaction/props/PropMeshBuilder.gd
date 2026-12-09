class_name PropMeshBuilder
extends RefCounted
## Greybox meshes for the four catalogue props, built from engine primitives so the
## lane needs no asset pipeline to fill PropRoot. One mesh per catalogue id, cached
## on the catalogue's `kind`, and shared by every instance through a MultiMesh.
##
## Every surface carries its own material, so one MultiMeshInstance3D can show a
## timber bench (body) with steel legs (metal) without per-instance overrides.

const MATERIAL_BODY := &"body"
const MATERIAL_TRUNK := &"trunk"
const MATERIAL_LEAF := &"leaf"
const MATERIAL_METAL := &"metal"
const MATERIAL_GLASS := &"glass"

const BODY_COLORS := {
	&"wood": Color("b07a4a"),
	&"metal": Color("6d7a86"),
	&"lamp": Color("2f3b47"),
	&"tree": Color("6b4b32"),
}
const TRUNK_COLOR := Color("6b4b32")
const LEAF_COLOR := Color("4c8b4f")
const METAL_COLOR := Color("3c4753")
const GLASS_COLOR := Color("ffe6a3")

static var _cache: Dictionary = {} ## StringName -> ArrayMesh
static var _materials: Dictionary = {} ## String -> StandardMaterial3D


## Cached by catalogue id: the same prop type always gets the same mesh.
static func build(id: StringName) -> ArrayMesh:
	if _cache.has(id):
		return _cache[id]
	var entry := PropCatalog.find(id)
	var mesh := ArrayMesh.new()
	if entry.is_empty():
		_cache[id] = mesh
		return mesh
	var job := {"surfaces": {}}
	match StringName(entry.get("kind", &"wood")):
		&"bench":
			_bench(job, entry)
		&"metal":
			_bin(job, entry)
		&"lamp":
			_streetlamp(job, entry)
		_: 
			_tree(job, entry)
	_commit(mesh, job, entry)
	_cache[id] = mesh
	return mesh


static func clear_cache() -> void:
	_cache.clear()


# --- shapes -----------------------------------------------------------------

## Entry zone: the material key decides the colour, the prop kind decides which
## keys exist.

static func _bench(job: Dictionary, entry: Dictionary) -> void:
	var body := str(entry.get("kind", "wood"))
	_add_box(job, MATERIAL_BODY, Vector3(0.0, 0.46, 0.0), Vector3(1.8, 0.12, 0.58), body)
	_add_box(job, MATERIAL_METAL, Vector3(-0.72, 0.23, 0.0), Vector3(0.10, 0.46, 0.48), "")
	_add_box(job, MATERIAL_METAL, Vector3(0.72, 0.23, 0.0), Vector3(0.10, 0.46, 0.48), "")
	_add_box(job, MATERIAL_BODY, Vector3(0.0, 0.78, -0.24), Vector3(1.8, 0.42, 0.08), body)


static func _bin(job: Dictionary, entry: Dictionary) -> void:
	var body := str(entry.get("kind", "metal"))
	var drum := CylinderMesh.new()
	drum.top_radius = 0.30
	drum.bottom_radius = 0.26
	drum.height = 0.86
	drum.radial_segments = 12
	_add_primitive(job, MATERIAL_BODY, drum, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.43, 0.0)), body)
	var rim := CylinderMesh.new()
	rim.top_radius = 0.34
	rim.bottom_radius = 0.34
	rim.height = 0.08
	rim.radial_segments = 12
	_add_primitive(job, MATERIAL_METAL, rim, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.90, 0.0)), "")


static func _streetlamp(job: Dictionary, entry: Dictionary) -> void:
	var body := str(entry.get("kind", "lamp"))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07
	pole.bottom_radius = 0.11
	pole.height = 4.6
	pole.radial_segments = 8
	_add_primitive(job, MATERIAL_BODY, pole, Transform3D(Basis.IDENTITY, Vector3(0.0, 2.3, 0.0)), body)
	_add_box(job, MATERIAL_BODY, Vector3(0.42, 4.56, 0.0), Vector3(0.9, 0.08, 0.08), body)
	_add_box(job, MATERIAL_METAL, Vector3(0.86, 4.46, 0.0), Vector3(0.34, 0.14, 0.24), "")
	_add_box(job, MATERIAL_GLASS, Vector3(0.86, 4.37, 0.0), Vector3(0.26, 0.06, 0.18), "")


static func _tree(job: Dictionary, entry: Dictionary) -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.16
	trunk.bottom_radius = 0.26
	trunk.height = 2.4
	trunk.radial_segments = 8
	_add_primitive(job, MATERIAL_TRUNK, trunk, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.2, 0.0)), "")
	var crown := SphereMesh.new()
	crown.radius = 1.35
	crown.height = 2.7
	crown.radial_segments = 10
	crown.rings = 6
	_add_primitive(job, MATERIAL_LEAF, crown, Transform3D(Basis.IDENTITY, Vector3(0.0, 3.5, 0.0)), "")
	var lower := SphereMesh.new()
	lower.radius = 0.95
	lower.height = 1.9
	lower.radial_segments = 8
	lower.rings = 5
	_add_primitive(job, MATERIAL_LEAF, lower, Transform3D(Basis.IDENTITY, Vector3(0.55, 2.7, 0.35)), "")


# --- geometry accumulation --------------------------------------------------

static func _add_box(
	job: Dictionary, key: StringName, centre: Vector3, size: Vector3, body_kind: String
) -> void:
	var box := BoxMesh.new()
	box.size = size
	_add_primitive(job, key, box, Transform3D(Basis.IDENTITY, centre), body_kind)


## Append a PrimitiveMesh's arrays, transformed, under one material key. Engine
## primitives already wind Godot's front face correctly (CR-009).
static func _add_primitive(
	job: Dictionary, key: StringName, primitive: PrimitiveMesh, xform: Transform3D, body_kind: String
) -> void:
	var arrays := primitive.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var bucket: Dictionary = (job["surfaces"] as Dictionary).get(key, {})
	if bucket.is_empty():
		bucket = {
			"vertices": PackedVector3Array(),
			"normals": PackedVector3Array(),
			"indices": PackedInt32Array(),
			"kind": body_kind,
		}
	var offset: int = (bucket["vertices"] as PackedVector3Array).size()
	var out_vertices: PackedVector3Array = bucket["vertices"]
	var out_normals: PackedVector3Array = bucket["normals"]
	var out_indices: PackedInt32Array = bucket["indices"]
	for vertex in vertices:
		out_vertices.append(xform * vertex)
	for normal in normals:
		out_normals.append((xform.basis * normal).normalized())
	for index in indices:
		out_indices.append(index + offset)
	bucket["vertices"] = out_vertices
	bucket["normals"] = out_normals
	bucket["indices"] = out_indices
	(job["surfaces"] as Dictionary)[key] = bucket


static func _commit(mesh: ArrayMesh, job: Dictionary, entry: Dictionary) -> void:
	var surfaces: Dictionary = job["surfaces"]
	for key in surfaces:
		var bucket: Dictionary = surfaces[key]
		var indices: PackedInt32Array = bucket["indices"]
		if indices.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = bucket["vertices"]
		arrays[Mesh.ARRAY_NORMAL] = bucket["normals"]
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := _material_for(StringName(key), StringName(bucket.get("kind", "")), entry)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _material_for(key: StringName, body_kind: StringName, entry: Dictionary) -> StandardMaterial3D:
	var cache_key := "%s|%s" % [String(key), String(body_kind)]
	if _materials.has(cache_key):
		return _materials[cache_key]
	var material := StandardMaterial3D.new()
	material.roughness = 0.85
	match key:
		MATERIAL_METAL:
			material.albedo_color = METAL_COLOR
			material.metallic = 0.55
			material.roughness = 0.45
		MATERIAL_GLASS:
			material.albedo_color = GLASS_COLOR
			material.emission_enabled = true
			material.emission = GLASS_COLOR
			material.emission_energy_multiplier = 1.6
		MATERIAL_TRUNK:
			material.albedo_color = TRUNK_COLOR
		MATERIAL_LEAF:
			material.albedo_color = LEAF_COLOR
			material.roughness = 0.95
		_:
			material.albedo_color = BODY_COLORS.get(body_kind, BODY_COLORS[&"wood"]) as Color
	if entry.has("colour"):
		material.albedo_color = entry["colour"] as Color
	_materials[cache_key] = material
	return material
