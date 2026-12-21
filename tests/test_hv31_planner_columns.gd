extends "res://tests/TestCase.gd"
## HUD v2 HV3.1 (PROPOSAL §3, §8.5): the Community Planner inside the catalog columns.
## Binding mounts the planner's columns as the drawer's override and unbinding gives the
## catalog back; steps carry checks and reasons; the Area tools send `area_shape`; the
## Money panel shows the quote as Pending; Review is a right-side card grouped by
## advisory with one tick per group; no internal id reaches the screen; and the layout
## holds at 1280x720, 1920x1080 and 2560x1440.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
const ID_PATTERN := "(block|lot)_[0-9a-f]"
const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]


class FakeSession:
	extends RefCounted
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"select_step":
				snapshot["step"] = payload.get("step", snapshot.get("step", &"area"))
			&"set_param":
				var key := StringName(str(payload.get("key", payload.get("id", &""))))
				for option in snapshot.get("step_options", []):
					if StringName(str(option.get("id", &""))) == key:
						option["value"] = payload.get("value")
			&"select_pattern":
				snapshot["pattern"] = payload.get("pattern", &"")
			&"commit":
				snapshot["commit_confirm"] = {
					"items": (snapshot.get("quote", {}) as Dictionary).get("items", []),
					"advisories": _advisories(),
					"advisory_groups": PlannerReviewCard.group_issues(snapshot.get("issues", [])),
					"quote_revision": 3,
				}
			&"confirm_commit", &"discard", &"request_close":
				snapshot["active"] = false
			_:
				pass
		planner_state_changed.emit()
		return true

	func _advisories() -> Array:
		var out: Array = []
		for issue in snapshot.get("issues", []):
			if str(issue.get("severity", "")) == "advisory":
				out.append(issue)
		return out


var _hud: HUDRoot = null


func _snapshot(step: StringName = &"area") -> Dictionary:
	return {
		"active": true,
		"step": step,
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": true},
			{"id": &"access", "label": "Access", "enabled": true, "done": false},
			{"id": &"streets", "label": "Streets", "enabled": false, "done": false},
			{"id": &"lots", "label": "Lots", "enabled": false, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": false, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": false, "done": false},
		],
		"step_options": [
			{"id": &"area_shape", "label": "Shape", "kind": 1, "value": "polygon", "options": ["polygon", "rectangle", "circle"]},
		],
		"patterns": [{"id": &"grid", "label": "Grid"}, {"id": &"curving", "label": "Curving"}],
		"pattern": &"grid",
		"counts": {"lots": 24, "homes": 24, "street_m": 640.0, "alley_m": 120.0, "area_m2": 31000.0},
		"quote": {
			"items": [{"label": "Streets", "cents": 600_000}, {"label": "Lot survey", "cents": 105_580}],
			"total_cents": 705_580, "balance_after_cents": 9_294_420, "revision": 3,
		},
		"issues": [
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 7.2 m wide.", "group": &"narrow", "group_label": "Lots narrower than the zone allows", "focus": Vector2(10, 10)},
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 6.9 m wide.", "group": &"narrow", "group_label": "Lots narrower than the zone allows", "focus": Vector2(30, 10)},
			{"code": &"lot_no_frontage", "severity": &"advisory", "reason": "A lot has no street frontage.", "group": &"frontage", "group_label": "Lots without street frontage", "focus": Vector2(50, 40)},
		],
		"can_undo": true, "can_redo": false, "can_commit": true, "dirty": true,
	}


func _all_steps_open(snapshot: Dictionary) -> Dictionary:
	for entry in snapshot["steps"]:
		entry["enabled"] = true
	return snapshot


func _make_hud(viewport := Vector2(1280, 720)) -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	_hud = (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(_hud)
	_hud.layout_for_size(viewport)
	return _hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		var host := _hud.get_community_planner_host()
		if host != null and host.is_bound():
			host.unbind_session()
		_hud.free()
	_hud = null
	var leftover := CommunityPlannerHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, leftover)
		leftover.free()


