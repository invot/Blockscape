extends "res://tests/TestCase.gd"
## P0.4 HUD chrome (lane H). This file exists so the chrome cannot pass on
## P0.3's tests/test_hud.gd alone: layout at both acceptance sizes, mode/flyout
## coupling, the chip modal, undo/redo enablement, toast cap and expiry, the
## data-driven drawer, and glass with no blur texture.

const PANEL_NAMES := [
	"ViewPanel",
	"ToolStrip",
	"MoneyPanel",
	"StatusPanel",
	"ToastStack",
	"FlyoutDrawer",
	"GridIncrementPopover",
	"BottomBar",
	"ModalHost",
]

var _hud: HUDRoot = null


class CounterCommand:
	extends EditorCommand
	var value := 0

	func _init() -> void:
		super(&"counter")

	func execute() -> bool:
		value += 1
		return true

	func undo() -> bool:
		value -= 1
		return true


class FakeScenarioDef:
	extends RefCounted
	var id := &"riverside"
	var name := "Riverside Renewal"
	var stub := false


class FakeScenarioService:
	extends RefCounted
	var active := true

	func get_active_def() -> Object:
		return FakeScenarioDef.new() if active else null

	func get_objective_count() -> int:
		return 2

	func get_completed_count() -> int:
		return 1

	func get_objective_rows() -> Array:
		return [
			{"label": "Plant 12 trees", "progress": 0.5, "completed": false},
			{"label": "Open the park", "progress": 1.0, "completed": true},
		]

	func is_scenario_complete() -> bool:
		return false


func test_scene_exposes_its_unique_panels() -> void:
	_reset_core()
	var hud := _make_hud()
	check_true(hud != null, "HUDRoot.tscn instantiates")
	if hud == null:
		return
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "HUD root lets the pointer through")
	for panel_name in PANEL_NAMES:
		check_true(hud.get_node_or_null("%" + panel_name) != null, "%s is scene-unique" % panel_name)
	check_true(hud.get_view_panel() is ViewPanel, "view panel type")
	check_true(hud.get_tool_strip() is ToolStrip, "tool strip type")
	check_true(hud.get_money_panel() is MoneyPanel, "money panel type")
	check_true(hud.get_status_panel() is StatusPanel, "status panel type")
	check_true(hud.get_flyout() is FlyoutDrawer, "drawer type")
	check_true(hud.get_bottom_bar() is BottomBar, "bottom bar type")
	check_true(hud.get_toast_stack() is ToastStack, "toast stack type")
	check_true(hud.get_modal_host() is ModalHost, "modal host type")
	check_true(hud.get_increment_popover() is GridIncrementPopover, "popover type")
	for panel in [
		hud.get_view_panel(),
		hud.get_tool_strip(),
		hud.get_money_panel(),
		hud.get_status_panel(),
		hud.get_flyout(),
		hud.get_bottom_bar(),
		hud.get_increment_popover(),
	]:
		var control := panel as Control
		check_eq(control.mouse_filter, Control.MOUSE_FILTER_STOP, "%s stops its own background" % control.name)
	check_eq(hud.get_modal_host().mouse_filter, Control.MOUSE_FILTER_IGNORE, "closed modal is pass-through")
	check_eq(hud.get_toast_stack().mouse_filter, Control.MOUSE_FILTER_IGNORE, "toasts never block a drag")
	check_eq(_count_flyouts(hud), 1, "one drawer, never two")
	_free_hud()


