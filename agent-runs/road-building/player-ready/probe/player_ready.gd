extends "res://agent-runs/build-mode/wave-11/BM11.6.evidence/probe/plan.gd"
## CR-212 windowed probe: the three road-pack features by real mouse in the running game.
## Added lane drawn and staged into the road plan (Accept, plan Undo/Redo, Apply, district Undo);
## junction upgrade picker, names, currency sign, signal/priority drawn on the slab;
## traffic trial Start / Compare / Fast / Replay / Stop / Close with readable queue lines.


func _click_button(root: Node, text: String) -> bool:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not button.disabled and button.text.begins_with(text):
			await click(button.get_global_rect().get_center())
			await frames(8)
			return true
	return false


func _click_named(root: Node, node_name: String) -> bool:
	var node := root.find_child(node_name, true, false) as Button
	if node == null or not node.is_visible_in_tree() or node.disabled:
		print("INFO missing button ", node_name)
		return false
	await click(node.get_global_rect().get_center())
	await frames(8)
	return true


func _lane_button(text: String) -> bool:
	for button: Button in hud.get_road_lane_overlay().find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and not button.disabled and button.text.begins_with(text):
			await click(button.get_global_rect().get_center())
			await frames(8)
			return true
	print("INFO no lane button ", text)
	return false


func _draw_road(from: Vector2, to: Vector2) -> void:
	await go(from)
	await tick(from)
	await go(to)
	await tick(to)


func _lane_edits_total() -> int:
	var total := 0
	for segment in net.get_segments():
		total += segment.lane_edits.size()
	return total


func _raw_ids() -> Array[String]:
	var out: Array[String] = []
	for node in net.get_nodes():
		out.append(str(node.id))
	for segment in net.get_segments():
		out.append(str(segment.id))
	return out


func _visible_texts(root: Node) -> Array[String]:
	var out: Array[String] = []
	for node in root.find_children("*", "Label", true, false):
		var label := node as Label
		if label.is_visible_in_tree():
			out.append(label.text)
	for node in root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.is_visible_in_tree():
			out.append(button.text)
	return out


func _pick_lane_handle() -> Vector2:
	await go(Vector2(30, 9))
	var best := Vector2.INF
	for raw in RoadLaneInput.shown:
		var handle: Dictionary = raw
		if int(handle.get("side", 0)) != 1:
			continue
		if str(handle.get("kind", "")) == "mid":
			return to_screen(handle["world"] as Vector3)
		if best == Vector2.INF:
			best = to_screen(handle["world"] as Vector3)
	if best == Vector2.INF:
		for raw in RoadLaneInput.shown:
			var handle: Dictionary = raw
			if int(handle.get("side", 0)) == 1:
				return to_screen(handle["world"] as Vector3)
	print("INFO no lane handle at pointer, shown ", RoadLaneInput.shown.size())
	return best


func _pick_marker(id: StringName) -> Vector2:
	var overlay: JunctionOverlay = hud.get_junction_overlay()
	for marker in overlay.get_pick_markers():
		if str(marker.get("id", "")) == str(id):
			return marker.get("screen", Vector2.INF) as Vector2
	return Vector2.INF


## Reopens the drawer on Landscape > Roads with the same mouse click a player uses
## on the active Terrain button (or the Roads tab when another category is showing).
func _drawer_roads() -> void:
	if GameState.mode != GameState.Mode.LANDSCAPE:
		await mode(GameState.Mode.LANDSCAPE)
	var flyout: FlyoutDrawer = hud.get_flyout()
	if not flyout.is_open():
		await mode(GameState.Mode.LANDSCAPE)
		await frames(10)
	if not flyout.is_open():
		print("INFO drawer would not open")
		return
	if flyout.get_active_tab_id() != &"roads":
		await tap("Roads")
	await frames(6)


func _tile_shown(label: String) -> bool:
	var flyout: FlyoutDrawer = hud.get_flyout()
	var clip := flyout._tiles.get_global_rect().grow(-6.0)
	for node in tiles():
		if words(node) == label:
			return clip.has_point((node as Control).get_global_rect().get_center())
	return false


