extends "res://tests/TestCase.gd"
## CP4.4 Review, commit confirmation, drafts and the community overview (lane H).
##
## Drives the real HUD host with a fake session: the confirm modal sends the exact
## quote_revision, a refused confirm comes back as "The plan's cost changed" over the
## numbers the session republished, the close flow sends keep_draft or discard, the
## preset row sends apply_preset, the Review name field sends set_name, and the
## Community flyout lists two fake communities plus a draft whose rows carry the right
## ids. No control writes to a service; the session is the only receiver.

var _host: CommunityPlannerHudHost = null
var _communities: FakeCommunities = null
var _parcels: FakeParcels = null


class FakeSession:
	extends RefCounted
	signal planner_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []
	## True makes confirm_commit re-prepare, publish a higher quote and refuse.
	var refuse_confirm := false
	## True refuses confirm_commit at the same revision (insufficient funds, a gate).
	var refuse_hard := false
	var last_refusal := "Not enough funds for this plan."

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func get_last_refusal() -> String:
		return last_refusal

	func request_planner_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"commit":
				return true
			&"confirm_commit":
				if refuse_hard:
					return false
				if refuse_confirm:
					# The world moved: the command re-prepares, gets a different quote and
					# refuses rather than charging the revision the player saw (DESIGN §8).
					var confirm: Dictionary = snapshot.get("commit_confirm", {})
					confirm["items"] = [
						{"label": "Streets", "cents": 1_350_000},
						{"label": "Lot survey", "cents": 150_000},
					]
					confirm["total_cents"] = 1_500_000
					confirm["quote_revision"] = 42
					snapshot["commit_confirm"] = confirm
					planner_state_changed.emit()
					return false
				snapshot["commit_confirm"] = {}
				return true
			&"keep_draft", &"discard":
				snapshot["active"] = false
				planner_state_changed.emit()
				return true
			&"set_name":
				snapshot["name"] = str(payload.get("name", ""))
				planner_state_changed.emit()
				return true
			&"apply_preset":
				snapshot["preset"] = payload.get("preset", &"")
				return true
			&"select_step":
				snapshot["step"] = payload.get("step", snapshot.get("step", &"review"))
				planner_state_changed.emit()
				return true
			_:
				return false


class FakeCommunities:
	extends Node

	var plans: Array = []
	var drafts: Array = []

	func get_communities() -> Array:
		return plans

	func get_drafts() -> Array:
		return drafts


class FakeParcels:
	extends Node

	var by_community: Dictionary = {}

	func community_parcels(community_id: StringName) -> Array:
		var rows: Variant = by_community.get(community_id, [])
		return rows if rows is Array else []


# --- commit confirmation ----------------------------------------------------

func test_confirm_modal_sends_the_exact_quote_revision() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_commit_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"commit", "Commit first asks the session for the quote")
	check_true(hud.is_modal_open(), "the confirm modal opens")
	check_true(hud.get_modal_title_text().contains("Commit"), "the modal states what it does")
	check_eq(hud.get_modal_confirm_button().text, "Commit", "the primary button is Commit")
	check_eq(hud.get_modal_cancel_button().text, "Back", "the secondary button is Back")

	var lines := hud.get_modal_line_texts()
	var joined := " | ".join(lines)
	check_true(joined.contains(HudFormat.format_money(1_250_000)), "the total is the integer cents quote")
	check_true(joined.contains(HudFormat.format_money(8_750_000)), "the balance after is shown")
	check_true(joined.contains("Streets"), "the line items are listed")

	check_eq(hud.get_advisory_checkbox_count(), 1, "one advisory gets one acknowledge box")
	check_false(hud.is_modal_confirm_enabled(), "Confirm waits for the acknowledgement")
	var check_box := hud.get_advisory_checkbox(0)
	if check_box != null:
		check_true(check_box.text.contains("narrower than 9 m"), "the box states the advisory")
		check_box.button_pressed = true
	check_true(hud.is_modal_confirm_enabled(), "acknowledging enables Confirm")

	hud.get_modal_confirm_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"confirm_commit", "the modal sends confirm_commit")
	check_eq(fake.requests.back()["payload"], {"quote_revision": 41}, "the exact quote revision travels")
	check_false(hud.is_modal_open(), "the modal closes after confirming")
	_free_host()