func _bind(session: FakeSession) -> CommunityPlannerHud:
	if not _hud.open_community_planner(session):
		return null
	return _hud.get_community_planner_host().get_hud()


# --- binding ----------------------------------------------------------------------

func test_binding_sets_the_override_and_unbinding_clears_it() -> void:
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _snapshot()
	var planner := _bind(session)
	check_true(planner != null, "the planner binds")
	if planner == null:
		_free_hud()
		return
	var drawer := hud.get_flyout()
	check_true(drawer.is_open(), "the catalog is open while planning")
	check_true(drawer.has_override(), "the planner's columns are the catalog's override")
	check_true(planner.is_catalog_mounted(), "the planner knows it is mounted")
	check_true(planner.get_catalog().is_visible_in_tree(), "its columns are on screen")
	for panel in planner.get_panels():
		check_ne(String(panel.name), "StepRailPanel", "no floating step rail")
		check_ne(String(panel.name), "QuotePill", "no top-centre quote card")
		check_ne(String(panel.name), "StepContentPanel", "no full-width docked sheet")
	check_false(hud.get_tool_strip().visible, "the tool strip hides while the planner owns history")
	hud.get_community_planner_host().unbind_session()
	check_false(drawer.has_override(), "unbinding clears the override")
	check_false(planner.is_catalog_mounted(), "the step body goes home")
	check_eq(drawer.get_title_text(), "Community", "the catalog is back on the current mode")
	check_true(hud.get_tool_strip().visible, "the tool strip returns")
	_free_hud()


# --- steps and tools --------------------------------------------------------------

func test_steps_render_with_checks_and_disabled_reasons() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _snapshot()
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	var steps := planner.get_catalog().get_step_column()
	var ids: Array[StringName] = [&"area", &"access", &"streets", &"lots", &"gaps_alleys", &"zones", &"review"]
	check_eq(steps.get_entry_ids(), ids, "the six steps, then Review")
	check_eq(steps.get_selected_id(), &"area", "the active step is selected")
	check_eq(steps.get_row(0).icon, Icons.get_icon(&"ti-check"), "a done step shows its check")
	check_false(steps.is_entry_enabled(2), "Streets waits for an entry")
	check_eq(steps.get_row(2).tooltip_text, "Pick at least one entry point first.", "and says why")
	check_false(steps.is_entry_enabled(6), "Review waits too")
	session.requests.clear()
	steps.press(2)
	check_true(session.requests.is_empty(), "a disabled step sends no intent")
	check_eq(steps.get_selected_id(), &"area", "and the selection stays on the active step")
	check_eq(planner.get_status_text(), "Pick at least one entry point first.", "the hint repeats the reason")
	steps.press(1)
	check_eq(StringName(str(session.requests[-1]["action"])), &"select_step", "an open step sends select_step")
	_free_hud()


func test_the_area_tools_send_area_shape() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _snapshot()
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	var catalog := planner.get_catalog()
	var tools := catalog.get_tool_column()
	check_true(catalog.is_tool_column_visible(), "Area has three tools, so the column shows")
	check_eq(tools.get_entry_labels(), ["Polygon", "Rectangle", "Circle"] as Array[String], "the three outline tools")
	check_eq(tools.get_selected_id(), &"polygon", "the session's shape is selected")
	session.requests.clear()
	tools.press(2)
	var sent: Dictionary = session.requests[-1]
	check_eq(StringName(str(sent["action"])), &"set_param", "a tool rides the step-option path")
	check_eq(StringName(str(sent["payload"].get("key", &""))), &"area_shape", "keyed area_shape")
	check_eq(str(sent["payload"].get("value", "")), "circle", "with the shape")
	check_eq(tools.get_selected_id(), &"circle", "the refreshed snapshot selects it")
	check_true(catalog.get_counts_text().contains("24 lots"), "the counts head the item area")
	_free_hud()


