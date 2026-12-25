class_name HUDRoot
extends Control
## The only HUD root (skill 07 §3). Owns the layout, the mode/flyout coupling and
## every modal intent; each panel below is reachable by a scene-unique %Name.
##
## The root is MOUSE_FILTER_IGNORE and each panel stops only its own background,
## so a drag between panels still reaches the camera (skill 07 §3). While the grid
## increment popover is open a click-catcher covers the world; one click anywhere
## dismisses it, which is what a popover has to do.
##
## P1.5 adds three bindings and no new panels:
##   - FlyoutContent refreshes the drawer when a world signal says the rows changed.
##   - InspectorCard follows SelectionService and is clamped to the viewport.
##   - Every config intent (tool tile, config row, inspector action) opens the one
##     ConfigSheet through ModalHost; Settings > Game runs its four ids through the
##     shared unsaved-changes prompt and the HUD posts the result notice (UX1.1).
##
## P5.4 mounts the two Wave-5 lane surfaces by scene path (CR-042, CR-044): the
## economy lane's report card and the scenario lane's panel/picker. Neither is
## imported from `systems/`; each one hides itself while its service is absent.

## HUD v2 regions (docs/hud-v2/PROPOSAL.md §1, §8.2): ViewPanel top-left, ToolStrip
## top-centre, MoneyPanel top-right, toasts on the right edge, and the bottom panel:
## BottomBar (minimap + mode column) bottom-left, the catalog area (the drawer) in
## the middle, StatusPanel (vitals) bottom-right.
const Pivots := preload("res://ui/build_mode/bm1_4_h/pivot_preferences.gd")
## BM10.4: the View panel.
const Photo := preload("res://ui/build_mode/bm10_4_h/photo_mode.gd")
const BAR_HEIGHT := Tokens.BOTTOM_PANEL_H
const TOAST_WIDTH := Tokens.TOAST_WIDTH
const EDGE := Tokens.REGION_GAP
const POPOVER_GAP := 8

## One explicit HUD z-order (FX2/F2). Child order is not the layer contract: lane I
## mounts the two tool bars into this Control a frame after `_ready`, and a
## `move_child` to the modal index put them after every surface that was mounted
## before them, so the white options bar drew over the scenario picker and the
## monthly report. Bottom to top:
##   world           below this Control's CanvasLayer
##   Z_HUD_CHROME    view panel, tool strip, money panel, flyout, popover, bottom
##                   panel blocks, marquee
##   Z_TOOL_BAR      ToolOptionsBar, CursorToolbar (lane I scenes, mounted here)
##   Z_MODAL_SURFACE inspector, citizen card, overlay picker, scenario HUD (its panel,
##                   its picker and its completion modal), monthly report
##   Z_MODAL_SHEET   ModalHost: the one sheet that pauses the game, over every card
##   Z_TOAST         toasts, above everything
## One number per band and one table, so no mount order can invert two surfaces.
##
## Godot sorts drawing by `z_index` but input by tree order: the CanvasItem docs say
## "the Z index does not affect … the way input events are handled", and GUI picking
## walks the children last-first. The bands are therefore applied to BOTH — the z
## value and the child index — or the bar would be drawn under the picker and still
## eat its clicks.
const Z_HUD_CHROME := 0
const Z_TOOL_BAR := 10
const Z_MODAL_SURFACE := 60
const Z_MODAL_SHEET := 70
const Z_TOAST := 100
const TOOL_BAR_NAMES: Array[StringName] = [&"ToolOptionsBar", &"CursorToolbar"]
const MODAL_SURFACE_NAMES: Array[StringName] = [
	&"InspectorCard",
	&"CitizenCard",
	&"OverlayPicker",
	&"ScenarioHud",
	&"MonthlyReportCard",
	&"RoadPlanHud",
	&"RoadLaneOverlay",
	&"JunctionOverlay",
]
const MODAL_SHEET_NAMES: Array[StringName] = [&"ModalHost"]
const TOAST_NAME := &"ToastStack"

## CR-037: the citizen surface ships as `ui/CitizenCard.tscn` (lane S3) but this root
## only ever built the generic InspectorCard, so nothing showed it. The scene mounts
## on the first `citizen` selection and is cached; every other kind keeps the generic
## card, and a missing scene falls back to it.
const CITIZEN_CARD_SCENE := "res://ui/CitizenCard.tscn"
const CITIZEN_KIND := &"citizen"

## CR-042: the economy lane's report card. It opens itself on
## `EventBus.action_requested(&"economy_report")` and on its own insolvency alert, so
## the HUD only mounts it and keeps it centred wherever it appears.
const ECONOMY_CARD_SCENE := "res://ui/economy/MonthlyReportCard.tscn"
## CR-044: the scenario lane's panel, its picker and its completion modal. The scene
## is full rect with `mouse_filter = IGNORE`, so it never takes a click from the world.
const SCENARIO_HUD_SCENE := "res://ui/scenario/ScenarioHud.tscn"
## RB2.5: the road plan panel and its dirty exit prompt. It hides itself outside a
## road plan, so mounting it costs nothing in other modes.
const ROAD_PLAN_HUD_SCENE := "res://ui/road_building/road_plan_hud.tscn"

@onready var _view_panel: ViewPanel = %ViewPanel
@onready var _tool_strip: ToolStrip = %ToolStrip
@onready var _money_panel: MoneyPanel = %MoneyPanel
@onready var _status_panel: StatusPanel = %StatusPanel
@onready var _toast_stack: ToastStack = %ToastStack
@onready var _flyout: FlyoutDrawer = %FlyoutDrawer
@onready var _increment_popover: GridIncrementPopover = %GridIncrementPopover
@onready var _bottom_bar: BottomBar = %BottomBar
@onready var _modal: ModalHost = %ModalHost
@onready var _start_checklist: StartChecklist = %StartChecklist

var _popover_blocker: Control = null
var _overlay_relayout_running := false
var _inspector: InspectorCard = null
var _shift_held := false
var _card_anchor := Vector2.INF
## The mounted citizen card, kept as a plain Control: the scene's script lives in
## systems/ and ui/ may not import a systems script, so it is driven through the
## duck-typed surface CR-037 names (show_target / hide_card / layout_near).
var _citizen_card: Control = null
## Path to that scene. Overridable so a test (or a trimmed build) can prove the
## missing-scene fallback without touching the shipped file.
var citizen_card_path := CITIZEN_CARD_SCENE
## Paths to the two Wave-5 surfaces. Overridable so a test (or a trimmed build) can
## prove the missing-scene fallback without touching the shipped file.
var economy_card_path := ECONOMY_CARD_SCENE
var scenario_hud_path := SCENARIO_HUD_SCENE
var road_plan_hud_path := ROAD_PLAN_HUD_SCENE
var _economy_card: Control = null
var _scenario_hud: Control = null
var _road_plan_hud: Control = null
## Wave 5 RB4.5/RB5.1: the live 3D lane edit overlay, below the modal shade.
var _road_lane_overlay: RoadLaneOverlay = null
var _junction_overlay: JunctionOverlay = null
var _traffic_trial_overlay: TrafficTrialOverlay = null
var _overlay_picker: OverlayPicker = null
var _music: MusicPlayer = null
## Display + audio preferences (P5.3); applies on load and owns [display]/[audio]
## of user://settings.cfg. MusicPlayer owns [music] of the same file.
var _settings: GameSettings = null
var _audio: AudioHooks = null
## Test seam: an object with the SaveService slot surface (is_dirty, list_slots,
## get_current_slot, next_free_slot, save_slot, load_slot, delete_slot).
var save_service_override: Object = null
## Game menu clock pause (UX1.1): remember the speed from before the menu opened.
var _menu_clock_paused := false
var _menu_previous_speed := 1
## The action to run when the unsaved-changes prompt resolves (UX1.1).
var _confirm_then: Callable = Callable()
## The Load… list currently mounted in ModalHost, or null.
var _save_list_panel: SaveListPanel = null
## The Building Creator's own CanvasLayer (BC1.4). It must live outside this HUD's
## CanvasLayer: the Studio hides the district HUD, and the creator must stay usable.
var _building_creator_host: BuildingCreatorHudHost = null
var _owns_building_creator_host := false
## The Block Builder's toolbar, mounted outside this CanvasLayer for the same reason.
var _block_builder_hud: BlockBuilderHud = null
var _owns_block_builder_hud := false
## BC6.3 fix (F2): the Allowed Pool host is mounted once here, so the Community >
## District row and the approved `building_pool` action work in a new district
## before the Studio has ever opened. It is inert while closed.
var _building_pool_host: BuildingPoolHost = null
var _owns_building_pool_host := false
## The Community Planner's own CanvasLayer (CP2.1 follow-up). Mounted once, outside
## this CanvasLayer like the creator host, and fed by the planner session through
## `CommunityPlannerHudHost.bind_session()`. The planner itself is reached only via
## ServiceLocator; this root never imports `systems/`.
var _community_planner_host: CommunityPlannerHudHost = null
var _owns_community_planner_host := false
## The drawer state to restore when the planner closes (CP1.5: it ghosts through
## the pearl glass while the planner is open).
var _planner_drawer_was_open := false
## CP3.5 follow-up: lane I's tool options bar duplicates the planner's own step
## controls and ghosts through the pearl glass, so it is hidden while a planner
## session is bound and restored to the visibility it had before.
var _tool_bar_was_visible := false
var _tool_bar_suppressed := false
var _tool_bar_visibility_hook: Control = null
## The tool strip hides while the planner is bound (the planner has its own history
## buttons until HUD v2 Wave 3); this is the visibility to restore.
var _tool_strip_was_visible := true
## The last laid-out catalog area (between the two bottom blocks).
var _catalog_rect := Rect2()
## The viewport of the last layout, so a toast push between layouts docks the same way.
var _last_viewport := Vector2.ZERO


func _enter_tree() -> void:
	# Set before any child enters the tree, so every inherited style resolves.
	theme = ThemeBuilder.build()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# UX1.1: the district HUD takes over the window close request while it is live.
	var tree := get_tree()
	if tree != null:
		tree.auto_accept_quit = false
	# CR-078: this HUD answers the player save, load and quit ids on the bus while it
	# is live; SaveService keeps its own listener and stands down until we leave.
	SaveService.player_actions_owned_by_hud = true