func test_acknowledge_all_clears_every_advisory_and_the_gate() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.snapshot["commit_confirm"]["advisories"] = [
		{"code": &"narrow_lots", "reason": "3 lots are narrower than 9 m"},
		{"code": &"short_frontage", "reason": "2 lots have under 9 m of frontage"},
		{"code": &"steep_grades", "reason": "1 street crosses a 12% grade"},
	]
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_commit_button().pressed.emit()
	check_eq(hud.get_advisory_checkbox_count(), 3, "three advisories get three rows")
	var all_check := hud.get_acknowledge_all_checkbox()
	check_true(all_check != null, "multiple advisories offer one acknowledge-all control")
	if all_check != null:
		check_eq(all_check.text, "Acknowledge all 3 advisories", "the control states the count")
		check_false(all_check.button_pressed, "it starts unticked while the list is unticked")
	check_false(hud.is_modal_confirm_enabled(), "Confirm starts blocked")

	if all_check != null:
		all_check.button_pressed = true
	for index in hud.get_advisory_checkbox_count():
		var row := hud.get_advisory_checkbox(index)
		check_true(row != null and row.button_pressed, "advisory %d is acknowledged" % index)
	check_true(hud.is_modal_confirm_enabled(), "a single tick unblocks Confirm")

	# Unticking one row closes the gate again and unticks the collective control.
	var second := hud.get_advisory_checkbox(1)
	if second != null:
		second.button_pressed = false
	check_false(hud.is_modal_confirm_enabled(), "one unticked advisory blocks Confirm again")
	if all_check != null:
		check_false(all_check.button_pressed, "the collective control follows the list")

	if all_check != null:
		all_check.button_pressed = true
	hud.get_modal_confirm_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"confirm_commit", "the acknowledgement unlocks the commit")
	_free_host()


func test_a_new_quote_resets_the_acknowledge_all_control() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.snapshot["commit_confirm"]["advisories"] = [
		{"code": &"narrow_lots", "reason": "3 lots are narrower than 9 m"},
		{"code": &"short_frontage", "reason": "2 lots have under 9 m of frontage"},
	]
	fake.refuse_confirm = true
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_commit_button().pressed.emit()
	var all_check := hud.get_acknowledge_all_checkbox()
	if all_check != null:
		all_check.button_pressed = true
	check_true(hud.is_modal_confirm_enabled(), "confirming is possible before the change")
	hud.get_modal_confirm_button().pressed.emit()

	check_true(hud.is_commit_modal_changed(), "the republished quote reopens the modal")
	var fresh := hud.get_acknowledge_all_checkbox()
	check_true(fresh != null, "the acknowledge-all control is rebuilt with the new quote")
	if fresh != null:
		check_false(fresh.button_pressed, "the new quote starts unacknowledged")
	check_false(hud.is_modal_confirm_enabled(), "a changed quote re-blocks Confirm")
	_free_host()


