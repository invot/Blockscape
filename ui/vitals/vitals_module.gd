class_name VitalsModule
extends HBoxContainer
## Five vertical pip meters with their icon beneath, docked at the right end of the
## bottom panel (HUD v2 §8.2). Whole map, no trends. The treasury, the date and the
## clock moved to MoneyPanel; this module is meters only.
##
## The five meters have no core source (CR-008: GameState owns no vitals).
## VitalsFeed reads them from the metrics, parcel and utility services once a
## second, weighted by residents; set_vitals() feeds them. They start empty — an
## empty district has no reading, never a made-up one — and animate to new values
## over 220 ms, never a snap. advance() steps both without a rendered frame.
##
## UX2.1 (F14): every meter shows its reading as a number under the pips ("72%", or
## "—" with no residents). Each column is a button: clicking it toggles the overlay
## that explains it through OverlayService, where that overlay exists; with no
## provider for the overlay the column keeps the reading but drops the clickable
## look (arrow cursor, no hover fill). The tooltip says the reading, then one
## sentence on what raises the value, from the real inputs the metrics and
## sentiment lanes read.
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const METER_ANIMATION := 0.22
const MAX_STEPS_PER_FRAME := 4
## The civic fields recompute at 5 Hz at most and sentiment publishes slower; a
## 1 Hz read is plenty and keeps the per-parcel walk off the frame budget.
const FEED_HZ := 1.0
const NO_READING := "—"
const ROW_WIDTH := Tokens.HIT_SIZE
const ROW_RADIUS := 8

## The overlay that explains each meter. Happy has no sentiment overlay of its own;
## Land value is the desirability field built from the same noise, pollution,
## safety, education and access inputs, so it is the one that explains it.
const HAPPY_OVERLAY := &"land_value"
const SAFETY_OVERLAY := &"safety"
const SCHOOL_OVERLAY := &"education"
const GREEN_OVERLAY := &"pollution"
const WATER_OVERLAY := &"grids"

## One row per meter: label, icon, explaining overlay id and the one sentence on
## what raises it. The sentences follow the real model inputs:
##   Happy  - SentimentScorer: noise, pollution, nearest shop, canopy, commute,
##            utility reliability (power, water, sewage)
##   Safety - MetricModels: street lighting, building lighting, parks, road access
##   School - MetricModels: school catchment and library coverage
##   Green  - MetricModels: 100 - pollution (industry and busy roads)
##   Water  - VitalsFeed: share of residents whose lot is served with water
var _vitals: Array[Dictionary] = [
	{
		"label": "Happy", "icon": &"ti-mood-smile", "overlay": HAPPY_OVERLAY,
		"why": "Rises with quiet streets, clean air, nearby shops, green cover, short commutes and reliable power and water.",
	},
	{
		"label": "Safety", "icon": &"ti-shield-check", "overlay": SAFETY_OVERLAY,
		"why": "Rises with lit streets, lit buildings, parks and a short distance to a road, and falls near industry.",
	},
	{
		"label": "School", "icon": &"ti-school", "overlay": SCHOOL_OVERLAY,
		"why": "Rises when a school and a library are close to homes.",
	},
	{
		"label": "Green", "icon": &"ti-leaf", "overlay": GREEN_OVERLAY,
		"why": "Rises when homes are far from industry and busy roads.",
	},
	{
		"label": "Water", "icon": &"ti-droplet", "overlay": WATER_OVERLAY,
		"why": "Rises when every home's lot is connected to the water network.",
	},
]
var _meters: Array[PipMeter] = []
## One clickable column per meter, its reading label and its tooltip live here.
var _rows: Array[Button] = []
var _value_labels: Array[Label] = []

var _meter_from: Array[float] = []
var _meter_target: Array[float] = []
var _meter_elapsed := 1.0
## Primed so the first frame reads the services instead of waiting a second.
var _feed_accumulator := 1.0 / FEED_HZ
## Off in tests that drive set_vitals() directly.
var auto_feed := true
var _feed_residents := 0
var _feed_available := false
## True while the meters hold a real reading to show as a number; false reads "—".
var _has_values := false


