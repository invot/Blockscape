extends SceneTree
## BM5.3 generator. Run from the project root, in this order:
##   godot --headless --path . -s res://assets/build_mode/bm5_3_a/generate_paths.gd -- textures
##   godot --headless --path . --editor --quit        (imports the new maps)
##   godot --headless --path . -s res://assets/build_mode/bm5_3_a/generate_paths.gd -- materials
## All maps are drawn here, seamless, with their final colour, so the terrain can use them
## as they are. Brick paving reuses the maps of today's footpath.

const DIR := "res://assets/build-mode/paths/"
const N := 512

var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	var ok := _textures() if OS.get_cmdline_user_args().has("textures") else _materials()
	quit(0 if ok else 1)


func _textures() -> bool:
	DirAccess.make_dir_recursive_absolute(DIR + "textures")
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0

	# Dirt, 2 m: trodden earth with crumbs and a few half buried stones.
	var dirt := _field(N, N, Color("7b6043"), 0.09, 0.07)
	_stones(dirt, 900, 1.5, 3.5, [Color("866c4c"), Color("69503a"), Color("94795a")], 0.35)
	_stones(dirt, 30, 4.0, 8.0, [Color("85765f"), Color("766450")], 0.8)
	_write("dirt", dirt, 2.2)

	# Gravel, 1.5 m: packed stones of 1 to 4 cm, no gap shows more than shadow.
	var gravel := _field(N, N, Color("6b6252"), 0.08, 0.05)
	var tones := [Color("a29987"), Color("8f8570"), Color("7d7566"), Color("b0a793"), Color("897964")]
	_stones(gravel, 3600, 3.5, 6.0, tones, 0.8)
	_stones(gravel, 1500, 5.0, 9.0, tones, 1.0)
	_write("gravel", gravel, 3.0)

	# Concrete, 3 m: broom finish and speckle.
	var concrete := _field(N, N, Color("aba699"), 0.035, 0.035)
	for y in N:
		var broom := _wrap(0.5, float(y) / 3.0, 1.0, N / 3.0) * 0.03
		for x in N:
			var p := Vector2i(x, y)
			_shift(concrete, p, broom + (_hash(x / 2, y / 2) - 0.5) * 0.05, broom * 2.0)
	_write("concrete", concrete, 1.2)

	# Cut stone, 1.5 m: mottled and pitted, for flags and stepping stones.
	var stone := _field(N, N, Color("aca291"), 0.11, 0.06)
	_stones(stone, 700, 1.0, 2.5, [Color("8d8476"), Color("bdb4a3")], -0.25)
	_write("stone", stone, 1.8)

	# Sawn timber, 2 m along the grain by 0.5 m.
	var wide := N
	var tall := 128
	var wood := [Image.create(wide, tall, false, Image.FORMAT_RGB8), PackedFloat32Array()]
	var heights := PackedFloat32Array()
	heights.resize(wide * tall)
	for y in tall:
		for x in wide:
			var u := float(x) / wide
			var warp := _wrap(u * 4.0, float(y) / tall * 3.0, 4.0, 3.0) * 1.6
			var line := sin(TAU * (float(y) * 12.0 / tall + warp))
			var fine := _wrap(u * 24.0, float(y) / 2.0, 24.0, tall / 2.0)
			var v := 1.0 + line * 0.07 + fine * 0.08 + warp * 0.05
			var c := Color("8f6a47")
			(wood[0] as Image).set_pixel(x, y, Color(c.r * v, c.g * v, c.b * v))
			heights[y * wide + x] = line * 0.25 + fine * 0.3
	wood[1] = heights
	_write("wood", wood, 0.9)

	# Edge mask, 2 m: R lumps of 15 to 40 cm, G grain of 2 cm.
	var mask := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var u := x / 256.0
			var v := y / 256.0
			var lumps := 0.5 + _wrap(u * 7.0, v * 7.0, 7.0, 7.0) * 0.55 + _wrap(u * 19.0 + 3.0, v * 19.0, 19.0, 19.0) * 0.28
			var grain := 0.5 + _wrap(u * 70.0, v * 70.0, 70.0, 70.0) * 0.6 + (_hash(x / 3, y / 3) - 0.5) * 0.35
			mask.set_pixel(x, y, Color(clampf(lumps, 0.0, 1.0), clampf(grain, 0.0, 1.0), 0.0))
	_save(mask, DIR + "textures/edge_mask.png", 0, false)
	print("bm5_3: textures written")
	return true