func test_layout_at_the_two_acceptance_sizes() -> void:
	# Docked layout: persistent chrome is flush with the screen edges and corners.
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	# HUD v2 (PROPOSAL §1): two docked bottom blocks with the drawer between them,
	# and three docked top regions. tests/test_hv11_regions.gd covers the rest.
	for viewport in [Vector2(1280, 720), Vector2(2560, 1440)]:
		hud.layout_for_size(viewport)
		var bar := hud.get_bottom_bar()
		check_eq(bar.position, Vector2(0.0, viewport.y - bar.size.y), "map block docked bottom-left at %s" % viewport)
		check_almost(bar.size.y, float(BottomBar.HEIGHT), 0.01, "map block is %d px tall at %s" % [BottomBar.HEIGHT, viewport])
		check_eq(bar.get_corner_radii(), Vector4i.ZERO, "the map block is square, so the bar is one straight band")

		var status := hud.get_status_panel()
		check_almost(status.position.x + status.size.x, viewport.x, 0.01, "status block docked to the right edge")
		check_almost(status.position.y + status.size.y, viewport.y, 0.01, "status block docked to the bottom edge")
		check_eq(status.get_corner_radii(), Vector4i.ZERO, "the status block is square too")

		var flyout := hud.get_flyout()
		var target := flyout.get_target_position()
		var catalog := hud.get_catalog_rect()
		check_almost(target.x, bar.size.x, 0.01, "drawer starts where the map block ends")
		check_almost(target.x + flyout.size.x, status.position.x, 0.01, "drawer ends where the status block starts")
		check_almost(target.y, bar.position.y, 0.01, "drawer is level with the bottom panel")
		check_eq(Rect2(target, flyout.size), catalog, "drawer fills the catalog area")
		check_eq(flyout.get_corner_radii(), Vector4i.ZERO, "drawer corners are square")

		var view := hud.get_view_panel()
		check_eq(view.position, Vector2.ZERO, "view panel docked into the top-left corner")
		check_eq(view.get_corner_radii(), Vector4i(0, 0, Tokens.DOCK_RADIUS, 0), "only the view panel's inward corner is round")
		var view_rect := Rect2(view.position, view.size)
		check_false(view_rect.intersects(Rect2(target, flyout.size)), "view panel never overlaps the drawer")
		check_true(view.size.y > 0.0, "view panel has a real height")

		var money := hud.get_money_panel()
		check_almost(money.position.y, 0.0, 0.01, "money panel docked to the top edge")
		check_almost(money.position.x + money.size.x, viewport.x, 0.01, "money panel docked to the right edge")
		check_eq(
			money.get_corner_radii(), Vector4i(0, 0, 0, Tokens.DOCK_RADIUS),
			"only the money panel's inward corner is round"
		)
		check_false(
			Rect2(money.position, money.size).intersects(view_rect),
			"money panel clears the view panel at %s" % viewport
		)

		var strip := hud.get_tool_strip()
		var popover := hud.get_increment_popover()
		check_true(popover.position.y >= strip.position.y + strip.size.y, "popover hangs below the tool strip")
	_free_hud()


func test_mode_switching_opens_and_closes_the_drawer() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	var switcher := hud.get_mode_switcher()
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "starts in community mode")
	check_true(flyout.is_open(), "the drawer starts open on the active mode")
	check_true(flyout.visible, "and it is on screen")
	check_eq(flyout.get_title_text(), "Community", "community header")
	# HUD v2 (HV2.1): no community yet, so Plan is the one open category.
	check_eq(flyout.get_active_category_id(), &"plan", "community opens on Plan")

	switcher.activate(GameState.Mode.BUILD)
	check_eq(GameState.mode, GameState.Mode.BUILD, "build mode set")
	check_true(flyout.is_open(), "switching mode opens the drawer")
	check_eq(flyout.get_title_text(), "Build", "build header")
	check_eq(flyout.get_active_category_id(), &"buildings", "build opens on Buildings")
	check_true(flyout.is_cta_visible(), "Build waits for a community and says why")
	check_true(switcher.get_button(GameState.Mode.BUILD).active, "build button is active")
	check_false(switcher.get_button(GameState.Mode.COMMUNITY).active, "community button stood down")
	check_eq(
		switcher.get_button(GameState.Mode.BUILD).theme_type_variation,
		&"ModeButton",
		"mode buttons use the ink ModeButton variation"
	)

	switcher.activate(GameState.Mode.BUILD)
	check_false(flyout.is_open(), "clicking the active mode closes the drawer")
	check_eq(GameState.mode, GameState.Mode.BUILD, "closing the drawer keeps the mode")
	check_true(switcher.get_button(GameState.Mode.BUILD).active, "active button survives the close")
	check_true(flyout.visible, "the drawer stays up for its fade-out")
	flyout.finish_transition()
	check_false(flyout.visible, "the drawer is gone after the close transition")

	# HUD v2: Data left the mode order, so a fourth switch lands on Community, the mode
	# the save opens in. The switcher's own Data button is a Wave 1 concern.
	switcher.activate(GameState.Mode.COMMUNITY)
	check_true(flyout.is_open(), "community mode reopens the drawer")
	check_true(flyout.visible, "the reopened drawer is on screen")
	check_eq(flyout.get_title_text(), "Community", "community header")
	check_true(switcher.get_button(GameState.Mode.COMMUNITY).active, "community button is active")

	switcher.activate(GameState.Mode.SETTINGS)
	check_eq(flyout.get_title_text(), "Settings", "settings header")
	var cards := _collect_of_type(flyout, "SettingCard")
	check_true(cards.size() >= 1, "Settings > Game renders its card")
	check_eq(_count_flyouts(hud), 1, "still exactly one drawer after four switches")
	_free_hud()


