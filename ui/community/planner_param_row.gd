class_name PlannerParamRow
extends HBoxContainer
## One generic parameter row. The spec is a ToolOption-shaped dictionary
## (skills/01 §6): `id`, `label`, `kind`, `value`, `min_value`, `max_value`,
## `step`, `options`, `unit`. The planner session owns the values; this row only
## reports the new one through `changed`.

signal changed(id: StringName, value: Variant)

const KIND_TOGGLE := &"toggle"
const KIND_SLIDER := &"slider"
const KIND_SELECT := &"select"
const KIND_STEPPER := &"stepper"
const KIND_BUTTON := &"button"
const CONTROL_MIN_WIDTH := 120.0

var id: StringName = &""
var kind: StringName = &""

var _value: Variant = null
var _min := 0.0
var _max := 1.0
var _step := 0.1
var _unit := ""
## CP3.5: metric lengths also state the imperial measure, e.g. `15.2 m (50 ft)`.
var _show_feet := false
var _control: Control = null
var _slider: HSlider = null
var _select: OptionButton = null
var _toggle: CheckButton = null
var _stepper_label: Label = null
var _value_label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)


func setup(spec: Dictionary) -> void:
	id = StringName(str(spec.get("id", &"")))
	kind = _normalise_kind(spec.get("kind", KIND_TOGGLE))
	_min = float(spec.get("min_value", 0.0))
	_max = float(spec.get("max_value", 1.0))
	_step = maxf(float(spec.get("step", 0.1)), 0.001)
	_unit = str(spec.get("unit", ""))
	_show_feet = bool(spec.get("show_feet", false))
	_value = spec.get("value", null)

	var tooltip := _tooltip(spec)
	var label := Label.new()
	label.text = str(spec.get("label", id))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 118.0
	label.tooltip_text = tooltip
	label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	label.add_theme_color_override("font_color", Tokens.TEXT_900)
	add_child(label)

	_control = _build_control(spec)
	if _control != null:
		_control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_control)
	if _value_label != null:
		add_child(_value_label)
	set_value(_value)


func get_control() -> Control:
	return _control


func get_value() -> Variant:
	return _value


## The value as the row shows it, including the unit and the imperial suffix.
func get_value_text() -> String:
	if _value_label != null:
		return _value_label.text
	if _stepper_label != null:
		return _stepper_label.text
	if _value == null:
		return ""
	return _format_number(float(_value))


func set_value(value: Variant) -> void:
	if value != null:
		_value = value
	if _slider != null:
		_slider.set_value_no_signal(clampf(float(_value), _min, _max))
		_sync_value_label()
	elif _select != null:
		var index := _index_of(str(_value))
		if index >= 0:
			_select.select(index)
	elif _toggle != null:
		_toggle.set_pressed_no_signal(bool(_value))
	elif _stepper_label != null:
		_stepper_label.text = _format_number(float(_value))


func _build_control(spec: Dictionary) -> Control:
	match kind:
		KIND_SLIDER:
			_slider = HSlider.new()
			_slider.name = "Slider"
			_slider.min_value = _min
			_slider.max_value = _max
			_slider.step = _step
			_slider.custom_minimum_size = Vector2(CONTROL_MIN_WIDTH, 20.0)
			_slider.focus_mode = Control.FOCUS_ALL
			_slider.mouse_filter = Control.MOUSE_FILTER_STOP
			_slider.tooltip_text = _tooltip(spec)
			_slider.value_changed.connect(_on_slider_changed)
			_value_label = Label.new()
			_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_value_label.custom_minimum_size.x = 46.0
			_value_label.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
			_value_label.add_theme_color_override("font_color", Tokens.INK_800)
			return _slider
		KIND_SELECT:
			_select = OptionButton.new()
			_select.name = "Select"
			_select.custom_minimum_size = Vector2(CONTROL_MIN_WIDTH, 24.0)
			_select.focus_mode = Control.FOCUS_ALL
			_select.mouse_filter = Control.MOUSE_FILTER_STOP
			_select.tooltip_text = _tooltip(spec)
			var options: Variant = spec.get("options", [])
			if options is PackedStringArray or options is Array:
				for option in options:
					_select.add_item(str(option))
			_select.item_selected.connect(_on_select_changed)
			return _select
		KIND_TOGGLE:
			_toggle = CheckButton.new()
			_toggle.name = "Toggle"
			_toggle.text = "On" if bool(_value) else "Off"
			_toggle.focus_mode = Control.FOCUS_ALL
			_toggle.mouse_filter = Control.MOUSE_FILTER_STOP
			_toggle.tooltip_text = _tooltip(spec)
			_toggle.toggled.connect(_on_toggle_changed)
			return _toggle
		KIND_STEPPER:
			var box := HBoxContainer.new()
			box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_theme_constant_override("separation", 4)
			var minus := _icon_step_button(&"ti-minus", "Decrease %s" % str(spec.get("label", id)))
			minus.pressed.connect(_on_step_pressed.bind(-1.0))
			box.add_child(minus)
			_stepper_label = Label.new()
			_stepper_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_stepper_label.custom_minimum_size.x = 64.0
			_stepper_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_stepper_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_stepper_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
			_stepper_label.add_theme_color_override("font_color", Tokens.TEXT_900)
			box.add_child(_stepper_label)
			var plus := _icon_step_button(&"ti-plus", "Increase %s" % str(spec.get("label", id)))
			plus.pressed.connect(_on_step_pressed.bind(1.0))
			box.add_child(plus)
			return box
		KIND_BUTTON:
			var button := Button.new()
			button.name = "Button"
			button.text = str(spec.get("label", id))
			button.theme_type_variation = &"PillButton"
			button.focus_mode = Control.FOCUS_ALL
			button.mouse_filter = Control.MOUSE_FILTER_STOP
			button.tooltip_text = _tooltip(spec)
			button.pressed.connect(_on_button_pressed)
			return button
	return null


