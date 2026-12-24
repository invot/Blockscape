class_name RoadPlanHud
extends Control
## Wave 2 RB2.5: the road plan HUD. Reads ToolService.road_plan_snapshot(), the
## terrain readout TerrainService.road_plan_sample() and the generic tool options.
## It never edits the graph or money: every button sends a road_plan_intent() or a
## generic set_option(), so the plan stays one local history until Apply publishes
## it as one district command.
##
## The panel docks on the right edge above the bottom panel, in the same place the
## planner review card uses. A dirty exit (ToolService exit_pending) opens a centred
## prompt with Keep editing, Apply plan and Discard; Esc and a modal cancel keep the
## draft. All controls are focusable with tooltips and real text labels.

const WIDTH := 328.0
const PANEL_PAD := 12
const EDGE := Tokens.REGION_GAP
const PROMPT_WIDTH := 420.0
const PROMPT_PAD := 18
const TOP_INSET := 48.0
const POLL_SECONDS := 0.1
const BAD_INK := Color("a02836")
const TOGGLE_HEIGHT := 34.0

var _panel: PanelContainer = null
var _dirty_chip: Label = null
var _north: Label = null
var _scale: Label = null
var _mode: Label = null
var _terrain_readout: Label = null
var _total: Label = null
var _summary: Label = null
var _local_delta: Label = null
var _local_detail: Label = null
var _reason: Label = null
var _grid_button: Button = null
var _magnets_button: Button = null
var _inspect_button: Button = null
var _grade_button: Button = null
var _undo_button: Button = null
var _redo_button: Button = null
var _apply_button: Button = null
var _discard_button: Button = null
var _prompt: Control = null
var _prompt_body: Label = null
var _keep_button: Button = null
var _prompt_apply_button: Button = null
var _prompt_discard_button: Button = null
var _poll_accum := 0.0
var _requested_viewport := Vector2.ZERO
var _bottom_inset := Tokens.BOTTOM_PANEL_H
var _prompt_open := false
var _dock_queued := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not is_connected(&"resized", _on_resized):
		resized.connect(_on_resized)
	var owner_root := get_parent_control()
	if owner_root != null and not owner_root.resized.is_connected(_on_resized):
		owner_root.resized.connect(_on_resized)
	_build_panel()
	_build_prompt()
	if not ToolService.road_plan_changed.is_connected(_on_plan_changed):
		ToolService.road_plan_changed.connect(_on_plan_changed)
	if not EventBus.tool_options_changed.is_connected(_on_tool_options_changed):
		EventBus.tool_options_changed.connect(_on_tool_options_changed)
	refresh()


func _exit_tree() -> void:
	if ToolService.road_plan_changed.is_connected(_on_plan_changed):
		ToolService.road_plan_changed.disconnect(_on_plan_changed)
	if EventBus.tool_options_changed.is_connected(_on_tool_options_changed):
		EventBus.tool_options_changed.disconnect(_on_tool_options_changed)
	var owner_root := get_parent_control()
	if owner_root != null and owner_root.resized.is_connected(_on_resized):
		owner_root.resized.disconnect(_on_resized)


func _process(delta: float) -> void:
	_poll_accum += delta
	if _poll_accum < POLL_SECONDS:
		return
	_poll_accum = 0.0
	refresh()


## Catch Esc before the world controller can spend it as a tool cancel while the
## dirty exit prompt is up.
func _input(event: InputEvent) -> void:
	if is_exit_prompt_open() and event.is_action_pressed("ui_cancel"):
		cancel_prompt()
		get_viewport().set_input_as_handled()


## The dirty exit prompt is a modal surface: Esc keeps the draft, like a closed
## sheet cancels.
func _unhandled_input(event: InputEvent) -> void:
	if not is_exit_prompt_open():
		return
	if event.is_action_pressed("ui_cancel"):
		cancel_prompt()
		get_viewport().set_input_as_handled()


# --- public surface ---------------------------------------------------------

