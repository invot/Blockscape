class_name ModeButton
extends Button
## One of the four 110 x 52 mode buttons (skill 07 §1, compacted). The Button draws the themed
## background (transparent normal, ink pressed); the icon and two labels are children
## laid out in one row, so the active state recolours them explicitly.

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const WIDTH := 110
const HEIGHT := Tokens.MODE_HEIGHT
## Icon-only width. The bottom bar switches to it when the full row does not fit
## (a 150 % UI scale lays the HUD out 1066 px wide).
const COMPACT_WIDTH := Tokens.MODE_HEIGHT

var mode: int = 0
var active := false
var compact := false

var _content: VBoxContainer = null
var _icon: TextureRect = null
var _icon_material: ShaderMaterial = null
var _label: Label = null
var _caption: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(COMPACT_WIDTH if compact else WIDTH, HEIGHT)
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
	_apply_compact()
	_apply()


## Icon only, with the label moved to the tooltip, or the full icon and labels.
func set_compact(value: bool) -> void:
	if compact == value:
		return
	compact = value
	_apply_compact()


func _apply_compact() -> void:
	custom_minimum_size.x = COMPACT_WIDTH if compact else WIDTH
	if _content != null:
		_content.visible = not compact
	var text := get_label_text()
	tooltip_text = text if compact and not text.is_empty() else ""
	update_minimum_size()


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
	# Icon beside a two-line label: the bar stays one compact row instead of the
	# old 76 px stacked tile.
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	center.add_child(row)

	_icon = TextureRect.new()
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.custom_minimum_size = Vector2(Tokens.MODE_ICON, Tokens.MODE_ICON)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = ICON_TINT
	_icon_material.set_shader_parameter("tint", Tokens.INK_700)
	_icon.material = _icon_material
	row.add_child(_icon)

	_content = VBoxContainer.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_content.add_theme_constant_override("separation", -2)
	_content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_content)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_content.add_child(_label)

	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
