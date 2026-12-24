extends SceneTree
## BM9.2 viewer. Windowed; renders every item, each collection on a small and a large
## facade, the far level, and the same items builder-style against one batch, then quits:
##   godot --path . -s res://assets/build_mode/bm9_2_a/render_decor.gd -- <out dir>
## Also prints the measured table of the interface file. With `district --dev` after the
## folder it shows three fronts in the running game instead.

const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
const SIZE := Vector2i(1280, 720)

var _out := "user://"
var _world: Node3D
var _camera: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_out = args[0].path_join("")
	print("| id | size m | tris near / far | cents |")
	for id in Decor.ids():
		var size := Decor.box(id).size
		print("| %s | %.2f x %.2f x %.2f | %d / %d | %d |" % [id, size.x, size.y, size.z, Decor.info(id).tris,
			Decor.mesh(id, 1).surface_get_array_index_len(0) / 3, Decor.info(id).cents])
	if "district" in args:
		_district.call_deferred()
	else:
		_run.call_deferred()


## The same items in the running game, with its sky, light, tone mapping and glow.
func _district() -> void:
	root.size = Vector2i(1280, 720)
	var main: Node = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	_world = Node3D.new()
	main.world_viewport.add_child(_world)
	var terrain: Node = root.get_node("TerrainService")
	var ground := -100.0
	for x in range(-21, 22):
		for z in range(-1, 6):
			ground = maxf(ground, terrain.get_drawn_height_at(x, z))
	print("forecourt height ", ground)
	var views := [["cottage", 0.0], ["cafe", 14.0], ["shop", -14.0]]
	for view: Array in views:
		var origin := Vector3(view[1] - 6.0, ground + 0.05, 0.0)
		_block(origin + Vector3(6, 3, -0.15), Vector3(12, 6, 0.3), "e8dcc4")
		# A level forecourt: the meadow is not flat.
		_block(origin + Vector3(6, -0.55, 2.0), Vector3(13, 1.1, 4.4), "a9a59d")
		var windows: Array = []
		for x: float in [0.9, 3.1, 7.9, 10.1]:
			windows.append(Rect2(x, 0.95, 1.0, 1.2))
		var door := Rect2(5.45, 0.0, 1.1, 2.15)
		for hole: Rect2 in windows + [door]:
			_block(origin + Vector3(hole.get_center().x, hole.get_center().y, 0.004), Vector3(hole.size.x, hole.size.y, 0.008), "4d6675")
		for row in Decor.arrange(view[0], {"width": 12.0, "height": 6.0, "door": door, "windows": windows}):
			_item(row.id, origin + row.position, Decor.collection(view[0]).colours, row.scale, row.text)
	for shot: Array in [["district_near", Vector3(0, 1.5, 0.5), 12.0, 16.0, 3.5],
			["district_street", Vector3(0, 1.5, 0.5), -14.0, 30.0, 14.0],
			["district_far", Vector3(0, 0.0, 0.0), 24.0, 45.0, 45.0]]:
		main.camera.set_view(shot[1], shot[2], shot[3], shot[4])
		for i in 20:
			await RenderingServer.frame_post_draw
		main.world_viewport.get_texture().get_image().save_jpg(_out + shot[0] + ".jpg", 0.82)
	quit(0)


func _run() -> void:
	DisplayServer.window_set_size(SIZE)
	root.size = SIZE
	root.msaa_3d = Viewport.MSAA_4X
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -28, 0)
	light.light_energy = 0.85
	light.shadow_enabled = true
	root.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("b8cbdc")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("c4ccd8")
	environment.environment.ambient_light_energy = 0.4
	environment.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(environment)
	_camera = Camera3D.new()
	_camera.fov = 32.0
	root.add_child(_camera)

	for level in 2:
		_catalogue(level)
		await _shot("items_%s.jpg" % ["near", "far"][level], Vector3(0, 8.5, 17.0), Vector3(0, 0.6, 0.2))
	for set_id in Decor.collections():
		for large in [false, true]:
			_facade(set_id, large)
			var width := 12.0 if large else 5.0
			await _shot("%s_%s.jpg" % [set_id, "large" if large else "small"],
				Vector3(width * 0.28, 3.2 if large else 2.4, 19.0 if large else 10.0), Vector3(0, 2.3 if large else 1.4, 0.4))
	_batches()
	await _shot("batch_vs_builder.jpg", Vector3(0, 4.2, 13.0), Vector3(0, 0.4, 0))
	quit(0)


func _reset() -> void:
	if _world != null:
		_world.queue_free()
	_world = Node3D.new()
	root.add_child(_world)


