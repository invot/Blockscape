extends SceneTree
## BM4.2 generator. Rebuilds every plant mesh, material and the variation mask:
##   godot --headless --path . -s res://assets/build_mode/bm4_2_a/generate_vegetation.gd [-- id ...]
## Small plants are drawn here blade by blade. Trees, shrubs, ferns and the two big
## meadow flowers come from the Quaternius nature pack already in the repository,
## with fewer triangles and wind weights. Deterministic: seeds derive from the id.

const Writer := preload("res://assets/build_mode/bm4_2_a/plant_writer.gd")
const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")
const Forest := preload("res://assets/build_mode/bm4_2_a/pack_plants.gd")
const GREEN := [Color("3a5226"), Color("9cb04e")]

var _rng := RandomNumberGenerator.new()
var _plant: Material


func _initialize() -> void:
	_mask()
	var kit := Forest.new()
	kit.make_materials()
	_plant = kit.materials.plant
	var wanted := OS.get_cmdline_user_args()
	for id in Plants.ids():
		if not wanted.is_empty() and str(id) not in wanted:
			continue
		var counts := []
		for variant in Plants.variants(id):
			for lod in Plants.lods(id):
				var mesh := ArrayMesh.new()
				if Forest.SOURCES.has(id):
					kit.build(mesh, id, variant, lod)
				else:
					var writer := Writer.new()
					_rng.seed = hash("%s/%d" % [id, variant])
					call("_" + id, writer, variant, lod)
					writer.commit(mesh, _plant, "plant")
				mesh.resource_name = "%s_%d_%d" % [id, variant, lod]
				mesh.custom_aabb = _room(mesh)
				var file := Plants.path(id, variant, lod)
				ResourceSaver.save(mesh, file, ResourceSaver.FLAG_COMPRESS)
				counts.append(_triangles(mesh))
		print("%s %s" % [id, counts])
	quit(0)


## The box a plant may sweep in the strongest wind, so it is never culled early.
func _room(mesh: ArrayMesh) -> AABB:
	var reach := 0.0
	for s in mesh.get_surface_count():
		var data: PackedByteArray = mesh.surface_get_arrays(s)[Mesh.ARRAY_CUSTOM0]
		for i in range(0, data.size(), 8):
			reach = maxf(reach, data.decode_half(i) + data.decode_half(i + 2) + data.decode_half(i + 4))
	return mesh.get_aabb().grow(reach)


