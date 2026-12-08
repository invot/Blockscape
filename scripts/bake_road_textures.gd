class_name RoadTextureBaker
extends SceneTree
## Offline bake: turns the raw local-ComfyUI images in assets/generated/roads/source/
## into the tileable albedo + normal pairs the road materials sample.
##
##   "$(bash scripts/godot.sh)" --headless --path . -s res://scripts/bake_road_textures.gd
##
## Every pattern with straight lines (slab joints, brick courses) is drawn here, not
## asked of the image model: a diffusion model cannot keep a joint grid on an exact
## pixel period, and only an exact period tiles. The model supplies surface grain only.
## Prompts and seeds live in assets/CREDITS.md and source/PROMPTS.md. Two images feed
## three materials: the brick grain is the concrete grain recoloured (see _clay_from).

const SIZE := 1024
const SOURCE_DIR := "res://assets/generated/roads/source"
const OUT_DIR := "res://assets/generated/roads"

## Metres covered by one tile; RoadRoot uses the same numbers for its UV scale.
const ASPHALT_TILE_M := 4.0
const SIDEWALK_TILE_M := 3.0  # 2 x 2 slabs of 1.5 m
const BRICK_TILE_M := 1.6  # 8 x 16 bricks of 0.2 x 0.1 m

const SLAB_PX := 512
const JOINT_HALF_PX := 3.0
const BRICK_W_PX := 128
const BRICK_H_PX := 64
const MORTAR_PX := 5.0
const BEVEL_PX := 6.0


func _init() -> void:
	var status := bake(SOURCE_DIR, OUT_DIR)
	quit(status)


static func bake(source_dir: String, out_dir: String) -> int:
	var asphalt := _load_raw(source_dir.path_join("asphalt_raw.png"))
	var concrete := _load_raw(source_dir.path_join("concrete_raw.png"))
	if asphalt == null or concrete == null:
		push_error("RoadTextureBaker: missing raw images in %s" % source_dir)
		return 1

	asphalt = _seamless(_flatten(asphalt))
	_set_mean_luma(asphalt, 0.34)
	concrete = _seamless(_flatten(concrete))
	_set_mean_luma(concrete, 0.66)
	var clay := _clay_from(concrete)

	var outputs: Dictionary = {}
	outputs["asphalt_albedo.png"] = asphalt
	outputs["asphalt_normal.png"] = _normal_from_height(_luma_height(asphalt), 1.6)

	var sidewalk := _sidewalk(concrete)
	outputs["sidewalk_albedo.png"] = sidewalk[0]
	outputs["sidewalk_normal.png"] = _normal_from_height(sidewalk[1], 3.0)

	var brick := _bricks(clay, concrete)
	outputs["path_brick_albedo.png"] = brick[0]
	outputs["path_brick_normal.png"] = _normal_from_height(brick[1], 3.0)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	for file_name: String in outputs:
		var image: Image = outputs[file_name]
		var error := image.save_png(ProjectSettings.globalize_path(out_dir.path_join(file_name)))
		if error != OK:
			push_error("RoadTextureBaker: could not save %s (%d)" % [file_name, error])
			return 1
		print("baked %s" % file_name)
	return 0


static func _load_raw(path: String) -> Image:
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null or image.is_empty():
		return null
	image.convert(Image.FORMAT_RGB8)
	if image.get_width() != SIZE or image.get_height() != SIZE:
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return image


