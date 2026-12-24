extends SceneTree
## BM8.3 generator: the tileable timber grain of the lattice finishes.
##   godot --headless --path . -s res://assets/build_mode/bm8_3_a/generate_lattice.gd

const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")


func _initialize() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 8301
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	# Sampled stretched along y, so the grain runs up an upright lath.
	var source := noise.get_seamless_image(256, 1024, false, false, 0.25, true)
	var albedo := Image.create(256, 256, false, Image.FORMAT_RGB8)
	var height := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			var grain := source.get_pixel(x, y * 4).r
			var fine := source.get_pixel((x * 3) % 256, (y * 2) % 1024).r
			var value := clampf(0.86 + (grain - 0.5) * 0.45 + (fine - 0.5) * 0.18, 0.0, 1.0)
			albedo.set_pixel(x, y, Color(value, value, value))
			height.set_pixel(x, y, Color(value, value, value))
	albedo.save_png(Lattice.GRAIN)
	height.bump_map_to_normal_map(3.0)
	height.convert(Image.FORMAT_RGB8)
	height.save_png(Lattice.GRAIN_NORMAL)
	print("wrote lattice grain")
	quit(0)
