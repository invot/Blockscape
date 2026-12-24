extends SceneTree
## BM7.2 generator. Run from the project root, in this order:
##   godot --headless --path . -s res://assets/build_mode/bm7_2_a/generate_exteriors.gd -- textures
##   godot --headless --path . --import
##   godot --headless --path . -s res://assets/build_mode/bm7_2_a/generate_exteriors.gd -- materials
## All maps are drawn here: neutral grey, so the finish colour and a player's tint give the hue.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const DIR := "res://assets/build-mode/exteriors/"
const SHADER := DIR + "finish.gdshader"


func _initialize() -> void:
	var ok := _textures() if OS.get_cmdline_user_args().has("textures") else _materials()
	quit(0 if ok else 1)


func _textures() -> bool:
	# Boards: 4 across the 0.56 m tile, running along u (1.8 m).
	for set_name: String in ["cedar", "oak", "weathered", "painted", "composite"]:
		_draw(set_name, 512, 256, true)
	_draw("concrete", 256, 256, true)
	_draw("canvas", 128, 128, true)
	var stripes := Image.create(128, 128, false, Image.FORMAT_L8)
	for y in 128:
		for x in 128:
			stripes.set_pixel(x, y, Color.WHITE if x < 64 else Color.BLACK)
	_save(stripes, "stripe_mask", false)
	# Diagonal laths, open squares cut out; 4 cells across the 0.6 m tile.
	var lattice := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var a := posmod(x + y, 64)
			var b := posmod(x - y, 64)
			var v := 0.95 if a < 18 else 0.8
			if a >= 18 and b >= 18:
				lattice.set_pixel(x, y, Color(0.9, 0.9, 0.9, 0.0))
				continue
			if (a < 18 and (a < 2 or a > 15)) or (a >= 18 and (b < 2 or b > 15)):
				v *= 0.7
			lattice.set_pixel(x, y, Color(v, v, v, 1.0))
	_save(lattice, "lattice_albedo", false)
	return true


## Smooth noise in 0..1 that repeats every (px, py) lattice cells.
func _noise(u: float, v: float, px: int, py: int, seed_value: int) -> float:
	var x := u * px
	var y := v * py
	var x0 := floori(x)
	var y0 := floori(y)
	var tx := smoothstep(0.0, 1.0, x - x0)
	var ty := smoothstep(0.0, 1.0, y - y0)
	var at := func(i: int, j: int) -> float:
		return float(hash(Vector3i(posmod(i, px), posmod(j, py), seed_value)) % 1000) / 1000.0
	return lerpf(lerpf(at.call(x0, y0), at.call(x0 + 1, y0), tx),
		lerpf(at.call(x0, y0 + 1), at.call(x0 + 1, y0 + 1), tx), ty)


## [albedo value, height] of one texel; u, v in 0..1.
func _sample(set_name: String, x: int, y: int, w: int, h: int) -> Array:
	var u := float(x) / w
	var v := float(y) / h
	var speck := float(hash(Vector3i(x, y, 5)) % 1000) / 1000.0 - 0.5
	if set_name == "concrete":
		var cloud := _noise(u, v, 4, 4, 1) * 0.6 + _noise(u, v, 16, 16, 2) * 0.4
		# One saw cut each way per 2 m.
		if x < 2 or y < 2 or x == w - 1 or y == h - 1:
			return [0.66, 0.0]
		return [0.9 + (cloud - 0.5) * 0.16 + speck * 0.07, 0.6 + cloud * 0.2 + speck * 0.12]
	if set_name == "canvas":
		var weave := (0.03 if (x / 2 + y / 2) % 2 == 0 else -0.03)
		var fold := _noise(u, v, 4, 4, 3) - 0.5
		return [0.94 + weave + fold * 0.06, 0.5 + weave * 3.0]
	var row := y / (h / 4)
	var within := y % (h / 4)
	var shift := float(hash(Vector3i(row, 11, 3)) % 1000) / 1000.0
	var end := posmod(x - int(shift * w), w) < 2
	var tone := float(hash(Vector3i(row, 23, set_name.length())) % 1000) / 1000.0 - 0.5
	var bend := (_noise(u, v, 5, 8, 4 + row) - 0.5) * 0.06
	var grain := _noise(u, v + bend, 6, 64, 7)
	var fine := _noise(u, v + bend, 24, 128, 8)
	var value := 0.9
	var height := 0.8
	match set_name:
		"cedar":
			value = 0.9 + tone * 0.22 + (grain - 0.5) * 0.28 + (fine - 0.5) * 0.12
			# A few knots.
			var cell := Vector2i(x / 128, row)
			if hash(cell) % 3 == 0:
				var knot := Vector2((cell.x + 0.5) * 128.0, (row + 0.5) * h / 4.0)
				var d := ((Vector2(x, y) - knot) * Vector2(0.55, 1.0)).length()
				if d < 9.0:
					value = lerpf(0.5, value, d / 9.0)
		"oak":
			value = 0.91 + tone * 0.16 + (fine - 0.5) * 0.22 + (smoothstep(0.55, 0.75, grain) * -0.16)
		"weathered":
			value = 0.88 + tone * 0.3 + (grain - 0.5) * 0.3 + speck * 0.1
			if _noise(u, v + bend, 4, 48, 9) > 0.78:
				value -= 0.2
				height = 0.55
		"painted":
			value = 0.95 + tone * 0.04 + (grain - 0.5) * 0.04
			height = 0.8 + (grain - 0.5) * 0.08
		"composite":
			# Even moulded grooves along the board.
			var groove := (within % 8) < 2
			value = 0.92 + tone * 0.06 + speck * 0.09 - (0.08 if groove else 0.0)
			height = 0.55 if groove else 0.8
	if within < 3 or end:
		return [0.42, 0.0]
	return [value, height + (grain - 0.5) * 0.1]