func _ready() -> void:
	resized.connect(_relayout)
	# A lane mounts its surface into this Control after _ready (lane I's two bars),
	# so the band is applied on entry, never only once at build time.
	child_entered_tree.connect(_on_child_entered_tree)
	_view_panel.overview_requested.connect(_on_overview_requested)
	_view_panel.overlay_menu_toggled.connect(_on_overlay_menu_toggled)
	_view_panel.bind_map(get_mini_map())
	_add_view_opener()
	_toast_stack.resized.connect(_place_toasts)
	_tool_strip.increment_requested.connect(_on_increment_requested)
	_money_panel.action_requested.connect(_on_money_action)
	_money_panel.config_requested.connect(_on_config_requested)
	get_mode_switcher().mode_requested.connect(_on_mode_requested)
	_flyout.config_requested.connect(_on_config_requested)
	_flyout.action_requested.connect(_on_flyout_action)
	# The drawer builds its tiles from data; path tiles get their surface picture here.
	get_tree().node_added.connect(_on_catalog_node_added)
	_flyout.setting_changed.connect(_on_flyout_setting)
	_start_checklist.show_me_requested.connect(_on_checklist_show_me)
	_start_checklist.visibility_changed.connect(_sync_scenario_guide)
	# A step that loses a line leaves the panel taller than its rows.
	_start_checklist.minimum_size_changed.connect(_start_checklist.reset_size, CONNECT_DEFERRED)
	# The panel is docked right, so a longer figure has to push its left edge, not its right.
	_money_panel.minimum_size_changed.connect(_dock_money_panel, CONNECT_DEFERRED)
	_increment_popover.increment_selected.connect(_on_increment_selected)
	_modal.action_selected.connect(_on_modal_action)
	_modal.config_applied.connect(_on_config_applied)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	EventBus.tool_activated.connect(_sync_tool_category, CONNECT_DEFERRED)
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.road_network_changed.connect(_on_world_changed)
	EventBus.road_network_changed.connect(_on_roads_changed_selection)
	EventBus.parcel_changed.connect(_on_world_changed_id)
	EventBus.parcel_removed.connect(_on_world_changed_id)
	EventBus.building_placed.connect(_on_world_changed_id)
	EventBus.building_removed.connect(_on_world_changed_id)
	EventBus.building_removed.connect(_on_building_removed_selection)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	if not _modal.closed.is_connected(_on_modal_closed):
		_modal.closed.connect(_on_modal_closed)
	_watch_communities()
	_build_popover_blocker()
	_build_inspector()
	_build_overlay_picker()
	_build_music()
	_build_settings()
	_build_audio()
	_build_scenario_hud()
	_sync_scenario_guide()
	_build_economy_card()
	_build_road_plan_hud()
	_build_building_creator_host()
	_build_block_builder_hud()
	_build_building_pool_host()
	_build_community_planner_host()
	apply_layer_order()
	# The camera hears the pivot preferences once everything is in the tree.
	Pivots.publish.call_deferred()
	get_mode_switcher().set_active(GameState.mode)
	_flyout.open_with(GameState.get_mode_name())
	_sync_overlay_picker()
	if _start_checklist != null:
		_start_checklist.refresh()
	_relayout.call_deferred()


## UX1.1: route the window close button through the unsaved-changes prompt while
## the district HUD is on screen. A hidden HUD (the Studio-only builder) closes
## normally, and the headless guard keeps the test runner alive.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_on_window_close_requested()


## Esc order (build mode): held gesture, then tool, then popover, then mode. The
## world controller takes the first two in _unhandled_input; with neither, the
## popover has to be claimed here, before the controller spends the key on the
## selection or the game menu.
func _input(event: InputEvent) -> void:
	_track_shift(event)
	if not event.is_action_pressed("ui_cancel") or not is_visible_in_tree() \
			or not _increment_popover.is_open() or ToolService.get_active_tool() != null \
			or _has_held_gesture():
		return
	_close_popover()
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()


## Every key and mouse event carries the modifier, so a release that happened
## while the window was away is noticed at the next motion.
func _track_shift(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.keycode == KEY_SHIFT:
		_shift_held = key.pressed
	elif event is InputEventWithModifiers:
		_shift_held = (event as InputEventWithModifiers).shift_pressed
	else:
		return
	sync_card_room()


## The info card gives way while Shift is held or several things are selected: it
## sits right of and below the last pick, where the next one usually is.
func sync_card_room() -> void:
	if _inspector == null:
		return
	var crowded := _shift_held or _group_size() > 1
	if crowded == _inspector.is_suppressed():
		return
	_inspector.set_suppressed(crowded)
	if _inspector.visible:
		_inspector.layout_near(size, _card_anchor)


func _group_size() -> int:
	var interaction: Object = ServiceLocator.get_service(&"interaction")
	if interaction == null or not interaction.has_method("get_group"):
		return 0
	return (interaction.call("get_group") as Array).size()


func _process(_delta: float) -> void:
	# A group also forms and empties without a key or pointer event (undo, delete).
	if _inspector != null and _inspector.get_target() != null:
		sync_card_room()


func _unhandled_input(event: InputEvent) -> void:
	# Ctrl+Z / Ctrl+Shift+Z. The buttons share this path; a focused text field
	# keeps the events for its own undo so typing never rewinds the district.
	if _modal != null and _modal.is_open():
		return
	# The creator owns the district history while a session is bound: its undo is
	# local to the draft, and the district must not unwind behind an open Studio.
	# This guard sits after the modal check so an open district sheet still closes.
	if owns_history_shortcuts():
		# The planner is the local history owner while it is open: Ctrl+Z/Ctrl+Shift+Z
		# must reach its session, never the district stack behind it.
		if _planner_bound():
			var planner := _active_community_planner_host().get_session()
			if planner != null and planner.has_method(&"request_planner_action"):
				if event.is_action_pressed(&"undo", true, true):
					planner.call(&"request_planner_action", &"undo", {})
					get_viewport().set_input_as_handled()
				elif event.is_action_pressed(&"redo", true, true):
					planner.call(&"request_planner_action", &"redo", {})
					get_viewport().set_input_as_handled()
		return
	# exact_match=true: Godot's loose action match lets Ctrl+Shift+Z satisfy "undo"
	# as well, which would make redo undo instead. The stroke guard is skill 11 §8:
	# undoing mid-stroke corrupts the command's before/after snapshot.
	if event.is_action_pressed(&"undo", true, true):
		if not _text_field_has_focus() and not is_stroke_armed() and CommandStack.can_undo():
			CommandStack.undo()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"redo", true, true):
		if not _text_field_has_focus() and not is_stroke_armed() and CommandStack.can_redo():
			CommandStack.redo()
			get_viewport().set_input_as_handled()


## The district's way into the View panel, beside the other camera buttons.
func _add_view_opener() -> void:
	Photo.ensure(get_tree())
	var buttons := _view_panel.get_view_buttons()
	if buttons.is_empty():
		return
	var button := IconButton.new()
	button.name = "ViewOpener"
	var row := buttons[0].get_parent()
	row.add_child(button)
	button.custom_minimum_size = Vector2(Tokens.TOP_BUTTON, Tokens.TOP_BUTTON)
	button.setup(&"ti-window", "View: light, camera and pictures (F9)", 14.0)
	button.pressed.connect(func() -> void:
		var view := Photo.ensure(get_tree())
		if view != null:
			view.open())
	row.move_child(button, buttons[-1].get_index() + 1)


## With the View opener in it the camera row is a little wider: where it would run
## under the money panel, its buttons move closer together.
func _fit_view_row(width: float) -> void:
	var buttons := _view_panel.get_view_buttons()
	if buttons.is_empty():
		return
	var row := buttons[0].get_parent() as Control
	row.add_theme_constant_override("separation", Tokens.TOP_GAP)
	if _view_panel.get_combined_minimum_size().x > width - _money_panel.get_combined_minimum_size().x:
		row.add_theme_constant_override("separation", ceili(Tokens.TOP_GAP / 2.0))


# --- accessors --------------------------------------------------------------

## Top-left: breadcrumb, overlay dropdown, legend and the view buttons (§8.2).
func get_view_panel() -> ViewPanel:
	return _view_panel


## Top-centre: Select, Sample, Bulldoze, undo/redo and the grid (§8.2).
func get_tool_strip() -> ToolStrip:
	return _tool_strip


## Top-right: treasury, net, pending, date, time and speed (§8.2).
func get_money_panel() -> MoneyPanel:
	return _money_panel


## Bottom-right: the five vital meters.
func get_status_panel() -> StatusPanel:
	return _status_panel


## Where the catalog area sits: between the bottom panel's two blocks, one panel
## height tall. The drawer fills it while open.
func get_catalog_rect() -> Rect2:
	return _catalog_rect


## The rect lane I's tool options bar docks above: the catalog area while the drawer
## is open, else the bottom panel's top edge across the catalog span (zero height).
func get_tool_bar_anchor() -> Rect2:
	if _flyout != null and _flyout.is_open():
		return _catalog_rect
	return Rect2(_catalog_rect.position, Vector2(_catalog_rect.size.x, 0.0))


func get_toast_stack() -> ToastStack:
	return _toast_stack


func get_flyout() -> FlyoutDrawer:
	return _flyout


## The getting-started checklist (UX3.1), docked top-left under the view panel.
func get_start_checklist() -> StartChecklist:
	return _start_checklist


func get_increment_popover() -> GridIncrementPopover:
	return _increment_popover


func get_bottom_bar() -> BottomBar:
	return _bottom_bar


func get_modal_host() -> ModalHost:
	return _modal


func get_inspector() -> InspectorCard:
	return _inspector


## The dedicated citizen card (CR-037); null until the first citizen selection.
func get_citizen_card() -> Control:
	return _citizen_card


## The overlay picker (P2.3), opened from the view panel's dropdown and docked under
## it. Hidden while the dropdown is closed, so it never covers the world.
func get_overlay_picker() -> OverlayPicker:
	return _overlay_picker


## The map legend sits in the view panel beside the overlay dropdown.
func get_overlay_legend() -> OverlayLegendChip:
	return _view_panel.get_legend_chip()


func get_music_player() -> MusicPlayer:
	return _music


## Display/audio preferences, or null before _ready finishes.
func get_settings() -> GameSettings:
	return _settings


## The cue + ambience wiring, or null before _ready finishes.
func get_audio_hooks() -> AudioHooks:
	return _audio


## The mounted economy report card (CR-042), or null when the scene is absent.
func get_economy_card() -> Control:
	return _economy_card


## The mounted scenario panel (CR-044), or null when the scene is absent.
func get_scenario_hud() -> Control:
	return _scenario_hud


## RB2.5: the road plan panel (hidden while no road plan is active).
func get_road_plan_hud() -> Control:
	return _road_plan_hud


func get_road_lane_overlay() -> RoadLaneOverlay:
	return _road_lane_overlay


func get_junction_overlay() -> JunctionOverlay:
	return _junction_overlay


func get_traffic_trial_overlay() -> TrafficTrialOverlay:
	return _traffic_trial_overlay


## The Building Creator host (BC1.4), or null when it could not mount.
func get_building_creator_host() -> BuildingCreatorHudHost:
	return _building_creator_host


## The mounted Community Planner host, or null when it could not mount.
func get_community_planner_host() -> CommunityPlannerHudHost:
	return _active_community_planner_host()


## Open the planner for a session. False when the host is missing or the session
## does not expose the snapshot/intent surface; the host then stays inert.
## CP2.1's CommunityRoot binds through the service key itself; this entry point
## exists for the HUD lane, tests and future district cards.
func open_community_planner(session: Object) -> bool:
	var host := _active_community_planner_host()
	if host == null:
		return false
	if not host.bind_session(session):
		return false
	_apply_planner_inset(host)
	return true