func test_streets_list_patterns_and_draw_and_one_tool_collapses() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _all_steps_open(_snapshot(&"streets"))
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	var tools := planner.get_catalog().get_tool_column()
	check_eq(tools.get_entry_labels(), ["Grid", "Curving", "Draw"] as Array[String], "the patterns, then Draw")
	session.requests.clear()
	tools.press(1)
	check_eq(StringName(str(session.requests[-1]["action"])), &"select_pattern", "a pattern sends select_pattern")
	tools.press(2)
	check_eq(tools.get_selected_id(), &"draw", "Draw selects without an intent")
	session.snapshot["step"] = &"lots"
	session.snapshot["step_options"] = [{"id": &"mode", "label": "Mode", "kind": 1, "value": "brush", "options": ["brush"]}]
	session.planner_state_changed.emit()
	check_false(planner.get_catalog().is_tool_column_visible(), "a step with one tool draws no tool column")
	_free_hud()


func test_the_lots_tools_are_the_five_proposal_tools() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _all_steps_open(_snapshot(&"lots"))
	session.snapshot["step_options"] = [{
		"id": &"mode", "label": "Mode", "kind": 1, "value": "brush",
		"options": ["select", "brush", "line", "merge", "split", "freeform"],
	}]
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	var catalog := planner.get_catalog()
	var tools := catalog.get_tool_column()
	check_true(catalog.is_tool_column_visible(), "Lots has five tools, so the column shows")
	check_eq(
		tools.get_entry_labels(),
		["Brush", "Line", "Merge", "Split", "Freeform"] as Array[String],
		"PROPOSAL §3's Lots tools, with the resting Select left out"
	)
	check_eq(tools.get_selected_id(), &"brush", "the session's mode is selected")
	session.requests.clear()
	tools.press(1)
	var sent: Dictionary = session.requests[-1]
	check_eq(StringName(str(sent["action"])), &"set_param", "a tool rides the step-option path")
	check_eq(StringName(str(sent["payload"].get("key", &""))), &"mode", "keyed mode")
	check_eq(str(sent["payload"].get("value", "")), "line", "with the Line tool")
	check_eq(tools.get_selected_id(), &"line", "the refreshed snapshot selects it")
	_free_hud()


# --- money ------------------------------------------------------------------------

func test_pending_money_follows_the_quote_and_clears_on_close() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var money := hud.get_money_panel()
	var session := FakeSession.new()
	session.snapshot = _snapshot()
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	check_true(money.is_pending_visible(), "planning shows Pending")
	check_true(money.get_pending_text().contains(HudFormat.format_money_whole(705_580)), "the plan's total")
	session.snapshot["quote"]["total_cents"] = 812_000
	session.planner_state_changed.emit()
	check_true(money.get_pending_text().contains(HudFormat.format_money_whole(812_000)), "Pending follows the quote")
	hud.get_community_planner_host().unbind_session()
	check_false(money.is_pending_visible(), "closing the planner clears Pending")
	_free_hud()


# --- review -----------------------------------------------------------------------

func test_the_review_card_groups_notes_and_frames() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _all_steps_open(_snapshot(&"review"))
	var planner := _bind(session)
	if planner == null:
		_free_hud()
		return
	var card := planner.get_review_card()
	check_true(card.visible, "Review shows the card")
	var viewport := Vector2(1280, 720)
	planner.layout_for_size(viewport)
	check_true(card.position.x + card.size.x <= viewport.x + 0.5, "docked on the right")
	check_true(card.position.x > viewport.x * 0.5, "on the right half")
	check_true(card.position.y + card.size.y <= viewport.y - HUDRoot.BAR_HEIGHT + 0.5, "above the status block")
	check_eq(card.get_group_count(), 2, "two advisory groups, not three rows")
	check_eq(card.get_group_label(0), "Lots narrower than the zone allows ×2", "largest group first, with its count")
	check_false(card.get_commit_button().disabled, "advisories never gate Commit: it is live at once")
	check_eq(card.get_acknowledged_groups().size(), 2, "the adapter reports every group acknowledged")
	var framed: Array = []
	planner.focus_framed.connect(func(center: Vector2, radius: float) -> void: framed.append([center, radius]))
	card.get_show_me_button(0).pressed.emit()
	check_eq(framed.size(), 1, "Show me frames the group")
	if framed.size() == 1:
		check_eq(framed[0][0], Vector2(20, 10), "at the centre of its focus points")
		check_true(float(framed[0][1]) >= 20.0, "with room around them")
	card.get_commit_button().pressed.emit()
	check_true(planner.is_modal_open(), "Commit opens the confirm dialog")
	check_eq(planner.get_advisory_checkbox_count(), 0, "the dialog has no advisory ticks")
	check_true(planner.is_modal_confirm_enabled(), "and Confirm is live at once")
	_free_hud()


