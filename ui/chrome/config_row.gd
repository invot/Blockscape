class_name ConfigRow
extends Button
## A flyout row that opens the one shared ConfigSheet (P1.5 item 5, skill 07 §6).
## The row carries the schema as data; it never knows which feature it configures.
## One content row tall: icon, title, then the description muted on the same line.

const WIDTH := 260
const ICON_TINT := preload("res://ui/theme/shaders/icon_tint.gdshader")

var row_id: StringName = &""
var title_text := ""
var schema: Dictionary = {}

var _title: Label = null
var _description: Label = null
var _icon: TextureRect = null
var _description_text := ""


func _ready() -> void:
	custom_minimum_size = Vector2(WIDTH, Tokens.CONTENT_ROW_H)
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	text = ""
	_build()


func setup(
	p_id: StringName,
	title: String,
	description: String,
	icon_name: StringName = &"ti-pencil",
	p_schema: Dictionary = {}
) -> void:
	row_id = p_id
	title_text = title
	_description_text = description
	schema = p_schema.duplicate(true)
	_build()
	_title.text = title
	_description.text = description
	_icon.texture = Icons.get_icon(icon_name)
	tooltip_text = "%s · %s" % [title, description] if not description.is_empty() else title


func get_title_text() -> String:
	return title_text


func get_description_text() -> String:
	return _description_text


func get_schema() -> Dictionary:
	return schema


func _build() -> void:
	if _title != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 0)
	margin.add_theme_constant_override("margin_bottom", 0)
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
	var material := ShaderMaterial.new()
	material.shader = ICON_TINT
	material.set_shader_parameter("tint", Tokens.BLUE_600)
	_icon.material = material
	row.add_child(_icon)

	var column := row

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_child(_title)

	_description = Label.new()
	_description.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_description.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_description.add_theme_color_override("font_color", Tokens.TEXT_500)
	_description.clip_text = true
	_description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_description.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_child(_description)
