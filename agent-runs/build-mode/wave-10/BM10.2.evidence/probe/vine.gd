extends "res://agent-runs/build-mode/wave-8/BM8.2.evidence/probe/walls.gd"
## Free ends of ivy, wisteria and grape on an overhanging frame at four moments of one gust.


func run() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("9fc1dd")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("cfdcec")
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 35, 0)
	add_child(sun)
	add_child(cam)
	cam.current = true
	solid(Vector3(8, 3, 0.2), Vector3(0, 1.5, -0.1), Color("b98a70"))
	var x := -1.5
	for kind: String in ["ivy", "wisteria", "grape"]:
		for level in 2:
			var one := MeshInstance3D.new()
			one.mesh = Library.mesh(StringName(kind), &"hang", 0, 1, 0)
			one.material_override = Library.material(StringName(kind)) if level == 1 else ClimberMesher.loose_material(Library.material(StringName(kind)))
			one.position = Vector3(x, 1.9, 0.02)
			one.scale = Vector3.ONE * 1.3
			add_child(one)
			x += 0.55
	cam.look_at_from_position(Vector3(0, 1.6, 2.3), Vector3(0, 1.6, 0))
	var wind := ServiceLocator.get_service(&"environment") as EnvironmentService
	wind.set_process(false)
	var sheet := Image.create(1280, 1440, false, Image.FORMAT_RGB8)
	for i in 4:
		wind._phase = Vector4(PI * 0.5 + i * PI * 0.5, i * 1.2, i * 1.6, i * 2.0)
		wind.advance(0.0)
		for k in 5:
			await RenderingServer.frame_post_draw
		var image := get_tree().root.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		image.resize(1280, 720)
		sheet.blit_rect(image, Rect2i(0, 180, 1280, 360), Vector2i(0, i * 360))
	sheet.save_jpg("%s/vine.jpg" % OS.get_environment("BM_OUT"), 0.85)
	print("RESULT finished")
	get_tree().quit()
