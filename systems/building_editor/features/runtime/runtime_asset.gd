class_name RuntimeAsset
extends RefCounted
## BC5.4 — one compiled building, ready for district rendering.
##
## Immutable after RuntimeBake.build(): the editor's blueprint, draft and preview
## are never written, and a bake never shares a MeshArray or a material instance it
## is not allowed to own. Two assets with the same `key` are interchangeable.
##
## What it holds:
##   groups    static ArrayMesh per assembly group (shell, roofs, facades, details,
##             massing, site), each already one indexed surface per palette material
##             — the BC4.2 group contract, unchanged
##   batches   compatible repeated components: a prototype mesh plus transforms
##   occlusion safe box occluders that never cover a window plane or a courtyard
##   collision one concave shape covering exactly the rendered triangles
##
## `site` is marked detached: a caller that moves the building must move the apron
## separately, exactly as the saved shell does.

const FORMAT_VERSION := 1

var key: String = ""
var blueprint_id: StringName = &""
var variant_id: StringName = &""
var colorway_id: StringName = &""
## &"baked" — groups and batches from the resolved assembly.
## &"legacy_fallback" — the existing BuildingShellBuilder path, no batching.
var mode: StringName = &"baked"
var fallback_reason: String = ""
var groups: Dictionary = {}                       ## StringName -> ArrayMesh
var group_order: Array[StringName] = []
var batches: Array[RuntimeBatch] = []
var detached_groups: Array[StringName] = []
var occlusion: Dictionary = {"mode": &"none", "reason": "", "boxes": []}
var options: Dictionary = {}
var generation := 0
var triangle_count := 0
var static_triangle_count := 0
var batched_triangle_count := 0
var material_ids: Array[StringName] = []
var material_triangles: Dictionary = {}           ## StringName -> int

var _collision_shape: ConcavePolygonShape3D = null


func set_group(group_id: StringName, mesh: ArrayMesh) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	if not groups.has(group_id):
		group_order.append(group_id)
	groups[group_id] = mesh


func get_group_mesh(group_id: StringName) -> ArrayMesh:
	return groups.get(group_id) as ArrayMesh


func is_detached(group_id: StringName) -> bool:
	return detached_groups.has(group_id)


func batch_instances() -> int:
	var total := 0
	for batch in batches:
		total += batch.count()
	return total


## Bake-local bounds of everything this asset renders. `skip` drops one group, so a
## caller can compare the building body against the detached site work.
func local_bounds(skip: StringName = &"") -> AABB:
	var out := AABB()
	var first := true
	for group_id in group_order:
		if group_id == skip:
			continue
		var mesh := get_group_mesh(group_id)
		if mesh == null:
			continue
		out = mesh.get_aabb() if first else out.merge(mesh.get_aabb())
		first = false
	for batch in batches:
		var box := batch.bounds()
		out = box if first else out.merge(box)
		first = false
	return out if not first else AABB()


## Triangles after expanding batches: what the camera actually sees.
func expanded_triangle_count() -> int:
	var total := static_triangle_count
	for batch in batches:
		total += batch.triangles()
	return total


## One concave shape from exactly the rendered building triangles (static + every
## batch instance). Detached groups are excluded: the site apron must not be part
## of the body, or moving the building would drag its collision with it. Every
## RuntimeBakeInstance of this asset shares the shape, so a district pays for one
## shape per design, not one per copy.
func build_collision_shape() -> ConcavePolygonShape3D:
	if _collision_shape != null:
		return _collision_shape
	var faces := PackedVector3Array()
	for group_id in group_order:
		if is_detached(group_id):
			continue
		_append_mesh_faces(faces, get_group_mesh(group_id), Transform3D.IDENTITY)
	for batch in batches:
		for transform in batch.transforms:
			_append_mesh_faces(faces, batch.mesh, transform)
	_collision_shape = ConcavePolygonShape3D.new()
	_collision_shape.set_faces(faces)
	_collision_shape.backface_collision = false
	return _collision_shape


func has_collision_shape() -> bool:
	return _collision_shape != null


func collision_triangle_count() -> int:
	if _collision_shape == null:
		return 0
	return _collision_shape.get_faces().size() / 3


func stats() -> Dictionary:
	return {
		"key": key,
		"blueprint_id": String(blueprint_id),
		"variant_id": String(variant_id),
		"colorway_id": String(colorway_id),
		"mode": String(mode),
		"fallback_reason": fallback_reason,
		"groups": group_order.size(),
		"group_ids": group_order.duplicate(),
		"batches": batches.size(),
		"batch_instances": batch_instances(),
		"static_triangles": static_triangle_count,
		"batched_triangles": batched_triangle_count,
		"triangles": expanded_triangle_count(),
		"materials": material_ids.duplicate(),
		"bounds": local_bounds(),
		"occlusion": occlusion.get("mode", &"none"),
		"occluders": (occlusion.get("boxes", []) as Array).size(),
	}


func _append_mesh_faces(faces: PackedVector3Array, mesh: ArrayMesh, transform: Transform3D) -> void:
	if mesh == null:
		return
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices := PackedInt32Array()
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_value is PackedInt32Array:
			indices = index_value
		if indices.is_empty():
			for i in range(0, vertices.size() - 2, 3):
				faces.append(transform * vertices[i])
				faces.append(transform * vertices[i + 1])
				faces.append(transform * vertices[i + 2])
			continue
		for i in range(0, indices.size() - 2, 3):
			var ia := indices[i]
			var ib := indices[i + 1]
			var ic := indices[i + 2]
			if ia < 0 or ib < 0 or ic < 0:
				continue
			if ia >= vertices.size() or ib >= vertices.size() or ic >= vertices.size():
				continue
			faces.append(transform * vertices[ia])
			faces.append(transform * vertices[ib])
			faces.append(transform * vertices[ic])
