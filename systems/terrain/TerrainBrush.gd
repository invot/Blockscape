class_name TerrainBrush
extends RefCounted
## One terrain stroke's maths (skills/02-terrain.md §3).
##
## A stroke is a pure function of (heightmap, mode, centre, radius, strength, dt):
## no RNG, no time-of-day, no frame rate — the tool feeds it fixed 1/30 s ticks.
## Output is clamped to the config's height range and the moved volume is measured
## per pixel so the tooltip and the command charge the same number.

enum Mode {
	RAISE, LOWER, FLATTEN, SMOOTH, WATER,
	CLIFF, HILLS, DESERT, PLAZA, TRAIL, RIVER, LAKE, BEACH,
	WOODLAND, EVERGREENS, ORCHARD, FLOWERS, CLEARING,
}

const MODE_LABELS: Array[String] = [
	"Raise", "Lower", "Flatten", "Smooth", "Water",
	"Cliff", "Rolling hills", "Desert", "Plaza", "Trail", "River", "Lake", "Beach",
	"Woodland", "Evergreens", "Orchard", "Mixed planting", "Clearing",
]
## Names of modes in older actions.
const OLD_LABELS := {"Wildflowers": Mode.FLOWERS}
const DEFAULT_RADII := [10, 10, 10, 10, 10, 15, 32, 30, 10, 2, 9, 27, 13, 22, 20, 16, 3, 10]
## Stored alpha values reserve five bits for the density within a plant mix.
## FLOWERS is the meadow of older districts; the brush paints GARDEN now (BM8.2).
enum Mix { NONE, WOODLAND, EVERGREENS, ORCHARD, FLOWERS, SCRUB, GARDEN }
## Share of the chosen density that one stroke of garden planting adds.
const GARDEN_GAIN := 0.4
var _influence := PackedByteArray()
var _noise := FastNoiseLite.new()
## A stalled frame must not move a whole hillside; one tick is at most 0.1 s.
const MAX_TICK_SECONDS := 0.1

static var _falloff_lut := PackedFloat32Array()
static var _falloff_lut_squared := PackedFloat32Array()

var mode: int = Mode.RAISE
var radius: float = 10.0
var strength: float = 0.5
var water_depth: float = TerrainConfig.DEFAULT_WATER_DEPTH
var center: Vector2 = Vector2.ZERO
var target_height: float = 0.0
## One byte per heightmap pixel, non-zero where the brush must not move the ground.
## Empty means nothing is protected.
var protected_mask := PackedByteArray()
## Garden planting: take away instead of adding, and the exact edges of what stands there.
var removes := false
var ground_cover: GroundCover = null


## 64-entry falloff table, built once: w = 1 - smoothstep(0, 1, d).
static func falloff_lut() -> PackedFloat32Array:
	if _falloff_lut.is_empty():
		var lut := PackedFloat32Array()
		lut.resize(TerrainConfig.BRUSH_FALLOFF_ENTRIES)
		for index in TerrainConfig.BRUSH_FALLOFF_ENTRIES:
			var distance := float(index) / float(TerrainConfig.BRUSH_FALLOFF_ENTRIES - 1)
			lut[index] = 1.0 - smoothstep(0.0, 1.0, distance)
		_falloff_lut = lut
	return _falloff_lut


## LUT lookup instead of a per-pixel pow/smoothstep (skills/02 §3).
static func weight_at(distance_ratio: float) -> float:
	if distance_ratio <= 0.0:
		return 1.0
	if distance_ratio >= 1.0:
		return 0.0
	var lut := falloff_lut()
	return lut[int(distance_ratio * float(lut.size() - 1))]


## The same 64 weights indexed by the SQUARED distance ratio. The brush loop has
## d² for free and would otherwise pay a sqrt per pixel just to look the weight up.
static func falloff_lut_squared() -> PackedFloat32Array:
	if _falloff_lut_squared.is_empty():
		var lut := falloff_lut()
		var squared := PackedFloat32Array()
		squared.resize(lut.size())
		var last := float(lut.size() - 1)
		for index in lut.size():
			squared[index] = lut[int(sqrt(float(index) / last) * last)]
		_falloff_lut_squared = squared
	return _falloff_lut_squared


