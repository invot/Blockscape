extends SceneTree
## BM5.3: how much today's road maps shimmer. Draws asphalt, sidewalk and brick strips with
## the road materials, creeps the camera 2 cm a frame and reports the mean change per pixel.
##   godot --path . -s res://assets/build_mode/bm5_3_a/measure_shimmer.gd -- <out dir> <tag>

const VIEWS := {"eye": [1.7, 4.0], "district": [28.0, 45.0]}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if not args.is_empty() else "user://bm5_3"
	var tag := args[1] if args.size() > 1 else "now"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	await process_frame
	# Loaded here: it names autoloads, which exist only once the tree is up.
	var roads: Node3D = (load("res://systems/roads/RoadRoot.gd") as GDScript).new()
	roads.set("_shader", load("res://systems/roads/road_surface.gdshader"))
	var strips: Array = [
		roads.call("_new_asphalt_shader"), roads.call("_ensure_sidewalk"), roads.call("_ensure_walkway"),
	]
	for i in strips.size():
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(4.0, 160.0)
		mesh.material = strips[i]
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.position = Vector3((i - 1) * 4.2, 0.0, -70.0)
		root.add_child(node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 40.0, 0.0)
	root.add_child(sun)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.68, 0.79, 0.9)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.66, 0.72, 0.84)
	world.environment.ambient_light_energy = 0.5
	root.add_child(world)
	var camera := Camera3D.new()
	camera.fov = 55.0
	root.add_child(camera)
	camera.current = true
	for view: String in VIEWS:
		var height: float = VIEWS[view][0]
		var back: float = VIEWS[view][1]
		var previous: Image = null
		var total := 0.0
		for step in 9:
			camera.look_at_from_position(Vector3(0.0, height, back - step * 0.02), Vector3(0.0, 0.0, -12.0))
			for i in 3:
				await process_frame
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			image.convert(Image.FORMAT_RGB8)
			if previous != null:
				total += _difference(previous, image)
			else:
				image.save_png(out_dir.path_join("shimmer_%s_%s.png" % [view, tag]))
			previous = image
		print("shimmer %s %s: %.3f of 255 per pixel per 2 cm step" % [tag, view, total / 8.0])
	roads.free()
	quit(0)


func _difference(a: Image, b: Image) -> float:
	var x := a.get_data()
	var y := b.get_data()
	var sum := 0
	for i in x.size():
		sum += absi(x[i] - y[i])
	return float(sum) / float(x.size())
