class_name HUDRoot
extends Control
## The only HUD root (skill 07 §3). Owns the layout, the mode/flyout coupling and
## every modal intent; each panel below is reachable by a scene-unique %Name.
##
## The root is MOUSE_FILTER_IGNORE and each panel stops only its own background,
## so a drag between panels still reaches the camera (skill 07 §3).

const BAR_HEIGHT := 100
const FLYOUT_HEIGHT := 250
const TOAST_TOP := 24
const TOAST_MAX_WIDTH := 560
const EDGE := 24
const POPOVER_GAP := 8

@onready var chip: DistrictStatusChip = %DistrictStatusChip
@onready var utility_bar: UtilityBar = %UtilityBar
@onready var toast_stack: ToastStack = %ToastStack
@onready var flyout: FlyoutDrawer = %FlyoutDrawer
@onready var increment_popover: GridIncrementPopover = %GridIncrementPopover
@onready var bottom_bar: BottomBar = %BottomBar
@onready var modal: ModalHost = %ModalHost

var _viewport := Vector2.ZERO


func _enter_tree() -> void:
	# Set before any child enters the tree, so every inherited style resolves.
	theme = ThemeBuilder.build()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	resized.connect(_relayout)
	chip.overview_requested.connect(_on_overview_requested)
	utility_bar.increment_requested.connect(_on_increment_requested)
	get_mode_switcher().mode_requested.connect(_on_mode_requested)
	flyout.config_requested.connect(_on_config_requested)
	increment_popover.increment_selected.connect(_on_increment_selected)
	modal.action_selected.connect(_on_modal_action)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	get_mode_switcher().set_active(GameState.mode)
	flyout.open_with(GameState.get_mode_name())
	_relayout.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and increment_popover.is_open():
		increment_popover.close()
		var viewport := get_viewport()
		if viewport != null:
			viewport.set_input_as_handled()


# --- accessors --------------------------------------------------------------

func get_chip() -> DistrictStatusChip:
	return chip


func get_utility_bar() -> UtilityBar:
	return utility_bar


func get_toast_stack() -> ToastStack:
	return toast_stack


func get_flyout() -> FlyoutDrawer:
	return flyout


func get_increment_popover() -> GridIncrementPopover:
	return increment_popover


func get_bottom_bar() -> BottomBar:
	return bottom_bar


func get_modal_host() -> ModalHost:
	return modal


func get_mode_switcher() -> ModeSwitcherModule:
	return bottom_bar.get_mode_switcher()


func get_mini_map() -> MiniMapModule:
	return bottom_bar.get_mini_map()


func get_vitals() -> VitalsModule:
	return bottom_bar.get_vitals()


# --- layout -----------------------------------------------------------------

## The whole HUD layout for a viewport size. Public and explicit so the two
## acceptance sizes are testable without resizing a window.
func layout_for_size(viewport: Vector2) -> void:
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return
	_viewport = viewport

	var bar_width := minf(Tokens.BAR_MAX_WIDTH, maxf(viewport.x - Tokens.BAR_MARGIN * 2.0, 0.0))
	bottom_bar.size = Vector2(bar_width, BAR_HEIGHT)
	var bar_size := bottom_bar.size
	bottom_bar.position = Vector2(
		roundf((viewport.x - bar_size.x) * 0.5), viewport.y - Tokens.BAR_MARGIN - bar_size.y
	)

	flyout.size = Vector2(bar_width, FLYOUT_HEIGHT)
	var drawer_size := flyout.size
	flyout.position = Vector2(
		bottom_bar.position.x,
		bottom_bar.position.y - Tokens.FLYOUT_MARGIN_BOTTOM - drawer_size.y
	)

	chip.size = chip.get_combined_minimum_size()
	chip.position = Vector2(Tokens.CHIP_LEFT, Tokens.CHIP_TOP)

	var utility_size := utility_bar.get_combined_minimum_size()
	utility_bar.size = utility_size
	utility_bar.position = Vector2(viewport.x - EDGE - utility_size.x, Tokens.CHIP_TOP)

	var popover_size := increment_popover.get_combined_minimum_size()
	increment_popover.size = popover_size
	increment_popover.position = Vector2(
		utility_bar.position.x + utility_size.x - popover_size.x,
		utility_bar.position.y + utility_size.y + POPOVER_GAP
	)

	toast_stack.size = Vector2(
		minf(TOAST_MAX_WIDTH, maxf(viewport.x - EDGE * 2.0, 0.0)),
		toast_stack.get_combined_minimum_size().y
	)
	toast_stack.position = Vector2(
		roundf((viewport.x - toast_stack.size.x) * 0.5), TOAST_TOP
	)
	toast_stack.fit()

	modal.size = viewport


func _relayout() -> void:
	layout_for_size(size)


# --- intents ----------------------------------------------------------------

func _on_mode_requested(mode: int) -> void:
	if GameState.mode == mode:
		if flyout.visible:
			flyout.close()
		else:
			flyout.open_with(GameState.get_mode_name())
		# A toggle button flips itself on click; the mode is the source of truth.
		get_mode_switcher().set_active(GameState.mode)
		return
	GameState.set_mode(mode)


func _on_ui_mode_changed(mode_name: StringName) -> void:
	get_mode_switcher().set_active(GameState.mode)
	flyout.open_with(mode_name)
	increment_popover.close()


func _on_overview_requested() -> void:
	increment_popover.close()
	modal.open(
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
	increment_popover.close()
	modal.open(
		&"config_sheet",
		title,
		[
			"A shared ConfigSheet renders chip selectors, sliders and a dual range.",
			"The full schema control set arrives with the 0.1 HUD binding.",
		],
		[{"id": &"close", "label": "Done", "primary": true}]
	)


func _on_modal_action(_action_id: StringName) -> void:
	modal.close()


func _on_increment_requested() -> void:
	increment_popover.toggle()
	_relayout()


func _on_increment_selected(value: float) -> void:
	GridManager.set_snap_increment(value)
	increment_popover.close()
