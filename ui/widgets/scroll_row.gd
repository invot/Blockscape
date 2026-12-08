class_name ScrollRow
extends ScrollContainer
## Horizontal row with item snap, no scrollbar chrome. Wheel steps one item.

var _row: HBoxContainer = null
var _snap_index := 0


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
	_snap_index = 0
	scroll_horizontal = 0


## Move one item and snap to its left edge.
func step(direction: int) -> void:
	if _row == null or _row.get_child_count() == 0:
		return
	_snap_index = clampi(_snap_index + direction, 0, _row.get_child_count() - 1)
	_apply_snap.call_deferred()


func _apply_snap() -> void:
	if _row != null:
		scroll_horizontal = _offset_for(_snap_index)


func get_snap_index() -> int:
	return _snap_index


func get_snap_offset(index: int) -> int:
	return _offset_for(index)


func get_row() -> HBoxContainer:
	return _row


func _build_row() -> void:
	if _row != null:
		return
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	add_child(_row)


func _offset_for(index: int) -> int:
	if _row == null:
		return 0
	var offset := 0.0
	var separation := float(_row.get_theme_constant("separation"))
	for i in mini(index, _row.get_child_count()):
		var child := _row.get_child(i) as Control
		offset += child.get_combined_minimum_size().x + separation
	return int(offset)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step(1)
			accept_event()
		elif mouse.button_index == MOUSE_BUTTON_WHEEL_UP:
			step(-1)
			accept_event()
