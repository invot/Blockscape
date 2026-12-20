class_name ToolStrip
extends GlassPanel
## Docked top-centre (HUD v2 §1, §8.2): Select, Sample and Bulldoze, a divider, then
## Undo, Redo, the world-grid toggle and the grid-increment button. It replaces the
## old UtilityBar and the floating cursor toolbar.
##
## The three tool buttons send `tool:select`, `tool:eyedropper` and `tool:demolish`
## on EventBus.action_requested, the channel the cursor toolbar used; the owning lane
## arms the tool. The active button follows EventBus.tool_activated/tool_deactivated,
## so the strip never keeps its own copy of which tool is on.

signal increment_requested()

const TOOLS: Array[Dictionary] = [
	{"id": &"select", "label": "Select", "icon": &"ti-pointer"},
	{"id": &"eyedropper", "label": "Sample", "icon": &"ti-focus-centered"},
	{"id": &"demolish", "label": "Bulldoze", "icon": &"ti-bulldozer"},
]
const TOOL_ACTION_PREFIX := "tool:"
## At this width and up the three tool buttons show their short text label beside
## the glyph (1920 px yes, 1280 px icons with tooltips only).
const LABELS_MIN_WIDTH := 1600.0

var _tool_buttons: Dictionary = {}  ## StringName -> IconButton
var _grid_button: IconButton = null
var _increment_button: Button = null
var _undo_button: IconButton = null
var _redo_button: IconButton = null
var _active_tool := &""
var _labels_visible := true


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, Tokens.DOCK_RADIUS, Tokens.DOCK_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	EventBus.stack_changed.connect(_on_stack_changed)
	EventBus.tool_activated.connect(_on_tool_activated)
	EventBus.tool_deactivated.connect(_on_tool_deactivated)
	GridManager.grid_changed.connect(_on_grid_changed)
	_on_stack_changed(CommandStack.can_undo(), CommandStack.can_redo())
	_on_grid_changed(GridManager.grid_enabled, GridManager.snap_increment, GridManager.angle_snap_deg)
	var tool := ToolService.get_active_tool()
	if tool != null:
		_set_active_tool(StringName(str(tool.get(&"tool_id"))))


func _exit_tree() -> void:
	if EventBus.stack_changed.is_connected(_on_stack_changed):
		EventBus.stack_changed.disconnect(_on_stack_changed)
	if EventBus.tool_activated.is_connected(_on_tool_activated):
		EventBus.tool_activated.disconnect(_on_tool_activated)
	if EventBus.tool_deactivated.is_connected(_on_tool_deactivated):
		EventBus.tool_deactivated.disconnect(_on_tool_deactivated)
	if GridManager.grid_changed.is_connected(_on_grid_changed):
		GridManager.grid_changed.disconnect(_on_grid_changed)


# --- accessors ----------------------------------------------------------------

func get_tool_button(tool_id: StringName) -> IconButton:
	return _tool_buttons.get(tool_id) as IconButton


func get_tool_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for spec in TOOLS:
		out.append(spec["id"])
	return out


func get_active_tool_id() -> StringName:
	return _active_tool


func get_grid_button() -> IconButton:
	return _grid_button


func get_increment_button() -> Button:
	return _increment_button


func get_undo_button() -> IconButton:
	return _undo_button


func get_redo_button() -> IconButton:
	return _redo_button


## Press a tool button without a pointer (tests, a future hotkey).
func activate_tool(tool_id: StringName) -> void:
	var button := get_tool_button(tool_id)
	if button != null:
		button.pressed.emit()


## Show the short text label beside the three tool glyphs when the row has room
## for it, so 1920 px names Select, Sample and Bulldoze and 1280 px stays icons.
func fit_to_width(width: float) -> void:
	set_labels_visible(width >= LABELS_MIN_WIDTH)


func set_labels_visible(value: bool) -> void:
	if value == _labels_visible:
		return
	_labels_visible = value
	for id in _tool_buttons:
		(_tool_buttons[id] as IconButton).set_caption_visible(value)
	update_minimum_size()


