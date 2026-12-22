class_name BuildingShellBuilder
extends RefCounted
## Turns a blueprint into one ArrayMesh: slabs, wall boxes, the roof and the
## resolved authoring features, one surface per material, centred on the footprint
## centroid so the instance transform means "the middle of the building".
##
## The mesh is shared by every instance of a blueprint (contract: one mesh per
## blueprint type); only the MeshInstance3D transform differs.

const SLAB_THICKNESS := 0.25
const STOCK := preload("res://systems/building_editor/StockArchitecture.gd")
const SLAB_MATERIAL := &"concrete"
const OUTLINE_HEIGHT := 0.06


static func build_mesh(blueprint: BuildingBlueprint, materials: Dictionary = {}) -> ArrayMesh:
	# Block buildings have their own mesher; its sink commits far faster.
	var plan := _block_plan(blueprint)
	if plan != null:
		return BlockMeshBuilder.build(plan, blueprint.footprint_centroid(), materials)
	var surfaces := MeshSurfaceSet.new()
	append_shell(blueprint, surfaces)
	var set := materials if not materials.is_empty() else BuildingMaterials.all()
	if blueprint != null:
		set = STOCK.palette(blueprint.id, set)
	return surfaces.commit(set)



static func append_shell(blueprint: BuildingBlueprint, surfaces: MeshSurfaceSet) -> void:
	if blueprint == null or blueprint.floors.is_empty():
		return
	var origin := blueprint.footprint_centroid()
	var plan := _block_plan(blueprint)
	if plan != null:
		var sink := BlockMeshBuilder.Sink.new()
		BlockMeshBuilder.append(plan, sink, origin)
		sink.pour(surfaces)
		return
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
		STOCK.tower_floor(surfaces, blueprint, i, base, origin)
	if authored:
		ExteriorAssembly.append_authoring_features(blueprint, surfaces, origin)
		ExteriorAssembly.append_authoring_roof(blueprint, surfaces, origin)
	else:
		RoofGenerator.append_roof(blueprint, surfaces, origin)
		if StockBlueprints.DESIGNS.has(blueprint.id) or blueprint.id in [StockBlueprints.SHOP_ID, StockBlueprints.TERRACE_ID]:
			_append_stock_details(blueprint, surfaces, origin)
			STOCK.details(surfaces, blueprint, origin)


static func _block_plan(blueprint: BuildingBlueprint) -> BlockPlan:
	if blueprint == null or blueprint.floors.is_empty() or blueprint.blocks.is_empty():
		return null
	return BlockPlan.from_dict(blueprint.blocks)


## Stock walls are CCW. Build the joinery in each wall's own frame so doors,
## sills, shop canopies and mullions follow the actual openings around corners.
static func _append_stock_details(house: BuildingBlueprint, surfaces: MeshSurfaceSet, origin: Vector2) -> void:
	for level in house.floors.size():
		var floor := house.floors[level]
		var base := house.floor_base_y(level)
		for wall in floor.walls:
			var along := (wall.end_pt - wall.start_pt).normalized()
			var right := Vector3(along.x, 0.0, along.y)
			var out := right.cross(Vector3.DOWN)
			var start := wall.start_pt - origin
			var frame := Transform3D(Basis(right, Vector3.UP, out),
				Vector3(start.x, base, start.y) + out * wall.thickness * 0.5)
			var length := wall.chord_length()
			var light := &"render" if wall.material_id != &"render" else &"trim"
			_ledge(surfaces, frame, length / 2, wall.height - 0.18, length + 0.25, 0.16, 0.09, light)
			for opening in wall.openings:
				var x := float(opening["t"]) * length
				var y := float(opening["sill"])
				var w := float(opening["width"])
				var h := float(opening["height"])
				var door := str(opening["kind"]) == "door"
				var material := &"timber" if door else STOCK.pane_tint(x, length, level)
				_face(surfaces, frame, x, y, w, h, -0.045, material)
				for dx in [-0.5, 0.5]:
					_face(surfaces, frame, x + float(dx) * w, y, 0.14, h, 0.025, light)
				_ledge(surfaces, frame, x, y + h - 0.03, w + 0.24, 0.12, 0.12, light)
				if door:
					_face(surfaces, frame, x, y + h * 0.52, w * 0.7, h * 0.36, 0.005, &"glazing")
					_ledge(surfaces, frame, x, y + h + 0.15, w + 0.65, 0.14, 0.85, &"trim")
				else:
					_face(surfaces, frame, x, y, 0.06, h, 0.01, light)
					_face(surfaces, frame, x, y + h * 0.68, w, 0.065, 0.015, light)
					_ledge(surfaces, frame, x, y - 0.07, w + 0.25, 0.14, 0.18, light)
					if level == 0 and house.use_tag == &"commercial" and house.id not in [&"stock_cafe", &"stock_bakery_shop", &"stock_corner_shop"]:
						_ledge(surfaces, frame, x, y + h + 0.14, w + 0.4, 0.21, 0.8, &"awning")


static func _face(s: MeshSurfaceSet, frame: Transform3D, x: float, y: float, w: float, h: float, z: float, mat: StringName) -> void:
	var a := frame * Vector3(x - w / 2, y, z)
	var b := a + frame.basis.x * w
	s.add_quad(a, b, b + Vector3.UP * h, a + Vector3.UP * h, frame.basis.z, mat)


static func _ledge(s: MeshSurfaceSet, frame: Transform3D, x: float, y: float, w: float, h: float, z: float, mat: StringName) -> void:
	_face(s, frame, x, y, w, h, z, mat)
	var a := frame * Vector3(x - w / 2, y, -0.06)
	var b := a + frame.basis.x * w
	var up := Vector3.UP * h
	var front := frame.basis.z * (z + 0.06)
	s.add_quad(a + up, b + up, b + up + front, a + up + front, Vector3.UP, mat)
	s.add_quad(a, b, b + front, a + front, Vector3.DOWN, mat)
	s.add_quad(a, a + up, a + up + front, a + front, -frame.basis.x, mat)
	s.add_quad(b, b + up, b + up + front, b + front, frame.basis.x, mat)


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
