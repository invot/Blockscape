extends "res://tests/TestCase.gd"
## CP1.5 Community Planner HUD shell (lane H).
##
## Drives the real host and HUD with a fake session: switches steps, sets a slider
## and a select, picks a pattern, presses Vary, undoes and redoes, fixes an issue,
## opens the selection menu and merges, confirms Commit and Discards. Every intent is
## asserted by exact action and payload. The shell is also proved to be a presenter:
## no control mutates anything, and empty HUD space never consumes a pointer event.

var _host: CommunityPlannerHudHost = null


class FakeSession:
	extends RefCounted
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	var accept := true

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		if not accept:
			return false
		match action:
			&"select_step":
				snapshot["step"] = payload.get("step", snapshot.get("step", &"area"))
			&"set_param":
				var params: Dictionary = snapshot.get("params", {})
				params[payload.get("id", &"")] = payload.get("value")
				snapshot["params"] = params
			&"select_pattern":
				snapshot["pattern"] = payload.get("pattern", &"")
			&"vary_seed":
				snapshot["seed"] = int(snapshot.get("seed", 1)) + 1
			&"undo":
				snapshot["can_undo"] = false
				snapshot["can_redo"] = true
			&"redo":
				snapshot["can_redo"] = false
				snapshot["can_undo"] = true
			&"fix_issue":
				snapshot["issues"] = []
			&"context_action", &"commit", &"request_close":
				pass
			&"confirm_commit":
				snapshot["commit_confirm"] = {}
			&"discard":
				snapshot["active"] = false
			_:
				return false
		planner_state_changed.emit()
		return true


# --- host and binder --------------------------------------------------------

