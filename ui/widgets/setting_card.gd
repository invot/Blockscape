class_name SettingCard
extends PanelContainer
## 230 px card (skill 07 §5), compacted: the title and its description stack on
## the left and the control sits beside them on the same line. With no control the
## card is a one-line stat: title left, value right, one content row tall.

## A label/value stat needs far less than a card with a control.
const STAT_WIDTH := 150

var _title: Label = null
var _description: Label = null
var _control_host: HBoxContainer = null
var _text_column: VBoxContainer = null
var _title_text := ""
var _description_text := ""
var _control: Control = null
var _built := false
var _compact := false


func _ready() -> void:
	_ensure_built()
	_apply()


func setup(title: String, description: String, control: Control) -> void:
	_title_text = title
	_description_text = description
	_control = control
	_ensure_built()
	_apply()


## Title and control only, one content row tall, for a row too narrow for the full
## card. The description stays in the tooltip.
func set_compact(value: bool) -> void:
	if _compact == value:
		return
	_compact = value
	_apply()


func is_compact() -> bool:
	return _compact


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
	theme_type_variation = &"CardPanel"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)

	_text_column = VBoxContainer.new()
	_text_column.add_theme_constant_override("separation", -2)
	_text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_text_column)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", Tokens.FS_BODY)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	_text_column.add_child(_title)

	_description = Label.new()
	_description.add_theme_font_size_override("font_size", Tokens.FS_MICRO)
	_description.add_theme_color_override("font_color", Tokens.TEXT_500)
	_text_column.add_child(_description)

	_control_host = HBoxContainer.new()
	_control_host.add_theme_constant_override("separation", 8)
	_control_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_control_host)


func _apply() -> void:
	if _title == null:
		return
	_title.text = _title_text
	_description.text = _description_text
	var stat := _control == null
	tooltip_text = "" if stat else _description_text
	# A stat puts its value at the right end of the title's line; a card keeps the
	# description under the title and the control on the right. _ready runs before
	# setup() supplies the control, so both directions must be reachable.
	var host: Container = _control_host if stat else _text_column
	if _description.get_parent() != host:
		_description.get_parent().remove_child(_description)
		host.add_child(_description)
		if not stat:
			_text_column.move_child(_description, 1)
	_description.add_theme_font_size_override("font_size", Tokens.FS_BODY if stat else Tokens.FS_MICRO)
	_description.add_theme_color_override("font_color", Tokens.TEXT_900 if stat else Tokens.TEXT_500)
	var compact := _compact and not stat
	_description.visible = not compact
	remove_theme_stylebox_override("panel")
	if compact:
		var flat := get_theme_stylebox("panel").duplicate() as StyleBox
		flat.content_margin_top = 0.0
		flat.content_margin_bottom = 0.0
		add_theme_stylebox_override("panel", flat)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN if stat else Control.SIZE_FILL
	custom_minimum_size = Vector2(
		STAT_WIDTH if stat else Tokens.SETTING_CARD_WIDTH, Tokens.CONTENT_ROW_H if stat else 0.0
	)
	if not stat and _control.get_parent() != _control_host:
		_control_host.add_child(_control)