## Open the creator for a session. False when the host is missing or the session
## does not expose the snapshot/intent surface (DESIGN.md "Studio input and HUD").
func open_building_creator(session: Object) -> bool:
	var host := _active_creator_host()
	if host == null:
		return false
	return host.bind_session(session)


## True while a creator session is bound, i.e. while the creator owns the undo and
## cancel shortcuts. The district's own history waits until the session closes.
func owns_history_shortcuts() -> bool:
	if _planner_bound():
		return true
	var host := _active_creator_host()
	return host != null and host.is_bound()


func _active_community_planner_host() -> CommunityPlannerHudHost:
	if _community_planner_host != null and is_instance_valid(_community_planner_host):
		return _community_planner_host
	return CommunityPlannerHudHost.find_registered()


func _planner_bound() -> bool:
	var host := _active_community_planner_host()
	return host != null and host.is_bound()


## Mount the planner host once, beside the creator host and outside this
## CanvasLayer, so the planner draws over the district chrome and survives a HUD
## rebuild. Reuses a host another lane mounted first.
func _build_community_planner_host() -> void:
	var existing := CommunityPlannerHudHost.find_registered()
	if existing != null:
		_community_planner_host = existing
	else:
		_community_planner_host = CommunityPlannerHudHost.ensure(_building_creator_anchor())
		_owns_community_planner_host = _community_planner_host != null
	if _community_planner_host == null:
		return
	if not _community_planner_host.session_bound.is_connected(_on_planner_bound):
		_community_planner_host.session_bound.connect(_on_planner_bound)
	if not _community_planner_host.session_unbound.is_connected(_on_planner_unbound):
		_community_planner_host.session_unbound.connect(_on_planner_unbound)


## Dock the planner above the district bar. CP2.1 also sets this on bind; doing it
## here keeps the inset correct when the drawer/chrome layout changes under it.
func _apply_planner_inset(host: CommunityPlannerHudHost) -> void:
	if host == null:
		return
	var hud := host.get_hud()
	if hud != null:
		hud.set_bottom_inset(BAR_HEIGHT)
		var viewport := _last_viewport if _last_viewport.x > 0.0 and _last_viewport.y > 0.0 else size
		hud.set_top_inset(_planner_top_inset(viewport))


## The planner owns the screen while it is open: hide the district drawer so it
## cannot ghost through the glass (CP1.5), and remember whether to restore it.
## HV3.1 (PROPOSAL §3): the planner lives in the catalog while it is bound. The drawer
## shows only the planner's columns (`set_override`), the quote is the Money panel's
## Pending line, and closing the planner gives the catalog back to the current mode.
## UX3.1 gate fix: the planner tips (and rail) also clear the scenario HUD's
## top-left panel (the sandbox guide or the goals card), so no two panels overlap.
## Clamp to the planner's own RAIL_TOP so `get_top_inset()` and this value agree;
## otherwise a smaller top inset would be re-applied forever.
func _planner_top_inset(viewport: Vector2) -> float:
	return maxf(CommunityPlannerHud.RAIL_TOP, maxf(_top_strip_bottom(), _scenario_top_left_bottom(viewport) + EDGE))


func _on_planner_bound(_session: Object) -> void:
	_planner_drawer_was_open = _flyout.is_open()
	_suppress_tool_options_bar()
	_tool_strip_was_visible = _tool_strip.visible
	_tool_strip.visible = false
	_apply_planner_inset(_active_community_planner_host())
	_mount_planner_catalog()
	var planner := _planner_hud()
	if planner != null:
		_hook_planner_tips_layout(planner)
	_on_scenario_overlay_changed()


func _on_planner_unbound() -> void:
	if _planner_bound():
		return
	_unmount_planner_catalog()
	if is_inside_tree():
		if _planner_drawer_was_open:
			_flyout.open_with(GameState.get_mode_name())
		else:
			_flyout.close()
	_planner_drawer_was_open = false
	_restore_tool_options_bar()
	_tool_strip.visible = _tool_strip_was_visible
	_on_scenario_overlay_changed()


func _planner_hud() -> CommunityPlannerHud:
	var host := _active_community_planner_host()
	return host.get_hud() if host != null else null


func _mount_planner_catalog() -> void:
	var hud := _planner_hud()
	if hud == null:
		return
	if not _flyout.is_open():
		_flyout.open_with(GameState.get_mode_name())
	_flyout.set_override(hud.get_catalog_content())
	hud.set_catalog_mounted(true, _catalog_rect)
	if not hud.quote_changed.is_connected(_on_planner_quote):
		hud.quote_changed.connect(_on_planner_quote)
	_on_planner_quote(hud.get_quote_total_cents())


func _unmount_planner_catalog() -> void:
	var hud := _planner_hud()
	if hud != null:
		if hud.quote_changed.is_connected(_on_planner_quote):
			hud.quote_changed.disconnect(_on_planner_quote)
		hud.set_catalog_mounted(false)
	_flyout.clear_override()
	_money_panel.clear_pending()


func _on_planner_quote(total_cents: int) -> void:
	if not _planner_bound():
		return
	# An empty plan costs nothing yet: no "Pending § 0" line.
	if total_cents > 0:
		_money_panel.set_pending(total_cents, "Plan")
	else:
		_money_panel.clear_pending()


## Lane I mounts its bar into this Control; the planner's own panels already carry
## the same options (Access modes, gap kind, brush width), so the bar is hidden while
## a session is bound instead of ghosting through the glass.
func _tool_options_bar() -> Control:
	return get_node_or_null("ToolOptionsBar") as Control


func _suppress_tool_options_bar() -> void:
	var bar := _tool_options_bar()
	if bar == null:
		return
	if not _tool_bar_suppressed:
		_tool_bar_was_visible = bar.visible
		_tool_bar_suppressed = true
	bar.visible = false
	# Lane I shows the bar when its tool activates, which can land after the bind.
	# Re-hide it on every visibility change until the planner closes.
	if _tool_bar_visibility_hook != bar:
		_disconnect_tool_bar_hook()
		_tool_bar_visibility_hook = bar
		bar.visibility_changed.connect(_on_tool_bar_visibility_changed)


func _on_tool_bar_visibility_changed() -> void:
	if not _tool_bar_suppressed or not _planner_bound():
		return
	var bar := _tool_options_bar()
	if bar != null and bar.visible:
		bar.visible = false


func _disconnect_tool_bar_hook() -> void:
	if _tool_bar_visibility_hook == null or not is_instance_valid(_tool_bar_visibility_hook):
		_tool_bar_visibility_hook = null
		return
	if _tool_bar_visibility_hook.visibility_changed.is_connected(_on_tool_bar_visibility_changed):
		_tool_bar_visibility_hook.visibility_changed.disconnect(_on_tool_bar_visibility_changed)
	_tool_bar_visibility_hook = null


func _restore_tool_options_bar() -> void:
	if not _tool_bar_suppressed:
		return
	_disconnect_tool_bar_hook()
	var bar := _tool_options_bar()
	if bar != null:
		# Only bring it back if it was showing and a tool is still active; closing the
		# planner deactivates its tool, and an empty options bar is worse than none.
		bar.visible = _tool_bar_was_visible and ToolService.get_active_tool() != null
	_tool_bar_suppressed = false
	_tool_bar_was_visible = false


func _active_creator_host() -> BuildingCreatorHudHost:
	if _building_creator_host != null and is_instance_valid(_building_creator_host):
		return _building_creator_host
	return BuildingCreatorHudHost.find_registered()


func _build_block_builder_hud() -> void:
	_block_builder_hud = BlockBuilderHud.find_registered()
	if _block_builder_hud == null:
		_block_builder_hud = BlockBuilderHud.ensure(_building_creator_anchor())
		_owns_block_builder_hud = _block_builder_hud != null


## Mount the host once, outside this HUD's CanvasLayer. The district HUD can be
## hidden and the creator layer is still on screen.
func _build_building_creator_host() -> void:
	var existing := BuildingCreatorHudHost.find_registered()
	if existing != null:
		_building_creator_host = existing
		return
	_building_creator_host = BuildingCreatorHudHost.ensure(_building_creator_anchor())
	_owns_building_creator_host = _building_creator_host != null


## One mount (BC6.3 fix, F2): the approved action and the district row must have a
## listener from startup. Reuses a host another lane mounted first.
func _build_building_pool_host() -> void:
	var existing := BuildingPoolHost.find_registered()
	if existing != null:
		_building_pool_host = existing
		return
	_building_pool_host = BuildingPoolHost.ensure(_building_creator_anchor())
	_owns_building_pool_host = _building_pool_host != null


## Prefer the scene root (Main) and never this Control's own CanvasLayer.
func _building_creator_anchor() -> Node:
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		return tree.current_scene
	var parent := get_parent()
	if parent is CanvasLayer:
		var outer := parent.get_parent()
		if outer != null:
			return outer
	if parent != null:
		return parent
	return self


func _on_catalog_node_added(node: Node) -> void:
	var tile := node as ToolTile
	if tile != null and _flyout != null and _flyout.is_ancestor_of(tile) \
			and String(tile.id).begins_with("path:"):
		_dress_path_tile.call_deferred(tile)


func _dress_path_tile(tile: ToolTile) -> void:
	if not is_instance_valid(tile):
		return
	var blocked: bool = BuilderPathChoices.surface_of(tile.id) == &"" \
		and BuilderPathChoices.path_count() == 0
	BuilderPathChoices.dress(tile, blocked)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_catalog_node_added):
		get_tree().node_added.disconnect(_on_catalog_node_added)
	if _menu_clock_paused:
		GameClock.set_speed(_menu_previous_speed)
		_menu_clock_paused = false
	var tree := get_tree()
	if tree != null:
		tree.auto_accept_quit = true
	# CR-078: hand the player save, load and quit ids back to SaveService.
	SaveService.player_actions_owned_by_hud = false
	if _community_planner_host != null and is_instance_valid(_community_planner_host):
		if _community_planner_host.session_bound.is_connected(_on_planner_bound):
			_community_planner_host.session_bound.disconnect(_on_planner_bound)
		if _community_planner_host.session_unbound.is_connected(_on_planner_unbound):
			_community_planner_host.session_unbound.disconnect(_on_planner_unbound)
		if _owns_community_planner_host:
			# This callback can run while a shared parent is busy removing children, where
			# remove_child()/free() is refused. Detach the host's live listeners and service
			# now, then let the tree free it at idle.
			for node in _community_planner_host.find_children("*", "PlannerTips", true, false):
				(node as PlannerTips).shutdown()
			ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, _community_planner_host)
			_community_planner_host.queue_free()
	_community_planner_host = null
	if _owns_block_builder_hud and _block_builder_hud != null and is_instance_valid(_block_builder_hud):
		_block_builder_hud.unbind_session()
		ServiceLocator.unregister(BlockBuilderHud.SERVICE_KEY, _block_builder_hud)
		_block_builder_hud.queue_free()
	_block_builder_hud = null
	# The pool host listens to the creator host's `session_unbound`, so it goes first.
	if _owns_building_pool_host and _building_pool_host != null and is_instance_valid(_building_pool_host):
		_building_pool_host.queue_free()
	_building_pool_host = null
	if not _owns_building_creator_host:
		return
	if _building_creator_host != null and is_instance_valid(_building_creator_host):
		# The host is outside this Control's CanvasLayer, so it does not go away
		# with this node. Defer: this callback can run inside a parent that is busy
		# removing children, where remove_child() is not allowed.
		_building_creator_host.queue_free()
	_building_creator_host = null


