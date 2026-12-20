extends "res://tests/TestCase.gd"
## CP3.5 — planner panels wired to the live session (lane H).
##
## Drives the real host and HUD with a fake session for every step, asserting the
## controls the step owns and the exact intent each one sends. Also proves the
## Community flyout carries the `tool:community_planner` tile, that a burst of 60
## quote-only snapshots never rebuilds the tree or a panel, that a focused text field
## swallows shortcuts, that a refused step option is reported and never retried
## through a second entry point, and that the real HUDRoot hides lane I's
## ToolOptionsBar while the planner is bound and does not keep it hidden after.

var _host: CommunityPlannerHudHost = null


class FakeSession:
	extends RefCounted
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	var option_calls: Array[Dictionary] = []
	var refuse_params := false

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		if action == &"set_param" and refuse_params:
			return false
		match action:
			&"select_step":
				snapshot["step"] = payload.get("step", snapshot.get("step", &"area"))
			&"set_param":
				var key := StringName(str(payload.get("key", payload.get("id", &""))))
				var params: Dictionary = snapshot.get("params", {})
				params[key] = payload.get("value")
				snapshot["params"] = params
			&"select_pattern":
				snapshot["pattern"] = payload.get("pattern", &"")
			&"vary_seed":
				snapshot["seed"] = int(snapshot.get("seed", 1)) + 1
			&"undo", &"redo", &"context_action", &"fix_issue", &"commit", &"request_close":
				pass
			&"confirm_commit":
				snapshot["commit_confirm"] = {}
			&"discard":
				snapshot["active"] = false
			_:
				return false
		planner_state_changed.emit()
		return true

	## Must never be called by the host: one intent, one authoritative result.
	func set_option(id: StringName, value: Variant) -> void:
		option_calls.append({"id": id, "value": value})
		var params: Dictionary = snapshot.get("params", {})
		params[id] = value
		snapshot["params"] = params
		planner_state_changed.emit()


# --- flyout -----------------------------------------------------------------

func test_community_flyout_has_the_plan_community_tile() -> void:
	var context := {
		"zones": [],
		"parcel_count": 0,
		"population": 0,
		"community_count": 1,
		"road_profiles": [],
		"road_segment_count": 0,
		"building_count": 0,
	}
	var tabs := FlyoutContent.tabs_for(&"community", context)
	check_eq(tabs.size(), 3, "Community keeps its three tabs")
	var rows: Array = tabs[1]["rows"] as Array
	var tile: Dictionary = {}
	for row in rows:
		if row is Dictionary and StringName(str((row as Dictionary).get("id", ""))) == &"community_planner":
			tile = row as Dictionary
	check_true(not tile.is_empty(), "the Communities tab carries the Plan community tile")
	check_eq(str(tile.get("label", "")), "Plan community", "the tile is named in words")
	check_eq(
		StringName(str(tile.get("action", ""))),
		&"tool:community_planner",
		"the tile sends the planner tool action"
	)
	check_eq(
		str(tile.get("description", "")),
		"Draw an area; streets and lots fill in",
		"the tile explains what it does"
	)
	check_eq(
		str(tile.get("icon", "")),
		"ti-vector-bezier-2",
		"the tile reuses an icon that already ships"
	)
	check_eq(
		StringName(str(tile.get("action", ""))),
		FlyoutContent.tool_action_id(&"community_planner"),
		"the action comes from the shared helper, never spelled out"
	)


# --- all six steps -----------------------------------------------------------

