extends "res://tests/TestCase.gd"
## UX2.3: planner review card cleanup (F16), whole-§ money in ui/community,
## readable advisory/warning text, and outline-aware persisted tips (F6).
##
## Covers: Commit enabled at once with 0 blocking and several advisory groups;
## Commit disabled with 1 blocking and the reason shown; no CheckBox in the review
## card; Show me frames the group; no cents in planner money strings; the first tip
## differs for polygon, rectangle, circle and a preset; tips_seen persists across a
## simulated restart (new HUD, same settings file); show_tips false hides tips; Skip
## asks with Hide/Keep before setting show_tips false; contrast of the note heading
## and warning text; and the one-sentence confirm dialog with Commit and Cancel.

var _host: CommunityPlannerHudHost = null
var _settings: GameSettings = null
var _settings_path := ""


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
			&"commit":
				var quote: Dictionary = snapshot.get("quote", {}) if snapshot.get("quote", {}) is Dictionary else {}
				var total := int(quote.get("total_cents", 0))
				snapshot["commit_confirm"] = {
					"items": (quote.get("items", []) as Array).duplicate(true),
					"advisory_groups": PlannerReviewCard.group_issues(snapshot.get("issues", [])),
					"total_cents": total,
					"balance_after_cents": 10_000_000 - total,
					"quote_revision": int(quote.get("revision", 1)),
				}
			&"confirm_commit":
				snapshot["commit_confirm"] = {}
			_:
				pass
		planner_state_changed.emit()
		return true


## The real session snapshot shape: `quote` carries `items`, `total_cents` and
## `revision` only, `commit_confirm` carries `balance_after_cents`, and its
## `advisory_groups` come from the gate issues only (`ValidationGates.run` in
## `CommunityPlannerSession._prepare_commit`), while `issues` is the full annotated
## list (preview + gates, `CommunityPlannerSession._issues()`).
func _snapshot(step: StringName = &"review") -> Dictionary:
	var snapshot := {
		"active": true,
		"step": step,
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": true},
			{"id": &"access", "label": "Access", "enabled": true, "done": true},
			{"id": &"streets", "label": "Streets", "enabled": true, "done": true},
			{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": true, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": true, "done": false},
		],
		"step_options": [
			{"id": &"area_shape", "label": "Shape", "kind": 1, "value": "polygon",
				"options": ["polygon", "rectangle", "circle"]},
		],
		"params": {"area_shape": "polygon"},
		"counts": {"lots": 24, "homes": 24, "street_m": 640.0, "area_m2": 31000.0},
		"quote": {
			"items": [
				{"label": "Streets", "cents": 600_058},
				{"label": "Lot survey", "cents": 105_500},
			],
			"total_cents": 705_558,
			"revision": 3,
		},
		"issues": [
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 7.2 m wide.",
				"group": &"narrow", "group_label": "Lots narrower than the zone allows",
				"focus": Vector2(10, 10)},
			{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 6.9 m wide.",
				"group": &"narrow", "group_label": "Lots narrower than the zone allows",
				"focus": Vector2(30, 10)},
			{"code": &"lot_no_frontage", "severity": &"advisory", "reason": "A lot has no street frontage.",
				"group": &"frontage", "group_label": "Lots without street frontage",
				"focus": Vector2(50, 40)},
			{"code": &"steep_grade", "severity": &"advisory", "reason": "One street crosses a 12% grade.",
				"group": &"grade", "group_label": "Streets on a steep grade",
				"focus": Vector2(70, 20)},
		],
		"can_undo": true, "can_redo": false, "can_commit": true, "dirty": true,
	}
	if step == &"review":
		# The real session groups only the gate advisories in `commit_confirm`; the
		# preview advisories exist only in `issues`.
		var gate_only: Array = [(snapshot["issues"] as Array)[3]]
		snapshot["commit_confirm"] = {
			"items": (snapshot["quote"] as Dictionary)["items"].duplicate(true),
			"advisory_groups": PlannerReviewCard.group_issues(gate_only),
			"total_cents": 705_558,
			"balance_after_cents": 9_294_442,
			"quote_revision": 3,
		}
	return snapshot


