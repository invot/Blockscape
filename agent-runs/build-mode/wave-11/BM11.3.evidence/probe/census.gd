extends "res://agent-runs/build-mode/wave-11/BM11.3.evidence/probe/district.gd"
## Who owns the draws of the district view: visible geometry by its place in the tree.


func run() -> void:
	await start_sandbox(true)
	quiet_window()
	camera = main.get_node("%RTSCamera3D")
	await add_community(Rect2(-190, -190, 380, 372), Vector2(12, 20), 160.0)
	lane.registry._bulk_load = true
	for lot in lots():
		if homes.size() < int(arg(1, "300")) and build_on(lot, custom(homes.size())) != null:
			homes.append(lot)
	lane.registry._bulk_load = false
	lane.registry._sync_bake()
	await frames(300)
	camera.set_view(Vector3.ZERO, 20.0, 50.0, 220.0)
	await drawn(60)
	info()
	var eye: Vector3 = camera.global_position
	var rows := {}
	for node: GeometryInstance3D in main.get_node("%World").find_children("*", "GeometryInstance3D", true, false):
		if not node.is_visible_in_tree():
			continue
		var box := node.global_transform * node.get_aabb()
		var away := eye.distance_to(box.get_center())
		if (node.visibility_range_end > 0.0 and away > node.visibility_range_end) or away < node.visibility_range_begin or not camera.is_position_in_frustum(box.get_center()):
			continue
		var mesh: Mesh = (node as MeshInstance3D).mesh if node is MeshInstance3D else (node as MultiMeshInstance3D).multimesh.mesh if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null else null
		var path := str(main.get_node("%World").get_path_to(node)).split("/")
		var words := []
		for word in path.slice(0, -1):
			words.append(RegEx.create_from_string("[0-9@_-]+").sub(word, "#", true))
		var key := "/".join(words) + " " + node.get_class() + " " + RegEx.create_from_string("[0-9@_-]+").sub(path[-1], "#", true).left(24)
		if not rows.has(key):
			rows[key] = [0, 0, 0]
		rows[key][0] += 1
		rows[key][1] += mesh.get_surface_count() if mesh != null else 1
		rows[key][2] += int(node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var keys := rows.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return rows[a][1] > rows[b][1])
	for key: String in keys.slice(0, 40):
		print("RESULT %6d objects %6d surfaces %6d cast | %s" % (rows[key] + [key]))
