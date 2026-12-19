class_name ModalHost
extends Control
## One modal at a time (skill 07 §3, P1.5 item 5). Opening sets
## GameState.play_state = MODAL (camera and tools stand down) and records the previous
## state; closing restores it. Shade click and Escape both close.
##
## Two content shapes share the slot:
##   open()        a title, text lines and action buttons (district overview)
##   open_config() the one ConfigSheet, rendered from a schema
## No feature owns a modal of its own.

signal action_selected(action_id: StringName)
signal config_applied(config_id: StringName, values: Dictionary)
## Emitted after a modal closes (X button, Esc, shade click, or close()).
signal closed(modal_id: StringName)

const WIDTH := Tokens.MODAL_WIDTH

var _shade: ColorRect = null
var _panel: GlassPanel = null
var _title: Label = null
var _body: VBoxContainer = null
var _actions: BoxContainer = null
var _actions_margin: MarginContainer = null
var _stacked_actions := false
var _modal_id: StringName = &""
var _open := false
var _previous_play_state := GameState.PlayState.PLAYING
var _config_sheet: ConfigSheet = null
var _config_id: StringName = &""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _open:
		_center()


func _unhandled_input(event: InputEvent) -> void:
	if _open and event.is_action_pressed("ui_cancel"):
		close()
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


## Returns false when a modal is already open: there is exactly one host and one slot.
func open(
	modal_id: StringName, title: String, body: Array, actions: Array, opts: Dictionary = {}
) -> bool:
	if _open:
		return false
	_build()
	_ensure_actions_container(bool(opts.get("stacked", false)))
	_open = true
	_modal_id = modal_id
	_config_sheet = null
	_config_id = &""
	_previous_play_state = GameState.play_state
	if _previous_play_state == GameState.PlayState.MODAL:
		_previous_play_state = GameState.PlayState.PLAYING
	GameState.play_state = GameState.PlayState.MODAL
	_title.text = title

	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	for line in body:
		var label := Label.new()
		label.text = String(line)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = WIDTH - 40
		label.add_theme_font_size_override("font_size", Tokens.FS_BODY)
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
		_body.add_child(label)

	for child in _actions.get_children():
		_actions.remove_child(child)
		child.queue_free()
	for action in actions:
		var action_key := StringName(str(action.get("id", "ok")))
		var button := Button.new()
		button.text = String(action.get("label", "OK"))
		button.focus_mode = Control.FOCUS_NONE
		button.set_meta(&"action_id", action_key)
		if bool(action.get("primary", false)):
			button.theme_type_variation = &"PrimaryButton"
		if _stacked_actions:
			button.custom_minimum_size = Vector2(0.0, 36.0)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_action_pressed.bind(action_key))
		_actions.add_child(button)

	_shade.visible = true
	_panel.visible = true
	_center()
	return true


## A modal whose body is one caller-built control (the save list, for example).
## The content lives in the one ModalHost body, so there is still only one modal.
func open_content(
	modal_id: StringName, title: String, content: Control, actions: Array = [], opts: Dictionary = {}
) -> bool:
	if content == null:
		return false
	if not open(modal_id, title, [], actions, opts):
		return false
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(content)
	_center()
	_center.call_deferred()
	return true


## Re-centre after the body content changed height (a deleted save row, say).
func recenter() -> void:
	if _open:
		_center()


## The one config modal (P1.5 item 5). Every tool, inspector action and policy card
## routes here with a schema; a second modal cannot open behind it.
func open_config(
	config_id: StringName, title: String, schema: Dictionary, actions: Array = []
) -> bool:
	var resolved_actions := actions
	if resolved_actions.is_empty():
		resolved_actions = [{"id": &"done", "label": "Done", "primary": true}]
	if not open(&"config_sheet", title, [], resolved_actions):
		return false
	_config_id = config_id
	_config_sheet = ConfigSheet.new()
	_config_sheet.name = "ConfigSheet"
	_config_sheet.setup(schema)
	_body.add_child(_config_sheet)
	_center()
	_center.call_deferred()
	return true


func close() -> void:
	if not _open:
		return
	var closing_id := _modal_id
	_open = false
	_shade.visible = false
	_panel.visible = false
	GameState.play_state = _previous_play_state
	closed.emit(closing_id)


func is_open() -> bool:
	return _open


func get_modal_id() -> StringName:
	return _modal_id


func get_title_text() -> String:
	return _title.text if _title != null else ""


func get_body_lines() -> Array[String]:
	var lines: Array[String] = []
	if _body == null:
		return lines
	for child in _body.get_children():
		var label := child as Label
		if label != null:
			lines.append(label.text)
	return lines


