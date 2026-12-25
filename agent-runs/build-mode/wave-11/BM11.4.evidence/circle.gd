extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## The turning circle at both ends of a street on slopes, with a round head and with a wide one.
## circle.gd <name>. INFO gap: the largest height difference between slab and street at the seam.


func run() -> void:
	await begin("meadow")
	var network: RoadNetwork = RoadService.get_network()
	var camera := Camera3D.new()
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var a := Vector2(-22.1727, -55.60332)
	var b := Vector2(39.25808, -22.04353)
	var way := (b - a).normalized()
	for grade: float in [0.0, 0.03, 0.07, 0.15]:
		_slope(grade)
		await frames(40)
		for head: float in [0.0, 13.0]:
			var plan: Dictionary = network.plan_placement(&"", ground(a.x, a.y), ground(b.x, b.y), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
			var built := bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan))
			var nodes: Array[RoadNode] = []
			for node: RoadNode in network.get_nodes():
				if node.get_position_2d().distance_to(a) < 0.5 or node.get_position_2d().distance_to(b) < 0.5:
					node.turnaround_m = head
					nodes.append(node)
			var roads: Node = main.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is RoadRoot)[0]
			roads.call("_rebuild")
			await frames(60)
			for node in nodes:
				var tip := node.get_position_2d()
				var uphill := tip.distance_to(a) < 0.5
				var inward := way if uphill else -way
				var e := tip + inward * (26 if head > 0 else 20) + inward.orthogonal() * 2
				camera.look_at_from_position(Vector3(e.x, TerrainService.get_height_at(e.x, e.y) + 2.4, e.y), ground(tip.x, tip.y))
				await frames(40)
				var file := "%s/circle_%s_%.2f_%d_%s.jpg" % [OS.get_environment("BM_OUT"), arg(1, "new"), grade, int(head), "a" if uphill else "b"]
				(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg(file, 0.85)
				print("INFO grade %.2f head %d end %s built %s gap %.3f" % [grade, int(head), "a" if uphill else "b", built, _gap(roads, node)])
			while CommandStack.get_undo_count() > 0:
				CommandStack.undo()
			await frames(20)


## The street's first drawn asphalt vertices against the slab's surface under or beside them.
func _gap(roads: Node, node: RoadNode) -> float:
	var slab: MeshInstance3D = roads.find_children("junction_%s" % node.id, "", true, false)[0]
	var segment := RoadService.get_network().get_segment(node.segment_ids[0])
	var street: MeshInstance3D = roads.get("_segment_instances")[segment.id]
	var worst := 0.0
	var tip := node.get_position_2d()
	var near := INF
	var verts: PackedVector3Array = street.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v in verts:
		near = minf(near, Vector2(v.x, v.z).distance_to(tip))
	var faces := slab.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = faces[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = faces[Mesh.ARRAY_INDEX]
	var seen := 0
	for v in verts:
		if Vector2(v.x, v.z).distance_to(tip) > near + 0.3:
			continue
		for i in range(0, index.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(v + Vector3.UP * 20, Vector3.DOWN, points[index[i]], points[index[i + 1]], points[index[i + 2]])
			if hit != null:
				seen += 1
				worst = maxf(worst, absf((hit as Vector3).y - v.y))
				break
	return worst if seen > 0 else -1.0