func get_mode_switcher() -> ModeSwitcherModule:
	return _bottom_bar.get_mode_switcher()


func get_mini_map() -> MiniMapModule:
	return _bottom_bar.get_mini_map()


func get_vitals() -> VitalsModule:
	return _status_panel.get_vitals()


func get_popover_blocker() -> Control:
	return _popover_blocker


## True while the active tool holds a live drag stroke (skills/11 §8).
func is_stroke_armed() -> bool:
	var tool := ToolService.get_active_tool()
	return (tool != null and tool.is_armed()) or _has_held_gesture()


## A pointer button held on the map (BM1.3 §1). False with no controller.
func _has_held_gesture() -> bool:
	var controller: Object = ServiceLocator.get_service(&"interaction")
	return controller != null and controller.has_method("has_held_gesture") \
		and bool(controller.call("has_held_gesture"))


# --- layout -----------------------------------------------------------------

## The whole HUD layout for a viewport size. Public and explicit so the two
## acceptance sizes are testable without resizing a window.
var _money_dock_x := 0.0


func _dock_money_panel() -> void:
	if _money_dock_x <= 0.0:
		return
	_money_panel.size = _money_panel.get_combined_minimum_size()
	_money_panel.position = Vector2(_money_dock_x - _money_panel.size.x, 0.0)


func layout_for_size(viewport: Vector2) -> void:
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return

	# Docked chrome: flush with the screen edges, corners square against an edge and
	# rounded only where the panel faces the world (skills/07).
	var bottom_y := viewport.y - BAR_HEIGHT
	_bottom_bar.fit_to_width(viewport.x)
	var left_width := _bottom_bar.get_combined_minimum_size().x
	_bottom_bar.size = Vector2(left_width, BAR_HEIGHT)
	_bottom_bar.position = Vector2(0.0, bottom_y)

	var status_width := _status_panel.get_combined_minimum_size().x
	_status_panel.size = Vector2(status_width, BAR_HEIGHT)
	_status_panel.position = Vector2(viewport.x - status_width, bottom_y)

	_catalog_rect = Rect2(
		Vector2(left_width, bottom_y),
		Vector2(maxf(viewport.x - left_width - status_width, 0.0), BAR_HEIGHT)
	)
	_flyout.set_panel_rect(_catalog_rect)
	if _planner_bound() and _planner_hud() != null:
		_planner_hud().set_catalog_rect(_catalog_rect)

	_fit_view_row(viewport.x)
	_view_panel.size = _view_panel.get_combined_minimum_size()
	_view_panel.position = Vector2.ZERO

	# UX3.1 gate fix: keep the bound planner's tips and rail below the scenario HUD's
	# top-left panel when that panel grows, shrinks or hides (for example the goals card
	# after Start). Only push when the inset really moves, so a tip resize never loops.
	# This runs before the checklist dock so the checklist sees the moved tips card.
	if _planner_bound():
		var planner := _planner_hud()
		if planner != null and is_instance_valid(planner):
			var planner_top := _planner_top_inset(viewport)
			if absf(planner.get_top_inset() - planner_top) > 0.5:
				planner.set_top_inset(planner_top)

	# UX3.1: the start checklist docks flush left, under the view panel and under
	# any panel the scenario HUD draws in the same top-left corner (the sandbox
	# guide or the goals card), so no panel ever covers its rows.
	if _start_checklist != null:
		var dock_y := _view_panel.position.y + _view_panel.size.y
		dock_y = maxf(dock_y, _top_left_overlay_bottom(viewport))
		_start_checklist.size = _start_checklist.get_combined_minimum_size()
		_start_checklist.position = Vector2(0.0, dock_y + EDGE)

	_money_dock_x = viewport.x
	_dock_money_panel()
	var money_size := _money_panel.size

	# UX2.1: the three tool buttons show their text label when the row has room
	# (1920 px and up) and stay icons with tooltips on narrow screens.
	_tool_strip.fit_to_width(viewport.x)
	# Centred, but never under its neighbours: when the top row has no room the
	# strip drops under the row, still centred.
	var strip_size := _tool_strip.get_combined_minimum_size()
	_tool_strip.size = strip_size
	var strip_x := roundf((viewport.x - strip_size.x) * 0.5)
	var lo := _view_panel.size.x + EDGE
	var hi := _money_panel.position.x - EDGE - strip_size.x
	var strip_y := 0.0
	if lo > hi:
		strip_y = maxf(_view_panel.size.y, money_size.y) + EDGE
		# Beside the scenario card, which would hide Select and Bulldoze.
		var card := _scenario_hud.get_node_or_null(^"ScenarioPanel") as Control if _scenario_hud != null else null
		if card != null and card.is_visible_in_tree():
			strip_x = clampf(maxf(strip_x, card.position.x + card.size.x + EDGE), 0.0, maxf(viewport.x - strip_size.x, 0.0))
	else:
		strip_x = clampf(strip_x, lo, hi)
	_tool_strip.position = Vector2(strip_x, strip_y)

	var popover_size := _increment_popover.get_combined_minimum_size()
	_increment_popover.size = popover_size
	_increment_popover.position = Vector2(
		clampf(
			_tool_strip.position.x + strip_size.x - popover_size.x,
			0.0,
			maxf(viewport.x - popover_size.x, 0.0)
		),
		_tool_strip.position.y + strip_size.y + POPOVER_GAP
	)

	_last_viewport = viewport
	if _road_plan_hud != null and is_instance_valid(_road_plan_hud) and _road_plan_hud.has_method(&"dock"):
		_road_plan_hud.call(&"dock", viewport, BAR_HEIGHT)
	_place_toasts()

	if _overlay_picker != null:
		# Docked under the view panel, flush with the left edge.
		var picker_size := _overlay_picker.get_combined_minimum_size()
		_overlay_picker.size = picker_size
		_overlay_picker.position = Vector2(0.0, _view_panel.size.y)

	_modal.size = viewport
	if _popover_blocker != null:
		_popover_blocker.position = Vector2.ZERO
		_popover_blocker.size = viewport
	if _inspector != null and _inspector.visible:
		_inspector.layout_near(viewport, _card_anchor)
	if _citizen_card != null and is_instance_valid(_citizen_card) and _citizen_card.visible:
		_citizen_card.call("layout_near", viewport, _card_anchor)


func _relayout() -> void:
	layout_for_size(size)