func test_every_step_shows_its_own_controls() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var panel := hud.get_step_panel()
	check_true(panel != null, "the HUD owns a step panel")

	# Area: hint and grid snap.
	check_true(panel.get_hint_text().contains("Click to place points"), "Area shows the session hint")
	check_true(panel.get_row(&"snap_step_m") != null, "Area has the grid snap control")

	# Access: three mode cards plus the suggestion count and Accept all.
	fake.snapshot = _snapshot(&"access")
	fake.snapshot["access_suggestions"] = [{"kind": &"road"}, {"kind": &"walk"}]
	fake.planner_state_changed.emit()
	for mode in [&"road", &"bike", &"walk"]:
		check_true(panel.get_card(StringName("mode_%s" % String(mode))) != null, "Access has the %s card" % mode)
	check_true(panel.get_suggestion_count_text().contains("2"), "Access counts the suggestions")
	check_true(panel.get_accept_button() != null, "Access offers Accept all")
	check_false(panel.get_accept_button().disabled, "Accept all is live with suggestions")

	# Streets: four cards, four sliders, Vary and the seed readout.
	fake.snapshot = _snapshot(&"streets")
	fake.snapshot["patterns"] = _patterns()
	fake.planner_state_changed.emit()
	check_eq(hud.get_visible_patterns(), 4, "Streets shows four pattern cards")
	for id in [&"block_length_m", &"lot_width_m", &"lot_depth_m", &"curviness"]:
		check_true(hud.get_param_control(id) is HSlider, "Streets has the %s slider" % id)
	check_true(hud.get_vary_button() != null, "Streets has Vary")
	check_eq(hud.get_seed_text(), "seed 12", "Streets reads the seed back")
	var advanced := hud.get_visible_param_ids()
	for id in [&"collector_profile", &"perimeter_street", &"grid_angle_deg", &"greenway"]:
		check_false(advanced.has(id), "%s starts under Advanced" % id)
	check_true(hud.get_advanced_button().visible, "Streets offers Advanced")

	# Lots: brush, lot width/depth and the default garage; setbacks under Advanced.
	fake.snapshot = _snapshot(&"lots")
	fake.planner_state_changed.emit()
	check_true(panel.get_row(&"brush_width_m") != null, "Lots has the brush width")
	check_true(hud.get_param_control(&"lot_width_m") is HSlider, "Lots has the lot width")
	check_true(hud.get_param_control(&"lot_depth_m") is HSlider, "Lots has the lot depth")
	check_true(hud.get_param_control(&"garage") is OptionButton, "Lots has the default garage")
	check_false(hud.get_visible_param_ids().has(&"setbacks_front_m"), "setbacks start under Advanced")
	hud.get_advanced_button().pressed.emit()
	check_true(hud.is_advanced_open(), "Advanced opens")
	check_true(hud.get_param_control(&"setbacks_front_m").is_visible_in_tree(), "the front setback is visible")

	# Gaps & Alleys: gap width, kind and the All blocks toggle.
	fake.snapshot = _snapshot(&"gaps_alleys")
	fake.planner_state_changed.emit()
	check_true(panel.get_row(&"gap_width_m") != null, "Gaps has the gap width")
	check_true(panel.get_row(&"gap_kind") != null, "Gaps has the gap kind")
	check_true(hud.get_param_control(&"rear_alleys") is CheckButton, "Gaps has the alleys toggle")
	check_eq(
		(hud.get_param_row(&"rear_alleys").get_child(0) as Label).text,
		"All blocks alleys",
		"the toggle is named All blocks alleys"
	)

	# Zones: category cards and that category's parameters.
	fake.snapshot = _snapshot(&"zones")
	fake.planner_state_changed.emit()
	for category in [&"residential", &"commercial", &"park", &"civic"]:
		check_true(panel.get_card(category) != null, "Zones has the %s card" % category)
	check_true(panel.get_row(&"zone_residential_lot_width_m") != null, "Zones shows the residential lot width")

	# Review: grouping and quote are present.
	fake.snapshot = _snapshot(&"review")
	fake.planner_state_changed.emit()
	check_eq(hud.get_active_step(), &"review", "Review is a reachable step")
	check_true(panel.get_review_summary_text().contains("blocking"), "Review counts the blocking issues")
	check_true(panel.get_quote_line_count() >= 3, "Review shows each quote line and the total")
	_free_host()


# --- intents ----------------------------------------------------------------