func test_host_registers_the_key_and_is_inert_without_a_session() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	check_eq(
		ServiceLocator.get_service(CommunityPlannerHudHost.SERVICE_KEY),
		host,
		"the host registers the proposed community_planner_hud key"
	)
	check_false(host.is_bound(), "no session means no binding")
	check_false(host.visible, "the planner layer is hidden with no session")
	check_eq(host.layer, CommunityPlannerHudHost.HUD_LAYER, "the host stays in the district HUD band")
	var hud := host.get_hud()
	check_true(hud != null, "the host owns a HUD panel")
	if hud != null:
		check_eq(hud.mouse_filter, Control.MOUSE_FILTER_IGNORE, "the HUD root lets the pointer through")
		check_false(hud.is_processing_unhandled_input(), "a closed planner captures no keys")
		check_eq(hud.get_step_rail().get_visible_steps(), 6, "the six design steps exist before any session")
		for panel in hud.get_panels():
			check_eq(panel.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s never steals a drag" % panel.name)
	check_false(host.bind_session(null), "a null session is refused")
	check_false(host.bind_session(RefCounted.new()), "an object without the snapshot surface is refused")
	var plain := Node.new()
	check_false(host.bind_session(plain), "a plain node is not a planner session")
	plain.free()
	check_false(host.is_bound(), "a refused bind leaves the host inert")
	_free_host()
	check_true(
		ServiceLocator.get_service(CommunityPlannerHudHost.SERVICE_KEY) == null,
		"leaving the tree releases the key"
	)


func test_rebinding_a_second_session_drops_the_first() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var first := FakeSession.new()
	first.snapshot = _planner_snapshot()
	check_true(host.bind_session(first), "the first session binds")
	check_true(first.is_connected(&"planner_state_changed", Callable(host, "_on_session_changed")), "the first session is wired")
	var second := FakeSession.new()
	second.snapshot = _planner_snapshot()
	second.snapshot["can_undo"] = true
	check_true(host.bind_session(second), "the second session binds")
	check_eq(host.get_session(), second, "the host exposes the newest session")
	check_false(
		first.is_connected(&"planner_state_changed", Callable(host, "_on_session_changed")),
		"the first session is disconnected"
	)
	host.get_hud().get_undo_button().pressed.emit()
	check_eq(first.requests.size(), 0, "the dropped session receives nothing")
	check_eq(second.requests.size(), 1, "the bound session receives the intent")
	_free_host()


# --- step rail --------------------------------------------------------------

func test_stepping_the_rail_sends_select_step() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var rail := hud.get_step_rail()
	check_eq(rail.get_visible_steps(), 6, "six steps render")
	check_eq(rail.get_step_state(&"streets"), &"active", "the snapshot step is active")
	check_eq(rail.get_step_state(&"area"), &"done", "a finished step is marked done")
	check_eq(rail.get_step_state(&"zones"), &"disabled", "an unlanded step is disabled")
	check_eq(rail.get_step_button(&"zones").focus_mode, Control.FOCUS_NONE, "a disabled step takes no focus")
	check_eq(rail.get_step_button(&"lots").focus_mode, Control.FOCUS_ALL, "an enabled step is keyboard reachable")
	check_true(rail.get_step_button(&"lots").tooltip_text.contains("Step 4"), "the chip names its step number")

	rail.get_step_button(&"lots").pressed.emit()
	check_eq(fake.requests.size(), 1, "one step press sends one intent")
	check_eq(fake.requests.back()["action"], &"select_step", "a step press sends select_step")
	check_eq(fake.requests.back()["payload"], {"step": &"lots"}, "the payload names the step exactly")
	check_eq(hud.get_active_step(), &"lots", "the rail follows the snapshot")
	check_eq(rail.get_step_state(&"lots"), &"active", "the chosen step is active")

	var shortcut := InputEventAction.new()
	shortcut.action = &"ui_cancel"
	shortcut.pressed = true
	# CP2.1 review-fix: plain Esc is the session's cascade (gesture -> step -> discard
	# offer -> close), routed by the world; the HUD only consumes it when its own
	# context menu or modal is open, and `request_close` stays the public close.
	var before_close := fake.requests.size()
	check_false(hud.handle_shortcut(shortcut), "plain Esc is left to the world cascade")
	check_eq(fake.requests.size(), before_close, "plain Esc sends no HUD intent")
	_free_host()


# --- params, patterns, undo -------------------------------------------------

func test_slider_and_select_send_set_param() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	check_eq(hud.get_visible_params(), 4, "the four ToolOption rows render")
	var slider := hud.get_param_control(&"lot_width_m") as HSlider
	check_true(slider != null, "the slider spec renders a real HSlider")
	if slider != null:
		check_almost(slider.min_value, 9.1, 0.001, "the slider takes the spec minimum")
		check_almost(slider.max_value, 36.5, 0.001, "the slider takes the spec maximum")
		slider.value = 18.5
		check_eq(fake.requests.back()["action"], &"set_param", "a slider move sends set_param")
		check_eq(fake.requests.back()["payload"]["id"], &"lot_width_m", "the payload names the parameter")
		check_almost(float(fake.requests.back()["payload"]["value"]), 18.5, 0.001, "the payload carries the value")

	var select := hud.get_param_control(&"collector_profile") as OptionButton
	check_true(select != null, "the select spec renders an OptionButton")
	if select != null:
		check_eq(select.item_count, 2, "the options come from the spec")
		select.select(1)
		select.item_selected.emit(1)
		check_eq(fake.requests.back()["action"], &"set_param", "a select change sends set_param")
		check_eq(fake.requests.back()["payload"]["id"], &"collector_profile", "the payload names the parameter")
		check_eq(fake.requests.back()["payload"]["value"], &"street", "the payload carries a StringName value")

	var toggle := hud.get_param_control(&"rear_alleys") as CheckButton
	check_true(toggle != null, "the toggle spec renders a CheckButton")
	if toggle != null:
		toggle.button_pressed = true
		check_eq(fake.requests.back()["payload"]["value"], true, "a toggle sends its boolean")

	var stepper := hud.get_param_row(&"block_count")
	check_true(stepper != null, "the stepper spec renders a row")
	if stepper != null:
		stepper._on_step_pressed(1.0)
		check_eq(fake.requests.back()["action"], &"set_param", "a stepper press sends set_param")
		check_almost(float(fake.requests.back()["payload"]["value"]), 5.0, 0.001, "the stepper adds one step")
	_free_host()


func test_four_pattern_cards_pad_the_label_band() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	fake.snapshot["patterns"] = _four_patterns()
	check_true(host.bind_session(fake), "the four-pattern session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	check_eq(hud.get_visible_patterns(), 4, "four cards render at 1280x720")
	for id in [&"grid", &"curving", &"courts", &"mixed"]:
		var card := hud.get_pattern_card(id)
		check_true(card != null, "%s card exists" % id)
		if card == null:
			continue
		check_false(card.get_label_text().is_empty(), "%s card is named" % id)
		check_almost(card.get_card_size().x, PlannerPatternCard.CARD_WIDTH, 0.01, "%s card keeps its width" % id)
		check_almost(card.get_card_size().y, PlannerPatternCard.CARD_HEIGHT, 0.01, "%s card keeps its height" % id)
		var thumb := card.get_thumbnail_rect()
		var label := card.get_label_rect()
		check_true(thumb.end.y <= label.position.y, "%s thumbnail is separated from the label" % id)
		check_false(thumb.intersects(label), "%s label never touches the art" % id)
		check_true(
			label.position.x >= float(Tokens.R_SM),
			"%s label clears the rounded left corner" % id
		)
		check_true(
			label.end.y <= card.get_card_size().y - 4.0,
			"%s label keeps its descenders off the rounded bottom" % id
		)
		check_eq(card.focus_mode, Control.FOCUS_ALL, "%s card is keyboard reachable" % id)
	_free_host()


func test_pattern_card_and_vary_send_their_intents() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_eq(hud.get_visible_patterns(), 2, "both pattern cards render")
	var grid := hud.get_pattern_card(&"grid")
	check_true(grid != null, "the Grid card exists")
	if grid == null:
		return
	check_eq(grid.get_polylines().size(), 1, "the thumbnail reads the snapshot polyline")
	check_true(grid.button_pressed, "the snapshot pattern is selected")
	check_eq(grid.focus_mode, Control.FOCUS_ALL, "a pattern card is keyboard reachable")
	grid.pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_pattern", "a card press sends select_pattern")
	check_eq(fake.requests.back()["payload"], {"pattern": &"grid"}, "the payload names the pattern exactly")

	hud.get_pattern_card(&"curving").pressed.emit()
	check_eq(fake.requests.back()["payload"], {"pattern": &"curving"}, "the second card sends its own id")
	check_true(hud.get_pattern_card(&"curving").button_pressed, "the chosen card is pressed")
	check_false(grid.button_pressed, "the old card is released")

	hud.get_vary_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"vary_seed", "Vary sends vary_seed")
	check_eq(fake.requests.back()["payload"], {}, "Vary carries no payload")
	_free_host()


func test_undo_and_redo_buttons_and_shortcuts() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_false(hud.get_undo_button().disabled, "can_undo enables Undo")
	check_true(hud.get_redo_button().disabled, "can_redo false disables Redo")
	check_true(hud.get_undo_button().tooltip_text.contains("Ctrl+Z"), "Undo names Ctrl+Z")
	check_true(hud.get_redo_button().tooltip_text.contains("Ctrl+Shift+Z"), "Redo names Ctrl+Shift+Z")

	hud.get_undo_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"undo", "the Undo button sends undo")
	check_eq(fake.requests.back()["payload"], {}, "undo carries no payload")
	check_true(hud.get_undo_button().disabled, "the new snapshot disables Undo")
	check_false(hud.get_redo_button().disabled, "the new snapshot enables Redo")

	hud.get_redo_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"redo", "the Redo button sends redo")

	var undo_event := InputEventAction.new()
	undo_event.action = &"undo"
	undo_event.pressed = true
	check_true(hud.handle_shortcut(undo_event), "an open planner consumes Ctrl+Z")
	check_eq(fake.requests.back()["action"], &"undo", "Ctrl+Z sends the undo intent")

	var redo_event := InputEventAction.new()
	redo_event.action = &"redo"
	redo_event.pressed = true
	check_true(hud.handle_shortcut(redo_event), "an open planner consumes Ctrl+Shift+Z")
	check_eq(fake.requests.back()["action"], &"redo", "Ctrl+Shift+Z sends the redo intent")
	_free_host()


