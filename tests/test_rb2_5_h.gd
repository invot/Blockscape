extends "res://tests/TestCase.gd"
## RB2.5 — the road plan HUD (lane H).
## The panel reads only the approved snapshot, the terrain readout and the generic
## tool options. Tests drive a fake plan tool through the real ToolService so the
## buttons exercise the same intents a click does.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
const PLAN_SCENE := "res://ui/road_building/road_plan_hud.tscn"


class FakeCommand extends EditorCommand:
	var ran := false

	func _init(charge: int) -> void:
		super(&"fake_plan", -charge)

	func execute() -> bool:
		ran = true
		return true

	func undo() -> bool:
		return true


class FakePlanTool extends ToolBase:
	var state: Dictionary = {}
	var command: EditorCommand = null
	var undo_calls := 0
	var redo_calls := 0
	var began := 0
	var ended := 0
	var options_set: Array = []

	func _init() -> void:
		tool_id = &"road"
		display_name = "Roads"
		state = _clean()

	func deactivate() -> void:
		ended += 1

	func begin_road_plan() -> void:
		began += 1

	func road_plan_snapshot() -> Dictionary:
		return state.duplicate(true)

	func road_plan_history(redo: bool) -> bool:
		if redo:
			redo_calls += 1
		else:
			undo_calls += 1
		return true

	func road_plan_command() -> EditorCommand:
		return command

	func set_option(id: StringName, value: Variant) -> void:
		options_set.append([id, value])
		if id == &"snap":
			state["grid"] = bool(value)
		elif id == &"magnets":
			state["magnets"] = bool(value)

	static func _clean() -> Dictionary:
		return {
			"dirty": false, "can_undo": false, "can_redo": false, "cost_cents": 0,
			"reason": "", "revision": 1, "length_m": 0.0, "worst_grade_pct": 0.0,
			"affected_owners": [], "pending_nodes": [], "items": [],
			"grid": false, "magnets": true,
		}


func _dirty_state() -> Dictionary:
	var state := FakePlanTool._clean()
	state["dirty"] = true
	state["can_undo"] = true
	state["cost_cents"] = 600000
	state["length_m"] = 120.0
	state["worst_grade_pct"] = 4.0
	state["affected_owners"] = ["seg_a"]
	state["items"] = [
		{"cost_cents": 300000, "length_m": 60.0, "worst_grade_pct": 2.0, "affected_owners": []},
		{"cost_cents": 300000, "length_m": 60.0, "worst_grade_pct": 4.0, "affected_owners": ["seg_a"]},
	]
	return state


func _remembered_option(tool: FakePlanTool, id: StringName, value: Variant) -> bool:
	for row in tool.options_set:
		if StringName((row as Array)[0]) == id and (row as Array)[1] == value:
			return true
	return false