func test_issue_rows_render_every_supported_fix_type() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.snapshot["issues"] = [
		{"code": &"bool_fix", "severity": &"advisory", "reason": "A bool fix",
			"fix": true, "target_key": &"lot_1"},
		{"code": &"descriptor_fix", "severity": &"advisory", "reason": "A descriptor fix",
			"fix": {"kind": &"auto", "label": "Fix it"}, "target": &"lot_2"},
		{"code": &"string_fix", "severity": &"advisory", "reason": "A string fix",
			"fix": "auto_fix", "target_id": &"lot_3"},
		{"code": &"no_fix", "severity": &"advisory", "reason": "No fix", "fix": false},
		{"code": &"absent_fix", "severity": &"advisory", "reason": "No fix key"},
	]
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	check_eq(hud.get_issue_row_count(), 5, "every issue renders a row")
	check_true(hud.get_issue_fix_button(&"bool_fix") != null, "a bool fix renders Fix")
	check_true(hud.get_issue_fix_button(&"descriptor_fix") != null, "a descriptor fix renders Fix")
	check_true(hud.get_issue_fix_button(&"string_fix") != null, "a string fix renders Fix")
	check_true(hud.get_issue_fix_button(&"no_fix") == null, "fix=false renders no Fix")
	check_true(hud.get_issue_fix_button(&"absent_fix") == null, "a missing fix renders no Fix")

	var fix := hud.get_issue_fix_button(&"descriptor_fix")
	if fix != null:
		fix.pressed.emit()
	check_eq(fake.requests.back()["action"], &"fix_issue", "Fix sends fix_issue")
	check_eq(fake.requests.back()["payload"]["code"], &"descriptor_fix", "the payload names the issue")
	check_eq(fake.requests.back()["payload"]["target_key"], &"lot_2", "the `target` spelling reaches the payload")
	_free_host()


func test_thirty_five_advisories_keep_the_footer_reachable() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	var advisories: Array = []
	for index in 35:
		advisories.append({
			"code": StringName("advisory_%d" % index),
			"reason": "Advisory %d: a lot is narrower than the minimum" % (index + 1),
		})
	fake.snapshot["commit_confirm"]["advisories"] = advisories
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))

	hud.get_commit_button().pressed.emit()
	check_eq(hud.get_advisory_checkbox_count(), 35, "all 35 advisories are listed")
	var scroll := hud.get_advisory_scroll()
	check_true(scroll != null and scroll.visible, "the advisory list has its own scroll")
	if scroll != null:
		check_true(
			scroll.get_combined_minimum_size().y <= CommunityPlannerHud.MAX_ADVISORY_HEIGHT + 0.5,
			"the list is bounded to the cap"
		)
		var list := scroll.get_child(0) as Control
		check_true(
			list != null and list.get_combined_minimum_size().y > scroll.get_combined_minimum_size().y,
			"35 rows are taller than the window, so they scroll"
		)
	var card := hud.get_modal_card()
	check_true(card != null, "the modal card exists")
	if card != null:
		check_true(
			card.get_combined_minimum_size().y <= 720.0,
			"the card stays inside 720p with 35 advisories"
		)
	var all_check := hud.get_acknowledge_all_checkbox()
	check_true(all_check != null, "the acknowledge-all control is pinned above the scroll")
	check_false(hud.is_modal_confirm_enabled(), "Confirm starts blocked")
	var confirm := hud.get_modal_confirm_button()
	confirm.grab_focus()
	check_true(confirm.has_focus(), "the footer keeps keyboard focus reachable")
	if all_check != null:
		all_check.button_pressed = true
	check_true(hud.is_modal_confirm_enabled(), "one tick acknowledges all 35")
	_free_host()


func test_a_hard_refusal_does_not_claim_a_cost_change() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.refuse_hard = true
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_commit_button().pressed.emit()
	var box := hud.get_advisory_checkbox(0)
	if box != null:
		box.button_pressed = true
	hud.get_modal_confirm_button().pressed.emit()

	check_eq(fake.requests.back()["action"], &"confirm_commit", "the refusal was a refused confirm")
	check_false(hud.is_modal_open(), "a hard refusal does not reopen the modal")
	check_false(hud.is_commit_modal_changed(), "the HUD does not claim the cost changed")
	check_eq(hud.get_commit_notice_text(), "", "no changed-cost banner is shown")
	check_eq(
		hud.get_status_text(),
		"Not enough funds for this plan.",
		"the session's own refusal reason is kept"
	)
	_free_host()