# --- issues and the selection menu -----------------------------------------

func test_fixing_an_issue_sends_fix_issue() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_eq(hud.get_issue_row_count(), 2, "both issues render")
	var fix := hud.get_issue_fix_button(&"too_narrow")
	check_true(fix != null, "the fixable issue offers Fix")
	check_true(hud.get_issue_fix_button(&"no_access") == null, "an issue without a fix offers no button")
	check_eq(fix.focus_mode, Control.FOCUS_ALL, "Fix is keyboard reachable")
	fix.pressed.emit()
	check_eq(fake.requests.back()["action"], &"fix_issue", "Fix sends fix_issue")
	check_eq(
		fake.requests.back()["payload"],
		{"code": &"too_narrow", "target_key": &"lot_3"},
		"fix_issue names the code and the target"
	)
	check_eq(hud.get_issue_row_count(), 0, "the refreshed snapshot clears the list")
	_free_host()


func test_selection_context_menu_sends_context_action() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_false(hud.is_context_menu_open(), "the menu starts closed")
	check_true(hud.open_context_menu(), "the selection opens its menu")
	check_true(hud.is_context_menu_open(), "the menu is visible")
	check_eq(hud.get_context_action_button(&"merge").text, "Merge lots", "the merge row is named in words")
	var merge := hud.get_context_action_button(&"merge")
	check_eq(merge.focus_mode, Control.FOCUS_ALL, "a context action is keyboard reachable")
	merge.pressed.emit()
	check_eq(fake.requests.back()["action"], &"context_action", "merge sends context_action")
	check_eq(
		fake.requests.back()["payload"],
		{"action": &"merge", "key": &"lot_3"},
		"context_action names the action and the selected key"
	)
	check_false(hud.is_context_menu_open(), "the menu closes after a choice")

	fake.snapshot["selection"] = {}
	fake.planner_state_changed.emit()
	check_false(hud.open_context_menu(), "no selection means no invented menu")
	_free_host()