func test_area_snap_sets_the_district_grid() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	GridManager.set_snap_increment(1.0)
	var select := hud.get_step_panel().get_row(&"snap_step_m").get_control() as OptionButton
	check_true(select != null, "the grid snap is a select")
	var index := 0
	for i in select.item_count:
		if select.get_item_text(i) == "2":
			index = i
	check_eq(index, 3, "the snap options are the district's five increments")
	select.select(index)
	select.item_selected.emit(index)
	check_almost(GridManager.snap_increment, 2.0, 0.001, "choosing 2 m sets GridManager")
	check_eq(fake.requests.size(), 0, "grid snap is district state, not a planner intent")
	GridManager.set_snap_increment(1.0)
	_free_host()


func test_access_cards_and_accept_all_send_set_param() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"access")
	fake.snapshot["access_suggestions"] = [{"kind": &"road"}, {"kind": &"bike"}]
	check_true(host.bind_session(fake), "the planner session binds")
	var panel := host.get_hud().get_step_panel()
	panel.get_card(&"mode_bike").pressed.emit()
	check_eq(fake.requests.back()["action"], &"set_param", "a mode card sends set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"access_mode", "the payload names the access mode")
	check_eq(fake.requests.back()["payload"]["value"], &"bike", "the payload carries the chosen mode")
	check_true(panel.get_card(&"mode_bike").button_pressed, "the chosen mode stays selected")

	panel.get_accept_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"set_param", "Accept all sends set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"accept_suggestions", "Accept all names its option")
	check_eq(fake.requests.back()["payload"]["value"], true, "Accept all carries true")
	_free_host()


func test_streets_cards_sliders_vary_and_advanced() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	fake.snapshot["patterns"] = _patterns()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_pattern_card(&"courts").pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_pattern", "a pattern card sends select_pattern")
	check_eq(fake.requests.back()["payload"], {"pattern": &"courts"}, "the payload names the pattern")

	var slider := hud.get_param_control(&"curviness") as HSlider
	slider.value = 0.6
	check_eq(fake.requests.back()["action"], &"set_param", "a slider sends set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"curviness", "the payload names the parameter")
	check_almost(float(fake.requests.back()["payload"]["value"]), 0.6, 0.001, "the payload carries the value")

	hud.get_vary_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"vary_seed", "Vary sends vary_seed")
	check_eq(fake.requests.back()["payload"], {}, "Vary carries no payload")

	check_false(hud.get_param_control(&"collector_profile").is_visible_in_tree(), "profiles hide under Advanced")
	hud.get_advanced_button().pressed.emit()
	check_true(hud.get_param_control(&"collector_profile").is_visible_in_tree(), "Advanced reveals the profiles")
	var angle := hud.get_param_control(&"grid_angle_deg") as HSlider
	angle.value = 45.0
	check_eq(fake.requests.back()["payload"]["key"], &"grid_angle_deg", "the grid angle is a set_param")
	var perimeter := hud.get_param_control(&"perimeter_street") as CheckButton
	perimeter.button_pressed = true
	check_eq(fake.requests.back()["payload"]["key"], &"perimeter_street", "the perimeter street is a set_param")
	_free_host()


func test_lots_brush_garage_feet_and_setbacks() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"lots")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var brush := hud.get_step_panel().get_row(&"brush_width_m")
	(brush.get_control() as HSlider).value = 22.0
	check_eq(fake.requests.back()["action"], &"set_param", "the brush sends set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"brush_width_m", "the brush names its option")
	check_eq(str(brush.get_value_text()), "22 m (72 ft)", "the brush states feet in parentheses")

	var garage := hud.get_param_control(&"garage") as OptionButton
	garage.select(1)
	garage.item_selected.emit(1)
	check_eq(fake.requests.back()["payload"]["key"], &"garage", "the garage is a set_param")
	check_eq(fake.requests.back()["payload"]["value"], &"rear_alley", "the garage carries the chosen value")

	hud.get_advanced_button().pressed.emit()
	var setback := hud.get_param_row(&"setbacks_front_m")
	check_true(setback.is_visible_in_tree(), "the setback is visible under Advanced")
	check_true(setback.get_value_text().contains("ft"), "setbacks state feet in parentheses")
	(setback.get_control() as HSlider).value = 8.0
	check_eq(fake.requests.back()["payload"]["key"], &"setbacks_front_m", "a setback is a set_param")
	_free_host()


func test_gaps_rows_and_all_blocks_toggle() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"gaps_alleys")
	check_true(host.bind_session(fake), "the planner session binds")
	var panel := host.get_hud().get_step_panel()
	var width := panel.get_row(&"gap_width_m")
	(width.get_control() as HSlider).value = 8.0
	check_eq(fake.requests.back()["payload"]["key"], &"gap_width_m", "the gap width names its option")
	check_true(width.get_value_text().contains("ft"), "the gap width states feet in parentheses")
	var kind := panel.get_row(&"gap_kind").get_control() as OptionButton
	kind.select(1)
	kind.item_selected.emit(1)
	check_eq(fake.requests.back()["payload"]["key"], &"gap_kind", "the gap kind names its option")
	check_eq(fake.requests.back()["payload"]["value"], &"walk", "the gap kind carries walk")
	var alleys := host.get_hud().get_param_control(&"rear_alleys") as CheckButton
	alleys.button_pressed = true
	check_eq(fake.requests.back()["payload"]["key"], &"rear_alleys", "All blocks alleys sends rear_alleys")
	check_eq(fake.requests.back()["payload"]["value"], true, "All blocks alleys carries true")
	_free_host()


