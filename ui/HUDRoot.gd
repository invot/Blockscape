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
##     ConfigSheet through ModalHost; Settings > Game forwards its four ids on
##     EventBus.action_requested and words the result from EventBus.save_completed.
##
## P5.4 mounts the two Wave-5 lane surfaces by scene path (CR-042, CR-044): the
## economy lane's report card and the scenario lane's panel/picker. Neither is
## imported from `systems/`; each one hides itself while its service is absent.

## HUD v2 regions (docs/hud-v2/PROPOSAL.md §1, §8.2): ViewPanel top-left, ToolStrip
## top-centre, MoneyPanel top-right, toasts on the right edge, and the bottom panel:
## BottomBar (minimap + mode column) bottom-left, the catalog area (the drawer) in
## the middle, StatusPanel (vitals) bottom-right.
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

@onready var _view_panel: ViewPanel = %ViewPanel
@onready var _tool_strip: ToolStrip = %ToolStrip
@onready var _money_panel: MoneyPanel = %MoneyPanel
@onready var _status_panel: StatusPanel = %StatusPanel
@onready var _toast_stack: ToastStack = %ToastStack
@onready var _flyout: FlyoutDrawer = %FlyoutDrawer
@onready var _increment_popover: GridIncrementPopover = %GridIncrementPopover
@onready var _bottom_bar: BottomBar = %BottomBar
@onready var _modal: ModalHost = %ModalHost

var _popover_blocker: Control = null
var _inspector: InspectorCard = null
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
var _economy_card: Control = null
var _scenario_hud: Control = null
var _overlay_picker: OverlayPicker = null
var _music: MusicPlayer = null
## Display + audio preferences (P5.3); applies on load and owns [display]/[audio]
## of user://settings.cfg. MusicPlayer owns [music] of the same file.
var _settings: GameSettings = null
var _audio: AudioHooks = null
## The Settings > Game request whose save_completed answer still needs a toast.
var _pending_game_action := &""
## The Building Creator's own CanvasLayer (BC1.4). It must live outside this HUD's
## CanvasLayer: the Studio hides the district HUD, and the creator must stay usable.
var _building_creator_host: BuildingCreatorHudHost = null
var _owns_building_creator_host := false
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


