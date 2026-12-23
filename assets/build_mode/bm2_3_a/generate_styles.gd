extends SceneTree
## BM2.3 generator. Run from the project root, in this order:
##   godot --headless --path . -s res://assets/build_mode/bm2_3_a/generate_styles.gd -- textures
##   godot --headless --path . --import
##   godot --headless --path . -s res://assets/build_mode/bm2_3_a/generate_styles.gd -- materials
## "textures" draws the tileable neutral maps and writes their import settings
## (VRAM compressed, mipmaps). "materials" writes one .tres per manifest row.

const Styles := preload("res://assets/build-mode/styles/style_manifest.gd")
const ROOF_SHADER := "res://assets/build-mode/styles/roof_finish.gdshader"
const TEXTURE_DIR := "res://assets/build-mode/styles/textures/"
const N := 256

var _noise := FastNoiseLite.new()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := _textures() if args.has("textures") else _materials()
	quit(0 if ok else 1)


func _textures() -> bool:
	DirAccess.make_dir_recursive_absolute(TEXTURE_DIR)
	_noise.seed = 23
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.06
	for set_name: String in Styles.OWN_SETS:
		_draw(set_name)
	# Masks for the three reused Building Creator sets: joints are the outliers.
	for set_name: String in Styles.TEXTURE_SETS:
		var paths: Array = Styles.TEXTURE_SETS[set_name]
		_mask_from(str(paths[0]), str(paths[2]), set_name == "brick")
	return true


## Every pixel returns [value, height, mask]: value is the neutral albedo, height
## feeds the normal map, mask 1 is the tintable body and 0 a joint or shadow line.
func _draw(set_name: String) -> void:
	var albedo := Image.create(N, N, false, Image.FORMAT_RGB8)
	var mask := Image.create(N, N, false, Image.FORMAT_L8)
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for y in N:
		for x in N:
			var s: Array = _sample(set_name, x, y)
			var v := clampf(s[0], 0.0, 1.0)
			albedo.set_pixel(x, y, Color(v, v, v))
			mask.set_pixel(x, y, Color(s[2], s[2], s[2]))
			heights[y * N + x] = s[1]
	var normal := Image.create(N, N, false, Image.FORMAT_RGB8)
	for y in N:
		for x in N:
			var dx := heights[y * N + posmod(x + 1, N)] - heights[y * N + posmod(x - 1, N)]
			var dy := heights[posmod(y + 1, N) * N + x] - heights[posmod(y - 1, N) * N + x]
			var n := Vector3(-dx * 2.5, dy * 2.5, 1.0).normalized()
			normal.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	var stem := TEXTURE_DIR + set_name
	_save(albedo, stem + "_albedo.png", false)
	_save(normal, stem + "_normal.png", true)
	_save(mask, stem + "_mask.png", false)


func _rand(a: int, b: int) -> float:
	return float(hash(Vector3i(a, b, 77)) % 1000) / 1000.0


## Seamless noise in -1..1: blend the four wrapped copies.
func _wrap(x: int, y: int) -> float:
	var u := float(x) / N
	var v := float(y) / N
	return lerpf(
		lerpf(_noise.get_noise_2d(x, y), _noise.get_noise_2d(x - N, y), u),
		lerpf(_noise.get_noise_2d(x, y - N), _noise.get_noise_2d(x - N, y - N), u), v)


## A row of blocks: returns [cell index, x within cell, cell width, row, y within row].
func _course(x: int, y: int, rows: int, cols: int, stagger: float) -> Array:
	var h := N / rows
	var w := N / cols
	var row := y / h
	var shifted := posmod(x + int(row * stagger * w), N)
	return [shifted / w, shifted % w, w, row, y % h, h]


