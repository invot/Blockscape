class_name ConfigSheet
extends VBoxContainer
## ONE schema renderer (P1.5 item 5). It knows four field kinds and no domain:
##   &"chips"  single or multi ChipGroup
##   &"slider" single HSlider
##   &"range"  DualRangeControl (lo never crosses hi)
## Tools, inspector actions and policy cards all mount this same control inside the
## one ModalHost; no per-feature modal exists (skill 07 §5-6).
##
## get_values() is the sheet's state, kept in sync by driving its own controls, so a
## caller never has to read widgets to learn what the player chose:
##   chips -> Array[StringName], slider -> float, range -> Vector2(lo, hi).

signal changed(field_id: StringName, value: Variant)

const CONTROL_MIN_WIDTH := 220.0

var _schema: Dictionary = {}
var _values: Dictionary = {}
var _controls: Dictionary = {}
var _kinds: Dictionary = {}
var _fields: Dictionary = {}
var _value_labels: Dictionary = {}


func _ready() -> void:
	_apply_layout()


func setup(schema: Dictionary) -> void:
	_apply_layout()
	_build(schema)


func _apply_layout() -> void:
	add_theme_constant_override("separation", 8)
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


# --- reading ----------------------------------------------------------------

func get_schema() -> Dictionary:
	return _schema


func get_values() -> Dictionary:
	return _values.duplicate(true)


func get_control(field_id: StringName) -> Control:
	return _controls.get(field_id) as Control


func get_kind(field_id: StringName) -> StringName:
	return StringName(str(_kinds.get(field_id, "")))


func get_field_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _controls.keys():
		out.append(StringName(key))
	return out


func get_field_count() -> int:
	return _controls.size()


func get_value_text(field_id: StringName) -> String:
	var label := _value_labels.get(field_id) as Label
	return label.text if label != null else ""


# --- building ---------------------------------------------------------------

func _build(schema: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_values.clear()
	_controls.clear()
	_kinds.clear()
	_fields.clear()
	_value_labels.clear()
	_schema = schema.duplicate(true)

	var description := String(_schema.get("description", ""))
	if not description.is_empty():
		var intro := Label.new()
		intro.text = description
		intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		intro.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
		intro.add_theme_color_override("font_color", Tokens.TEXT_500)
		add_child(intro)

	for field in _schema.get("fields", []):
		if field is Dictionary:
			_add_field(field as Dictionary)


func _add_field(field: Dictionary) -> void:
	var field_id := StringName(str(field.get("id", "")))
	if field_id == &"":
		return
	var kind := StringName(str(field.get("kind", "slider")))
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(block)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 8)
	block.add_child(head)

	var label := Label.new()
	label.text = String(field.get("label", String(field_id).capitalize()))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	label.add_theme_color_override("font_color", Tokens.TEXT_500)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(label)

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)

	var value_label := Label.new()
	value_label.theme_type_variation = &"NumericLabel"
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(value_label)

	var control := _make_control(kind, field, field_id)
	if control == null:
		block.free()
		return
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_child(control)

	_fields[field_id] = field
	_controls[field_id] = control
	_kinds[field_id] = kind
	_value_labels[field_id] = value_label
	value_label.visible = kind != &"chips"
	_update_value_label(field_id)


func _make_control(kind: StringName, field: Dictionary, field_id: StringName) -> Control:
	match kind:
		&"chips":
			var raw_options: Variant = field.get("options", [])
			if not raw_options is Array or (raw_options as Array).is_empty():
				return null
			var options: Array[Dictionary] = []
			for option in raw_options as Array:
				if option is Dictionary:
					options.append(option as Dictionary)
			if options.is_empty():
				return null
			var group := ChipGroup.new()
			group.setup(options, bool(field.get("multi", false)))
			_values[field_id] = []
			for selected in _initial_selection(field):
				group.select(selected)
			_values[field_id] = group.get_selected().duplicate()
			group.selection_changed.connect(_on_chips_changed.bind(field_id))
			return group
		&"slider":
			var slider := HSlider.new()
			slider.min_value = float(field.get("min", 0.0))
			slider.max_value = float(field.get("max", 1.0))
			slider.step = float(field.get("step", 0.01))
			slider.custom_minimum_size = Vector2(CONTROL_MIN_WIDTH, 24)
			slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			slider.value = clampf(
				float(field.get("value", slider.min_value)), slider.min_value, slider.max_value
			)
			_values[field_id] = slider.value
			slider.value_changed.connect(_on_slider_changed.bind(field_id))
			return slider
		&"range":
			var control := DualRangeControl.new()
			control.min_value = float(field.get("min", 0.0))
			control.max_value = float(field.get("max", 1.0))
			control.step = float(field.get("step", 0.05))
			var lo := float(field.get("lo", control.min_value))
			var hi := float(field.get("hi", control.max_value))
			control.set_range(lo, hi)
			_values[field_id] = Vector2(control.lo, control.hi)
			control.changed.connect(_on_range_changed.bind(field_id))
			return control
	return null


static func _initial_selection(field: Dictionary) -> Array[StringName]:
	var value: Variant = field.get("value", [])
	var out: Array[StringName] = []
	if value is Array:
		for item in value as Array:
			out.append(StringName(str(item)))
	elif value is PackedStringArray:
		for item in value as PackedStringArray:
			out.append(StringName(str(item)))
	elif value is StringName or value is String:
		var text := str(value).strip_edges()
		if not text.is_empty():
			out.append(StringName(text))
	return out


# --- control signals --------------------------------------------------------

func _on_chips_changed(selected: Array[StringName], field_id: StringName) -> void:
	_values[field_id] = selected.duplicate()
	changed.emit(field_id, _values[field_id])


func _on_slider_changed(value: float, field_id: StringName) -> void:
	_values[field_id] = value
	_update_value_label(field_id)
	changed.emit(field_id, value)


func _on_range_changed(lo: float, hi: float, field_id: StringName) -> void:
	_values[field_id] = Vector2(lo, hi)
	_update_value_label(field_id)
	changed.emit(field_id, _values[field_id])


func _update_value_label(field_id: StringName) -> void:
	var label := _value_labels.get(field_id) as Label
	var field := _fields.get(field_id) as Dictionary
	if label == null or field == null:
		return
	match StringName(str(_kinds.get(field_id, ""))):
		&"slider":
			var control := _controls.get(field_id) as HSlider
			if control != null:
				label.text = _format_number(control.value, field)
		&"range":
			var control := _controls.get(field_id) as DualRangeControl
			if control != null:
				label.text = "%s – %s" % [
					_format_number(control.lo, field), _format_number(control.hi, field)
				]
		&"chips":
			label.text = ""


static func _format_number(value: float, field: Dictionary) -> String:
	var text := ""
	if is_equal_approx(value, roundf(value)):
		text = "%d" % int(roundf(value))
	else:
		text = ("%.2f" % value).trim_suffix("0").trim_suffix("0")
	var unit := String(field.get("unit", ""))
	if not unit.is_empty():
		return "%s %s" % [text, unit]
	return text
