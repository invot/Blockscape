class_name BuildingShellBuilder
extends RefCounted
## Turns a blueprint into one ArrayMesh: slabs, wall boxes, the roof and the
## resolved authoring features, one surface per material, centred on the footprint
## centroid so the instance transform means "the middle of the building".
##
## The mesh is shared by every instance of a blueprint (contract: one mesh per
## blueprint type); only the MeshInstance3D transform differs.

const SLAB_THICKNESS := 0.25
const SLAB_MATERIAL := &"concrete"
const OUTLINE_HEIGHT := 0.06


static func build_mesh(blueprint: BuildingBlueprint, materials: Dictionary = {}) -> ArrayMesh:
	var surfaces := MeshSurfaceSet.new()
	append_shell(blueprint, surfaces)
	var set := materials if not materials.is_empty() else BuildingMaterials.all()
	return surfaces.commit(set)



static func append_shell(blueprint: BuildingBlueprint, surfaces: MeshSurfaceSet) -> void:
	if blueprint == null or blueprint.floors.is_empty():
		return
	var origin := blueprint.footprint_centroid()
	var authored := blueprint.has_authoring()
	var views: Array[Dictionary] = []
	if authored:
		views = ExteriorAssembly.authoring_story_views(blueprint)
	for i in blueprint.floors.size():
		var floor := blueprint.floors[i]
		if floor == null:
			continue
		var base := blueprint.floor_base_y(i)
		var slab := blueprint.get_floor_slab(i)
		if slab.size() >= 3:
			if authored and i < views.size():
				ExteriorAssembly.append_slab_with_holes(
					surfaces, slab, _loops(views[i].get("courtyard_loops", [])), base, origin
				)
			else:
				_append_slab(slab, origin, base, surfaces)
		WallMeshBuilder.append_floor(floor, surfaces, base, origin)
	if authored:
		ExteriorAssembly.append_authoring_features(blueprint, surfaces, origin)
		ExteriorAssembly.append_authoring_roof(blueprint, surfaces, origin)
	else:
		RoofGenerator.append_roof(blueprint, surfaces, origin)


static func _loops(value: Variant) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if value is Array:
		for raw in value as Array:
			if raw is PackedVector2Array and (raw as PackedVector2Array).size() >= 3:
				out.append(raw as PackedVector2Array)
	return out

## Line surface on the Y = 0.06 plane in blueprint-local space. The ghost owns the
## transform and the colour.
static func build_footprint_lines(blueprint: BuildingBlueprint) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if blueprint == null:
		return mesh
	var polygon := blueprint.compute_footprint_polygon()
	if polygon.size() < 3:
		return mesh
	var centroid := blueprint.footprint_centroid()
	var vertices := PackedVector3Array()
	for i in polygon.size():
		var a := polygon[i] - centroid
		var b := polygon[(i + 1) % polygon.size()] - centroid
		vertices.append(Vector3(a.x, OUTLINE_HEIGHT, a.y))
		vertices.append(Vector3(b.x, OUTLINE_HEIGHT, b.y))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return mesh


static func _append_slab(
	slab: PackedVector2Array,
	origin: Vector2,
	base: float,
	surfaces: MeshSurfaceSet
) -> void:
	var polygon := PackedVector2Array()
	for point in slab:
		polygon.append(point - origin)
	var indices := Geom2D.triangulate(polygon)
	if indices.is_empty():
		return
	var bottom := base - SLAB_THICKNESS
	for i in range(0, indices.size() - 2, 3):
		var a := polygon[indices[i]]
		var b := polygon[indices[i + 1]]
		var c := polygon[indices[i + 2]]
		surfaces.add_triangle(
			Vector3(a.x, base, a.y),
			Vector3(b.x, base, b.y),
			Vector3(c.x, base, c.y),
			Vector3.UP,
			SLAB_MATERIAL
		)
		surfaces.add_triangle(
			Vector3(a.x, bottom, a.y),
			Vector3(b.x, bottom, b.y),
			Vector3(c.x, bottom, c.y),
			Vector3.DOWN,
			SLAB_MATERIAL
		)

	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var direction := (b - a).normalized()
		var outward := Vector2(direction.y, -direction.x)
		var normal := Vector3(outward.x, 0.0, outward.y)
		surfaces.add_quad(
			Vector3(a.x, base, a.y),
			Vector3(b.x, base, b.y),
			Vector3(b.x, bottom, b.y),
			Vector3(a.x, bottom, a.y),
			normal,
			SLAB_MATERIAL
		)