func _sample(set_name: String, x: int, y: int) -> Array:
	var grain := _wrap(x, y)
	match set_name:
		"stucco":
			var v := 0.9 + grain * 0.07 + (_rand(x / 3, y / 3) - 0.5) * 0.05
			return [v, grain * 0.7, 1.0]
		"shake":
			# Wood shakes: ragged butt edges, deep shadow under each course.
			var c := _course(x, y, 6, 8, 0.45)
			var fy: float = float(c[4]) / float(c[5])
			var tone := 0.86 + (_rand(c[0], c[3]) - 0.5) * 0.2 + _wrap(x * 6 % N, y) * 0.04
			if c[1] < 2 or fy > 0.9 - _rand(c[0], c[3] + 9) * 0.08:
				return [0.52, 0.0, 0.0]
			return [tone, 0.3 + fy * 0.7, 1.0]
		"fishscale":
			# Rows of rounded tongues, each overlapping the row below.
			var h := N / 8
			var w := N / 8
			var row := y / h
			var fy := float(y % h) / h
			var shifted := posmod(x + (row % 2) * (w / 2), N)
			var fx := (float(shifted % w) / w - 0.5) * 2.0
			var edge := 0.45 + 0.55 * sqrt(maxf(0.0, 1.0 - fx * fx))
			if fy > edge:
				return [0.55, 0.05, 0.0]
			if edge - fy < 0.1:
				return [0.7, 0.45, 0.6]
			return [0.9 + (_rand(shifted / w, row) - 0.5) * 0.12, 0.4 + fy * 0.6, 1.0]
		"shingle":
			var c := _course(x, y, 6, 5, 0.5)
			var fy: float = float(c[4]) / float(c[5])
			var tone := 0.85 + (_rand(c[0], c[3]) - 0.5) * 0.24 + grain * 0.04
			if fy > 0.86 or c[1] < 3:
				return [0.56, 0.0, 0.0]
			return [tone, 0.3 + fy * 0.6, 1.0]
		"barrel":
			# Clay pantiles: round columns, a shadowed lip per course.
			var c := _course(x, y, 5, 8, 0.0)
			var round_ := sin(PI * float(c[1]) / c[2])
			var fy: float = float(c[4]) / float(c[5])
			var tone := 0.62 + round_ * 0.32 + (_rand(c[0], c[3]) - 0.5) * 0.14
			if fy > 0.86:
				return [tone * 0.6, round_ * 0.3, 0.3]
			return [tone, round_ + fy * 0.4, 1.0]
		"tile":
			var c := _course(x, y, 4, 4, 0.0)
			if c[1] < 3 or c[4] < 3:
				return [0.66, 0.0, 0.0]
			var sheen: float = 0.04 * (1.0 - float(c[4]) / c[5])
			return [0.88 + (_rand(c[0], c[3]) - 0.5) * 0.14 + sheen, 0.5, 1.0]
		"corrugated":
			var wave := sin(TAU * x / 32.0)
			var streak := _wrap(x * 3 % N, y / 4)
			var v := 0.84 + wave * 0.14 + streak * 0.07
			if y % 128 < 3:
				return [0.6, 0.2, 0.4]
			return [v, wave * 1.4, 1.0]
		"ashlar":
			var c := _course(x, y, 4, 2, 0.35)
			if c[1] < 3 or c[4] < 3:
				return [0.68, 0.0, 0.0]
			return [0.9 + (_rand(c[0], c[3]) - 0.5) * 0.12 + grain * 0.04, 0.8 + grain * 0.15, 1.0]
		"block":
			var c := _course(x, y, 6, 3, 0.5)
			if c[1] < 3 or c[4] < 3:
				return [0.66, 0.0, 0.0]
			return [0.86 + (_rand(c[0], c[3]) - 0.5) * 0.1 + grain * 0.08, 0.7 + grain * 0.2, 1.0]
		"rubble":
			# Wrapped Voronoi cells: irregular stones with mortar between.
			var best := 1e9
			var second := 1e9
			var id := 0
			var cell := 6
			var size := float(N) / cell
			var gx := int(x / size)
			var gy := int(y / size)
			for oy in range(-2, 3):
				for ox in range(-2, 3):
					var cx := posmod(gx + ox, cell)
					var cy := posmod(gy + oy, cell)
					var px := (gx + ox + 0.15 + _rand(cx, cy) * 0.7) * size
					var py := (gy + oy + 0.15 + _rand(cy + 13, cx) * 0.7) * size
					var d := Vector2(x - px, (y - py) * 1.35).length()
					if d < best:
						second = best
						best = d
						id = cy * cell + cx
					elif d < second:
						second = d
			if second - best < 5.0:
				return [0.6, 0.0, 0.0]
			return [0.86 + (_rand(id, 5) - 0.5) * 0.3 + grain * 0.05,
				0.5 + minf((second - best) / 30.0, 0.5), 1.0]
		"plank":
			var w := N / 8
			var tone := 0.86 + (_rand(x / w, 1) - 0.5) * 0.22 + _wrap(x * 5 % N, y / 5) * 0.08
			if x % w < 3:
				return [0.55, 0.0, 0.0]
			return [tone, 0.6, 1.0]
		"seam":
			# Standing seams run down the slope.
			var p := x % 64
			if p < 4:
				return [1.0, 1.0, 1.0]
			if p < 8:
				return [0.62, 0.0, 0.3]
			return [0.86 + _wrap(x, y / 3) * 0.05, 0.15, 1.0]
		"membrane":
			if y % 85 < 3:
				return [0.98, 0.5, 0.5]
			return [0.87 + grain * 0.05, grain * 0.1, 1.0]
		"gravel":
			var v := 0.82 + (_rand(x / 4, y / 4) - 0.5) * 0.34
			return [v, v - 0.5, 1.0]
	return [1.0, 0.0, 1.0]