## CP5.4: a spec without a hint still gets a useful tooltip, and the lot brush names
## its two keys. No control in the planner is allowed an empty tooltip.
func _tooltip(spec: Dictionary) -> String:
	var hint := str(spec.get("hint", "")).strip_edges()
	if not hint.is_empty():
		return hint
	if id == &"brush_width_m":
		return "Lot brush width in metres. Narrower: [ · Wider: ]"
	return "%s · use the arrow keys to change it" % str(spec.get("label", id))


func _icon_step_button(icon_name: StringName, tooltip: String) -> IconButton:
	var button := IconButton.new()
	button.setup(icon_name, tooltip, 14.0)
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(24.0, 24.0)
	return button


func _on_slider_changed(value: float) -> void:
	_value = value
	_sync_value_label()
	changed.emit(id, value)


func _on_select_changed(index: int) -> void:
	if _select == null:
		return
	var value := StringName(_select.get_item_text(index))
	_value = value
	changed.emit(id, value)


func _on_toggle_changed(pressed: bool) -> void:
	_value = pressed
	if _toggle != null:
		_toggle.text = "On" if pressed else "Off"
	changed.emit(id, pressed)


func _on_step_pressed(direction: float) -> void:
	var next: float = clampf(snappedf(float(_value) + _step * direction, 0.001), _min, _max)
	if is_equal_approx(next, float(_value)):
		return
	_value = next
	if _stepper_label != null:
		_stepper_label.text = _format_number(next)
	changed.emit(id, next)


func _on_button_pressed() -> void:
	_value = true
	changed.emit(id, true)


func _sync_value_label() -> void:
	if _value_label == null:
		return
	_value_label.text = _format_number(float(_value))


func _format_number(value: float) -> String:
	var text := "%.2f" % value
	if text.ends_with("0"):
		text = text.substr(0, text.length() - 1)
	if text.ends_with("0"):
		text = text.substr(0, text.length() - 1)
	if text.ends_with("."):
		text = text.substr(0, text.length() - 1)
	if not _unit.is_empty():
		text += " " + _unit
	if _show_feet and _unit == "m":
		text += " (%d ft)" % roundi(value / 0.3048)
	return text


func _index_of(text: String) -> int:
	if _select == null:
		return -1
	for index in _select.item_count:
		if _select.get_item_text(index) == text:
			return index
	return -1


## ToolOption.Kind is an int enum; the planner snapshot may send either the enum
## or its name. Both are accepted, and an unknown kind degrades to a read-only row.
func _normalise_kind(raw: Variant) -> StringName:
	if raw is int:
		match int(raw):
			0:
				return KIND_TOGGLE
			1:
				return KIND_SLIDER
			2:
				return KIND_SELECT
			3:
				return KIND_STEPPER
			4:
				return KIND_BUTTON
	var name := StringName(str(raw).to_lower())
	match name:
		KIND_TOGGLE, KIND_SLIDER, KIND_SELECT, KIND_STEPPER, KIND_BUTTON:
			return name
	return KIND_TOGGLE