func clamp_settings() -> void:
	radius = clampf(radius, TerrainConfig.MIN_BRUSH_RADIUS, TerrainConfig.MAX_BRUSH_RADIUS)
	strength = clampf(strength, 0.0, 1.0)
	water_depth = clampf(water_depth, 0.1, 12.0)


## Capture the stroke origin and the FLATTEN target on the first tick.
func begin(canvas: TerrainCanvas, at: Vector2) -> void:
	center = at
	target_height = canvas.get_height_at(at.x, at.y)
	if is_stamp():
		_influence.resize(canvas.get_resolution() ** 2)
		_influence.fill(0)
		_noise.seed = TerrainCanvas.LANDSCAPE_SEED
		_noise.frequency = 0.042
		_noise.fractal_octaves = 3


func is_stamp() -> bool:
	return mode >= Mode.CLIFF


## Modes that work in the garden of a built lot, because they never move the ground.
func is_garden() -> bool:
	return mode == Mode.FLOWERS or mode == Mode.CLEARING


## Whether something stands on the middle of a pixel. The mask is a pixel wider than walls and
## kerbs are, and flowers may grow right up to those.
func _is_taken(canvas: TerrainCanvas, value: int, p: Vector2) -> bool:
	if value == ProtectionMap.KEEP_CLEAR and (ground_cover == null or ground_cover.stands_on(p)):
		return true
	return mode == Mode.FLOWERS and canvas.relief.clears(p, -canvas.get_pixel_spacing() * 0.5, 0.0)


## Stamps take the strongest coverage of the stroke, measured against the original
## terrain. Dwelling or doubling back never stacks a second hill or digs a deeper bank.
func stamp(canvas: TerrainCanvas, heights: PackedFloat32Array, paint: Image) -> Dictionary:
	var rect := get_pixel_rect(canvas)
	var values := canvas.get_height_region(rect)
	var spacing := canvas.get_pixel_spacing()
	var origin := canvas.pixel_to_world(rect.position.x, rect.position.y)
	var water := canvas.get_water_level()
	var cut := 0.0
	var fill := 0.0
	var changed := 0
	var painted := false
	var garden := is_garden()
	for row in rect.size.y:
		for col in rect.size.x:
			var local := Vector2i(col, row)
			var pixel := rect.position + local
			var key := pixel.y * canvas.get_resolution() + pixel.x
			if _influence[key] == 255 or (not garden and not protected_mask.is_empty() and protected_mask[key] != 0):
				continue
			var p := origin + Vector2(local) * spacing
			var d := p.distance_to(center) / radius
			if d >= 1.0:
				continue
			var n := _noise.get_noise_2dv(p) if mode <= Mode.BEACH else 0.0
			var w := 1.0 - smoothstep(0.68, 1.0, d)
			match mode:
				Mode.CLIFF:
					w = 1.0 - smoothstep(0.70, 0.94, d + 0.16 * n)
				Mode.HILLS, Mode.DESERT:
					w = 1.0 - smoothstep(0.25, 1.0, d)
				Mode.RIVER, Mode.LAKE:
					var edge := d + n * (0.28 if mode == Mode.LAKE else 0.17)
					w = 1.0 - smoothstep(0.44 if mode == Mode.RIVER else 0.52, 0.91, edge)
			var coverage := roundi(255.0 * w)
			if coverage <= _influence[key]:
				continue
			if garden and _is_taken(canvas, protected_mask[key] if not protected_mask.is_empty() else 0, p):
				continue
			_influence[key] = coverage
			var initial := heights[key]
			var goal := initial
			var tint := Color(0, 0, 0, 0)
			var mix_id := Mix.NONE
			match mode:
				Mode.CLIFF:
					goal = maxf(initial, target_height + strength * (15.0 + n))
				Mode.HILLS:
					goal += strength * maxf(0.0, 7.0 + 12.0 * n)
				Mode.DESERT:
					goal += strength * (1.1 + sin(0.32 * p.x + 0.12 * p.y + n * 2.3))
					tint.r = 1.0
					mix_id = Mix.SCRUB
				Mode.PLAZA:
					goal = target_height
					tint.g = 1.0
				Mode.TRAIL:
					tint.b = 1.0
				Mode.RIVER, Mode.LAKE:
					goal = minf(initial, water - water_depth)
					tint.r = 0.88
				Mode.BEACH:
					goal = minf(initial, water + 0.22 + 0.13 * n)
					tint.r = 1.0
				Mode.WOODLAND: mix_id = Mix.WOODLAND
				Mode.EVERGREENS: mix_id = Mix.EVERGREENS
				Mode.ORCHARD: mix_id = Mix.ORCHARD
				Mode.FLOWERS: mix_id = Mix.GARDEN
			var i := row * rect.size.x + col
			var after := clampf(lerpf(initial, goal, w), canvas.get_min_height(), canvas.get_max_height())
			var delta := after - values[i]
			values[i] = after
			cut += maxf(0.0, -delta)
			fill += maxf(0.0, delta)
			if mode == Mode.FLOWERS:
				painted = _plant_garden(canvas, pixel, paint.get_pixelv(pixel), w) or painted
			elif mode != Mode.HILLS and mode != Mode.CLIFF:
				var old := paint.get_pixelv(pixel)
				var color := old.lerp(tint, w)
				color.a = old.a if w < 0.25 else 0.0
				if mix_id != Mix.NONE and w >= 0.25:
					color.a8 = mix_id * 32 + roundi(31.0 * w * strength)
				canvas.cover.set_pixelv(pixel, color)
				painted = true
			changed += 1
	if cut + fill > 0.0:
		canvas.set_height_region(rect, values)
	if painted:
		canvas.paint_changed(rect)
	return {"rect": canvas.get_pixel_world_rect(rect), "pixel_rect": rect,
		"cut_m3": cut * spacing * spacing, "fill_m3": fill * spacing * spacing, "pixels_changed": changed}


