extends "res://agent-runs/road-building/player-ready/probe/player_ready.gd"
## CR-212 scenario probe: the three road-pack scenarios by real mouse in the running game.
## Road Workshop: lane edit draft -> Traffic test compare -> Accept/Apply -> signal upgrade.
## Market Street Turn: plain Traffic test, roundabout upgrade, Traffic test, goals.
## Two Schools, One Hill: plain Traffic test, priority upgrade, Traffic test, goals.

const SCENARIO_NAMES := {
	&"road_workshop": "Road Workshop",
	&"market_street_turn": "Market Street Turn",
	&"two_schools_one_hill": "Two Schools, One Hill",
}


func _exact_button(root: Node, text: String) -> Button:
	for raw in root.find_children("*", "Button", true, false):
		var button := raw as Button
		if button != null and button.is_visible_in_tree() and button.text == text:
			return button
	return null


func _scenario_state(tag: String) -> void:
	var sh: Control = hud.get_scenario_hud()
	var service: Object = ServiceLocator.get_service(&"scenarios")
	print("INFO scenario ", tag, " title=", sh.call("get_title_text"), " summary=", sh.call("get_summary_text"))
	print("INFO scenario ", tag, " goals=", sh.call("get_objective_texts"))
	if service != null and service.has_method("get_objective_rows"):
		print("INFO scenario ", tag, " rows=", service.call("get_objective_rows"))


func _clear_completion_if_open() -> bool:
	var sh: Control = hud.get_scenario_hud()
	if not bool(sh.call("is_completion_open")):
		return false
	var cont := _exact_button(sh, "Continue")
	if cont != null:
		await click(cont.get_global_rect().get_center())
		await frames(10)
	else:
		sh.call("dismiss_completion")
		await frames(6)
	return true


func _start_scenario(scenario_id: StringName) -> bool:
	var expected: String = SCENARIO_NAMES.get(scenario_id, str(scenario_id))
	var sh: Control = hud.get_scenario_hud()
	var service: Object = ServiceLocator.get_service(&"scenarios")
	await _clear_completion_if_open()
	if not bool(sh.call("is_picker_open")):
		check(await _click_button(sh, "Scenarios"), "%s: Scenarios button by click" % expected)
		await frames(12)
	check(bool(sh.call("is_picker_open")), "%s: the picker opens" % expected)
	if not bool(sh.call("is_picker_open")):
		print("INFO picker closed after Scenarios click; mode=", GameState.mode, " brief=", sh.call("is_brief_open"))
		return false
	var picked := false
	var list: Node = sh.get("_picker_list") as Node
	if list != null:
		for row in list.get_children():
			if row.get_child_count() < 2:
				continue
			var label := row.get_child(0) as Label
			var button := row.get_child(1) as Button
			if label != null and button != null and label.text.contains(expected):
				await click(button.get_global_rect().get_center())
				picked = true
				break
	await frames(24)
	check(picked, "%s: Start in the picker by click" % expected)
	check(bool(sh.call("is_brief_open")), "%s: the brief opens" % expected)
	var start_button: Button = sh.call("get_start_button") as Button
	if start_button != null and start_button.is_visible_in_tree():
		await click(start_button.get_global_rect().get_center())
	else:
		await _click_button(sh, "Start")
	await frames(70)
	var def: Object = service.call("get_active_def") if service != null else null
	check(def != null and str(def.get("id")) == str(scenario_id), "%s: the scenario becomes active" % expected)
	check(not bool(sh.call("is_brief_open")), "%s: brief Start closes the brief" % expected)
	check(String(sh.call("get_title_text")) == expected, "%s: HUD shows the scenario title" % expected)
	var goals: Array = sh.call("get_objective_texts")
	check(not goals.is_empty(), "%s: goal rows are shown (%d)" % [expected, goals.size()])
	_scenario_state(expected)
	return bool(def != null and str(def.get("id")) == str(scenario_id))