func test_zones_category_cards_and_category_params() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"zones")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var panel := hud.get_step_panel()
	panel.get_card(&"commercial").pressed.emit()
	check_eq(fake.requests.back()["action"], &"set_param", "a category card sends set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"zone_category", "the card names the zone category")
	check_eq(fake.requests.back()["payload"]["value"], &"commercial", "the card carries its category")
	var row := panel.get_row(&"zone_commercial_lot_width_m")
	check_true(row != null, "the commercial parameters replace the residential ones")
	check_true(row.get_value_text().contains("ft"), "zone lot sizes state feet in parentheses")
	(row.get_control() as HSlider).value = 20.0
	check_eq(fake.requests.back()["payload"]["key"], &"zone_commercial_lot_width_m", "a zone parameter names its category")
	_free_host()


func test_review_groups_issues_and_fixes_them() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_eq(hud.get_issue_row_count(), 3, "three issues render")
	check_true(hud.find_child("IssuesBlocking", true, false) != null, "blocking issues have a group heading")
	check_true(hud.find_child("IssuesAdvisory", true, false) != null, "advisory issues have a group heading")
	var fix := hud.get_issue_fix_button(&"too_narrow")
	check_true(fix != null, "the advisory offers Fix")
	fix.pressed.emit()
	check_eq(fake.requests.back()["action"], &"fix_issue", "Fix sends fix_issue")
	check_eq(
		fake.requests.back()["payload"],
		{"code": &"too_narrow", "target_key": &"lot_3"},
		"Fix names the code and the target"
	)
	_free_host()


func test_refused_step_option_is_reported_not_retried() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"gaps_alleys")
	fake.refuse_params = true
	check_true(host.bind_session(fake), "the planner session binds")
	fake.option_calls.clear()
	var hud := host.get_hud()
	var panel := hud.get_step_panel()
	var before := fake.requests.size()
	(panel.get_row(&"gap_width_m").get_control() as HSlider).value = 9.0
	check_eq(fake.requests.size(), before + 1, "one click sends exactly one intent")
	check_eq(fake.requests.back()["action"], &"set_param", "the intent is still set_param")
	check_eq(fake.requests.back()["payload"]["key"], &"gap_width_m", "the documented payload is unchanged")
	check_eq(fake.option_calls.size(), 0, "a refusal is never retried through set_option")
	check_false(fake.snapshot["params"].has(&"gap_width_m"), "nothing was applied behind the refusal")
	check_eq(
		hud.get_status_text(),
		"That setting cannot be changed right now. Finish the current step first.",
		"the HUD states the refusal in full"
	)
	check_false(host.submit(&"set_param", {"id": &"gap_width_m", "key": &"gap_width_m", "value": 9.0}), "the refusal is returned to the caller")
	check_eq(fake.option_calls.size(), 0, "the direct call does not retry either")
	_free_host()