func test_refused_confirm_shows_the_changed_cost_and_new_numbers() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.refuse_confirm = true
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_commit_button().pressed.emit()
	var check_box := hud.get_advisory_checkbox(0)
	if check_box != null:
		check_box.button_pressed = true
	hud.get_modal_confirm_button().pressed.emit()

	check_eq(fake.requests.back()["action"], &"confirm_commit", "the refusal was a refused confirm")
	check_true(hud.is_modal_open(), "the modal comes back instead of closing the planner")
	check_true(hud.is_commit_modal_changed(), "the HUD knows the cost moved")
	check_eq(hud.get_commit_notice_text(), "The plan's cost changed", "the banner says so in words")
	var joined := " | ".join(hud.get_modal_line_texts())
	check_true(joined.contains(HudFormat.format_money(1_500_000)), "the new total is shown")
	check_false(joined.contains(HudFormat.format_money(1_250_000)), "the stale total is gone")
	check_eq(host.get_hud().get_status_text(), "The plan's cost changed.", "the hint strip repeats it")

	check_eq(hud.get_advisory_checkbox_count(), 1, "the advisories are re-read with the new quote")
	check_false(hud.is_modal_confirm_enabled(), "the new numbers need a fresh acknowledgement")
	var again := hud.get_advisory_checkbox(0)
	if again != null:
		again.button_pressed = true
	hud.get_modal_confirm_button().pressed.emit()
	check_eq(
		fake.requests.back()["payload"],
		{"quote_revision": 42},
		"re-confirming sends the republished revision, never the stale one"
	)
	_free_host()


# --- close flow -------------------------------------------------------------

func test_close_flow_sends_keep_draft() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_discard_button().pressed.emit()
	check_true(hud.is_modal_open(), "Close asks first")
	check_true(hud.get_modal_title_text().contains("Discard"), "the close modal names what it does")
	var extra := hud.get_modal_extra_button()
	check_true(extra != null and extra.visible, "the close flow offers a third choice")
	check_eq(extra.text if extra != null else "", "Keep draft", "the third choice is Keep draft")
	check_eq(hud.get_modal_cancel_button().text, "Cancel", "Cancel backs out with no intent")

	extra.pressed.emit()
	check_eq(fake.requests.back()["action"], &"keep_draft", "Keep draft sends keep_draft")
	check_eq(fake.requests.back()["payload"], {}, "keep_draft carries no payload")
	check_false(hud.is_modal_open(), "the modal is gone")
	check_false(host.is_bound(), "keeping a draft closes the planner")
	_free_host()


func test_close_flow_sends_discard() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_discard_button().pressed.emit()
	hud.get_modal_confirm_button().pressed.emit()
	check_eq(fake.requests.back()["action"], &"discard", "Discard sends discard")
	check_eq(fake.requests.back()["payload"], {}, "discard carries no payload")
	check_false(host.is_bound(), "Discard closes the planner")
	_free_host()


func test_close_cancel_sends_nothing() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	hud.get_discard_button().pressed.emit()
	var before := fake.requests.size()
	hud.get_modal_cancel_button().pressed.emit()
	check_false(hud.is_modal_open(), "Cancel closes the modal")
	check_eq(fake.requests.size(), before, "Cancel sends nothing")
	check_true(host.is_bound(), "Cancel stays in the planner")
	_free_host()


# --- presets ----------------------------------------------------------------

func test_presets_render_and_send_apply_preset() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()

	check_eq(hud.get_visible_presets(), 2, "the Streets step shows the published presets")
	var card := hud.get_preset_card(&"classic")
	check_true(card != null, "a preset renders a thumbnail card")
	if card != null:
		check_eq(card.id, &"classic", "the card carries the preset id")
		check_true(card.tooltip_text.contains("15 m"), "the description is the tooltip")
		card.pressed.emit()
	check_eq(fake.requests.back()["action"], &"apply_preset", "a preset press sends apply_preset")
	check_eq(fake.requests.back()["payload"]["preset"], &"classic", "the payload names the preset")
	check_eq(fake.requests.back()["payload"]["id"], &"classic", "the CP1.5 id spelling rides along")

	hud.select_step(&"review")
	check_eq(hud.get_visible_presets(), 0, "presets belong to Streets only")
	_free_host()