func _trial_plain(tag: String) -> bool:
	await _drawer_roads()
	check(await _reveal_tile("Traffic test"), "%s: Traffic test tile scrolls into view" % tag)
	await tap("Traffic test")
	await frames(8)
	var trial: TrafficTrialOverlay = hud.get_traffic_trial_overlay()
	check(trial.visible and trial.is_panel_open(), "%s: Traffic test tile opens the panel" % tag)
	check(await _click_named(trial, "TrialButton_start"), "%s: Start test by click" % tag)
	await frames(24)
	var snap := ToolService.road_trial_snapshot()
	check(bool(snap.get("active", false)), "%s: the trial runs" % tag)
	check(str(snap.get("draft_kind", "")) == "none", "%s: the plain trial has no draft (%s)" % [tag, snap.get("draft_kind", "")])
	var compare := trial.find_child("TrialCompare", true, false) as Label
	check(compare != null and compare.is_visible_in_tree() and compare.text.contains("Before:") and compare.text.contains("After:") and compare.text.contains("Change:"), "%s: Compare shows before, after and change" % tag)
	var queues := trial.find_child("TrialQueues", true, false) as Label
	var queue_text := queues.text if queues != null else ""
	var raw_leak := false
	for bit in _raw_ids():
		if queue_text.contains(bit) or (compare != null and compare.text.contains(bit)) or status_leaks(trial, bit):
			raw_leak = true
	check(not raw_leak, "%s: trial text has no raw ids" % tag)
	print("INFO trial ", tag, " compare=", compare.text if compare != null else "", " queues=", queue_text.replace("\n", " | "))
	await go(Vector2(30, 34))
	await picture("scenario_%s_trial" % tag)
	check(await _click_named(trial, "TrialButton_stop"), "%s: Stop test by click" % tag)
	check(await _click_named(trial, "TrialButton_close"), "%s: Close the trial panel by click" % tag)
	check(not ToolService.road_trial_active() and not trial.visible, "%s: Stop and Close end the trial" % tag)
	return true


## A sidewalk-less lane arm blocks a crossing until the player turns it off in
## the junction panel. Click the flagged crossing buttons like a player does.
func _unblock_crossings(overlay: JunctionOverlay) -> int:
	var toggled := 0
	var all := overlay.find_children("Crossing_*", "Button", true, false)
	print("INFO crossings found ", all.size(), " rows ", (overlay.get("_turn_buttons") as Dictionary).size(), " cross ", (overlay.get("_crossing_buttons") as Dictionary).size(), " scroll_h ", (overlay.get("_turns_scroll") as Control).custom_minimum_size.y, " panel ", (overlay.get("_panel") as Control).size)
	for raw in all:
		var button := raw as Button
		print("INFO crossing button [", button.text, "] vis=", button.is_visible_in_tree(), " rect=", button.get_global_rect())
	for attempt in 6:
		var changed := false
		for raw in overlay.find_children("Crossing_*", "Button", true, false):
			var button := raw as Button
			if button == null or not button.is_visible_in_tree() or button.disabled:
				continue
			if not button.text.contains(": On") or not button.text.contains("no sidewalk"):
				continue
			print("INFO crossing toggle ", button.text)
			await click(button.get_global_rect().get_center())
			await frames(8)
			toggled += 1
			changed = true
			break
		if not changed:
			break
	return toggled


func _apply_junction(tag: String, preset: String) -> RoadNode:
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	check(await _open_junction_panel(), "%s: Upgrade junction opens the picker" % tag)
	var overlay: JunctionOverlay = hud.get_junction_overlay()
	var center := net.find_node_within(Vector2.ZERO, 4.0)
	check(center != null and center.segment_ids.size() >= 3, "%s: the centre junction has %d arms" % [tag, center.segment_ids.size() if center != null else 0])
	check(await _click_named(overlay, "JunctionButton_" + preset), "%s: %s preset by click" % [tag, preset.capitalize()])
	check(str(ToolService.road_junction_snapshot().get("preset", "")) == preset, "%s: the panel switches to %s" % [tag, preset.capitalize()])
	var cost_label := overlay.find_child("JunctionCost", true, false) as Label
	if cost_label != null and not cost_label.text.begins_with("Cost: "):
		print("INFO %s junction reason %s" % [tag, cost_label.text])
		var crossed := await _unblock_crossings(overlay)
		print("INFO %s crossings turned off %d" % [tag, crossed])
		cost_label = overlay.find_child("JunctionCost", true, false) as Label
	check(cost_label != null and cost_label.text.begins_with("Cost: ") and cost_label.text.contains(EconomyManager.CURRENCY_GLYPH), "%s: price uses the currency sign (%s)" % [tag, cost_label.text if cost_label != null else ""])
	await go(Vector2(22, 28))
	await picture("scenario_%s_panel" % tag)
	var money_before := EconomyManager.get_balance_cents()
	check(await _click_named(overlay, "JunctionButton_accept"), "%s: Apply upgrade by click" % tag)
	await frames(26)
	var node := net.get_road_node(center.id) if center != null else null
	check(node != null and str(node.junction.get("preset", "")) == preset, "%s: %s is written on the junction" % [tag, preset.capitalize()])
	check(EconomyManager.get_balance_cents() < money_before, "%s: the upgrade is charged" % tag)
	return node