func _ready() -> void:
	resized.connect(_relayout)
	# A lane mounts its surface into this Control after _ready (lane I's two bars),
	# so the band is applied on entry, never only once at build time.
	child_entered_tree.connect(_on_child_entered_tree)
	_view_panel.overview_requested.connect(_on_overview_requested)
	_view_panel.overlay_menu_toggled.connect(_on_overlay_menu_toggled)
	_view_panel.bind_map(get_mini_map())
	_toast_stack.resized.connect(_place_toasts)
	_tool_strip.increment_requested.connect(_on_increment_requested)
	_money_panel.action_requested.connect(_on_money_action)
	_money_panel.config_requested.connect(_on_config_requested)
	get_mode_switcher().mode_requested.connect(_on_mode_requested)
	_flyout.config_requested.connect(_on_config_requested)
	_flyout.action_requested.connect(_on_flyout_action)
	_flyout.setting_changed.connect(_on_flyout_setting)
	_increment_popover.increment_selected.connect(_on_increment_selected)
	_modal.action_selected.connect(_on_modal_action)
	_modal.config_applied.connect(_on_config_applied)
	EventBus.ui_mode_changed.connect(_on_ui_mode_changed)
	EventBus.tool_activated.connect(_sync_tool_category, CONNECT_DEFERRED)
	EventBus.selection_changed.connect(_on_selection_changed)
	EventBus.road_network_changed.connect(_on_world_changed)
	EventBus.parcel_changed.connect(_on_world_changed_id)
	EventBus.parcel_removed.connect(_on_world_changed_id)
	EventBus.building_placed.connect(_on_world_changed_id)
	EventBus.building_removed.connect(_on_world_changed_id)
	EventBus.overlay_toggled.connect(_on_overlay_toggled)
	EventBus.save_completed.connect(_on_save_completed)
	_watch_communities()
	_build_popover_blocker()
	_build_inspector()
	_build_overlay_picker()
	_build_music()
	_build_settings()
	_build_audio()
	_build_scenario_hud()
	_build_economy_card()
	_build_building_creator_host()
	_build_building_pool_host()
	_build_community_planner_host()
	apply_layer_order()
	get_mode_switcher().set_active(GameState.mode)
	_flyout.open_with(GameState.get_mode_name())
	_sync_overlay_picker()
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
	# The creator owns the district history while a session is bound: its undo is
	# local to the draft, and the district must not unwind behind an open Studio.
	# This guard sits after the modal check so an open district sheet still closes.
	if owns_history_shortcuts():
		# The planner is the local history owner while it is open: Ctrl+Z/Ctrl+Shift+Z
		# must reach its session, never the district stack behind it.
		if _planner_bound():
			var planner := _active_community_planner_host().get_session()
			if planner != null and planner.has_method(&"request_planner_action"):
				if event.is_action_pressed(&"undo", false, true):
					planner.call(&"request_planner_action", &"undo", {})
					get_viewport().set_input_as_handled()
				elif event.is_action_pressed(&"redo", false, true):
					planner.call(&"request_planner_action", &"redo", {})
					get_viewport().set_input_as_handled()
		return
	# exact_match=true: Godot's loose action match lets Ctrl+Shift+Z satisfy "undo"
	# as well, which would make redo undo instead. The stroke guard is skill 11 §8:
	# undoing mid-stroke corrupts the command's before/after snapshot.
	if event.is_action_pressed(&"undo", false, true):
		if not _text_field_has_focus() and not is_stroke_armed() and CommandStack.can_undo():
			CommandStack.undo()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"redo", false, true):
		if not _text_field_has_focus() and not is_stroke_armed() and CommandStack.can_redo():
			CommandStack.redo()
			get_viewport().set_input_as_handled()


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
		hud.set_top_inset(_top_strip_bottom())


## The planner owns the screen while it is open: hide the district drawer so it
## cannot ghost through the glass (CP1.5), and remember whether to restore it.
## HV3.1 (PROPOSAL §3): the planner lives in the catalog while it is bound. The drawer
## shows only the planner's columns (`set_override`), the quote is the Money panel's
## Pending line, and closing the planner gives the catalog back to the current mode.
func _on_planner_bound(_session: Object) -> void:
	_planner_drawer_was_open = _flyout.is_open()
	_suppress_tool_options_bar()
	_tool_strip_was_visible = _tool_strip.visible
	_tool_strip.visible = false
	_apply_planner_inset(_active_community_planner_host())
	_mount_planner_catalog()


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


func _exit_tree() -> void:
	if _community_planner_host != null and is_instance_valid(_community_planner_host):
		if _community_planner_host.session_bound.is_connected(_on_planner_bound):
			_community_planner_host.session_bound.disconnect(_on_planner_bound)
		if _community_planner_host.session_unbound.is_connected(_on_planner_unbound):
			_community_planner_host.session_unbound.disconnect(_on_planner_unbound)
		if _owns_community_planner_host:
			_community_planner_host.queue_free()
	_community_planner_host = null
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
	return tool != null and tool.is_armed()


# --- layout -----------------------------------------------------------------

## The whole HUD layout for a viewport size. Public and explicit so the two
## acceptance sizes are testable without resizing a window.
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

	_view_panel.size = _view_panel.get_combined_minimum_size()
	_view_panel.position = Vector2.ZERO

	var money_size := _money_panel.get_combined_minimum_size()
	_money_panel.size = money_size
	_money_panel.position = Vector2(viewport.x - money_size.x, 0.0)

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
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs) or refs.camera == null:
		return Vector2.INF
	var world := InspectorCard.world_anchor_for(target)
	if world == Vector3.INF:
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


## The only card with a live control is the music slider. Display and audio changes
## arrive from the Graphics/Sound sheets through `config_applied` instead.
func _on_flyout_setting(id: StringName, value: Variant) -> void:
	if id == &"music_volume" and _music != null:
		_music.set_volume(float(value))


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


