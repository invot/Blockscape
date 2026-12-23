extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## The turning circle at the end of a street on a slope, without a path and with one across
## the street. deadend.gd <name>; runs in the tree of any wave (the path only where it exists).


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
	for grade: float in [-0.03, -0.07, 0.07]:
		_slope(grade)
		await frames(40)
		for with_path in [false, true]:
			var plan: Dictionary = network.plan_placement(&"", ground(a.x, a.y), ground(b.x, b.y), RoadProfileLibrary.new(false).get_profile(&"street"), false, 0.0)
			var built := bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan))
			if with_path:
				if not ResourceLoader.exists("res://systems/roads/build_mode/bm5_1_r/PathPlan.gd"):
					CommandStack.undo()
					continue
				var m := (a + b) * 0.5
				var off := way.orthogonal() * 16
				plan = load("res://systems/roads/build_mode/bm5_1_r/PathPlan.gd").call("stroke", network, {"grips": PackedVector2Array([m - off, m + off]), "surface": &"gravel", "width": 1.6, "curved": false})
				built = built and bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan))
			await frames(90)
			for tip: Vector2 in [a, b]:
				var inward := way if tip == a else -way
				var e := tip + inward * 22 + inward.orthogonal() * 2
				var h := TerrainService.get_height_at(e.x, e.y)
				camera.look_at_from_position(Vector3(e.x, h + 2.4, e.y), ground(tip.x, tip.y))
				await frames(50)
				(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg("%s/dead_%s_%.2f_%s_%s.jpg" % [OS.get_environment("BM_OUT"), arg(1, "new"), grade, "path" if with_path else "bare", "a" if tip == a else "b"], 0.85)
			print("INFO grade ", grade, " path ", with_path, " built ", built)
			while CommandStack.get_undo_count() > 0:
				CommandStack.undo()
			await frames(20)