## A real player scrolls the tile row with the forward chevron until the tile shows.
func _reveal_tile(label: String) -> bool:
	var flyout: FlyoutDrawer = hud.get_flyout()
	for i in 14:
		if _tile_shown(label):
			return true
		var forward := flyout._scroll_forward
		if forward == null or not forward.is_visible_in_tree():
			break
		await click(forward.get_global_rect().get_center())
		await frames(8)
	if _tile_shown(label):
		return true
	for i in 14:
		if _tile_shown(label):
			return true
		var back := flyout.get("_scroll_back") as Control
		if back == null or not back.is_visible_in_tree():
			break
		await click(back.get_global_rect().get_center())
		await frames(8)
	return _tile_shown(label)


func _open_junction_panel() -> bool:
	await _drawer_roads()
	check(await _reveal_tile("Upgrade junction"), "the Upgrade junction tile scrolls into view")
	await tap("Upgrade junction")
	await frames(6)
	var overlay: JunctionOverlay = hud.get_junction_overlay()
	if not overlay.is_picking():
		print("INFO junction picker did not open")
		return false
	var marker := Vector2.INF
	for raw in overlay.get_pick_markers():
		var row: Dictionary = raw
		marker = row.get("screen", Vector2.INF) as Vector2
		if str(row.get("label", "")).contains("roads"):
			break
	if marker == Vector2.INF:
		print("INFO no junction marker")
		return false
	await click(marker)
	await frames(10)
	return ToolService.road_junction_active()


