class_name ModeSwitcherModule
extends HBoxContainer
## Community | Build | Data | Settings (ADR-012). Emits the intent; HUDRoot owns
## GameState.set_mode so the HUD never mutates state directly.

signal mode_requested(mode: int)

const SEPARATION := 4

var _buttons: Array[ModeButton] = []
var _compact := false


func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", SEPARATION)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	set_active(GameState.mode)


func set_active(mode: int) -> void:
	for button in _buttons:
		button.set_active(button.mode == mode)


## Emit the intent without a pointer, for HUDRoot and tests.
func request_mode(mode: int) -> void:
	mode_requested.emit(mode)


## Fire the mode button's pressed signal, so the click path is exercised too.
func activate(mode: int) -> void:
	for button in _buttons:
		if button.mode == mode:
			button.pressed.emit()
			return


## Icon-only buttons when the bottom bar is short of room (see BottomBar).
func set_compact(value: bool) -> void:
	_compact = value
	for button in _buttons:
		button.set_compact(value)
	update_minimum_size()


func is_compact() -> bool:
	return _compact


## The row's width with labels, and icon-only, whatever it shows now.
func get_full_width() -> float:
	return _width_for(ModeButton.WIDTH)


func get_compact_width() -> float:
	return _width_for(ModeButton.COMPACT_WIDTH)


func _width_for(button_width: float) -> float:
	var count := maxi(_buttons.size(), 1)
	return button_width * count + SEPARATION * (count - 1)


func get_buttons() -> Array[ModeButton]:
	return _buttons


func get_button(mode: int) -> ModeButton:
	for button in _buttons:
		if button.mode == mode:
			return button
	return null


func _build() -> void:
	if not _buttons.is_empty():
		return
	var specs := [
		{
			"mode": GameState.Mode.COMMUNITY,
			"label": "Community",
			"caption": "Plan",
			"icon": &"ti-users",
		},
		{
			"mode": GameState.Mode.BUILD,
			"label": "Build",
			"caption": "Create",
			"icon": &"ti-hammer",
		},
		{
			"mode": GameState.Mode.DATA,
			"label": "Data",
			"caption": "Insight",
			"icon": &"ti-trending-up",
		},
		{
			"mode": GameState.Mode.SETTINGS,
			"label": "Settings",
			"caption": "Rules",
			"icon": &"ti-settings",
		},
	]
	for spec in specs:
		var button := ModeButton.new()
		add_child(button)
		button.setup(
			int(spec["mode"]), String(spec["label"]), String(spec["caption"]), spec["icon"]
		)
		button.set_compact(_compact)
		button.pressed.connect(_on_button_pressed.bind(button))
		_buttons.append(button)


func _on_button_pressed(button: ModeButton) -> void:
	mode_requested.emit(button.mode)
