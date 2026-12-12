class_name VitalsModule
extends HBoxContainer
## Five vertical pip meters with their icons beneath, docked at the right end of the
## bottom panel (HUD v2 §8.2). Whole map, no trends. The treasury, the date and the
## clock moved to MoneyPanel; this module is meters only.
##
## The five meters have no core source (CR-008: GameState owns no vitals).
## VitalsFeed reads them from the metrics, parcel and utility services once a
## second, weighted by residents; set_vitals() feeds them. They start empty — an
## empty district has no reading, never a made-up one — and animate to new values
## over 220 ms, never a snap. advance() steps both without a rendered frame.
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const METER_ANIMATION := 0.22
const MAX_STEPS_PER_FRAME := 4
## The civic fields recompute at 5 Hz at most and sentiment publishes slower; a
## 1 Hz read is plenty and keeps the per-parcel walk off the frame budget.
const FEED_HZ := 1.0

var _vitals: Array[Dictionary] = [
	{"label": "Happy", "icon": &"ti-mood-smile"},
	{"label": "Safety", "icon": &"ti-shield-check"},
	{"label": "School", "icon": &"ti-school"},
	{"label": "Green", "icon": &"ti-leaf"},
	{"label": "Water", "icon": &"ti-droplet"},
]
var _meters: Array[PipMeter] = []
## One row per meter; its tooltip names the meter and says its current reading.
var _rows: Array[Control] = []

var _meter_from: Array[float] = []
var _meter_target: Array[float] = []
var _meter_elapsed := 1.0
## Primed so the first frame reads the services instead of waiting a second.
var _feed_accumulator := 1.0 / FEED_HZ
## Off in tests that drive set_vitals() directly.
var auto_feed := true
var _feed_residents := 0
var _feed_available := false


func _ready() -> void:
	add_theme_constant_override("separation", Tokens.STATUS_GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	set_process(true)


func _process(delta: float) -> void:
	advance(delta)


## The feed and the meter animation in one step, for tests and for _process.
func advance(delta: float) -> void:
	_advance_feed(delta)
	advance_meters(delta)


func _advance_feed(delta: float) -> void:
	if not auto_feed:
		return
	_feed_accumulator += maxf(delta, 0.0)
	if _feed_accumulator < 1.0 / FEED_HZ:
		return
	_feed_accumulator = 0.0
	apply_reading(VitalsFeed.compute())


## Show one VitalsFeed reading: animate the meters to its values when they moved
## and say the reading (or that nobody lives here yet) in every tooltip.
func apply_reading(reading: Dictionary) -> void:
	_feed_residents = int(reading.get("residents", 0))
	_feed_available = bool(reading.get("available", false))
	var values: Array = reading.get("values", [])
	var changed := false
	for i in _meters.size():
		var target := _meters[i].value if _meter_target.size() <= i else _meter_target[i]
		var next := clampf(float(values[i]) if i < values.size() else 0.0, 0.0, 1.0)
		if absf(next - target) > 0.001:
			changed = true
	if changed:
		set_vitals(values)
	_update_tooltips(values)


func get_tooltip_texts() -> Array[String]:
	var out: Array[String] = []
	for row in _rows:
		out.append(row.tooltip_text)
	return out


func _update_tooltips(values: Array) -> void:
	for i in _rows.size():
		var label := String(_vitals[i]["label"])
		if not _feed_available:
			_rows[i].tooltip_text = "%s · no data yet" % label
		elif _feed_residents <= 0:
			_rows[i].tooltip_text = "%s · no residents yet" % label
		else:
			var value := float(values[i]) if i < values.size() else 0.0
			_rows[i].tooltip_text = "%s · %d%%" % [label, roundi(value * 100.0)]


## Animate the five meters to these values over 220 ms (P1.5 item 2).
func set_vitals(values: Array) -> void:
	if _meters.is_empty():
		return
	_meter_from.clear()
	_meter_target.clear()
	for i in _meters.size():
		var current := _meters[i].value
		var target := current
		if i < values.size():
			target = clampf(float(values[i]), 0.0, 1.0)
		_meter_from.append(current)
		_meter_target.append(target)
	_meter_elapsed = 0.0


func advance_meters(delta: float) -> void:
	if _meter_target.is_empty() or _meter_elapsed >= 1.0:
		return
	_meter_elapsed = minf(1.0, _meter_elapsed + maxf(delta, 0.0) / METER_ANIMATION)
	var eased := 1.0 - pow(1.0 - _meter_elapsed, 3.0)
	for i in mini(_meters.size(), _meter_target.size()):
		_meters[i].value = lerpf(_meter_from[i], _meter_target[i], eased)


func is_animating() -> bool:
	return _meter_elapsed < 1.0


func get_targets() -> Array[float]:
	return _meter_target.duplicate()


func get_meters() -> Array[PipMeter]:
	return _meters


func _build() -> void:
	if not _meters.is_empty():
		return

	# Five short vertical meters side by side, each with its icon beneath it; the
	# label and the reading live in the column's tooltip (user decision 2026-12-10).
	var meters := HBoxContainer.new()
	meters.add_theme_constant_override("separation", 12)
	meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meters.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(meters)

	for i in _vitals.size():
		var spec: Dictionary = _vitals[i]
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 6)
		column.mouse_filter = Control.MOUSE_FILTER_PASS
		column.tooltip_text = "%s · no data yet" % String(spec["label"])
		_rows.append(column)
		meters.add_child(column)

		var meter := PipMeter.new()
		meter.vertical = true
		meter.value = 0.0
		meter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(meter)
		_meters.append(meter)

		var icon := _make_icon(spec["icon"])
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(icon)


func _make_icon(icon_name: StringName) -> TextureRect:
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = Icons.get_icon(icon_name)
	# EXPAND_IGNORE_SIZE keeps the 48 px SVG from becoming a 48 px row height.
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(Tokens.VITAL_ICON, Tokens.VITAL_ICON)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var material := ShaderMaterial.new()
	material.shader = ICON_TINT
	material.set_shader_parameter("tint", Tokens.INK_700)
	icon.material = material
	return icon