func run() -> void:
	await begin()
	var world_aim := Vector2.ZERO
	await aim(world_aim, 0.0, 60.0, 190.0)
	await open_roads()
	await tap_road_type()
	await panel("Got it")
	check(ToolService.road_plan_active(), "road plan open for the street layout")
	# A T junction: west-east street and a south arm meeting at the origin.
	await _draw_road(Vector2(-62, 0), Vector2(62, 0))
	await _draw_road(Vector2(0, -52), Vector2(0, 0.6))
	await go(Vector2(20, 27))
	await picture("01_plan_layout")
	var plan_before := ToolService.road_plan_snapshot()
	print("INFO layout items ", (plan_before.get("items", []) as Array).size(), " reason ", plan_before.get("reason", ""))
	check(await panel("Apply"), "layout Apply by click")
	await frames(30)
	var center := net.find_node_within(Vector2.ZERO, 4.0)
	check(center != null and center.segment_ids.size() >= 3, "the T junction exists: %d arms" % (center.segment_ids.size() if center != null else 0))
	await aim(world_aim, 0.0, 60.0, 190.0)
	await picture("02_roads_built")
	await aim(Vector2(18, 0), 12.0, 46.0, 62.0)
	await go(Vector2(24, 28))
	await picture("02b_street_plain_close")
	await aim(world_aim, 0.0, 60.0, 190.0)

	# --- Feature 1: added lane by real mouse, staged in the road plan ---------
	await open_roads()
	await tap_road_type()
	await frames(8)
	check(ToolService.road_plan_active(), "a fresh road plan is open for the lane")
	await aim(Vector2(18, 0), 0.0, 60.0, 150.0)
	var spot := await _pick_lane_handle()
	print("INFO lane handle at ", spot, " shown ", RoadLaneInput.shown.size())
	check(spot != Vector2.INF, "a lane plus shows beside the street")
	await click(spot)
	await frames(10)
	check(ToolService.road_lane_active(), "the lane plus opens the lane panel")
	var lane_snap := ToolService.road_lane_snapshot()
	print("INFO lane ", lane_snap.get("reason", ""), " side ", lane_snap.get("side"), " bays ", lane_snap.get("parking_loss"), " price ", lane_snap.get("price_cents"))
	await go(Vector2(18, 25))
	await picture("03_lane_panel")
	if bool(ToolService.road_lane_snapshot().get("parking_approval_required", false)):
		check(await _lane_button("Use "), "approve parking conversion by click")
	lane_snap = ToolService.road_lane_snapshot()
	var lane_price := int(lane_snap.get("price_cents", 0))
	var money_before := EconomyManager.get_balance_cents()
	var state_before := net.capture_state()
	check(bool(lane_snap.get("can_apply", false)), "the lane can be accepted: %s" % [lane_snap.get("reason", "")])
	check(await _lane_button("Accept lane"), "Accept lane by click")
	await frames(10)
	var staged := ToolService.road_plan_snapshot()
	check(bool(staged.get("dirty", false)), "the lane is staged in the road plan (not built yet)")
	check(net.capture_state() == state_before, "nothing is built before plan Apply")
	var items: Array = staged.get("items", [])
	check(not items.is_empty() and str((items[items.size() - 1] as Dictionary).get("kind", "")) == "lane", "the plan lists the added lane item")
	var plan_hud := hud.get_road_plan_hud()
	var texts: Array = plan_hud.get_texts() if plan_hud != null else []
	print("INFO plan texts ", texts)
	check(int(EconomyManager.get_balance_cents()) == money_before, "nothing is charged before plan Apply")
	await go(Vector2(18, 30))
	await picture("04_lane_staged")
	check(await panel("Undo"), "plan Undo by click")
	await frames(6)
	check(not bool(ToolService.road_plan_snapshot().get("dirty", true)), "plan Undo takes the lane step back")
	await picture("05_lane_undone")
	check(await panel("Redo"), "plan Redo by click")
	await frames(6)
	check(bool(ToolService.road_plan_snapshot().get("dirty", false)), "plan Redo brings the lane back")
	check(await panel("Apply"), "plan Apply by click")
	await frames(30)
	check(_lane_edits_total() > 0, "Apply builds the lane on the district road")
	check(money_before - EconomyManager.get_balance_cents() == lane_price, "the lane is charged once: %d" % lane_price)
	await aim(Vector2(18, 0), 0.0, 60.0, 150.0)
	await go(Vector2(18, 28))
	await picture("06_lane_built")
	await aim(Vector2(18, 0), 12.0, 46.0, 62.0)
	await go(Vector2(24, 28))
	await picture("06b_lane_built_close")
	check(net.capture_state() != state_before, "the district changed with the built lane")
	CommandStack.undo()
	await frames(12)
	check(_lane_edits_total() == 0 and EconomyManager.get_balance_cents() == money_before, "district Undo reverts and refunds the lane")
	await picture("07_lane_undone_district")
	CommandStack.redo()
	await frames(12)
	check(_lane_edits_total() > 0 and money_before - EconomyManager.get_balance_cents() == lane_price, "district Redo restores the lane and charge")
	await picture("08_lane_after_redo")

	# --- Feature 2: junction upgrade opened from Landscape > Roads ------------
	await aim(world_aim, 0.0, 60.0, 190.0)
	await _drawer_roads()
	check(await _reveal_tile("Upgrade junction"), "the Upgrade junction tile scrolls into view")
	await tap("Upgrade junction")
	await frames(8)
	var junction_overlay: JunctionOverlay = hud.get_junction_overlay()
	check(junction_overlay.is_picking(), "Upgrade junction tile opens the map picker")
	await go(Vector2(10, 20))
	await picture("09_junction_pick")
	center = net.find_node_within(Vector2.ZERO, 4.0)
	check(center != null, "centre junction is still there")
	var marker_spot := await _pick_marker(center.id) if center != null else Vector2.INF
	check(marker_spot != Vector2.INF, "the picker marks the centre junction")
	await click(marker_spot)
	await frames(10)
	check(ToolService.road_junction_active(), "clicking the marker opens the junction upgrade panel")
	check(await _click_named(junction_overlay, "JunctionButton_signal"), "Signal preset by click")
	check(str(ToolService.road_junction_snapshot().get("preset", "")) == "signal", "the panel switches to Signal")
	await go(Vector2(22, 28))
	await picture("10_junction_signal_panel")
	var junction_texts := _visible_texts(junction_overlay)
	var leaked := false
	for arm_id in ToolService.road_junction_snapshot().get("arm_ids", []):
		for text in junction_texts:
			if text.contains(str(arm_id)):
				leaked = true
				print("INFO id in junction text ", text)
	check(not leaked, "junction panel shows readable names, no raw ids")
	var cost_text := ""
	var cost_label := junction_overlay.find_child("JunctionCost", true, false) as Label
	if cost_label != null:
		cost_text = cost_label.text
	print("INFO junction cost ", cost_text)
	check(cost_text.begins_with("Cost: ") and cost_text.contains(EconomyManager.CURRENCY_GLYPH), "junction price uses the currency sign")
	var money_junction := EconomyManager.get_balance_cents()
	check(await _click_named(junction_overlay, "JunctionButton_accept"), "Apply upgrade by click")
	await frames(24)
	check(str(net.get_road_node(center.id).junction.get("preset", "")) == "signal", "the signal upgrade is written on the junction")
	check(EconomyManager.get_balance_cents() < money_junction, "the upgrade is charged")
	await aim(world_aim, 0.0, 55.0, 120.0)
	await go(Vector2(24, 24))
	await picture("11_junction_signal_built")
	await aim(Vector2(0, 0), 30.0, 34.0, 46.0)
	await go(Vector2(24, 24))
	await picture("12_junction_signal_close")
	await aim(Vector2(0, 0), 0.0, 62.0, 44.0)
	await go(Vector2(24, 24))
	await picture("12b_junction_signal_top")
	await aim(world_aim, 0.0, 60.0, 190.0)

	# A second upgrade: priority, so its stop lines and diamond show in 3D too.
	check(await _open_junction_panel(), "picker reopens on the upgraded junction")
	check(await _click_named(junction_overlay, "JunctionButton_priority"), "Priority preset by click")
	check(await _click_named(junction_overlay, "JunctionButton_accept"), "Apply priority upgrade by click")
	await frames(20)
	check(str(net.get_road_node(center.id).junction.get("preset", "")) == "priority", "priority is written on the junction")
	await aim(Vector2(0, 0), 30.0, 34.0, 46.0)
	await go(Vector2(24, 24))
	await picture("13_junction_priority_close")
	await aim(Vector2(0, 0), 0.0, 62.0, 44.0)
	await go(Vector2(24, 24))
	await picture("13b_junction_priority_top")
	await aim(world_aim, 0.0, 60.0, 190.0)

	# --- Feature 3: traffic trial with an open junction draft -------------------
	check(await _open_junction_panel(), "picker opens again for the trial draft")
	check(await _click_named(junction_overlay, "JunctionButton_signal"), "Signal preset chosen as a draft")
	check(str(ToolService.road_junction_snapshot().get("preset", "")) == "signal", "draft signal is planned")
	await _drawer_roads()
	check(await _reveal_tile("Traffic test"), "the Traffic test tile scrolls into view")
	await tap("Traffic test")
	await frames(8)
	var trial: TrafficTrialOverlay = hud.get_traffic_trial_overlay()
	check(trial.visible and trial.is_panel_open(), "Traffic test tile opens the trial panel")
	await picture("14_trial_idle")
	check(await _click_named(trial, "TrialButton_start"), "Start test by click")
	await frames(24)
	var trial_snap := ToolService.road_trial_snapshot()
	check(bool(trial_snap.get("active", false)), "Start calls road_trial_begin")
	check(str(trial_snap.get("draft_kind", "")) == "junction", "the trial measures the junction draft")
	var compare := trial.find_child("TrialCompare", true, false) as Label
	check(compare != null and compare.is_visible_in_tree() and compare.text.contains("Before:") and compare.text.contains("After:") and compare.text.contains("Change:"), "Compare shows before, after and change")
	print("INFO compare ", compare.text if compare != null else "")
	var queues := trial.find_child("TrialQueues", true, false) as Label
	check(queues != null and not queues.text.is_empty(), "queue lines are listed")
	print("INFO queues ", queues.text if queues != null else "")
	var raw_leak := false
	for bit in _raw_ids():
		if queues != null and queues.text.contains(bit):
			raw_leak = true
			print("INFO raw id in queues ", bit)
		if compare != null and compare.text.contains(bit):
			raw_leak = true
		if status_leaks(trial, bit):
			raw_leak = true
	check(not raw_leak, "trial panel text never prints a raw id")
	await go(Vector2(30, 34))
	await picture("15_trial_running")
	check(await _click_named(trial, "TrialButton_compare"), "Compare toggle by click")
	check(compare != null and not compare.is_visible_in_tree(), "Compare hides its lines when toggled off")
	await picture("16_trial_compare_off")
	check(await _click_named(trial, "TrialButton_compare"), "Compare toggle again by click")
	check(compare != null and compare.is_visible_in_tree(), "Compare shows its lines again")
	check(await _click_named(trial, "TrialButton_fast"), "Fast by click")
	check(absf(float(ToolService.road_trial_snapshot().get("playback_speed", 0.0)) - 8.0) < 0.001, "Fast switches playback to 8x")
	await frames(12)
	await picture("17_trial_fast")
	var serial_before := int(ToolService.road_trial_snapshot().get("serial", 0))
	trial.set_progress(30.0)
	check(await _click_named(trial, "TrialButton_replay"), "Replay by click")
	print("INFO replay progress ", trial.get_progress(), " serial ", ToolService.road_trial_snapshot().get("serial", 0), " before ", serial_before)
	check(trial.get_progress() < 5.0, "Replay restarts the measured run")
	check(await _click_named(trial, "TrialButton_stop"), "Stop test by click")
	await frames(10)
	check(not ToolService.road_trial_active(), "Stop ends the trial")
	check(trial.visible and trial.is_panel_open(), "the panel stays open after Stop")
	check(trial.get_queues().is_empty() and trial.get_samples().is_empty(), "Stop clears the markers")
	await picture("18_trial_stopped")
	check(await _click_named(trial, "TrialButton_close"), "Close by click")
	check(not trial.visible, "Close puts the trial panel away")
	# Cancel the junction draft.
	check(await _click_named(junction_overlay, "JunctionButton_cancel"), "Cancel the junction draft by click")
	await frames(6)
	check(not ToolService.road_junction_active(), "the junction draft is closed")

	# A plain trial (no draft) starts and stops from the same tile too.
	await _drawer_roads()
	check(await _reveal_tile("Traffic test"), "the Traffic test tile is reachable again")
	await tap("Traffic test")
	await frames(6)
	check(await _click_named(trial, "TrialButton_start"), "Start a plain trial by click")
	await frames(16)
	var plain_snap := ToolService.road_trial_snapshot()
	check(bool(plain_snap.get("active", false)) and str(plain_snap.get("draft_kind", "")) == "none", "the plain trial measures the current district")
	await go(Vector2(30, 34))
	await picture("19_trial_plain")
	check(await _click_named(trial, "TrialButton_stop"), "Stop the plain trial by click")
	check(await _click_named(trial, "TrialButton_close"), "Close the plain trial panel")
	# Save/load of the built lane and junction record.
	var saved_state := net.save_state()
	var loaded := RoadNetwork.new()
	check(loaded.load_state(saved_state) == OK, "the built district saves and loads")
	var lane_rows := 0
	var signal_kept := false
	for segment in loaded.get_segments():
		lane_rows += segment.lane_edits.size()
	for node in loaded.get_nodes():
		if node != null and str(node.junction.get("preset", "")) == "priority":
			signal_kept = true
	check(lane_rows > 0, "reload keeps the built lane rows")
	check(signal_kept, "reload keeps the junction upgrade record")
	loaded.free()
	print("RESULT player_ready complete")


func status_leaks(root: Node, bit: String) -> bool:
	var status := root.find_child("TrialStatus", true, false) as Label
	return status != null and status.text.contains(bit)
