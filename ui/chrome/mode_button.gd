class_name ModeButton
extends Button
## One of the four 108 x 76 mode buttons (skill 07 §1). The Button draws the themed
## background (transparent normal, ink pressed); the icon and two labels are children
## laid out by the button, so the active state recolours them explicitly.

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const WIDTH := 108
const HEIGHT := 76

var mode: int = 0
var active := false

var _content: VBoxContainer = null
var _icon: TextureRect = null
var _icon_material: ShaderMaterial = null
var _label: Label = null
var _caption: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	theme_type_variation = &"ModeButton"
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build()
	_apply()


func setup(p_mode: int, text: String, caption: String, icon_name: StringName) -> void:
	mode = p_mode
	_build()
	_label.text = text
	_caption.text = caption.to_upper()
	_icon.texture = Icons.get_icon(icon_name)
	_apply()


func set_active(value: bool) -> void:
	active = value
	button_pressed = value
	_apply()


func get_label_text() -> String:
	return _label.text if _label != null else ""


func get_caption_text() -> String:
	return _caption.text if _caption != null else ""


func _build() -> void:
	if _content != null:
		return
	_content = VBoxContainer.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_content.add_theme_constant_override("separation", 2)
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_content)

	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(Tokens.MODE_ICON, Tokens.MODE_ICON)
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon_material.set_shader_parameter("tint", Tokens.INK_700)
	_icon.material = _icon_material
	_content.add_child(_icon)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_content.add_child(_label)

	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.theme_type_variation = &"TrackedLabel"
	_content.add_child(_caption)


func _apply() -> void:
	if _label == null:
		return
	var foreground := Tokens.PEARL_0 if active else Tokens.TEXT_900
	var caption_color := Color(1, 1, 1, 0.72) if active else Tokens.TEXT_500
	_label.add_theme_color_override("font_color", foreground)
	_caption.add_theme_color_override("font_color", caption_color)
	_icon_material.set_shader_parameter("tint", Tokens.PEARL_0 if active else Tokens.INK_700)