# --- review card ------------------------------------------------------------


func test_zero_blocking_with_advisory_groups_enables_commit_with_no_interaction() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	card.setup(snapshot)
	check_eq(card.get_blocking_count(), 0, "no blocking issues")
	check_eq(card.get_group_count(), 3, "several advisory groups are listed")
	check_false(card.get_commit_button().disabled, "Commit is live at once, with no tick")
	check_true(card.get_total_text() == HudFormat.format_money_whole(705_558), "the total is whole units")
	check_eq(card.get_group_label(0), "Lots narrower than the zone allows ×2", "grouped label with count")
	check_eq(card.get_acknowledged_groups().size(), 3, "the adapter reports every group acknowledged")
	check_true(card.is_group_acknowledged(&"narrow"), "a group reads as acknowledged without a tick")
	card.free()


func test_one_blocking_disables_commit_and_shows_the_reason() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	snapshot["issues"] = (snapshot["issues"] as Array).duplicate(true)
	(snapshot["issues"] as Array).append({
		"code": &"no_access", "severity": &"blocking", "reason": "No road reaches the community.",
	})
	card.setup(snapshot)
	check_eq(card.get_blocking_count(), 1, "one blocking issue")
	check_true(card.get_commit_button().disabled, "Commit is disabled while one issue blocks")
	var texts := card.get_texts()
	check_true(texts.has("No road reaches the community."), "the blocking reason is shown")
	check_true(texts.has("Fix before commit"), "the blocking heading is shown")
	check_false(card.get_commit_button().tooltip_text.contains("Enter"), "the tooltip does not promise Enter")
	card.free()


func test_review_card_has_no_checkbox_at_all() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	card.setup(_snapshot(&"review"))
	check_eq(_count_checkboxes(card), 0, "no CheckBox exists in the review card")
	check_eq(card.get_group_count(), 3, "the groups still render as informational rows")
	for index in card.get_group_count():
		check_true(card.get_show_me_button(index) != null, "group %d keeps Show me" % index)
	card.free()


func test_show_me_still_frames_the_group() -> void:
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	var framed: Array = []
	hud.focus_framed.connect(func(center: Vector2, radius: float) -> void:
		framed.append([center, radius]))
	var card := hud.get_review_card()
	card.get_show_me_button(0).pressed.emit()
	check_eq(framed.size(), 1, "Show me frames the group")
	if framed.size() == 1:
		check_eq(framed[0][0], Vector2(20, 10), "at the centre of its focus points")
		check_true(float(framed[0][1]) >= 20.0, "with room around them")
	_free_host()


## The whole-§ rule is "no fractional part after the § figure", not merely ".00".
func _has_cents(text: String) -> bool:
	return RegEx.create_from_string("§\\s*-?[0-9][0-9,]*\\.[0-9]").search(text) != null


