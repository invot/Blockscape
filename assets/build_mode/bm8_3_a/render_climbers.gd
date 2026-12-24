extends SceneTree
## BM8.3 viewer. Windowed; renders sparse and mature examples of every species on a
## lattice and on brick, then quits:
##   godot --path . -s res://assets/build_mode/bm8_3_a/render_climbers.gd -- <out dir>
## Also prints the triangle and size table of the interface file.

const Climbers := preload("res://assets/build-mode/climbers/climber_library.gd")
const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")
const SIZE := Vector2i(1280, 760)

var _out := "user://"
var _world: Node3D
var _camera: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_out = args[0].path_join("")
	_table()
	_run.call_deferred()


func _table() -> void:
	for id in Climbers.ids():
		for part in Climbers.PARTS:
			var rows := []
			for stage in Climbers.stages(id, part):
				var counts := []
				for level in Climbers.LEVELS:
					var most := 0
					for variant in Climbers.variants(id, part):
						most = maxi(most, Climbers.mesh(id, part, stage, variant, level).surface_get_array_index_len(0) / 3)
					counts.append(most)
				rows.append("%d/%d" % counts)
			var box := Climbers.size(id, part)
			print("| %s | %s | %s | %.2f x %.2f x %.2f |" % [id, part, ", ".join(rows), box.x, box.y, box.z])


func _run() -> void:
	DisplayServer.window_set_size(SIZE)
	root.size = SIZE
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42, -28, 0)
	light.light_energy = 1.25
	light.shadow_enabled = true
	root.add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("b8cbdc")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("c4ccd8")
	environment.environment.ambient_light_energy = 0.55
	root.add_child(environment)
	root.msaa_3d = Viewport.MSAA_4X
	_camera = Camera3D.new()
	_camera.fov = 32.0
	root.add_child(_camera)
	var ids := Climbers.ids()
	for half in 2:
		var three := ids.slice(half * 3, half * 3 + 3)
		for maturity: float in [0.15, 1.0]:
			_scene(three, maturity, &"summer", 0)
			await _shot("climbers_%d_%s.jpg" % [half, "mature" if maturity > 0.5 else "sparse"], Vector3(0, 1.45, 9.6), Vector3(0, 1.35, 0))
		_scene(three, 1.0, &"spring" if half == 1 else &"summer", 0)
		await _shot("climbers_%d_close.jpg" % half, Vector3(-1.2, 1.9, 3.3), Vector3(-1.5, 1.75, 0))
		_scene(three, 1.0, &"autumn", 0)
		await _shot("climbers_%d_autumn.jpg" % half, Vector3(0, 1.45, 9.6), Vector3(0, 1.35, 0))
		_scene(three, 1.0, &"summer", 1)
		await _shot("climbers_%d_far_level.jpg" % half, Vector3(0, 1.45, 9.6), Vector3(0, 1.35, 0))
	_lattices()
	await _shot("lattice_finishes.jpg", Vector3(0.9, 1.3, 6.6), Vector3(0, 0.95, 0))
	quit(0)


## One lattice panel per finish, two rows of five.
func _lattices() -> void:
	_world.queue_free()
	_world = Node3D.new()
	root.add_child(_world)
	_box(Vector3(0, -0.05, 1), Vector3(14, 0.1, 4), Color("6f7d55"))
	var finishes := Lattice.ids()
	for n in finishes.size():
		var centre := Vector3((n % 5 - 2) * 1.15, 1.55 - (n / 5) * 1.15, 0)
		for i in 5:
			_box(centre + Vector3(i * 0.2 - 0.4, 0, 0), Vector3(0.04, 1.0, 0.02), Color.WHITE)
			_world.get_child(-1).material_override = Lattice.material(finishes[n])
			_box(centre + Vector3(0, i * 0.2 - 0.4, 0.02), Vector3(0.9, 0.04, 0.02), Color.WHITE)
			_world.get_child(-1).material_override = Lattice.material(finishes[n])


func _shot(file: String, eye: Vector3, target: Vector3) -> void:
	_camera.look_at_from_position(eye, target)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg(_out + file, 0.86)