func _hash(x: int, y: int) -> float:
	return float(hash(Vector3i(x, y, 53)) % 1000) / 1000.0


## Noise in about -1..1 that repeats every (w, h).
func _wrap(x: float, y: float, w: float, h: float) -> float:
	var u := fposmod(x, w) / w
	var v := fposmod(y, h) / h
	var px := u * w
	var py := v * h
	return lerpf(
		lerpf(_noise.get_noise_2d(px, py), _noise.get_noise_2d(px - w, py), u),
		lerpf(_noise.get_noise_2d(px, py - h), _noise.get_noise_2d(px - w, py - h), u), v) * 1.3


## [albedo, heights]: a base colour with broad mottling and fine grain.
func _field(w: int, h: int, colour: Color, broad: float, fine: float) -> Array:
	var image := Image.create(w, h, false, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(w * h)
	for y in h:
		for x in w:
			var a := _wrap(x / 70.0, y / 70.0, w / 70.0, h / 70.0)
			var b := _wrap(x / 9.0 + 11.0, y / 9.0, w / 9.0, h / 9.0)
			var v := 1.0 + a * broad + b * fine + (_hash(x, y) - 0.5) * fine
			image.set_pixel(x, y, Color(colour.r * v, colour.g * v, colour.b * v))
			heights[y * w + x] = b * 0.25 + a * 0.3
	return [image, heights]


func _shift(field: Array, p: Vector2i, value: float, height: float) -> void:
	var image: Image = field[0]
	var c := image.get_pixelv(p)
	image.set_pixelv(p, Color(c.r * (1.0 + value), c.g * (1.0 + value), c.b * (1.0 + value)))
	var heights: PackedFloat32Array = field[1]
	heights[p.y * image.get_width() + p.x] += height
	field[1] = heights


## Scatter rounded stones (negative `rise`: pits), wrapped over the edges.
func _stones(field: Array, count: int, small: float, large: float, tones: Array, rise: float) -> void:
	var image: Image = field[0]
	var heights: PackedFloat32Array = field[1]
	var w := image.get_width()
	var h := image.get_height()
	_rng.seed = count * 31 + int(small * 10.0)
	for i in count:
		var centre := Vector2(_rng.randf() * w, _rng.randf() * h)
		var r := _rng.randf_range(small, large)
		var squash := _rng.randf_range(0.6, 1.0)
		var axis := Vector2.from_angle(_rng.randf() * TAU)
		var tone: Color = tones[_rng.randi() % tones.size()]
		var lift := _rng.randf_range(0.8, 1.2)
		var span := int(r) + 1
		for dy in range(-span, span + 1):
			for dx in range(-span, span + 1):
				var x := int(centre.x) + dx
				var y := int(centre.y) + dy
				var d := Vector2(x - centre.x, y - centre.y)
				var k := Vector2(d.dot(axis) / r, d.dot(axis.orthogonal()) / (r * squash)).length_squared()
				if k > 1.0:
					continue
				x = posmod(x, w)
				y = posmod(y, h)
				var dome := sqrt(1.0 - k)
				# Lit a touch from the upper left so stones read under a flat noon sun too.
				var v := 0.86 + dome * 0.2 - (d.x + d.y) / r * 0.05
				image.set_pixel(x, y, Color(tone.r * v, tone.g * v, tone.b * v))
				heights[y * w + x] = rise * (0.3 + dome) * lift
	field[1] = heights


func _write(name: String, field: Array, strength: float) -> void:
	var image: Image = field[0]
	var heights: PackedFloat32Array = field[1]
	var w := image.get_width()
	var h := image.get_height()
	var normal := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var dx := heights[y * w + posmod(x + 1, w)] - heights[y * w + posmod(x - 1, w)]
			var dy := heights[posmod(y + 1, h) * w + x] - heights[posmod(y - 1, h) * w + x]
			var n := Vector3(-dx * strength, dy * strength, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	_save(image, DIR + "textures/%s_albedo.png" % name, 2, false)
	_save(normal, DIR + "textures/%s_normal.png" % name, 2, true)


func _save(image: Image, path: String, mode: int, is_normal: bool) -> void:
	image.save_png(path)
	if FileAccess.file_exists(path + ".import"):
		return
	var file := FileAccess.open(path + ".import", FileAccess.WRITE)
	file.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n"
		+ "compress/mode=%d\ncompress/normal_map=%d\nmipmaps/generate=true\n" % [mode, 1 if is_normal else 2]
		+ "detect_3d/compress_to=0\n")
	file.close()


func _materials() -> bool:
	DirAccess.make_dir_recursive_absolute(DIR + "materials")
	var shader: Shader = load(DIR + "path_surface.gdshader")
	var mask: Texture2D = load(DIR + "textures/edge_mask.png")
	var tex := func(name: String) -> Texture2D: return load(DIR + "textures/%s.png" % name)
	var roads := "res://assets/generated/roads/path_brick_%s.png"
	var ok := true
	# name: [albedo, normal, tile_m, ragged, inner, out, centre, edge, grass, joint, tint]
	var surfaces := {
		"dirt": [tex.call("dirt_albedo"), tex.call("dirt_normal"), 2.0, 0.30, 0.16, 0.20, 1.14, 0.82, 0.75, 0.0, Color.WHITE],
		"gravel": [tex.call("gravel_albedo"), tex.call("gravel_normal"), 1.5, 0.36, 0.20, 0.14, 1.03, 0.90, 0.20, 0.0, Color.WHITE],
		"brick": [load(roads % "albedo"), load(roads % "normal"), 1.6, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0, Color(0.80, 0.76, 0.75)],
		"concrete": [tex.call("concrete_albedo"), tex.call("concrete_normal"), 3.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 1.5, Color.WHITE],
		"bed": [tex.call("dirt_albedo"), tex.call("dirt_normal"), 2.0, 0.22, 0.06, 0.10, 0.9, 0.8, 0.8, 0.0, Color.WHITE],
	}
	var keys := ["albedo_map", "normal_map", "tile_m", "ragged_m", "inner_m", "out_m",
		"centre_light", "edge_dark", "grass_blend", "joint_period_m", "tint"]
	for name: String in surfaces:
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter(&"edge_mask", mask)
		for i in keys.size():
			material.set_shader_parameter(StringName(keys[i]), surfaces[name][i])
		ok = ResourceSaver.save(material, DIR + "materials/%s.tres" % name) == OK and ok
	# Solid pieces: the tone of each stone, board or paver is its vertex colour.
	for row: Array in [["stone", "stone", 1.0 / 1.5, 1.0 / 1.5], ["paver", "concrete", 1.0 / 1.2, 1.0 / 1.2],
			["wood", "wood", 0.5, 2.0], ["pebble", "", 1.0, 1.0]]:
		var material := StandardMaterial3D.new()
		material.roughness = 0.93
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		if row[1] != "":
			material.albedo_texture = tex.call("%s_albedo" % row[1])
			# The vertex colour is the finished colour: cancel the map's own.
			material.albedo_color = _neutral(material.albedo_texture)
			material.normal_enabled = true
			material.normal_texture = tex.call("%s_normal" % row[1])
			material.normal_scale = 0.8
			material.uv1_scale = Vector3(row[2], row[3], 1.0)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		ok = ResourceSaver.save(material, DIR + "materials/%s.tres" % row[0]) == OK and ok
	print("bm5_3: materials written" if ok else "bm5_3: a material failed to save")
	return ok


## The tint that brings a map's average to white.
func _neutral(texture: Texture2D) -> Color:
	var image := texture.get_image()
	if image.is_compressed():
		image.decompress()
	var sum := Vector3.ZERO
	var count := 0
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			var c := image.get_pixel(x, y).srgb_to_linear()
			sum += Vector3(c.r, c.g, c.b)
			count += 1
	sum /= count
	return Color(1.0 / sum.x, 1.0 / sum.y, 1.0 / sum.z).linear_to_srgb()
