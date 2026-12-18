class_name ToastCard
extends GlassPanel
## One toast pill. Severity tones follow the frozen contract (skills/01 §3):
## 0 info, 1 warn, 2 error. A higher value is clamped to error rather than
## inventing a fourth tone. Expiry is advanced by ToastStack so it is testable.

const LIFETIME := 4.0
const TONE_COLORS := [Tokens.BLUE_500, Tokens.GOLD_500, Tokens.RED_500]
const TONE_ICONS := [&"ti-info-circle", &"ti-info-circle", &"ti-x"]
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

## Horizontal chrome around the message: margin left 12 + right 16, icon 16, gap 8.
const LABEL_CHROME := 12.0 + 16.0 + 16.0 + 8.0

var severity := 0
var _message := ""
var _max_width := float(Tokens.TOAST_WIDTH)
var _remaining := LIFETIME
var _label: Label = null
var _icon: TextureRect = null
var _icon_material: ShaderMaterial = null


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_PILL)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_apply()


func setup(p_severity: int, message: String) -> void:
	severity = clampi(p_severity, 0, 2)
	_message = message
	_build()
	_apply()


## Cap the whole pill at `pixels` (never wider than Tokens.TOAST_WIDTH).
func set_max_width(pixels: float) -> void:
	_max_width = minf(pixels, float(Tokens.TOAST_WIDTH)) if pixels > 0.0 else float(Tokens.TOAST_WIDTH)
	if _label != null:
		_apply()


## Returns true when the toast has outlived its 4 s.
func advance_time(delta: float) -> bool:
	_remaining -= delta
	return _remaining <= 0.0


func get_message() -> String:
	return _message


func get_remaining() -> float:
	return _remaining


func get_tone_color() -> Color:
	return TONE_COLORS[severity]


func get_tone_icon() -> StringName:
	return TONE_ICONS[severity]


func _build() -> void:
	if _label != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	margin.add_child(row)

	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(16, 16)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon.material = _icon_material
	row.add_child(_icon)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", Tokens.FS_CAPTION)
	_label.add_theme_color_override("font_color", Tokens.TEXT_900)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_label)


func _apply() -> void:
	if _label == null:
		return
	_label.text = _message
	_icon.texture = Icons.get_icon(TONE_ICONS[severity])
	_icon_material.set_shader_parameter("tint", TONE_COLORS[severity])
	_layout_label()


## Short messages stay a compact one-line pill; long ones wrap inside the cap.
func _layout_label() -> void:
	var max_label := maxf(_max_width - LABEL_CHROME, 1.0)
	var font := _label.get_theme_font("font")
	if font == null:
		font = ThemeDB.fallback_font
	var one_line := ceilf(font.get_string_size(_message, HORIZONTAL_ALIGNMENT_LEFT, -1, Tokens.FS_CAPTION).x) + 2.0
	var label_width := minf(one_line, max_label)
	var label_height := 0.0
	if one_line > max_label:
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var wrapped := font.get_multiline_string_size(
			_message, HORIZONTAL_ALIGNMENT_LEFT, label_width, Tokens.FS_CAPTION
		)
		label_height = ceilf(wrapped.y) + 4.0
	else:
		_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_label.custom_minimum_size = Vector2(0.0, label_height)
	custom_minimum_size.x = ceilf(label_width + LABEL_CHROME)
