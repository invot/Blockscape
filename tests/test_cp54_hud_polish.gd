extends "res://tests/TestCase.gd"
## CP5.4 Community Planner HUD polish (lane H).
##
## First-run tips advance on the right snapshot changes and never take world input,
## dismissal is remembered for the session, every visible button has a tooltip that
## names its shortcut where one exists, the keyboard focus chain follows the visual
## order, issue chips read as sentences with a verb fix, reduced motion leaves no
## fade running, and the shell fits 1280x720, 1920x1080 and 2560x1440.

var _host: CommunityPlannerHudHost = null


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
			&"select_step", &"set_param", &"select_pattern", &"vary_seed", &"undo", &"redo", \
			&"commit", &"confirm_commit", &"discard", &"apply_preset":
				pass
			_:
				return false
		planner_state_changed.emit()
		return true


# --- onboarding tips --------------------------------------------------------


func test_tips_advance_on_snapshot_state() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _tips_snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var tips := host.get_hud().get_tips()
	check_true(tips != null, "the HUD owns a tips panel")
	if tips == null:
		_free_host()
		return
	check_true(tips.visible, "a first run shows the first tip")
	check_eq(tips.get_tip_id(), &"draw_area", "the first tip is draw an area")
	check_eq(tips.get_tip_count(), 3, "the sequence has three tips")
	check_eq(tips.get_progress_text(), "1 of 3", "the tip states its place in the sequence")

	# An unrelated snapshot change (the quote) does not advance the sequence.
	fake.snapshot["quote"] = {"total_cents": 2_000_000, "items": []}
	fake.planner_state_changed.emit()
	check_eq(tips.get_tip_id(), &"draw_area", "a quote change leaves the tip alone")

	# Closing the boundary is what the first tip waits for.
	fake.snapshot["step"] = &"access"
	fake.snapshot["steps"][0]["done"] = true
	fake.planner_state_changed.emit()
	check_eq(tips.get_tip_id(), &"accept_entry", "a closed area advances to accept an entry")

	# An explicit flag is enough even before the step moves.
	fake.snapshot["entry_accepted"] = true
	fake.planner_state_changed.emit()
	check_eq(tips.get_tip_id(), &"pick_pattern", "an accepted entry advances to pick a pattern")

	fake.snapshot["pattern_chosen"] = true
	fake.planner_state_changed.emit()
	check_false(tips.visible, "picking a pattern retires the third tip and the sequence")
	check_eq(tips.get_done_count(), 3, "all three tips are complete")
	_free_host()


## CP5.4 review-fix: a generated street network is not an accepted entry, and a
## positive area count is not a closed boundary. Explicit fields win; counts and step
## order only answer for a legacy snapshot that publishes none of them.
func test_tips_do_not_advance_on_generated_streets_without_an_entry() -> void:
	PlannerTips.reset_session_memory()
	var tips := PlannerTips.new()
	get_tree_root().add_child(tips)
	tips.reset()
	tips.apply_snapshot({
		"active": true,
		"step": &"streets",
		"steps": [
			{"id": &"area", "done": true},
			{"id": &"access", "done": false},
			{"id": &"streets", "done": false},
		],
		"counts": {"area_m2": 38_000.0, "street_m": 1_450.0},
		"entries": [],
	})
	check_eq(
		tips.get_tip_id(),
		&"accept_entry",
		"generated streets with no entry do not claim one"
	)

	tips.reset()
	tips.apply_snapshot({
		"active": true,
		"step": &"lots",
		"steps": [
			{"id": &"area", "done": true},
			{"id": &"access", "done": false},
			{"id": &"streets", "done": false},
		],
	})
	check_eq(
		tips.get_tip_id(),
		&"accept_entry",
		"moving steps does not claim an accepted entry"
	)

	tips.reset()
	tips.apply_snapshot({
		"active": true,
		"step": &"area",
		"steps": [{"id": &"area", "done": false}],
		"counts": {"area_m2": 38_000.0},
	})
	check_eq(
		tips.get_tip_id(),
		&"draw_area",
		"a positive area count does not close the boundary"
	)

	# Legacy shape: no steps, no entries, no flags -> counts still answer.
	tips.reset()
	tips.apply_snapshot({"active": true, "step": &"streets", "counts": {"street_m": 1_450.0}})
	check_eq(
		tips.get_tip_id(),
		&"pick_pattern",
		"a legacy snapshot without steps falls back to counts"
	)
	tips.free()