## The real HUDRoot owns the suppression: lane I's bar is hidden while a planner
## session is bound, re-hidden if lane I shows it, and released on unbind.
func test_real_hud_hides_the_tool_options_bar_while_bound() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return
	var hud_root := packed.instantiate() as HUDRoot
	check_true(hud_root != null, "HUDRoot instantiates")
	if hud_root == null:
		return
	root.add_child(hud_root)
	var bar := Control.new()
	bar.name = "ToolOptionsBar"
	hud_root.add_child(bar)
	bar.visible = true
	var host := CommunityPlannerHudHost.find_registered()
	check_true(host != null, "HUDRoot mounts the planner host")
	if host == null:
		hud_root.free()
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	check_false(bar.visible, "the tool options bar is hidden on bind")
	bar.visible = true
	check_false(bar.visible, "lane I showing it again is re-hidden while bound")
	host.unbind_session()
	bar.visible = true
	check_true(bar.visible, "the bar is released after unbind")
	hud_root.free()
	_reset()


func test_selection_card_shows_rows_and_context_actions() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"lots")
	fake.snapshot["selection"] = {
		"kind": &"lot", "key": &"lot_3", "label": "Lot 3",
		"rows": [
			{"label": "Width", "value": "20 m", "tone": 0},
			{"label": "Garage", "value": "front", "tone": 0},
		],
		"actions": [{"id": &"pin", "label": "Pin"}],
	}
	check_true(host.bind_session(fake), "the planner session binds")
	var card := host.get_hud().get_selection_card()
	check_true(card.visible, "a selection shows the card")
	check_eq(card.get_title_text(), "Lot 3", "the card titles the selection")
	check_eq(card.get_row_count(), 2, "the card shows the selection rows")
	check_eq(card.get_action_count(), 1, "the card shows only the published actions")
	var pin := card.get_action_button(&"pin")
	check_true(pin != null, "the published action has a button")
	pin.pressed.emit()
	check_eq(fake.requests.back()["action"], &"context_action", "a card action sends context_action")
	check_eq(
		fake.requests.back()["payload"],
		{"action": &"pin", "key": &"lot_3"},
		"the card action names its key"
	)
	fake.snapshot["selection"] = {}
	fake.planner_state_changed.emit()
	check_false(card.visible, "no selection hides the card")
	_free_host()


# --- live updates and keyboard ----------------------------------------------

func test_sixty_quote_updates_rebuild_nothing() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	fake.snapshot["patterns"] = _patterns()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var full := hud.get_full_build_count()
	var params := hud.get_param_rebuild_count()
	var panels := hud.get_step_panel_build_count()
	var row := hud.get_param_row(&"lot_width_m")
	for i in 60:
		fake.snapshot["quote"] = {
			"items": [
				{"label": "Streets", "cents": 1_000_000 + i},
				{"label": "Lot survey", "cents": 100_000},
			],
			"total_cents": 1_100_000 + i,
			"revision": i,
		}
		fake.planner_state_changed.emit()
	check_eq(hud.get_full_build_count(), full, "60 quote updates never rebuild the tree")
	check_eq(hud.get_param_rebuild_count(), params, "60 quote updates never rebuild the rows")
	check_eq(hud.get_step_panel_build_count(), panels, "60 quote updates never rebuild the step panel")
	check_true(hud.get_param_row(&"lot_width_m") == row, "the live row instance survives the burst")
	check_eq(
		hud.get_quote_total_text(),
		HudFormat.format_money_whole(1_100_059),
		"the pill follows the last quote"
	)
	_free_host()