func test_a_blocking_issue_keeps_commit_off() -> void:
	var card := PlannerReviewCard.new()
	var snapshot := _snapshot(&"review")
	(snapshot["issues"] as Array).append({"code": &"no_access", "severity": &"blocking", "reason": "No road reaches the community."})
	card.setup(snapshot)
	card.set_group_acknowledged(&"narrow", true)
	card.set_group_acknowledged(&"frontage", true)
	check_eq(card.get_blocking_count(), 1, "the blocking issue is listed")
	check_true(card.get_commit_button().disabled, "Commit stays off until it is fixed")
	card.free()


# --- no internal ids --------------------------------------------------------------

func test_no_internal_id_reaches_the_planner_hud_for_cp55_fixtures() -> void:
	var regex := RegEx.create_from_string(ID_PATTERN)
	var hud := _make_hud()
	if hud == null:
		return
	var checked := 0
	for row in PresetLibrary.catalog():
		var preset := StringName(row["id"])
		var plan := PresetLibrary.plan_snapshot(preset)
		check_false(plan.is_empty(), "%s: the preset builds a plan" % preset)
		if plan.is_empty():
			continue
		checked += 1
		plan["revision"] = 1
		var result := PlanEvaluator.evaluate(plan)
		var issues: Array = (result.get("issues", []) as Array).duplicate(true)
		issues.append_array(ValidationGates.run(result, {}))
		var session := FakeSession.new()
		session.snapshot = _all_steps_open(_snapshot(&"review"))
		session.snapshot["issues"] = ValidationGates.annotate(issues, result)
		var planner := _bind(session)
		if planner == null:
			continue
		var code := RegEx.create_from_string("[a-z0-9]+_[a-z0-9_]+")
		for index in planner.get_review_card().get_group_count():
			var label := planner.get_review_card().get_group_label(index)
			check_true(code.search(label) == null, "%s: the group label is words, not a code: \"%s\"" % [preset, label])
		for step in [&"area", &"access", &"streets", &"lots", &"gaps_alleys", &"zones", &"review"]:
			planner.select_step(step)
			for text in planner.get_planner_texts():
				check_true(regex.search(text) == null, "%s/%s: no internal id in \"%s\"" % [preset, step, text])
		planner.get_review_card().get_commit_button().disabled = false
		planner.get_review_card().get_commit_button().pressed.emit()
		for text in planner.get_planner_texts():
			check_true(regex.search(text) == null, "%s/confirm: no internal id in \"%s\"" % [preset, text])
		hud.get_community_planner_host().unbind_session()
	check_true(checked >= 4, "every library preset was read (%d)" % checked)
	_free_hud()


# --- layout -----------------------------------------------------------------------