func _mask_from(albedo_path: String, mask_path: String, joints_are_light: bool) -> void:
	var image := (load(albedo_path) as Texture2D).get_image()
	if image.is_compressed():
		image.decompress()
	var mask := Image.create(image.get_width(), image.get_height(), false, Image.FORMAT_L8)
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			# Brick mortar is grey-green (little red); siding and panel joints are darker.
			var body := (c.r - c.g) > 0.12 if joints_are_light else c.get_luminance() > 0.62
			mask.set_pixel(x, y, Color.WHITE if body else Color.BLACK)
	_save(mask, mask_path, false)


func _save(image: Image, path: String, is_normal: bool) -> void:
	image.save_png(path)
	var sidecar := path + ".import"
	if FileAccess.file_exists(sidecar):
		return
	var file := FileAccess.open(sidecar, FileAccess.WRITE)
	file.store_string("[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n\n"
		+ "compress/mode=2\ncompress/normal_map=%d\nmipmaps/generate=true\n" % (1 if is_normal else 2)
		+ "detect_3d/compress_to=0\n")
	file.close()


func _materials() -> bool:
	var ok := true
	DirAccess.make_dir_recursive_absolute(Styles.DIR + "materials")
	for material_id: StringName in Styles.MATERIALS:
		var row: Array = Styles.MATERIALS[material_id]
		var colour := Color(str(row[1]))
		var maps: Array = Styles.texture_paths(str(row[2]))
		var scale := float(row[3])
		var is_roof := String(material_id).begins_with("bm_roof_")
		var material: Material
		if is_roof:
			var shader := ShaderMaterial.new()
			shader.shader = load(ROOF_SHADER)
			shader.set_shader_parameter(&"tint", _tint(colour, str(maps[0])))
			shader.set_shader_parameter(&"albedo_map", load(str(maps[0])))
			shader.set_shader_parameter(&"normal_map", load(str(maps[1])))
			shader.set_shader_parameter(&"tiles_per_metre", scale)
			shader.set_shader_parameter(&"roughness_value", float(row[4]))
			shader.set_shader_parameter(&"metallic_value", float(row[6]))
			material = shader
		else:
			var standard := StandardMaterial3D.new()
			standard.albedo_color = colour
			standard.roughness = float(row[4])
			standard.metallic = float(row[6])
			if not maps.is_empty():
				standard.albedo_color = _tint(colour, str(maps[0]))
				standard.albedo_texture = load(str(maps[0]))
				standard.normal_enabled = true
				standard.normal_texture = load(str(maps[1]))
				standard.normal_scale = 0.8
				standard.uv1_triplanar = true
				standard.uv1_triplanar_sharpness = 6.0
				standard.uv1_scale = Vector3.ONE * scale
				standard.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			material = standard
		material.resource_name = str(row[0])
		var error := ResourceSaver.save(material, Styles.material_path(material_id))
		if error != OK:
			printerr("bm2_3: could not save %s (%d)" % [material_id, error])
			ok = false
	print("bm2_3: %d materials written" % Styles.MATERIALS.size())
	return ok


## The tint that makes the texture's average come out as `want`.
func _tint(want: Color, albedo_path: String) -> Color:
	var image := (load(albedo_path) as Texture2D).get_image()
	if image.is_compressed():
		image.decompress()
	var sum := Vector3.ZERO
	var count := 0
	for y in range(0, image.get_height(), 2):
		for x in range(0, image.get_width(), 2):
			var c := image.get_pixel(x, y).srgb_to_linear()
			sum += Vector3(c.r, c.g, c.b)
			count += 1
	sum /= count
	var target := want.srgb_to_linear()
	return Color(target.r / sum.x, target.g / sum.y, target.b / sum.z).linear_to_srgb()
