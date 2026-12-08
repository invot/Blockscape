class_name ScrollRow
extends ScrollContainer
## Horizontal row of cards/tiles; scrollbar chrome hidden, wheel scrolls sideways.

var _row: HBoxContainer = null


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	follow_focus = true
	custom_minimum_size.y = 110
	_build_row()
	var bar := get_h_scroll_bar()
	if bar != null:
		bar.visible = false


func setup(items: Array[Control]) -> void:
	_build_row()
	for child in _row.get_children():
		child.free()
	for item in items:
		_row.add_child(item)


func get_row() -> HBoxContainer:
	return _row


func _build_row() -> void:
	if _row != null:
		return
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	add_child(_row)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll_horizontal += 40
			accept_event()
		elif mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll_horizontal -= 40
			accept_event()