func test_chip_opens_and_closes_the_overview_modal() -> void:
	_reset_core()
	# The overview adds the scenario lines when a service exists (CR-044); this test
	# is the no-service case, so no other file's fake may still be registered.
	ServiceLocator.unregister(&"scenarios")
	var hud := _make_hud()
	if hud == null:
		return
	var modal := hud.get_modal_host()
	check_false(modal.is_open(), "no modal at start")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "camera owns play state")

	hud.get_view_panel().get_district_button().pressed.emit()
	check_true(modal.is_open(), "the district name opens the overview")
	check_eq(modal.get_modal_id(), &"district_overview", "overview id")
	check_eq(modal.get_title_text(), "District overview", "overview title")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "a modal owns play state")
	check_eq(modal.get_body_lines().size(), 5, "four district rows plus the scenario row")
	check_true(modal.get_body_lines()[0].contains(GameState.district_name), "body names the district")
	check_eq(modal.get_body_lines()[4], "Scenario: sandbox", "without a service the body says sandbox")
	check_true(modal.get_panel().visible, "modal panel is visible")
	check_true(modal.get_panel().is_blur_active() == false, "modal falls back without a chain")

	var actions := modal.get_action_buttons()
	check_eq(actions.size(), 1, "one close action")
	check_eq(
		(actions[0] as Button).theme_type_variation,
		&"PrimaryButton",
		"the primary action uses the ink variation"
	)
	var primary_style := (actions[0] as Button).get_theme_stylebox("normal") as StyleBoxFlat
	check_true(
		primary_style != null and primary_style.bg_color == Tokens.INK_900,
		"the primary action is ink-filled, per the mock"
	)
	(actions[0] as Button).pressed.emit()
	check_false(modal.is_open(), "the action closes the modal")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "play state restored")

	GameState.play_state = GameState.PlayState.PAUSED
	hud.get_view_panel().get_district_button().pressed.emit()
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "paused becomes modal")
	modal.close()
	check_eq(GameState.play_state, GameState.PlayState.PAUSED, "paused is restored, not forced to playing")
	GameState.play_state = GameState.PlayState.PLAYING

	hud.get_view_panel().get_district_button().pressed.emit()
	check_false(modal.open(&"second", "Second", [], []), "one modal at a time")
	var shade := modal.get_node_or_null("Shade") as ColorRect
	check_true(shade != null and shade.visible, "the shade is up behind the panel")
	if shade != null:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = Vector2(8, 8)
		shade.gui_input.emit(click)
	check_false(modal.is_open(), "clicking the shade closes the modal")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "shade close restores play state")

	hud.get_view_panel().get_district_button().pressed.emit()
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	modal._unhandled_input(escape)
	check_false(modal.is_open(), "Escape closes the modal")
	check_eq(GameState.play_state, GameState.PlayState.PLAYING, "Escape restores play state")

	check_true(modal.open(&"second", "Second", [], []), "a second modal can open after the first")
	check_eq(_collect_of_type(hud, "ModalHost").size(), 1, "there is exactly one modal host")
	modal.close()
	_free_hud()


## CR-044: with a scenario service present the overview names the scenario and shows
## every objective's progress, instead of the sandbox line.
func test_overview_names_the_scenario_and_its_objectives() -> void:
	_reset_core()
	ServiceLocator.unregister(&"scenarios")
	var service := FakeScenarioService.new()
	ServiceLocator.register(&"scenarios", service)
	var hud := _make_hud()
	if hud == null:
		ServiceLocator.unregister(&"scenarios", service)
		return
	hud.get_view_panel().get_district_button().pressed.emit()
	var body := hud.get_modal_host().get_body_lines()
	hud.get_modal_host().close()
	# A registered service with no scenario running is sandbox, the same word the
	# scenario panel uses.
	service.active = false
	hud.get_view_panel().get_district_button().pressed.emit()
	var sandbox_body := hud.get_modal_host().get_body_lines()
	hud.get_modal_host().close()
	ServiceLocator.unregister(&"scenarios", service)
	_free_hud()
	check_eq(sandbox_body.size(), 5, "four district rows plus the sandbox line")
	check_eq(sandbox_body[4], "Scenario: sandbox", "a service with no scenario says sandbox, not none")
	check_eq(body.size(), 8, "four district rows plus the scenario, the count and two objectives")
	if body.size() != 8:
		return
	check_eq(body[4], "Scenario: Riverside Renewal", "the active scenario is named")
	check_eq(body[5], "Goals: 1 / 2 complete", "the progress count is shown")
	check_eq(body[6], "  Plant 12 trees - 50%", "an unfinished objective shows its progress")
	check_eq(body[7], "  Open the park - 100% (done)", "a finished objective is marked")