func test_an_empty_preset_list_keeps_the_row_hidden() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	fake.snapshot["presets"] = []
	check_true(host.bind_session(fake), "the planner session binds")
	check_eq(host.get_hud().get_visible_presets(), 0, "no presets means no row")
	_free_host()


# --- name -------------------------------------------------------------------

func test_name_defaults_from_the_registry_and_sends_set_name() -> void:
	_reset()
	_register_fakes()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var field := hud.get_name_field()
	check_true(field != null, "Review has a name field")
	if field == null:
		_free_host()
		return
	check_eq(field.text, "Community 3", "two committed communities default the next name to 3")

	field.text = "Riverside"
	field.text_submitted.emit("Riverside")
	check_eq(fake.requests.back()["action"], &"set_name", "editing the name sends set_name")
	check_eq(fake.requests.back()["payload"], {"name": "Riverside"}, "the payload is the typed name")

	var before := fake.requests.size()
	field.text_submitted.emit("Riverside")
	check_eq(fake.requests.size(), before, "an unchanged name sends nothing")
	_free_host()


# --- community overview -----------------------------------------------------

func test_overview_lists_two_communities_and_both_actions() -> void:
	_reset()
	_register_fakes()
	# The pure builder, with only the overview key: this test owns the row shape, and a
	# live context would reach the road catalog, whose facade can outlive its network
	# between suites (ui/world_read.gd).
	var tabs := FlyoutContent.tabs_for(&"community", {
		"community_overviews": CommunityOverview.rows(),
	})
	var rows: Array = []
	for tab in tabs:
		if not (tab is Dictionary):
			continue
		if StringName(str((tab as Dictionary).get("id", &""))) == &"communities":
			rows = (tab as Dictionary).get("rows", []) as Array
	var cards: Array = []
	for row in rows:
		if row is Dictionary and StringName(str((row as Dictionary).get("kind", &""))) == &"card":
			cards.append(row)
	check_eq(cards.size(), 3, "two committed communities and one draft render")

	var first: Dictionary = cards[0] if cards.size() > 0 else {}
	check_eq(str(first.get("title", "")), "Sunny Park", "the row shows the community's name")
	var summary := str(first.get("description", ""))
	check_true(summary.contains("2 lots"), "the row counts its lots: %s" % summary)
	check_true(summary.contains("1 built"), "the row counts the built lots")
	check_true(summary.contains("850 m²"), "the row sums the lot area")

	var edit_action := StringName(str((first.get("actions", []) as Array)[0].get("id", &"")))
	var delete_action := StringName(str((first.get("actions", []) as Array)[1].get("id", &"")))
	check_community_action(edit_action, &"edit_community", &"community_1", "Edit")
	check_community_action(delete_action, &"delete_community", &"community_1", "Delete")

	var second: Dictionary = cards[1] if cards.size() > 1 else {}
	check_eq(str(second.get("title", "")), "Cedar Row", "the second community is listed too")
	var second_delete := StringName(str((second.get("actions", []) as Array)[1].get("id", &"")))
	check_community_action(second_delete, &"delete_community", &"community_2", "Delete")

	var draft: Dictionary = cards[2] if cards.size() > 2 else {}
	check_eq(str(draft.get("title", "")), "Mill Creek (draft)", "the draft is marked as one")
	var resume := StringName(str((draft.get("actions", []) as Array)[0].get("id", &"")))
	check_community_action(resume, &"resume_draft", &"draft_1", "Resume")
	_unregister_fakes()


