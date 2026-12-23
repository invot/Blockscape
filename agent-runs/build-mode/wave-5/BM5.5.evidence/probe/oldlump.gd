extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## An old footpath on a slope, then a street over it. Runs in the tree of any wave (TREE=).


func run() -> void:
	await begin("meadow")
	_slope(0.06)
	await frames(40)
	var network := RoadService.get_network() if RoadService.has_method("get_network") else null
	for row: Array in [[Vector2(-20, -50), Vector2(20, -52), &"walkway"], [Vector2(0, -85), Vector2(3, -20), &"street"]]:
		var plan: Dictionary = network.plan_placement(&"", ground(row[0].x, row[0].y), ground(row[1].x, row[1].y), RoadProfileLibrary.new(false).get_profile(row[2]), false, 0.0)
		print("INFO ", row[2], " ", plan["ok"], " ", CommandStack.commit(RoadCommand.new(network, plan)))
	await frames(120)
	var camera := Camera3D.new()
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	var h := TerrainService.get_height_at(10, -66)
	camera.look_at_from_position(Vector3(10, h + 2.2, -66), ground(1.5, -52))
	await frames(80)
	(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg(OS.get_environment("BM_OUT") + "/oldlump_%s.jpg" % arg(1, "new"), 0.8)
