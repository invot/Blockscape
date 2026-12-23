extends SceneTree
## BM4.2 viewer (needs a window). From the root:
##   godot --path . --resolution 1280x720 -s res://assets/build_mode/bm4_2_a/render_plants.gd -- <out dir> [view ...]
## Views: lawn, meadow, shrubs, trees, lods, far, dusk, wind. Same sun and
## environment as the district. Saves one picture a view and closes itself.

const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")

var _stage: Node3D
var _camera: Camera3D
var _sun: DirectionalLight3D
var _air: Environment
var _out := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[0]
	var views := args.slice(1) if args.size() > 1 else PackedStringArray(["lawn", "meadow", "shrubs", "trees", "lods", "far", "dusk", "wind"])
	_build()
	await _frames(20)
	for view in views:
		for child in _stage.get_children():
			child.free()
		await call("_" + view)
	quit(0)


func _build() -> void:
	_air = Environment.new()
	_air.background_mode = Environment.BG_COLOR
	_air.background_color = Color(0.58, 0.67, 0.76)
	_air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_air.ambient_light_color = Color(0.72, 0.78, 0.84)
	_air.ambient_light_energy = 0.7
	_air.ssao_enabled = true
	_air.ssao_radius = 1.5
	_air.ssao_intensity = 1.2
	var world := WorldEnvironment.new()
	world.environment = _air
	root.add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -35, 0)
	_sun.light_color = Color(1, 0.97, 0.92)
	_sun.light_energy = 1.15
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 300.0
	root.add_child(_sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	var turf := StandardMaterial3D.new()
	turf.albedo_color = Color("5c7644")
	turf.roughness = 0.95
	plane.material = turf
	ground.mesh = plane
	root.add_child(ground)
	_stage = Node3D.new()
	root.add_child(_stage)
	_camera = Camera3D.new()
	_camera.far = 1500
	_camera.fov = 45
	root.add_child(_camera)
	_camera.make_current()


func _frames(count: int) -> void:
	for i in count:
		await process_frame
	await RenderingServer.frame_post_draw


func _shot(name: String) -> void:
	await _frames(12)
	root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("saved ", name)


func _put(mesh: Mesh, at: Vector3, size := 1.0, yaw := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.scale = Vector3.ONE * size
	node.rotation.y = yaw
	_stage.add_child(node)
	return node


func _row(ids: Array, z: float, step: float, lod := 0) -> void:
	var spots := []
	for id: StringName in ids:
		for v in Plants.variants(id):
			spots.append([id, v])
	for i in spots.size():
		_put(Plants.mesh(spots[i][0], spots[i][1], lod), Vector3((i - (spots.size() - 1) * 0.5) * step, 0, z))


func _look(from: Vector3, to: Vector3) -> void:
	_camera.look_at_from_position(from, to)


func _lawn() -> void:
	for lod in 2:
		_stage.position = Vector3.ZERO
		_row([&"lawn", &"tuft"], -0.9, 0.8, lod)
		_row([&"clover", &"lawn_daisy", &"weed"], 0.35, 0.62, lod)
		_look(Vector3(0, 1.6, 3.1), Vector3(0, 0.0, -0.2))
		await _shot("lawn_lod%d" % lod)
		for child in _stage.get_children():
			child.free()


func _meadow() -> void:
	for lod in 2:
		_row([&"grass", &"meadow", &"wildflower"], -1.8, 1.05, lod)
		_row([&"daisy", &"lupine", &"fern", &"ornamental"], 0.4, 0.95, lod)
		_look(Vector3(0, 2.6, 4.9), Vector3(0, 0.25, -0.5))
		await _shot("meadow_lod%d" % lod)
		for child in _stage.get_children():
			child.free()


func _shrubs() -> void:
	for lod in 2:
		_row([&"hedge", &"rose", &"shrub"], -2.2 * lod, 2.0, lod)
	_look(Vector3(0, 2.2, 7.2), Vector3(0, 0.4, -1.0))
	await _shot("shrubs")


func _trees() -> void:
	_row(Plants.ids(&"tree"), 0.0, 5.4)
	_look(Vector3(0, 5.5, 34), Vector3(0, 3.4, 0))
	await _shot("trees")


## Each tree as near, middle and far mesh, seen from one distance.
func _lods() -> void:
	for lod in 3:
		_row(Plants.ids(&"tree"), -8.0 * lod, 5.4, lod)
	_look(Vector3(0, 13, 32), Vector3(0, 1.5, -7))
	await _shot("trees_lods")


func _far() -> void:
	var ids := Plants.ids(&"tree")
	for distance: float in [15.0, 60.0, 180.0]:
		var lod := 0 if distance < 40 else 1 if distance < 130 else 2
		for i in 40:
			var at := Vector3((i % 8 - 3.5) * 6.2 + sin(i * 7.0), 0, -floorf(i / 8.0) * 6.0 + cos(i * 5.0))
			_put(Plants.mesh(ids[(i * 5) % 8], 0, lod), at, 0.85 + 0.3 * fposmod(i * 0.37, 1.0), i * 2.1)
		_look(Vector3(0, 2.0 + distance * 0.35, distance), Vector3(0, 3, -10))
		await _shot("stand_%dm" % distance)
		for child in _stage.get_children():
			child.free()


func _dusk() -> void:
	_sun.rotation_degrees = Vector3(-12, -60, 0)
	_sun.light_color = Color(1, 0.66, 0.42)
	_sun.light_energy = 0.7
	_air.background_color = Color(0.42, 0.36, 0.44)
	_air.ambient_light_color = Color(0.45, 0.46, 0.62)
	_air.ambient_light_energy = 0.5
	_row([&"oak", &"apple", &"fir"], -4.0, 6.0)
	_row([&"hedge", &"rose", &"shrub"], -0.5, 2.2)
	_row([&"meadow", &"wildflower", &"fern", &"ornamental"], 2.2, 1.0)
	_look(Vector3(0, 1.7, 9.5), Vector3(0, 1.4, 0))
	await _shot("dusk")
	_sun.rotation_degrees = Vector3(-55, -35, 0)
	_sun.light_color = Color(1, 0.97, 0.92)
	_sun.light_energy = 1.15
	_air.background_color = Color(0.58, 0.67, 0.76)
	_air.ambient_light_color = Color(0.72, 0.78, 0.84)
	_air.ambient_light_energy = 0.7


## A gust crossing grass and trees with nothing else running. The pictures are one
## second apart; the printed shares are pixels that changed near roots and near tips.
func _wind() -> void:
	_row([&"oak", &"fir", &"apple"], -7.0, 7.0)
	for i in 160:
		var at := Vector3((i % 20 - 9.5) * 0.5, 0, -floorf(i / 20.0) * 0.55 + 1.5)
		_put(Plants.mesh([&"meadow", &"grass", &"wildflower", &"meadow"][i % 4], i % 3), at, 0.9 + 0.2 * fposmod(i * 0.37, 1.0), i * 2.4)
	_look(Vector3(0, 1.5, 6.0), Vector3(0, 1.6, -3))
	for i in 3:
		await _frames(60)
		await _shot("wind_%d" % i)
	for child in _stage.get_children():
		child.free()
	_put(Plants.mesh(&"oak"), Vector3.ZERO)
	_look(Vector3(0, 3.6, 11), Vector3(0, 3.6, 0))
	await _frames(10)
	var last := root.get_texture().get_image()
	var roots := 0
	var tips := 0
	for i in 8:
		await _frames(15)
		var now := root.get_texture().get_image()
		for y in range(0, now.get_height(), 2):
			for x in range(0, now.get_width(), 2):
				var change := absf(now.get_pixel(x, y).get_luminance() - last.get_pixel(x, y).get_luminance())
				if change > 0.04:
					var point := _camera.project_position(Vector2(x, y), 11.0)
					if point.y < 0.35 and absf(point.x) < 0.7:
						roots += 1
					elif point.y > 2.5:
						tips += 1
		last = now
	print("saved motion: changed pixels at the root %d, in the crown %d" % [roots, tips])
