class_name UtilityBar
extends GlassPanel
## Docked into the top-right corner: the overlay toggles, the world-grid snap toggle
## and the grid increment popover trigger, then undo/redo. The HUD never mutates state
## directly: overlays go through OverlayService, grid through GridManager, history
## through CommandStack.
##
## P2.3 wires the overlay buttons to the real service. UX2.5 hides an overlay whose
## provider is not registered instead of showing a disabled placeholder (PLAN §2,
## F13); a live one toggles, and its pressed state is always re-read from
## OverlayService, so group exclusivity is the service's truth and not a second copy
## kept here. Provider registration has no signal (CR-019), so a 2 Hz signature poll
## adds or removes a button when its lane registers or leaves.

signal increment_requested()

const BUTTON := 28


var _overlays: Array[IconButton] = []
var _overlay_chips: Dictionary = {}  ## StringName -> IconButton
var _overlay_box: HBoxContainer = null
var _overlay_divider: ColorRect = null
var _row: HBoxContainer = null
var _grid_button: IconButton = null
var _increment_button: Button = null
var _undo_button: IconButton = null
var _redo_button: IconButton = null
var _poll_accumulator := 0.0
var _signature := ""


func _ready() -> void:
	super._ready()
	set_corner_radii(0, 0, 0, Tokens.DOCK_RADIUS)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	EventBus.stack_changed.connect(_on_stack_changed)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	GridManager.grid_changed.connect(_on_grid_changed)
	_on_stack_changed(CommandStack.can_undo(), CommandStack.can_redo())
	_on_grid_changed(GridManager.grid_enabled, GridManager.snap_increment, GridManager.angle_snap_deg)
	refresh_overlay_buttons()
	set_process(true)


func _exit_tree() -> void:
	if EventBus.stack_changed.is_connected(_on_stack_changed):
		EventBus.stack_changed.disconnect(_on_stack_changed)
	if EventBus.overlay_toggled.is_connected(_on_overlay_toggled):
		EventBus.overlay_toggled.disconnect(_on_overlay_toggled)
	if GridManager.grid_changed.is_connected(_on_grid_changed):
		GridManager.grid_changed.disconnect(_on_grid_changed)


func _process(delta: float) -> void:
	poll(delta)


## The 2 Hz provider-presence beat (CR-019). Public so the HUD and the tests can
## step it without waiting on wall-clock time; refresh_overlay_buttons() is the
## forced path.
func poll(delta: float) -> void:
	_poll_accumulator += delta
	if _poll_accumulator < OverlayCatalog.POLL_SECONDS:
		return
	_poll_accumulator = 0.0
	if OverlayCatalog.provider_signature(OverlayCatalog.TOOLBAR_IDS) != _signature:
		refresh_overlay_buttons()


func get_overlay_buttons() -> Array[IconButton]:
	return _overlays


func get_overlay_button(id: StringName) -> IconButton:
	return _overlay_chips.get(id) as IconButton


## Re-read the live overlays from OverlayService and rebuild the visible buttons
## when a provider registers or leaves. Public so the HUD and the tests can force
## the state without waiting on the poll.
func refresh_overlay_buttons() -> void:
	var signature := OverlayCatalog.provider_signature(OverlayCatalog.TOOLBAR_IDS)
	if signature != _signature:
		_rebuild_overlay_buttons()
	for id in _overlay_chips:
		var button := _overlay_chips[id] as IconButton
		if button == null:
			continue
		var active := OverlayService.is_active(id)
		var overlay_label := OverlayCatalog.label(id)
		button.set_pressed_no_signal(active)
		button.disabled = false
		button.tooltip_text = _overlay_tooltip(overlay_label, active)
		button.refresh_tint()
	_signature = signature


func _rebuild_overlay_buttons() -> void:
	if _overlay_box == null:
		return
	for child in _overlay_box.get_children():
		_overlay_box.remove_child(child)
		child.queue_free()
	_overlays.clear()
	_overlay_chips.clear()
	for id in OverlayCatalog.ids_with_provider(OverlayCatalog.TOOLBAR_IDS):
		var button := IconButton.new()
		_overlay_box.add_child(button)
		button.custom_minimum_size = Vector2(BUTTON, BUTTON)
		button.setup(OverlayCatalog.icon_for(id), "", 16.0)
		button.toggle_mode = true
		button.set_toggle_style(Tokens.BLUE_100, 8)
		button.toggled.connect(_on_overlay_button_toggled.bind(id))
		_overlays.append(button)
		_overlay_chips[id] = button
	var has_overlays := _overlays.size() > 0
	_overlay_box.visible = has_overlays
	if _overlay_divider != null:
		_overlay_divider.visible = has_overlays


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
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)
	add_child(margin)

	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", 6)
	margin.add_child(_row)

	_overlay_box = HBoxContainer.new()
	_overlay_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_box.add_theme_constant_override("separation", 6)
	_overlay_box.visible = false
	_row.add_child(_overlay_box)

	_overlay_divider = _divider()
	_overlay_divider.visible = false
	_row.add_child(_overlay_divider)

	_grid_button = IconButton.new()
	_row.add_child(_grid_button)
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
	_row.add_child(_increment_button)
	_increment_button.custom_minimum_size = Vector2(56, 28)
	_increment_button.pressed.connect(_on_increment_pressed)

	_row.add_child(_divider())

	_undo_button = IconButton.new()
	_row.add_child(_undo_button)
	_undo_button.custom_minimum_size = Vector2(BUTTON, BUTTON)
	_undo_button.setup(&"ti-rotate", "Undo (Ctrl+Z)", 15.0)
	_undo_button.pressed.connect(_on_undo_pressed)

	_redo_button = IconButton.new()
	_row.add_child(_redo_button)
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


func _overlay_tooltip(overlay_label: String, active: bool) -> String:
	if active:
		return "Hide %s overlay" % overlay_label
	return "Show %s overlay" % overlay_label


func _on_overlay_button_toggled(pressed: bool, id: StringName) -> void:
	OverlayService.set_overlay(id, pressed)
	# A refused toggle (no provider) or a group peer switching off is visible only
	# after re-reading the service.
	refresh_overlay_buttons()


func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	refresh_overlay_buttons()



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
