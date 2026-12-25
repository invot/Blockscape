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
## Kept free under the panel: the notice history button sits in that corner.
const CORNER_BUTTON := Tokens.HIT_SIZE + 8.0
const POLL_SECONDS := 0.1
const BAD_INK := Color("a02836")
const TOGGLE_HEIGHT := 34.0
## RB3.4 teaching: short span advice and repair wording.
const SHORT_SPAN_M := 6.0
const MIN_SPAN_M := 2.0

var _scroll: ScrollContainer = null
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
var _free_button: Button = null
var _guides_button: Button = null
var _angle_button: Button = null
var _curve_button: Button = null
var _straighten_button: Button = null
var _finish_button: Button = null
var _snap_cue: Label = null
var _snap_label: Label = null
var _hint_label: Label = null
var _metrics_label: Label = null
var _advice_label: Label = null
var _warning_label: Label = null
var _guide: RoadMapGuide = null
var _angle_value := 0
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
		return
	if _handle_road_shortcut(event):
		get_viewport().set_input_as_handled()


## Keyboard path for the map actions: C curve, S straighten, Enter finish.
func _handle_road_shortcut(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return false
	if is_exit_prompt_open() or not ToolService.road_plan_active():
		return false
	var snapshot := ToolService.road_plan_snapshot()
	if bool(snapshot.get("inspecting", false)):
		return false
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus is LineEdit or focus is TextEdit:
		return false
	if focus is BaseButton and (key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER):
		return false
	var action := &""
	match key.keycode:
		KEY_C:
			action = &"curve"
		KEY_S:
			action = &"straighten"
		KEY_ENTER, KEY_KP_ENTER:
			action = &"finish"
		_:
			return false
	if not ToolService.road_plan_tool_intent(action):
		return false
	refresh()
	return true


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
	var view := build_view(snapshot, ToolService.get_option_specs())
	if not bool(view.get("visible", false)):
		_panel.visible = false
		_set_prompt(false)
		if _guide != null:
			_guide.visible = false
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
	_free_button.set_pressed_no_signal(bool(view["free"]))
	_guides_button.set_pressed_no_signal(bool(view["guides"]))
	_guides_button.visible = bool(view["guides_relevant"])
	_free_button.tooltip_text = (
		"Free draw is on: ignore grid and road magnets until you switch it off."
		if bool(view["free"])
		else "Free draw: ignore grid and road magnets. Hold Shift to bypass for one click."
	)
	_guides_button.tooltip_text = "Guide lines show parallel and tangent hints while drawing a road."
	_angle_value = int(view["angle_value"])
	_angle_button.text = "Angle: %s" % str(view["angle_text"])
	_angle_button.tooltip_text = "Turn angle step: %s. Click to cycle 45°, 90° and Free." % str(view["angle_text"])
	_snap_cue.text = str(view["snap_cue"])
	_snap_label.text = str(view["snap_text"])
	_snap_label.tooltip_text = str(view["snap_tip"])
	_hint_label.text = str(view["hint"])
	_hint_label.tooltip_text = str(view["hint"])
	_metrics_label.text = str(view["metrics"])
	_metrics_label.tooltip_text = "Local bend radius and latest span length."
	var advice := str(view["advice"])
	_advice_label.visible = not advice.is_empty()
	_advice_label.text = advice
	var warning := str(view["warning"])
	_warning_label.visible = not warning.is_empty()
	_warning_label.text = warning
	_curve_button.disabled = not bool(view["curve_enabled"])
	_straighten_button.disabled = not bool(view["straighten_enabled"])
	_finish_button.disabled = not bool(view["finish_enabled"])
	if _guide != null:
		_guide.refresh(snapshot)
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
	_prompt_body.text = "%s. Keep editing, Apply the plan, or Discard it." % str(view["spans"])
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
	var bottom := _bottom_inset + CORNER_BUTTON
	_fit_scroll(area.y - TOP_INSET - bottom - EDGE)
	var rect := dock_rect(area, _panel.get_combined_minimum_size(), bottom, _grip_screen())
	_panel.size = rect.size
	_panel.position = rect.position


## As tall as its rows, or as much of `room` as the fixed rows leave. Set only on a
## change: each change queues another dock.
func _fit_scroll(room: float) -> void:
	var fixed := _panel.get_combined_minimum_size().y - _scroll.get_combined_minimum_size().y
	var rows := (_scroll.get_child(0) as Control).get_combined_minimum_size().y
	var height := floorf(clampf(rows, 0.0, maxf(room - fixed, 0.0)))
	if not is_equal_approx(height, _scroll.custom_minimum_size.y):
		_scroll.custom_minimum_size.y = height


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


func get_free_button() -> Button:
	return _free_button


func get_guides_button() -> Button:
	return _guides_button


func get_angle_button() -> Button:
	return _angle_button


func get_curve_button() -> Button:
	return _curve_button


func get_straighten_button() -> Button:
	return _straighten_button


func get_finish_button() -> Button:
	return _finish_button


func get_snap_label() -> Label:
	return _snap_label


func get_snap_cue() -> Label:
	return _snap_cue


func get_hint_label() -> Label:
	return _hint_label


func get_metrics_label() -> Label:
	return _metrics_label


func get_advice_label() -> Label:
	return _advice_label


func get_warning_label() -> Label:
	return _warning_label


func get_guide() -> RoadMapGuide:
	return _guide


func get_curve_actions_text() -> Array[String]:
	return [
		_curve_button.text if _curve_button != null else "",
		_straighten_button.text if _straighten_button != null else "",
		_finish_button.text if _finish_button != null else "",
	]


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
static func build_view(snapshot: Dictionary, options: Array = []) -> Dictionary:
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
	var pending: Array = snapshot.get("pending_nodes", []) if snapshot.get("pending_nodes", []) is Array else []
	var inspecting := bool(snapshot.get("inspecting", false))
	var angle_row := option_row(options, &"angle_step")
	var angle_value := int(angle_row.get("value", 0))
	var angle_text := angle_label(angle_row, angle_value)
	var curve_enabled := not inspecting and (dirty or not pending.is_empty() or bool(snapshot.get("can_finish", false)))
	return {
		"visible": true,
		"dirty": dirty,
		"inspecting": bool(snapshot.get("inspecting", false)),
		"grade": bool(snapshot.get("grade", false)),
		"exit_pending": bool(snapshot.get("exit_pending", false)),
		"grid": bool(snapshot.get("grid", false)),
		"magnets": bool(snapshot.get("magnets", true)),
		"free": bool(snapshot.get("free", false)),
		"guides": bool(snapshot.get("guides", true)),
		"guides_relevant": not inspecting and (dirty or not pending.is_empty()),
		"snap_source": StringName(snapshot.get("snap_source", &"free")),
		"snap_cue": snap_cue(snapshot.get("snap_source", &"free")),
		"snap_text": snap_text(snapshot.get("snap_source", &"free")),
		"snap_tip": snap_tip(snapshot.get("snap_source", &"free")),
		"hint": hint_text(snapshot),
		"metrics": metrics_text(snapshot),
		"advice": repair_advice(snapshot),
		"warning": short_span_warning(snapshot),
		"angle_value": angle_value,
		"angle_text": angle_text,
		"curve_enabled": curve_enabled,
		"straighten_enabled": not inspecting and bool(snapshot.get("can_straighten", false)),
		"finish_enabled": not inspecting and bool(snapshot.get("can_finish", false)),
		"spans": spans_text(spans),
		"span_count": spans,
		"whole_total": HudFormat.format_money_whole(cost),
		"whole_summary": ("Added lane" if spans == 1 else "%s m · %.1f%% grade · added lane" % [_metres(length_m), grade]) if str(local.get("kind", "")) == "lane" else "%s m · %.1f%% grade" % [_metres(length_m), grade],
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


## The readable snap label for the winning source. Text, not colour alone, names it.
static func snap_text(source: Variant) -> String:
	match StringName(source if source != null else &""):
		&"node":
			return "Snap: Road node"
		&"anchor":
			return "Snap: Bend anchor"
		&"guide", &"tangent":
			return "Snap: Tangent guide"
		&"grid":
			return "Snap: Grid"
		&"angle":
			return "Snap: Clean angle"
		&"road", &"segment", &"centreline":
			return "Snap: Road centre"
		&"grip":
			return "Snap: Bend grip"
		&"continue":
			return "Snap: Continue ring"
		&"free", &"bypass", &"tool", &"", &"none":
			return "Snap: Free draw"
		_:
			return "Snap: Free draw"


## A shape cue beside the snap label so the state is readable without colour.
static func snap_cue(source: Variant) -> String:
	match StringName(source if source != null else &""):
		&"node":
			return "●"
		&"anchor":
			return "◆"
		&"guide", &"tangent":
			return "↗"
		&"grid":
			return "⊞"
		&"road", &"segment", &"centreline":
			return "▬"
		&"grip":
			return "◉"
		&"continue":
			return "○"
		_:
			return "✎"


static func snap_tip(source: Variant) -> String:
	match StringName(source if source != null else &""):
		&"node":
			return "Snapped to an existing road node."
		&"anchor":
			return "Snapped to an editable bend anchor on an existing road."
		&"guide", &"tangent":
			return "Following the tangent guide of a nearby road."
		&"grid":
			return "Snapped to the map grid."
		&"road", &"segment", &"centreline":
			return "Snapped to the centre line of an existing road."
		&"grip":
			return "Holding the bend grip in the middle of this span."
		&"continue":
			return "Picking up the continuation ring of this road."
		_:
			return "Free draw: the road follows the pointer without snapping."


## One short contextual line for the next action.
static func hint_text(snapshot: Dictionary) -> String:
	if bool(snapshot.get("inspecting", false)):
		return "3D inspection: drag to look around. Esc returns to the map."
	var reason := str(snapshot.get("reason", "")).strip_edges()
	if not reason.is_empty():
		return "Can't place this yet: %s" % reason
	var pending: Array = snapshot.get("pending_nodes", []) if snapshot.get("pending_nodes", []) is Array else []
	var items: Array = snapshot.get("items", []) if snapshot.get("items", []) is Array else []
	if bool(snapshot.get("moves_nodes", false)):
		return "Drag a white dot, or click it and click its new place." if items.is_empty() else "Drag the next white dot, or Apply the plan."
	if not pending.is_empty():
		if bool(snapshot.get("can_straighten", false)):
			return "Drag the middle dot to bend, or press Straighten (S). Enter finishes."
		return "Click to add the next bend. Drag the middle dot to curve it. Enter finishes."
	if bool(snapshot.get("can_straighten", false)):
		return "Drag the middle dot, or press Straighten (S), to ease this bend."
	if items.is_empty():
		return "Click the ground to start. Click again to add a bend; drag the middle dot to curve."
	return "Click the ground to start the next road, or Apply the plan."


## Local bend radius and span length, worded for the teaching card.
static func metrics_text(snapshot: Dictionary) -> String:
	var grip: Dictionary = snapshot.get("bend_grip", {}) if snapshot.get("bend_grip", {}) is Dictionary else {}
	var items: Array = snapshot.get("items", []) if snapshot.get("items", []) is Array else []
	var length_m := 0.0
	if not items.is_empty() and items[items.size() - 1] is Dictionary:
		length_m = float((items[items.size() - 1] as Dictionary).get("length_m", 0.0))
	elif not bool(snapshot.get("dirty", false)):
		length_m = float(snapshot.get("length_m", 0.0))
	var has_radius := not grip.is_empty() and float(grip.get("radius", 0.0)) > 0.0
	if has_radius and length_m > 0.0:
		return "Bend grip %.1f m · Span %s m" % [float(grip["radius"]), _metres(length_m)]
	if has_radius:
		return "Bend grip %.1f m · Span —" % float(grip["radius"])
	if length_m > 0.0:
		return "Bend radius — · Span %s m" % _metres(length_m)
	return "Bend radius — · Span —"


## Short local repair wording from the refusal reason or a tight curve preview.
static func repair_advice(snapshot: Dictionary) -> String:
	var reason := str(snapshot.get("reason", "")).strip_edges()
	if not reason.is_empty():
		var lower := reason.to_lower()
		if lower.contains("tight") or lower.contains("folds") or lower.contains("crosses"):
			return "Repair: drag the middle dot outward or press Straighten (S)."
		if lower.contains("too short") or lower.contains("at least 2 m"):
			return "Repair: drag the end farther away, at least 2 m past the start."
		if lower.contains("angle") or lower.contains("45"):
			return "Repair: move the end point so the roads meet at 45° or wider."
		return "Repair: move the end point, or press Esc to cancel this preview."
	if bool(snapshot.get("can_straighten", false)):
		return "Repair: drag the middle dot outward or press Straighten (S)."
	return ""


## A short-span warning before the player applies a road that is too small.
static func short_span_warning(snapshot: Dictionary) -> String:
	var items: Array = snapshot.get("items", []) if snapshot.get("items", []) is Array else []
	if items.is_empty() or not (items[items.size() - 1] is Dictionary):
		return ""
	var length_m := float((items[items.size() - 1] as Dictionary).get("length_m", 0.0))
	if length_m <= 0.0:
		return ""
	if length_m < MIN_SPAN_M:
		return "! Too short: roads need at least 2 m. Drag the end farther."
	if length_m < SHORT_SPAN_M:
		return "! Short span: %s m. Add another bend so cars can use it." % _metres(length_m)
	return ""


## The option row a tool exposes with `id`, or {} when the tool is not a road tool.
static func option_row(options: Array, id: StringName) -> Dictionary:
	for raw in options:
		if raw is ToolOption and StringName((raw as ToolOption).id) == id:
			var spec := raw as ToolOption
			return {"value": spec.value, "options": spec.options, "unit": spec.unit}
		if raw is Dictionary and StringName((raw as Dictionary).get("id", &"")) == id:
			return raw
	return {}


static func angle_label(row: Dictionary, value: int) -> String:
	var labels: Variant = row.get("options", PackedStringArray())
	if labels is PackedStringArray or labels is Array:
		var size: int = (labels as Variant).size()
		if size > 0:
			var text := str((labels as Variant)[clampi(value, 0, size - 1)])
			if not text.is_empty():
				return text if text == "Free" else "%s°" % text
	return "Free" if value == 2 else ("%d°" % [45 if value == 0 else 90])


## Panel rectangle for a viewport. Prefers the right edge, but slides to the
## left edge when the bend grip would sit under the panel and price text.
static func dock_rect(
	area: Vector2, panel_size: Vector2, bottom_inset: float, grip_screen: Vector2 = Vector2.INF
) -> Rect2:
	var size := panel_size
	var room := maxf(area.y - TOP_INSET - bottom_inset - EDGE, 0.0)
	if room > 0.0 and size.y > room:
		size.y = room
	var y := maxf(TOP_INSET, area.y - bottom_inset - EDGE - size.y)
	var right := Vector2(maxf(EDGE, area.x - size.x - EDGE), y)
	var result := Rect2(right, size)
	if grip_screen == Vector2.INF:
		return result
	if not result.grow(12.0).has_point(grip_screen):
		return result
	var left := Rect2(Vector2(EDGE, y), size)
	if not left.grow(12.0).has_point(grip_screen):
		return left
	return result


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
		return "No change yet."
	var touches := "no road touched" if owners <= 0 else ("touches 1 road" if owners == 1 else "touches %d roads" % owners)
	if str(local.get("kind", "")) == "lane":
		return "Added lane beside the road · %s" % touches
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

	# First-run teaching card (RB3.4).
	_guide = RoadMapGuide.new()
	_guide.name = "RoadMapGuide"
	_guide.dismissed.connect(_on_guide_dismissed)
	box.add_child(_guide)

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

	# Winning snap and the next short hint (RB3.4).
	var snap_row := HBoxContainer.new()
	snap_row.name = "SnapRow"
	snap_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	snap_row.add_theme_constant_override("separation", 6)
	box.add_child(snap_row)
	_snap_cue = _label("✎", Tokens.FS_TINY, Tokens.TEXT_900)
	_snap_cue.name = "SnapCue"
	_snap_cue.tooltip_text = "Shape cue for the active snap."
	snap_row.add_child(_snap_cue)
	_snap_label = _label("Snap: Free draw", Tokens.FS_TINY, Tokens.TEXT_900)
	_snap_label.name = "SnapReadout"
	_snap_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	snap_row.add_child(_snap_label)
	_hint_label = _label("", Tokens.FS_MICRO, Tokens.TEXT_500)
	_hint_label.name = "ContextHint"
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.custom_minimum_size.x = WIDTH - PANEL_PAD * 2.0
	box.add_child(_hint_label)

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
	_free_button = _toggle("Free", "Free draw: ignore grid and road magnets. Hold Shift to bypass for one click.")
	_free_button.name = "PlanFreeToggle"
	_free_button.toggled.connect(_on_free_toggled)
	toggles.add_child(_free_button)
	_grid_button = _toggle("Grid", "Snap new roads to the grid. Independent of road magnets.")
	_grid_button.name = "PlanGridToggle"
	_grid_button.toggled.connect(_on_grid_toggled)
	toggles.add_child(_grid_button)
	_magnets_button = _toggle("Road", "Snap to existing road nodes, centre lines and bend anchors. Independent of grid snap.")
	_magnets_button.name = "PlanMagnetsToggle"
	_magnets_button.toggled.connect(_on_magnets_toggled)
	toggles.add_child(_magnets_button)
	_guides_button = _toggle("Guides", "Show parallel and tangent guide lines while drawing a road.")
	_guides_button.name = "PlanGuidesToggle"
	_guides_button.toggled.connect(_on_guides_toggled)
	toggles.add_child(_guides_button)
	_angle_button = _action_button("Angle: Free", "Turn angle step: Free. Click to cycle 45°, 90° and Free.", &"PillButton")
	_angle_button.name = "PlanAngleButton"
	_angle_button.toggle_mode = false
	_angle_button.custom_minimum_size.y = TOGGLE_HEIGHT
	_angle_button.pressed.connect(_on_angle_pressed)
	toggles.add_child(_angle_button)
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
	_local_detail = _label("No change yet.", Tokens.FS_MICRO, Tokens.TEXT_500)
	_local_detail.name = "LocalDetail"
	_local_detail.tooltip_text = "Length, worst grade and existing roads touched by the latest span."
	box.add_child(_local_detail)

	# Local radius, length, short-span warning and repair advice (RB3.4).
	_metrics_label = _label("Bend radius — · Span —", Tokens.FS_MICRO, Tokens.TEXT_500)
	_metrics_label.name = "LocalMetrics"
	box.add_child(_metrics_label)
	_warning_label = _label("", Tokens.FS_TINY, BAD_INK)
	_warning_label.name = "ShortSpanWarning"
	_warning_label.visible = false
	_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warning_label.custom_minimum_size.x = WIDTH - PANEL_PAD * 2.0
	box.add_child(_warning_label)
	_advice_label = _label("", Tokens.FS_TINY, Tokens.TEXT_500)
	_advice_label.name = "RepairAdvice"
	_advice_label.visible = false
	_advice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_advice_label.custom_minimum_size.x = WIDTH - PANEL_PAD * 2.0
	box.add_child(_advice_label)

	# Shape actions: Curve, Straighten and Finish through the public tool intents.
	var shape_row := HBoxContainer.new()
	shape_row.name = "PlanCurveActions"
	shape_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shape_row.add_theme_constant_override("separation", 6)
	box.add_child(shape_row)
	_curve_button = _action_button("Curve (C)", "Bend this span into a smooth curve (C).", &"PillButton")
	_curve_button.name = "PlanCurve"
	_curve_button.pressed.connect(_on_curve_pressed)
	shape_row.add_child(_curve_button)
	_straighten_button = _action_button("Straighten (S)", "Straighten this bend into a plain road (S).", &"PillButton")
	_straighten_button.name = "PlanStraighten"
	_straighten_button.pressed.connect(_on_straighten_pressed)
	shape_row.add_child(_straighten_button)
	_finish_button = _action_button("Finish (Enter)", "Finish this road at the last point (Enter).", &"PillButton")
	_finish_button.name = "PlanFinish"
	_finish_button.pressed.connect(_on_finish_pressed)
	shape_row.add_child(_finish_button)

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

	# A low window (150 %) scrolls what is between the title and the reason, so the
	# totals never push Apply off the screen or over the drawer.
	var middle := VBoxContainer.new()
	middle.name = "PlanMiddle"
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_theme_constant_override("separation", 6)
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for child: Node in box.get_children().slice(1, _reason.get_index()):
		box.remove_child(child)
		middle.add_child(child)
	_scroll = ScrollContainer.new()
	_scroll.name = "PlanScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.add_child(middle)
	box.add_child(_scroll)
	box.move_child(_scroll, 1)
	middle.minimum_size_changed.connect(_queue_dock, CONNECT_DEFERRED)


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
	if variation == &"PillButton":
		# The theme has no focus colour for pills; the white default is invisible on them.
		button.add_theme_color_override("font_focus_color", Tokens.TEXT_900)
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


func _on_free_toggled(on: bool) -> void:
	ToolService.set_option(&"free", on)


func _on_guides_toggled(on: bool) -> void:
	ToolService.set_option(&"guides", on)


func _on_angle_pressed() -> void:
	var row := option_row(ToolService.get_option_specs(), &"angle_step")
	var count := 3
	var labels: Variant = row.get("options", PackedStringArray())
	if labels is PackedStringArray or labels is Array:
		count = maxi(1, (labels as Variant).size())
	ToolService.set_option(&"angle_step", (_angle_value + 1) % count)


func _on_curve_pressed() -> void:
	ToolService.road_plan_tool_intent(&"curve")


func _on_straighten_pressed() -> void:
	ToolService.road_plan_tool_intent(&"straighten")


func _on_finish_pressed() -> void:
	ToolService.road_plan_tool_intent(&"finish")


func _on_guide_dismissed() -> void:
	refresh()


## Bring the first-run guide back after it was dismissed.
func reopen_guide() -> void:
	RoadMapGuide.reset_memory()
	refresh()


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


## Screen point of the bend grip, or Vector2.INF without a camera or grip.
func _grip_screen() -> Vector2:
	var snapshot := ToolService.road_plan_snapshot()
	var grip: Variant = snapshot.get("bend_grip", {})
	if not (grip is Dictionary) or (grip as Dictionary).is_empty():
		return Vector2.INF
	var at: Variant = (grip as Dictionary).get("position", null)
	if not (at is Vector3) or not is_inside_tree():
		return Vector2.INF
	var refs := WorldRefs.current
	if refs == null or not is_instance_valid(refs):
		return Vector2.INF
	var camera := refs.camera as Camera3D
	if camera == null or not is_instance_valid(camera) or camera.is_position_behind(at as Vector3):
		return Vector2.INF
	return camera.unproject_position(at as Vector3)


func _collect_texts(node: Node, out: Array[String]) -> void:
	if not (node is CanvasItem) or not (node as CanvasItem).is_visible_in_tree():
		return
	if node is Label and (node as Label).visible:
		out.append((node as Label).text)
	elif node is Button and (node as Button).visible:
		out.append((node as Button).text)
	for child in node.get_children():
		_collect_texts(child, out)