func get_action_buttons() -> Array:
	return _actions.get_children() if _actions != null else []


func get_panel() -> GlassPanel:
	return _panel


func get_config_sheet() -> ConfigSheet:
	if _config_sheet != null and not is_instance_valid(_config_sheet):
		_config_sheet = null
	return _config_sheet


func get_config_id() -> StringName:
	return _config_id


func get_config_values() -> Dictionary:
	var sheet := get_config_sheet()
	if sheet == null:
		return {}
	return sheet.get_values()


func _build() -> void:
	if _panel != null:
		return
	_shade = ColorRect.new()
	_shade.name = "Shade"
	_shade.color = Color(10.0 / 255.0, 34.0 / 255.0, 64.0 / 255.0, 0.28)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_shade.visible = false
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.gui_input.connect(_on_shade_input)
	add_child(_shade)

	_panel = GlassPanel.new()
	_panel.name = "ModalPanel"
	_panel.set_corner_radius(Tokens.MODAL_RADIUS)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	add_child(_panel)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	_panel.add_child(column)

	var head := MarginContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("margin_left", Tokens.MODAL_HEAD_PAD_H)
	head.add_theme_constant_override("margin_right", Tokens.MODAL_HEAD_PAD_H)
	head.add_theme_constant_override("margin_top", Tokens.MODAL_HEAD_PAD_TOP)
	head.add_theme_constant_override("margin_bottom", Tokens.MODAL_HEAD_PAD_BOTTOM)
	column.add_child(head)

	var head_row := HBoxContainer.new()
	head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head_row.add_theme_constant_override("separation", 10)
	head.add_child(head_row)

	_title = Label.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_theme_font_size_override("font_size", Tokens.FS_TITLE)
	_title.add_theme_color_override("font_color", Tokens.TEXT_900)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_row.add_child(_title)

	var close_button := IconButton.new()
	head_row.add_child(close_button)
	close_button.custom_minimum_size = Vector2(Tokens.CLOSE_BUTTON_SIZE, Tokens.CLOSE_BUTTON_SIZE)
	close_button.setup(&"ti-x", "Close", 14.0)
	close_button.pressed.connect(close)

	var body_margin := MarginContainer.new()
	body_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_margin.add_theme_constant_override("margin_left", Tokens.MODAL_BODY_PAD_H)
	body_margin.add_theme_constant_override("margin_right", Tokens.MODAL_BODY_PAD_H)
	body_margin.add_theme_constant_override("margin_top", Tokens.MODAL_BODY_PAD_TOP)
	body_margin.add_theme_constant_override("margin_bottom", Tokens.MODAL_BODY_PAD_BOTTOM)
	column.add_child(body_margin)

	_body = VBoxContainer.new()
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_theme_constant_override("separation", 6)
	body_margin.add_child(_body)

	_actions_margin = MarginContainer.new()
	_actions_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_margin.add_theme_constant_override("margin_left", Tokens.MODAL_ACTIONS_PAD_H)
	_actions_margin.add_theme_constant_override("margin_right", Tokens.MODAL_ACTIONS_PAD_H)
	_actions_margin.add_theme_constant_override("margin_top", Tokens.MODAL_ACTIONS_PAD_TOP)
	_actions_margin.add_theme_constant_override("margin_bottom", Tokens.MODAL_ACTIONS_PAD_BOTTOM)
	column.add_child(_actions_margin)

	_ensure_actions_container(false)


## Keep one action container in the one actions margin. Normal sheets use a right-
## aligned row; the game menu stacks its seven buttons in one column ("stacked": true).
func _ensure_actions_container(stacked: bool) -> void:
	if _actions != null and is_instance_valid(_actions) and _stacked_actions == stacked:
		return
	if _actions != null and is_instance_valid(_actions):
		if _actions.get_parent() != null:
			_actions.get_parent().remove_child(_actions)
		_actions.queue_free()
	_stacked_actions = stacked
	if stacked:
		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 6)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_actions = column
	else:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", 8)
		_actions = row
	if _actions_margin != null:
		_actions_margin.add_child(_actions)


func _center() -> void:
	if _panel == null or size.x <= 0.0:
		return
	var width := minf(float(WIDTH), size.x - 40.0)
	var height := minf(_panel.get_combined_minimum_size().y, maxf(size.y - 40.0, 1.0))
	_panel.size = Vector2(width, maxf(height, 1.0))
	_panel.position = ((size - _panel.size) * 0.5).floor()


func _on_action_pressed(action_id: StringName) -> void:
	var sheet := get_config_sheet()
	if sheet != null:
		config_applied.emit(_config_id, sheet.get_values())
	action_selected.emit(action_id)


func _on_shade_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			close()
			accept_event()