func test_money_strings_in_the_planner_contain_no_cents() -> void:
	check_true(_has_cents(HudFormat.format_money(705_558)), "the rule rejects a cents figure")
	check_false(_has_cents(HudFormat.format_money_whole(705_558)), "the rule accepts a whole figure")
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	card.setup(snapshot)
	for text in card.get_texts():
		check_false(_has_cents(text), "no cents on the review card: \"%s\"" % text)
	check_true(card.get_total_text() == HudFormat.format_money_whole(705_558), "card total is whole")
	check_true(card.get_balance_text().contains(HudFormat.format_money_whole(9_294_442)), "card balance is whole")
	card.free()

	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	check_eq(hud.get_quote_total_text(), HudFormat.format_money_whole(705_558), "quote pill is whole")
	check_eq(hud.get_balance_after_text(), "Balance after %s" % HudFormat.format_money_whole(9_294_442),
		"balance after is whole")
	hud.get_quote_expand_button().pressed.emit()
	for text in hud.get_planner_texts():
		check_false(_has_cents(text), "no cents in planner text: \"%s\"" % text)
	hud.get_commit_button().pressed.emit()
	check_true(hud.is_modal_open(), "Commit opens the confirm dialog")
	var lines := hud.get_modal_line_texts()
	check_eq(lines.size(), 1, "the confirm dialog is one sentence")
	if lines.size() == 1:
		check_true(lines[0].contains(HudFormat.format_money_whole(705_558)), "sentence has the whole total")
		check_true(lines[0].contains(HudFormat.format_money_whole(9_294_442)), "sentence has the whole balance after")
		check_false(_has_cents(lines[0]), "sentence has no cents")
	check_eq(hud.get_modal_confirm_button().text, "Build", "confirm button is Build")
	check_eq(hud.get_modal_cancel_button().text, "Cancel", "cancel button is Cancel")
	check_eq(hud.get_advisory_checkbox_count(), 0, "no per-group ticks in the dialog")
	check_true(hud.get_acknowledge_all_checkbox() == null, "no acknowledge-all in the dialog")
	check_true(hud.is_modal_confirm_enabled(), "Confirm is live without any tick")
	_free_host()


func test_balance_after_reads_commit_confirm_like_the_real_session() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	check_false((snapshot["quote"] as Dictionary).has("balance_after_cents"),
		"the real quote shape carries no balance after")
	check_true((snapshot["commit_confirm"] as Dictionary).has("balance_after_cents"),
		"the real session writes balance after in commit_confirm")
	card.setup(snapshot)
	check_eq(card.get_balance_text(), "Balance after %s" % HudFormat.format_money_whole(9_294_442),
		"the card reads the balance after from commit_confirm")
	var bare := _snapshot(&"review")
	bare.erase("commit_confirm")
	card.setup(bare)
	check_eq(card.get_balance_text(), "Nothing is charged until you build",
		"no balance anywhere says nothing is charged yet")
	card.free()