func _ready() -> void:
	add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	if not EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.connect(_on_overlay_toggled)
	_sync_overlay_states()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)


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
	# Providers may register or go away after the HUD mounts; keep the clickable
	# look and the tooltips in step with what OverlayService can toggle.
	_sync_overlay_states()


## Show one VitalsFeed reading: animate the meters to its values when they moved
## and say the reading (or that nobody lives here yet) in every tooltip.
func apply_reading(reading: Dictionary) -> void:
	_feed_residents = int(reading.get("residents", 0))
	_feed_available = bool(reading.get("available", false))
	var values: Array = reading.get("values", [])
	var has_reading := _feed_available and _feed_residents > 0
	var changed := false
	for i in _meters.size():
		var target := _meters[i].value if _meter_target.size() <= i else _meter_target[i]
		var next := clampf(float(values[i]) if i < values.size() else 0.0, 0.0, 1.0)
		if absf(next - target) > 0.001:
			changed = true
	if changed:
		set_vitals(values, has_reading)
	else:
		_has_values = has_reading
		_refresh_value_labels()
	_refresh_tooltips()


func get_tooltip_texts() -> Array[String]:
	var out: Array[String] = []
	for row in _rows:
		out.append(row.tooltip_text)
	return out


## The reading under each meter: "72%", or "—" when there is no residents' reading.
func get_value_texts() -> Array[String]:
	var out: Array[String] = []
	for label in _value_labels:
		out.append(label.text)
	return out


func get_value_labels() -> Array[Label]:
	return _value_labels.duplicate()


## The meter columns, in meter order (Happy, Safety, School, Green, Water).
func get_meter_rows() -> Array[Button]:
	var out: Array[Button] = []
	for row in _rows:
		out.append(row)
	return out


## The OverlayService id a meter toggles, or &"" when it has none.
func overlay_id_for_meter(index: int) -> StringName:
	if index < 0 or index >= _vitals.size():
		return &""
	return StringName(_vitals[index].get("overlay", &""))


## The overlay id for a meter label ("Happy" -> &"land_value"), &"" if unknown.
static func overlay_for_label(label: String) -> StringName:
	match label:
		"Happy":
			return HAPPY_OVERLAY
		"Safety":
			return SAFETY_OVERLAY
		"School":
			return SCHOOL_OVERLAY
		"Green":
			return GREEN_OVERLAY
		"Water":
			return WATER_OVERLAY
	return &""


## Click a meter's overlay without a pointer (tests, keyboard-free probes).
func activate_meter(index: int) -> void:
	_on_meter_pressed(index)


## Animate the five meters to these values over 220 ms (P1.5 item 2).
## `has_reading` false leaves the number as "—" (an empty district).
func set_vitals(values: Array, has_reading: bool = true) -> void:
	if _meters.is_empty():
		return
	_has_values = has_reading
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
	_refresh_value_labels()
	_refresh_tooltips()


func advance_meters(delta: float) -> void:
	if _meter_target.is_empty() or _meter_elapsed >= 1.0:
		return
	_meter_elapsed = minf(1.0, _meter_elapsed + maxf(delta, 0.0) / METER_ANIMATION)
	var eased := 1.0 - pow(1.0 - _meter_elapsed, 3.0)
	for i in mini(_meters.size(), _meter_target.size()):
		_meters[i].value = lerpf(_meter_from[i], _meter_target[i], eased)
	_refresh_value_labels()


func is_animating() -> bool:
	return _meter_elapsed < 1.0


func get_targets() -> Array[float]:
	return _meter_target.duplicate()


func get_meters() -> Array[PipMeter]:
	return _meters


## The number under meter `index`: the reading, shown at once while the pips
## animate to it ("—" with no residents).
func _percent_text(index: int) -> String:
	if not _has_values or index < 0 or index >= _meters.size():
		return NO_READING
	var value := _meters[index].value
	if index < _meter_target.size():
		value = _meter_target[index]
	return "%d%%" % roundi(value * 100.0)


func _refresh_value_labels() -> void:
	for i in _value_labels.size():
		_value_labels[i].text = _percent_text(i)