func _triangles(mesh: ArrayMesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		total += mesh.surface_get_array_index_len(s) / 3
	return total


## R broad tint, G dryness, B clump density. Tileable.
func _mask() -> void:
	var layers: Array[Image] = []
	for row: Array in [[4201, 0.011, 3], [4202, 0.017, 3], [4203, 0.045, 2]]:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = row[0]
		noise.frequency = row[1]
		noise.fractal_octaves = row[2]
		layers.append(noise.get_seamless_image(256, 256, false, false, 0.25, true))
	var mask := Image.create(256, 256, false, Image.FORMAT_RGB8)
	for y in 256:
		for x in 256:
			mask.set_pixel(x, y, Color(layers[0].get_pixel(x, y).r, layers[1].get_pixel(x, y).r, layers[2].get_pixel(x, y).r))
	mask.save_png(Plants.MASK)


func _range(a: float, b: float) -> float:
	return _rng.randf_range(a, b)


func _disc(radius: float) -> Vector3:
	return Vector3(1, 0, 0).rotated(Vector3.UP, _range(0, TAU)) * radius * sqrt(_rng.randf())


func _green(low: Color, high: Color) -> Array:
	var shift := _range(-0.1, 0.1)
	return [low.lightened(shift) if shift > 0 else low.darkened(-shift), high.lightened(shift) if shift > 0 else high.darkened(-shift)]


## Rows keep the same random draws at every level, so the far mesh is the near one thinned.
func _clump(w: RefCounted, count: int, keep: int, radius: float, tall: Vector2, reach: Vector2, width: float,
		low: Color, high: Color, sway: float, segments: int) -> void:
	for i in count:
		var base := _disc(radius) + Vector3.DOWN * 0.02
		var outward := atan2(base.z, base.x) + _range(-0.9, 0.9)
		var height := _range(tall.x, tall.y)
		var lean := _range(reach.x, reach.y) * height
		var tint := _green(low, high)
		var phase := _rng.randf()
		if i < keep:
			var wide := width * _wide(count, keep)
			w.blade(base, outward, height, lean, wide, tint[0], tint[1], sway * height, phase, segments, 0.8, sway * height * 0.12)


func _wide(count: int, keep: int) -> float:
	return minf(2.4, pow(float(count) / keep, 0.8))


func _lawn(w: RefCounted, variant: int, lod: int) -> void:
	# Tufts of three or four broad blades. Even spacing would read as stubble.
	var tufts := 15
	for t in tufts:
		var heart := Vector3((t % 4 + _range(0.1, 0.9)) / 4.0 - 0.5, -0.015, (t / 4 + _range(0.1, 0.9)) / 4.0 - 0.5)
		var tint := _green(Color("4b6636"), Color("89a455"))
		var tall: float = _range(0.075, 0.13) * [1.0, 1.2, 0.8][variant]
		for i in 4:
			var yaw := i * 1.6 + _range(-0.5, 0.5)
			var base := heart + Vector3(cos(yaw), 0, sin(yaw)) * _range(0.01, 0.05)
			var height := tall * _range(0.7, 1.15)
			var phase := _rng.randf()
			if (t == tufts - 1 and i > 1) or (lod == 1 and i % 3 != t % 3):
				continue
			w.blade(base, yaw, height, height * _range(0.35, 0.95), 0.034 if lod == 0 else 0.062, tint[0], tint[1], height * 0.42, phase, 1, 1.0, 0.004)


func _tuft(w: RefCounted, variant: int, lod: int) -> void:
	var shape: Array = [[15, 0.10, 0.27], [19, 0.17, 0.2], [12, 0.07, 0.36], [17, 0.24, 0.24]][variant]
	_clump(w, shape[0], shape[0] if lod == 0 else 5, shape[1], Vector2(shape[2] * 0.45, shape[2]), Vector2(0.2, 0.95),
		0.026, Color("344a21"), Color("a5b552"), 0.38, 2 if lod == 0 else 1)


func _meadow(w: RefCounted, variant: int, lod: int) -> void:
	var straw: Color = [Color("c4bd6e"), Color("b5c063"), Color("cfb878")][variant]
	_clump(w, 11, 11 if lod == 0 else 4, 0.17, Vector2(0.42, 0.78), Vector2(0.15, 0.6), 0.034,
		Color("344a21"), Color("a9b856"), 0.34, 2 if lod == 0 else 1)
	for i in 5:
		var base := _disc(0.13)
		var yaw := _range(0, TAU)
		var height := _range(0.74, 1.06)
		var reach := height * _range(0.08, 0.3)
		var phase := _rng.randf()
		if lod == 1 and i > 1:
			continue
		var tip: Vector3 = w.blade(base, yaw, height, reach, 0.012 if lod == 0 else 0.024, Color("52662f"), straw.darkened(0.15), 0.34 * height, phase, 2, 1.0)
		var seed := Color(straw, 0.25)
		w.gem(tip + Vector3.DOWN * 0.05, Vector3(0.017, 0.085, 0.017) * (1.0 if lod == 0 else 1.7), seed, Color(0.34 * height, 0, 0.012, phase))


func _clover(w: RefCounted, variant: int, lod: int) -> void:
	var count := 13
	for i in count:
		var at := _disc(0.25)
		var height := _range(0.035, 0.085)
		var yaw := _range(0, TAU)
		var size := _range(0.026, 0.04)
		var tint: Color = _green(Color("3d6a2c"), Color("5e8f3d"))[1]
		var weight := Color(height * 0.2, 0, 0.003, _rng.randf())
		if lod == 1 and i >= 8:
			continue
		var heart := at + Vector3.UP * height
		if (lod == 0 and i % 3 == 0) or (lod == 1 and i < 4):
			var thin := Vector3(cos(yaw), 0, sin(yaw)) * 0.004
			var foot := at + Vector3.DOWN * 0.01
			var rest := Color(0, 0, 0, weight.a)
			w.tri(w.vertex(foot - thin, Vector3.UP, tint.darkened(0.2), rest), w.vertex(foot + thin, Vector3.UP, tint.darkened(0.2), rest),
				w.vertex(heart, Vector3.UP, tint, weight))
		if lod == 1:
			size *= 1.7
		for k in 3:
			# Three heart-shaped leaflets, pale at the middle.
			var out := Vector3(cos(yaw + k * TAU / 3), 0.12, sin(yaw + k * TAU / 3))
			var side := Vector3(-out.z, 0, out.x)
			var a: int = w.vertex(heart, Vector3.UP, Color("b9cf97"), weight)
			var b: int = w.vertex(heart + (out * 1.1 - side * 0.72) * size, Vector3.UP, tint, weight)
			var c: int = w.vertex(heart + (out * 1.1 + side * 0.72) * size, Vector3.UP, tint.darkened(0.08), weight)
			w.tri(a, b, c)
	for i in [2, 1][variant]:
		var at := _disc(0.22) + Vector3.UP * _range(0.085, 0.12)
		if lod == 0 or i == 0:
			w.gem(at, Vector3.ONE * 0.021, Color("eee4e4", 0.0) if variant == 0 else Color("d79bb4", 0.0), Color(0.02, 0, 0.003, _rng.randf()))


func _lawn_daisy(w: RefCounted, variant: int, lod: int) -> void:
	for i in 7:
		var at := _disc(0.3)
		var height := _range(0.07, 0.15)
		var yaw := _range(0, TAU)
		var phase := _rng.randf()
		var size := _range(0.026, 0.036)
		var petal := Color("fbf6ec", 0.0) if variant == 0 or i % 3 else Color("f3c6d0", 0.0)
		if lod == 1 and i > 4:
			continue
		var tip: Vector3 = w.blade(at, yaw, height, height * 0.25, 0.007 if lod == 0 else 0.016, Color("3f6029"), Color("7fa04a"), height * 0.4, phase, 1)
		if lod == 0:
			w.blade(at, yaw + 2.0, 0.05, 0.07, 0.026, Color("456b2e"), Color("7c9f47"), 0.006, phase, 1)
		var weight := Color(height * 0.4, 0, 0.002, phase)
		w.bloom(tip, size if lod == 0 else size * 1.35, 7 if lod == 0 else 4, petal, Color("f0b92c", 0.0) if lod == 0 else Color(0, 0, 0, 0), 0.12, weight, Vector3(cos(yaw) * 0.3, 1, sin(yaw) * 0.3), yaw)


func _wildflower(w: RefCounted, variant: int, lod: int) -> void:
	var kind: Array = [[Color("e0452f", 0.0), Color("2b2226"), 4, 0.074, 0.55], [Color("4f7fd6", 0.0), Color("35408f"), 8, 0.056, 0.1],
		[Color("f3c52f", 0.0), Color("cf8f1e"), 5, 0.056, 0.35], [Color("a77bd0", 0.0), Color("f3e6a5"), 6, 0.06, 0.2]][variant]
	_clump(w, 9, 9 if lod == 0 else 3, 0.15, Vector2(0.16, 0.36), Vector2(0.3, 0.9), 0.026, Color("36532a"), Color("8aa850"), 0.3, 2 if lod == 0 else 1)
	for i in 6:
		var at := _disc(0.16)
		var yaw := _range(0, TAU)
		var height := _range(0.36, 0.62)
		var phase := _rng.randf()
		var size: float = kind[3] * _range(0.85, 1.2)
		if lod == 1 and i > 3:
			continue
		var tip: Vector3 = w.blade(at, yaw, height, height * _range(0.08, 0.35), 0.009 if lod == 0 else 0.018, Color("40602c"), Color("7d9a48"), height * 0.36, phase, 2 if lod == 0 else 1, 1.0)
		var weight := Color(height * 0.36, 0, 0.006, phase)
		var tilt := Vector3(cos(yaw) * 0.55, 1, sin(yaw) * 0.55)
		w.bloom(tip, size if lod == 0 else size * 1.3, kind[2] if lod == 0 else 4, kind[0], Color(kind[1], 0.02) if lod == 0 else Color(0, 0, 0, 0), kind[4], weight, tilt, yaw)


## Plantain and dock leaves, dandelions.
func _weed(w: RefCounted, variant: int, lod: int) -> void:
	var broad := variant == 1
	var leaves: int = [9, 7, 8][variant]
	for i in leaves:
		var yaw := i * 2.4 + _range(-0.3, 0.3)
		var length := _range(0.13, 0.2) * (1.45 if broad else 1.0)
		var phase := _rng.randf()
		var tint: Color = _green(Color("4d7431"), Color("6f9440") if not broad else Color("5f8a3e"))[1]
		if lod == 1 and i > 4:
			continue
		var out := Vector3(cos(yaw), 0, sin(yaw))
		var rise := 0.5 if broad else 0.22
		var half := length * (0.2 if broad else 0.14) * (1.0 if lod == 0 else 1.25)
		var rows := []
		var sways := []
		for step: Array in ([[0.0, 0.25], [0.35, 1.0], [0.72, 0.8], [1.0, 0.05]] if lod == 0 else [[0.0, 0.25], [0.5, 1.0], [1.0, 0.05]]):
			var t: float = step[0]
			rows.append([out * length * t + Vector3.UP * length * (rise * 2.0 * t - rise * 1.5 * t * t), half * float(step[1])])
			sways.append(length * 0.1 * t * t)
		w.leaf(rows, Vector3(-out.z, 0, out.x), Vector3.UP, tint, tint.lightened(0.2), sways, phase, 0.004)
	if broad:
		for i in 2:
			var at := _disc(0.03)
			var phase := _rng.randf()
			var tip: Vector3 = w.blade(at, _range(0, TAU), 0.46, 0.05, 0.014, Color("5c7a35"), Color("8b5a35"), 0.09, phase, 1)
			_plume(w, tip, Vector3.RIGHT.rotated(Vector3.UP, i * 2.0), 0.24, Color("9c5a37", 0.0), Color(0.09, 0, 0.004, phase), lod)
		return
	for i in 3:
		var at := _disc(0.03)
		var yaw := _range(0, TAU)
		var phase := _rng.randf()
		var height := _range(0.13, 0.25)
		var tip: Vector3 = w.blade(at, yaw, height, height * 0.3, 0.01 if lod == 0 else 0.018, Color("6f8a45"), Color("93a75c"), height * 0.3, phase, 1)
		var weight := Color(height * 0.3, 0, 0.003, phase)
		if variant == 2 and i > 0:
			w.gem(tip, Vector3.ONE * 0.036, Color("e9ebe2", 0.0), weight)
		elif lod == 0:
			w.bloom(tip, 0.034, 9, Color("f4c41f", 0.0), Color("e39a14", 0.0), 0.18, weight, Vector3.UP, yaw)
		else:
			w.gem(tip, Vector3(0.04, 0.02, 0.04), Color("f4c41f", 0.0), weight)


## Fountain grass, blue fescue, pampas.
func _ornamental(w: RefCounted, variant: int, lod: int) -> void:
	match variant:
		0: _clump(w, 26, 26 if lod == 0 else 9, 0.1, Vector2(0.5, 0.75), Vector2(0.5, 1.05), 0.022, Color("41592a"), Color("a9b562"), 0.3, 3 if lod == 0 else 2)
		1: _clump(w, 44, 44 if lod == 0 else 13, 0.08, Vector2(0.2, 0.33), Vector2(0.25, 1.1), 0.013, Color("4a6a63"), Color("a6c3bd"), 0.24, 2 if lod == 0 else 1)
		2: _clump(w, 28, 28 if lod == 0 else 9, 0.16, Vector2(0.75, 1.15), Vector2(0.4, 0.95), 0.026, Color("4b6432"), Color("b3bd78"), 0.26, 3 if lod == 0 else 2)
	if variant == 1:
		return
	var tint := Color("c98f86", 0.0) if variant == 0 else Color("efe3c6", 0.0)
	var scale := 1.0 if variant == 0 else 1.75
	for i in 7:
		var yaw := i * 2.4 + _range(-0.3, 0.3)
		var height := _range(0.7, 0.88) * (1.0 if variant == 0 else 1.75)
		var phase := _rng.randf()
		var reach := height * _range(0.16, 0.42) * (1.0 if variant == 0 else 0.6)
		if lod == 1 and i > 3:
			continue
		var tip: Vector3 = w.blade(_disc(0.06), yaw, height, reach, 0.01 * scale, Color("66793f"), Color("bca779"), 0.28 * height, phase, 2, 1.0)
		var out := Vector3(cos(yaw), 0, sin(yaw))
		var weight := Color(0.28 * height, 0, 0.012, phase)
		_plume(w, tip, out, 0.17 * scale, tint, weight, lod)


## A drooping, feathery head: short pointed blades fanned along the end of a stem.
func _plume(w: RefCounted, tip: Vector3, out: Vector3, length: float, tint: Color, weight: Color, lod: int) -> void:
	var side := Vector3(-out.z, 0, out.x)
	var count := 9 if lod == 0 else 5
	for i in count:
		var t := float(i) / count
		var root := tip + Vector3.DOWN * length * 0.75 * (1.0 - t) + out * length * 0.12 * t
		var turn := i * 2.4
		var away := (out * (cos(turn) * 0.42 + 0.2) + side * sin(turn) * 0.42) * (1.1 - 0.5 * t)
		var end := root + (Vector3.UP * 0.72 + away) * length * (0.62 if lod == 0 else 0.95)
		var across := (end - root).cross(Vector3(cos(turn), 0.2, sin(turn))).normalized() * length * (0.1 if lod == 0 else 0.17)
		var middle := root.lerp(end, 0.45)
		var low := tint.darkened(0.22 * (1.0 - t))
		var normal := Vector3.UP + away
		var a: int = w.vertex(root, normal, low, weight)
		var b: int = w.vertex(middle - across, normal, tint, weight)
		var c: int = w.vertex(middle + across, normal, tint, weight)
		var d: int = w.vertex(end, normal, tint.lightened(0.22), weight)
		w.tri(a, b, c)
		w.tri(b, d, c)
