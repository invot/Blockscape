extends "res://agent-runs/build-mode/wave-6/BM6.1.evidence/probe/shapes.gd"
## All ten styles: arch, double doors with steps, door with a ramp; at the back joined
## windows, a garden door and a dormer. From the builder's distance and at eye level. ten.gd

func run() -> void:
	stage = Node3D.new()
	get_tree().root.add_child(stage)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 150, 0)
	sun.shadow_enabled = true
	stage.add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.72, 0.82, 0.92)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.8, 0.85, 0.95)
	world.environment.ambient_light_energy = 0.6
	stage.add_child(world)
	var lawn := MeshInstance3D.new()
	lawn.name = "Lawn"
	lawn.mesh = PlaneMesh.new()
	(lawn.mesh as PlaneMesh).size = Vector2(400, 400)
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.36, 0.5, 0.25)
	lawn.material_override = green
	stage.add_child(lawn)
	lawn.position.y = -0.5
	camera = Camera3D.new()
	camera.fov = 45
	stage.add_child(camera)
	camera.make_current()
	for family: StringName in [&"cottage", &"suburban", &"craftsman", &"victorian", &"brick", &"contemporary", &"urban", &"commercial", &"industrial", &"civic"]:
		sun.rotation_degrees = Vector3(-42, 150, 0)
		for k in 3:
			var plan := house(family, 2)
			path(plan, 8.4, [1.3, 2.4, 3.4][k], 0.5, k == 0)
			put(plan, Vector3(k * -15.0, 0, 0))
		await look(Vector3(-9, 6.0, -26.0), Vector3(-9, 2.0, 0), "ten_%s_front" % family)
		await look(Vector3(-3.0, 1.2, -6.5), Vector3(-7.0, 1.2, 0), "ten_%s_eye" % family)
		await look(Vector3(-22.6, 1.2, -5.0), Vector3(-21.6, 1.5, 0), "ten_%s_arch" % family)
		clear()
		sun.rotation_degrees = Vector3(-42, -30, 0)
		var plan := house(family, 2, Vector2(14.4, 7.2))
		for level in 2:
			var row := bays(plan, level, 2)
			for key in row.slice(1, 6):
				Choices.choose(plan, &"detail", "window", BuildDetail.CUSTOM, {"scope": &"surface", "part": 1, "surface": plan.place_of(Vector3i(key.x, key.y, key.z), 2)})
			act(plan, row[1], &"join_windows", {"count": 2 if level == 0 else 3})
			if level == 0 and row.size() > 4:
				act(plan, row[4], &"lower_opening")
		act(plan, bays(plan, 1, 2)[4], &"add_dormer")
		put(plan, Vector3.ZERO)
		await look(Vector3(11.0, 6.0, 24.0), Vector3(7.0, 3.0, 7.0), "ten_%s_back" % family)
		await look(Vector3(3.0, 2.2, 14.5), Vector3(3.6, 3.4, 7.0), "ten_%s_joined" % family)
		clear()
	print("RESULT ten done")