func test_card_lists_every_snapshot_advisory_not_only_commit_confirm_groups() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	# Real-session shape: `issues` holds the annotated preview advisories (four groups)
	# plus the gate advisories (one group); `commit_confirm.advisory_groups` groups the
	# gate issues only, as `_open_commit_confirm` does after `_prepare_commit`.
	var preview: Array = [
		{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 7.2 m wide.",
			"group": &"lot_size", "group_label": "Lots below the minimum size",
			"focus": Vector2(10, 10)},
		{"code": &"lot_too_narrow", "severity": &"advisory", "reason": "A lot is 6.9 m wide.",
			"group": &"lot_size", "group_label": "Lots below the minimum size",
			"focus": Vector2(30, 10)},
		{"code": &"lot_too_small", "severity": &"advisory", "reason": "A lot is 4.0 m wide.",
			"group": &"lot_size", "group_label": "Lots below the minimum size",
			"focus": Vector2(12, 10)},
		{"code": &"lot_no_frontage", "severity": &"advisory", "reason": "A lot has no street frontage.",
			"group": &"frontage", "group_label": "Lots without street frontage",
			"focus": Vector2(50, 40)},
		{"code": &"street_radius_tight", "severity": &"advisory",
			"reason": "One street bends tighter than allowed.",
			"group": &"street_curves", "group_label": "Street curves tighter than allowed",
			"focus": Vector2(60, 20)},
	]
	var gate: Array = [
		{"code": &"coverage_incomplete", "severity": &"advisory", "reason": "Lots leave a gap.",
			"group": &"coverage", "group_label": "Blocks the lots do not fully cover",
			"focus": Vector2(40, 30)},
		{"code": &"coverage_incomplete", "severity": &"advisory",
			"reason": "Lots leave a second gap.",
			"group": &"coverage", "group_label": "Blocks the lots do not fully cover",
			"focus": Vector2(44, 30)},
	]
	snapshot["issues"] = preview + gate
	snapshot["commit_confirm"] = {
		"items": (snapshot["quote"] as Dictionary)["items"].duplicate(true),
		"total_cents": 705_558,
		"balance_after_cents": 9_294_442,
		"quote_revision": 3,
		"advisory_groups": PlannerReviewCard.group_issues(gate),
	}
	var snapshot_advisory_count := 0
	for raw in snapshot["issues"] as Array:
		if str((raw as Dictionary).get("severity", "")) == "advisory":
			snapshot_advisory_count += 1
	var confirm_advisory_count := 0
	for group in (snapshot["commit_confirm"] as Dictionary)["advisory_groups"] as Array:
		confirm_advisory_count += int((group as Dictionary).get("count", 0))
	check_eq(snapshot_advisory_count, 7, "the snapshot carries seven advisories")
	check_eq(confirm_advisory_count, 2, "the commit confirm groups only the gate advisories")
	check_true(confirm_advisory_count < snapshot_advisory_count,
		"the real-session confirm list is shorter than the snapshot list")
	card.setup(snapshot)
	check_eq(card.get_advisory_count(), snapshot_advisory_count,
		"the card lists every advisory in the snapshot")
	check_eq(card.get_group_count(), 4, "all four advisory groups render")
	var texts := card.get_texts()
	check_true(texts.has("Lots below the minimum size ×3"), "preview group keeps its full count")
	check_true(texts.has("Lots without street frontage"), "preview group is listed")
	check_true(texts.has("Street curves tighter than allowed"), "second preview group is listed")
	check_true(texts.has("Blocks the lots do not fully cover ×2"), "gate group is listed")
	check_false(card.get_commit_button().disabled, "advisories never disable Commit")

	# Fallback: a snapshot without `issues` uses `commit_confirm.advisory_groups`.
	var fallback := _snapshot(&"review")
	fallback.erase("issues")
	(fallback["commit_confirm"] as Dictionary)["advisory_groups"] = PlannerReviewCard.group_issues(gate)
	card.setup(fallback)
	check_eq(card.get_advisory_count(), 2, "without snapshot issues the card uses the confirm groups")
	check_eq(card.get_group_count(), 1, "the fallback shows the one gate group")
	check_eq(card.get_group_label(0), "Blocks the lots do not fully cover ×2", "fallback group label")
	card.free()


func test_note_heading_and_warning_text_meet_contrast() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	(snapshot["issues"] as Array).append({
		"code": &"no_access", "severity": &"blocking", "reason": "No road reaches the community.",
	})
	card.setup(snapshot)
	for backdrop: Color in [Color("eaf2f8"), Color("7fa05a"), Color("2e6e8e")]:
		var fill := _pearl_over(backdrop, 0.90)
		check_true(_contrast(card.get_group_heading_color(), fill) >= 4.5,
			"Notes heading clears 4.5:1 over %s" % backdrop)
		check_true(_contrast(card.get_blocking_heading_color(), fill) >= 4.5,
			"warning heading clears 4.5:1 over %s" % backdrop)
		check_eq(card.get_group_heading_color(), Tokens.TEXT_900, "notes heading uses Tokens.TEXT_900")
		check_eq(card.get_blocking_heading_color(), Tokens.TEXT_900, "warning heading uses Tokens.TEXT_900")
	for text in card.get_texts():
		check_ne(text.to_lower(), "acknowledge", "no acknowledgement control text remains")
	card.free()


func test_step_panel_review_summary_matches_the_review_card_advisories() -> void:
	var snapshot := _snapshot(&"review")
	(snapshot["issues"] as Array).append({
		"code": &"street_acute_junction_pruned", "severity": &"info",
		"reason": "Pruned 1 branch under 45°.", "group": &"housekeeping",
		"group_label": "Branches pruned under 45°", "focus": Vector2.ZERO,
	})
	var panel := PlannerStepPanel.new()
	get_tree_root().add_child(panel)
	panel.setup(&"review", snapshot)
	check_eq(panel.get_review_summary_text(), "0 blocking · 4 advisory",
		"info housekeeping is not counted as an advisory")
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	card.setup(snapshot)
	check_eq(card.get_advisory_count(), 4, "the card lists the four advisories")
	check_eq(card.get_group_count(), 3, "the card lists three advisory groups")
	check_eq(panel.get_review_summary_text(), "0 blocking · %d advisory" % card.get_advisory_count(),
		"the step panel summary matches the Review card")
	panel.free()
	card.free()


