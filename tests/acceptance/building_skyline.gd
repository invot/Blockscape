extends SceneTree
## Visual smoke for the stepped tower and its smaller neighbours.
## Run with the pinned engine, --path . -s res://tests/acceptance/building_skyline.gd.

func _initialize() -> void:
	_render.call_deferred()


func _render() -> void:
	var city := Node3D.new()
	root.add_child(city)
	root.size = Vector2i(1260, 880)
	root.msaa_3d = Viewport.MSAA_4X
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-46, -133, 0)
	light.shadow_enabled = true
	light.light_energy = 1.35
	city.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("adc8d7")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("cfdae8")
	env.environment.ambient_light_energy = 0.78
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	city.add_child(env)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("97a785")
	ground.material_override = mat
	city.add_child(ground)
	var camera := Camera3D.new()
	city.add_child(camera)
	camera.current = true
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var buildings := [
		[&"stock_highstreet_tower", 0, 0], [&"stock_office_tower", -34, 5],
		[&"stock_penthouse", 31, 6], [&"stock_marina_apartments", -32, -21],
		[&"stock_craftsman", 0, -27], [&"stock_bakery_shop", 15, -27],
		[&"stock_villa", -17, -43], [&"stock_station", 4, -47],
		[&"stock_apartments", 31, -22],
	]
	var builder := load("res://systems/building_editor/BuildingShellBuilder.gd")
	var library := load("res://systems/building_editor/BlueprintLibrary.gd")
	for row in buildings:
		var item := MeshInstance3D.new()
		item.mesh = builder.build_mesh(library.load_blueprint(row[0]))
		if item.mesh == null:
			quit(1)
			return
		item.position = Vector3(row[1], 0, row[2])
		city.add_child(item)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shots"))
	var views := [
		["skyline", Vector3(0, 28, 0), Vector3(-56, 43, -106), 89.0],
		["streetscape", Vector3(0, 6, -32), Vector3(-24, 22, -48), 35.0],
		["crown", Vector3(0, 55, 0), Vector3(30, 33, -48), 38.0],
	]
	for view in views:
		camera.size = float(view[3])
		camera.position = view[1] + view[2]
		camera.look_at(view[1], Vector3.UP)
		for frame in 3:
			await RenderingServer.frame_post_draw
		var result := root.get_texture().get_image().save_png("res://shots/architecture_%s.png" % view[0])
		if result != OK:
			quit(1)
			return
	quit(0)
