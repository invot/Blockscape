extends "res://tests/TestCase.gd"
## HUD v2 HV1.1: the screen regions of docs/hud-v2/PROPOSAL.md §1 and §8.2.
## ViewPanel top-left, ToolStrip top-centre, MoneyPanel top-right, toasts on the right
## edge, and the bottom panel: map + mode column (left), catalog area (middle), vital
## meters (right). Every region docks to its corner at three sizes without overlapping.

const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]

var _hud: HUDRoot = null


class FakeScenarioDef:
	extends RefCounted
	var id := &"riverside"
	var name := "Riverside Renewal"
	var stub := false


class FakeScenarioService:
	extends RefCounted
	var active := false

	func get_active_def() -> Object:
		return FakeScenarioDef.new() if active else null

	func get_objective_count() -> int:
		return 1

	func get_completed_count() -> int:
		return 0

	func get_objective_rows() -> Array:
		return [{"label": "Plant 12 trees", "progress": 0.5, "completed": false}]

	func is_scenario_complete() -> bool:
		return false


class FakeCommunity:
	extends RefCounted

	func get_inspect_kind() -> StringName:
		return &"community"

	func get_inspect_title() -> String:
		return "Maple Court"


func test_regions_dock_to_their_corners_without_overlapping() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	for viewport in SIZES:
		hud.size = viewport
		hud.layout_for_size(viewport)
		var view := hud.get_view_panel()
		var strip := hud.get_tool_strip()
		var money := hud.get_money_panel()
		var left := hud.get_bottom_bar()
		var status := hud.get_status_panel()
		var catalog := hud.get_catalog_rect()
		var checklist := hud.get_start_checklist()
		check_eq(view.position, Vector2.ZERO, "view panel top-left at %s" % viewport)
		check_almost(money.position.x + money.size.x, viewport.x, 0.5, "money panel top-right at %s" % viewport)
		check_almost(money.position.y, 0.0, 0.5, "money panel on the top edge at %s" % viewport)
		check_almost(
			strip.position.x + strip.size.x * 0.5, viewport.x * 0.5, 1.0,
			"tool strip centred at %s" % viewport
		)
		check_almost(left.position.x, 0.0, 0.5, "map block on the left edge at %s" % viewport)
		check_almost(left.position.y + left.size.y, viewport.y, 0.5, "map block on the bottom edge at %s" % viewport)
		check_almost(left.size.y, float(Tokens.BOTTOM_PANEL_H), 0.5, "the bottom panel is one height at %s" % viewport)
		check_almost(status.position.x + status.size.x, viewport.x, 0.5, "status block on the right edge at %s" % viewport)
		check_almost(status.size.y, float(Tokens.BOTTOM_PANEL_H), 0.5, "status block is the same height at %s" % viewport)
		check_almost(catalog.position.x, left.size.x, 0.5, "catalog area starts at the map block at %s" % viewport)
		check_almost(catalog.end.x, status.position.x, 0.5, "catalog area ends at the status block at %s" % viewport)
		check_almost(catalog.size.y, float(Tokens.BOTTOM_PANEL_H), 0.5, "catalog area is the panel height at %s" % viewport)
		check_true(catalog.size.x > 300.0, "the catalog area has room at %s" % viewport)
		# UX3.1: the start checklist docks left under the view panel (and under any
		# panel the scenario HUD draws in that corner), above the catalog.
		var check_rect := Rect2(checklist.position, checklist.size)
		var dock_y := view.position.y + view.size.y
		var scenario_hud := hud.get_scenario_hud()
		if scenario_hud != null and scenario_hud.visible:
			var corner_panel := scenario_hud.get_node_or_null("ScenarioPanel") as Control
			if corner_panel != null and corner_panel.is_visible_in_tree():
				dock_y = maxf(dock_y, corner_panel.position.y + corner_panel.size.y)
		check_almost(check_rect.position.x, 0.0, 0.5, "checklist on the left edge at %s" % viewport)
		check_almost(check_rect.position.y, dock_y + HUDRoot.EDGE, 0.5,
			"checklist under the view panel at %s" % viewport)
		check_true(check_rect.size.x > 0.0 and check_rect.size.y > 0.0, "checklist has a size at %s" % viewport)
		check_true(check_rect.end.y <= catalog.position.y + 0.5, "checklist stays above the catalog at %s" % viewport)
		var rects := {
			"view": Rect2(view.position, view.size),
			"strip": Rect2(strip.position, strip.size),
			"money": Rect2(money.position, money.size),
			"left": Rect2(left.position, left.size),
			"status": Rect2(status.position, status.size),
			"checklist": check_rect,
		}
		var names: Array = rects.keys()
		for i in names.size():
			for j in range(i + 1, names.size()):
				var a: Rect2 = rects[names[i]]
				var b: Rect2 = rects[names[j]]
				check_false(
					a.grow(-0.5).intersects(b.grow(-0.5)),
					"%s and %s do not overlap at %s" % [names[i], names[j], viewport]
				)
	_free_hud()