func test_layout_holds_at_three_sizes() -> void:
	for viewport in SIZES:
		var hud := _make_hud(viewport)
		if hud == null:
			return
		var session := FakeSession.new()
		session.snapshot = _all_steps_open(_snapshot(&"review"))
		var planner := _bind(session)
		if planner == null:
			_free_hud()
			continue
		hud.layout_for_size(viewport)
		planner.layout_for_size(viewport)
		var catalog := hud.get_catalog_rect()
		var screen := Rect2(Vector2.ZERO, viewport)
		check_true(screen.encloses(catalog), "%s: the catalog is on screen" % viewport)
		check_true(catalog.size.x >= 600.0, "%s: the catalog keeps room for three columns" % viewport)
		var card := planner.get_review_card()
		var card_rect := Rect2(card.position, card.size)
		check_true(screen.encloses(card_rect), "%s: the review card is on screen" % viewport)
		check_false(card_rect.intersects(catalog), "%s: the card clears the catalog" % viewport)
		for panel in planner.get_panels():
			var rect := Rect2(panel.position, panel.size)
			check_true(screen.encloses(rect), "%s: %s is on screen" % [viewport, panel.name])
		# HV4.1: the card grows after layout when the groups arrive; it must re-dock
		# above the bottom panel and the hint strip must stop short of it.
		var grown := _all_steps_open(_snapshot(&"review"))
		var issues: Array = grown["issues"]
		for index in 6:
			issues.append({"code": StringName("extra_%d" % index), "severity": &"advisory", "reason": "Note %d." % index, "group": StringName("extra_%d" % index), "group_label": "Extra notes of kind %d" % index, "focus": Vector2(index, index)})
		planner.apply_snapshot(grown)
		card_rect = Rect2(card.position, card.size)
		var status := hud.get_status_panel()
		check_false(card_rect.grow(-0.5).intersects(Rect2(status.position, status.size)), "%s: the grown card clears the status meters" % viewport)
		check_true(card_rect.end.y <= catalog.position.y + 0.5, "%s: the grown card sits above the bottom panel" % viewport)
		for panel in planner.get_panels():
			if panel == card:
				continue
			check_false(Rect2(panel.position, panel.size).grow(-0.5).intersects(card_rect), "%s: %s clears the review card" % [viewport, panel.name])
		_free_hud()


# --- release finding (HV4.1 walkthrough) ------------------------------------------------

## Plan > New > Rectangle opens the planner inside the emit (CommunityRoot answers the
## bus); HUDRoot used to close the drawer right after, hiding the columns it had mounted.
func test_a_plan_item_keeps_the_drawer_open_for_the_planner() -> void:
	GameState.set_mode(GameState.Mode.COMMUNITY)
	var hud := _make_hud()
	if hud == null:
		return
	var session := FakeSession.new()
	session.snapshot = _snapshot()
	var opener := func(action_id: StringName, _target: Object) -> void:
		if String(action_id).begins_with("planner:"):
			hud.open_community_planner(session)
	EventBus.action_requested.connect(opener)
	var drawer := hud.get_flyout()
	drawer.open_with(&"community")
	hud.call("_on_flyout_action", &"planner:new:rectangle")
	check_false(drawer.has_override(), "the planner waits for parameters")
	var draw := hud.get_modal_host().find_child("DrawBoundary", true, false) as Button
	check_true(draw != null, "new community starts in setup")
	if draw != null:
		draw.pressed.emit()
	EventBus.action_requested.disconnect(opener)
	check_true(drawer.is_open(), "the drawer stays open")
	check_true(drawer.has_override(), "and shows the planner's columns")
	hud.get_community_planner_host().unbind_session()
	# Edit and Resume on a community card open the same planner.
	for action in ["edit_community", "resume_draft"]:
		var launcher := func(action_id: StringName, _target: Object) -> void:
			if String(action_id).begins_with(action):
				hud.open_community_planner(session)
		EventBus.action_requested.connect(launcher)
		drawer.open_with(&"community")
		hud.call("_on_flyout_action", FlyoutContent.launch_action_id(
			FlyoutContent.community_action_id(StringName(action), &"community_1")))
		EventBus.action_requested.disconnect(launcher)
		check_true(drawer.is_open() and drawer.has_override(), "%s shows the planner's columns" % action)
		hud.get_community_planner_host().unbind_session()
	# A planner action nobody answers still gets the drawer out of the way.
	drawer.open_with(&"community")
	hud.call("_on_flyout_action", &"planner:new:circle")
	check_true(hud.get_modal_host().is_open(), "circles use the same setup")
	_free_hud()