## Each stroke adds to what grew there before it, up to the chosen density and never less.
## Paint of the ground stays: flowers can grow in a desert.
func _plant_garden(canvas: TerrainCanvas, pixel: Vector2i, old: Color, w: float) -> bool:
	var old_mix := old.a8 >> 5
	var before := (old.a8 & 31) if old_mix in [Mix.GARDEN, Mix.FLOWERS] else 0
	if w < 0.25 or (removes and before == 0):
		return false
	var color := old
	if removes:
		color.a8 = 0
	else:
		var most := 31.0 * strength
		color.a8 = Mix.GARDEN * 32 + clampi(maxi(before, mini(before + ceili(most * GARDEN_GAIN * w), roundi(most * w))), 1, 31)
	canvas.cover.set_pixelv(pixel, color)
	return true


## Pixel rectangle the disc can touch this tick. The tool captures the undo bytes
## for this rect BEFORE calling tick(), so the snapshot is always pre-edit.
func get_pixel_rect(canvas: TerrainCanvas) -> Rect2i:
	var last := canvas.get_resolution() - 1
	var pixel_center := canvas.world_to_pixel(center.x, center.y)
	var pixel_radius := radius / canvas.get_pixel_spacing()
	var x0 := clampi(int(floor(pixel_center.x - pixel_radius)), 0, last)
	var x1 := clampi(int(ceil(pixel_center.x + pixel_radius)), 0, last)
	var y0 := clampi(int(floor(pixel_center.y - pixel_radius)), 0, last)
	var y1 := clampi(int(ceil(pixel_center.y + pixel_radius)), 0, last)
	return Rect2i(x0, y0, maxi(1, x1 - x0 + 1), maxi(1, y1 - y0 + 1))


