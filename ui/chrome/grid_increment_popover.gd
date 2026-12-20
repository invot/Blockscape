class_name GridIncrementPopover
extends GlassPanel
## The 0.25 / 0.5 / 1 / 2 / 5 m grid increment picker. Emits the chosen value;
## HUDRoot applies it through GridManager and closes the popover.

signal increment_selected(value: float)

var _buttons: Array[Button] = []


func _ready() -> void:
	super._ready()
	set_corner_radius(Tokens.R_MD)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	_sync()


func open() -> void:
	_sync()
	visible = true


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func is_open() -> bool:
	return visible


## Apply an increment as if its option had been clicked (tests, shortcuts).
func select(value: float) -> void:
	increment_selected.emit(value)


func get_buttons() -> Array[Button]:
	return _buttons


## "0.25 m", "0.5 m", "1 m" — no trailing zeros, always one decimal group at most.
static func increment_label(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return "%d m" % int(roundf(value))
	var hundredths := int(roundf(value * 100.0))
	var whole := hundredths / 100
	var fraction := hundredths % 100
	if fraction % 10 == 0:
		return "%d.%d m" % [whole, fraction / 10]
	return "%d.%02d m" % [whole, fraction]


func _build() -> void:
	if not _buttons.is_empty():
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	for value in GridManager.SNAP_INCREMENTS:
		var button := Button.new()
		button.text = increment_label(float(value))
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.theme_type_variation = &"PillButton"
		button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
		button.custom_minimum_size = Vector2(62, Tokens.HIT_SIZE)
		button.pressed.connect(_on_option_pressed.bind(float(value)))
		row.add_child(button)
		_buttons.append(button)


func _on_option_pressed(value: float) -> void:
	increment_selected.emit(value)


func _sync() -> void:
	for i in _buttons.size():
		var value := float(GridManager.SNAP_INCREMENTS[i])
		_buttons[i].set_pressed_no_signal(is_equal_approx(value, GridManager.snap_increment))