func _box(at: Vector3, box: Vector3, colour: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	node.mesh = mesh
	node.material_override = material
	node.position = at
	_world.add_child(node)


func _piece(id: StringName, part: StringName, stage: int, variant: int, level: int, at: Transform3D,
		material: Material) -> void:
	var node := MeshInstance3D.new()
	node.mesh = Climbers.mesh(id, part, stage, variant, level)
	node.material_override = material
	node.transform = at
	_world.add_child(node)


## Three bays: each species on a lattice (left half) and on brick (right half).
func _scene(species: Array, maturity: float, season: StringName, level: int) -> void:
	if _world != null:
		_world.queue_free()
	_world = Node3D.new()
	root.add_child(_world)
	_box(Vector3(0, -0.05, 1), Vector3(14, 0.1, 4), Color("6f7d55"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 83
	for bay in species.size():
		var id: StringName = species[bay]
		var x := (bay - 1) * 3.2
		var info := Climbers.info(id)
		var material := Climbers.material(id, season)
		# Brick panel with mortar courses, then an open lattice beside it.
		_box(Vector3(x + 0.75, 1.3, -0.1), Vector3(1.45, 2.6, 0.16), Color("a9543f"))
		for i in 17:
			_box(Vector3(x + 0.75, i * 0.15 + 0.1, -0.015), Vector3(1.45, 0.012, 0.004), Color("c9bba8"))
		for i in 6:
			_box(Vector3(x - 1.45 + i * 0.28, 1.3, -0.03), Vector3(0.035, 2.6, 0.02), Color("e9e4d6"))
		for i in 10:
			_box(Vector3(x - 0.75, i * 0.28 + 0.06, -0.045), Vector3(1.45, 0.035, 0.015), Color("e9e4d6"))
		for side: float in [-0.75, 0.75]:
			var height := lerpf(1.0, 2.45, maturity)
			var spread := lerpf(0.2, 0.55, maturity)
			var spacing: float = info.spacing_m
			var radius: float = info.stem_radius
			for runner in (1 if maturity < 0.5 else 3):
				var lean := 0.0 if maturity < 0.5 else (runner - 1) * spread
				var last := Vector3(x + side, 0.0, radius)
				var pieces := maxi(3, int(height / 0.3))
				var count := 0
				var travelled := 0.0
				for i in pieces:
					var t := (i + 1.0) / pieces
					var next := Vector3(x + side + lean * sin(t * PI * 0.5) + rng.randf_range(-0.05, 0.05), height * t, radius)
					var along := next - last
					var aim := Basis(Quaternion(Vector3.UP, along.normalized()))
					var thick := lerpf(1.0, 2.2, maturity * (1.0 - t))
					_piece(id, &"stem", 0, i % 2, level, Transform3D(aim * Basis.from_scale(Vector3(thick, along.length(), thick)), last), material)
					while travelled < along.length():
						var at := last + along.normalized() * travelled
						count += 1
						var roll := Basis(Vector3.BACK, rng.randf_range(-0.6, 0.6))
						var scale := rng.randf_range(0.85, 1.2)
						var frame := Transform3D(roll * Basis.from_scale(Vector3.ONE * scale), at)
						var stage := Climbers.stage_of(&"leaf", maturity * (1.0 - t * 0.35))
						var off := Vector3((count % 3 - 1) * (0.07 + 0.08 * maturity), 0, 0)
						if Climbers.shows(id, &"leaf", season):
							_piece(id, &"leaf", stage, count % 2, level, Transform3D(frame.basis, at + off), material)
							if maturity > 0.5:
								_piece(id, &"leaf", stage, (count + 1) % 2, level, Transform3D(frame.basis, at - off * 1.4), material)
						if Climbers.shows(id, &"flower", season) and rng.randf() < info.flower_share:
							_piece(id, &"flower", Climbers.stage_of(&"flower", maturity), count % 2, level,
								Transform3D(frame.basis, at + off * 0.7 + Vector3(0, 0, 0.03)), material)
						if Climbers.shows(id, &"hang", season) and maturity > 0.3 and rng.randf() < info.hang_share and at.y > 0.8:
							_piece(id, &"hang", 0, count % 2, level, Transform3D(Basis(), at + off + Vector3(0, 0, 0.05)), material)
						travelled += spacing
					travelled -= along.length()
					last = next