# --- commit and discard -----------------------------------------------------

func test_commit_confirms_with_the_quote_revision_and_discard_ends() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	check_eq(hud.get_quote_total_text(), HudFormat.format_money(1_250_000), "the quote is integer cents, formatted")
	check_eq(hud.get_balance_after_text(), "Balance after %s" % HudFormat.format_money(8_750_000), "the pill shows the balance after")
	check_false(hud.get_commit_button().disabled, "can_commit enables Commit")
	check_eq(hud.get_commit_button().tooltip_text, "Commit the plan (Enter)", "Commit names Enter")
	check_false(hud.is_quote_expanded(), "the quote starts collapsed")
	hud.get_quote_expand_button().pressed.emit()
	check_true(hud.is_quote_expanded(), "the quote expands")
	check_eq(hud.get_quote_item_count(), 2, "the expanded quote lists both lines")

	hud.get_commit_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"commit", "Commit first asks the session for the quote")
	check_true(hud.is_modal_open(), "Commit opens the confirm modal")
	check_true(hud.get_modal_title_text().contains("Commit"), "the modal states what it does")
	check_eq(hud.get_modal_confirm_button().text, "Commit", "the modal's primary is Commit")
	hud.get_modal_confirm_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"confirm_commit", "the modal sends confirm_commit")
	check_eq(fake.requests.back()["payload"], {"quote_revision": 7}, "confirm_commit names the quote revision")
	check_false(hud.is_modal_open(), "the modal closes after confirming")

	check_false(hud.get_discard_button().disabled, "a dirty plan can be discarded")
	hud.get_discard_button().pressed.emit()
	check_true(hud.is_modal_open(), "Discard asks before dropping the plan")
	check_true(hud.get_modal_title_text().contains("Discard"), "the discard modal states what it does")
	hud.get_modal_confirm_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"discard", "the discard modal sends discard")
	check_eq(fake.requests.back()["payload"], {}, "discard carries no payload")
	check_false(host.is_bound(), "Discard ends the session")
	check_false(host.visible, "the planner layer hides after Discard")
	_free_host()