func _block(centre: Vector3, size: Vector3, colour: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(colour)
	material.roughness = 0.9
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = centre
	_world.add_child(node)


func _item(id: StringName, at: Vector3, colours := {}, scale := Vector3.ONE, text := "", level := 0) -> void:
	var node := MeshInstance3D.new()
	node.mesh = Decor.mesh(id, level, text)
	node.material_override = Decor.material(id, colours)
	node.position = at
	node.scale = scale
	_world.add_child(node)


func _catalogue(level: int) -> void:
	_reset()
	_block(Vector3(0, -0.1, 0), Vector3(30, 0.2, 16), "cfcbc2")
	var ids := Decor.ids()
	for i in ids.size():
		var box := Decor.box(ids[i])
		var at := Vector3((i % 8 - 3.5) * 2.7, -box.position.y, (i / 8 - 2) * 2.6)
		if Decor.info(ids[i]).mount != &"ground" and Decor.info(ids[i]).mount != &"roof":
			at.y += 0.25
		var scale := Vector3(1.0, 0.5 if ids[i] == &"downpipe" else 1.0, 1.0)
		_item(ids[i], Vector3(at.x - box.get_center().x, at.y * scale.y, at.z), {}, scale, "", level)


func _facade(set_id: StringName, large: bool) -> void:
	_reset()
	var width := 12.0 if large else 5.0
	var height := 6.0 if large else 3.2
	var door := Rect2(width * 0.5 - 0.55, 0.0, 1.1, 2.15)
	var windows: Array = []
	if large:
		for x: float in [0.9, 3.1, 7.9, 10.1]:
			windows.append(Rect2(x, 0.95, 1.0, 1.2))
		for x: float in [0.9, 3.1, 5.5, 7.9, 10.1]:
			windows.append(Rect2(x, 3.9, 1.0, 1.2))
	else:
		windows = [Rect2(0.55, 0.95, 0.9, 1.1), Rect2(3.55, 0.95, 0.9, 1.1)]
	var origin := Vector3(-width * 0.5, 0, 0)
	var walls := {&"cottage": "e8dcc4", &"apartment": "c9a58a", &"shop": "dcd3c0", &"cafe": "e6c9a0", &"office": "a9b4bc", &"industrial": "b9b7ae"}
	_block(Vector3(0, height * 0.5, -0.15), Vector3(width, height, 0.3), walls[set_id])
	_block(Vector3(0, -0.1, 2.0), Vector3(width + 4.0, 0.2, 5.0), "a9a59d")
	for hole: Rect2 in windows:
		_block(origin + Vector3(hole.get_center().x, hole.get_center().y, 0.004), Vector3(hole.size.x, hole.size.y, 0.008), "4d6675")
	_block(origin + Vector3(door.get_center().x, door.get_center().y, 0.004), Vector3(door.size.x, door.size.y, 0.008), "6b4a36")
	var colours: Dictionary = Decor.collection(set_id).colours
	for row in Decor.arrange(set_id, {"width": width, "height": height, "door": door, "windows": windows}):
		_item(row.id, origin + row.position, colours, row.scale, row.text)


## Left of the post: one node each, as the builder draws. Right: the same items and
## colours in MultiMeshes sharing instanced_material().
func _batches() -> void:
	_reset()
	_block(Vector3(0, -0.1, 0), Vector3(14, 0.2, 6), "cfcbc2")
	_block(Vector3(0, 0.75, -0.5), Vector3(0.05, 1.5, 0.05), "202020")
	var shown: Array[StringName] = [&"pot_round", &"chair_bistro", &"bins"]
	var sets: Array[StringName] = [&"cottage", &"cafe", &"office"]
	for i in shown.size():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = Decor.mesh(shown[i])
		batch.instance_count = sets.size()
		for j in sets.size():
			var colours: Dictionary = Decor.collection(sets[j]).colours
			var at := Vector3(-4.6 + j * 1.6, 0, -1.3 + i * 1.3)
			_item(shown[i], at, colours)
			batch.set_instance_transform(j, Transform3D(Basis.IDENTITY, at + Vector3(5.8, 0, 0)))
			var tints := Decor.tints(shown[i], colours)
			batch.set_instance_color(j, tints[0])
			batch.set_instance_custom_data(j, tints[1])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = Decor.instanced_material()
		_world.add_child(node)


func _shot(name: String, from: Vector3, at: Vector3) -> void:
	_camera.position = from
	_camera.look_at(at)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_jpg(_out + name, 0.82)
