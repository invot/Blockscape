extends "res://tests/TestCase.gd"
## Sidewalks never run across a road, however close two junctions sit.


func test_clipping_keeps_only_what_is_off_the_asphalt() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_normal(Vector3.UP)
	for point: Vector2 in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 2), Vector2(0, 0), Vector2(4, 2), Vector2(0, 2)]:
		tool.add_vertex(Vector3(point.x, 0.0, point.y))
	var mesh := tool.commit()
	mesh.surface_set_name(0, "sidewalk")
	var mask := RoadAsphaltMask.new()
	mask.add(PackedVector2Array([Vector2(2, -1), Vector2(5, -1), Vector2(5, 3), Vector2(2, 3)]), 0.0, &"other")
	var clipped := mask.clip_mesh(mesh, ["sidewalk"], [&"self"])
	check_eq(clipped.get_surface_count(), 1, "the surface survives")
	check_eq(clipped.surface_get_name(0), "sidewalk", "and keeps its name")
	check_almost(_area(clipped), 2.0 * (2.0 + RoadAsphaltMask.INSET_M), 0.01, "the covered half is gone")
	check_eq(mask.clip_mesh(mesh, ["sidewalk"], [&"other"]), mesh, "own asphalt never cuts")


func test_close_junctions_leave_no_sidewalk_on_a_road() -> void:
	var packed := load("res://systems/roads/RoadRoot.tscn") as PackedScene
	var root := packed.instantiate() as RoadRoot
	get_tree_root().add_child(root)
	var network := root.get_node("%RoadNetwork") as RoadNetwork
	network.clear()
	var profile := root.library.get_profile(&"street")
	for pair: Array in [[Vector3(-40, 0, 0), Vector3(40, 0, 0)], [Vector3(0, 0, -40), Vector3(0, 0, -3)],
			[Vector3(-38, 0, 30), Vector3(30, 0, -36)]]:
		var plan := network.plan_placement(&"", pair[0], pair[1], profile, false, 0.0, &"")
		check_true(plan["ok"], "the road is accepted")
		if plan["ok"]:
			network.apply_plan(plan)
	var on_road := 0
	var checked := 0
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (child as MeshInstance3D).mesh as ArrayMesh
		if mesh == null:
			continue
		for index in mesh.get_surface_count():
			if mesh.surface_get_name(index) != "sidewalk":
				continue
			for centre: Vector2 in _centres(mesh, index):
				checked += 1
				for segment in network.get_segments():
					var half := RoadIntersectionBuilder.curb_half(segment.profile) - 0.1
					var from := segment.get_start_position()
					var to := segment.get_end_position()
					var a := Vector2(from.x, from.z)
					var b := Vector2(to.x, to.z)
					var along := b - a
					var t := (centre - a).dot(along) / along.length_squared()
					if t > 0.0 and t < 1.0 and centre.distance_to(a + along * t) < half:
						on_road += 1
						break
	check_true(checked > 100, "the sidewalks were examined")
	check_eq(on_road, 0, "no sidewalk triangle lies on a carriageway")
	network.clear()
	if RoadService.get_network() == network:
		RoadService.set_network(null)
	root.get_parent().remove_child(root)
	root.free()


## Centres of the flat triangles of one surface.
func _centres(mesh: ArrayMesh, index: int) -> PackedVector2Array:
	var arrays := mesh.surface_get_arrays(index)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		order = arrays[Mesh.ARRAY_INDEX]
	if order.is_empty():
		for i in vertices.size():
			order.append(i)
	var out := PackedVector2Array()
	for i in range(0, order.size() - 2, 3):
		var a := Vector2(vertices[order[i]].x, vertices[order[i]].z)
		var b := Vector2(vertices[order[i + 1]].x, vertices[order[i + 1]].z)
		var c := Vector2(vertices[order[i + 2]].x, vertices[order[i + 2]].z)
		if absf((b - a).cross(c - a)) > 0.01:
			out.append((a + b + c) / 3.0)
	return out


func _area(mesh: ArrayMesh) -> float:
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var order := PackedInt32Array()
	if mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] != null:
		order = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	if order.is_empty():
		for i in vertices.size():
			order.append(i)
	var total := 0.0
	for i in range(0, order.size() - 2, 3):
		total += (vertices[order[i + 1]] - vertices[order[i]]).cross(
			vertices[order[i + 2]] - vertices[order[i]]).length() * 0.5
	return total