func test_tips_never_consume_world_input() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	_apply_snapshot_to_hud(host, fake)
	var tips := hud.get_tips()
	check_eq(tips.mouse_filter, Control.MOUSE_FILTER_IGNORE, "a drag over the tips reaches the map")
	check_false(tips.is_processing_input(), "the tips panel does not process pointer input")
	check_false(tips.is_processing_unhandled_input(), "the tips panel captures no keys")
	check_false(hud.is_modal_open(), "the tips are not a modal")
	var skip := tips.get_skip_button()
	check_true(skip != null, "the tips offer a Skip control")
	if skip != null:
		check_eq(skip.mouse_filter, Control.MOUSE_FILTER_STOP, "only the Skip button stops a click")
		check_eq(skip.focus_mode, Control.FOCUS_ALL, "Skip is keyboard reachable")
		check_true(skip.get_global_rect().size.x < 160.0, "Skip is a small control, not a scrim")
	# The panel sits above the bottom panel and never covers the world's centre.
	hud.layout_for_size(Vector2(1280, 720))
	var tips_rect := Rect2(tips.position, tips.size)
	check_true(tips_rect.size.x <= PlannerTips.MAX_WIDTH + 0.5, "the tips stay a side note")
	check_true(tips_rect.end.y < hud.get_panels()[4].position.y, "the tips leave the bottom panel free")
	check_true(not tips_rect.has_point(Vector2(640.0, 400.0)), "the map centre is untouched")
	_free_host()


func test_dismissal_is_remembered_for_the_session() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var tips := host.get_hud().get_tips()
	check_true(tips.visible, "the tips start visible")
	tips.dismiss()
	check_true(tips.is_dismissed(), "dismissing hides the sequence")
	check_true(PlannerTips.is_dismissed_for_session(), "the session remembers the dismissal")
	_free_host()

	# Reopening the planner inside the same app session does not replay the tips.
	var second := _make_host()
	if second == null:
		return
	var again := FakeSession.new()
	again.snapshot = _snapshot(&"area")
	check_true(second.bind_session(again), "the planner reopens")
	check_false(second.get_hud().get_tips().visible, "a new HUD keeps the session's dismissal")
	_free_host()

	# A new game (or a test) clears the memory.
	PlannerTips.reset_session_memory()
	check_false(PlannerTips.is_dismissed_for_session(), "the reset clears the session memory")
	var third := _make_host()
	if third == null:
		return
	var fresh := FakeSession.new()
	fresh.snapshot = _snapshot(&"area")
	check_true(third.bind_session(fresh), "the planner opens again")
	check_true(third.get_hud().get_tips().visible, "a cleared session shows the tips again")
	_free_host()


func test_reduced_motion_skips_the_fade() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"area")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var tips := hud.get_tips()
	PlannerTips.reset_session_memory()
	tips.reset()
	hud.set_reduced_motion(true)
	check_true(hud.is_reduced_motion(), "the HUD reports reduced motion")
	tips.apply_snapshot({"active": true, "step": &"area"})
	check_true(tips.visible, "the tip still appears under reduced motion")
	check_false(tips.is_fade_running(), "reduced motion starts no tween")
	check_almost(tips.modulate.a, 1.0, 0.001, "the tip is opaque immediately")
	hud.set_reduced_motion(false)
	check_false(hud.is_reduced_motion(), "full motion can be restored")
	_free_host()


