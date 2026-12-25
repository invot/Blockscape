class_name RoadLaneOverlay
extends Control
## Wave 4 RB4.5: the lane-add preview and local controls. It reads only
## ToolService.road_lane_snapshot() and sends road_lane_intent(); never edits the
## graph, money or history. Labels distinguish Follow/Continue beside from Branch
## and Merge into lane, show the join target, taper, cost and blocked reason.

signal closed

const COLOUR_FIXED := Color(0.86, 0.9, 0.94, 1.0)
const COLOUR_ADD := Color(0.3, 0.82, 0.74, 1.0)
const COLOUR_MERGE := Color(0.95, 0.7, 0.32, 1.0)
const COLOUR_BLOCKED := Color(0.95, 0.4, 0.4, 1.0)
const HIT_MARKER_PX := 32.0

var host_id: StringName = &""
var selected_id: StringName = &""
var ui_scale: float = 1.0
var _projection := Callable()
var _view_origin := Vector2.ZERO
var _view_pixels_per_m := 4.0
var _snapshot: Dictionary = {}
var _handles: Array[Dictionary] = []
var _panel: PanelContainer = null
var _title: Label = null
var _side_label: Label = null
var _arrival_label: Label = null
var _detail_label: Label = null
var _cost_label: Label = null
var _warning_label: Label = null
var _bays_label: Label = null
var _add_button: Button = null
var _continue_button: Button = null
var _merge_button: Button = null
var _flip_button: Button = null
var _remove_button: Button = null
var _accept_button: Button = null
var _cancel_button: Button = null
var _parking_button: Button = null
var _focus_ring_id: StringName = &""
var _serial := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_build()
	if not ToolService.road_plan_changed.is_connected(_on_changed):
		ToolService.road_plan_changed.connect(_on_changed)
	refresh()


func _exit_tree() -> void:
	if ToolService.road_plan_changed.is_connected(_on_changed):
		ToolService.road_plan_changed.disconnect(_on_changed)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _projection.is_valid():
		var id := _planned_road()
		if id != selected_id and not ToolService.road_lane_active():
			set_selected(id)
		_handles = RoadLaneInput.shown
		queue_redraw()
	if ToolService.road_lane_changed_serial() != _serial:
		_serial = ToolService.road_lane_changed_serial()
		refresh()


## The road selected before planning began; it keeps its handles.
func _planned_road() -> StringName:
	var selected := SelectionService.get_selected()
	if not RoadTool.lanes_are_drawn or not bool(ToolService.road_plan_snapshot().get("active", false)) or selected == null or not selected.has_method(&"get_segment_id"):
		return &""
	return StringName(str(selected.call(&"get_segment_id")))


## `project` takes a point of the world to this overlay.
func set_projection(project: Callable) -> void:
	_projection = project
	queue_redraw()


## Flat test/board projection for headless evidence without a 3D viewport.
func set_view_transform(origin: Vector2, pixels_per_m: float = 4.0) -> void:
	_view_origin = origin
	_view_pixels_per_m = maxf(pixels_per_m, 0.1)
	_projection = Callable()
	queue_redraw()


func set_selected(segment_id: StringName) -> void:
	selected_id = segment_id
	host_id = segment_id
	if _add_button != null:
		_add_button.visible = not host_id.is_empty()
	refresh()


func set_handles(handles: Array[Dictionary]) -> void:
	_handles = handles
	queue_redraw()


func set_focus_handle(handle_id: StringName) -> void:
	_focus_ring_id = handle_id
	queue_redraw()


func project_xz(xz: Vector2) -> Vector2:
	if _projection.is_valid():
		return _projection.call(Vector3(xz.x, TerrainService.get_height_at(xz.x, xz.y), xz.y))
	return _view_origin + xz * _view_pixels_per_m * Vector2(1.0, -1.0)


