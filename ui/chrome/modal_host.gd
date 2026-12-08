class_name ModalHost
extends Control
## One modal at a time. Opening a modal sets GameState.play_state = MODAL (the
## camera and tools stand down) and records the previous state; closing restores it.
## Shade click and Escape both close. P0.4 ships stub content only.

signal action_selected(action_id: StringName)

const WIDTH := Tokens.MODAL_WIDTH

var _shade: ColorRect = null
var _panel: GlassPanel = null
var _title: Label = null
var _body: VBoxContainer = null
var _actions: HBoxContainer = null
var _modal_id: StringName = &""
var _open := false
var _previous_play_state := GameState.PlayState.PLAYING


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
	modal_id: StringName, title: String, body: Array, actions: Array
) -> bool:
	if _open:
		return false
	_open = true
	_modal_id = modal_id
	_previous_play_state = GameState.play_state
	if _previous_play_state == GameState.PlayState.MODAL:
		_previous_play_state = GameState.PlayState.PLAYING
	GameState.play_state = GameState.PlayState.MODAL
	_title.text = title

	for child in _body.get_children():
		child.free()
	for line in body:
		var label := Label.new()
		label.text = String(line)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = WIDTH - 40
		label.add_theme_font_size_override("font_size", Tokens.FS_BODY)
		label.add_theme_color_override("font_color", Tokens.TEXT_900)
		_body.add_child(label)

	for child in _actions.get_children():
		child.free()
	for action in actions:
		var button := Button.new()
		button.text = String(action.get("label", "OK"))
		button.focus_mode = Control.FOCUS_NONE
		if bool(action.get("primary", false)):
			button.theme_type_variation = &"PrimaryButton"
		button.pressed.connect(_on_action_pressed.bind(StringName(str(action.get("id", "ok")))))
		_actions.add_child(button)

	_shade.visible = true
	_panel.visible = true
	_center()
	return true


func close() -> void:
	if not _open:
		return
	_open = false
	_shade.visible = false
	_panel.visible = false
	GameState.play_state = _previous_play_state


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

	var actions_margin := MarginContainer.new()
	actions_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions_margin.add_theme_constant_override("margin_left", Tokens.MODAL_ACTIONS_PAD_H)
	actions_margin.add_theme_constant_override("margin_right", Tokens.MODAL_ACTIONS_PAD_H)
	actions_margin.add_theme_constant_override("margin_top", Tokens.MODAL_ACTIONS_PAD_TOP)
	actions_margin.add_theme_constant_override("margin_bottom", Tokens.MODAL_ACTIONS_PAD_BOTTOM)
	column.add_child(actions_margin)

	_actions = HBoxContainer.new()
	_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions.alignment = BoxContainer.ALIGNMENT_END
	_actions.add_theme_constant_override("separation", 8)
	actions_margin.add_child(_actions)


func _center() -> void:
	if _panel == null or size.x <= 0.0:
		return
	var width := minf(float(WIDTH), size.x - 40.0)
	_panel.size = Vector2(width, _panel.get_combined_minimum_size().y)
	_panel.position = ((size - _panel.size) * 0.5).floor()


func _on_action_pressed(action_id: StringName) -> void:
	action_selected.emit(action_id)


func _on_shade_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			close()
			accept_event()
