class_name ModeSwitcherModule
extends GridContainer
## The four modes as a two-by-two grid right of the minimap (HUD v2 §1): Terrain,
## Build, Community, Settings, in GameState.MODE_ORDER. Data is not a mode button
## any more: overlays live in the view panel and the budget in the money panel.
## Emits the intent; HUDRoot owns GameState.set_mode so the HUD never mutates state.
## Every button carries "Name (Key)" as its tooltip in both full and compact rows,
## read from InputMap at runtime (UX2.1).

signal mode_requested(mode: int)

const SEPARATION := Tokens.MODE_COLUMN_GAP
## Player labels. Internal names stay (`&"landscape"`); the HUD says "Terrain".
const LABELS := {
	GameState.Mode.BUILD: "Build",
	GameState.Mode.COMMUNITY: "Community",
	GameState.Mode.LANDSCAPE: "Terrain",
	GameState.Mode.SETTINGS: "Settings",
	GameState.Mode.DATA: "Data",
}
const ICONS := {
	GameState.Mode.BUILD: &"ti-hammer",
	GameState.Mode.COMMUNITY: &"ti-users",
	GameState.Mode.LANDSCAPE: &"ti-mountain",
	GameState.Mode.SETTINGS: &"ti-settings",
	GameState.Mode.DATA: &"ti-trending-up",
}
## InputMap action that selects each mode; the tooltip key comes from it.
const ACTIONS := {
	GameState.Mode.BUILD: &"mode_build",
	GameState.Mode.COMMUNITY: &"mode_community",
	GameState.Mode.LANDSCAPE: &"mode_landscape",
	GameState.Mode.SETTINGS: &"mode_settings",
	GameState.Mode.DATA: &"mode_data",
}

var _buttons: Array[ModeButton] = []
var _compact := false


func _ready() -> void:
	columns = 2
	add_theme_constant_override("h_separation", SEPARATION)
	add_theme_constant_override("v_separation", SEPARATION)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_build()
	set_active(GameState.mode)
	# The stand-alone builder (title screen > Builder) has no district: no modes.
	visible = not LaunchOptions.builder_session


## The player label for a mode, "Terrain" for the landscape mode.
static func label_for(mode: int) -> String:
	return String(LABELS.get(mode, ""))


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


## Icon-only buttons (kept for a narrow layout; the column normally has room).
func set_compact(value: bool) -> void:
	_compact = value
	for button in _buttons:
		button.set_compact(value)
	update_minimum_size()


func is_compact() -> bool:
	return _compact


func get_full_width() -> float:
	return float(ModeButton.WIDTH * 2 + SEPARATION)


func get_compact_width() -> float:
	return float(ModeButton.COMPACT_WIDTH * 2 + SEPARATION)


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
	for mode in GameState.MODE_ORDER:
		var button := ModeButton.new()
		add_child(button)
		var label := label_for(int(mode))
		var action := StringName(ACTIONS.get(int(mode), &""))
		button.setup(
			int(mode), label, ICONS.get(int(mode), &"ti-square"), ShortcutText.with_key(label, action)
		)
		button.set_compact(_compact)
		button.pressed.connect(_on_button_pressed.bind(button))
		_buttons.append(button)


func _on_button_pressed(button: ModeButton) -> void:
	mode_requested.emit(button.mode)