func test_config_row_opens_the_shared_sheet() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	# HUD v2 (HV2.1): Community > Rules holds the policy rows; Finances moved to the
	# Money panel's Budget button.
	hud.get_flyout().open_with(&"community")
	hud.get_flyout().set_tree(FlyoutContent.tree_for(&"community", {"community_count": 1, "parcel_count": 1}))
	check_true(hud.get_flyout().select_tab(&"rules"), "Community has Rules")
	check_true(hud.get_flyout().select_tab(&"district"), "the policy rows are under District")
	var rows := _collect_of_type(hud.get_flyout(), "ConfigRow")
	check_eq(rows.size(), 2, "Rules has two config rows")
	if rows.is_empty():
		_free_hud()
		return
	var row := rows[0] as ConfigRow
	check_eq(row.get_title_text(), "Local laws", "row title")
	row.pressed.emit()
	var modal := hud.get_modal_host()
	check_true(modal.is_open(), "config row opens the shared sheet")
	check_eq(modal.get_modal_id(), &"config_sheet", "one sheet for every feature")
	check_eq(modal.get_title_text(), "Local laws", "sheet keeps the row title")
	check_eq(GameState.play_state, GameState.PlayState.MODAL, "the sheet owns play state")
	(modal.get_action_buttons()[0] as Button).pressed.emit()
	check_false(modal.is_open(), "done closes the sheet")
	_free_hud()


func test_undo_redo_buttons_follow_the_stack() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var bar := hud.get_tool_strip()
	check_true(bar.get_undo_button().disabled, "undo starts disabled on an empty stack")
	check_true(bar.get_redo_button().disabled, "redo starts disabled")

	var command := CounterCommand.new()
	check_true(CommandStack.commit(command), "command commits")
	check_false(bar.get_undo_button().disabled, "stack_changed enables undo")
	check_true(bar.get_redo_button().disabled, "redo stays disabled")

	bar.get_undo_button().pressed.emit()
	check_eq(CommandStack.get_undo_count(), 0, "undo pops the command")
	check_eq(command.value, 0, "command was undone")
	check_true(bar.get_undo_button().disabled, "undo disables again")
	check_false(bar.get_redo_button().disabled, "redo enables")

	bar.get_redo_button().pressed.emit()
	check_eq(CommandStack.get_undo_count(), 1, "redo pushes the command back")
	check_eq(command.value, 1, "command re-executed")
	check_false(bar.get_undo_button().disabled, "undo enables after a redo")

	CommandStack.clear()
	check_true(bar.get_undo_button().disabled, "clear disables undo")
	check_true(bar.get_redo_button().disabled, "clear disables redo")
	_free_hud()


func test_toasts_cap_at_three_and_expire() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var stack := hud.get_toast_stack()
	check_eq(stack.get_toast_count(), 0, "no toasts at start")

	EventBus.toast.emit(0, "one")
	EventBus.toast.emit(1, "two")
	EventBus.toast.emit(2, "three")
	check_eq(stack.get_toast_count(), 3, "three fit")
	EventBus.toast.emit(2, "four")
	check_eq(stack.get_toast_count(), 3, "the stack caps at three")
	check_eq(stack.get_messages(), ["two", "three", "four"], "the oldest non-sticky toast is dropped")
	check_true(stack.size.y > 0.0, "the stack grows with its column")

	var cards := stack.get_cards()
	check_eq(cards[0].get_tone_color(), Tokens.GOLD_500, "severity 1 is the warn tone")
	check_eq(cards[1].get_tone_color(), Tokens.RED_500, "severity 2 is the error tone")
	check_eq(cards[2].get_tone_color(), Tokens.RED_500, "a higher severity clamps to error")
	check_eq(cards[0].get_tone_icon(), &"ti-traffic-cone", "warn icon")
	check_eq(cards[1].get_tone_icon(), &"ti-x", "error icon")

	# UX1.3 lifetimes: info 5 s, warning 8 s, error sticky until dismissed.
	stack.advance_time(7.9)
	check_eq(stack.get_toast_count(), 3, "the warning and sticky errors outlive four seconds")
	stack.advance_time(0.2)
	check_eq(stack.get_toast_count(), 2, "the warning expires at eight seconds")
	check_eq(stack.get_messages(), ["three", "four"], "sticky errors stay until dismissed")

	stack.push_toast(0, "info")
	check_eq(stack.get_cards()[2].get_tone_color(), Tokens.BLUE_500, "info tone")
	stack._process(5.1)
	check_eq(stack.get_messages(), ["three", "four"], "_process expires the info card in real time")
	stack.clear()
	check_eq(stack.get_toast_count(), 0, "clear empties the stack")
	check_almost(stack.get_column().size.y, 0.0, 0.01, "the card column collapses when empty")

	stack.push_toast(0, "placement")
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(
		stack.position.x + stack.size.x,
		1280.0 - HUDRoot.EDGE,
		1.0,
		"toasts sit against the right edge"
	)
	check_almost(
		stack.position.y + stack.size.y,
		720.0 - BottomBar.HEIGHT - Tokens.TOAST_GAP,
		1.0,
		"toasts rise from just above the bottom panel"
	)
	_free_hud()