## Apply one fixed-dt tick. Returns the affected world rect and the moved volume.
func tick(canvas: TerrainCanvas, tick_seconds: float) -> Dictionary:
	var result := {
		"rect": Rect2(center, Vector2.ZERO),
		"pixel_rect": Rect2i(),
		"cut_m3": 0.0,
		"fill_m3": 0.0,
		"pixels_changed": 0,
	}
	if tick_seconds <= 0.0 or canvas == null:
		return result

	clamp_settings()
	var step := minf(tick_seconds, MAX_TICK_SECONDS)
	var pixel_rect := get_pixel_rect(canvas)
	var values := canvas.get_height_region(pixel_rect)
	if values.is_empty():
		return result

	var columns := pixel_rect.size.x
	var rows := pixel_rect.size.y
	var source := values.duplicate() if mode == Mode.SMOOTH else PackedFloat32Array()
	var spacing := canvas.get_pixel_spacing()
	var pixel_area := spacing * spacing
	var amount := step * strength * TerrainConfig.BRUSH_MAX_RATE
	var min_height := canvas.get_min_height()
	var max_height := canvas.get_max_height()
	var cut := 0.0
	var fill := 0.0
	var changed := 0
	# Hot loop (skills/02 §7: < 3 ms at r40): step the world coordinates instead of
	# a pixel_to_world() call per pixel, and index a squared-ratio falloff table so
	# the loop pays no sqrt and no static call. The slot can land one 1/63 step below
	# weight_at(sqrt(ratio_sq)) because the truncation happens before the sqrt: a
	# 1.6 % weight difference, inside the 64-entry table's own resolution.
	var world_origin := canvas.pixel_to_world(float(pixel_rect.position.x), float(pixel_rect.position.y))
	var inv_radius_sq := 1.0 / (radius * radius)
	var falloff := falloff_lut_squared()
	var last_lut := float(falloff.size() - 1)
	var center_x := center.x
	var center_z := center.y
	var resolution := canvas.get_resolution()
	var masked := protected_mask.size() == resolution * resolution

	for row in rows:
		var offset_z := world_origin.y + float(row) * spacing - center_z
		var row_base := row * columns
		for column in columns:
			var offset_x := world_origin.x + float(column) * spacing - center_x
			var ratio_sq := (offset_x * offset_x + offset_z * offset_z) * inv_radius_sq
			if ratio_sq >= 1.0:
				continue
			if masked and protected_mask[(pixel_rect.position.y + row) * resolution + pixel_rect.position.x + column] != 0:
				continue
			var index := row_base + column
			var weight := falloff[int(ratio_sq * last_lut)]
			var before: float = values[index]
			var after: float = before

			if mode == Mode.RAISE:
				after = before + amount * weight
			elif mode == Mode.LOWER:
				after = before - amount * weight
			elif mode == Mode.FLATTEN:
				var delta := absf(before - target_height)
				var blend := clampf(amount * weight / maxf(delta, 0.001), 0.0, 1.0)
				after = lerpf(before, target_height, blend)
			elif mode == Mode.SMOOTH:
				after = lerpf(before, _blur(source, columns, rows, column, row), clampf(weight * strength, 0.0, 1.0))
			elif mode == Mode.WATER:
				var bed := minf(before, canvas.get_water_level() - water_depth)
				after = lerpf(before, bed, weight)

			after = clampf(after, min_height, max_height)
			if after == before:
				continue
			values[index] = after
			changed += 1
			var delta_height := after - before
			if delta_height > 0.0:
				fill += delta_height * pixel_area
			else:
				cut += -delta_height * pixel_area

	if changed == 0:
		return result

	canvas.set_height_region(pixel_rect, values)
	result["rect"] = canvas.get_pixel_world_rect(pixel_rect)
	result["pixel_rect"] = pixel_rect
	result["cut_m3"] = cut
	result["fill_m3"] = fill
	result["pixels_changed"] = changed
	return result


## 3 × 3 box blur of the pre-tick region, clamped at the region border.
func _blur(source: PackedFloat32Array, columns: int, rows: int, column: int, row: int) -> float:
	var total := 0.0
	for offset_row in range(-1, 2):
		var sample_row := clampi(row + offset_row, 0, rows - 1)
		for offset_column in range(-1, 2):
			var sample_column := clampi(column + offset_column, 0, columns - 1)
			total += source[sample_row * columns + sample_column]
	return total / 9.0
