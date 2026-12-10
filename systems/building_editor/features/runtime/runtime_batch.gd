class_name RuntimeBatch
extends RefCounted
## BC5.4 — one compatible component group: ONE prototype mesh and N transforms.
##
## The prototype is bake-local geometry (a window pane, a frame strip, a whole
## repeated storey). Every instance differs only by its transform, which is what
## makes a MultiMeshInstance3D legal for the group. A batch never mixes materials:
## `material_ids` is part of the geometry key that formed it.

var kind: StringName = &""
var geometry_key: String = ""
var mesh: ArrayMesh = null
var transforms: Array[Transform3D] = []
var material_ids: Array[StringName] = []
## Prototype triangles per palette material. A storey prototype carries its slab
## (concrete) and its walls (finish) at once, so a batch is not one material — it
## is one *set* of materials, and every instance repeats that set.
var material_triangles: Dictionary = {}


func count() -> int:
	return transforms.size()


## Triangles this batch adds to the bake (prototype triangles × instances).
func triangles() -> int:
	if not material_triangles.is_empty():
		var per_instance := 0
		for material_id in material_triangles.keys():
			per_instance += int(material_triangles[material_id])
		return per_instance * transforms.size()
	return mesh_triangles(mesh) * transforms.size()


## Bake-local bounds of every instance.
func bounds() -> AABB:
	if mesh == null or transforms.is_empty():
		return AABB()
	var box := mesh.get_aabb()
	var out := _transform_aabb(transforms[0], box)
	for index in range(1, transforms.size()):
		out = out.merge(_transform_aabb(transforms[index], box))
	return out


func primary_material() -> StringName:
	return material_ids[0] if not material_ids.is_empty() else &""


static func mesh_triangles(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_value is PackedInt32Array and not (index_value as PackedInt32Array).is_empty():
			total += (index_value as PackedInt32Array).size() / 3
		else:
			var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
			if vertex_value is PackedVector3Array:
				total += (vertex_value as PackedVector3Array).size() / 3
	return total


static func _transform_aabb(transform: Transform3D, box: AABB) -> AABB:
	var corners: Array[Vector3] = [
		box.position,
		box.position + Vector3(box.size.x, 0.0, 0.0),
		box.position + Vector3(0.0, box.size.y, 0.0),
		box.position + Vector3(0.0, 0.0, box.size.z),
		box.position + Vector3(box.size.x, box.size.y, 0.0),
		box.position + Vector3(box.size.x, 0.0, box.size.z),
		box.position + Vector3(0.0, box.size.y, box.size.z),
		box.position + box.size,
	]
	var out := AABB(transform * corners[0], Vector3.ZERO)
	for index in range(1, corners.size()):
		out = out.expand(transform * corners[index])
	return out