func test_four_mode_buttons_in_mode_order_without_data() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var switcher := hud.get_mode_switcher()
	check_eq(switcher.columns, 2, "four modes in a two-by-two grid")
	check_true(Tokens.BOTTOM_PANEL_H <= 104, "dock leaves more space to build")
	for button in switcher.get_buttons():
		check_true(button.custom_minimum_size.x >= 44 and button.custom_minimum_size.y >= 44, "comfortable mode target")
	var labels: Array[String] = []
	var modes: Array[int] = []
	for button in switcher.get_buttons():
		labels.append(button.get_label_text())
		modes.append(button.mode)
	check_eq(labels, ["Terrain", "Build", "Community", "Settings"], "four labelled modes")
	check_eq(modes, Array(GameState.MODE_ORDER), "in GameState.MODE_ORDER")
	check_true(switcher.get_button(GameState.Mode.DATA) == null, "no Data button")
	var map := hud.get_mini_map()
	check_eq(map.get_view().custom_minimum_size, Vector2(Tokens.MAP_SIZE, Tokens.MAP_SIZE), "map is 140 x 140")
	# One HBox row: the map first, the column after it (the row sorts on the next frame
	# headless, so the order is the contract, not a pixel read).
	check_eq(switcher.get_parent(), map.get_parent(), "map and modes share the block's row")
	check_true(switcher.get_index() > map.get_index(), "the mode column sits right of the map")
	switcher.activate(GameState.Mode.LANDSCAPE)
	check_eq(GameState.mode, GameState.Mode.LANDSCAPE, "the Terrain button selects the landscape mode")
	check_true(switcher.get_button(GameState.Mode.LANDSCAPE).active, "and lights itself")
	_free_hud()


func test_money_panel_shows_whole_units_and_the_pending_line() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var money := hud.get_money_panel()
	EconomyManager.set_balance_cents(1_234_567_89)
	check_eq(money.get_treasury_text(), "§ 1,234,567", "the treasury drops the cents")
	check_false(money.get_treasury_text().contains("."), "no cents in the bar")
	check_eq(HudFormat.format_money_whole(-250), "-§ 2", "negative whole units keep the sign")
	check_eq(HudFormat.format_money_whole(-50), "§ 0", "less than one unit is zero")
	check_eq(money.get_pending_text(), "", "no pending line at start")
	check_false(money.is_pending_visible(), "and it is hidden")
	money.set_pending(1_240_050, "Community")
	check_eq(money.get_pending_text(), "Pending −§ 12,400 · Community", "a quote shows as pending, whole units")
	check_true(money.is_pending_visible(), "the pending line is shown")
	money.clear_pending()
	check_eq(money.get_pending_text(), "", "clear_pending empties it")
	check_false(money.is_pending_visible(), "and hides it")

	var seen: Array[StringName] = []
	var listener := func(id: StringName, _target: Object) -> void: seen.append(id)
	EventBus.action_requested.connect(listener)
	var direct: Array[StringName] = []
	money.action_requested.connect(func(id: StringName) -> void: direct.append(id))
	money.get_treasury_button().pressed.emit()
	EventBus.action_requested.disconnect(listener)
	check_eq(direct, [&"launch:economy_report"], "the treasury click sends launch:economy_report")
	check_true(seen.has(&"economy_report"), "and the HUD forwards the report action")
	_free_hud()


