extends "res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/common.gd"
## Turning circles and junctions of a community: plants and garden pieces on the paving, pictures.


func run() -> void:
	await start_sandbox()
	(ServiceLocator.get_service(&"environment") as EnvironmentService).set_quality(&"high")
	var plants: LandscapePlants = main.find_children("LandscapePlants", "", true, false)[0]
	await add_community(Rect2(-120, 60, 240, 100), Vector2(18, 28))
	var bare := cottage()
	bare.decor.clear() # design decor on paving is Wave 5's
	var heads: Array[RoadNode] = []
	for node in RoadService.get_nodes():
		if node.turnaround_m > 0.0:
			heads.append(node)
	var at := heads[0].get_position_2d()
	var near := lots()
	near.sort_custom(func(a: ZoneParcel, b: ZoneParcel) -> bool: return a.get_centroid().distance_to(at) < b.get_centroid().distance_to(at))
	for lot in near.slice(0, 4):
		build_on(lot, bare)
	await frames(240)
	var map := TerrainService.get_canvas().protection
	var gardens: Node = main.find_children("LotGardens", "", true, false)[0]
	var on := {}
	var total := 0
	for batch: Dictionary in (gardens.get("_placed") as Dictionary).values():
		for pose: Transform3D in batch["transforms"]:
			total += 1
			if map.is_paved(Vector2(pose.origin.x, pose.origin.z)):
				on[batch["kind"]] = int(on.get(batch["kind"], 0)) + 1
	print("RESULT garden pieces %d, on paving %s, turning circles %d" % [total, on, heads.size()])
	var camera := Camera3D.new()
	camera.far = 2000
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	for node in main.find_children("*", "ZoneOverlayMesh", true, false) + main.find_children("*", "CommunityOverlay", true, false) + main.find_children("HUDRoot", "", true, false):
		node.visible = false
	for view: Array in [["circle_above", Vector3(18, 15, 18)], ["circle_eye", Vector3(-11, 1.7, 9)]]:
		var h := TerrainService.get_height_at(at.x, at.y)
		camera.look_at_from_position(Vector3(at.x, h, at.y) + view[1], Vector3(at.x, h, at.y))
		await frames(60)
		while not plants.cover.is_settled():
			await frames(1)
		await frames(40)
		await shot(view[0])
	for node in RoadService.get_nodes():
		if node.segment_ids.size() >= 3:
			var p := node.position
			camera.look_at_from_position(p + Vector3(14, 11, 14), p)
			await frames(120)
			await shot("junction")
			break