## The real mounted session publishes `steps[].done` for the area and a `false` done
## for Access/Streets until an entry or pattern is actually accepted. The tips must
## follow those published fields, not a probe double, and must not advance on step
## order alone (CP5.4 review-fix).
func test_tips_follow_the_real_session_milestones() -> void:
	_reset()
	var packed := load("res://systems/community/CommunityRoot.tscn") as PackedScene
	check_true(packed != null, "CommunityRoot.tscn loads")
	if packed == null:
		return
	var root := packed.instantiate() as CommunityRoot
	get_tree_root().add_child(root)
	# Main mounts the HUD host in the real game; this test mounts the same public host
	# before arming so CommunityRoot's _bind_hud finds it.
	check_true(CommunityPlannerHudHost.ensure(get_tree_root()) != null, "a planner host is mounted")
	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(&"tool:community_planner", null)
	var session := root.session
	check_true(session != null and session.is_active(), "the real session opens")
	var host := CommunityPlannerHudHost.find_registered()
	check_true(host != null and host.is_bound(), "the real HUD host binds to the real session")
	if session == null or host == null:
		root.free()
		return
	var tips := host.get_hud().get_tips()
	check_eq(tips.get_tip_id(), &"draw_area", "the real session starts on draw an area")

	check_true(
		session.request_planner_action(&"load_plan", {"plan": _closed_plan_snapshot()}),
		"a closed plan loads through the real session"
	)
	check_true(
		session.get_planner_snapshot()["steps"][0]["done"],
		"the session publishes steps[area].done for a closed boundary"
	)
	check_eq(tips.get_tip_id(), &"accept_entry", "the published area flag advances the tip")

	check_false(
		session.request_planner_action(&"select_step", {"step": &"streets"}),
		"Streets refuses while no entry is accepted"
	)
	check_eq(
		session.get_last_refusal(),
		"Pick at least one entry point first.",
		"the real session publishes the exact entry refusal"
	)
	check_false(
		session.get_planner_snapshot()["steps"][1]["done"],
		"the session publishes no accepted entry yet"
	)
	check_eq(
		tips.get_tip_id(),
		&"accept_entry",
		"a refused Streets press does not claim an accepted entry"
	)
	check_true(
		session.apply_edit(
			{"kind": &"set_entries", "entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}]},
			"Entry"
		),
		"an entry is accepted on the real session"
	)
	check_true(
		session.request_planner_action(&"select_pattern", {"pattern": &"curving"}),
		"a pattern is picked on the real session"
	)
	check_true(
		session.request_planner_action(&"select_step", {"step": &"lots"}),
		"Lots opens on the real session once the entry is accepted"
	)
	check_ne(
		tips.get_tip_id(),
		&"accept_entry",
		"the accepted entry retires the tip"
	)

	# Skip persists across a host rebuild inside this app session.
	session.request_planner_action(&"load_plan", {"plan": _closed_plan_snapshot()})
	tips.reset()
	host.refresh()
	check_true(tips.visible, "a fresh plan shows the tips again")
	tips.dismiss()
	check_true(PlannerTips.is_dismissed_for_session(), "Skip is remembered for the session")
	host.free()
	check_true(
		CommunityPlannerHudHost.ensure_for_session(session),
		"a new host binds the same real session"
	)
	var second := CommunityPlannerHudHost.find_registered()
	if second != null:
		check_false(
			second.get_hud().get_tips().visible,
			"the rebuilt host keeps the session's dismissal"
		)
		# Reduced motion settles immediately on the real snapshot.
		PlannerTips.reset_session_memory()
		var third := second.get_hud().get_tips()
		third.reset()
		second.get_hud().set_reduced_motion(true)
		second.refresh()
		check_true(third.visible, "reduced motion still shows the tip")
		check_false(third.is_fade_running(), "reduced motion starts no tween")
		check_almost(third.modulate.a, 1.0, 0.001, "reduced motion is opaque at once")
		second.get_hud().set_reduced_motion(false)
	root.free()


# --- tooltips and focus -----------------------------------------------------


func test_every_button_has_a_tooltip() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	for step in [&"area", &"streets", &"lots", &"review"]:
		fake.snapshot["step"] = step
		fake.planner_state_changed.emit()
		hud.layout_for_size(Vector2(1280, 720))
		var buttons: Array[Button] = []
		_collect_buttons(hud, buttons)
		check_true(buttons.size() > 8, "%s exposes its controls" % step)
		for button in buttons:
			check_true(
				not button.tooltip_text.strip_edges().is_empty(),
				"%s on %s has a tooltip" % [button.name, step]
			)
	# The commit modal's controls carry tooltips too.
	fake.snapshot = _snapshot(&"review")
	fake.planner_state_changed.emit()
	hud.get_commit_button().pressed.emit()
	var modal_buttons: Array[Button] = []
	_collect_buttons(hud.get_modal(), modal_buttons)
	check_true(modal_buttons.size() >= 2, "the modal exposes its buttons")
	for button in modal_buttons:
		check_true(
			not button.tooltip_text.strip_edges().is_empty(),
			"%s in the modal has a tooltip" % button.name
		)
	var commit_button := hud.get_commit_button()
	check_true(commit_button.tooltip_text.contains("Enter"), "Commit names its shortcut")
	check_true(hud.get_undo_button().tooltip_text.contains("Ctrl+Z"), "Undo names its shortcut")
	check_true(
		hud.get_redo_button().tooltip_text.contains("Ctrl+Shift+Z"),
		"Redo names its shortcut"
	)
	check_true(hud.get_discard_button().tooltip_text.contains("Esc"), "Discard names its shortcut")
	check_true(
		hud.get_context_action_button(&"delete").tooltip_text.contains("Del"),
		"Delete in the context menu names Del"
	)
	_free_host()


func test_focus_order_matches_visual_order() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	# Both undo and redo enabled, so neither is skipped as a disabled control.
	fake.snapshot["can_redo"] = true
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	hud.layout_for_size(Vector2(1280, 720))
	var order := hud.get_focus_order()
	check_true(order.size() > 10, "the visible controls are in the order")
	var seen: Dictionary = {}
	for control in order:
		check_false(seen.has(control), "%s appears once" % control.name)
		seen[control] = true
		check_true(control.is_visible_in_tree(), "%s is visible in the order" % control.name)
		check_true(control.focus_mode != Control.FOCUS_NONE, "%s can take focus" % control.name)

	# The chain is real: focus_next and focus_previous follow the order and wrap.
	for index in order.size():
		var next := order[(index + 1) % order.size()]
		var previous := order[(index - 1 + order.size()) % order.size()]
		check_eq(
			order[index].get_node_or_null(order[index].focus_next),
			next,
			"focus_next chains %s" % order[index].name
		)
		check_eq(
			order[index].get_node_or_null(order[index].focus_previous),
			previous,
			"focus_previous chains %s" % order[index].name
		)

	# Visual bands: quote pill first, then the rail top-to-bottom, then the tips,
	# then the bottom panel and its footer.
	check_eq(order[0], hud.get_quote_expand_button(), "the quote pill is first (top centre)")
	var rail := hud.get_step_rail()
	var rail_indices: Array[int] = []
	for id in rail.get_step_ids():
		var button := rail.get_step_button(id)
		if button != null and button.is_visible_in_tree():
			rail_indices.append(order.find(button))
	check_eq(rail_indices.size(), 6, "all six step chips are in the order")
	for index in range(1, rail_indices.size()):
		check_true(rail_indices[index] == rail_indices[index - 1] + 1, "the rail runs top to bottom")
	var skip_index := order.find(hud.get_tips().get_skip_button())
	check_true(skip_index > rail_indices.back(), "the tips follow the rail")
	check_true(
		hud.get_tips().get_global_rect().position.y + 0.5
			>= rail.get_step_button(&"area").get_global_rect().position.y,
		"the tips sit at or below the rail's top"
	)
	check_true(order.find(hud.get_commit_button()) > skip_index, "the footer follows the tips")
	var undo := order.find(hud.get_undo_button())
	var redo := order.find(hud.get_redo_button())
	var discard := order.find(hud.get_discard_button())
	var commit := order.find(hud.get_commit_button())
	check_true(undo >= 0 and undo < redo, "Undo comes before Redo")
	check_true(redo < discard, "Redo comes before Discard")
	check_true(discard < commit, "Discard comes before Commit")
	var content_top: float = hud.get_panels()[4].position.y
	check_true(
		hud.get_commit_button().get_global_rect().position.y >= content_top,
		"the footer is inside the bottom panel"
	)

	# Review adds the name field and hides the Streets-only pattern cards.
	fake.snapshot["step"] = &"review"
	fake.planner_state_changed.emit()
	var review := hud.get_focus_order()
	check_true(review.has(hud.get_name_field()), "the Review name field joins the order")
	check_false(review.has(hud.get_pattern_card(&"grid")), "hidden pattern cards leave the order")
	_free_host()


# --- issue copy -------------------------------------------------------------


func test_issue_chips_are_sentences_with_a_verb_fix() -> void:
	check_eq(
		CommunityPlannerHud.issue_sentence({"reason": "3 lots are narrower than 9 m"}),
		"3 lots are narrower than 9 m.",
		"the chip is a sentence with a full stop"
	)
	check_eq(
		CommunityPlannerHud.issue_fix_label({"code": &"too_narrow", "reason": "3 lots are narrower"}),
		"Merge them",
		"a narrow lot offers a verb fix"
	)
	check_eq(
		CommunityPlannerHud.issue_fix_label({"code": &"coverage", "reason": "A block has a gap"}),
		"Re-tile the block",
		"a coverage issue offers re-tiling"
	)
	check_eq(
		CommunityPlannerHud.issue_fix_label({"code": &"other", "reason": "Something odd"}),
		"Fix it",
		"an unknown issue still offers a verb"
	)
	check_eq(
		CommunityPlannerHud.issue_fix_label({"code": &"x", "fix": {"label": "Widen"}}),
		"Widen",
		"a descriptor fix keeps the session's own verb"
	)
	check_eq(
		CommunityPlannerHud.grouped_digits("12000 lots on 9.1 m and 950 homes"),
		"12,000 lots on 9.1 m and 950 homes",
		"counts use grouped digits and decimal measures are untouched"
	)

	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"review")
	fake.snapshot["issues"] = [
		{"code": &"too_narrow", "severity": &"advisory",
			"reason": "3 lots are narrower than 9 m", "fix": true, "target_key": &"lot_3"},
	]
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	var row := hud.find_child("Issue_too_narrow", true, false)
	check_true(row != null, "the issue renders a row")
	if row != null:
		var label := row.get_child(1) as Label
		check_true(label != null, "the row has its sentence label")
		if label != null:
			check_eq(label.text, "3 lots are narrower than 9 m.", "the row reads as a sentence")
	var fix := hud.get_issue_fix_button(&"too_narrow")
	check_true(fix != null, "the row keeps its one-click fix")
	if fix != null:
		check_eq(fix.text, "Merge them", "the fix button carries the verb")
		check_true(fix.tooltip_text.length() > 0, "the verb fix explains itself")
	_free_host()