## Remove lighting gradients and vignettes: subtract an 8 x 8 box-averaged field,
## keep the global mean. Leaves grain, kills "photo of a patch" falloff.
static func _flatten(image: Image) -> Image:
	var cells := 8
	var cell := SIZE / cells
	var low := Image.create(cells, cells, false, Image.FORMAT_RGBF)
	var mean := Color(0, 0, 0)
	for cy in cells:
		for cx in cells:
			var sum := Color(0, 0, 0)
			var n := 0
			for y in range(cy * cell, (cy + 1) * cell, 4):
				for x in range(cx * cell, (cx + 1) * cell, 4):
					sum += image.get_pixel(x, y)
					n += 1
			var avg := Color(sum.r / n, sum.g / n, sum.b / n)
			low.set_pixel(cx, cy, avg)
			mean += avg
	mean = Color(mean.r / (cells * cells), mean.g / (cells * cells), mean.b / (cells * cells))
	low.resize(SIZE, SIZE, Image.INTERPOLATE_CUBIC)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var c := image.get_pixel(x, y)
			var l := low.get_pixel(x, y)
			out.set_pixel(x, y, Color(
				clampf(c.r - l.r + mean.r, 0.0, 1.0),
				clampf(c.g - l.g + mean.g, 0.0, 1.0),
				clampf(c.b - l.b + mean.b, 0.0, 1.0)
			))
	return out


## Blend with a half-period roll toward the edges. The rolled copy's edges are the
## original's interior, so they wrap; the roll's own seam sits mid-tile where the
## original wins. Variance-preserving weights stop the blend band going soft.
static func _seamless(image: Image) -> Image:
	var half := SIZE / 2
	var ramp := float(SIZE) * 0.25
	var mean := _mean(image)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		var wy := smoothstep(0.0, ramp, float(mini(y, SIZE - 1 - y)))
		for x in SIZE:
			var wx := smoothstep(0.0, ramp, float(mini(x, SIZE - 1 - x)))
			var w := wx * wy
			var a := image.get_pixel(x, y)
			var b := image.get_pixel((x + half) % SIZE, (y + half) % SIZE)
			var norm := 1.0 / sqrt(w * w + (1.0 - w) * (1.0 - w))
			var c := Color(
				mean.r + ((a.r - mean.r) * w + (b.r - mean.r) * (1.0 - w)) * norm,
				mean.g + ((a.g - mean.g) * w + (b.g - mean.g) * (1.0 - w)) * norm,
				mean.b + ((a.b - mean.b) * w + (b.b - mean.b) * (1.0 - w)) * norm
			)
			out.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
	return out


## Brick grain is the concrete grain recoloured to fired clay: the bricks get their
## variety from per-brick offsets and tones, not from a third generated image.
static func _clay_from(concrete: Image) -> Image:
	var mean := _mean(concrete)
	var base := mean.r * 0.299 + mean.g * 0.587 + mean.b * 0.114
	var clay := Color(0.56, 0.27, 0.19)
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		for x in SIZE:
			var c := concrete.get_pixel(x, y)
			var k := (c.r * 0.299 + c.g * 0.587 + c.b * 0.114) / maxf(base, 0.001)
			k = 1.0 + (k - 1.0) * 1.6
			out.set_pixel(x, y, Color(clampf(clay.r * k, 0.0, 1.0), clampf(clay.g * k, 0.0, 1.0), clampf(clay.b * k, 0.0, 1.0)))
	return out


static func _mean(image: Image) -> Color:
	var sum := Color(0, 0, 0)
	var n := 0
	for y in range(0, SIZE, 4):
		for x in range(0, SIZE, 4):
			sum += image.get_pixel(x, y)
			n += 1
	return Color(sum.r / n, sum.g / n, sum.b / n)


static func _set_mean_luma(image: Image, target: float) -> void:
	var mean := _mean(image)
	var luma := mean.r * 0.299 + mean.g * 0.587 + mean.b * 0.114
	if luma <= 0.001:
		return
	# Desaturate toward neutral grey a little: generated asphalt and concrete drift warm.
	var scale := target / luma
	for y in SIZE:
		for x in SIZE:
			var c := image.get_pixel(x, y)
			var l := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			var g := Color(l, l, l).lerp(c, 0.55)
			image.set_pixel(x, y, Color(
				clampf(g.r * scale, 0.0, 1.0), clampf(g.g * scale, 0.0, 1.0), clampf(g.b * scale, 0.0, 1.0)
			))


static func _luma_height(image: Image) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			var c := image.get_pixel(x, y)
			h[y * SIZE + x] = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
	return h


