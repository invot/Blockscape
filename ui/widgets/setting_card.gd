class_name SettingCard
extends PanelContainer
## 230 px card: title, description, one control row (skill 07 §5).

var _title: Label = null
var _description: Label = null
var _control_host: HBoxContainer = null
var _title_text := ""
var _description_text := ""
var _control: Control = null
var _built := false


func _ready() -> void:
	_ensure_built()
	_apply()


func setup(title: String, description: String, control: Control) -> void:
	_title_text = title
	_description_text = description
	_control = control
	_ensure_built()
	_apply()


func get_title_text() -> String:
	return _title_text


func get_description_text() -> String:
	return _description_text


func get_control() -> Control:
	return _control


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	custom_minimum_size.x = Tokens.SETTING_CARD_WIDTH

	var box := StyleBoxFlat.new()
	box.bg_color = Tokens.PEARL_0
	box.set_corner_radius_all(Tokens.R_SM)
	box.border_color = Tokens.LINE
	box.set_border_width_all(1)
	box.shadow_color = Tokens.SHADOW_FLOAT_B
	box.shadow_size = 14
	box.shadow_offset = Vector2(0, 4)
	box.content_margin_left = Tokens.SETTING_CARD_PAD_H
	box.content_margin_right = Tokens.SETTING_CARD_PAD_H
	box.content_margin_top = Tokens.SETTING_CARD_PAD_V
	box.content_margin_bottom = Tokens.SETTING_CARD_PAD_V
	add_theme_stylebox_override("panel", box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", Tokens.FS_LABEL)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	column.add_child(_title)

	_description = Label.new()
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_description.add_theme_color_override("font_color", Tokens.TEXT_500)
	column.add_child(_description)

	_control_host = HBoxContainer.new()
	_control_host.add_theme_constant_override("separation", 8)
	column.add_child(_control_host)


func _apply() -> void:
	if _title == null:
		return
	_title.text = _title_text
	_description.text = _description_text
	if _control != null and _control.get_parent() != _control_host:
		_control_host.add_child(_control)
