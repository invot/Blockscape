extends Node
## Every species on a trellis with a cover, and ivy on a wall with windows, at three ages.
const Library := preload("res://assets/build-mode/climbers/climber_library.gd")
var cam := Camera3D.new()

func _ready() -> void:
	run.call_deferred()

func box(x: float, y: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)])

func solid(size: Vector3, at: Vector3, tint: Color) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.9
	b.material = mat
	m.mesh = b
	m.position = at
	add_child(m)

func surface(key: String, at: Vector3, along: Vector3, up: Vector3, out: Vector3, size: Vector2, more := {}) -> Dictionary:
	var row := {"key": key, "kind": &"wall", "host": {"kind": "wall", "sid": 1, "face": 0}, "origin": at, "along": along, "up": up, "out": out, "size": size,
		"outline": box(0, 0, size.x, size.y), "clear": [], "supports": PackedVector2Array(), "cling": true, "thickness": 0.0,
		"foot": PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0)]), "next": [], "stamp": hash(size)}
	row.merge(more, true)
	return row

func bars(size: Vector2, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in int(size.x / step) + 1:
		out.append_array([Vector2(i * step, 0), Vector2(i * step, size.y)])
	for i in int(size.y / step) + 1:
		out.append_array([Vector2(0, i * step), Vector2(size.x, i * step)])
	return out

func trellis(row: Dictionary) -> void:
	var b: PackedVector2Array = row.supports
	for i in range(0, b.size(), 2):
		var p := ClimberRules.at_uv(row, b[i], -0.015)
		var q := ClimberRules.at_uv(row, b[i + 1], -0.015)
		var d := (q - p).abs()
		solid(d + Vector3.ONE * 0.025, (p + q) * 0.5, Color("ddd8cc"))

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
	sun.shadow_enabled = true
	sun.light_energy = 1.3
	add_child(sun)
	add_child(cam)
	cam.current = true
	solid(Vector3(60, 0.1, 60), Vector3(0, -0.05, 0), Color("6f8f4a"))
	var view := ClimberView.new()
	add_child(view)
	var ages := [0.25, 0.6, 1.0]
	# the ivy walls
	for i in 3:
		var at := Vector3(-14.0 + i * 9.5, 0, -6)
		var windows := [box(1.2, 1.0, 1.1, 1.4), box(5.2, 1.0, 1.1, 1.4), box(3.4, 0, 1.0, 2.2), box(1.2, 3.8, 1.1, 1.3), box(5.2, 3.8, 1.1, 1.3)]
		solid(Vector3(8, 5.6, 0.2), at + Vector3(4, 2.8, -0.1), Color("b98a70"))
		var clear := []
		for w: PackedVector2Array in windows:
			solid(Vector3(w[2].x - w[0].x, w[2].y - w[0].y, 0.02), at + Vector3((w[0].x + w[2].x) / 2, (w[0].y + w[2].y) / 2, 0.02), Color("35414f"))
			clear.append({"kind": &"window", "points": box(w[0].x - 0.08, w[0].y - 0.08, w[2].x - w[0].x + 0.16, w[2].y - w[0].y + 0.16)})
		var row := surface("wall:1:0", at, Vector3.RIGHT, Vector3.UP, Vector3.BACK, Vector2(8, 5.6), {"clear": clear})
		var holder := Node3D.new()
		add_child(holder)
		var plant := ClimberRules.make(1, "ivy", ClimberRules.host_on(row, 2.7), 11, {"coverage": 0.9, "maturity": ages[i], "density": 0.8})
		var start := Time.get_ticks_usec()
		view.dress(holder, [plant], [row], {"now": true})
		print("RESULT ivy age %.2f ms %.1f" % [ages[i], (Time.get_ticks_usec() - start) / 1000.0])
	var x := -14.0
	for species in Library.ids():
		if species == &"ivy":
			continue
		for i in 2:
			var size := Vector2(1.8, 2.4)
			var row := surface("trellis:2", Vector3(x, 0, 2), Vector3.RIGHT, Vector3.UP, Vector3.BACK, size, {"supports": bars(size, 0.3), "cling": false, "thickness": 0.03,
				"next": [{"key": "cover:4", "from": Vector2(0, 2.4), "to": Vector2(1.8, 2.4)}], "host": {"kind": "attachment", "sid": 2}})
			var top := surface("cover:4", Vector3(x, 2.4, 2), Vector3.RIGHT, Vector3.FORWARD, Vector3.UP, Vector2(1.8, 2.0), {"supports": bars(Vector2(1.8, 2.0), 0.45), "cling": false, "thickness": 0.05,
				"host": {"kind": "attachment", "sid": 4}, "foot": PackedVector2Array()})
			trellis(row)
			trellis(top)
			var holder := Node3D.new()
			add_child(holder)
			var start := Time.get_ticks_usec()
			view.dress(holder, [ClimberRules.make(1, species, ClimberRules.attachment_host(2, 1.8, 0.9), 5 + i, {"coverage": 1.0, "maturity": [0.45, 1.0][i], "density": 0.7})], [row, top], {"now": true})
			print("RESULT %s ms %.1f" % [species, (Time.get_ticks_usec() - start) / 1000.0])
			x += 2.8
	var n := 0
	for shot: Array in [[Vector3(-0.5, 3.5, 13), Vector3(-0.5, 2, -6)], [Vector3(-9.5, 2.4, 7.5), Vector3(-9.5, 1.4, 2)], [Vector3(-1, 2.4, 7.5), Vector3(-1, 1.4, 2)], [Vector3(9, 2.4, 7.5), Vector3(9, 1.4, 2)],
			[Vector3(7, 3.0, 0.5), Vector3(8.5, 2.6, -6)], [Vector3(0, 12, 40), Vector3(0, 1, -2)], [Vector3(6, 1.7, -2.5), Vector3(6.6, 1.3, -6)]]:
		cam.look_at_from_position(shot[0], shot[1])
		cam.fov = 50
		for i in 12:
			await get_tree().process_frame
		var image := get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		image.save_jpg(OS.get_environment("BM_OUT") + "/walls_%d.jpg" % n, 0.88)
		print("RESULT shot %d draws %d tris %d" % [n, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		n += 1
	get_tree().quit()