# --- presenter, layout, readability ----------------------------------------

## A true pointer pass-through: a real mouse event lands on a Control in a lower
## CanvasLayer, then on the planner chrome. Only the chrome control consumes it.
func test_real_pointer_events_pass_over_empty_hud_space() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	var lower := CanvasLayer.new()
	lower.name = "WorldLayer"
	lower.layer = 5
	root.add_child(lower)
	var sink := Control.new()
	sink.name = "WorldSink"
	sink.mouse_filter = Control.MOUSE_FILTER_STOP
	lower.add_child(sink)
	sink.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var clicks: Array[Vector2] = []
	sink.gui_input.connect(
		func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
				clicks.append((event as InputEventMouseButton).position)
	)

	var host := _make_host()
	if host == null:
		lower.free()
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	var free_point := Vector2(640, 340)
	_push_click(root, free_point)
	check_eq(clicks.size(), 1, "a click in the free canvas is not consumed by the HUD")
	_push_click(root, Vector2(20, CommunityPlannerHud.RAIL_TOP + 20.0))
	check_eq(clicks.size(), 1, "a click on the step rail is consumed")
	var commit_rect := hud.get_commit_button().get_global_rect()
	_push_click(root, commit_rect.get_center())
	check_eq(clicks.size(), 1, "a click on a real bottom-panel control is consumed")

	host.unbind_session()
	_push_click(root, free_point)
	check_eq(clicks.size(), 2, "after closing, the same canvas click reaches the world again")
	lower.free()
	_free_host()


func test_layout_holds_at_laptop_and_desktop_sizes() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _planner_snapshot()
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	for viewport: Vector2 in [Vector2(1280, 720), Vector2(2560, 1440)]:
		hud.layout_for_size(viewport)
		var rects := hud.get_panel_rects()
		check_eq(rects.size(), 5, "rail, quote, counts, hint and content dock at %s" % viewport)
		for rect in rects:
			check_true(rect.position.x >= 0.0 and rect.position.y >= 0.0, "inside the top-left at %s" % viewport)
			check_true(
				rect.end.x <= viewport.x + 0.5 and rect.end.y <= viewport.y + 0.5,
				"inside the bottom-right at %s" % viewport
			)
			check_false(rect.has_point(viewport * 0.5), "the centre stays clear at %s" % viewport)
		var rail := rects[0]
		check_almost(rail.position.y, CommunityPlannerHud.RAIL_TOP, 0.01, "the rail starts below the district chip and scenario row at %s" % viewport)
		check_true(rail.end.y <= rects[3].position.y, "the rail clears the hint strip at %s" % viewport)
		var quote := rects[1]
		var counts := rects[2]
		var hint := rects[3]
		var content := rects[4]
		check_almost(quote.position.x, (viewport.x - quote.size.x) * 0.5, 0.5, "the quote pill is top-centre at %s" % viewport)
		check_true(quote.end.y <= counts.position.y + 0.5, "the counts sit under the quote at %s" % viewport)
		check_false(rail.intersects(quote), "the rail clears the quote at %s" % viewport)
		check_false(rail.intersects(content), "the rail clears the bottom panel at %s" % viewport)
		check_almost(hint.end.y, content.position.y, 0.5, "the hint strip sits on the bottom panel at %s" % viewport)
		check_almost(content.end.y, viewport.y, 0.5, "the bottom panel is flush with the bottom at %s" % viewport)
		check_true(content.size.y >= CommunityPlannerHud.CONTENT_MIN_HEIGHT - 0.01, "the panel keeps a usable height at %s" % viewport)
		check_false(hint.intersects(content), "the hint strip does not cover the panel at %s" % viewport)

	# Over the live district the shell docks above the district's bottom bar instead of
	# covering it; 0 is the bare-HUD case the loop above proves.
	hud.set_bottom_inset(40.0)
	hud.layout_for_size(Vector2(1280, 720))
	var inset_rects := hud.get_panel_rects()
	check_almost(inset_rects[4].end.y, 680.0, 0.5, "the bottom panel docks above the district bar")
	check_almost(
		inset_rects[3].end.y, inset_rects[4].position.y, 0.5, "the hint strip follows the inset"
	)
	hud.set_bottom_inset(0.0)

	# Real district chrome that is taller than the base top pushes the rail down, and
	# the base is a floor: a smaller requested inset never lifts it into the chrome.
	hud.set_top_inset(150.0)
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(hud.get_panels()[0].position.y, 150.0, 0.5, "a taller district chrome pushes the rail down")
	check_almost(hud.get_top_inset(), 150.0, 0.01, "the top inset reports the applied value")
	hud.set_top_inset(10.0)
	check_almost(hud.get_top_inset(), CommunityPlannerHud.RAIL_TOP, 0.01, "the top inset never crosses the base")
	hud.set_top_inset(0.0)
	_free_host()


