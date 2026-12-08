class_name HUDRoot
extends Control
## The only HUD root (skill 07 §3). Owns the layout, the mode/flyout coupling and
## every modal intent; each panel below is reachable by a scene-unique %Name.
##
## The root is MOUSE_FILTER_IGNORE and each panel stops only its own background,
## so a drag between panels still reaches the camera (skill 07 §3). While the grid
## increment popover is open a click-catcher covers the world; one click anywhere
## dismisses it, which is what a popover has to do.

const BAR_HEIGHT := BottomBar.HEIGHT
const TOAST_TOP := 24
const TOAST_MAX_WIDTH := 560
const EDGE := 24
const POPOVER_GAP := 8

@onready var _chip: DistrictStatusChip = %DistrictStatusChip
@onready var _utility_bar: UtilityBar = %UtilityBar
@onready var _toast_stack: ToastStack = %ToastStack
@onready var _flyout: FlyoutDrawer = %FlyoutDrawer
@onready var _increment_popover: GridIncrementPopover = %GridIncrementPopover
@onready var _bottom_bar: BottomBar = %BottomBar
@onready var _modal: ModalHost = %ModalHost

var _popover_blocker: Control = null


func _enter_tree() -> void:
	# Set before any child enters the tree, so every inherited style resolves.
	theme = ThemeBuilder.build()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	resized.connect(_relayout)
	_chip.overview_requested.connect(_on_overview_requested)
	_utility_bar.increment_requested.connect(_on_increment_requested)
	get_mode_switcher().mode_requested.connect(_on_mode_requested)
	_flyout.config_requested.connect(_on_config_requested)
	_increment_popover.increment_selected.connect(_on_increment_selected)
	_modal.action_selected.connect(_on_modal_action)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	_build_popover_blocker()
	get_mode_switcher().set_active(GameState.mode)
	_flyout.open_with(GameState.get_mode_name())
	_relayout.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _increment_popover.is_open():
		_close_popover()
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()
		return
	# Ctrl+Z / Ctrl+Shift+Z. The buttons share this path; a focused text field
	# keeps the events for its own undo so typing never rewinds the district.
	if _modal != null and _modal.is_open():
		return
	if event.is_action_pressed(&"undo"):
		if not _text_field_has_focus() and CommandStack.can_undo():
			CommandStack.undo()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"redo"):
		if not _text_field_has_focus() and CommandStack.can_redo():
			CommandStack.redo()
			get_viewport().set_input_as_handled()


# --- accessors --------------------------------------------------------------

func get_chip() -> DistrictStatusChip:
	return _chip


func get_utility_bar() -> UtilityBar:
	return _utility_bar


func get_toast_stack() -> ToastStack:
	return _toast_stack


func get_flyout() -> FlyoutDrawer:
	return _flyout


func get_increment_popover() -> GridIncrementPopover:
	return _increment_popover


func get_bottom_bar() -> BottomBar:
	return _bottom_bar


func get_modal_host() -> ModalHost:
	return _modal


func get_mode_switcher() -> ModeSwitcherModule:
	return _bottom_bar.get_mode_switcher()


func get_mini_map() -> MiniMapModule:
	return _bottom_bar.get_mini_map()


func get_vitals() -> VitalsModule:
	return _bottom_bar.get_vitals()


func get_popover_blocker() -> Control:
	return _popover_blocker


# --- layout -----------------------------------------------------------------