# --- layout and contrast ----------------------------------------------------


func test_layout_holds_at_three_resolutions() -> void:
	_reset()
	var host := _make_host()
	if host == null:
		return
	var fake := FakeSession.new()
	fake.snapshot = _snapshot(&"streets")
	check_true(host.bind_session(fake), "the planner session binds")
	var hud := host.get_hud()
	for size: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		hud.set_bottom_inset(64.0)
		hud.layout_for_size(size)
		var label := "%dx%d" % [int(size.x), int(size.y)]
		var panels := hud.get_panel_rects()
		check_eq(panels.size(), 5, "%s keeps the five docked panels" % label)
		for panel in panels:
			check_true(panel.position.x >= -0.5, "%s: no panel leaves the left edge" % label)
			check_true(panel.position.y >= -0.5, "%s: no panel leaves the top edge" % label)
			check_true(panel.end.x <= size.x + 0.5, "%s: no panel leaves the right edge" % label)
			check_true(panel.end.y <= size.y + 0.5, "%s: no panel leaves the bottom edge" % label)
		var rail_rect := panels[0]
		var quote_rect := panels[1]
		var content_rect := panels[4]
		var hint_rect := panels[3]
		check_almost(content_rect.end.y, size.y - 64.0, 0.5, "%s: the panel docks above the bar" % label)
		check_almost(hint_rect.end.y, content_rect.position.y, 0.5, "%s: the hint strip follows" % label)
		var tips := hud.get_tips()
		var tips_rect := Rect2(tips.position, tips.size)
		check_true(tips.visible, "%s: the tips are on screen" % label)
		check_true(tips_rect.end.x <= size.x + 0.5, "%s: the tips fit the width" % label)
		check_true(tips_rect.end.y <= content_rect.position.y + 0.5, "%s: the tips clear the panel" % label)
		check_true(tips_rect.position.x >= rail_rect.end.x - 0.5, "%s: the tips clear the rail" % label)
		check_true(tips_rect.end.y <= size.y + 0.5, "%s: the tips fit the height" % label)
		check_true(quote_rect.end.y < rail_rect.end.y, "%s: the quote pill stays above the rail" % label)
		check_true(rail_rect.size.x <= size.x * 0.20 + 1.0, "%s: the rail keeps its share" % label)
	# The tips never widen past their cap on a huge screen.
	hud.layout_for_size(Vector2(2560, 1440))
	check_true(hud.get_tips().size.x <= PlannerTips.MAX_WIDTH + 0.5, "the tips stay a side note")
	hud.set_bottom_inset(0.0)
	_free_host()