func refresh() -> void:
	var snapshot := ToolService.road_plan_snapshot()
	var view := build_view(snapshot)
	if not bool(view.get("visible", false)):
		_panel.visible = false
		_set_prompt(false)
		return
	_panel.visible = true
	_dirty_chip.text = str(view["spans"])
	_mode.text = "3D inspection" if bool(view["inspecting"]) else "Map view"
	var inspecting := bool(view["inspecting"])
	_inspect_button.set_pressed_no_signal(inspecting)
	_inspect_button.tooltip_text = (
		"Return to the top-down map (Esc). The draft stays as it is."
		if inspecting
		else "Look at this road plan in 3D. The draft stays as it is."
	)
	_grade_button.set_pressed_no_signal(bool(view["grade"]))
	_grade_button.tooltip_text = (
		"Grade shading is on. Click to show the plain ground."
		if bool(view["grade"])
		else "Shade the ground by steepness. Works with height contours."
	)
	_grid_button.set_pressed_no_signal(bool(view["grid"]))
	_magnets_button.set_pressed_no_signal(bool(view["magnets"]))
	_total.text = str(view["whole_total"])
	_summary.text = str(view["whole_summary"])
	_local_delta.text = str(view["local_delta"])
	_local_detail.text = str(view["local_detail"])
	var reason := str(view["reason"])
	_reason.visible = not reason.is_empty()
	_reason.text = ("Can't apply: %s" % reason) if not reason.is_empty() else ""
	_reason.tooltip_text = reason
	_undo_button.disabled = not bool(view["undo_enabled"])
	_redo_button.disabled = not bool(view["redo_enabled"])
	_apply_button.disabled = not bool(view["apply_enabled"])
	_discard_button.text = "Discard plan" if bool(view["dirty"]) else "Exit roads"
	_discard_button.tooltip_text = (
		"Discard every road in this plan and leave Roads."
		if bool(view["dirty"])
		else "Leave Roads. Nothing has been built."
	)
	_apply_button.tooltip_text = (
		str(view["apply_tip"]) if not bool(view["apply_enabled"]) else "Build every road in this plan as one change (Ctrl+Z undoes all of it)."
	)
	var point: Variant = readout_point(snapshot)
	var ground: Dictionary = {}
	if point is Vector2:
		ground = TerrainService.road_plan_sample(point)
	_terrain_readout.text = ground_text(ground)
	_terrain_readout.tooltip_text = (
		"Ground height and steepness under the latest road."
		if not ground.is_empty()
		else "No terrain sample yet."
	)
	_scale.text = scale_label(float(view["ortho_size"]), _viewport_height())
	_prompt_body.text = "%s drawn. Keep editing, Apply the plan, or Discard it." % str(view["spans"])
	_set_prompt(bool(view["exit_pending"]))
	_request_dock()


func dock(viewport: Vector2, bottom_inset: float = Tokens.BOTTOM_PANEL_H) -> void:
	if viewport.x > 0.0 and viewport.y > 0.0:
		_requested_viewport = viewport
	_bottom_inset = maxf(bottom_inset, 0.0)
	if _panel == null:
		return
	var area := _viewport_area()
	if area.x <= 0.0 or area.y <= 0.0:
		return
	_panel.size = _panel.get_combined_minimum_size()
	var panel_size := _panel.size
	var room := maxf(area.y - TOP_INSET - _bottom_inset - EDGE, 0.0)
	if room > 0.0 and panel_size.y > room:
		panel_size.y = room
		_panel.size = panel_size
	var x := maxf(EDGE, area.x - panel_size.x - EDGE)
	var floor_y := TOP_INSET
	var ceiling_y := area.y - _bottom_inset - EDGE - panel_size.y
	var y := maxf(floor_y, ceiling_y)
	_panel.position = Vector2(x, y)


func get_panel() -> PanelContainer:
	return _panel


func get_panel_rect() -> Rect2:
	return _panel.get_global_rect() if _panel != null and _panel.visible else Rect2()


func is_panel_visible() -> bool:
	return _panel != null and _panel.visible


func is_exit_prompt_open() -> bool:
	return _prompt != null and _prompt.visible


func cancel_prompt() -> bool:
	if not is_exit_prompt_open():
		return false
	var kept := ToolService.road_plan_intent(&"keep")
	refresh()
	return kept


func get_grid_button() -> Button:
	return _grid_button


func get_magnets_button() -> Button:
	return _magnets_button


func get_inspect_button() -> Button:
	return _inspect_button


func get_grade_button() -> Button:
	return _grade_button


