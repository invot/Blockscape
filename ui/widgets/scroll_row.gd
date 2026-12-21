class_name ScrollRow
extends ScrollContainer
## Horizontal row with item snap, no scrollbar chrome. Wheel steps one item.
## scroll_state_changed tells a host when there is more to either side, so it can
## show back / forward chevrons: with the scrollbar hidden, a clipped tile was the
## only hint that the row scrolls.

signal scroll_state_changed(can_back: bool, can_forward: bool)

var _row: BoxContainer = null
var _last_state := Vector2i(-1, -1)
var _snap_index := 0


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	follow_focus = true
	custom_minimum_size.y = Tokens.CONTENT_BAND_H
	_build_row()
	var bar := get_h_scroll_bar()
	if bar != null:
		bar.visible = false
		bar.value_changed.connect(_on_scroll_changed.unbind(1))
		bar.changed.connect(_on_scroll_changed)
	resized.connect(_on_scroll_changed)


## True when content is hidden to the left or right of the visible window.
func can_scroll_back() -> bool:
	return scroll_horizontal > 0


func can_scroll_forward() -> bool:
	var bar := get_h_scroll_bar()
	if bar == null or _row == null:
		return false
	return bar.value + bar.page < bar.max_value - 1.0


func _on_scroll_changed() -> void:
	var state := Vector2i(int(can_scroll_back()), int(can_scroll_forward()))
	if state == _last_state:
		return
	_last_state = state
	scroll_state_changed.emit(state.x == 1, state.y == 1)


func setup(items: Array[Control]) -> void:
	_build_row()
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()
	for item in items:
		_row.add_child(item)
	reset_scroll()


func reset_scroll() -> void:
	_snap_index = 0
	scroll_horizontal = 0


## Move one item and snap to its left edge.
func step(direction: int) -> void:
	if _row == null or _row.get_child_count() == 0:
		return
	var count := 0
	for item: Control in _row.get_children():
		if item.visible:
			count += 1
	_snap_index = clampi(_snap_index + direction, 0, maxi(0, count - 1))
	# Past the last full view a forward step only moves the index; keep it where
	# the scroll actually is, so the next back step is not swallowed.
	var bar := get_h_scroll_bar()
	if bar != null and direction > 0 and bar.max_value > bar.page and bar.page > 0.0:
		var limit := bar.max_value - bar.page
		while _snap_index > 0 and _offset_for(_snap_index - 1) >= limit:
			_snap_index -= 1
	_apply_snap.call_deferred()


func _apply_snap() -> void:
	if _row != null:
		scroll_horizontal = _offset_for(_snap_index)


func get_snap_index() -> int:
	return _snap_index


func get_snap_offset(index: int) -> int:
	return _offset_for(index)


func get_row() -> BoxContainer:
	return _row


## Pile the items up instead of laying them side by side.
func set_stacked(value: bool) -> void:
	_build_row()
	_row.vertical = value


func _build_row() -> void:
	if _row != null:
		return
	# A plain BoxContainer: HBoxContainer cannot turn vertical.
	_row = BoxContainer.new()
	_row.add_theme_constant_override("separation", Tokens.CONTENT_GAP)
	add_child(_row)


func _offset_for(index: int) -> int:
	if _row == null:
		return 0
	var offset := 0.0
	var separation := float(_row.get_theme_constant("separation"))
	var remaining := index
	for child: Control in _row.get_children():
		if remaining <= 0:
			break
		if not child.visible:
			continue
		offset += child.get_combined_minimum_size().x + separation
		remaining -= 1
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