## Settings > Game. The card only forwards its id (CR-016): SaveService performs
## the action and reports through EventBus.save_completed, so the HUD owns the
## words and nothing else.
func _on_flyout_action(action_id: StringName) -> void:
	_close_popover()
	if _handle_music_action(action_id):
		return
	if _forward_game_action(action_id):
		return
	var planner_text := String(action_id)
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


## The four Settings > Game ids, forwarded on EventBus.action_requested (CR-016).
## SaveService.request_game_action() does the work and reports through
## EventBus.save_completed. A real quit would end the test runner and the editor
## session alike, so the two quit ids answer at once until the P5.x menu scene.
## Returns false for an action this function did not take.
func _forward_game_action(action_id: StringName) -> bool:
	match action_id:
		SaveService.GAME_ACTION_SAVE, SaveService.GAME_ACTION_LOAD:
			_pending_game_action = action_id
			EventBus.action_requested.emit(action_id, null)
			return true
		SaveService.GAME_ACTION_QUIT_MENU, SaveService.GAME_ACTION_QUIT_DESKTOP:
			EventBus.action_requested.emit(action_id, null)
			# A headless run (the test suite) must never end or change scene from a
			# button: it answers with the old toast instead.
			if DisplayServer.get_name() == "headless" or not is_inside_tree():
				EventBus.toast.emit(0, "Quitting is not available yet")
			elif action_id == SaveService.GAME_ACTION_QUIT_MENU:
				LaunchOptions.go_to_title(get_tree())
			else:
				get_tree().quit()
			return true
	return false


## One toast per request. save_completed(ok) carries no error code (the contract
## signal is frozen), so a failure names the action and not the code.
func _on_save_completed(ok: bool) -> void:
	var pending := _pending_game_action
	_pending_game_action = &""
	match pending:
		SaveService.GAME_ACTION_SAVE:
			if ok:
				EventBus.toast.emit(0, "Game saved")
			else:
				EventBus.toast.emit(2, "Save failed")
		SaveService.GAME_ACTION_LOAD:
			if ok:
				EventBus.toast.emit(0, "Game loaded")
			else:
				EventBus.toast.emit(2, "Load failed")


## A tile press lands on OverlayService; rebuild the open sheet one frame later so
## the pressed tile follows the service and the tile that owned the signal is gone.
func _on_overlay_toggled(_overlay_id: StringName, _enabled: bool) -> void:
	if GameState.get_mode_name() == &"data":
		_refresh_flyout.call_deferred()


func _on_modal_action(_action_id: StringName) -> void:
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
	_refresh_flyout()


var _lot_refresh_pending := false


func _on_world_changed_id(_id: StringName) -> void:
	# A drag can place an entire row. Rebuild the palette once for the batch.
	if GridManager.lot_size != Vector2.ZERO and _flyout.get_active_tab_id() == &"lots":
		if not _lot_refresh_pending:
			_lot_refresh_pending = true
			_finish_lot_refresh.call_deferred()
		return
	_refresh_flyout()


func _finish_lot_refresh() -> void:
	_lot_refresh_pending = false
	if _flyout.get_active_tab_id() == &"lots":
		_refresh_flyout()


## The Community and Build drawers count zoned communities; the parcels service
## announces a change on its own signal, read duck-typed (ui/ imports no system).
func _watch_communities() -> void:
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_signal("communities_changed"):
		parcels.connect("communities_changed", _refresh_flyout_deferred)


func _refresh_flyout_deferred() -> void:
	_refresh_flyout.call_deferred()


func _refresh_flyout() -> void:
	if _flyout == null or not _flyout.is_open():
		return
	# A world signal must not yank the player back to the first tab, or clear the
	# search they are filtering with, mid-task.
	var tab_id := _flyout.get_active_tab_id()
	var query := _flyout.get_search_text()
	_flyout.open_with(GameState.get_mode_name())
	if tab_id != &"":
		_flyout.select_tab(tab_id)
	if not query.is_empty():
		_flyout.set_search_query(query)