func get_undo_button() -> Button:
	return _undo_button


func get_redo_button() -> Button:
	return _redo_button


func get_apply_button() -> Button:
	return _apply_button


func get_discard_button() -> Button:
	return _discard_button


func get_keep_button() -> Button:
	return _keep_button


func get_prompt_apply_button() -> Button:
	return _prompt_apply_button


func get_prompt_discard_button() -> Button:
	return _prompt_discard_button


func get_total_text() -> String:
	return _total.text if _total != null else ""


func get_summary_text() -> String:
	return _summary.text if _summary != null else ""


func get_local_delta_text() -> String:
	return _local_delta.text if _local_delta != null else ""


func get_local_detail_text() -> String:
	return _local_detail.text if _local_detail != null else ""


func get_reason_text() -> String:
	return _reason.text if _reason != null and _reason.visible else ""


func get_scale_text() -> String:
	return _scale.text if _scale != null else ""


func get_north_text() -> String:
	return _north.text if _north != null else ""


func get_terrain_readout_text() -> String:
	return _terrain_readout.text if _terrain_readout != null else ""


func get_discard_text() -> String:
	return _discard_button.text if _discard_button != null else ""


func get_mode_text() -> String:
	return _mode.text if _mode != null else ""


## Every visible label and button text, for the "no internal id on screen" checks.
func get_texts() -> Array[String]:
	var out: Array[String] = []
	_collect_texts(self, out)
	return out


# --- pure view model --------------------------------------------------------

## Map the approved snapshot onto the strings and enabled states the HUD shows.
## Pure so the labels, the disabled rules and the local/whole split are testable
## without a window.
static func build_view(snapshot: Dictionary) -> Dictionary:
	if snapshot.is_empty() or not bool(snapshot.get("active", true)):
		return {"visible": false}
	var dirty := bool(snapshot.get("dirty", false))
	var reason := str(snapshot.get("reason", "")).strip_edges()
	var cost := maxi(0, int(snapshot.get("cost_cents", 0)))
	var items: Array = snapshot.get("items", []) if snapshot.get("items", []) is Array else []
	var local: Dictionary = {}
	if not items.is_empty() and items[items.size() - 1] is Dictionary:
		local = items[items.size() - 1]
	var local_cost := maxi(0, int(local.get("cost_cents", 0)))
	var local_length := float(local.get("length_m", 0.0))
	var local_grade := float(local.get("worst_grade_pct", 0.0))
	var owners: Array = local.get("affected_owners", []) if local.get("affected_owners", []) is Array else []
	var spans := items.size()
	var length_m := float(snapshot.get("length_m", 0.0))
	var grade := float(snapshot.get("worst_grade_pct", 0.0))
	var apply_enabled := dirty and reason.is_empty()
	var apply_tip := "Draw at least one road first."
	if not reason.is_empty():
		apply_tip = reason
	elif dirty:
		apply_tip = "Build every road in this plan as one change (Ctrl+Z undoes all of it)."
	return {
		"visible": true,
		"dirty": dirty,
		"inspecting": bool(snapshot.get("inspecting", false)),
		"grade": bool(snapshot.get("grade", false)),
		"exit_pending": bool(snapshot.get("exit_pending", false)),
		"grid": bool(snapshot.get("grid", false)),
		"magnets": bool(snapshot.get("magnets", true)),
		"spans": spans_text(spans),
		"span_count": spans,
		"whole_total": HudFormat.format_money_whole(cost),
		"whole_summary": "%s m · %.1f%% grade" % [_metres(length_m), grade],
		"local_delta": local_delta_text(local_cost),
		"local_detail": local_detail_text(local, local_length, local_grade, owners.size(), dirty),
		"reason": reason,
		"apply_enabled": apply_enabled,
		"apply_tip": apply_tip,
		"discard_enabled": true,
		"undo_enabled": bool(snapshot.get("can_undo", false)),
		"redo_enabled": bool(snapshot.get("can_redo", false)),
		"ground": {},
		"ortho_size": ortho_size_of_camera(),
	}


static func spans_text(count: int) -> String:
	if count <= 0:
		return "No changes"
	return "1 street planned" if count == 1 else "%d streets planned" % count


static func local_delta_text(cents: int) -> String:
	if cents <= 0:
		return "§ 0"
	return "+%s" % HudFormat.format_money_whole(cents)