func test_flyout_search_filters_and_shows_the_empty_state() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var flyout := hud.get_flyout()
	flyout.open_with(&"build")
	# HUD v2 (HV2.1): Build > Props, with a lot in place so Build is open.
	flyout.set_tree(FlyoutContent.tree_for(&"build", {"community_count": 1, "parcel_count": 1}))
	check_true(flyout.select_tab(&"props"), "Build has Props")
	var all_rows := flyout.get_row_count()
	check_true(all_rows >= 2, "Props has several tiles")
	check_eq(flyout.get_visible_row_count(), all_rows, "all rows visible")

	var field := flyout.get_search_field()
	check_true(field != null, "drawer has a search field")
	if field == null:
		_free_hud()
		return
	var edit := field.get_line_edit()
	edit.text = "bench"
	edit.text_changed.emit("bench")
	field.flush()
	check_eq(flyout.get_visible_row_count(), 1, "search keeps only the matching tile")
	check_false(flyout.is_empty_state_visible(), "no empty state while something matches")

	edit.text = "zzz"
	edit.text_changed.emit("zzz")
	field.flush()
	check_eq(flyout.get_visible_row_count(), 0, "nothing matches zzz")
	check_true(flyout.is_empty_state_visible(), "empty state is shown")
	check_eq(flyout.get_empty_text(), "No tools match “zzz”", "mock empty-state copy")

	flyout.clear_search()
	check_eq(flyout.get_visible_row_count(), all_rows, "clearing the search restores every row")
	check_false(flyout.is_empty_state_visible(), "empty state hides again")

	flyout.set_tabs([{"id": &"blank", "label": "Blank", "rows": []}])
	check_true(flyout.is_empty_state_visible(), "a tab with no rows shows an empty state")
	check_eq(flyout.get_empty_text(), "Nothing here yet", "empty tab copy")
	_free_hud()


func test_grid_controls_wire_to_grid_manager() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var bar := hud.get_tool_strip()
	var grid_button := bar.get_grid_button()
	check_true(grid_button.button_pressed, "grid toggle mirrors GridManager")
	check_eq(bar.get_increment_button().text, "1 m", "increment label starts at 1 m")

	grid_button.button_pressed = false
	check_false(GridManager.grid_enabled, "the toggle disables snapping")
	check_false(grid_button.button_pressed, "the button stays in sync")
	grid_button.button_pressed = true
	check_true(GridManager.grid_enabled, "the toggle re-enables snapping")

	bar.get_increment_button().pressed.emit()
	var popover := hud.get_increment_popover()
	check_true(popover.is_open(), "the increment button opens the popover")
	check_eq(popover.get_buttons().size(), 5, "five legal increments")
	popover.select(0.5)
	check_eq(GridManager.snap_increment, 0.5, "0.5 m applied through GridManager")
	check_false(popover.is_open(), "the popover closes on choose")
	check_eq(bar.get_increment_button().text, "0.5 m", "the label follows GridManager")

	check_eq(GridIncrementPopover.increment_label(0.25), "0.25 m", "quarter metre label")
	check_eq(GridIncrementPopover.increment_label(2.0), "2 m", "whole metre label")
	check_eq(GridIncrementPopover.increment_label(5.0), "5 m", "five metre label")

	bar.get_increment_button().pressed.emit()
	bar.get_increment_button().pressed.emit()
	check_false(popover.is_open(), "the trigger toggles the popover closed")

	bar.get_increment_button().pressed.emit()
	var blocker := hud.get_popover_blocker()
	check_true(blocker != null, "the popover has a click-catcher")
	if blocker != null:
		check_true(blocker.visible, "the click-catcher covers the world while open")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = Vector2(640, 200)
		blocker.gui_input.emit(click)
		check_false(popover.is_open(), "clicking outside the popover dismisses it")
		check_false(blocker.visible, "the click-catcher goes away with the popover")

		bar.get_increment_button().pressed.emit()
		check_true(popover.is_open(), "the popover reopens")
		check_lt(
			float(blocker.get_index()),
			float(popover.get_index()),
			"the click-catcher draws below the popover, so options stay clickable"
		)
		check_false(blocker.is_ancestor_of(popover), "the popover is not inside the click-catcher")

		hud.get_mode_switcher().activate(GameState.Mode.BUILD)
		check_false(popover.is_open(), "switching mode dismisses the popover")
		check_false(blocker.visible, "and its click-catcher")
	GridManager.reset()
	_free_hud()


