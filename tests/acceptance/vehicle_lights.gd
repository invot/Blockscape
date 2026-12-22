extends SceneTree
## Display each production car from the front and rear, under the same ambient
## light. Night mode uses the real traffic beam budget and switching code.

func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	root.size = Vector2i(1440, 900)
	var library := load("res://systems/roads/VehicleModels.gd") as GDScript
	var traffic: Node3D = load("res://systems/roads/RoadTraffic.gd").new()
	root.add_child(traffic)
	traffic.set_process(false)
	var road := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(105, 105)
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color("505463")
	plane.material = asphalt
	road.mesh = plane
	root.add_child(road)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(5, 14, -24)
	camera.look_at(Vector3(0,0,0))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 18.0
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-48, 27, 0)
	sun.light_energy = 0.42
	sun.shadow_enabled = true
	for i in library.MODELS.size():
		var body: MeshInstance3D = traffic._spawn(i, true)
		traffic._moving.append(body)
		body.position = Vector3((2.5 - i % 6) * 4.1, 0, -5 + 11 * int(i / 6))
		body.rotation.y = 0.0 if i < 6 else PI
	for state in ["parked", "night", "reverse"]:
		if state == "reverse":
			for car in traffic._moving:
				car.rotation.y += PI
		if state != "parked":
			traffic._refresh_lights(true)
			traffic._moving[9].set_instance_shader_parameter(&"braking", 1.0)
		for i in 6:
			await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		if shot.save_png("res://shots/cars_%s.png" % state) != OK:
			quit(1)
			return
	traffic._refresh_lights(false)
	if not traffic._beams.is_empty():
		quit(1)
		return
	traffic.free()
	sun.light_energy = 1.35
	camera.position = Vector3(0, 42, -24)
	camera.look_at(Vector3.ZERO)
	camera.size = 29.0
	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color("858991")
	road.material_override = road_material
	for model in library.MODELS.size():
		for variant in library.COLORS.size() + 1:
			var body := MeshInstance3D.new()
			body.mesh = library.mesh(model)
			library.paint(body, variant)
			body.position = Vector3((5.5 - model) * 3.56, 0, (3 - variant) * 4.39)
			body.rotation.y = deg_to_rad(19.0)
			root.add_child(body)
	for i in 6:
		await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png("res://shots/cars_paints.png") != OK:
		quit(1)
		return
	quit(0)