static func local_detail_text(
	local: Dictionary, length_m: float, grade: float, owners: int, dirty: bool
) -> String:
	if not dirty or local.is_empty():
		return "No change yet. Draw a road to quote it."
	var touches := "no road touched" if owners <= 0 else ("touches 1 road" if owners == 1 else "touches %d roads" % owners)
	return "%s m · %.1f%% grade · %s" % [_metres(length_m), grade, touches]


static func _metres(value: float) -> String:
	return "%.0f" % value if absf(value - roundf(value)) < 0.05 else "%.1f" % value


## "100 px = 10 m" from the orthographic camera's vertical span. An empty or
## perspective camera prints the fallback instead of a misleading number.
static func scale_label(ortho_size: float, viewport_height: float) -> String:
	if ortho_size <= 0.0 or viewport_height <= 0.0:
		return "100 px = — m"
	return "100 px = %s m" % _metres(ortho_size * 100.0 / viewport_height)


## The three grade swatches and the contour legend.
static func legend_rows() -> Array[Dictionary]:
	return [
		{"color": Tokens.GREEN_500, "label": "Flat 0–3%", "tip": "Gentle ground, under 3% grade."},
		{"color": Tokens.GOLD_500, "label": "Steep 3–8%", "tip": "Noticeable slope, 3% to 8% grade."},
		{"color": Tokens.RED_500, "label": "Very steep 8%+", "tip": "Hard to build on, 8% grade or more."},
	]


static func ground_text(sample: Dictionary) -> String:
	if sample.is_empty():
		return "—"
	var label := str(sample.get("label", "")).strip_edges()
	if not label.is_empty():
		return label
	return "%.1f m · %.1f%%" % [float(sample.get("height_m", 0.0)), float(sample.get("grade_percent", 0.0))]


## Where the terrain readout samples: the steepest deck point when the quote has
## one, else the last pending node. Null when the plan touches no ground yet.
static func readout_point(snapshot: Dictionary) -> Variant:
	var peak: Variant = snapshot.get("peak_position", null)
	if peak is Vector3:
		return Vector2((peak as Vector3).x, (peak as Vector3).z)
	var nodes: Array = snapshot.get("pending_nodes", []) if snapshot.get("pending_nodes", []) is Array else []
	if nodes.is_empty() or not (nodes[nodes.size() - 1] is Dictionary):
		return null
	var position: Variant = (nodes[nodes.size() - 1] as Dictionary).get("position", null)
	if position is Vector3:
		return Vector2((position as Vector3).x, (position as Vector3).z)
	return null


static func ortho_size_of_camera() -> float:
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs):
		return 0.0
	var camera := refs.camera as Camera3D
	if camera == null or not is_instance_valid(camera):
		return 0.0
	if camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return 0.0
	return camera.size