func _tooltip_for(index: int) -> String:
	var label := String(_vitals[index]["label"])
	var head := label
	if _has_values:
		head = "%s · %s" % [label, _percent_text(index)]
	elif _feed_available:
		head = "%s · no residents yet" % label
	else:
		head = "%s · no data yet" % label
	var text := "%s\n%s" % [head, String(_vitals[index]["why"])]
	var overlay_id := overlay_id_for_meter(index)
	if overlay_id != &"" and OverlayService.has_provider(overlay_id):
		var verb := "hide" if OverlayService.is_active(overlay_id) else "show"
		text += "\nClick to %s the %s overlay." % [verb, OverlayCatalog.label(overlay_id)]
	return text


func _refresh_tooltips() -> void:
	for i in _rows.size():
		_rows[i].tooltip_text = _tooltip_for(i)


# --- overlay link -------------------------------------------------------------

func _on_meter_pressed(index: int) -> void:
	var overlay_id := overlay_id_for_meter(index)
	if overlay_id != &"":
		OverlayService.toggle_overlay(overlay_id)
	_sync_overlay_states()


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	_sync_overlay_states()


func _sync_overlay_states() -> void:
	for i in _rows.size():
		var overlay_id := overlay_id_for_meter(i)
		var has_provider := overlay_id != &"" and OverlayService.has_provider(overlay_id)
		var active := has_provider and OverlayService.is_active(overlay_id)
		var row := _rows[i]
		row.set_pressed_no_signal(active)
		# No provider means no click target: keep the hit box for the tooltip, but
		# drop the pointing hand and the hover fill that promise a click.
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if has_provider else Control.CURSOR_ARROW
		row.add_theme_stylebox_override("hover", _row_box(Tokens.PEARL_100 if has_provider else Color(1, 1, 1, 0)))
		row.add_theme_stylebox_override("hover_pressed", _row_box(Tokens.BLUE_100 if has_provider else Color(1, 1, 1, 0)))
		row.tooltip_text = _tooltip_for(i)


# --- build --------------------------------------------------------------------

func _row_box(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(ROW_RADIUS)
	box.set_content_margin_all(0)
	return box


func _build() -> void:
	if not _meters.is_empty():
		return

	# Five short vertical meters side by side, each a button: pips, reading, icon.
	var meters := HBoxContainer.new()
	meters.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meters.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(meters)

	for i in _vitals.size():
		var spec: Dictionary = _vitals[i]
		var row := Button.new()
		row.name = "Meter_%s" % String(spec["label"])
		row.flat = false
		row.toggle_mode = true
		row.focus_mode = Control.FOCUS_NONE
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		row.custom_minimum_size = Vector2(ROW_WIDTH, 0.0)
		row.add_theme_stylebox_override("normal", _row_box(Color(1, 1, 1, 0)))
		row.add_theme_stylebox_override("hover", _row_box(Tokens.PEARL_100))
		row.add_theme_stylebox_override("pressed", _row_box(Tokens.BLUE_100))
		row.add_theme_stylebox_override("hover_pressed", _row_box(Tokens.BLUE_100))
		row.add_theme_stylebox_override("disabled", _row_box(Color(1, 1, 1, 0)))
		row.add_theme_stylebox_override("focus", _row_box(Color(1, 1, 1, 0)))
		row.pressed.connect(_on_meter_pressed.bind(i))
		meters.add_child(row)
		_rows.append(row)

		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override("separation", 2)
		row.add_child(column)

		var meter := PipMeter.new()
		meter.vertical = true
		meter.value = 0.0
		meter.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(meter)
		_meters.append(meter)

		var value_label := Label.new()
		value_label.name = "Value"
		value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		value_label.text = NO_READING
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		value_label.custom_minimum_size = Vector2(ROW_WIDTH, 0.0)
		value_label.theme_type_variation = &"NumericLabel"
		value_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		value_label.add_theme_color_override("font_color", Tokens.TEXT_900)
		column.add_child(value_label)
		_value_labels.append(value_label)

		var icon := _make_icon(spec["icon"])
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		column.add_child(icon)
		# The row button owns the hit box; the anchored column does not contribute
		# to its minimum size, so take the column's height once here.
		row.custom_minimum_size.y = maxf(column.get_combined_minimum_size().y, 0.0)

	_refresh_value_labels()
	_refresh_tooltips()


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
