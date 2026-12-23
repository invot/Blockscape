extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## Four surfaces that meet a sidewalk standing 0.24 m above the lawn. raised.gd


func run() -> void:
	await begin("meadow")
	var network: RoadNetwork = RoadService.get_network()
	var plans := load("res://systems/roads/build_mode/bm5_1_r/PathPlan.gd")
	var plan: Dictionary = network.plan_placement(&"", ground(-40, 0), ground(40, 0), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
	check(bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan)), "street")
	var half := RoadProfileLibrary.new(false).get_profile(&"street").get_total_width() * 0.5
	var x := -9.0
	for surface: StringName in [&"gravel", &"dirt", &"brick", &"concrete"]:
		plan = plans.call("stroke", network, {"grips": PackedVector2Array([Vector2(x, 0), Vector2(x + 1.0, half + 14)]), "surface": surface, "width": 1.6, "curved": false})
		check(bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan)), "%s %s" % [surface, plan["reason"]])
		x += 6.0
	await frames(90)
	x = -9.0
	for surface: StringName in [&"gravel", &"dirt", &"brick", &"concrete"]:
		var tops := []
		for d: float in [-0.3, -0.05, 0.05, 0.2, 0.5, 1.0, 1.5, 2.0, 3.0, 5.0]:
			var p := Vector2(x + (half + d) / (half + 14.0), half + d)
			tops.append(snappedf(TerrainService.get_height_at(p.x, p.y), 0.001))
		print("INFO grade ", surface, " ", tops)
		x += 6.0
	var camera := Camera3D.new()
	camera.fov = 40
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	for shot: Array in [["all", Vector3(1, 7, half + 16), Vector3(1, 0, half)], ["gravel", Vector3(-6.2, 1.5, half + 4.5), Vector3(-8.5, 0.1, half)], ["dirt", Vector3(-0.2, 1.5, half + 4.5), Vector3(-2.5, 0.1, half)]]:
		camera.look_at_from_position(shot[1], shot[2])
		await frames(60)
		(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg("%s/raised_%s.jpg" % [OS.get_environment("BM_OUT"), shot[0]], 0.85)
	print("RESULT raised done")
