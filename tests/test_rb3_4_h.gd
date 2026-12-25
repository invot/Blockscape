extends "res://tests/TestCase.gd"
## RB3.4 lane H: teaching HUD, first-run guide, snap labels, controls and curve actions.

const PLAN_SCENE := "res://ui/road_building/road_plan_hud.tscn"


class FakeCurveTool extends ToolBase:
	var state: Dictionary = {}
	var options_set: Array = []
	var intents: Array = []
	var began := 0

	func _init() -> void:
		tool_id = &"road"
		display_name = "Roads"
		state = _clean()

	func begin_road_plan() -> void:
		began += 1

	func road_plan_snapshot() -> Dictionary:
		return state.duplicate(true)

	func road_plan_history(_redo: bool) -> bool:
		return true

	func road_plan_command() -> EditorCommand:
		return null

	func curve_intent(action: StringName) -> bool:
		intents.append(action)
		return true

	func get_option_specs() -> Array[ToolOption]:
		var specs: Array[ToolOption] = []
		var mode := ToolOption.new()
		mode.id = &"mode"
		mode.label = "Mode"
		mode.kind = ToolOption.Kind.SELECT
		mode.value = 0
		mode.options = PackedStringArray(["Straight", "Curve", "Map entry"])
		specs.append(mode)
		var angle := ToolOption.new()
		angle.id = &"angle_step"
		angle.label = "Angle"
		angle.kind = ToolOption.Kind.SELECT
		angle.value = int(state.get("angle_step", 0))
		angle.options = PackedStringArray(["45", "90", "Free"])
		angle.unit = "°"
		specs.append(angle)
		return specs

	func set_option(id: StringName, value: Variant) -> void:
		options_set.append([id, value])
		match id:
			&"snap":
				state["grid"] = bool(value)
			&"magnets":
				state["magnets"] = bool(value)
			&"free":
				state["free"] = bool(value)
			&"guides":
				state["guides"] = bool(value)
			&"angle_step":
				state["angle_step"] = int(value)

	static func _clean() -> Dictionary:
		return {
			"dirty": false, "can_undo": false, "can_redo": false, "cost_cents": 0,
			"reason": "", "revision": 1, "length_m": 0.0, "worst_grade_pct": 0.0,
			"affected_owners": [], "pending_nodes": [], "items": [], "grid": false,
			"magnets": true, "guides": true, "free": false, "snap_source": &"free",
			"curve": false, "can_straighten": false, "can_finish": false,
			"bend_grip": {}, "grips": [], "angle_step": 0,
		}


func _crowded_state() -> Dictionary:
	var state := FakeCurveTool._clean()
	state["dirty"] = true
	state["can_undo"] = true
	state["can_finish"] = true
	state["can_straighten"] = true
	state["cost_cents"] = 900000
	state["length_m"] = 140.0
	state["worst_grade_pct"] = 5.0
	state["snap_source"] = &"guide"
	state["pending_nodes"] = [
		{"id": &"rn_a", "position": Vector3(0, 0, 0), "degree": 1},
		{"id": &"rn_b", "position": Vector3(20, 0, 8), "degree": 2},
	]
	state["bend_grip"] = {
		"kind": &"bend", "role": &"bend", "position": Vector3(20, 0, 8),
		"radius": 1.6, "editable": true,
	}
	state["grips"] = [
		{"kind": &"start", "role": &"continue", "position": Vector3(0, 0, 0)},
		{"kind": &"bend", "role": &"bend", "position": Vector3(20, 0, 8), "radius": 1.6},
		{"kind": &"corner", "role": &"bend", "position": Vector3(30, 0, 14)},
		{"kind": &"through", "role": &"bend", "position": Vector3(40, 0, 10)},
		{"kind": &"end", "role": &"continue", "position": Vector3(60, 0, 4)},
		{"kind": &"continue", "role": &"continue", "position": Vector3(60, 0, 4)},
	]
	state["items"] = [
		{"cost_cents": 100000, "length_m": 40.0, "worst_grade_pct": 2.0, "affected_owners": []},
		{"cost_cents": 150000, "length_m": 30.0, "worst_grade_pct": 3.0, "affected_owners": []},
		{"cost_cents": 200000, "length_m": 28.0, "worst_grade_pct": 4.0, "affected_owners": ["seg_1"]},
		{"cost_cents": 180000, "length_m": 24.0, "worst_grade_pct": 4.5, "affected_owners": []},
		{"cost_cents": 270000, "length_m": 1.5, "worst_grade_pct": 5.0, "affected_owners": ["seg_a"]},
	]
	return state