func test_play_pause_and_speed_reach_game_clock() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var money := hud.get_money_panel()
	GameClock.set_speed(1)
	money.get_play_button().pressed.emit()
	check_eq(GameClock.get_speed_index(), 0, "play/pause pauses")
	check_eq(money.get_speed_button().text, "0×", "and the label follows")
	money.get_play_button().pressed.emit()
	check_eq(GameClock.get_speed_index(), 1, "play/pause resumes")
	money.get_speed_button().pressed.emit()
	check_eq(GameClock.get_speed_index(), 2, "the speed button cycles")
	GameClock.set_speed(1)
	_free_hud()


func test_tool_strip_sends_tools_and_drives_history_and_grid() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var strip := hud.get_tool_strip()
	var seen: Array[StringName] = []
	var listener := func(id: StringName, _target: Object) -> void: seen.append(id)
	EventBus.action_requested.connect(listener)
	for id: StringName in [&"select", &"eyedropper", &"demolish"]:
		strip.activate_tool(id)
	EventBus.action_requested.disconnect(listener)
	check_eq(seen, [&"tool:select", &"tool:eyedropper", &"tool:demolish"], "the three tool actions")
	EventBus.tool_activated.emit(&"demolish")
	check_eq(strip.get_active_tool_id(), &"demolish", "tool_activated lights the button")
	check_true(strip.get_tool_button(&"demolish").button_pressed, "the Bulldoze button is pressed")
	check_false(strip.get_tool_button(&"select").button_pressed, "the others are not")
	EventBus.tool_deactivated.emit(&"demolish")
	check_false(strip.get_tool_button(&"demolish").button_pressed, "tool_deactivated clears it")
	check_eq(strip.get_tool_button(&"eyedropper").tooltip_text, "Sample", "Sample is labelled")
	check_eq(strip.get_tool_button(&"demolish").tooltip_text, "Bulldoze", "Bulldoze is labelled")

	check_true(strip.get_undo_button().disabled, "undo starts disabled")
	strip.get_grid_button().button_pressed = false
	check_false(GridManager.grid_enabled, "the grid toggle drives GridManager")
	strip.get_grid_button().button_pressed = true
	strip.get_increment_button().pressed.emit()
	check_true(hud.get_increment_popover().is_open(), "the increment button opens the popover")
	hud.get_increment_popover().select(2.0)
	check_eq(GridManager.snap_increment, 2.0, "the popover sets the increment")
	GridManager.reset()
	_free_hud()


func test_overlay_dropdown_opens_the_picker_under_the_view_panel() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var view := hud.get_view_panel()
	var picker := hud.get_overlay_picker()
	check_false(picker.visible, "the picker starts hidden")
	check_true(view.get_overlay_button().text.begins_with(ViewPanel.NO_OVERLAY), "the dropdown says No overlay")
	view.get_overlay_button().button_pressed = true
	check_true(picker.visible, "the dropdown opens the picker")
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(picker.position.y, view.size.y, 0.5, "docked under the view panel")
	check_almost(picker.position.x, 0.0, 0.5, "against the left edge")
	view.get_overlay_button().button_pressed = false
	check_false(picker.visible, "and closes it")
	check_eq(view.get_legend_chip(), hud.get_overlay_legend(), "the legend lives in the view panel")
	check_eq(view.get_view_buttons().size(), 4, "zoom in, zoom out, rotate and frame")
	check_eq(view.get_layer_buttons().size(), 2, "the minimap's two layer toggles")
	_free_hud()


func test_breadcrumb_names_the_selected_community() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var view := hud.get_view_panel()
	check_eq(view.get_breadcrumb_text(), GameState.district_name, "the district alone at start")
	var community := FakeCommunity.new()
	EventBus.selection_changed.emit(community)
	check_eq(
		view.get_breadcrumb_text(), "%s › Maple Court" % GameState.district_name,
		"a community selection extends the breadcrumb"
	)
	EventBus.selection_changed.emit(null)
	check_eq(view.get_breadcrumb_text(), GameState.district_name, "clearing the selection shortens it")
	view.get_district_button().pressed.emit()
	check_eq(hud.get_modal_host().get_modal_id(), &"district_overview", "the district name opens the overview")
	hud.get_modal_host().close()
	_free_hud()


