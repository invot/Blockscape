class_name MetricOverlayProvider
extends RefCounted
## One OverlayService provider per metric (contract §5c). It owns no data: every
## call resolves `&"metrics"` through ServiceLocator, so a missing service means a
## null heatmap and the HUD's honest "no data yet" state, never an error.
##
## The heatmap is an ImageTexture of one RGBA pixel per field cell, coloured
## through a per-metric LUT. It is cached against the service revision, so the
## legend's 2 Hz poll rebuilds only when a recompute actually changed a value.

var overlay_id: StringName = &""
var field_id: StringName = &""
var label: String = ""
var range_min := 0.0
var range_max := 100.0
var ramp: Array = []

var _texture: ImageTexture = null
var _cached_revision := -1
var _cached_service: Object = null
var _lut_color := PackedColorArray() ## 256-entry ramp, built once


func _init(spec: Dictionary) -> void:
	overlay_id = StringName(spec.get("id", &""))
	field_id = StringName(spec.get("field", overlay_id))
	label = String(spec.get("label", String(overlay_id).capitalize()))
	range_min = float(spec.get("min", 0.0))
	range_max = float(spec.get("max", 100.0))
	var raw_ramp: Variant = spec.get("ramp", [])
	if raw_ramp is Array:
		ramp = raw_ramp as Array


# --- OverlayService provider contract §5c -----------------------------------

func get_overlay_group() -> StringName:
	return &"info"


func get_overlay_label() -> String:
	return label


## Null when there is no service or no field: the caller shows "no data yet".
func get_heatmap() -> Texture2D:
	var metrics := ServiceLocator.get_service(&"metrics")
	if metrics == null:
		_texture = null
		_cached_revision = -1
		_cached_service = null
		return null
	var revision: int = metrics.call("get_revision")
	if _texture != null and _cached_revision == revision and _cached_service == metrics:
		return _texture
	var image := _build_image(metrics)
	if image == null:
		return null
	_texture = ImageTexture.create_from_image(image)
	_cached_revision = revision
	_cached_service = metrics
	return _texture


## The image behind get_heatmap(), without a renderer round-trip: a 10,000-cell
## ramp result is readable (and testable) as pixels even headless. Null when there
## is no service or no field, the same "no data yet" answer as get_heatmap().
func build_image() -> Image:
	var metrics := ServiceLocator.get_service(&"metrics")
	if metrics == null:
		return null
	return _build_image(metrics)


## One service passed in, so the cache key and the pixels of a get_heatmap()
## answer come from the same snapshot.
func _build_image(metrics: Object) -> Image:
	var field: PackedFloat32Array = metrics.call("get_field", field_id)
	if field.is_empty():
		return null
	var side := int(round(sqrt(float(field.size()))))
	if side <= 0 or side * side != field.size():
		return null

	var span := range_max - range_min
	if absf(span) < 0.0001:
		span = 1.0
	_ensure_lut()
	var bytes := PackedByteArray()
	bytes.resize(field.size() * 4)
	for index in field.size():
		var value := clampf((field[index] - range_min) / span, 0.0, 1.0)
		var colour := _lut_color[clampi(int(round(value * 255.0)), 0, 255)]
		var offset := index * 4
		bytes[offset] = int(round(colour.r * 255.0))
		bytes[offset + 1] = int(round(colour.g * 255.0))
		bytes[offset + 2] = int(round(colour.b * 255.0))
		bytes[offset + 3] = int(round(colour.a * 255.0))
	var image := Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, bytes)
	if image == null or image.is_empty():
		return null
	return image


## Per-pixel ramp lookup: a heatmap is 10,000 cells, and a lerp per cell is
## visible work at 2 Hz. The table is the same maths, done 256 times.
func _ensure_lut() -> void:
	if _lut_color.size() == 256:
		return
	_lut_color.resize(256)
	for index in 256:
		_lut_color[index] = _sample_ramp(float(index) / 255.0)


func _sample_ramp(value: float) -> Color:
	if ramp.is_empty():
		return Color(0.5, 0.5, 0.5, 1.0)
	var stops := ramp.size()
	if stops == 1:
		return ramp[0] as Color
	var scaled := clampf(value, 0.0, 1.0) * float(stops - 1)
	var lower := mini(int(floor(scaled)), stops - 2)
	var blend := scaled - float(lower)
	return (ramp[lower] as Color).lerp(ramp[lower + 1] as Color, blend)