## The whole HUD layout for a viewport size. Public and explicit so the two
## acceptance sizes are testable without resizing a window.
func layout_for_size(viewport: Vector2) -> void:
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return

	var bar_width := minf(Tokens.BAR_MAX_WIDTH, maxf(viewport.x - Tokens.BAR_MARGIN * 2.0, 0.0))
	_bottom_bar.size = Vector2(bar_width, BAR_HEIGHT)
	var bar_size := _bottom_bar.size
	_bottom_bar.position = Vector2(
		roundf((viewport.x - bar_size.x) * 0.5), viewport.y - Tokens.BAR_MARGIN - bar_size.y
	)

	_flyout.size = Vector2(bar_width, FlyoutDrawer.HEIGHT)
	var drawer_size := _flyout.size
	_flyout.set_target_position(Vector2(
		_bottom_bar.position.x,
		_bottom_bar.position.y - Tokens.FLYOUT_MARGIN_BOTTOM - drawer_size.y
	))

	_chip.size = _chip.get_combined_minimum_size()
	_chip.position = Vector2(Tokens.CHIP_LEFT, Tokens.CHIP_TOP)

	var utility_size := _utility_bar.get_combined_minimum_size()
	_utility_bar.size = utility_size
	_utility_bar.position = Vector2(viewport.x - EDGE - utility_size.x, Tokens.CHIP_TOP)

	var popover_size := _increment_popover.get_combined_minimum_size()
	_increment_popover.size = popover_size
	_increment_popover.position = Vector2(
		_utility_bar.position.x + utility_size.x - popover_size.x,
		_utility_bar.position.y + utility_size.y + POPOVER_GAP
	)

	_toast_stack.size = Vector2(
		minf(TOAST_MAX_WIDTH, maxf(viewport.x - EDGE * 2.0, 0.0)),
		_toast_stack.get_combined_minimum_size().y
	)
	_toast_stack.position = Vector2(
		roundf((viewport.x - _toast_stack.size.x) * 0.5), TOAST_TOP
	)
	_toast_stack.fit()

	_modal.size = viewport
	if _popover_blocker != null:
		_popover_blocker.position = Vector2.ZERO
		_popover_blocker.size = viewport


func _relayout() -> void:
	layout_for_size(size)


# --- popover ----------------------------------------------------------------

## A full-viewport, invisible click-catcher under the popover. Without it the
## popover would float over the scene until its trigger was pressed again.
func _build_popover_blocker() -> void:
	_popover_blocker = Control.new()
	_popover_blocker.name = "PopoverBlocker"
	_popover_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_popover_blocker.visible = false
	add_child(_popover_blocker)
	move_child(_popover_blocker, _increment_popover.get_index())
	_popover_blocker.gui_input.connect(_on_popover_blocker_input)


func _on_popover_blocker_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
			_close_popover()
			accept_event()


func _close_popover() -> void:
	_increment_popover.close()
	if _popover_blocker != null:
		_popover_blocker.visible = false


func _on_increment_requested() -> void:
	_increment_popover.toggle()
	if _popover_blocker != null:
		_popover_blocker.visible = _increment_popover.is_open()
	_relayout()


func _on_increment_selected(value: float) -> void:
	GridManager.set_snap_increment(value)
	_close_popover()


# --- intents ----------------------------------------------------------------

func _on_mode_requested(mode: int) -> void:
	if GameState.mode == mode:
		if _flyout.is_open():
			_flyout.close()
		else:
			_flyout.open_with(GameState.get_mode_name())
		# A toggle button flips itself on click; the mode is the source of truth.
		get_mode_switcher().set_active(GameState.mode)
		return
	GameState.set_mode(mode)


func _text_field_has_focus() -> bool:
	if not is_inside_tree():
		return false
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


func _on_ui_mode_changed(mode_name: StringName) -> void:
	get_mode_switcher().set_active(GameState.mode)
	_flyout.open_with(mode_name)
	_close_popover()


func _on_overview_requested() -> void:
	_close_popover()
	_modal.open(
		&"district_overview",
		"District overview",
		[
			"District: %s" % GameState.district_name,
			"Population: %d" % GameState.population,
			"Founded: %d" % GameState.founded_year,
			"Mode: %s" % FlyoutDrawer.mode_label(GameState.get_mode_name()),
		],
		[{"id": &"close", "label": "Close", "primary": true}]
	)


func _on_config_requested(_id: StringName, title: String) -> void:
	_close_popover()
	_modal.open(
		&"config_sheet",
		title,
		[
			"A shared ConfigSheet renders chip selectors, sliders and a dual range.",
			"The full schema control set arrives with the 0.1 HUD binding.",
		],
		[{"id": &"close", "label": "Done", "primary": true}]
	)


func _on_modal_action(_action_id: StringName) -> void:
	_modal.close()
