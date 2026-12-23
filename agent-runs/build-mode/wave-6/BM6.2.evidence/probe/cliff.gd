extends "res://agent-runs/build-mode/wave-4/BM4.5.evidence/probe/ground.gd"
## Every paving across a trench with steep sides, as River and Lake dig it. cliff.gd [tag] [depth]


func run() -> void:
	await begin("meadow")
	var network: RoadNetwork = RoadService.get_network()
	var z := -9.0
	for surface: StringName in [&"brick", &"concrete", &"flagstone", &"gravel"]:
		var plan: Dictionary = PathPlan.stroke(network, {"grips": PackedVector2Array([Vector2(-16, z), Vector2(16, z + 2)]), "surface": surface, "width": 1.6, "curved": false})
		check(bool(plan["ok"]) and CommandStack.commit(RoadCommand.new(network, plan)), "%s %s" % [surface, plan["reason"]])
		z += 5.0
	var canvas: TerrainCanvas = TerrainService.get_canvas()
	var size := canvas.get_resolution()
	var rect := Rect2i(0, 0, size, size)
	var values := canvas.get_height_region(rect)
	var depth := float(arg(2, "2.5"))
	for iz in size:
		for ix in size:
			var at := canvas.pixel_to_world(ix, iz)
			values[iz * size + ix] = 4.0 - depth * (1.0 - smoothstep(4.0, 6.0, absf(at.x + at.y * 0.2)))
	canvas.set_height_region(rect, values)
	print("INFO quad ", canvas.get_quad_spacing())
	await frames(150)
	var camera := Camera3D.new()
	camera.fov = 45
	main.get_node("%WorldViewport").add_child(camera)
	camera.make_current()
	for shot: Array in [["high", Vector3(-9, 11, 13), Vector3(2, 2, -2)], ["wall", Vector3(-1, 5.0, 1), Vector3(6, 2.6, -5)]]:
		camera.look_at_from_position(shot[1], shot[2])
		await frames(60)
		(main.get_node("%WorldViewport") as SubViewport).get_texture().get_image().save_jpg("%s/cliff_%s_%s.jpg" % [OS.get_environment("BM_OUT"), arg(1, "new"), shot[0]], 0.85)
	print("RESULT cliff done")