func test_vitals_follow_money_clock_and_speed() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var vitals := hud.get_vitals()
	var money := hud.get_money_panel()
	check_eq(vitals.get_meters().size(), 5, "five pip meters")
	check_eq(
		money.get_treasury_text(),
		HudFormat.format_money_whole(EconomyManager.get_balance_cents()),
		"treasury reads EconomyManager"
	)

	EconomyManager.set_balance_cents(1_316_652_250)
	check_eq(money.get_treasury_text(), "§ 13,166,522", "funds_changed updates the treasury, whole units")

	EconomyManager.set_hourly_cashflow(2_815_000)
	EventBus.funds_changed.emit(EconomyManager.get_balance_cents(), 0)
	check_eq(money.get_delta_text(), "+20,268,000/mo", "hourly cashflow projects over a 30-day month")
	EconomyManager.set_hourly_cashflow(-100_000)
	EventBus.funds_changed.emit(EconomyManager.get_balance_cents(), 0)
	check_eq(money.get_delta_text(), "−720,000/mo", "negative delta keeps U+2212")

	check_eq(money.get_date_text(), "Jan 1, Year 1", "date from GameClock")
	check_eq(money.get_time_text(), "Day 1 · 00:00", "time from GameClock")
	EventBus.hour_changed.emit(13, 4, 3, 2)
	check_eq(money.get_date_text(), "Mar 4, Year 2", "hour_changed updates the date")
	check_eq(money.get_time_text(), "Day 424 · 13:00", "hour_changed updates the absolute day")

	var mini_map := hud.get_mini_map()
	check_eq(hud.get_view_panel().get_view_buttons().size(), 4, "four view controls in the view panel")
	check_eq(money.get_speed_button().text, "1×", "speed label starts at 1x")
	GameClock.set_speed(2)
	check_eq(money.get_speed_button().text, "2×", "speed_changed updates the label")
	GameClock.set_speed(0)
	check_eq(money.get_speed_button().text, "0×", "paused reads 0x")
	check_eq(money.get_play_button().tooltip_text, "Play (Space)", "paused shows the play glyph")
	GameClock.set_speed(1)
	check_eq(money.get_play_button().tooltip_text, "Pause (Space)", "playing shows pause")
	check_true(money.get_play_button().get_icon_rect().texture != null, "play button has an icon")
	var play_style := money.get_play_button().get_theme_stylebox("normal") as StyleBoxFlat
	check_true(play_style != null, "play button has a fill style")
	if play_style != null:
		check_eq(play_style.bg_color, Tokens.INK_900, "play button is filled ink, per the mock")

	vitals.set_vitals([1.0, 0.0, 0.5, 0.0, 1.0])
	vitals.advance_meters(0.5)
	check_eq(vitals.get_meters()[0].filled_pips(), 8, "set_vitals fills the first meter")
	check_eq(vitals.get_meters()[1].filled_pips(), 0, "set_vitals empties the second meter")
	check_almost(vitals.get_meters()[2].value, 0.5, 0.0001, "set_vitals keeps fractions")

	check_eq(
		mini_map.get_view().custom_minimum_size,
		Vector2(Tokens.MAP_SIZE, Tokens.MAP_SIZE),
		"the minimap keeps its one size"
	)
	var speed_before := GameClock.get_speed_index()
	money.get_speed_button().pressed.emit()
	check_ne(GameClock.get_speed_index(), speed_before, "the speed button cycles GameClock")
	_free_hud()


func test_every_glass_panel_draws_without_a_blur_texture() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.get_toast_stack().push_toast(1, "glass")
	var panels := _collect_of_type(hud, "GlassPanel")
	check_true(panels.size() >= 6, "every chrome surface is glass (chip, bars, drawer, modal, toast)")
	for panel in panels:
		var glass := panel as GlassPanel
		check_false(glass.is_blur_active(), "%s falls back without a chain" % glass.name)
		var material := glass.get_glass_material()
		check_true(material != null, "%s has a shader material" % glass.name)
		if material != null:
			check_eq(
				float(material.get_shader_parameter("blur_amount")),
				0.0,
				"%s draws the flat pearl fallback" % glass.name
			)
		check_true(glass.get_fill_rect() != null, "%s keeps its fill rect" % glass.name)

	var chip := hud.get_view_panel()
	var radii: Vector4 = chip.get_glass_material().get_shader_parameter("corner_radii")
	check_almost(radii.x, 0.0, 0.001, "docked view panel's top-left corner is square in the shader")
	check_almost(
		radii.z, minf(float(Tokens.DOCK_RADIUS), chip.size.y * 0.5), 0.51,
		"inward radius reaches the shader, clamped to half the panel height"
	)
	_free_hud()


func test_gaps_between_panels_let_the_pointer_through() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.layout_for_size(Vector2(1280, 720))
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the root never blocks the camera")

	var gap := Vector2(640, 200)
	for panel in [
		hud.get_view_panel(),
		hud.get_tool_strip(),
		hud.get_money_panel(),
		hud.get_status_panel(),
		hud.get_flyout(),
		hud.get_bottom_bar(),
		hud.get_toast_stack(),
		hud.get_increment_popover(),
	]:
		var control := panel as Control
		check_false(
			control.visible and Rect2(control.position, control.size).has_point(gap),
			"%s leaves the gap at %s open" % [control.name, gap]
		)
	check_false(hud.get_modal_host().is_open(), "no modal is blocking the world")
	_free_hud()