func test_empty_states_and_readable_copy() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = {"active": true, "step": &"area", "can_commit": false}
	check_true(host.bind_session(fake), "an empty planner session binds")
	var hud := host.get_hud()
	var rail := hud.get_step_rail()
	for id in rail.get_step_ids():
		fake.snapshot["step"] = id
		fake.planner_state_changed.emit()
		check_true(hud.is_empty_state_visible(), "%s shows an empty state with no controls" % id)
		check_true(hud.get_empty_title_text().length() > 0, "%s names what is missing" % id)
		check_true(hud.get_empty_body_text().length() > 0, "%s explains what to do" % id)
		check_eq(hud.get_visible_params(), 0, "%s invents no parameter" % id)
		check_eq(hud.get_visible_patterns(), 0, "%s invents no pattern" % id)
		check_true(
			hud.get_issue_row_count() == 0,
			"%s reports no issues rather than a fabricated one" % id
		)

	# Readability: body copy and micro copy over the pearl fill composited on any scene.
	for backdrop: Color in [Color.WHITE, Color("2f4a2b"), Color("101a24")]:
		var fill := _pearl_over(backdrop, 0.90)
		check_true(
			_contrast(Tokens.TEXT_900, fill) >= 4.5,
			"body ink clears 4.5:1 over %s" % backdrop
		)
		check_true(
			_contrast(Tokens.INK_800, fill) >= 4.5,
			"small copy clears 4.5:1 over %s" % backdrop
		)
		check_true(
			_contrast(Tokens.TEXT_500, fill) >= 3.0,
			"captions stay legible over %s" % backdrop
		)
	check_true(hud.get_hint_text().length() > 0, "the hint strip always says something")
	check_true(hud.get_commit_button().tooltip_text.length() > 0, "Commit explains itself")
	check_true(hud.get_commit_button().disabled, "can_commit absent leaves Commit disabled")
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