func trigger_add_lane() -> bool:
	if host_id.is_empty():
		return false
	if not ToolService.road_lane_active() or StringName(str(_snapshot.get("host_id", ""))) != host_id:
		var network := RoadService.get_network()
		var segment := network.get_segment(host_id) if network != null else null
		if segment == null:
			return false
		var length := segment.get_length()
		var end_m := maxf(24.0, length - 24.0)
		var start_m := minf(20.0, length * 0.2)
		var branch_m := minf(end_m - 1.0, roundf((start_m + end_m) * 0.5 + 4.0))
		ToolService.road_lane_begin(host_id, {
			"side": 1, "arrival": "continue", "start_m": start_m,
			"end_m": minf(length - 2.0, end_m), "branch_m": branch_m,
		})
	return true


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "LanePanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(300, 0)
	add_child(_panel)
	var col := VBoxContainer.new()
	col.name = "LaneColumn"
	_panel.add_child(col)
	_title = _make_label("Add lane", true)
	col.add_child(_title)
	_side_label = _make_label("Side: Right side", false)
	col.add_child(_side_label)
	_arrival_label = _make_label("Arrival: Continue beside", false)
	col.add_child(_arrival_label)
	_detail_label = _make_label("", false)
	col.add_child(_detail_label)
	_cost_label = _make_label("Cost: $0.00", false)
	col.add_child(_cost_label)
	_bays_label = _make_label("Displaced bays: 0", false)
	col.add_child(_bays_label)
	_warning_label = _make_label("", false)
	_warning_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_warning_label)
	_add_button = _make_button("Add lane", "Start a lane beside the selected road.", &"add")
	col.add_child(_add_button)
	_continue_button = _make_button("Continue beside", "Add a full lane beside the receiving lane. Two forward arrows, broken divider.", &"continue")
	col.add_child(_continue_button)
	_merge_button = _make_button("Merge into lane", "Taper the added strip into the receiving lane after a parallel run.", &"merge")
	col.add_child(_merge_button)
	_flip_button = _make_button("Flip side", "Move the lane to the other side of the selected road.", &"flip")
	col.add_child(_flip_button)
	_parking_button = _make_button("Use parking spaces", "Approve the legal parking-to-travel conversion.", &"approve_parking")
	col.add_child(_parking_button)
	_remove_button = _make_button("Remove lane", "Remove this staged lane from the plan.", &"remove")
	col.add_child(_remove_button)
	_accept_button = _make_button("Accept lane", "Commit this lane edit as one reversible district transaction.", &"accept")
	col.add_child(_accept_button)
	_cancel_button = _make_button("Cancel", "Discard this staged lane edit.", &"cancel")
	col.add_child(_cancel_button)
	_apply_scale()