class UndoProbe extends EditorCommand:
	var value := 0

	func _init() -> void:
		super(&"probe", 0)

	func execute() -> bool:
		value += 1
		return true

	func undo() -> bool:
		value -= 1
		return true


func test_ctrl_z_reaches_the_command_stack() -> void:
	_reset_core()
	CommandStack.clear()
	var hud := _make_hud()
	if hud == null:
		return
	var undo_event := InputEventAction.new()
	undo_event.action = &"undo"
	undo_event.pressed = true
	hud._unhandled_input(undo_event)
	check_false(CommandStack.can_undo(), "Ctrl+Z on an empty stack is a visible no-op")

	var probe := UndoProbe.new()
	check_true(CommandStack.commit(probe), "probe committed")
	check_eq(probe.value, 1, "probe ran once")
	hud._unhandled_input(undo_event)
	check_eq(probe.value, 0, "Ctrl+Z undoes the committed command")
	check_false(CommandStack.can_undo(), "the stack is empty again")
	check_true(CommandStack.can_redo(), "undo feeds the redo stack")

	var redo_event := InputEventAction.new()
	redo_event.action = &"redo"
	redo_event.pressed = true
	hud._unhandled_input(redo_event)
	check_eq(probe.value, 1, "Ctrl+Shift+Z redoes it")

	var field := LineEdit.new()
	hud.add_child(field)
	field.grab_focus()
	hud._unhandled_input(undo_event)
	check_eq(probe.value, 1, "Ctrl+Z while typing stays with the field")
	field.release_focus()
	field.queue_free()
	CommandStack.clear()
	_free_hud()


class ArmedTool extends ToolBase:
	var armed := true

	func is_armed() -> bool:
		return armed