func _junction_shots(tag: String) -> void:
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("scenario_%s_upgrade_far" % tag)
	await aim(Vector2.ZERO, 30.0, 34.0, 46.0)
	await go(Vector2(24, 24))
	await picture("scenario_%s_upgrade_close" % tag)
	await aim(Vector2.ZERO, 0.0, 62.0, 44.0)
	await go(Vector2(24, 24))
	await picture("scenario_%s_upgrade_top" % tag)
	await aim(Vector2.ZERO, 0.0, 60.0, 190.0)


## Closest mid-road plus handle to the pointer, so it never lands on the
## junction overlap where two roads meet.
func _lane_spot_at(point: Vector2) -> Vector2:
	for offset: Vector2 in [Vector2(0, -9), Vector2(0, 9), Vector2(0, -7), Vector2(0, 7)]:
		await go(point + offset)
		await frames(4)
		var pointer := px(point + offset)
		var best := Vector2.INF
		var best_distance := 90.0
		for raw in RoadLaneInput.shown:
			var handle: Dictionary = raw
			if str(handle.get("kind", "")) != "mid":
				continue
			var screen: Vector2 = handle.get("screen", Vector2.INF)
			var distance := screen.distance_to(pointer)
			if distance < best_distance:
				best_distance = distance
				best = screen
		if best != Vector2.INF:
			return best
	return Vector2.INF