# --- outline-aware, persisted tips ------------------------------------------


func test_first_tip_text_follows_the_outline_tool_and_preset() -> void:
	_reset_all()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _tips_snapshot("polygon")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var tips := hud.get_tips()
	check_true(tips.visible, "the first tip shows")
	check_eq(tips.get_body_text(),
		"Click three or more corners on the map, then click the first one to finish.",
		"polygon text")
	fake.snapshot = _tips_snapshot("rectangle")
	fake.planner_state_changed.emit()
	check_eq(tips.get_body_text(), "Drag from corner to corner. Hold Ctrl for a square.",
		"rectangle text")
	fake.snapshot = _tips_snapshot("circle")
	fake.planner_state_changed.emit()
	check_eq(tips.get_body_text(), "Drag from the centre out.", "circle text")
	check_ne(tips.get_body_text(), PlannerTips.BODY_POLYGON, "circle differs from polygon")
	check_ne(tips.get_body_text(), PlannerTips.BODY_RECTANGLE, "circle differs from rectangle")

	# The catalog preset entry opens a polygon draft; the HUD hint carries it.
	fake.snapshot = _tips_snapshot("polygon")
	fake.planner_state_changed.emit()
	EventBus.action_requested.emit(&"planner:preset:classic", null)
	check_eq(tips.get_body_text(), "Drag the preset into place, then adjust its edges.",
		"preset text")
	EventBus.action_requested.emit(&"planner:new:circle", null)
	fake.snapshot = _tips_snapshot("circle")
	fake.planner_state_changed.emit()
	check_eq(tips.get_body_text(), "Drag from the centre out.", "a new outline clears the preset hint")
	_free_host()
	_cleanup_settings()