## UX3.1: watch the scenario HUD's panels (the sandbox guide or the goals card)
## for size and visibility changes so the checklist below them moves with them.
func _hook_scenario_overlay_layout(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	for child in node.get_children():
		var control := child as Control
		if control != null and not control.has_meta(&"ux31_overlay_hook"):
			control.set_meta(&"ux31_overlay_hook", true)
			if not control.resized.is_connected(_on_scenario_overlay_changed):
				control.resized.connect(_on_scenario_overlay_changed)
			if not control.visibility_changed.is_connected(_on_scenario_overlay_changed):
				control.visibility_changed.connect(_on_scenario_overlay_changed)
		_hook_scenario_overlay_layout(child)


## Relayout on a panel resize or visibility change, guarded so a resize signal
## raised inside layout cannot call back into layout. The planner inset is moved
## before the checklist dock, so one pass sees the final tips-card bounds.
func _on_scenario_overlay_changed() -> void:
	if _overlay_relayout_running or not is_inside_tree():
		return
	if _last_viewport.x <= 0.0 or _last_viewport.y <= 0.0:
		return
	_overlay_relayout_running = true
	layout_for_size(_last_viewport)
	_overlay_relayout_running = false


## Only the planner's tips card can change the top-left stack; its other panels
## resize inside layout, so hooking them would feed layout back into itself.
func _hook_planner_tips_layout(planner: CommunityPlannerHud) -> void:
	if planner == null or not is_instance_valid(planner):
		return
	var tips := planner.get_tips()
	if tips == null:
		return
	if not tips.resized.is_connected(_on_scenario_overlay_changed):
		tips.resized.connect(_on_scenario_overlay_changed)
	if not tips.visibility_changed.is_connected(_on_scenario_overlay_changed):
		tips.visibility_changed.connect(_on_scenario_overlay_changed)


## The bottom edge of the lowest visible panel drawn in the top-left corner by
## the scenario HUD (guide or goals) or by the bound planner HUD (its tips card),
## in HUD coordinates; zero when neither draws one.
func _top_left_overlay_bottom(viewport: Vector2) -> float:
	var inverse := get_global_transform().affine_inverse()
	var bottom := _scenario_top_left_bottom(viewport)
	if _planner_bound():
		var planner := _planner_hud()
		if planner != null and is_instance_valid(planner) and planner.is_visible_in_tree():
			_hook_planner_tips_layout(planner)
			bottom = _top_left_overlay_bottom_in(planner, inverse, viewport, bottom)
	return bottom


## The bottom edge of the lowest visible panel the scenario HUD draws in the top-left
## corner (the sandbox guide or the goals card), in HUD coordinates; zero when it draws
## none. The planner top inset uses this alone, never the planner's own panels, so the
## inset cannot chase its own tips.
func _scenario_top_left_bottom(viewport: Vector2) -> float:
	if _scenario_hud == null or not is_instance_valid(_scenario_hud) or not _scenario_hud.visible:
		return 0.0
	_hook_scenario_overlay_layout(_scenario_hud)
	var inverse := get_global_transform().affine_inverse()
	return _top_left_overlay_bottom_in(_scenario_hud, inverse, viewport, 0.0)


func _top_left_overlay_bottom_in(node: Node, inverse: Transform2D, viewport: Vector2, bottom: float) -> float:
	for child in node.get_children():
		var control := child as Control
		if control != null and not control.is_visible_in_tree():
			continue
		if control != null:
			var global_rect := control.get_global_rect()
			var corner := inverse * global_rect.position
			var far := inverse * global_rect.end
			var local := Rect2(corner, far - corner)
			# Only panels docked at the left edge, never a centred modal card.
			var at_left := local.position.x >= 0.0 and local.position.x <= 48.0
			var in_corner := at_left and local.position.y < viewport.y * 0.6
			var not_full := local.size.x < viewport.x * 0.8 and local.size.y < viewport.y * 0.8
			if in_corner and not_full and local.size.y > 1.0 and local.end.y > 0.0:
				bottom = maxf(bottom, local.end.y)
		bottom = _top_left_overlay_bottom_in(child, inverse, viewport, bottom)
	return bottom


## Toasts: right edge, newest at the bottom, rising from just above the bottom panel.
## A push resizes the stack between layouts, so the stack's own `resized` calls this.
func _place_toasts() -> void:
	var viewport := _last_viewport if _last_viewport.x > 0.0 else size
	if viewport.x <= 0.0 or viewport.y <= 0.0 or _toast_stack == null:
		return
	var width := minf(TOAST_WIDTH, maxf(viewport.x - EDGE * 2.0, 0.0))
	if absf(_toast_stack.size.x - width) > 0.5:
		_toast_stack.size = Vector2(width, _toast_stack.size.y)
		_toast_stack.fit()
	_toast_stack.position = Vector2(
		viewport.x - width - EDGE,
		viewport.y - BAR_HEIGHT - Tokens.TOAST_GAP - _toast_stack.size.y
	)


## The lowest edge of the top row, for the planner's top inset.
func _top_strip_bottom() -> float:
	var bottom := 0.0
	for panel: Control in [_view_panel, _tool_strip, _money_panel]:
		if panel != null and panel.visible:
			bottom = maxf(bottom, panel.position.y + panel.size.y)
	return bottom


# --- layers -----------------------------------------------------------------

## The z_index for a direct child of this Control, by the name it is mounted under.
## Public so a lane that mounts a surface can ask for its band instead of guessing a
## number (`InteractionRoot._instantiate_ui` does exactly that for the two tool bars).
func layer_for_child_name(node_name: StringName) -> int:
	if TOOL_BAR_NAMES.has(node_name):
		return Z_TOOL_BAR
	if MODAL_SHEET_NAMES.has(node_name):
		return Z_MODAL_SHEET
	if MODAL_SURFACE_NAMES.has(node_name):
		return Z_MODAL_SURFACE
	if node_name == TOAST_NAME:
		return Z_TOAST
	return Z_HUD_CHROME


## Re-apply the band table to every direct child, then re-sort them by band so draw
## order and input order agree. Idempotent, so it runs on `_ready`, after a lane
## mounts a surface, and it is safe to call again after a rebuild.
func apply_layer_order() -> void:
	for child in get_children():
		_apply_layer_to(child)
	_sort_children_by_band()


## A lane mounts its surface after `_ready` (lane I's two bars): take the band at
## once, and re-sort a frame later so a child is never moved inside its own
## `add_child()` call. `InteractionRoot` also calls `apply_layer_order()` itself, so
## the shipped order is already correct on the frame the bar appears.
func _on_child_entered_tree(node: Node) -> void:
	_apply_layer_to(node)
	_sort_children_by_band.call_deferred()
	# A bar mounted after the planner opened (lane I mounts a frame after _ready) is
	# hidden once its own _ready has run, so it never flashes through the glass.
	if node.name == &"ToolOptionsBar" and _planner_bound():
		_suppress_tool_options_bar.call_deferred()


## Controls only: MusicPlayer, GameSettings and AudioHooks are plain Nodes and have
## no z_index.
func _apply_layer_to(node: Node) -> void:
	var item := node as CanvasItem
	if item == null:
		return
	item.z_index = layer_for_child_name(node.name)


## Stable sort of the direct children by band: inside one band the mount order is
## kept, so two cards still stack the way they were created.
func _sort_children_by_band() -> void:
	var children := get_children()
	var order: Array[int] = []
	var bands: Array[int] = []
	for index in children.size():
		order.append(index)
		bands.append(_band_of(children[index]))
	for i in range(1, order.size()):
		var j := i
		while j > 0 and bands[order[j - 1]] > bands[order[j]]:
			var held := order[j]
			order[j] = order[j - 1]
			order[j - 1] = held
			j -= 1
	for position in order.size():
		var child := children[order[position]]
		if child.get_index() != position:
			move_child(child, position)


func _band_of(node: Node) -> int:
	var item := node as CanvasItem
	if item == null:
		return Z_HUD_CHROME
	return item.z_index


# --- inspector --------------------------------------------------------------

## The card is not in HUDRoot.tscn: it is created here so P0.4's scene shape and
## its unique-name panel list stay untouched.
func _build_inspector() -> void:
	_inspector = InspectorCard.new()
	_inspector.name = "InspectorCard"
	_inspector.visible = false
	add_child(_inspector)
	_inspector.config_requested.connect(_on_inspector_config_requested)
	# Below the modal shade so an open sheet always draws on top of the card.
	move_child(_inspector, _modal.get_index())


## Created here, not in HUDRoot.tscn: P0.4's scene shape and its unique-name panel
## list stay untouched, exactly as the inspector did in P1.5.
func _build_overlay_picker() -> void:
	_overlay_picker = OverlayPicker.new()
	_overlay_picker.name = "OverlayPicker"
	_overlay_picker.visible = false
	add_child(_overlay_picker)
	# Below the modal shade, above the flyout and the inspector.
	move_child(_overlay_picker, _modal.get_index())


## HUD v2: the view panel's overlay dropdown owns the picker in every mode.
func _sync_overlay_picker() -> void:
	if _overlay_picker == null:
		return
	var show := _view_panel != null and _view_panel.is_overlay_menu_open()
	_overlay_picker.visible = show
	if show:
		_overlay_picker.refresh()


func _on_selection_changed(target: Object) -> void:
	if _inspector == null:
		return
	if target == null or not is_instance_valid(target):
		_inspector.hide_card()
		_hide_citizen_card()
		_card_anchor = Vector2.INF
		return
	if _show_citizen_card(target):
		return
	_hide_citizen_card()
	if not _inspector.show_target(target):
		_card_anchor = Vector2.INF
		return
	_card_anchor = _screen_anchor_for(target)
	_inspector.layout_near(size, _card_anchor)


## CR-037. True when the citizen card took the selection: it mounts (once) for a
## target whose get_inspect_kind() is `citizen`, renders it and takes the anchor the
## generic card would have used. False for every other kind and for a citizen with no
## scene to mount, so the caller keeps the generic InspectorCard.
func _show_citizen_card(target: Object) -> bool:
	if not _is_citizen(target):
		return false
	var card := _citizen_card_or_null()
	if card == null:
		return false
	if not bool(card.call("show_target", target)):
		return false
	# Land the hide at once: the citizen card is already on screen, so a 120 ms
	# cross-fade would leave the old card's buttons clickable over the new one.
	_inspector.hide_card()
	_inspector.finish_fade()
	_card_anchor = _screen_anchor_for(target)
	card.call("layout_near", size, _card_anchor)
	return true


## The contract §7 kind check, done duck-typed: ui/ never imports the systems script
## that defines the real citizen.
static func _is_citizen(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if not target.has_method("get_inspect_kind"):
		return false
	return StringName(str(target.call("get_inspect_kind"))) == CITIZEN_KIND


## Build the scene once and keep it. A missing or broken scene is a normal state for
## a trimmed build: return null and let the generic card render the citizen.
func _citizen_card_or_null() -> Control:
	if _citizen_card != null and is_instance_valid(_citizen_card):
		return _citizen_card
	if not ResourceLoader.exists(citizen_card_path):
		return null
	var packed := load(citizen_card_path) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate()
	var card := node as Control
	if card == null or not card.has_method("show_target"):
		if node != null:
			node.free()
		return null
	_citizen_card = card
	_citizen_card.name = "CitizenCard"
	_citizen_card.visible = false
	add_child(_citizen_card)
	# Below the modal shade, in the same band as the inspector.
	if _modal != null:
		move_child(_citizen_card, _modal.get_index())
	return _citizen_card


func _hide_citizen_card() -> void:
	if _citizen_card == null or not is_instance_valid(_citizen_card):
		return
	if _citizen_card.has_method("hide_card"):
		_citizen_card.call("hide_card")


## Project an inspectable's optional world anchor into HUD space. The world lives in
## a SubViewport with its own resolution, so the camera point is rescaled to the
## root viewport before it is used as a 2D position.
func _screen_anchor_for(target: Object) -> Vector2:
	var world := InspectorCard.world_anchor_for(target)
	return Vector2.INF if world == Vector3.INF else _world_to_hud(world)


func _world_to_hud(world: Vector3) -> Vector2:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs) or refs.camera == null:
		return Vector2.INF
	var projected := refs.camera.unproject_position(world)
	if refs.world_viewport == null:
		return projected
	var world_size := Vector2(refs.world_viewport.size)
	if world_size.x <= 0.0 or world_size.y <= 0.0 or size.x <= 0.0 or size.y <= 0.0:
		return projected
	return Vector2(projected.x * size.x / world_size.x, projected.y * size.y / world_size.y)


# --- music ------------------------------------------------------------------

## Background music lives with the HUD because the HUD is where it is chosen
## (Settings > Calm/Steady/Upbeat music). Headless runs (tests, CI) build the
## player but never start a song, so the suite never decodes an mp3.
func _build_music() -> void:
	_music = MusicPlayer.new()
	_music.name = "MusicPlayer"
	add_child(_music)
	_music.playback_changed.connect(_on_music_changed)
	if DisplayServer.get_name() != "headless":
		_music.restore()


## One owner per setting id. GameSettings takes the display/audio ids and returns
## false for everything else, so the music slider keeps working unchanged.
func _build_settings() -> void:
	_settings = GameSettings.new()
	_settings.name = "GameSettings"
	add_child(_settings)
	_settings.load_settings()


func _build_audio() -> void:
	_audio = AudioHooks.new()
	_audio.name = "AudioHooks"
	add_child(_audio)


## CR-044. The panel hides itself while ServiceLocator has no `&"scenarios"`
## service, so a district without the lane renders exactly as it did before.
func _build_scenario_hud() -> void:
	var panel := _instantiate_control(scenario_hud_path)
	if panel == null:
		return
	_scenario_hud = panel
	_scenario_hud.name = "ScenarioHud"
	add_child(_scenario_hud)
	# Below the modal shade, so an open sheet always draws on top of the panel.
	move_child(_scenario_hud, _modal.get_index())
	_hook_scenario_overlay_layout(_scenario_hud)


## RB2.5: mount the road plan panel once. It reads ToolService snapshots and the
## terrain readout directly, so the HUD only docks it beside the other cards.
func _build_road_plan_hud() -> void:
	var panel := _instantiate_control(road_plan_hud_path)
	if panel == null:
		return
	_road_plan_hud = panel
	_road_plan_hud.name = "RoadPlanHud"
	add_child(_road_plan_hud)
	# Below the modal shade, so a sheet always draws on top of the prompt.
	move_child(_road_plan_hud, _modal.get_index())
	_road_lane_overlay = RoadLaneOverlay.new()
	_road_lane_overlay.name = "RoadLaneOverlay"
	add_child(_road_lane_overlay)
	_road_lane_overlay.set_projection(_world_to_hud)
	move_child(_road_lane_overlay, _modal.get_index())
	_junction_overlay = JunctionOverlay.new()
	_junction_overlay.name = "JunctionOverlay"
	add_child(_junction_overlay)
	_junction_overlay.set_world_projection(_world_to_hud)
	move_child(_junction_overlay, _modal.get_index())
	_traffic_trial_overlay = TrafficTrialOverlay.new()
	_traffic_trial_overlay.name = "TrafficTrialOverlay"
	add_child(_traffic_trial_overlay)
	_traffic_trial_overlay.set_projection(_world_to_hud)
	move_child(_traffic_trial_overlay, _modal.get_index())


## CR-042. The economy lane opens and centres the card itself (the report action and
## its own insolvency alert), so the HUD mounts it once and wires nothing: one owner.
func _build_economy_card() -> void:
	var card := _instantiate_control(economy_card_path)
	if card == null:
		return
	_economy_card = card
	_economy_card.name = "MonthlyReportCard"
	add_child(_economy_card)
	# Below the modal shade, in the same band as the inspector.
	move_child(_economy_card, _modal.get_index())


## A scene-path mount that degrades to null: a trimmed build without the file keeps
## every other HUD panel instead of failing to start.
func _instantiate_control(path: String) -> Control:
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var node := packed.instantiate()
	var control := node as Control
	if control == null:
		node.free()
		return null
	return control


## Deferred: a Play button's own pressed signal triggers this, and rebuilding the
## rows frees that button.
func _on_music_changed() -> void:
	if GameState.get_mode_name() == &"settings":
		_refresh_flyout.call_deferred()


## Returns true when the id was a music action.
func _handle_music_action(action_id: StringName) -> bool:
	if _music == null:
		return false
	var id := String(action_id)
	if id.begins_with(FlyoutContent.MUSIC_SET_PREFIX):
		_music.play_set(StringName(id.trim_prefix(FlyoutContent.MUSIC_SET_PREFIX)))
		return true
	if id.begins_with(FlyoutContent.MUSIC_TRACK_PREFIX):
		_music.play_track(id.trim_prefix(FlyoutContent.MUSIC_TRACK_PREFIX))
		return true
	if action_id == FlyoutContent.MUSIC_SKIP:
		_music.skip()
		return true
	if action_id == FlyoutContent.MUSIC_STOP:
		_music.stop()
		return true
	return false


## The music slider keeps its own player path. Every other card control (Camera,
## Accessibility and Game autosave) writes through FlyoutContent.apply_setting_control,
## which calls GameSettings.set_value(). Display and audio sheets still arrive through
## `config_applied`.
func _on_flyout_setting(id: StringName, value: Variant) -> void:
	if id == &"music_volume":
		if _music != null:
			_music.set_volume(float(value))
		return
	FlyoutContent.apply_setting_control(id, value)


## Show tips again clears tips_seen and turns tips on in GameSettings; the switch
## sits on the same tab as the button, so bring it in line without a rebuild.
func _sync_tips_switch() -> void:
	var control := _flyout.get_setting_control(&"access_show_tips") as BaseButton
	if control == null:
		return
	var settings: Variant = GameSettings.current
	if settings == null or not is_instance_valid(settings as Object):
		return
	control.set_pressed_no_signal(bool(settings.call("get_value", GameSettings.KEY_SHOW_TIPS)))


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
		# A toggle button flips itself on click; the mode is the source of truth.
		get_mode_switcher().set_active(GameState.mode)
		# The drawer stays hidden while the planner owns the screen.
		if _planner_bound():
			return
		if _flyout.is_open():
			_flyout.close()
		else:
			_flyout.open_with(GameState.get_mode_name())
		return
	GameState.set_mode(mode)


func _text_field_has_focus() -> bool:
	if not is_inside_tree():
		return false
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


## A shortcut or the sandbox guide can arm a tool without clicking its tile.
## Defer until the click has finished, so we never free a pressed tile mid-event.
func _sync_tool_category(tool_id: StringName) -> void:
	var tool := ToolService.get_active_tool()
	if tool == null or tool.tool_id != tool_id or not _flyout.is_open() or _flyout.has_override():
		return
	var tab := &""
	if GameState.mode == GameState.Mode.LANDSCAPE and tool_id == &"road":
		tab = &"roads"
	elif GameState.mode == GameState.Mode.COMMUNITY and tool_id == &"parcel":
		tab = &"lots"
	elif GameState.mode in [GameState.Mode.BUILD, GameState.Mode.LANDSCAPE] and tool_id == &"path":
		tab = &"paths"
	if tab != &"" and _flyout.get_active_tab_id() != tab:
		_flyout.open_with(GameState.get_mode_name())
		_flyout.select_tab(tab)


func _on_ui_mode_changed(mode_name: StringName) -> void:
	get_mode_switcher().set_active(GameState.mode)
	# A bound planner closes first (its owner deactivates on the mode signal), which
	# restores the drawer itself; do not reopen it underneath the planner.
	if not _planner_bound():
		_flyout.open_with(mode_name)
	_close_popover()
	_sync_overlay_picker()
	_relayout()


func _on_overlay_menu_toggled(_open: bool) -> void:
	_close_popover()
	_sync_overlay_picker()
	_relayout()


## The treasury click (`launch:economy_report`): the economy lane answers the bare
## action on the bus. Unlike a drawer launch row, nothing closes.
func _on_money_action(action_id: StringName) -> void:
	_close_popover()
	var text := String(action_id)
	if text.begins_with(FlyoutContent.LAUNCH_ACTION_PREFIX):
		EventBus.action_requested.emit(
			StringName(text.trim_prefix(FlyoutContent.LAUNCH_ACTION_PREFIX)), null
		)
		return
	EventBus.action_requested.emit(action_id, null)


func _on_overview_requested() -> void:
	_close_popover()
	var body: Array[String] = [
		"District: %s" % GameState.district_name,
		"Population: %d" % GameState.population,
		"Founded: %d" % GameState.founded_year,
		"Mode: %s" % ModeSwitcherModule.label_for(GameState.mode),
	]
	body.append_array(_scenario_overview_lines())
	_modal.open(
		&"district_overview",
		"District overview",
		body,
		[{"id": &"close", "label": "Close", "primary": true}]
	)


## CR-044. The scenario lane's own builder supplies the active name and one row per
## objective. No service, or a service with no scenario running, is a sandbox
## district; that is the same word the scenario panel shows.
func _scenario_overview_lines() -> Array[String]:
	var lines: Array[String] = []
	var service := ServiceLocator.get_service(&"scenarios")
	if service == null or not service.has_method("get_active_def"):
		lines.append("Scenario: sandbox")
		return lines
	var def: Variant = service.call("get_active_def")
	if def == null:
		lines.append("Scenario: sandbox")
		return lines
	lines = ScenarioHud.build_overview_lines(service)
	if lines.is_empty():
		lines.append("Scenario: sandbox")
	return lines


## Every config intent funnels here and lands in the same sheet (P1.5 item 5).
func _on_config_requested(id: StringName, title: String, schema: Dictionary) -> void:
	_close_popover()
	var resolved: Dictionary = schema
	if resolved.is_empty():
		resolved = ConfigSchemas.for_id(id, title, WorldRead.road_profile_catalog())
	_modal.open_config(id, title, resolved)


## Only an action that carries a schema opens the shared sheet (InspectorCard
## decides); every action still reaches EventBus.action_requested for its system.
func _on_inspector_config_requested(action_id: StringName, title: String, schema: Dictionary) -> void:
	_close_popover()
	_modal.open_config(action_id, title, schema)


## Settings > Game. The card only forwards its id (CR-016). The HUD performs the
## action and owns the notice wording (UX1.1): Save writes the player's named slot.
## UX3.1: a checklist Show me button. The goto action switches mode and selects
## the catalog column; the tool action arms the lane tool where one exists; the
## play step starts the clock.
func _on_checklist_show_me(step_id: StringName) -> void:
	var step := StartChecklist.step_for(step_id)
	if step.is_empty():
		return
	_close_popover()
	if step_id == StartChecklist.STEP_PLAN:
		_show_community_setup(&"planner:new:rectangle")
		return
	var goto_action := StringName(str(step.get("goto", "")))
	if goto_action != &"":
		_flyout.goto(goto_action)
	var tool_action := StringName(str(step.get("tool", "")))
	if tool_action != &"":
		EventBus.action_requested.emit(tool_action, null)
		if goto_action != &"":
			# Arming a tool can bind or unbind the planner, which reopens the drawer on
			# its first column; re-apply the goto so the requested column stays open.
			_flyout.goto(goto_action)
	if step_id == StartChecklist.STEP_PRESS_PLAY and GameClock.is_paused():
		GameClock.set_speed(1)


## One first step at a time: the sandbox guide waits while the checklist is on screen.
func _sync_scenario_guide() -> void:
	if _scenario_hud != null and is_instance_valid(_scenario_hud) \
			and _scenario_hud.has_method("set_guide_allowed"):
		_scenario_hud.set_guide_allowed(not _start_checklist.visible)


## Open the drawer on a category for the current mode. Main's sandbox launch calls
## this for the starting column (Plan in Community, Lots in Build).
func open_catalog_tab(tab_id: StringName) -> bool:
	if _flyout == null:
		return false
	_flyout.open_with(GameState.get_mode_name())
	return _flyout.select_tab(tab_id)


func _on_flyout_action(action_id: StringName) -> void:
	_close_popover()
	if FlyoutContent.handle_setting_action(action_id):
		# Show tips again turns the tips back on; flip the visible switch at once so
		# the sheet never shows the old value until it is reopened.
		_sync_tips_switch()
		return
	if _handle_music_action(action_id):
		return
	# A path choice (Build or Terrain) arms the path tool; the sheet stays open so
	# surfaces can be compared, like the road thumbnails.
	if BuilderPathChoices.is_path_action(action_id):
		# No rebuild: the drawer marks the tile itself and keeps its scroll place.
		BuilderPathChoices.send(action_id)
		return
	if _forward_game_action(action_id):
		return
	var planner_text := String(action_id)
	# A lot-type switch stays open: the tile itself shows the new state. Redraw even
	# when a scenario refused, because the drawer highlights whatever was clicked.
	if planner_text.begins_with(FlyoutContent.AUTO_FILL_PREFIX):
		EventBus.action_requested.emit(action_id, null)
		_refresh_flyout.call_deferred()
		return
	# Lot editing stays in Community mode even when launched from Build.
	# Leave the tools open so the player can switch from stamping to adjusting.
	if action_id == FlyoutContent.RESET_LOT or planner_text.begins_with(FlyoutContent.LOT_MODE_PREFIX):
		if GameState.mode != GameState.Mode.COMMUNITY or _flyout.get_active_tab_id() != &"lots":
			_flyout.goto(FlyoutContent.GOTO_LOTS)
		EventBus.action_requested.emit(&"tool:parcel", null)
		var active := ToolService.get_active_tool()
		if active != null and active.tool_id == &"parcel":
			if action_id == FlyoutContent.RESET_LOT:
				ToolService.set_option(&"mode", "Stamp")
				ToolService.set_option(&"reset_size", true)
			else:
				ToolService.set_option(&"mode", planner_text.trim_prefix(FlyoutContent.LOT_MODE_PREFIX))
		return
	# HV2.1: a catalog goto is the drawer's own business (it already switched mode).
	if planner_text.begins_with(FlyoutContent.GOTO_PREFIX):
		return
	# HV2.1: Community > Plan items start the planner; CommunityRoot answers off the
	# bus, and the drawer gets out of the way for the outline gesture.
	if planner_text.begins_with(FlyoutContent.BRUSH_PREFIX):
		EventBus.action_requested.emit(&"tool:terrain_brush", null)
		var tool := ToolService.get_active_tool()
		if tool != null and tool.tool_id == &"terrain_brush":
			ToolService.set_option(&"mode", planner_text.trim_prefix(FlyoutContent.BRUSH_PREFIX))
		return
	if planner_text.begins_with("planner:new:") or planner_text.begins_with("planner:preset:"):
		_show_community_setup(action_id)
		return
	if planner_text.begins_with("planner:"):
		EventBus.action_requested.emit(action_id, null)
		# HV3.1: an opened planner has just mounted its columns in the drawer (the
		# bind ran inside the emit); closing now would hide them. Only an action the
		# planner refused leaves the drawer to close.
		if not (_planner_bound() and _flyout.has_override()):
			_flyout.close()
		return
	# A tool entry (Build > Lots): the owning lane arms its tool off the bus, and the
	# sheet gets out of the way so the pointer has the world again. The HUD knows the
	# prefix, never the tool.
	if String(action_id).begins_with(FlyoutContent.PLACE_BUILDING_ACTION_PREFIX):
		EventBus.action_requested.emit(action_id, null)
		return
	if String(action_id).begins_with(FlyoutContent.TOOL_ACTION_PREFIX):
		EventBus.action_requested.emit(action_id, null)
		_flyout.close()
		return
	# A launch row (Build > Studio) names the lane action after `launch:`. The HUD
	# strips the prefix and closes the sheet; it knows no domain action itself.
	var action_text := String(action_id)
	if action_text.begins_with(FlyoutContent.LAUNCH_ACTION_PREFIX):
		EventBus.action_requested.emit(
			StringName(action_text.trim_prefix(FlyoutContent.LAUNCH_ACTION_PREFIX)), null
		)
		# Editing a community or resuming a draft opens the planner inside the drawer.
		if not (_planner_bound() and _flyout.has_override()):
			_flyout.close()
		return
	# A road thumbnail or a prop tile (Landscape): the owning lane arms its tool with
	# that choice. The drawer stays open so the player can compare and re-pick.
	if action_text.begins_with(FlyoutContent.ROAD_PICK_PREFIX) \
			or action_text.begins_with(FlyoutContent.PROP_PICK_PREFIX):
		EventBus.action_requested.emit(action_id, null)
		return
	# An overlay tile (Data > Overlays): the service owns the switch, and the sheet
	# stays open so a player can compare fields without reopening it.
	if action_text.begins_with(FlyoutContent.OVERLAY_ACTION_PREFIX):
		OverlayService.toggle_overlay(
			StringName(action_text.trim_prefix(FlyoutContent.OVERLAY_ACTION_PREFIX))
		)
		return


## The four Settings > Game ids. Save writes the player's named slot through the
## same path as the game-menu Save (PLAN §3.2); Load, Quit to menu and Quit to
## desktop run through the shared unsaved-changes prompt (UX1.1). Returns false
## for an action this function did not take.
func _forward_game_action(action_id: StringName) -> bool:
	match action_id:
		SaveService.GAME_ACTION_SAVE:
			_post_save_notice(_save_current_slot())
			return true
		SaveService.GAME_ACTION_LOAD:
			_begin_settings_load()
			return true
		SaveService.GAME_ACTION_QUIT_MENU:
			_request_quit_to_menu()
			return true
		SaveService.GAME_ACTION_QUIT_DESKTOP:
			_request_quit_to_desktop()
			return true
	return false


# --- game menu, save safety and load list (UX1.1) ----------------------------

const GAME_MENU_ID := &"game_menu"
const CONFIRM_ID := &"confirm_discard"
const LOAD_LIST_ID := &"load_list"
const SAVE_FAILED_TEXT := "Could not save. Your previous save is unchanged."
const LOAD_FAILED_TEXT := "Could not load that save. Your district is unchanged. Try another save or start a new game."
const DELETE_FAILED_TEXT := "Could not delete that save. The file may be locked or read-only. Close other apps using it, then try again."
const SAVE_LABEL_FALLBACK := "your game"
const DISCARD_QUESTION := "You have unsaved changes. Save before you continue?"


## Open the centred game menu. Esc or Resume closes it and the clock resumes at
## the speed it had before the menu opened. Also reachable from EventBus
## `action_requested(&"open_game_menu", null)` (UX1.2 sends it on Esc).
func open_game_menu() -> bool:
	if _modal == null:
		return false
	if _modal.is_open():
		_modal.close()
	_pause_menu_clock()
	var actions: Array = [
		{"id": &"resume", "label": "Resume", "primary": true},
		{"id": &"save", "label": "Save"},
		{"id": &"save_as", "label": "Save as new"},
		{"id": &"load", "label": "Load…"},
		{"id": &"settings", "label": "Settings"},
		{"id": &"quit_menu", "label": "Quit to menu"},
		{"id": &"quit_desktop", "label": "Quit to desktop"},
	]
	var opened := _modal.open(GAME_MENU_ID, "Game menu", [], actions, {"stacked": true})
	if not opened:
		_restore_menu_clock()
	return opened


## The one shared unsaved-changes prompt. A clean session runs `then` at once;
## otherwise Save / Don't save / Cancel decide whether `then` runs. Save writes the
## current player slot and continues only when the save succeeded.
func confirm_discard(then: Callable) -> void:
	if not _is_dirty():
		then.call()
		return
	if _modal == null:
		return
	_confirm_then = then
	if _modal.is_open():
		_modal.close()
	_modal.open(
		CONFIRM_ID,
		"Unsaved changes",
		[DISCARD_QUESTION],
		[
			{"id": &"save", "label": "Save", "primary": true},
			{"id": &"discard", "label": "Don't save"},
			{"id": &"cancel", "label": "Cancel"},
		]
	)
	# The district waits while the question is open, whichever menu asked it.
	_pause_menu_clock()


## The Load… list: every slot in SaveService.list_slots(), newest first. Each row
## has Load and Delete; choosing Load goes through confirm_discard().
func open_load_list() -> bool:
	if _modal == null:
		return false
	if _modal.is_open():
		_modal.close()
	var panel := SaveListPanel.new()
	panel.name = "SaveListPanel"
	panel.setup(_save_rows())
	panel.load_requested.connect(_on_load_row_requested)
	panel.delete_requested.connect(_on_load_row_delete_requested)
	_save_list_panel = panel
	var opened := _modal.open_content(
		LOAD_LIST_ID, "Load game", panel, [{"id": &"close", "label": "Close", "primary": true}]
	)
	if not opened:
		_save_list_panel = null
	return opened


## The Load… panel currently in ModalHost, or null while no list is open.
func get_save_list_panel() -> SaveListPanel:
	if _save_list_panel != null and is_instance_valid(_save_list_panel):
		return _save_list_panel
	return null


## The player's save, load and quit ids keep their meaning on the bus (PLAN §3.4).
## Before acting they run through the shared unsaved-changes prompt. Save and
## save_as write named slots directly, never the autosave file.
func _show_community_setup(action_id: StringName) -> void:
	if _modal.is_open():
		return
	var setup := CommunitySetup.new()
	setup.setup(String(action_id).get_slice(":", 2), String(action_id).begins_with("planner:preset:"))
	setup.accepted.connect(_start_community.bind(action_id))
	_modal.open_content(&"community_setup", "New community", setup)


func _start_community(settings: Dictionary, action_id: StringName) -> void:
	_modal.close()
	EventBus.action_requested.emit(action_id, null)
	var planner := ServiceLocator.get_service(&"community_planner")
	if planner != null and planner.has_method("configure_community"):
		planner.call("configure_community", settings)


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	match action_id:
		&"planner:setup":
			_show_community_setup(&"planner:new:rectangle")
		&"open_game_menu":
			open_game_menu()
		&"save":
			_post_save_notice(_save_current_slot())
		&"save_as":
			_post_save_notice(_save_next_free_slot())
		&"load":
			_begin_settings_load()
		&"quit_menu":
			_request_quit_to_menu()
		&"quit_desktop":
			_request_quit_to_desktop()
		&"road_junction":
			if _junction_overlay != null:
				_junction_overlay.begin_pick()
		&"road_trial":
			if _traffic_trial_overlay != null:
				_traffic_trial_overlay.open_panel()


func _on_modal_closed(modal_id: StringName) -> void:
	if modal_id == GAME_MENU_ID or modal_id == CONFIRM_ID:
		_restore_menu_clock()
	elif modal_id == LOAD_LIST_ID:
		_save_list_panel = null


func _pause_menu_clock() -> void:
	if _menu_clock_paused:
		return
	_menu_previous_speed = GameClock.get_speed_index()
	_menu_clock_paused = true
	if _menu_previous_speed != 0:
		GameClock.set_speed(0)


func _restore_menu_clock() -> void:
	if not _menu_clock_paused:
		return
	_menu_clock_paused = false
	GameClock.set_speed(_menu_previous_speed)


func _handle_game_menu_action(action_id: StringName) -> void:
	match action_id:
		&"resume":
			_modal.close()
		&"save":
			_post_save_notice(_save_current_slot())
		&"save_as":
			_menu_save_as()
		&"load":
			_modal.close()
			open_load_list()
		&"settings":
			_modal.close()
			GameState.set_mode(GameState.Mode.SETTINGS)
		&"quit_menu":
			_request_quit_to_menu()
		&"quit_desktop":
			_request_quit_to_desktop()
		_:
			_modal.close()


func _handle_confirm_action(action_id: StringName) -> void:
	match action_id:
		&"cancel":
			_confirm_then = Callable()
			_modal.close()
		&"discard":
			var then := _confirm_then
			_confirm_then = Callable()
			_modal.close()
			if then.is_valid():
				then.call()
		&"save":
			var result := _save_current_slot()
			_post_save_notice(result)
			if bool(result.get("ok", false)):
				var then := _confirm_then
				_confirm_then = Callable()
				_modal.close()
				if then.is_valid():
					then.call()
		_:
			_confirm_then = Callable()
			_modal.close()


func _request_quit_to_menu() -> void:
	confirm_discard(_do_quit_to_menu)


func _request_quit_to_desktop() -> void:
	confirm_discard(_do_quit_to_desktop)


## UX4.1: a headless run (the test suite) must never change scene or end, so the HUD
## tells the player what closes the game instead of promising a feature later.
const QUIT_HEADLESS_TEXT := "To quit, close the game window."


func _do_quit_to_menu() -> void:
	if _modal != null and _modal.is_open():
		_modal.close()
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		EventBus.toast.emit(0, QUIT_HEADLESS_TEXT)
		return
	LaunchOptions.go_to_title(get_tree())


func _do_quit_to_desktop() -> void:
	if _modal != null and _modal.is_open():
		_modal.close()
	# A headless run must never end: the test runner keeps going.
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		EventBus.toast.emit(0, QUIT_HEADLESS_TEXT)
		return
	get_tree().quit()


func _on_window_close_requested() -> void:
	if not is_inside_tree():
		return
	# The Studio-only builder hides the district HUD: it keeps the normal close.
	if not is_visible_in_tree():
		_do_quit_to_desktop()
		return
	confirm_discard(_do_quit_to_desktop)


func _begin_settings_load() -> void:
	var rows := _save_rows()
	if rows.is_empty():
		EventBus.notice_posted.emit({"text": SaveListPanel.EMPTY_TEXT, "severity": 1})
		return
	var first: Variant = rows[0]
	if not (first is Dictionary):
		return
	var slot := StringName(str((first as Dictionary).get("slot", "")))
	if slot == &"":
		return
	confirm_discard(_load_slot_now.bind(slot))


func _on_load_row_requested(slot: StringName) -> void:
	confirm_discard(_load_slot_now.bind(slot))


func _on_load_row_delete_requested(slot: StringName) -> void:
	var error := int(_save_service().call("delete_slot", slot))
	if error != OK:
		EventBus.notice_posted.emit({"text": DELETE_FAILED_TEXT, "severity": 2})
	if _save_list_panel != null and is_instance_valid(_save_list_panel):
		_save_list_panel.refresh(_save_rows())
	if _modal != null:
		_modal.recenter()


func _load_slot_now(slot: StringName) -> void:
	if _modal != null and _modal.is_open():
		_modal.close()
	var error := int(_save_service().call("load_slot", slot))
	if error == OK:
		EventBus.notice_posted.emit({"text": "Game loaded", "severity": 0})
	else:
		EventBus.notice_posted.emit({"text": LOAD_FAILED_TEXT, "severity": 2})


func _menu_save_as() -> void:
	_post_save_notice(_save_next_free_slot())


## PLAN §3.2: Save as new always writes next_free_slot().
func _save_next_free_slot() -> Dictionary:
	var svc := _save_service()
	var slot := StringName(str(svc.call("next_free_slot")))
	return _save_to_slot(svc, slot)


## PLAN §3.2: Save writes get_current_slot(), or next_free_slot() when that is
## empty or the autosave slot.
func _save_current_slot() -> Dictionary:
	var svc := _save_service()
	var slot := StringName(str(svc.call("get_current_slot")))
	if slot == &"" or slot == SaveService.AUTOSAVE_SLOT:
		slot = StringName(str(svc.call("next_free_slot")))
	return _save_to_slot(svc, slot)


func _save_to_slot(svc: Object, slot: StringName) -> Dictionary:
	var error := int(svc.call("save_slot", slot))
	if error == OK:
		return {"ok": true, "slot": slot, "label": _label_for_slot(slot)}
	return {"ok": false, "slot": slot, "label": ""}


func _post_save_notice(result: Dictionary) -> void:
	if bool(result.get("ok", false)):
		EventBus.notice_posted.emit({
			"text": "Saved to %s" % str(result.get("label", "")),
			"severity": 0,
		})
	else:
		EventBus.notice_posted.emit({"text": SAVE_FAILED_TEXT, "severity": 2})


## A player-facing label for the save notice. Never the internal slot id: an
## unlisted slot or a row with no label reads `your game`.
func _label_for_slot(slot: StringName) -> String:
	if slot == SaveService.AUTOSAVE_SLOT:
		return "Autosave"
	for raw in _save_rows():
		if raw is Dictionary and StringName(str((raw as Dictionary).get("slot", ""))) == slot:
			var label := str((raw as Dictionary).get("label", "")).strip_edges()
			if not label.is_empty() and label != String(slot):
				return label
			return SAVE_LABEL_FALLBACK
	return SAVE_LABEL_FALLBACK


func _save_service() -> Object:
	if save_service_override != null and is_instance_valid(save_service_override):
		return save_service_override
	return SaveService


func _save_rows() -> Array:
	var rows: Variant = _save_service().call("list_slots")
	if rows is Array:
		return rows as Array
	return []


func _is_dirty() -> bool:
	return bool(_save_service().call("is_dirty"))


## A tile press lands on OverlayService; rebuild the open sheet one frame later so
## the pressed tile follows the service and the tile that owned the signal is gone.
func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	if GameState.get_mode_name() == &"data":
		_refresh_flyout.call_deferred()


func _on_modal_action(action_id: StringName) -> void:
	var modal_id := _modal.get_modal_id()
	if modal_id == CONFIRM_ID:
		_handle_confirm_action(action_id)
		return
	if modal_id == GAME_MENU_ID:
		_handle_game_menu_action(action_id)
		return
	_modal.close()


## The Graphics/Sound sheets (P5.3). They are the one ConfigSheet, so a display or
## audio change never needs a second modal or a card of its own; the flyout row that
## opened it is rebuilt a frame later so its summary text is current.
func _on_config_applied(config_id: StringName, values: Dictionary) -> void:
	if _settings == null:
		return
	match config_id:
		&"display_settings":
			_settings.apply_display_values(values)
			_refresh_flyout.call_deferred()
		&"audio_settings":
			_settings.apply_audio_values(values)
			_refresh_flyout.call_deferred()


# --- live content -----------------------------------------------------------

func _on_world_changed() -> void:
	_refresh_after_change()


func _on_world_changed_id(_id: StringName) -> void:
	_refresh_after_change()


var _change_refresh_pending := false
## What the drawer shows besides its catalog tree: [communities, paths].
var _drawer_facts: Array = []


## One edit announces its lot, building and road one after another, a row of lots or a load
## announces hundreds. Looking at the catalog takes about 20 ms in a large district and a
## rebuild 120 ms, so it happens once, and not in the frame that already draws the edit.
func _refresh_after_change() -> void:
	if _change_refresh_pending:
		return
	_change_refresh_pending = true
	if is_inside_tree():
		if not get_tree().process_frame.is_connected(_finish_lot_refresh):
			get_tree().process_frame.connect(_finish_lot_refresh, CONNECT_ONE_SHOT)
	else:
		_finish_lot_refresh.call_deferred()


## UX4.1: a removed building must not leave its inspector card on screen. Clear the
## selection when it was the selected target; the removal toast still offers Undo.
func _on_building_removed_selection(instance_id: StringName) -> void:
	var selected := SelectionService.get_selected()
	if selected is BuildingInstance and (selected as BuildingInstance).id == instance_id:
		SelectionService.clear_selection()


## A removed road leaves no card behind, the same as a removed building.
func _on_roads_changed_selection() -> void:
	var selected := SelectionService.get_selected()
	if selected is RoadSegment and RoadService.get_segment((selected as RoadSegment).id) == null:
		SelectionService.clear_selection()


func _finish_lot_refresh() -> void:
	if not is_inside_tree():
		_change_refresh_pending = false
		return
	# A tile must not vanish between press and release, nor a list while it is open.
	if _drawer_in_use():
		if not get_tree().process_frame.is_connected(_finish_lot_refresh):
			get_tree().process_frame.connect(_finish_lot_refresh, CONNECT_ONE_SHOT)
		return
	_change_refresh_pending = false
	var facts := [WorldRead.community_count(), BuilderPathChoices.path_count()]
	var same := facts == _drawer_facts
	_drawer_facts = facts
	if _flyout == null or not _flyout.is_open():
		return
	if same and FlyoutContent.tree_for_mode(GameState.get_mode_name()) == _flyout.get_catalog_tree():
		return
	_refresh_flyout()


func _drawer_in_use() -> bool:
	if _flyout == null or not _flyout.is_open():
		return false
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			and _flyout.get_global_rect().has_point(_flyout.get_global_mouse_position()):
		return true
	for list: OptionButton in _flyout.find_children("*", "OptionButton", true, false):
		if list.get_popup().visible:
			return true
	return false


## The Community and Build drawers count zoned communities; the parcels service
## announces a change on its own signal, read duck-typed (ui/ imports no system).
func _watch_communities() -> void:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_signal("communities_changed"):
		parcels.connect("communities_changed", _refresh_flyout_deferred)
	if parcels != null and parcels.has_signal("auto_fill_changed"):
		parcels.connect("auto_fill_changed", _refresh_flyout_deferred)


func _refresh_flyout_deferred() -> void:
	_refresh_after_change()


func _refresh_flyout() -> void:
	if _flyout == null or not _flyout.is_open():
		return
	# A world signal must not yank the player back to the first tab, or clear the
	# search they are filtering with, mid-task. The same goes for the page and the focus.
	var tab_id := _flyout.get_active_tab_id()
	var field: LineEdit = _flyout.get_search_field().get_line_edit()
	var typed := field.text
	var caret := field.caret_column
	var page := _drawer_page()
	var trail := _drawer_focus()
	_flyout.open_with(GameState.get_mode_name())
	if tab_id != &"":
		_flyout.select_tab(tab_id)
	if not typed.is_empty():
		_flyout.set_search_query(typed)
		field.caret_column = caret
	if _flyout.get_active_tab_id() != tab_id:
		return
	var row := _drawer_tiles()
	if row != null and page > 0:
		row.step(page)
	_focus_drawer(trail)


func _drawer_tiles() -> ScrollRow:
	var rows := _flyout.find_children("*", "ScrollRow", true, false)
	return rows[0] as ScrollRow if not rows.is_empty() else null


func _drawer_page() -> int:
	var row := _drawer_tiles()
	return row.get_snap_index() if row != null else 0


## The focused control as child positions below the drawer, and what it said; [] = elsewhere.
func _drawer_focus() -> Array:
	var node: Node = get_viewport().gui_get_focus_owner()
	if node == null or not _flyout.is_ancestor_of(node):
		return []
	var said: Variant = _spoken(node)
	var trail: Array[int] = []
	while node != _flyout:
		trail.push_front(node.get_index(true))
		node = node.get_parent()
	return [trail, said]


func _focus_drawer(kept: Array) -> void:
	if kept.is_empty():
		return
	var node: Node = _flyout
	for index: int in kept[0]:
		if index >= node.get_child_count(true):
			return
		node = node.get_child(index, true)
	# Another control now stands there: better no focus than Enter on the wrong tile.
	if node is Control and _spoken(node) == kept[1] and not (node as Control).has_focus():
		(node as Control).grab_focus()


static func _spoken(node: Node) -> Variant:
	var id: Variant = node.get(&"id")
	return id if id != null else [node.get_class(), node.get(&"text"), node.get(&"tooltip_text")]
