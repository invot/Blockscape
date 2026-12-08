class_name ToastCard
extends GlassPanel
## One toast pill. Severity tones follow the frozen contract (skills/01 §3):
## 0 info, 1 warn, 2 error. A higher value is clamped to error rather than
## inventing a fourth tone. Expiry is advanced by ToastStack so it is testable.

const LIFETIME := 4.0
const TONE_COLORS := [Tokens.BLUE_500, Tokens.GOLD_500, Tokens.RED_500]
const TONE_ICONS := [&"ti-info-circle", &"ti-info-circle", &"ti-x"]
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var severity := 0
var _message := ""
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
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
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
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_label)


func _apply() -> void:
	if _label == null:
		return
	_label.text = _message
	_icon.texture = Icons.get_icon(TONE_ICONS[severity])
	_icon_material.set_shader_parameter("tint", TONE_COLORS[severity])