# --- panel construction -----------------------------------------------------

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "PlanPanel"
	_panel.theme_type_variation = &"CardPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(WIDTH, 0.0)
	_panel.visible = false
	_panel.minimum_size_changed.connect(_queue_dock, CONNECT_DEFERRED)
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, PANEL_PAD)
	_panel.add_child(margin)

	var box := VBoxContainer.new()
	box.name = "PlanBody"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	margin.add_child(box)

	# Header: title and draft state.
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	var title := _label("Road plan", Tokens.FS_HEAD, Tokens.TEXT_900)
	title.name = "PlanTitle"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.tooltip_text = "The roads you are drafting. Nothing is built until you press Apply plan."
	header.add_child(title)
	_dirty_chip = _label("No changes", Tokens.FS_MICRO, Tokens.TEXT_500)
	_dirty_chip.name = "PlanState"
	_dirty_chip.theme_type_variation = &"TrackedLabel"
	_dirty_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_dirty_chip)

	# Orientation: north and scale.
	var orientation := HBoxContainer.new()
	orientation.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orientation.add_theme_constant_override("separation", 10)
	box.add_child(orientation)
	_north = _label("N ↑", Tokens.FS_TINY, Tokens.TEXT_900)
	_north.name = "NorthIndicator"
	_north.tooltip_text = "North is at the top of the map."
	orientation.add_child(_north)
	_scale = _label("100 px = — m", Tokens.FS_TINY, Tokens.TEXT_500)
	_scale.name = "MapScale"
	_scale.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scale.tooltip_text = "Map scale at this zoom. Zoom with the mouse wheel."
	orientation.add_child(_scale)
	_mode = _label("Map view", Tokens.FS_MICRO, Tokens.TEXT_500)
	_mode.name = "PlanViewMode"
	_mode.theme_type_variation = &"TrackedLabel"
	_mode.tooltip_text = "Map view draws from above. 3D inspection lets you look around without changing the plan."
	orientation.add_child(_mode)

	# Height and grade legend.
	var legend := HBoxContainer.new()
	legend.name = "PlanLegend"
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_theme_constant_override("separation", 6)
	box.add_child(legend)
	for row in legend_rows():
		var item := HBoxContainer.new()
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_theme_constant_override("separation", 3)
		item.tooltip_text = str(row["tip"])
		var swatch := ColorRect.new()
		swatch.color = row["color"] as Color
		swatch.custom_minimum_size = Vector2(10.0, 10.0)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.tooltip_text = str(row["tip"])
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(swatch)
		var swatch_label := _label(str(row["label"]), Tokens.FS_MICRO, Tokens.TEXT_900)
		swatch_label.tooltip_text = str(row["tip"])
		item.add_child(swatch_label)
		legend.add_child(item)
	var contour := _label("Contours 1 m · 5 m", Tokens.FS_MICRO, Tokens.TEXT_500)
	contour.name = "ContourLegend"
	contour.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contour.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	contour.tooltip_text = "Minor height lines every 1 m, labelled major lines every 5 m."
	legend.add_child(contour)

	# Ground readout under the latest road.
	var ground_row := HBoxContainer.new()
	ground_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ground_row.add_theme_constant_override("separation", 6)
	box.add_child(ground_row)
	var ground_caption := _label("Ground here", Tokens.FS_MICRO, Tokens.TEXT_500)
	ground_caption.tooltip_text = "Height above sea level and ground grade under the latest road."
	ground_row.add_child(ground_caption)
	_terrain_readout = _label("—", Tokens.FS_TINY, Tokens.TEXT_900)
	_terrain_readout.name = "TerrainReadout"
	_terrain_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_terrain_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ground_row.add_child(_terrain_readout)

	# Placement aids and views.
	var toggles := HFlowContainer.new()
	toggles.name = "PlanToggles"
	toggles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toggles.add_theme_constant_override("h_separation", 4)
	toggles.add_theme_constant_override("v_separation", 4)
	box.add_child(toggles)
	_grid_button = _toggle("Grid", "Snap new roads to the grid. Independent of road magnets.")
	_grid_button.name = "PlanGridToggle"
	_grid_button.toggled.connect(_on_grid_toggled)
	toggles.add_child(_grid_button)
	_magnets_button = _toggle("Magnets", "Snap to existing road nodes and centrelines. Independent of grid snap.")
	_magnets_button.name = "PlanMagnetsToggle"
	_magnets_button.toggled.connect(_on_magnets_toggled)
	toggles.add_child(_magnets_button)
	_inspect_button = _toggle("Inspect in 3D", "Look at this road plan in 3D. The draft stays as it is.")
	_inspect_button.name = "PlanInspectToggle"
	_inspect_button.pressed.connect(_on_inspect_pressed)
	toggles.add_child(_inspect_button)
	_grade_button = _toggle("Grade", "Shade the ground by steepness. Works with height contours.")
	_grade_button.name = "PlanGradeToggle"
	_grade_button.pressed.connect(_on_grade_pressed)
	toggles.add_child(_grade_button)

	# Totals: the whole plan beside the latest span, so the local change and the
	# plan total never read as the same number.
	var totals := HBoxContainer.new()
	totals.name = "PlanTotals"
	totals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	totals.add_theme_constant_override("separation", 10)
	box.add_child(totals)
	var whole_col := VBoxContainer.new()
	whole_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	whole_col.add_theme_constant_override("separation", 1)
	whole_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	totals.add_child(whole_col)
	var whole_caption := _label("Whole plan", Tokens.FS_MICRO, Tokens.TEXT_500)
	whole_caption.theme_type_variation = &"TrackedLabel"
	whole_col.add_child(whole_caption)
	_total = _label("§ 0", Tokens.FS_TITLE, Tokens.TEXT_900)
	_total.name = "WholeTotal"
	_total.theme_type_variation = &"NumericStrong"
	_total.tooltip_text = "Total cost of every road in this plan. You pay once when you apply it."
	whole_col.add_child(_total)
	_summary = _label("0 m · 0.0% grade", Tokens.FS_MICRO, Tokens.TEXT_500)
	_summary.name = "WholeSummary"
	whole_col.add_child(_summary)

	var local_col := VBoxContainer.new()
	local_col.name = "LocalSpan"
	local_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	local_col.add_theme_constant_override("separation", 1)
	local_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	totals.add_child(local_col)
	var local_caption := _label("Latest span", Tokens.FS_MICRO, Tokens.TEXT_500)
	local_caption.theme_type_variation = &"TrackedLabel"
	local_col.add_child(local_caption)
	_local_delta = _label("§ 0", Tokens.FS_TITLE, Tokens.TEXT_900)
	_local_delta.name = "LocalTotal"
	_local_delta.theme_type_variation = &"NumericStrong"
	_local_delta.tooltip_text = "Price change for the road you drew last."
	local_col.add_child(_local_delta)

	# Latest span detail: length, grade and touched roads, under the totals.
	_local_detail = _label("No change yet. Draw a road to quote it.", Tokens.FS_MICRO, Tokens.TEXT_500)
	_local_detail.name = "LocalDetail"
	_local_detail.tooltip_text = "Length, worst grade and existing roads touched by the latest span."
	box.add_child(_local_detail)

	# Blocking reason, beside the totals it prevents.
	_reason = _label("", Tokens.FS_TINY, BAD_INK)
	_reason.name = "BlockingReason"
	_reason.visible = false
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.custom_minimum_size.x = WIDTH - PANEL_PAD * 2.0
	box.add_child(_reason)

	# Draft history.
	var history := HBoxContainer.new()
	history.mouse_filter = Control.MOUSE_FILTER_IGNORE
	history.add_theme_constant_override("separation", 6)
	box.add_child(history)
	_undo_button = _action_button("Undo", "Undo the last road in this plan (Ctrl+Z or Backspace).", &"PillButton")
	_undo_button.name = "PlanUndo"
	_undo_button.pressed.connect(_on_undo_pressed)
	history.add_child(_undo_button)
	_redo_button = _action_button("Redo", "Put the undone road back (Ctrl+Shift+Z).", &"PillButton")
	_redo_button.name = "PlanRedo"
	_redo_button.pressed.connect(_on_redo_pressed)
	history.add_child(_redo_button)

	# Finish the plan.
	var actions := HBoxContainer.new()
	actions.name = "PlanActions"
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_theme_constant_override("separation", 6)
	box.add_child(actions)
	_discard_button = _action_button("Discard plan", "Discard every road in this plan and leave Roads.", &"PillButton")
	_discard_button.name = "PlanDiscard"
	_discard_button.pressed.connect(_on_discard_pressed)
	actions.add_child(_discard_button)
	_apply_button = _action_button("Apply plan", "Build every road in this plan as one change (Ctrl+Z undoes all of it).", &"PrimaryButton")
	_apply_button.name = "PlanApply"
	_apply_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_button.pressed.connect(_on_apply_pressed)
	actions.add_child(_apply_button)