func _draw(set_name: String, w: int, h: int, with_normal: bool) -> void:
	var albedo := Image.create(w, h, false, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(w * h)
	for y in h:
		for x in w:
			var s := _sample(set_name, x, y, w, h)
			var value := clampf(s[0], 0.0, 1.0)
			albedo.set_pixel(x, y, Color(value, value, value))
			heights[y * w + x] = s[1]
	_save(albedo, set_name + "_albedo", false)
	if not with_normal:
		return
	var normal := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		for x in w:
			var dx := heights[y * w + posmod(x + 1, w)] - heights[y * w + posmod(x - 1, w)]
			var dy := heights[posmod(y + 1, h) * w + x] - heights[posmod(y - 1, h) * w + x]
			var n := Vector3(-dx * 2.0, dy * 2.0, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	_save(normal, set_name + "_normal", true)


## Writes the png and its import settings: VRAM compressed with mipmaps.
func _save(image: Image, name: String, is_normal: bool) -> void:
	var path := DIR + "textures/" + name + ".png"
	image.save_png(path)
	if FileAccess.file_exists(path + ".import"):
		return
	var file := FileAccess.open(path + ".import", FileAccess.WRITE)
	file.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[deps]\n\nsource_file=\"%s\"\n\n[params]\n\ncompress/mode=2\ncompress/normal_map=%d\nmipmaps/generate=true\ndetect_3d/compress_to=0\n" % [path, 1 if is_normal else 2])


func _materials() -> bool:
	var ok := true
	for id: StringName in Finishes.MATERIALS:
		var row: Array = Finishes.MATERIALS[id]
		var set_name: String = row[2]
		var maps: Array = Finishes.TEXTURE_SETS.get(set_name, ["", "", ""])
		var material: Material
		if row[7] == "surface":
			var shader := ShaderMaterial.new()
			shader.shader = load(SHADER)
			shader.set_shader_parameter("tint", Color(str(row[1])))
			shader.set_shader_parameter("fixed_colour", Color(str(Finishes.FIXED_COLOURS.get(set_name, row[1]))))
			shader.set_shader_parameter("albedo_map", load(maps[0]))
			shader.set_shader_parameter("normal_map", load(maps[1]))
			if maps[2] != "":
				shader.set_shader_parameter("mask_map", load(maps[2]))
			shader.set_shader_parameter("tile_m", row[3])
			shader.set_shader_parameter("turn", false)
			shader.set_shader_parameter("roughness_value", row[4])
			shader.set_shader_parameter("metallic_value", row[5])
			material = shader
		else:
			var standard := StandardMaterial3D.new()
			standard.albedo_color = Color(Color(str(row[1])), row[8])
			standard.roughness = row[4]
			standard.metallic = row[5]
			if row[7] == "glass":
				standard.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			elif row[7] == "cutout":
				standard.albedo_texture = load(maps[0])
				standard.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				standard.alpha_scissor_threshold = 0.4
				standard.cull_mode = BaseMaterial3D.CULL_DISABLED
				standard.uv1_triplanar = true
				standard.uv1_scale = Vector3.ONE / (row[3] as Vector2).x
				standard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			material = standard
		ok = ResourceSaver.save(material, Finishes.material_path(id)) == OK and ok
	return ok