func test_tips_seen_persists_across_a_restart_and_show_tips_hides_tips() -> void:
	_reset_all()
	_make_settings()
	var fake := FakeSession.new()
	fake.snapshot = _tips_snapshot("polygon")
	check_true(_make_host() != null, "first host mounts")
	check_true(_host.bind_session(fake), "first session binds")
	var tips := _host.get_hud().get_tips()
	check_eq(tips.get_tip_id(), &"draw_area", "first tip starts the sequence")
	fake.snapshot["area_closed"] = true
	fake.snapshot["step"] = &"access"
	fake.planner_state_changed.emit()
	check_eq(tips.get_tip_id(), &"accept_entry", "a closed boundary advances the tip")
	var seen: Variant = _settings.get_value(GameSettings.KEY_TIPS_SEEN)
	check_true(seen is PackedStringArray and (seen as PackedStringArray).has("planner:draw_area"),
		"the completed tip is stored as planner:draw_area")
	_free_host()
	_free_settings()

	# Simulated restart: a new GameSettings reads the same file, and a new HUD.
	_make_settings(false)
	var restored: Variant = _settings.get_value(GameSettings.KEY_TIPS_SEEN)
	check_true(restored is PackedStringArray and (restored as PackedStringArray).has("planner:draw_area"),
		"tips_seen survives the settings file")
	var second := _make_host()
	if second == null:
		return
	var fake2 := FakeSession.new()
	fake2.snapshot = _tips_snapshot("polygon")
	fake2.snapshot["step"] = &"access"
	fake2.snapshot["steps"][0]["done"] = true
	fake2.snapshot["area_closed"] = true
	check_true(second.bind_session(fake2), "second session binds")
	var tips2 := second.get_hud().get_tips()
	check_eq(tips2.get_tip_id(), &"accept_entry", "the restart resumes at the next unseen tip")

	# Skip asks first, and only Hide sets game/show_tips false.
	var skip := tips2.get_skip_button()
	check_eq(tips2.get_confirm_text(),
		"Hide all tips? You can turn them back on in Settings > Accessibility.",
		"the skip question is the exact copy")
	skip.pressed.emit()
	check_true(tips2.is_confirm_open(), "Skip asks before hiding")
	check_true(tips2.visible, "the tip stays up while the question is open")
	check_true(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "Skip alone does not set show_tips false")
	check_true(tips2.get_hide_button() != null and tips2.get_hide_button().text == "Hide", "Hide button")
	check_true(tips2.get_keep_button() != null and tips2.get_keep_button().text == "Keep", "Keep button")
	var hud2 := second.get_hud()
	var focus_order := hud2.get_focus_order()
	var hide_index := focus_order.find(tips2.get_hide_button())
	var keep_index := focus_order.find(tips2.get_keep_button())
	check_true(hide_index >= 0, "Hide joins the focus chain while the question is open")
	check_true(keep_index == hide_index + 1, "Keep follows Hide in the focus chain")
	check_eq(focus_order.find(skip), -1, "the hidden Skip leaves the focus chain")
	if hide_index > 0:
		var before := focus_order[hide_index - 1]
		check_eq(before.get_node_or_null(before.focus_next), tips2.get_hide_button(),
			"the focus chain is re-synced to the Hide button")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	check_true(hud2.handle_shortcut(escape), "Esc is consumed by the Hide/Keep question")
	check_false(tips2.is_confirm_open(), "Esc closes the question")
	check_true(tips2.visible, "Esc keeps the tip")
	check_true(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "Esc does not set show_tips false")
	tips2.get_skip_button().pressed.emit()
	tips2.get_keep_button().pressed.emit()
	check_false(tips2.is_confirm_open(), "Keep closes the question")
	check_true(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "Keep leaves show_tips true")
	check_true(tips2.visible, "Keep leaves the tip visible")
	tips2.get_skip_button().pressed.emit()
	tips2.get_hide_button().pressed.emit()
	check_false(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "Hide sets show_tips false")
	check_false(tips2.visible, "Hide hides the tip")
	var seen_after_hide: Variant = _settings.get_value(GameSettings.KEY_TIPS_SEEN)
	check_true(
		seen_after_hide is PackedStringArray
			and not (seen_after_hide as PackedStringArray).has("planner:accept_entry"),
		"Hide does not mark the current tip seen"
	)
	_free_host()
	_free_settings()

	_make_settings(false)
	check_false(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "show_tips false survives a restart")
	var third := _make_host()
	if third == null:
		return
	var fake3 := FakeSession.new()
	fake3.snapshot = _tips_snapshot("polygon")
	check_true(third.bind_session(fake3), "third session binds")
	check_false(third.get_hud().get_tips().visible, "show_tips false hides the tips after restart")

	# Settings > Accessibility > Show tips again brings them back.
	_settings.reset_tips()
	check_true(bool(_settings.get_value(GameSettings.KEY_SHOW_TIPS)), "reset_tips turns show_tips back on")
	check_true((_settings.get_value(GameSettings.KEY_TIPS_SEEN) as PackedStringArray).is_empty(),
		"reset_tips clears tips_seen")
	third.refresh()
	check_true(third.get_hud().get_tips().visible, "tips come back after reset_tips")
	_free_host()
	_cleanup_settings()


# --- helpers ----------------------------------------------------------------


func _tips_snapshot(shape: String) -> Dictionary:
	return {
		"active": true,
		"step": &"area",
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": false},
			{"id": &"access", "label": "Access", "enabled": false, "done": false},
			{"id": &"streets", "label": "Streets", "enabled": false, "done": false},
		],
		"step_options": [
			{"id": &"area_shape", "label": "Shape", "kind": 1, "value": shape,
				"options": ["polygon", "rectangle", "circle"]},
		],
		"params": {"area_shape": shape},
		"patterns": [],
		"counts": {},
		"quote": {"items": [], "total_cents": 0, "revision": 0},
		"issues": [],
		"can_commit": false,
		"dirty": false,
	}