func test_contrast_over_snow_grass_and_water() -> void:
	for backdrop: Color in [Color("eaf2f8"), Color("7fa05a"), Color("2e6e8e")]:
		var fill := _pearl_over(backdrop, 0.90)
		check_true(
			_contrast(Tokens.TEXT_900, fill) >= 4.5,
			"the tip and issue body clears 4.5:1 over %s" % backdrop
		)
		check_true(
			_contrast(Tokens.INK_800, fill) >= 4.5,
			"the small copy clears 4.5:1 over %s" % backdrop
		)
		check_true(
			_contrast(Tokens.TEXT_500, fill) >= 3.0,
			"the captions stay legible over %s" % backdrop
		)


# --- helpers ----------------------------------------------------------------


## Tips are driven by step completion, not by a full generated plan: a first run at
## the Area step has no counts yet, so this fixture stays minimal and grows the way a
## real session does.
## A 40 x 40 m closed boundary, CCW in (x, z), as the real session's load_plan reads it.
func _closed_plan_snapshot() -> Dictionary:
	var plan := CommunityPlan.new()
	var points: Array[Vector2] = [
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40),
	]
	for index in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % points.size()]
		plan.edges.append(edge)
	plan.sanitise()
	return plan.to_snapshot()


func _tips_snapshot(step: StringName) -> Dictionary:
	return {
		"active": true,
		"step": step,
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": false},
			{"id": &"access", "label": "Access", "enabled": false, "done": false},
			{"id": &"streets", "label": "Streets", "enabled": false, "done": false},
		],
		"quote": {"items": [], "total_cents": 0},
	}