func are_labels_visible() -> bool:
	return _labels_visible


# --- build --------------------------------------------------------------------

func _build() -> void:
	if _grid_button != null:
		return
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_right", Tokens.TOP_PAD_H)
	margin.add_theme_constant_override("margin_top", Tokens.TOP_PAD_V)
	margin.add_theme_constant_override("margin_bottom", Tokens.TOP_PAD_V)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", Tokens.TOP_GAP)
	margin.add_child(row)

	for spec in TOOLS:
		var button := IconButton.new()
		row.add_child(button)
		button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
		button.setup(spec["icon"], String(spec["label"]), 16.0)
		button.toggle_mode = true
		button.set_toggle_style(Tokens.BLUE_100, 8)
		button.set_caption(String(spec["label"]))
		button.set_caption_visible(_labels_visible)
		button.pressed.connect(_on_tool_pressed.bind(StringName(spec["id"])))
		_tool_buttons[spec["id"]] = button

	row.add_child(_divider())

	_undo_button = IconButton.new()
	row.add_child(_undo_button)
	_undo_button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	_undo_button.setup(&"ti-arrow-back-up", ShortcutText.with_key("Undo", &"undo"), 15.0)
	_undo_button.pressed.connect(_on_undo_pressed)

	_redo_button = IconButton.new()
	row.add_child(_redo_button)
	_redo_button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	_redo_button.setup(&"ti-arrow-forward-up", ShortcutText.with_key("Redo", &"redo"), 15.0)
	_redo_button.pressed.connect(_on_redo_pressed)

	row.add_child(_divider())

	_grid_button = IconButton.new()
	row.add_child(_grid_button)
	_grid_button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	_grid_button.setup(&"ti-grid-dots", ShortcutText.with_key("Grid snap", &"grid_snap_toggle"), 16.0)
	_grid_button.toggle_mode = true
	_grid_button.toggled.connect(_on_grid_toggled)

	_increment_button = Button.new()
	_increment_button.focus_mode = Control.FOCUS_NONE
	_increment_button.theme_type_variation = &"PillButton"
	_increment_button.tooltip_text = "Grid increment"
	_increment_button.add_theme_font_size_override("font_size", Tokens.FS_TINY)
	_increment_button.text = GridIncrementPopover.increment_label(GridManager.snap_increment)
	_increment_button.custom_minimum_size = Vector2(56, Tokens.TOP_BUTTON)
	_increment_button.pressed.connect(_on_increment_pressed)
	row.add_child(_increment_button)


func _divider() -> ColorRect:
	var divider := ColorRect.new()
	divider.color = Tokens.LINE_STRONG
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(1, 20)
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return divider


# --- intents ------------------------------------------------------------------

func _on_tool_pressed(tool_id: StringName) -> void:
	EventBus.action_requested.emit(StringName(TOOL_ACTION_PREFIX + String(tool_id)), null)
	# The toggle flipped itself on click; the bus decides what is really active.
	_apply_active()


func _on_tool_activated(tool_id: StringName) -> void:
	_set_active_tool(tool_id)


func _on_tool_deactivated(tool_id: StringName) -> void:
	if tool_id == _active_tool:
		_set_active_tool(&"")


func _set_active_tool(tool_id: StringName) -> void:
	_active_tool = tool_id
	_apply_active()


func _apply_active() -> void:
	for id in _tool_buttons:
		var button := _tool_buttons[id] as IconButton
		button.set_pressed_no_signal(id == _active_tool)
		button.refresh_tint()


func _on_grid_toggled(pressed: bool) -> void:
	if pressed != GridManager.grid_enabled:
		GridManager.toggle_grid()


func _on_grid_changed(enabled: bool, increment: float, _angle_snap_deg: float) -> void:
	if _grid_button != null:
		_grid_button.set_pressed_no_signal(enabled)
		_grid_button.tooltip_text = ShortcutText.with_key("Grid snap", &"grid_snap_toggle")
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