## OpenGL-convention normal map (Godot's), wrapping at the edges so it tiles.
static func _normal_from_height(height: PackedFloat32Array, strength: float) -> Image:
	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		var up := ((y - 1 + SIZE) % SIZE) * SIZE
		var down := ((y + 1) % SIZE) * SIZE
		var row := y * SIZE
		for x in SIZE:
			var left := (x - 1 + SIZE) % SIZE
			var right := (x + 1) % SIZE
			var dx := (height[row + right] - height[row + left]) * strength
			var dy := (height[down + x] - height[up + x]) * strength
			var n := Vector3(-dx, dy, 1.0).normalized()
			out.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	return out


static func _hash(a: int, b: int, salt: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


## Concrete slabs: joints on an exact 512 px grid, a faint per-slab tone shift, and a
## sunken joint in the height field. Returns [albedo, height].
static func _sidewalk(concrete: Image) -> Array:
	var albedo := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var height := _luma_height(concrete)
	for y in SIZE:
		var jy := float(mini(y % SLAB_PX, SLAB_PX - (y % SLAB_PX)))
		for x in SIZE:
			var jx := float(mini(x % SLAB_PX, SLAB_PX - (x % SLAB_PX)))
			var joint := 1.0 - smoothstep(JOINT_HALF_PX - 1.0, JOINT_HALF_PX + 1.0, minf(jx, jy))
			var tone := 0.96 + 0.08 * _hash(x / SLAB_PX, y / SLAB_PX, 7)
			var c := concrete.get_pixel(x, y) * tone
			c = c.lerp(Color(0.30, 0.30, 0.29), joint * 0.75)
			albedo.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			var i := y * SIZE + x
			height[i] = height[i] * 0.25 + (1.0 - joint) * 0.75
	return [albedo, height]


## Running-bond clay pavers in sand mortar. Each brick samples the clay grain at its
## own offset and carries its own tone, so no two neighbours match. Returns [albedo, height].
static func _bricks(clay: Image, sand: Image) -> Array:
	var albedo := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var height := PackedFloat32Array()
	height.resize(SIZE * SIZE)
	var mortar_tint := Color(0.62, 0.58, 0.52)
	for y in SIZE:
		var row := y / BRICK_H_PX
		var shift := (BRICK_W_PX / 2) if row % 2 == 1 else 0
		var ly := y % BRICK_H_PX
		for x in SIZE:
			var sx := (x + shift) % SIZE
			var column := sx / BRICK_W_PX
			var lx := sx % BRICK_W_PX
			var edge := minf(
				float(mini(lx, BRICK_W_PX - 1 - lx)),
				float(mini(ly, BRICK_H_PX - 1 - ly))
			) - MORTAR_PX * 0.5
			var inside := smoothstep(-0.5, 0.5, edge)
			var bevel := smoothstep(0.0, BEVEL_PX, edge)
			var ox := int(_hash(column, row, 1) * SIZE)
			var oy := int(_hash(column, row, 2) * SIZE)
			var c := clay.get_pixel((x + ox) % SIZE, (y + oy) % SIZE)
			var tone := 0.80 + 0.32 * _hash(column, row, 3)
			var warm := (_hash(column, row, 4) - 0.5) * 0.10
			c = Color(c.r * tone * (1.0 + warm), c.g * tone, c.b * tone * (1.0 - warm))
			c = c * (0.82 + 0.18 * bevel)
			var m := sand.get_pixel(x, y)
			var mortar := Color(m.r * mortar_tint.r * 1.3, m.g * mortar_tint.g * 1.3, m.b * mortar_tint.b * 1.3)
			var out := mortar.lerp(c, inside)
			albedo.set_pixel(x, y, Color(clampf(out.r, 0.0, 1.0), clampf(out.g, 0.0, 1.0), clampf(out.b, 0.0, 1.0)))
			var grain := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			height[y * SIZE + x] = inside * (0.55 + 0.35 * bevel + 0.10 * grain)
	return [albedo, height]