func _apply_snapshot_to_hud(host: CommunityPlannerHudHost, fake: FakeSession) -> void:
	fake.planner_state_changed.emit()
	host.get_hud().layout_for_size(Vector2(1280, 720))


func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node == null:
		return
	for child in node.get_children():
		var button := child as Button
		if button != null and button.is_visible_in_tree():
			out.append(button)
		_collect_buttons(child, out)


func _reset() -> void:
	_free_host()
	PlannerTips.reset_session_memory()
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


func _snapshot(step: StringName) -> Dictionary:
	return {
		"active": true,
		"step": step,
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": step != &"area"},
			{"id": &"access", "label": "Access", "enabled": true,
				"done": step in [&"streets", &"lots", &"review"]},
			{"id": &"streets", "label": "Streets", "enabled": true, "done": step == &"review"},
			{"id": &"lots", "label": "Lots", "enabled": true, "done": false},
			{"id": &"gaps_alleys", "label": "Gaps & Alleys", "enabled": true, "done": false},
			{"id": &"zones", "label": "Zones", "enabled": true, "done": false},
		],
		"params": {"lot_width_m": 15.2, "block_count": 4.0},
		"param_specs": [
			{
				"id": &"lot_width_m", "label": "Lot width", "kind": "slider",
				"value": 15.2, "min_value": 9.1, "max_value": 36.5, "step": 0.1, "unit": "m",
				"hint": "Frontage of a generated lot",
			},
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
		],
		"hint": "Pick a pattern, then drag a node",
		"can_undo": true,
		"can_redo": false,
		"can_commit": true,
		"dirty": true,
		"seed": 12,
		"name": "Riverside",
		"presets": [{"id": &"classic", "label": "Classic", "description": "Grid streets, 15 m lots"}],
		"selection": {},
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