## Replays what the drawer does: the row's action id, the `launch:` relay, then the
## bus. The received id must decompose to the action and the community id.
func check_community_action(row_action: StringName, action: StringName, id: StringName, label: String) -> void:
	var prefix := String(FlyoutContent.LAUNCH_ACTION_PREFIX)
	check_true(String(row_action).begins_with(prefix), "%s rides the launch relay" % label)
	var bus_action := StringName(String(row_action).trim_prefix(prefix))
	var received: Array[StringName] = []
	var listener := func(action_id: StringName, _target: Object) -> void:
		received.append(action_id)
	EventBus.action_requested.connect(listener)
	EventBus.action_requested.emit(bus_action, null)
	EventBus.action_requested.disconnect(listener)
	check_eq(received.back() if not received.is_empty() else &"", bus_action, "%s reaches the bus" % label)
	var parts := FlyoutContent.community_action_parts(bus_action)
	check_eq(parts.get("action", &""), action, "%s names its action" % label)
	check_eq(parts.get("community_id", &""), id, "%s names community %s" % [label, id])


# --- fixtures ---------------------------------------------------------------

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
		"params": {},
		"param_specs": [],
		"patterns": [],
		"counts": {"lots": 24},
		"quote": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"revision": 12,
		},
		"commit_confirm": {
			"items": [{"label": "Streets", "cents": 1_100_000}, {"label": "Lot survey", "cents": 150_000}],
			"total_cents": 1_250_000,
			"balance_after_cents": 8_750_000,
			"advisories": [{"code": &"narrow_lots", "reason": "3 lots are narrower than 9 m"}],
			"quote_revision": 41,
		},
		"issues": [],
		"hint": "Read the issues and the quote, then commit.",
		"can_undo": true,
		"can_redo": false,
		"can_commit": true,
		"dirty": true,
		"is_revision": false,
		"seed": 12,
		"name": "",
		"presets": [
			{"id": &"classic", "label": "Classic", "description": "Grid streets, 15 m lots"},
			{"id": &"courtyard", "label": "Courtyard", "description": "Courts and rear alleys"},
		],
		"selection": {},
	}


func _register_fakes() -> void:
	_unregister_fakes()
	_communities = FakeCommunities.new()
	_communities.name = "CP44FakeCommunities"
	_communities.plans = [
		{"id": &"community_1", "name": "Sunny Park", "key_to_parcel_ids": {}},
		{"id": &"community_2", "name": "Cedar Row", "key_to_parcel_ids": {}},
	]
	_communities.drafts = [{"id": &"draft_1", "name": "Mill Creek", "key_to_parcel_ids": {}}]
	get_tree_root().add_child(_communities)
	_parcels = FakeParcels.new()
	_parcels.name = "CP44FakeParcels"
	_parcels.by_community = {
		&"community_1": [
			{"area_m2": 400.0, "building_ids": []},
			{"area_m2": 450.0, "building_ids": [&"bld_1"]},
		],
		&"community_2": [{"area_m2": 500.0, "building_ids": []}],
	}
	get_tree_root().add_child(_parcels)
	ServiceLocator.register(&"communities", _communities)
	ServiceLocator.register(&"parcels", _parcels)


func _unregister_fakes() -> void:
	if _communities != null:
		if is_instance_valid(_communities):
			ServiceLocator.unregister(&"communities", _communities)
			_communities.free()
		_communities = null
	if _parcels != null:
		if is_instance_valid(_parcels):
			ServiceLocator.unregister(&"parcels", _parcels)
			_parcels.free()
		_parcels = null


func _reset() -> void:
	_free_host()
	_unregister_fakes()
	var leftover := CommunityPlannerHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(CommunityPlannerHudHost.SERVICE_KEY, leftover)
		leftover.visible = false
		if not leftover.is_queued_for_deletion():
			leftover.free()
	CommandStack.clear()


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
