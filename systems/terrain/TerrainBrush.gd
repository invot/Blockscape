class_name TerrainBrush
extends RefCounted
## One terrain stroke's maths (skills/02-terrain.md §3).
##
## A stroke is a pure function of (heightmap, mode, centre, radius, strength, dt):
## no RNG, no time-of-day, no frame rate — the tool feeds it fixed 1/30 s ticks.
## Output is clamped to the config's height range and the moved volume is measured
## per pixel so the tooltip and the command charge the same number.

enum Mode { RAISE, LOWER, FLATTEN, SMOOTH, WATER }

const MODE_LABELS: Array[String] = ["Raise", "Lower", "Flatten", "Smooth", "Water"]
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