func _make_plan_hud() -> RoadPlanHud:
	var packed := load(PLAN_SCENE) as PackedScene
	check_true(packed != null, "road plan HUD scene loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as RoadPlanHud
	check_true(hud != null, "scene instantiates with RoadPlanHud")
	if hud == null:
		return null
	hud.theme = ThemeBuilder.build()
	get_tree_root().add_child(hud)
	hud.dock(Vector2(1440, 900), Tokens.BOTTOM_PANEL_H)
	return hud


func test_view_model_hides_outside_and_formats_local_and_whole() -> void:
	check_false(bool(RoadPlanHud.build_view({}).get("visible", true)), "no snapshot hides the panel")
	check_false(
		bool(RoadPlanHud.build_view({"active": false, "dirty": true}).get("visible", true)),
		"inactive hides the panel"
	)
	var snapshot := _dirty_state()
	snapshot["active"] = true
	snapshot["inspecting"] = true
	snapshot["grade"] = true
	snapshot["grid"] = true
	snapshot["magnets"] = false
	var view := RoadPlanHud.build_view(snapshot)
	check_true(bool(view["visible"]), "a live plan shows the panel")
	check_eq(view["whole_total"], "§ 6,000", "whole plan total is money in whole units")
	check_eq(view["local_delta"], "+§ 3,000", "latest span shows its own price delta")
	check_eq(view["spans"], "2 streets planned", "spoken span count")
	check_eq(view["whole_summary"], "120 m · 4.0% grade", "whole plan length and worst grade")
	check_true(String(view["local_detail"]).contains("60 m"), "local span length")
	check_true(String(view["local_detail"]).contains("4.0% grade"), "local span grade")
	check_true(String(view["local_detail"]).contains("touches 1 road"), "local span affected owner count")
	check_true(bool(view["apply_enabled"]), "a clean quote can be applied")
	check_true(bool(view["undo_enabled"]), "undo follows can_undo")
	check_false(bool(view["redo_enabled"]), "redo follows can_redo")
	check_true(bool(view["grid"]) and not bool(view["magnets"]), "grid and magnets stay independent")
	check_true(bool(view["inspecting"]) and bool(view["grade"]), "inspection and grade are reported")

	var blocked: Dictionary = snapshot.duplicate(true)
	blocked["reason"] = "Not enough money for this plan."
	var blocked_view := RoadPlanHud.build_view(blocked)
	check_false(bool(blocked_view["apply_enabled"]), "a blocking reason disables Apply")
	check_eq(blocked_view["reason"], "Not enough money for this plan.", "reason reaches the view")
	check_eq(blocked_view["apply_tip"], "Not enough money for this plan.", "tooltip explains why")

	var clean := FakePlanTool._clean()
	var idle := RoadPlanHud.build_view(clean)
	check_eq(idle["spans"], "No changes", "clean plan says so")
	check_false(bool(idle["apply_enabled"]), "clean plan cannot be applied")
	check_true(bool(idle["discard_enabled"]), "Discard still exits the tool")
	check_eq(idle["local_detail"], "No change yet. Draw a road to quote it.", "empty local readout")
	check_eq(idle["local_delta"], "§ 0", "empty local delta")

	check_eq(RoadPlanHud.spans_text(0), "No changes", "zero spans")
	check_eq(RoadPlanHud.spans_text(1), "1 street planned", "one span")
	check_eq(RoadPlanHud.local_delta_text(0), "§ 0", "zero delta")
	check_eq(RoadPlanHud.local_delta_text(123400), "+§ 1,234", "positive local delta")
	check_eq(RoadPlanHud.scale_label(90.0, 900.0), "100 px = 10 m", "ortho scale label")
	check_eq(RoadPlanHud.scale_label(0.0, 900.0), "100 px = — m", "no map camera fallback")
	check_eq(RoadPlanHud.ground_text({"label": "5.0 m · 10.0%"}), "5.0 m · 10.0%", "terrain label")
	check_eq(RoadPlanHud.ground_text({}), "—", "no terrain sample")
	check_eq(RoadPlanHud.legend_rows().size(), 3, "three grade swatches")
	check_eq(RoadPlanHud.readout_point({"peak_position": Vector3(3, 4, 5)}), Vector2(3, 5), "peak point")
	check_eq(
		RoadPlanHud.readout_point({"pending_nodes": [{"position": Vector3(1, 2, 3)}]}),
		Vector2(1, 3), "last pending node"
	)
	check_eq(RoadPlanHud.readout_point({}), null, "no point yet")
	check_eq(RoadPlanHud.ortho_size_of_camera(), 0.0, "no world camera in a bare test")


func test_panel_follows_snapshot_options_and_draft_history() -> void:
	_reset()
	var funds := EconomyManager.save_state()
	EconomyManager.reset(100000000)
	var old_canvas := TerrainService.get_canvas()
	var tool := FakePlanTool.new()
	get_tree_root().add_child(tool)
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	check_eq(tool.began, 1, "begin_road_plan called by ToolService")
	var hud := _make_plan_hud()
	if hud == null:
		_cleanup(tool, funds, old_canvas)
		return
	hud.refresh()
	check_true(hud.is_panel_visible(), "visible with an active plan")
	check_eq(hud.get_total_text(), "§ 0", "starts at zero")
	check_eq(hud.get_discard_text(), "Exit roads", "clean Discard reads as leaving")
	check_true(hud.get_apply_button().disabled, "Apply disabled while clean")
	check_true(hud.get_undo_button().disabled, "Undo disabled without history")
	check_true(hud.get_redo_button().disabled, "Redo disabled without history")
	check_false(hud.is_exit_prompt_open(), "no prompt while clean")
	check_eq(hud.get_north_text(), "N ↑", "north indicator")
	check_true(hud.get_scale_text().begins_with("100 px ="), "scale is shown")
	check_false(hud.get_grid_button().button_pressed, "grid reflects snapshot")
	check_true(hud.get_magnets_button().button_pressed, "magnets reflect snapshot")
	var texts := " | ".join(hud.get_texts())
	check_true(texts.contains("Contours 1 m · 5 m"), "height contour legend")
	check_true(texts.contains("Flat 0–3%"), "grade legend")

	# Independent placement aids go through the generic tool option API.
	hud.get_grid_button().button_pressed = true
	check_true(bool(tool.state["grid"]), "Grid toggle reaches set_option(snap)")
	check_true(_remembered_option(tool, &"snap", true), "snap option recorded")
	check_true(bool(tool.state["magnets"]), "Grid does not change Road magnets")
	hud.refresh()
	check_true(hud.get_grid_button().button_pressed, "Grid stays on after refresh")
	check_true(hud.get_magnets_button().button_pressed, "Magnets stayed on")
	hud.get_magnets_button().button_pressed = false
	check_false(bool(tool.state["magnets"]), "Magnets toggle reaches set_option(magnets)")
	check_true(_remembered_option(tool, &"magnets", false), "magnets option recorded")
	check_true(bool(tool.state["grid"]), "Magnets do not change Grid")
	hud.get_grid_button().button_pressed = false
	hud.get_magnets_button().button_pressed = true
	hud.refresh()

	# Two strokes: whole total, local delta, enabled states.
	tool.state = _dirty_state()
	hud.refresh()
	check_eq(hud.get_total_text(), "§ 6,000", "whole plan total")
	check_eq(hud.get_local_delta_text(), "+§ 3,000", "local span delta")
	check_true(hud.get_local_detail_text().contains("4.0% grade"), "local grade readout")
	check_eq(hud.get_discard_text(), "Discard plan", "dirty Discard names the plan")
	check_false(hud.get_apply_button().disabled, "Apply enabled for a valid quote")
	check_false(hud.get_undo_button().disabled, "Undo enabled with history")

	# Inspection and grade are ToolService intents, not HUD state.
	hud.get_inspect_button().pressed.emit()
	hud.refresh()
	check_true(bool(ToolService.road_plan_snapshot().get("inspecting", false)), "inspect intent toggles")
	check_true(hud.get_inspect_button().button_pressed, "inspect button shows the mode")
	check_eq(hud.get_mode_text(), "3D inspection", "mode label names the view")
	check_true(hud.is_panel_visible(), "3D inspection keeps the panel")
	check_eq(hud.get_total_text(), "§ 6,000", "3D inspection keeps the same draft")
	hud.get_inspect_button().pressed.emit()
	hud.refresh()
	check_eq(hud.get_mode_text(), "Map view", "inspect returns to the map")
	check_false(hud.get_inspect_button().button_pressed, "inspect button clears")
	check_eq(hud.get_total_text(), "§ 6,000", "returning from 3D retains the draft")
	hud.get_grade_button().pressed.emit()
	hud.refresh()
	check_true(bool(ToolService.road_plan_snapshot().get("grade", false)), "grade intent toggles")
	check_true(hud.get_grade_button().button_pressed, "grade button shows the layer")
	check_true(hud.is_panel_visible(), "grade does not close the plan")
	hud.get_grade_button().pressed.emit()
	hud.refresh()
	check_false(hud.get_grade_button().button_pressed, "grade toggles off")

	# Draft undo and redo go through the local history, not the district stack.
	hud.get_undo_button().pressed.emit()
	check_eq(tool.undo_calls, 1, "Undo calls road_plan_history(false)")
	tool.state["can_redo"] = true
	hud.refresh()
	check_false(hud.get_redo_button().disabled, "Redo enabled from can_redo")
	hud.get_redo_button().pressed.emit()
	check_eq(tool.redo_calls, 1, "Redo calls road_plan_history(true)")

	# The ground readout uses TerrainService.road_plan_sample at the latest node.
	var canvas := TerrainCanvas.new()
	canvas.configure(null, false)
	TerrainService.register_canvas(canvas)
	tool.state["pending_nodes"] = [{"id": &"rn_1", "position": Vector3.ZERO, "degree": 2}]
	hud.refresh()
	var sample := TerrainService.road_plan_sample(Vector2.ZERO)
	check_false(sample.is_empty(), "terrain sample is published")
	check_eq(hud.get_terrain_readout_text(), str(sample.get("label", "")), "ground readout follows the sample")
	TerrainService.unregister_canvas(canvas)
	if old_canvas != null and is_instance_valid(old_canvas):
		TerrainService.register_canvas(old_canvas)
	canvas.free()

	# A refused quote shows its reason and disables Apply.
	tool.state["reason"] = "The district changed. Discard this plan and start again."
	hud.refresh()
	check_true(hud.get_apply_button().disabled, "reason disables Apply")
	check_true(hud.get_reason_text().contains("The district changed"), "reason is beside the totals")
	hud.get_apply_button().pressed.emit()
	check_true(ToolService.road_plan_active(), "refused Apply keeps the draft")
	check_true(hud.is_panel_visible(), "refused Apply keeps the panel")

	_cleanup(tool, funds, old_canvas)
	hud.free()


func test_dirty_exit_prompt_keep_cancel_discard_and_apply() -> void:
	_reset()
	var funds := EconomyManager.save_state()
	EconomyManager.reset(100000000)
	var old_canvas := TerrainService.get_canvas()
	var tool := FakePlanTool.new()
	tool.state = _dirty_state()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	var hud := _make_plan_hud()
	if hud == null:
		_cleanup(tool, funds, old_canvas)
		return
	hud.refresh()
	var other := ToolBase.new()
	other.tool_id = &"probe"
	other.display_name = "Probe"
	check_false(ToolService.activate_tool(other), "dirty tool switch waits for a decision")
	hud.refresh()
	check_true(hud.is_exit_prompt_open(), "exit prompt opens")
	check_true(hud.is_panel_visible(), "plan panel stays behind the prompt")
	check_true(hud.get_texts().has("Unsaved road plan"), "prompt title")
	check_true(String(hud.get_prompt_apply_button().tooltip_text).contains("one change"), "prompt Apply explains")

	# Esc is a modal cancel: it keeps the draft.
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	hud._unhandled_input(esc)
	hud.refresh()
	check_false(hud.is_exit_prompt_open(), "Esc closes the prompt")
	check_true(ToolService.get_active_tool() == tool, "Esc keeps the same tool")
	check_false(bool(ToolService.road_plan_snapshot().get("exit_pending", true)), "pending exit cleared")
	check_true(ToolService.road_plan_active(), "draft still editable")

	# Keep editing button.
	check_false(ToolService.activate_tool(other), "switch still waits")
	hud.refresh()
	check_true(hud.is_exit_prompt_open(), "prompt reopens on a second attempt")
	hud.get_keep_button().pressed.emit()
	hud.refresh()
	check_false(hud.is_exit_prompt_open(), "Keep editing closes the prompt")
	check_true(ToolService.get_active_tool() == tool, "Keep editing stays on the tool")

	# _input catches Esc before the world controller can spend it as a tool cancel.
	check_false(ToolService.activate_tool(other), "switch waits before input cancel")
	hud.refresh()
	check_true(hud.is_exit_prompt_open(), "prompt open for input cancel")
	hud._input(esc)
	hud.refresh()
	check_false(hud.is_exit_prompt_open(), "_input Esc closes the prompt")
	check_true(ToolService.get_active_tool() == tool, "_input Esc keeps the draft")

	# Discard button completes the pending switch and hides the plan HUD.
	check_false(ToolService.activate_tool(other), "third switch waits")
	hud.refresh()
	check_true(hud.is_exit_prompt_open(), "prompt opens for discard")
	hud.get_prompt_discard_button().pressed.emit()
	hud.refresh()
	check_true(ToolService.get_active_tool() == other, "Discard completes the switch once")
	check_false(hud.is_panel_visible(), "HUD hides outside Roads")
	check_false(hud.is_exit_prompt_open(), "prompt closes with the plan")
	check_false(ToolService.road_plan_active(), "plan closed")
	check_eq(tool.ended, 1, "plan tool deactivated once")
	ToolService.deactivate()

	# Apply from the prompt publishes one command and switches.
	CommandStack.clear()
	var planner := FakePlanTool.new()
	planner.state = _dirty_state()
	var command := FakeCommand.new(600000)
	planner.command = command
	get_tree_root().add_child(planner)
	ToolService.activate_tool(planner)
	hud.refresh()
	check_true(hud.is_panel_visible(), "second plan shows the panel")
	check_false(ToolService.activate_tool(other), "switch waits before apply")
	hud.refresh()
	check_true(hud.is_exit_prompt_open(), "prompt opens before apply")
	hud.get_prompt_apply_button().pressed.emit()
	hud.refresh()
	check_true(command.ran, "prompt Apply commits the one command")
	check_eq(CommandStack.get_undo_count(), 1, "one district undo entry")
	check_true(ToolService.get_active_tool() == other, "Apply continues the requested switch")
	check_false(hud.is_panel_visible(), "panel hides after apply")
	check_false(hud.is_exit_prompt_open(), "prompt hides after apply")
	check_true(CommandStack.undo(), "the applied plan undoes as one entry")
	ToolService.deactivate()

	# Rejected quote: insufficient funds disables Apply and reports the reason.
	var rejected := FakePlanTool.new()
	rejected.state = _dirty_state()
	rejected.command = FakeCommand.new(600000)
	get_tree_root().add_child(rejected)
	ToolService.activate_tool(rejected)
	EconomyManager.set_balance_cents(1)
	hud.refresh()
	check_true(hud.get_apply_button().disabled, "insufficient funds disables Apply")
	check_true(hud.get_reason_text().contains("Not enough money"), "funds reason reaches the HUD")
	hud.get_apply_button().pressed.emit()
	hud.refresh()
	check_true(ToolService.road_plan_active(), "rejected Apply keeps the draft")
	check_true(hud.is_panel_visible(), "rejected Apply keeps the panel")
	check_eq(CommandStack.get_undo_count(), 0, "rejected Apply adds no history")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()

	# Apply from the main button (no pending switch) also publishes once.
	EconomyManager.reset(100000000)
	CommandStack.clear()
	var direct := FakePlanTool.new()
	direct.state = _dirty_state()
	var direct_command := FakeCommand.new(600000)
	direct.command = direct_command
	get_tree_root().add_child(direct)
	ToolService.activate_tool(direct)
	hud.refresh()
	hud.get_apply_button().pressed.emit()
	hud.refresh()
	check_true(direct_command.ran, "Apply button commits the plan")
	check_eq(CommandStack.get_undo_count(), 1, "direct Apply is one history entry")
	check_false(ToolService.road_plan_active(), "direct Apply closes the plan")
	check_false(hud.is_panel_visible(), "HUD hides after direct Apply")
	CommandStack.clear()

	rejected.free()
	direct.free()
	planner.free()
	other.free()
	hud.free()
	_cleanup(tool, funds, old_canvas)


func test_hudroot_mounts_panel_and_keeps_it_inside_each_viewport() -> void:
	_reset()
	var funds := EconomyManager.save_state()
	EconomyManager.reset(100000000)
	var old_canvas := TerrainService.get_canvas()
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot scene loads")
	if packed == null:
		return
	var hud_root := packed.instantiate() as HUDRoot
	get_tree_root().add_child(hud_root)
	check_true(hud_root.get_road_plan_hud() != null, "HUDRoot mounts the road plan HUD")
	var plan_hud := hud_root.get_road_plan_hud() as RoadPlanHud
	check_true(plan_hud != null, "mounted node carries RoadPlanHud")
	if plan_hud == null:
		_free_root(hud_root)
		return
	check_eq(hud_root.layer_for_child_name(&"RoadPlanHud"), HUDRoot.Z_MODAL_SURFACE, "prompt band sorts over the tool bar")
	check_false(plan_hud.is_panel_visible(), "hidden before Roads")
	var tool := FakePlanTool.new()
	tool.state = _dirty_state()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	check_true(plan_hud.is_panel_visible(), "tool activation shows the panel through the signal")
	for viewport: Vector2 in [Vector2(1440, 900), Vector2(1280, 800), Vector2(1113, 695)]:
		hud_root.layout_for_size(viewport)
		plan_hud.refresh()
		plan_hud.dock(viewport, Tokens.BOTTOM_PANEL_H)
		var rect := plan_hud.get_panel_rect()
		check_true(plan_hud.is_panel_visible(), "visible at %s" % viewport)
		check_true(rect.size.x > 0.0 and rect.size.y > 0.0, "sized at %s" % viewport)
		check_true(rect.position.x >= 0.0, "left edge on screen at %s" % viewport)
		check_true(rect.end.x <= viewport.x + 0.5, "right edge on screen at %s" % viewport)
		check_true(rect.position.x + rect.size.x >= viewport.x - 20.0, "docked to the right at %s" % viewport)
		check_true(rect.position.y >= 0.0, "top edge on screen at %s" % viewport)
		check_true(
			rect.end.y <= viewport.y - Tokens.BOTTOM_PANEL_H + 0.5,
			"clears the bottom panel at %s" % viewport
		)
		check_true(rect.size.x <= viewport.x, "panel fits the width at %s" % viewport)
	var buttons: Array[Button] = [
		plan_hud.get_grid_button(), plan_hud.get_magnets_button(), plan_hud.get_inspect_button(),
		plan_hud.get_grade_button(), plan_hud.get_undo_button(), plan_hud.get_redo_button(),
		plan_hud.get_apply_button(), plan_hud.get_discard_button(), plan_hud.get_keep_button(),
		plan_hud.get_prompt_apply_button(), plan_hud.get_prompt_discard_button(),
	]
	for button in buttons:
		check_eq(button.focus_mode, Control.FOCUS_ALL, "focusable %s" % button.name)
		check_false(button.tooltip_text.strip_edges().is_empty(), "tooltip on %s" % button.name)
		check_false(button.text.strip_edges().is_empty(), "label on %s" % button.name)
	var joined := " | ".join(plan_hud.get_texts())
	check_false(joined.contains("seg_a"), "no internal road id is shown")
	check_false(joined.contains("rn_"), "no provisional node id is shown")
	check_true(joined.contains("Road plan"), "panel title is present")

	# The exit prompt spans the whole HUD so the world cannot be clicked through.
	var other := ToolBase.new()
	other.tool_id = &"probe"
	other.display_name = "Probe"
	check_false(ToolService.activate_tool(other), "dirty switch opens the prompt")
	hud_root.layout_for_size(Vector2(1440, 900))
	plan_hud.refresh()
	check_true(plan_hud.is_exit_prompt_open(), "prompt open")
	var prompt := plan_hud.get_node("ExitPrompt") as Control
	check_true(prompt != null and prompt.visible, "prompt is a full HUD overlay")
	if prompt != null:
		check_true(prompt.size.x >= 1400.0 and prompt.size.y >= 860.0, "prompt covers the HUD rect")
	plan_hud.cancel_prompt()
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	other.free()
	tool.free()
	_free_root(hud_root)
	EconomyManager.load_state(funds)
	_finish_canvas(old_canvas)


func test_ui_lane_hygiene_and_approved_seams() -> void:
	var source := FileAccess.get_file_as_string("res://ui/road_building/road_plan_hud.gd")
	check_false(source.contains("res://systems/"), "HUD imports no system script")
	check_false(source.contains("res://data/"), "HUD imports no data resource")
	for seam: String in [
		"ToolService.road_plan_snapshot()",
		"ToolService.road_plan_intent(",
		"ToolService.set_option(",
		"TerrainService.road_plan_sample(",
		"ToolService.road_plan_changed",
	]:
		check_true(source.contains(seam), "uses the approved seam %s" % seam)
	var scene := FileAccess.get_file_as_string("res://ui/road_building/road_plan_hud.tscn")
	check_true(scene.contains("res://ui/road_building/road_plan_hud.gd"), "scene attaches the lane script")


# --- helpers ----------------------------------------------------------------

func _reset() -> void:
	if ToolService.road_plan_active():
		ToolService.road_plan_intent(&"discard")
		if ToolService.road_plan_active():
			ToolService.deactivate()
	ToolService.deactivate()
	ToolService.cancel()
	CommandStack.clear()
	SelectionService.clear_selection()
	SelectionService.clear_hover()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_mode(GameState.Mode.BUILD)
	GameClock.reset(1)
	GridManager.reset()
	EconomyManager.reset()
	WorldRefs.current = null


func _cleanup(tool: FakePlanTool, funds: Dictionary, old_canvas: TerrainCanvas) -> void:
	if ToolService.road_plan_active():
		ToolService.road_plan_intent(&"discard")
		if ToolService.road_plan_active():
			ToolService.deactivate()
	ToolService.deactivate()
	if is_instance_valid(tool):
		tool.free()
	EconomyManager.load_state(funds)
	_finish_canvas(old_canvas)


func _finish_canvas(old_canvas: TerrainCanvas) -> void:
	if old_canvas != null and is_instance_valid(old_canvas) and TerrainService.get_canvas() != old_canvas:
		TerrainService.register_canvas(old_canvas)


func _free_root(hud_root: HUDRoot) -> void:
	if hud_root != null and is_instance_valid(hud_root) and not hud_root.is_queued_for_deletion():
		hud_root.free()
	var pool := BuildingPoolHost.find_registered()
	if pool != null and is_instance_valid(pool):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, pool)
		if not pool.is_queued_for_deletion():
			pool.free()