func test_a_focused_text_field_swallows_every_shortcut() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var field := LineEdit.new()
	field.name = "NameField"
	field.text = "Riverside"
	hud.add_child(field)
	field.grab_focus()
	check_eq(get_tree_root().gui_get_focus_owner(), field, "the field owns the keyboard")
	var before := fake.requests.size()
	var accept := InputEventAction.new()
	accept.action = &"ui_accept"
	accept.pressed = true
	check_false(hud.handle_shortcut(accept), "Enter is the field's while it has focus")
	var undo := InputEventAction.new()
	undo.action = &"undo"
	undo.pressed = true
	check_false(hud.handle_shortcut(undo), "Ctrl+Z is the field's while it has focus")
	check_eq(fake.requests.size(), before, "typing sends no planner intent")
	field.queue_free()
	_free_host()


func test_keyboard_opens_commit_and_closes_the_modal() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var accept := InputEventAction.new()
	accept.action = &"ui_accept"
	accept.pressed = true
	check_true(hud.handle_shortcut(accept), "Enter is the planner's with no field focused")
	check_eq(fake.requests.back()["action"], &"commit", "Enter asks the session for the quote")
	check_true(hud.is_modal_open(), "Enter opens the confirm modal")

	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	check_true(hud.handle_shortcut(escape), "Esc closes the planner's own modal first")
	check_false(hud.is_modal_open(), "the modal is gone")

	var plain := InputEventKey.new()
	plain.keycode = KEY_ESCAPE
	plain.physical_keycode = KEY_ESCAPE
	plain.pressed = true
	check_false(hud.handle_shortcut(plain), "plain Esc stays the session cascade")
	_free_host()


# --- helpers ----------------------------------------------------------------

func _reset() -> void:
	_free_host()
	var leftover := CommunityPlannerHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, leftover)
		leftover.visible = false
		if not leftover.is_queued_for_deletion():
			leftover.free()
	CommandStack.clear()
	GameClock.reset(1)
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GridManager.set_snap_increment(1.0)


func _make_host() -> CommunityPlannerHudHost:
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return null
	_host = CommunityPlannerHudHost.new()
	_host.name = "CommunityPlannerHud"
	root.add_child(_host)
	check_true(_host.get_hud() != null, "the host builds its panel")
	_host.get_hud().layout_for_size(Vector2(1280, 720))
	return _host


func _free_host() -> void:
	if _host != null and is_instance_valid(_host):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, _host)
		_host.free()
	_host = null


func _snapshot(step: StringName) -> Dictionary:
	return {
		"active": true,
		"step": step,
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": true},
			{"id": &"access", "label": "Access", "enabled": true, "done": true},
			{"id": &"streets", "label": "Streets", "enabled": true, "done": false},
			{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": true, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": true, "done": false},
		],
		"params": {
			"pattern": &"grid", "seed": 12, "grid_angle_deg": -1.0,
			"block_length_m": 120.0, "lot_width_m": 15.2, "lot_depth_m": 33.5,
			"curviness": 0.35, "collector_profile": &"avenue", "local_profile": &"street",
			"alley_profile": &"alley", "rear_alleys": false, "perimeter_street": false,
			"setbacks_front_m": 7.6, "setbacks_side_m": 1.5, "setbacks_rear_m": 6.1,
			"garage": &"front", "greenway": true,
		},
		"param_specs": _specs(),
		"patterns": [],
		"counts": {
			"lots": 120, "homes": 120, "gaps": 3,
			"street_m": 1450.0, "alley_m": 0.0, "path_m": 210.0, "area_m2": 38000.0,
		},
		"quote": {
			"items": [
				{"label": "Streets", "cents": 1_100_000},
				{"label": "Lot survey", "cents": 150_000},
			],
			"total_cents": 1_250_000,
			"revision": 7,
		},
		"issues": [
			{
				"code": &"too_narrow", "severity": &"advisory",
				"reason": "3 lots are narrower than 9 m", "target_key": &"lot_3", "fix": true,
			},
			{
				"code": &"no_access", "severity": &"blocking",
				"reason": "No road entry", "target_key": &"edge_2",
			},
			{
				"code": &"angle", "severity": &"blocking",
				"reason": "A junction is 43 degrees", "target_key": &"node_7",
			},
		],
		"commit_confirm": {
			"items": [
				{"label": "Streets", "cents": 1_100_000},
				{"label": "Lot survey", "cents": 150_000},
			],
			"balance_after_cents": 8_750_000,
			"quote_revision": 7,
		},
		"hint": "Click to place points. Close on the first vertex or double-click.",
		"can_undo": true,
		"can_redo": false,
		"can_commit": true,
		"dirty": true,
		"seed": 12,
		"name": "Riverside",
		"selection": {},
		"access_suggestions": [],
	}