func _push_click(root: Window, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func _planner_snapshot() -> Dictionary:
	return {
		"active": true,
		"step": &"streets",
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": true},
			{"id": &"access", "label": "Access", "enabled": true, "done": true},
			{"id": &"streets", "label": "Streets", "enabled": true, "done": false},
			{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": false, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": false, "done": false},
		],
		"params": {"lot_width_m": 15.2, "collector_profile": &"avenue", "rear_alleys": false, "block_count": 4.0},
		"param_specs": [
			{
				"id": &"lot_width_m", "label": "Lot width", "kind": "slider",
				"value": 15.2, "min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m",
			},
			{
				"id": &"collector_profile", "label": "Collector", "kind": "select",
				"value": &"avenue", "options": ["avenue", "street"],
			},
			{"id": &"rear_alleys", "label": "Rear alleys", "kind": "toggle", "value": false},
			{
				"id": &"block_count", "label": "Blocks", "kind": "stepper",
				"value": 4.0, "min_value": 1.0, "max_value": 12.0, "step": 1.0,
			},
		],
		"patterns": [
			{
				"id": &"grid", "label": "Grid",
				"preview": PackedVector2Array([
					Vector2(0, 0), Vector2(60, 0), Vector2(60, 40), Vector2(0, 40), Vector2(0, 0),
				]),
			},
			{
				"id": &"curving", "label": "Curving",
				"preview": PackedVector2Array([Vector2(0, 20), Vector2(30, 0), Vector2(60, 20)]),
			},
		],
		"pattern": &"grid",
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
			"balance_after_cents": 8_750_000,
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
		],
		"hint": "Pick a pattern, then adjust the sliders",
		"can_undo": true,
		"can_redo": false,
		"can_commit": true,
		"dirty": true,
		"seed": 12,
		"name": "Riverside",
		"selection": {"kind": &"lot", "key": &"lot_3", "label": "Lot 3", "rows": []},
		"commit_confirm": {
			"items": [
				{"label": "Streets", "cents": 1_100_000},
				{"label": "Lot survey", "cents": 150_000},
			],
			"balance_after_cents": 8_750_000,
			"advisories": [{"reason": "3 lots are narrower than 9 m"}],
			"quote_revision": 7,
		},
	}


## The four DESIGN patterns with original polyline thumbnails, at the probe's scale.
func _four_patterns() -> Array:
	return [
		{
			"id": &"grid", "label": "Grid",
			"preview": [
				PackedVector2Array([Vector2(0, 12), Vector2(80, 12)]),
				PackedVector2Array([Vector2(0, 32), Vector2(80, 32)]),
				PackedVector2Array([Vector2(20, 0), Vector2(20, 50)]),
				PackedVector2Array([Vector2(54, 0), Vector2(54, 50)]),
			],
		},
		{
			"id": &"curving", "label": "Curving",
			"preview": [
				PackedVector2Array([
					Vector2(0, 14), Vector2(18, 6), Vector2(40, 16), Vector2(62, 6), Vector2(80, 14),
				]),
				PackedVector2Array([
					Vector2(0, 36), Vector2(18, 30), Vector2(40, 40), Vector2(62, 30), Vector2(80, 38),
				]),
			],
		},
		{
			"id": &"courts", "label": "Courts",
			"preview": [
				PackedVector2Array([Vector2(0, 24), Vector2(50, 24)]),
				PackedVector2Array([
					Vector2(50, 24), Vector2(60, 13), Vector2(72, 24), Vector2(60, 35), Vector2(50, 24),
				]),
				PackedVector2Array([Vector2(26, 24), Vector2(26, 46)]),
			],
		},
		{
			"id": &"mixed", "label": "Mixed",
			"preview": [
				PackedVector2Array([
					Vector2(14, 14), Vector2(66, 14), Vector2(66, 38), Vector2(14, 38), Vector2(14, 14),
				]),
				PackedVector2Array([
					Vector2(0, 5), Vector2(20, 0), Vector2(40, 5), Vector2(60, 0), Vector2(80, 5),
				]),
			],
		},
	]


func _pearl_over(backdrop: Color, alpha: float) -> Color:
	var pearl := Color(0.925, 0.949, 0.976)
	return Color(
		pearl.r * alpha + backdrop.r * (1.0 - alpha),
		pearl.g * alpha + backdrop.g * (1.0 - alpha),
		pearl.b * alpha + backdrop.b * (1.0 - alpha)
	)


func _luminance(color: Color) -> float:
	var linear: Array[float] = []
	for value in [color.r, color.g, color.b]:
		var channel := float(value)
		linear.append(
			channel / 12.92 if channel <= 0.03928 else pow((channel + 0.055) / 1.055, 2.4)
		)
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)
