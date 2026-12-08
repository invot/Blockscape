class_name UtilityBar
extends GlassPanel
## Docked into the top-right corner: overlay placeholders, the world-grid snap toggle and the grid
## increment popover trigger, then undo/redo. The HUD never mutates state directly:
## grid goes through GridManager, history through CommandStack.

signal increment_requested()

const BUTTON := 28
const OVERLAYS := [
	{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine"},
	{"id": &"traffic", "label": "Traffic", "icon": &"ti-road"},
	{"id": &"safety", "label": "Safety", "icon": &"ti-shield-check"},
	{"id": &"education", "label": "Education", "icon": &"ti-school"},
	{"id": &"land_value", "label": "Land value", "icon": &"ti-cash"},
	{"id": &"grids", "label": "Grids", "icon": &"ti-square"},
]

var _overlays: Array[IconButton] = []
var _grid_button: IconButton = null
var _increment_button: Button = null
var _undo_button: IconButton = null
var _redo_button: IconButton = null


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, 0, Tokens.DOCK_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	EventBus.stack_changed.connect(_on_stack_changed)
	GridManager.grid_changed.connect(_on_grid_changed)
	_on_stack_changed(CommandStack.can_undo(), CommandStack.can_redo())
	_on_grid_changed(GridManager.grid_enabled, GridManager.snap_increment, GridManager.angle_snap_deg)


func get_overlay_buttons() -> Array[IconButton]:
	return _overlays


func get_grid_button() -> IconButton:
	return _grid_button


func get_increment_button() -> Button:
	return _increment_button


func get_undo_button() -> IconButton:
	return _undo_button


func get_redo_button() -> IconButton:
	return _redo_button


func _build() -> void:
	if _grid_button != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	for spec in OVERLAYS:
		var button := IconButton.new()
		row.add_child(button)
		button.custom_minimum_size = Vector2(BUTTON, BUTTON)
		button.setup(spec["icon"], "%s overlay — coming in 0.2" % String(spec["label"]), 16.0)
		button.disabled = true
		button.refresh_tint()
		_overlays.append(button)

	row.add_child(_divider())

	_grid_button = IconButton.new()
	row.add_child(_grid_button)
	_grid_button.custom_minimum_size = Vector2(BUTTON, BUTTON)
	_grid_button.setup(&"ti-grid-dots", "World grid snap", 16.0)
	_grid_button.toggle_mode = true
	_grid_button.toggled.connect(_on_grid_toggled)

	_increment_button = Button.new()
	_increment_button.focus_mode = Control.FOCUS_NONE
	_increment_button.theme_type_variation = &"PillButton"
	_increment_button.tooltip_text = "Grid increment"
	_increment_button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_increment_button.text = GridIncrementPopover.increment_label(GridManager.snap_increment)
	row.add_child(_increment_button)
	_increment_button.custom_minimum_size = Vector2(56, 28)
	_increment_button.pressed.connect(_on_increment_pressed)

	row.add_child(_divider())

	_undo_button = IconButton.new()
	row.add_child(_undo_button)
	_undo_button.custom_minimum_size = Vector2(BUTTON, BUTTON)
	_undo_button.setup(&"ti-rotate", "Undo (Ctrl+Z)", 15.0)
	_undo_button.pressed.connect(_on_undo_pressed)

	_redo_button = IconButton.new()
	row.add_child(_redo_button)
	_redo_button.custom_minimum_size = Vector2(BUTTON, BUTTON)
	_redo_button.setup(&"ti-rotate", "Redo (Ctrl+Shift+Z)", 15.0)
	_redo_button.set_flip_h(true)
	_redo_button.pressed.connect(_on_redo_pressed)


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 20)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider


func _on_grid_toggled(pressed: bool) -> void:
	if pressed != GridManager.grid_enabled:
		GridManager.toggle_grid()


func _on_grid_changed(enabled: bool, increment: float, _angle_snap_deg: float) -> void:
	if _grid_button != null:
		_grid_button.set_pressed_no_signal(enabled)
		_grid_button.tooltip_text = "Grid snap on" if enabled else "Grid snap off"
	if _increment_button != null:
		_increment_button.text = GridIncrementPopover.increment_label(increment)


func _on_increment_pressed() -> void:
	increment_requested.emit()


func _on_undo_pressed() -> void:
	if not _stroke_armed():
		CommandStack.undo()


func _on_redo_pressed() -> void:
	if not _stroke_armed():
		CommandStack.redo()


## skills/11 §8: no undo/redo while the active tool has a live drag stroke.
func _stroke_armed() -> bool:
	var tool := ToolService.get_active_tool()
	return tool != null and tool.is_armed()


func _on_stack_changed(can_undo: bool, can_redo: bool) -> void:
	if _undo_button == null or _redo_button == null:
		return
	_undo_button.disabled = not can_undo
	_redo_button.disabled = not can_redo
	_undo_button.refresh_tint()
	_redo_button.refresh_tint()