func test_toasts_stack_upward_on_the_right_capped_at_three() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var stack := hud.get_toast_stack()
	var viewport := Vector2(1920, 1080)
	EventBus.toast.emit(0, "one")
	hud.layout_for_size(viewport)
	var bottom_one := stack.position.y + stack.size.y
	var top_one := stack.position.y
	EventBus.toast.emit(0, "two")
	EventBus.toast.emit(0, "three")
	EventBus.toast.emit(0, "four")
	hud.layout_for_size(viewport)
	check_eq(stack.get_toast_count(), 3, "capped at three")
	check_almost(stack.size.x, float(Tokens.TOAST_WIDTH), 0.5, "320 wide")
	check_almost(stack.position.x + stack.size.x, viewport.x - HUDRoot.EDGE, 0.5, "against the right edge")
	check_almost(stack.position.y + stack.size.y, bottom_one, 0.5, "the bottom edge stays put")
	check_lt(stack.position.y, top_one, "more toasts grow the stack upward")
	var status := hud.get_status_panel()
	check_true(stack.position.y + stack.size.y <= status.position.y, "toasts end above the status block")
	stack.clear()
	_free_hud()


func test_scenario_card_shows_only_while_a_scenario_runs() -> void:
	_reset_core()
	ServiceLocator.unregister(&"scenarios")
	var service := FakeScenarioService.new()
	ServiceLocator.register(&"scenarios", service)
	var hud := _make_hud()
	if hud == null:
		ServiceLocator.unregister(&"scenarios", service)
		return
	var card := hud.get_scenario_hud()
	check_true(card != null, "the scenario HUD mounts")
	if card != null:
		card.call(&"refresh")
		check_false(bool(card.call(&"is_panel_visible")), "a sandbox district shows no scenario card")
		service.active = true
		card.call(&"refresh")
		check_true(bool(card.call(&"is_panel_visible")), "a running scenario shows the card")
	ServiceLocator.unregister(&"scenarios", service)
	_free_hud()


func test_tool_bar_anchor_follows_the_drawer() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var viewport := Vector2(1600, 900)
	hud.layout_for_size(viewport)
	var flyout := hud.get_flyout()
	flyout.open_with(&"build")
	check_eq(hud.get_tool_bar_anchor(), hud.get_catalog_rect(), "open drawer: the catalog rect")
	flyout.close()
	var anchor := hud.get_tool_bar_anchor()
	check_almost(anchor.position.y, viewport.y - Tokens.BOTTOM_PANEL_H, 0.5, "closed: the bottom panel's top edge")
	check_almost(anchor.size.y, 0.0, 0.01, "as a zero-height line")
	check_almost(anchor.size.x, hud.get_catalog_rect().size.x, 0.5, "across the catalog span")
	_free_hud()


func test_clicks_in_the_gaps_reach_the_world() -> void:
	_reset_core()
	var hud := _make_hud()
	if hud == null:
		return
	var viewport := Vector2(1920, 1080)
	hud.layout_for_size(viewport)
	hud.get_flyout().close()
	hud.get_flyout().finish_transition()
	check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the root never blocks the camera")
	var catalog := hud.get_catalog_rect()
	var points: Array[Vector2] = [
		Vector2(viewport.x * 0.5, viewport.y * 0.5),
		catalog.get_center(),
		Vector2(viewport.x * 0.5, 120.0),
	]
	for point in points:
		check_eq(_blocker_at(hud, point), "", "nothing blocks the world at %s" % point)
	_free_hud()


# --- helpers ------------------------------------------------------------------

## The name of a visible direct child that would stop a click at `point`, or "".
func _blocker_at(hud: HUDRoot, point: Vector2) -> String:
	for child in hud.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		if control.mouse_filter != Control.MOUSE_FILTER_STOP:
			continue
		if Rect2(control.position, control.size).has_point(point):
			return String(control.name)
	return ""


func _reset_core() -> void:
	_free_hud()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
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
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null