func _make_label(text: String, strong: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", int((17 if strong else 14) * ui_scale))
	label.add_theme_color_override("font_color", Tokens.INK_900)
	return label


func _make_button(text: String, tooltip: String, action: StringName) -> Button:
	var button := Button.new()
	button.name = "LaneButton_%s" % String(action)
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(0, int(34.0 * ui_scale))
	button.pressed.connect(func() -> void: _send(action))
	return button


func _apply_scale() -> void:
	if _panel != null:
		_panel.custom_minimum_size = Vector2(300.0 * ui_scale, 0)
	for node in [_title, _side_label, _arrival_label, _detail_label, _cost_label, _bays_label, _warning_label]:
		if node is Label:
			var label := node as Label
			var base := 17 if label == _title else 14
			label.add_theme_font_size_override("font_size", int(base * ui_scale))
	for button in [_add_button, _continue_button, _merge_button, _flip_button, _parking_button, _remove_button, _accept_button, _cancel_button]:
		if button is Button:
			(button as Button).custom_minimum_size = Vector2(0, int(34.0 * ui_scale))


func set_ui_scale(scale: float) -> void:
	ui_scale = clampf(scale, 0.75, 2.5)
	_apply_scale()


func _send(action: StringName) -> void:
	if action == &"add":
		trigger_add_lane()
		return
	var handled := ToolService.road_lane_intent(action)
	if handled and action in [&"cancel", &"remove", &"accept", &"apply"]:
		closed.emit()
	refresh()


func _on_changed() -> void:
	refresh()


## Over the sandbox card while a lane is edited: under it the title was covered.
func _place() -> void:
	if _panel == null or not is_inside_tree():
		return
	_panel.size = Vector2.ZERO
	_panel.position = Vector2(16.0, 60.0)


func refresh() -> void:
	_place.call_deferred()
	_snapshot = ToolService.road_lane_snapshot()
	if not _snapshot.is_empty():
		host_id = StringName(str(_snapshot.get("host_id", host_id)))
	var active := not _snapshot.is_empty()
	# CR-212: the Add lane inspector only stays up while a road plan is open (or a
	# lane session is live). A closed plan must not leave its panel over the next tool.
	var planning := bool(ToolService.road_plan_snapshot().get("active", false))
	if _panel != null:
		_panel.visible = active or (not host_id.is_empty() and planning)
	if _add_button != null:
		_add_button.visible = not host_id.is_empty() and not active
	for button in [_continue_button, _merge_button, _flip_button, _parking_button, _remove_button, _accept_button, _cancel_button]:
		if button != null:
			(button as Button).visible = active
	if _parking_button != null:
		var needs_parking := active and bool(_snapshot.get("parking_approval_required", false))
		_parking_button.visible = needs_parking
		if needs_parking:
			_parking_button.text = "Use %d parking spaces" % int(_snapshot.get("parking_loss", 0))
	if not active:
		if _title != null:
			_title.text = "Add lane"
		if _detail_label != null:
			_detail_label.text = "Select Add lane beside the road."
		if _warning_label != null:
			_warning_label.text = ""
		queue_redraw()
		return
	var arrival := str(_snapshot.get("arrival", "continue"))
	var arrival_label := str(_snapshot.get("arrival_label", "Continue beside"))
	_arrival_label.text = "Arrival: %s" % arrival_label
	_side_label.text = "Side: %s" % str(_snapshot.get("side_label", "Right side"))
	var split_m := float(_snapshot.get("split_m", -1.0))
	var target_id := StringName(str(_snapshot.get("target_id", "")))
	var host := StringName(str(_snapshot.get("host_id", host_id)))
	var detail := "From %.0f m to %.0f m · entry %.0f m · taper %.0f m" % [
		float(_snapshot.get("start_m", 0.0)), float(_snapshot.get("end_m", 0.0)),
		float(_snapshot.get("taper_in_m", 0.0)), float(_snapshot.get("taper_out_m", 0.0)),
	]
	if split_m >= 0.0:
		detail += " · split %.0f m" % split_m
	if arrival == "merge":
		detail += " · into the existing lane" if target_id == host else " · into the next street"
	elif not target_id.is_empty():
		detail += " · joins the next stretch" if target_id != host else " · joins beside this street"
	_detail_label.text = detail
	var price := int(_snapshot.get("price_cents", 0))
	_cost_label.text = "Cost: %s" % EconomyManager.format_cents(price)
	var bays := (_snapshot.get("affected_sites", []) as Array).size()
	_bays_label.text = "Displaced bays: %d%s" % [bays, " (hatched)" if bays > 0 else ""]
	var reason := str(_snapshot.get("reason", ""))
	_warning_label.text = "" if reason.is_empty() else "! %s" % reason
	_warning_label.add_theme_color_override("font_color", COLOUR_BLOCKED if not reason.is_empty() else Tokens.INK_900)
	_title.text = "Branch · %s" % ("Merge into lane" if arrival == "merge" else "Continue beside") if split_m >= 0.0 else ("Merge into lane" if arrival == "merge" else "Add lane")
	_accept_button.disabled = not bool(_snapshot.get("can_apply", false))
	_continue_button.button_pressed = arrival == "continue"
	_merge_button.button_pressed = arrival == "merge"
	queue_redraw()


func _draw() -> void:
	var active := not _snapshot.is_empty()
	if active:
		_draw_lane_preview()
	_draw_handles()


func _draw_handles() -> void:
	for raw in _handles:
		var handle: Dictionary = raw
		var world: Variant = handle.get("world", Vector3.ZERO)
		var xz := Vector2((world as Vector3).x, (world as Vector3).z)
		var center := project_xz(xz)
		var available := bool(handle.get("available", true))
		var colour := COLOUR_ADD if available else COLOUR_BLOCKED
		draw_arc(center, HIT_MARKER_PX * 0.5, 0.0, TAU, 20, Color(colour, 0.35), 1.5)
		draw_circle(center, 9.0, colour if available else Color(colour, 0.35))
		var side := int(handle.get("side", 1))
		draw_line(center + Vector2(-5, 0), center + Vector2(5, 0), Tokens.INK_900, 2.0)
		if available:
			draw_line(center + Vector2(0, -5), center + Vector2(0, 5), Tokens.INK_900, 2.0)
		else:
			draw_line(center + Vector2(-5, -5), center + Vector2(5, 5), colour, 2.0)
		if StringName(str(handle.get("id", ""))) == _focus_ring_id:
			draw_arc(center, HIT_MARKER_PX * 0.5 + 3.0, 0.0, TAU, 24, COLOUR_FIXED, 2.5)
		if side == 0:
			continue


func _draw_lane_preview() -> void:
	var arrival := str(_snapshot.get("arrival", "continue"))
	var blocked := bool(_snapshot.get("blocked", false)) or not str(_snapshot.get("reason", "")).is_empty()
	var colour := COLOUR_BLOCKED if blocked else (COLOUR_MERGE if arrival == "merge" else COLOUR_ADD)
	var samples: Array = _snapshot.get("samples", [])
	if samples.size() >= 2:
		for i in range(samples.size() - 1):
			var a: Dictionary = samples[i]
			var b: Dictionary = samples[i + 1]
			if int(a.get("segment_id", &"")) != int(b.get("segment_id", &"")):
				pass
			var a_center := project_xz(a["center"] as Vector2)
			var b_center := project_xz(b["center"] as Vector2)
			var a_inner := project_xz(a["inner_edge"] as Vector2)
			var b_inner := project_xz(b["inner_edge"] as Vector2)
			var a_outer := project_xz(a["outer_edge"] as Vector2)
			var b_outer := project_xz(b["outer_edge"] as Vector2)
			# Fixed host edge is the inner boundary; ghost strip fills to the outer edge.
			if str(a.get("part", "")) == str(b.get("part", "")):
				draw_line(a_center, b_center, Color(colour, 0.45), 1.5)
				draw_line(a_inner, b_inner, COLOUR_FIXED, 2.0)
				draw_line(a_outer, b_outer, colour, 2.0)
			else:
				draw_line(a_center, b_center, Color(colour, 0.6), 2.0)
				draw_line(a_outer, b_outer, colour, 2.0)
		_draw_arrows(samples, arrival, colour)
		var split_m := float(_snapshot.get("split_m", -1.0))
		if split_m >= 0.0:
			var split_xz: Vector2 = _snapshot.get("split_point", Vector2.ZERO)
			var split_px := project_xz(split_xz)
			draw_arc(split_px, 8.0, 0.0, TAU, 16, COLOUR_FIXED, 2.5)
			draw_line(split_px + Vector2(-5, 5), split_px + Vector2(5, -5), COLOUR_FIXED, 2.0)
			draw_string(ThemeDB.fallback_font, split_px + Vector2(10, -8), "Split %.0f m" % split_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COLOUR_FIXED)
		var bays := (_snapshot.get("affected_sites", []) as Array).size()
		if bays > 0:
			var first: Dictionary = samples[0]
			var origin := project_xz(first["center"] as Vector2)
			for i in bays:
				var box := Rect2(origin + Vector2(i * 16.0, 12.0), Vector2(14, 10))
				draw_rect(box, Color(colour, 0.25), true)
				for k in 3:
					draw_line(box.position + Vector2(k * 5.0, 0), box.position + Vector2(k * 5.0 + 5.0, 10), colour, 1.5)
	# Readable names only: never print a road id on the map or in the panel.
	var target_id := StringName(str(_snapshot.get("target_id", "")))
	var host := StringName(str(_snapshot.get("host_id", host_id)))
	var target_text := ""
	if arrival == "merge":
		target_text = "↘ merge into the existing lane" if target_id == host else "↘ merge into the next street"
	elif not target_id.is_empty():
		target_text = "→ beside the next stretch" if target_id != host else "→ beside this street"
	if not target_text.is_empty():
		draw_string(ThemeDB.fallback_font, Vector2(18, 78), target_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, COLOUR_FIXED)


func _draw_arrows(samples: Array, arrival: String, colour: Color) -> void:
	if samples.size() < 2:
		return
	var mid_index := samples.size() / 2
	var a: Dictionary = samples[mid_index]
	var b: Dictionary = samples[mini(mid_index + 1, samples.size() - 1)]
	var a_px := project_xz(a["center"] as Vector2)
	var b_px := project_xz(b["center"] as Vector2)
	var dir := (b_px - a_px).normalized()
	if dir.length_squared() <= 0.001:
		dir = Vector2.RIGHT
	var right := Vector2(-dir.y, dir.x)
	if arrival == "merge":
		# One inward arrow: from the added strip toward the receiving lane.
		var inward := right * (-1.0 if int(_snapshot.get("side", 1)) > 0 else 1.0)
		var tip := a_px + inward * 18.0
		draw_line(a_px - inward * 14.0, tip, colour, 2.5)
		draw_line(tip, tip - dir * 6.0 + inward * 5.0, colour, 2.5)
		draw_line(tip, tip + dir * 6.0 + inward * 5.0, colour, 2.5)
	else:
		# Continue beside: two forward arrows with a broken divider between them.
		for raw_offset in [-9.0, 9.0]:
			var offset := float(raw_offset)
			var base: Vector2 = a_px + right * offset
			var tip2: Vector2 = base + dir * 20.0
			draw_line(base, tip2, colour, 2.2)
			draw_line(tip2, tip2 - dir * 6.0 + right * 4.0, colour, 2.2)
			draw_line(tip2, tip2 - dir * 6.0 - right * 4.0, colour, 2.2)
		for dash in 3:
			var from := a_px - dir * 8.0 + dir * (dash * 8.0)
			draw_line(from, from + dir * 4.0, COLOUR_FIXED, 1.5)