func _build_prompt() -> void:
	_prompt = Control.new()
	_prompt.name = "ExitPrompt"
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.visible = false
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_prompt)

	var shade := ColorRect.new()
	shade.name = "PromptShade"
	shade.color = Color(0.04, 0.09, 0.16, 0.36)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prompt.add_child(shade)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prompt.add_child(center)

	var card := PanelContainer.new()
	card.name = "ExitPromptCard"
	card.theme_type_variation = &"CardPanel"
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size = Vector2(PROMPT_WIDTH, 0.0)
	center.add_child(card)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, PROMPT_PAD)
	card.add_child(margin)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)

	var title := _label("Unsaved road plan", Tokens.FS_LABEL, Tokens.TEXT_900)
	title.name = "PromptTitle"
	box.add_child(title)
	_prompt_body = _label("", Tokens.FS_CAPTION, Tokens.TEXT_900)
	_prompt_body.name = "PromptBody"
	_prompt_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_body.custom_minimum_size.x = PROMPT_WIDTH - PROMPT_PAD * 2.0
	box.add_child(_prompt_body)
	var note := _label("Nothing is built or charged until you apply the plan.", Tokens.FS_MICRO, Tokens.TEXT_500)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = PROMPT_WIDTH - PROMPT_PAD * 2.0
	box.add_child(note)

	var buttons := HBoxContainer.new()
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_theme_constant_override("separation", 6)
	box.add_child(buttons)
	_prompt_discard_button = _action_button("Discard", "Discard the plan and leave Roads.", &"PillButton")
	_prompt_discard_button.name = "PromptDiscard"
	_prompt_discard_button.pressed.connect(_on_prompt_discard_pressed)
	buttons.add_child(_prompt_discard_button)
	_keep_button = _action_button("Keep editing", "Stay in Roads with this plan (Esc).", &"PillButton")
	_keep_button.name = "PromptKeep"
	_keep_button.pressed.connect(_on_keep_pressed)
	buttons.add_child(_keep_button)
	_prompt_apply_button = _action_button("Apply plan", "Build every road in this plan as one change.", &"PrimaryButton")
	_prompt_apply_button.name = "PromptApply"
	_prompt_apply_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_apply_button.pressed.connect(_on_prompt_apply_pressed)
	buttons.add_child(_prompt_apply_button)


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _toggle(text: String, tip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.theme_type_variation = &"PillButton"
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size.y = TOGGLE_HEIGHT
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = tip
	return button


func _action_button(text: String, tip: String, variation: StringName) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = variation
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size.y = Tokens.HIT_SIZE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.tooltip_text = tip
	return button


# --- intents ----------------------------------------------------------------

func _on_plan_changed() -> void:
	refresh()


func _on_tool_options_changed() -> void:
	refresh()


func _on_grid_toggled(on: bool) -> void:
	ToolService.set_option(&"snap", on)


func _on_magnets_toggled(on: bool) -> void:
	ToolService.set_option(&"magnets", on)


func _on_inspect_pressed() -> void:
	ToolService.road_plan_intent(&"inspect")


func _on_grade_pressed() -> void:
	ToolService.road_plan_intent(&"grade")


func _on_undo_pressed() -> void:
	ToolService.road_plan_intent(&"undo")


func _on_redo_pressed() -> void:
	ToolService.road_plan_intent(&"redo")


func _on_discard_pressed() -> void:
	ToolService.road_plan_intent(&"discard")


func _on_apply_pressed() -> void:
	ToolService.road_plan_intent(&"apply")


func _on_keep_pressed() -> void:
	ToolService.road_plan_intent(&"keep")


func _on_prompt_apply_pressed() -> void:
	ToolService.road_plan_intent(&"apply")


func _on_prompt_discard_pressed() -> void:
	ToolService.road_plan_intent(&"discard")


# --- prompt and layout ------------------------------------------------------

func _set_prompt(open: bool) -> void:
	if _prompt == null or _prompt.visible == open:
		return
	_prompt.visible = open
	if open and not _prompt_open and DisplayServer.get_name() != "headless":
		_keep_button.grab_focus()
	_prompt_open = open


func _on_resized() -> void:
	_request_dock()


func _queue_dock() -> void:
	_request_dock()


func _request_dock() -> void:
	if _dock_queued or not is_inside_tree():
		return
	_dock_queued = true
	_do_dock.call_deferred()


func _do_dock() -> void:
	_dock_queued = false
	dock(_requested_viewport, _bottom_inset)


func _viewport_area() -> Vector2:
	if _requested_viewport.x > 0.0 and _requested_viewport.y > 0.0:
		return _requested_viewport
	if size.x > 0.0 and size.y > 0.0:
		return size
	return get_viewport_rect().size


func _viewport_height() -> float:
	var area := _viewport_area()
	return area.y


func _collect_texts(node: Node, out: Array[String]) -> void:
	if not (node is CanvasItem) or not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Label and (node as Label).visible:
		out.append((node as Label).text)
	elif node is Button and (node as Button).visible:
		out.append((node as Button).text)
	for child in node.get_children():
		_collect_texts(child, out)