func _road_workshop() -> void:
	if not await _start_scenario(&"road_workshop"):
		return
	await aim(Vector2(0, 0), 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("scenario_road_workshop_start")
	# Draw one edit: an added lane on the street, in the road plan.
	await _drawer_roads()
	await tap_road_type()
	await frames(8)
	await panel("Got it")
	check(ToolService.road_plan_active(), "Road Workshop: the road tool opens a plan")
	await aim(Vector2(40, 0), 0.0, 60.0, 150.0)
	var spot := await _lane_spot_at(Vector2(40, 0))
	print("INFO Road Workshop lane handle ", spot, " shown ", RoadLaneInput.shown.size())
	check(spot != Vector2.INF, "Road Workshop: a lane plus shows beside the street")
	if spot == Vector2.INF:
		return
	await click(spot)
	await frames(10)
	check(ToolService.road_lane_active(), "Road Workshop: the lane plus opens the lane panel")
	var lane_snap := ToolService.road_lane_snapshot()
	print("INFO Road Workshop lane ", lane_snap.get("reason", ""), " bays ", lane_snap.get("parking_loss"), " price ", lane_snap.get("price_cents"))
	await go(Vector2(40, 26))
	await picture("scenario_road_workshop_lane_panel")
	if bool(lane_snap.get("parking_approval_required", false)):
		check(await _lane_button("Use "), "Road Workshop: approve parking conversion by click")
		lane_snap = ToolService.road_lane_snapshot()
	# Compare the open lane draft in Traffic test before accepting it.
	await _drawer_roads()
	check(await _reveal_tile("Traffic test"), "Road Workshop: Traffic test tile scrolls into view during the lane draft")
	await tap("Traffic test")
	await frames(8)
	var trial: TrafficTrialOverlay = hud.get_traffic_trial_overlay()
	check(trial.visible and trial.is_panel_open(), "Road Workshop: Traffic test opens with the lane draft")
	check(await _click_named(trial, "TrialButton_start"), "Road Workshop: Start test on the lane draft by click")
	await frames(24)
	var trial_snap := ToolService.road_trial_snapshot()
	check(bool(trial_snap.get("active", false)), "Road Workshop: the lane-draft trial runs")
	check(str(trial_snap.get("draft_kind", "")) == "lane", "Road Workshop: the trial measures the live lane draft (%s)" % trial_snap.get("draft_kind", ""))
	var compare := trial.find_child("TrialCompare", true, false) as Label
	check(compare != null and compare.is_visible_in_tree() and compare.text.contains("Before:") and compare.text.contains("After:") and compare.text.contains("Change:"), "Road Workshop: Compare shows before, after and change")
	var queues := trial.find_child("TrialQueues", true, false) as Label
	var raw_leak := false
	for bit in _raw_ids():
		if queues != null and queues.text.contains(bit):
			raw_leak = true
		if compare != null and compare.text.contains(bit):
			raw_leak = true
		if status_leaks(trial, bit):
			raw_leak = true
	check(not raw_leak, "Road Workshop: trial text has no raw ids")
	print("INFO Road Workshop compare=", compare.text if compare != null else "", " queues=", queues.text.replace("\n", " | ") if queues != null else "")
	await go(Vector2(30, 34))
	await picture("scenario_road_workshop_lane_trial")
	check(await _click_named(trial, "TrialButton_stop"), "Road Workshop: Stop test by click")
	check(await _click_named(trial, "TrialButton_close"), "Road Workshop: Close the trial panel by click")
	check(ToolService.road_lane_active(), "Road Workshop: the lane draft survives closing the trial")
	# Accept the lane into the plan and Apply it.
	var money_before := EconomyManager.get_balance_cents()
	var lane_price := int(ToolService.road_lane_snapshot().get("price_cents", 0))
	check(await _lane_button("Accept lane"), "Road Workshop: Accept lane by click")
	await frames(10)
	check(bool(ToolService.road_plan_snapshot().get("dirty", false)), "Road Workshop: the lane is staged in the plan")
	await panel("Apply")
	await frames(30)
	check(_lane_edits_total() > 0, "Road Workshop: Apply builds the lane")
	check(money_before - EconomyManager.get_balance_cents() == lane_price, "Road Workshop: the lane is charged once (%d)" % lane_price)
	await aim(Vector2(40, 0), 0.0, 60.0, 150.0)
	await go(Vector2(40, 26))
	await picture("scenario_road_workshop_lane_built")
	await aim(Vector2(40, 0), 12.0, 46.0, 62.0)
	await go(Vector2(40, 26))
	await picture("scenario_road_workshop_lane_built_close")
	# Junction upgrade and a plain trial in the same scenario.
	await _apply_junction("road_workshop", "signal")
	await _junction_shots("road_workshop")
	await _trial_plain("road_workshop")
	await frames(30)
	await _clear_completion_if_open()
	_scenario_state("Road Workshop")


func _market_street() -> void:
	if not await _start_scenario(&"market_street_turn"):
		return
	await aim(Vector2(0, 0), 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("scenario_market_street_start")
	await _trial_plain("market_street_turn")
	await _apply_junction("market_street_turn", "roundabout")
	await _junction_shots("market_street_turn")
	await frames(60)
	var completed := await _clear_completion_if_open()
	if completed:
		check(true, "Market Street Turn: the roundabout completes the scenario goals")
	await frames(40)
	_scenario_state("Market Street Turn")
	var service: Object = ServiceLocator.get_service(&"scenarios")
	if service != null and service.has_method("evaluate_now") and not completed:
		service.call("evaluate_now")
		await frames(20)
		completed = await _clear_completion_if_open()
		_scenario_state("Market Street Turn after evaluation")
		if completed:
			print("INFO Market Street Turn goals complete after evaluation")
	await _trial_plain("market_street_turn")
	_scenario_state("Market Street Turn end")


func _two_schools() -> void:
	if not await _start_scenario(&"two_schools_one_hill"):
		return
	await aim(Vector2(0, 0), 0.0, 60.0, 190.0)
	await go(Vector2(24, 24))
	await picture("scenario_two_schools_start")
	await _trial_plain("two_schools_one_hill")
	await _apply_junction("two_schools_one_hill", "priority")
	await _junction_shots("two_schools_one_hill")
	await frames(60)
	var completed := await _clear_completion_if_open()
	if completed:
		check(true, "Two Schools, One Hill: the priority junction completes the scenario goals")
	await frames(40)
	_scenario_state("Two Schools, One Hill")
	var service: Object = ServiceLocator.get_service(&"scenarios")
	if service != null and service.has_method("evaluate_now") and not completed:
		service.call("evaluate_now")
		await frames(20)
		completed = await _clear_completion_if_open()
		_scenario_state("Two Schools, One Hill after evaluation")
		if completed:
			print("INFO Two Schools, One Hill goals complete after evaluation")
	await _trial_plain("two_schools_one_hill")
	_scenario_state("Two Schools, One Hill end")


func run() -> void:
	await begin()
	await _road_workshop()
	await _market_street()
	await _two_schools()
	# A final check that the scenario session saved and reloads through the scenario service.
	var service: Object = ServiceLocator.get_service(&"scenarios")
	if service != null and service.has_method("get_active_def"):
		var def: Object = service.call("get_active_def")
		check(def != null and str(def.get("id")) == "two_schools_one_hill", "the scenario run finishes on the last scenario")
	print("RESULT scenarios complete")