func _key(ctrl: bool, shift: bool, keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.shift_pressed = shift
	event.pressed = true
	return event


func test_real_shortcut_keys_undo_and_redo() -> void:
	# Real key events, not InputEventAction: Godot's loose action match lets
	# Ctrl+Shift+Z satisfy "undo" too, which is exactly what this guards.
	_reset_core()
	CommandStack.clear()
	var hud := _make_hud()
	if hud == null:
		return
	var probe := UndoProbe.new()
	check_true(CommandStack.commit(probe), "probe committed")

	hud._unhandled_input(_key(true, false, KEY_Z))
	check_eq(probe.value, 0, "Ctrl+Z undoes")
	hud._unhandled_input(_key(true, true, KEY_Z))
	check_eq(probe.value, 1, "Ctrl+Shift+Z redoes, not undoes")
	check_true(CommandStack.can_undo(), "redo put the command back on the undo stack")
	check_false(CommandStack.can_redo(), "redo stack is empty after the redo")
	hud._unhandled_input(_key(true, false, KEY_Z))
	hud._unhandled_input(_key(true, false, KEY_Y))
	check_eq(probe.value, 1, "Ctrl+Y redoes")
	hud._unhandled_input(_key(false, false, KEY_Z))
	check_eq(probe.value, 1, "plain Z does nothing")
	CommandStack.clear()
	_free_hud()


func test_undo_redo_ignored_while_a_stroke_is_armed() -> void:
	_reset_core()
	CommandStack.clear()
	var hud := _make_hud()
	if hud == null:
		return
	var probe := UndoProbe.new()
	check_true(CommandStack.commit(probe), "probe committed")
	var tool := ArmedTool.new()
	tool.tool_id = &"armed_probe"
	check_true(ToolService.activate_tool(tool), "armed tool active")
	check_true(hud.is_stroke_armed(), "HUD sees the armed stroke")

	hud._unhandled_input(_key(true, false, KEY_Z))
	check_eq(probe.value, 1, "Ctrl+Z mid-stroke is a no-op")
	var bar := hud.get_tool_strip()
	bar.get_undo_button().pressed.emit()
	check_eq(probe.value, 1, "the undo button mid-stroke is a no-op")

	tool.armed = false
	hud._unhandled_input(_key(true, false, KEY_Z))
	check_eq(probe.value, 0, "Ctrl+Z works once the stroke ends")
	tool.armed = true
	hud._unhandled_input(_key(true, true, KEY_Z))
	check_eq(probe.value, 0, "Ctrl+Shift+Z mid-stroke is a no-op")
	bar.get_redo_button().pressed.emit()
	check_eq(probe.value, 0, "the redo button mid-stroke is a no-op")

	ToolService.deactivate()
	tool.free()
	CommandStack.clear()
	_free_hud()


func test_drawer_uses_the_mock_transition() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	hud.layout_for_size(Vector2(1280, 720))
	var flyout := hud.get_flyout()
	flyout.close()
	flyout.finish_transition()
	check_false(flyout.visible, "closed before the open test")
	var target := flyout.get_target_position()

	flyout.open_with(&"build")
	check_true(flyout.visible, "open draws on the first frame")
	check_almost(flyout.modulate.a, 0.0, 0.001, "open starts transparent")
	check_almost(flyout.position.y, target.y + 10.0, 0.001, "open starts 10 px low, per skill 07")
	flyout.advance_transition(Tokens.TRANSITION_FLYOUT * 0.5)
	check_true(
		flyout.modulate.a > 0.01 and flyout.modulate.a < 0.99,
		"half the transition is partway faded"
	)
	flyout.advance_transition(Tokens.TRANSITION_FLYOUT)
	check_almost(flyout.modulate.a, 1.0, 0.001, "open settles opaque without a jump-to-end")
	check_almost(flyout.position.y, target.y, 0.001, "open settles on the layout slot")
	check_true(flyout.visible, "open stays visible")

	flyout.close()
	check_false(flyout.is_open(), "close flips the logical state at once")
	check_true(flyout.visible, "close keeps the panel for the fade")
	flyout.advance_transition(Tokens.TRANSITION_FLYOUT * 0.5)
	check_true(flyout.modulate.a > 0.01 and flyout.modulate.a < 0.99, "close fades out")
	flyout.advance_transition(Tokens.TRANSITION_FLYOUT)
	check_false(flyout.visible, "the transition itself hides the drawer")
	check_almost(flyout.modulate.a, 1.0, 0.001, "alpha resets for the next open")
	_free_hud()


func test_icon_slots_never_draw_the_raw_48_px_svg() -> void:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var tile := ToolTile.new()
	root.add_child(tile)
	tile.setup(&"park", "Park", &"ti-trees")
	var tile_icon := tile.get_child(0) as TextureRect
	check_true(tile_icon != null, "tile icon exists")
	if tile_icon != null:
		check_eq(tile_icon.size, Vector2(Tokens.ROW_TILE_ICON, Tokens.ROW_TILE_ICON), "tile glyph fits its 16 px slot")

	var button := IconButton.new()
	root.add_child(button)
	button.setup(&"ti-zoom-in", "Zoom in", 16.0)
	check_eq(button.get_icon_rect().size, Vector2(16, 16), "icon button glyph fits its slot")

	var field := SearchField.new()
	root.add_child(field)
	var field_icon := field.get_child(1) as TextureRect
	check_true(field_icon != null, "search icon exists")
	if field_icon != null:
		check_eq(field_icon.size, Vector2(14, 14), "search glyph fits its 14 px slot")
	tile.free()
	button.free()
	field.free()


func test_main_installs_the_hud_root() -> void:
	_reset_core()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main loads")
	if packed == null:
		return
	var main := packed.instantiate() as Control
	root.add_child(main)
	var hud_layer := main.get_node_or_null("%HUD") as CanvasLayer
	check_true(hud_layer != null, "Main keeps the HUD CanvasLayer")
	var hud: HUDRoot = null
	if hud_layer != null:
		hud = hud_layer.get_node_or_null("HUDRoot") as HUDRoot
	check_true(hud != null, "Main installs ui/HUDRoot.tscn")
	if hud != null:
		check_true(hud.get_flyout().visible, "installed HUD opens the active-mode drawer")
		check_eq(_count_flyouts(main), 1, "Main carries exactly one drawer")
	main.free()


func test_ui_layer_has_no_system_imports() -> void:
	var scripts: Array[String] = []
	_collect_scripts("res://ui", scripts)
	check_true(scripts.size() >= 20, "the ui scan finds the chrome")
	for path in scripts:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var text := file.get_as_text()
		file.close()
		check_false(text.contains("res://systems/"), "%s imports a system" % path)
		check_false(text.contains("res://data/"), "%s imports a data resource" % path)


# --- helpers ----------------------------------------------------------------

func _reset_core() -> void:
	_free_hud()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.set_population(0)
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	check_true(hud != null, "HUDRoot.tscn has the HUDRoot script")
	if hud == null:
		return null
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null


func _count_flyouts(root: Node) -> int:
	return _collect_of_type(root, "FlyoutDrawer").size()


func _collect_of_type(root: Node, type_name: String) -> Array:
	var found: Array = []
	for child in root.get_children():
		if _matches_type(child, type_name):
			found.append(child)
		found.append_array(_collect_of_type(child, type_name))
	return found


## is_class() is enough for native types but not guaranteed for script classes, so
## walk the script chain by global name as well.
func _matches_type(node: Node, type_name: String) -> bool:
	if node.is_class(type_name):
		return true
	var script := node.get_script() as Script
	while script != null:
		if String(script.get_global_name()) == type_name:
			return true
		script = script.get_base_script()
	return false


func _collect_scripts(directory_path: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			out.append(directory_path.path_join(file_name))
	for subdirectory in directory.get_directories():
		_collect_scripts(directory_path.path_join(subdirectory), out)
