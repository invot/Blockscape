class_name ModeButton
extends Button
## One of the four mode buttons (skill 07 §1, compacted), icon and label left-aligned. The Button draws the themed
## background (transparent normal, ink pressed); the icon and the one label are children
## laid out in one row, so the active state recolours them explicitly. The mock's
## uppercase sub-caption is gone (user decision 2026-12-10).

const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")
const WIDTH := Tokens.MODE_COLUMN_W
const HEIGHT := Tokens.MODE_HEIGHT
## Icon-only width. The bottom bar switches to it when the full row does not fit
## (a 150 % UI scale lays the HUD out 1066 px wide).
const COMPACT_WIDTH := Tokens.MODE_HEIGHT

var mode: int = 0
var active := false
var compact := false

var _tooltip := ""
var _content: Control = null
var _row: HBoxContainer = null
var _icon: TextureRect = null
var _icon_material: ShaderMaterial = null
var _label: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(COMPACT_WIDTH if compact else WIDTH, HEIGHT)
	theme_type_variation = &"ModeButton"
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_build()
	_apply()


func setup(p_mode: int, text: String, icon_name: StringName, tooltip: String = "") -> void:
	mode = p_mode
	_tooltip = tooltip if not tooltip.is_empty() else text
	_build()
	_label.text = text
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
		# The icons line up down the column; alone in a compact button, one is centred.
		_row.alignment = BoxContainer.ALIGNMENT_CENTER if compact else BoxContainer.ALIGNMENT_BEGIN
		_row.offset_left = 0.0 if compact else float(Tokens.MODE_PADDING_H)
	# UX2.1: the tooltip names the mode and its key in both full and compact rows.
	tooltip_text = _tooltip if not _tooltip.is_empty() else get_label_text()
	update_minimum_size()


func set_active(value: bool) -> void:
	active = value
	button_pressed = value
	_apply()


func get_label_text() -> String:
	return _label.text if _label != null else ""


func _build() -> void:
	if _content != null:
		return
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = float(Tokens.MODE_PADDING_H)
	add_child(row)
	_row = row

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

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_label)
	_content = _label


func _apply() -> void:
	if _label == null:
		return
	var foreground := Tokens.PEARL_0 if active else Tokens.TEXT_900
	_label.add_theme_color_override("font_color", foreground)
	_icon_material.set_shader_parameter("tint", Tokens.PEARL_0 if active else Tokens.INK_700)