## The session's parameter block, ToolOption-shaped (PlanParams.param_keys()).
func _specs() -> Array:
	return [
		{"id": &"pattern", "label": "Pattern", "kind": "select", "value": &"grid",
			"options": ["grid", "curving", "courts", "mixed"]},
		{"id": &"seed", "label": "Seed", "kind": "stepper", "value": 12.0,
			"min_value": 0.0, "max_value": 9999.0, "step": 1.0},
		{"id": &"grid_angle_deg", "label": "Grid angle", "kind": "slider", "value": 0.0,
			"min_value": 0.0, "max_value": 180.0, "step": 1.0},
		{"id": &"block_length_m", "label": "Block length", "kind": "slider", "value": 120.0,
			"min_value": 60.0, "max_value": 240.0, "step": 1.0, "unit": "m"},
		{"id": &"lot_width_m", "label": "Lot width", "kind": "slider", "value": 15.2,
			"min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m"},
		{"id": &"lot_depth_m", "label": "Lot depth", "kind": "slider", "value": 33.5,
			"min_value": 15.2, "max_value": 60.9, "step": 0.1, "unit": "m"},
		{"id": &"curviness", "label": "Curviness", "kind": "slider", "value": 0.35,
			"min_value": 0.0, "max_value": 1.0, "step": 0.05},
		{"id": &"collector_profile", "label": "Collector", "kind": "select",
			"value": &"avenue", "options": ["alley", "avenue", "street"]},
		{"id": &"local_profile", "label": "Local street", "kind": "select",
			"value": &"street", "options": ["alley", "avenue", "street"]},
		{"id": &"alley_profile", "label": "Alley", "kind": "select",
			"value": &"alley", "options": ["alley", "avenue", "street"]},
		{"id": &"rear_alleys", "label": "Rear alleys", "kind": "toggle", "value": false},
		{"id": &"perimeter_street", "label": "Perimeter street", "kind": "toggle", "value": false},
		{"id": &"setbacks_front_m", "label": "Setback front", "kind": "slider", "value": 7.6,
			"min_value": 6.1, "max_value": 9.1, "step": 0.1, "unit": "m"},
		{"id": &"setbacks_side_m", "label": "Setback side", "kind": "slider", "value": 1.5,
			"min_value": 1.5, "max_value": 3.0, "step": 0.1, "unit": "m"},
		{"id": &"setbacks_rear_m", "label": "Setback rear", "kind": "slider", "value": 6.1,
			"min_value": 4.6, "max_value": 7.6, "step": 0.1, "unit": "m"},
		{"id": &"garage", "label": "Garage", "kind": "select", "value": &"front",
			"options": ["front", "rear_alley", "side_turn"]},
		{"id": &"greenway", "label": "Greenway", "kind": "toggle", "value": true},
	]


func _patterns() -> Array:
	return [
		{"id": &"grid", "label": "Grid", "preview": PackedVector2Array([Vector2(0, 0), Vector2(40, 0)])},
		{"id": &"curving", "label": "Curving", "preview": PackedVector2Array([Vector2(0, 0), Vector2(20, 8), Vector2(40, 0)])},
		{"id": &"courts", "label": "Courts", "preview": PackedVector2Array([Vector2(0, 8), Vector2(40, 8)])},
		{"id": &"mixed", "label": "Mixed", "preview": PackedVector2Array([Vector2(0, 4), Vector2(40, 12)])},
	]