func _force_layout(node: Node) -> void:
	if node is Container:
		(node as Container).notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child in node.get_children():
		_force_layout(child)


func _reset() -> void:
	if ToolService.road_plan_active():
		ToolService.road_plan_intent(&"discard")
		if ToolService.road_plan_active():
			ToolService.deactivate()
	ToolService.deactivate()
	ToolService.cancel()
	CommandStack.clear()
	SelectionService.clear_selection()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.BUILD)
	RoadMapGuide.reset_memory()
	WorldRefs.current = null


func _make_hud() -> RoadPlanHud:
	var packed := load(PLAN_SCENE) as PackedScene
	check_true(packed != null, "road plan HUD scene loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as RoadPlanHud
	check_true(hud != null, "scene instantiates RoadPlanHud")
	if hud == null:
		return null
	hud.theme = ThemeBuilder.build()
	get_tree_root().add_child(hud)
	hud.dock(Vector2(1440, 900), Tokens.BOTTOM_PANEL_H)
	return hud


func _key(code: int, ctrl: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	event.ctrl_pressed = ctrl
	return event


func test_view_model_hints_snaps_warnings_and_dock() -> void:
	check_eq(RoadPlanHud.snap_text(&"node"), "Snap: Road node", "node label")
	check_eq(RoadPlanHud.snap_text(&"anchor"), "Snap: Bend anchor", "anchor label")
	check_eq(RoadPlanHud.snap_text(&"guide"), "Snap: Tangent guide", "guide label")
	check_eq(RoadPlanHud.snap_text(&"tangent"), "Snap: Tangent guide", "tangent label")
	check_eq(RoadPlanHud.snap_text(&"grid"), "Snap: Grid", "grid label")
	check_eq(RoadPlanHud.snap_text(&"road"), "Snap: Road centre", "road label")
	check_eq(RoadPlanHud.snap_text(&"free"), "Snap: Free draw", "free label")
	check_eq(RoadPlanHud.snap_text(&"grip"), "Snap: Bend grip", "grip label")
	check_eq(RoadPlanHud.snap_text(&"continue"), "Snap: Continue ring", "continue label")
	check_true(RoadPlanHud.snap_cue(&"grid") != RoadPlanHud.snap_cue(&"node"), "shape cue differs by snap")
	check_true(RoadPlanHud.snap_cue(&"free") != RoadPlanHud.snap_cue(&"guide"), "free and guide cues differ")
	check_true(RoadPlanHud.snap_tip(&"grid").contains("grid"), "grid tip explains")

	var clean := FakeCurveTool._clean()
	check_false(RoadPlanHud.hint_text(clean).is_empty(), "clean plan has a first hint")
	var pending := clean.duplicate(true)
	pending["pending_nodes"] = [{"id": &"rn_1", "position": Vector3.ZERO}]
	check_true(RoadPlanHud.hint_text(pending).contains("bend"), "pending hint asks for the next bend")
	pending["can_straighten"] = true
	check_true(RoadPlanHud.hint_text(pending).contains("Straighten"), "curve hint offers Straighten")
	var refused := pending.duplicate(true)
	refused["reason"] = "This bend is too tight for the road width."
	check_true(RoadPlanHud.hint_text(refused).contains("Can't place"), "blocked hint repeats the reason")
	check_true(RoadPlanHud.repair_advice(refused).contains("Straighten"), "tight bend repair advice")
	var short_reason := clean.duplicate(true)
	short_reason["reason"] = "Roads need to be at least 2 m long. Drag farther."
	check_true(RoadPlanHud.repair_advice(short_reason).contains("2 m"), "short road repair advice")
	check_eq(RoadPlanHud.repair_advice(clean), "", "clean plan has no repair advice")

	var crowded := _crowded_state()
	check_true(RoadPlanHud.metrics_text(crowded).contains("1.6 m"), "local bend radius")
	check_true(RoadPlanHud.metrics_text(crowded).contains("1.5 m"), "local span length")
	check_true(RoadPlanHud.short_span_warning(crowded).contains("Too short"), "under 2 m warning")
	crowded["items"][4]["length_m"] = 4.0
	check_true(RoadPlanHud.short_span_warning(crowded).contains("Short span"), "short span warning")
	crowded["items"][4]["length_m"] = 12.0
	check_eq(RoadPlanHud.short_span_warning(crowded), "", "long span has no warning")

	var view := RoadPlanHud.build_view(crowded, FakeCurveTool.new().get_option_specs())
	check_eq(view["snap_cue"], "↗", "guide cue reaches view")
	check_eq(view["snap_text"], "Snap: Tangent guide", "guide snap reaches view")
	check_true(bool(view["curve_enabled"]) and bool(view["straighten_enabled"]) and bool(view["finish_enabled"]), "curve actions enabled")
	check_eq(view["angle_text"], "45°", "angle option read from tool specs")
	check_true(RoadPlanHud.angle_label({}, 2) == "Free", "angle fallback Free")

	# Dock slides left only when the bend grip would sit under the panel.
	var size := Vector2(328, 420)
	var right := RoadPlanHud.dock_rect(Vector2(1440, 900), size, Tokens.BOTTOM_PANEL_H, Vector2.INF)
	check_true(right.position.x > 800.0, "defaults to the right edge")
	var clear := RoadPlanHud.dock_rect(Vector2(1440, 900), size, Tokens.BOTTOM_PANEL_H, Vector2(700, 450))
	check_eq(clear.position.x, right.position.x, "clear grip keeps the right edge")
	var covered := RoadPlanHud.dock_rect(Vector2(1440, 900), size, Tokens.BOTTOM_PANEL_H, Vector2(1200, 450))
	check_almost(covered.position.x, RoadPlanHud.EDGE, 0.01, "covered grip slides the panel left")
	check_false(covered.grow(12.0).has_point(Vector2(1200, 450)), "moved panel clears the grip")
	check_true(covered.end.y <= 900.0 - Tokens.BOTTOM_PANEL_H, "panel stays above the bottom band")


func test_first_run_guide_and_controls() -> void:
	_reset()
	var tool := FakeCurveTool.new()
	get_tree_root().add_child(tool)
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	var hud := _make_hud()
	if hud == null:
		tool.free()
		return
	hud.refresh()
	check_true(hud.is_panel_visible(), "panel visible")
	var guide := hud.get_guide()
	check_true(guide != null and guide.visible, "first-run guide shows on a clean plan")
	check_true(RoadMapGuide.should_show(ToolService.road_plan_snapshot()), "guide view rule says show")
	check_eq(guide.get_steps().size(), 4, "guide has four steps")
	var joined_guide := " | ".join(guide.get_steps())
	check_true(joined_guide.contains("Free, Grid, Angle and Road"), "guide names the snap controls")
	check_true(joined_guide.contains("Curve (C)"), "guide names the keyboard path")
	check_eq(guide.get_dismiss_button().focus_mode, Control.FOCUS_ALL, "dismiss is focusable")
	check_false(guide.get_dismiss_button().tooltip_text.strip_edges().is_empty(), "dismiss has a tooltip")

	# Free, Grid, Road, Angle and contextual Guides controls.
	check_true(hud.get_free_button() != null, "Free control exists")
	check_eq(hud.get_free_button().text, "Free", "Free label")
	check_eq(hud.get_magnets_button().text, "Road", "Road snap control label")
	check_true(hud.get_guides_button() != null, "Guides control exists")
	check_true(hud.get_angle_button() != null, "Angle control exists")
	check_false(hud.get_guides_button().visible, "Guides hidden while no drawing is in progress")
	hud.get_free_button().button_pressed = true
	check_true(bool(tool.state["free"]), "Free reaches set_option(free)")
	check_true(hud.get_free_button().button_pressed, "Free stays on after refresh")
	hud.get_grid_button().button_pressed = true
	check_true(bool(tool.state["grid"]), "Grid reaches set_option(snap)")
	hud.get_magnets_button().button_pressed = false
	check_false(bool(tool.state["magnets"]), "Road reaches set_option(magnets)")
	check_eq(hud.get_angle_button().text, "Angle: 45°", "angle starts at 45°")
	hud.get_angle_button().pressed.emit()
	hud.refresh()
	check_eq(hud.get_angle_button().text, "Angle: 90°", "angle cycles to 90°")
	hud.get_angle_button().pressed.emit()
	hud.refresh()
	check_eq(hud.get_angle_button().text, "Angle: Free", "angle cycles to Free")
	check_eq(int(tool.state["angle_step"]), 2, "angle int reaches set_option(angle_step)")
	var saw_angle := false
	for row in tool.options_set:
		if StringName((row as Array)[0]) == &"angle_step" and int((row as Array)[1]) == 1:
			saw_angle = true
	check_true(saw_angle, "angle option recorded")

	# Dismiss hides for the session and reopening brings it back.
	guide.dismiss()
	hud.refresh()
	check_false(guide.visible, "dismiss hides the guide")
	check_false(RoadMapGuide.should_show(ToolService.road_plan_snapshot()), "dismissed for the session")
	guide.refresh(ToolService.road_plan_snapshot())
	check_false(guide.visible, "a rebuilt guide keeps the session dismissal")
	hud.reopen_guide()
	check_true(guide.visible, "reopen shows the guide again")
	guide.dismiss()

	# Pending work hides the guide and reveals Guides.
	tool.state = _crowded_state()
	hud.refresh()
	check_false(guide.visible, "crowded plan hides the first-run guide")
	check_true(hud.get_guides_button().visible, "Guides shows while drawing")
	hud.get_guides_button().button_pressed = false
	check_false(bool(tool.state["guides"]), "Guides reaches set_option(guides)")
	check_true(hud.get_guide() != null, "guide stays mounted")

	# Curve, Straighten and Finish call the public tool intents.
	var actions := hud.get_curve_actions_text()
	check_eq(actions, ["Curve (C)", "Straighten (S)", "Finish (Enter)"] as Array[String], "curve action labels")
	hud.get_curve_button().pressed.emit()
	hud.get_straighten_button().pressed.emit()
	hud.get_finish_button().pressed.emit()
	check_eq(tool.intents, [&"curve", &"straighten", &"finish"], "button intents reach curve_intent")
	tool.intents.clear()
	# Keyboard path without modifiers.
	hud._input(_key(KEY_C))
	hud._input(_key(KEY_S))
	hud._input(_key(KEY_ENTER))
	check_eq(tool.intents, [&"curve", &"straighten", &"finish"], "keyboard path uses the same intents")
	tool.intents.clear()
	hud._input(_key(KEY_C, true))
	check_true(tool.intents.is_empty(), "Ctrl+C is not a map action")

	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	hud.free()
	tool.free()


func test_crowded_curve_labels_no_overlap_and_focus() -> void:
	_reset()
	var tool := FakeCurveTool.new()
	tool.state = _crowded_state()
	get_tree_root().add_child(tool)
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	var hud := _make_hud()
	if hud == null:
		tool.free()
		return
	hud.refresh()
	check_eq(hud.get_snap_label().text, "Snap: Tangent guide", "snap readout names the winning guide")
	check_eq(hud.get_snap_cue().text, "↗", "snap cue shows a shape as well as text")
	check_true(hud.get_hint_label().text.contains("Straighten"), "hint offers the bend repair")
	check_true(hud.get_metrics_label().text.contains("1.6 m"), "local radius is shown")
	check_true(hud.get_warning_label().visible, "short span warning is shown")
	check_true(hud.get_warning_label().text.contains("Too short"), "warning names the 2 m minimum")
	check_true(hud.get_advice_label().visible, "tight curve advice is shown")
	check_true(hud.get_advice_label().text.contains("drag the middle dot"), "advice says how to repair")
	var joined := " | ".join(hud.get_texts())
	check_false(joined.contains("seg_a"), "no road id in HUD text")
	check_false(joined.contains("rn_"), "no provisional node id in HUD text")
	check_true(joined.contains("Snap: Tangent guide"), "snap text appears on the panel")

	# Every new control has readable focus and a tooltip.
	var controls: Array[Button] = [
		hud.get_free_button(), hud.get_grid_button(), hud.get_magnets_button(),
		hud.get_guides_button(), hud.get_angle_button(), hud.get_curve_button(),
		hud.get_straighten_button(), hud.get_finish_button(),
	]
	for button in controls:
		check_eq(button.focus_mode, Control.FOCUS_ALL, "focusable %s" % button.name)
		check_false(button.tooltip_text.strip_edges().is_empty(), "tooltip on %s" % button.name)
		check_false(button.text.strip_edges().is_empty(), "visible text on %s" % button.name)

	# Panel layout: price totals and local detail do not overlap each other.
	hud.dock(Vector2(1440, 900), Tokens.BOTTOM_PANEL_H)
	_force_layout(hud.get_panel())
	var panel_rect := hud.get_panel_rect()
	check_true(panel_rect.size.x > 0.0 and panel_rect.size.y > 0.0, "panel has size")
	check_true(panel_rect.end.y <= 900.0 - Tokens.BOTTOM_PANEL_H + 0.5, "panel clears the flyout/bottom band")
	check_true(panel_rect.position.x >= 0.0 and panel_rect.end.x <= 1440.0, "panel stays on screen")
	var total_label := _find_label(hud, "WholeTotal")
	var local_label := _find_label(hud, "LocalTotal")
	check_true(total_label != null and local_label != null, "price labels exist")
	if total_label != null and local_label != null:
		check_false(total_label.get_global_rect().intersects(local_label.get_global_rect()), "whole and local prices do not overlap")
		check_true(total_label.get_global_rect().size.x > 0.0, "whole price has size")
	var local_detail := _find_label(hud, "LocalDetail")
	var warning := hud.get_warning_label()
	check_true(local_detail != null, "local detail exists")
	if local_detail != null:
		check_false(local_detail.get_global_rect().intersects(warning.get_global_rect()), "local detail does not overlap the short-span warning")
	var flyout_rect := Rect2(0.0, 900.0 - 250.0, 1440.0, 250.0)
	hud.dock(Vector2(1440, 900), 250.0)
	_force_layout(hud.get_panel())
	var raised := hud.get_panel_rect()
	check_false(raised.intersects(flyout_rect), "docking above the flyout keeps targets visible")
	for button in controls:
		check_false(button.get_global_rect().intersects(flyout_rect), "control %s stays above the flyout band" % button.name)

	# Focus on a text field keeps letter shortcuts out of the map.
	hud.get_free_button().grab_focus()
	hud.get_finish_button().grab_focus()
	tool.intents.clear()
	hud._input(_key(KEY_ENTER))
	check_true(tool.intents.is_empty(), "Enter on a focused button does not also finish the road")
	check_true(hud.get_advice_label().visible, "advice stays visible after refresh")

	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	hud.free()
	tool.free()


func _find_label(root: Node, wanted: String) -> Label:
	if root is Label and root.name == wanted:
		return root as Label
	for child in root.get_children():
		var found := _find_label(child, wanted)
		if found != null:
			return found
	return null