func _reset_all() -> void:
	_free_host()
	_cleanup_settings()
	PlannerTips.reset_session_memory()
	var root := get_tree_root()
	if root != null:
		for node in _planner_nodes_under(root):
			if not is_instance_valid(node):
				continue
			if node is CommunityPlannerHudHost:
				ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, node)
			node.free()
	var leftover := CommunityPlannerHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, leftover)
		leftover.free()


## Every planner host and tips panel anywhere under `node`, including hosts another
## test queued for deletion.
func _planner_nodes_under(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	for raw in node.get_children():
		if not is_instance_valid(raw):
			continue
		var child := raw as Node
		if child is CommunityPlannerHudHost or child is PlannerTips:
			out.append(child)
		out.append_array(_planner_nodes_under(child))
	return out


func _make_settings(fresh := true) -> void:
	_settings_path = session_dir("ux23_settings") + "/settings.cfg"
	if fresh:
		_prepare_settings_file(_settings_path)
	_settings = GameSettings.new()
	_settings.settings_path = _settings_path
	var root := get_tree_root()
	if root != null:
		root.add_child(_settings)
	check_eq(_settings.load_settings(), OK, "throwaway settings load")


func _free_settings() -> void:
	if _settings != null and is_instance_valid(_settings):
		_settings.free()
	_settings = null


func _cleanup_settings() -> void:
	_free_settings()
	if not _settings_path.is_empty():
		_remove_settings_file(_settings_path)
		_settings_path = ""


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


func _prepare_settings_file(path: String) -> void:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	_remove_settings_file(path)


func _remove_settings_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _count_checkboxes(node: Node) -> int:
	var count := 0
	if node is CheckBox:
		count += 1
	for child in node.get_children():
		count += _count_checkboxes(child)
	return count


func _pearl_over(backdrop: Color, alpha: float) -> Color:
	var pearl := Color("f4f1ea")
	return Color(
		pearl.r * alpha + backdrop.r * (1.0 - alpha),
		pearl.g * alpha + backdrop.g * (1.0 - alpha),
		pearl.b * alpha + backdrop.b * (1.0 - alpha),
		1.0
	)


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	var lighter := maxf(la, lb)
	var darker := minf(la, lb)
	return (lighter + 0.05) / (darker + 0.05)


func _luminance(color: Color) -> float:
	var channels: Array[float] = [color.r, color.g, color.b]
	var out: Array[float] = []
	for value in channels:
		out.append(value / 12.92 if value <= 0.03928 else pow((value + 0.055) / 1.055, 2.4))
	return 0.2126 * out[0] + 0.7152 * out[1] + 0.0722 * out[2]


func test_repeated_blocking_issues_are_one_row_with_one_show_me() -> void:
	var card := PlannerReviewCard.new()
	get_tree_root().add_child(card)
	var snapshot := _snapshot(&"review")
	snapshot["issues"] = []
	for x in 3:
		(snapshot["issues"] as Array).append({
			"code": &"lot_overlap", "severity": &"blocking", "reason": "Two lots overlap.",
			"focus": Vector2(10.0 + x, 5.0),
		})
	card.setup(snapshot)
	check_eq(card.get_blocking_count(), 1, "the same problem is listed once")
	check_true(card.get_texts().has("Two lots overlap. ×3"), "with how many places (%s)" % [card.get_texts()])
	check_true(card.get_commit_button().disabled, "and still blocks Commit")
	var points: Array = []
	card.show_me.connect(func(focus: Array) -> void: points.append_array(focus))
	var button := card.find_child("ShowBlocking", true, false) as Button
	check_true(button != null, "it has a Show me")
	if button != null:
		button.pressed.emit()
	check_eq(points.size(), 3, "that frames every place")
	card.free()
