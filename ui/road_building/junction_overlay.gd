class_name JunctionOverlay
extends Control
## Wave 6 RB6.5: junction edit overlay. Reads only ToolService.road_junction_snapshot()
## and sends road_junction_intent(); it never edits the graph, money or history.
## Active movements show as local arrow labels over dimmed alternatives. Preset
## buttons come first; advanced turn, phase and crossing controls follow.
##
## CR-212: the player opens it from Landscape > Roads > Upgrade junction, which starts
## a map picker (`begin_pick`) and opens the panel on the chosen junction. Every visible
## label uses readable arm names (North arm, West arm ...), never road or phase ids,
## and the price uses the district currency sign.

signal closed

const COLOUR_TEXT := Color(0.9, 0.93, 0.96, 1.0)
const COLOUR_DIM := Color(0.55, 0.6, 0.66, 1.0)
const COLOUR_ACTIVE := Color(0.3, 0.82, 0.74, 1.0)
const COLOUR_WARN := Color(0.95, 0.45, 0.35, 1.0)
const COLOUR_BACK := Color(0.05, 0.07, 0.09, 0.82)
const ARROWS := {"straight": "UP", "left": "LEFT", "right": "RIGHT"}
const PICK_RADIUS_PX := 24.0

var ui_scale: float = 1.0
var _snapshot: Dictionary = {}
var _panel: PanelContainer = null
var _title: Label = null
const PANEL_TOP := 60.0

var _turns_scroll: ScrollContainer = null
var _main_label: Label = null
var _yield_label: Label = null
var _phase_strip: HBoxContainer = null
var _conflict_label: Label = null
var _cost_label: Label = null
var _roundabout_label: Label = null
var _buttons: Dictionary = {}
var _arrows: Dictionary = {}
var _turn_buttons: Dictionary = {}
var _crossing_buttons: Dictionary = {}
var _playing: bool = false
var _play_index: int = 0
var _serial: int = -1
var _focus_index: int = 0
var _focus_ring: Array[String] = []
var _project: Callable = Callable()
var _diagram: Dictionary = {}
var _drag_arm: StringName = &""
var _pick_mode: bool = false
var _pick_nodes: Array[Dictionary] = []
var _pick_hover: StringName = &""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_build()
	get_viewport().size_changed.connect(_place)
	refresh()


func _process(_delta: float) -> void:
	var serial := ToolService.road_junction_changed_serial()
	if serial != _serial:
		_serial = serial
		refresh()
	elif _pick_mode:
		_refresh_pick_nodes()
		queue_redraw()
	elif not _snapshot.is_empty() and _project.is_valid(): # The map moves under it.
		_update_diagram()
		queue_redraw()


## On the left (the road plan holds the right), over the sandbox card while a
## junction is edited, and above the drawer.
func _place() -> void:
	if _panel == null or not is_inside_tree() or not visible or _snapshot.is_empty():
		return
	var room := get_viewport().get_visible_rect().size
	_turns_scroll.custom_minimum_size.y = 0.0
	var fixed := _panel.get_combined_minimum_size().y
	var free := room.y - PANEL_TOP - Tokens.BOTTOM_PANEL_H - (Tokens.HIT_SIZE + 16.0) - fixed # The layers button.
	# CR-212: size the scroll from its rows (a turn is a label + a button; each
	# crossing is a button under one heading). The container minimum size can be
	# stale before layout, which hid every turn and crossing control.
	var rows := _turn_buttons.size() * 2
	if not _crossing_buttons.is_empty():
		rows += _crossing_buttons.size() + 1
	var wanted := float(rows) * 28.0 + 6.0
	_turns_scroll.custom_minimum_size.y = clampf(wanted, 0.0 if rows <= 0 else Tokens.HIT_SIZE, maxf(free, Tokens.HIT_SIZE))
	_panel.size = Vector2.ZERO
	_panel.position = Vector2(24.0, PANEL_TOP)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "JunctionPanel"
	_panel.custom_minimum_size = Vector2(460, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var column := VBoxContainer.new()
	column.name = "JunctionColumn"
	_panel.add_child(column)
	_title = Label.new()
	_title.name = "JunctionTitle"
	_title.text = "Junction upgrade"
	column.add_child(_title)
	var presets := HBoxContainer.new()
	presets.name = "JunctionPresets"
	column.add_child(presets)
	for preset_name in ["auto", "priority", "signal", "roundabout"]:
		var button := Button.new()
		button.name = "JunctionButton_%s" % preset_name
		button.text = preset_name.capitalize()
		button.toggle_mode = true
		button.pressed.connect(_on_preset.bind(preset_name))
		presets.add_child(button)
		_buttons[preset_name] = button
		_focus_ring.append(button.name)
	_main_label = Label.new()
	_main_label.name = "MainRoadLabel"
	column.add_child(_main_label)
	_yield_label = Label.new()
	_yield_label.name = "YieldLabel"
	column.add_child(_yield_label)
	# The turns grow with the arms of the junction, so they are what scrolls.
	_turns_scroll = ScrollContainer.new()
	_turns_scroll.name = "JunctionTurnsScroll"
	_turns_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_turns_scroll.follow_focus = true
	column.add_child(_turns_scroll)
	var turns := VBoxContainer.new()
	turns.name = "JunctionTurns"
	turns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turns_scroll.add_child(turns)
	_phase_strip = HBoxContainer.new()
	_phase_strip.name = "PhaseStrip"
	column.add_child(_phase_strip)
	_conflict_label = Label.new()
	_conflict_label.name = "ConflictWarning"
	_conflict_label.modulate = COLOUR_WARN
	column.add_child(_conflict_label)
	_roundabout_label = Label.new()
	_roundabout_label.name = "RoundaboutLabel"
	column.add_child(_roundabout_label)
	_cost_label = Label.new()
	_cost_label.name = "JunctionCost"
	column.add_child(_cost_label)
	var actions := HBoxContainer.new()
	actions.name = "JunctionActions"
	column.add_child(actions)
	for item in [["reverse", "Reverse priority"], ["reset", "Reset arm"], ["play", "Play phases"], ["accept", "Apply upgrade"], ["cancel", "Cancel"]]:
		var action_button := Button.new()
		action_button.name = "JunctionButton_%s" % item[0]
		action_button.text = item[1]
		action_button.pressed.connect(_on_action.bind(item[0]))
		actions.add_child(action_button)
		_buttons[item[0]] = action_button
		_focus_ring.append(action_button.name)


## --- Readable names (CR-212) -------------------------------------------------

func _compass(direction: Vector2) -> String:
	if direction.length() < 0.001:
		return "Side arm"
	if absf(direction.x) >= absf(direction.y):
		return "East arm" if direction.x > 0.0 else "West arm"
	return "South arm" if direction.y > 0.0 else "North arm"


## A readable compass name for an arm, numbered when two arms share a direction.
func arm_label(arm_id: String) -> String:
	var arms: Array = _snapshot.get("arms", [])
	var base := "Side arm"
	for raw in arms:
		var arm: Dictionary = raw
		if str(arm.get("id", "")) == arm_id:
			base = _compass(arm.get("direction", Vector2.ZERO) as Vector2)
			break
	var earlier := 0
	for raw in arms:
		var arm: Dictionary = raw
		if str(arm.get("id", "")) == arm_id:
			break
		if _compass(arm.get("direction", Vector2.ZERO) as Vector2) == base:
			earlier += 1
	return base if earlier == 0 else "%s %d" % [base, earlier + 1]


func _movement_label(movement: Dictionary) -> String:
	var from_label := arm_label(str(movement.get("from_arm", "")))
	var to_label := arm_label(str(movement.get("to_arm", "")))
	return "%s to %s (%s)" % [from_label, to_label, str(movement.get("turn", "straight"))]


func _crossing_label(crossing: Dictionary) -> String:
	var parts: Array = crossing.get("arms", [])
	var names: Array[String] = []
	for raw in parts:
		names.append(arm_label(str(raw)))
	if names.is_empty():
		return "Crossing"
	return "Crossing " + " + ".join(names)


## Replaces arm ids, crossing ids and phase ids inside a model message with names.
func _readable(text: String) -> String:
	var out := text
	var ids: Array[String] = []
	for raw in _snapshot.get("arms", []):
		ids.append(str((raw as Dictionary).get("id", "")))
	ids.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for arm_id in ids:
		if not arm_id.is_empty():
			out = out.replace(arm_id, arm_label(arm_id))
	var phases: Array = _snapshot.get("phases", [])
	for index in phases.size():
		var phase_id := str((phases[index] as Dictionary).get("id", ""))
		if not phase_id.is_empty():
			out = out.replace(phase_id, "Phase %d" % (index + 1))
	out = out.replace("cross:", "").replace("+", " + ").replace("phase_", "phase ")
	return out


func refresh() -> void:
	if _panel == null:
		return
	_snapshot = ToolService.road_junction_snapshot()
	visible = not _snapshot.is_empty() or _pick_mode
	if _panel != null:
		_panel.visible = not _snapshot.is_empty()
	# CR-212: the turn and crossing list hid on the first empty refresh (at HUD
	# build) and never came back. Keep it visible whenever a junction is edited.
	if _turns_scroll != null:
		_turns_scroll.visible = not _snapshot.is_empty()
	if _snapshot.is_empty():
		queue_redraw()
		return
	var preset := str(_snapshot.get("preset", "auto"))
	for preset_name in ["auto", "priority", "signal", "roundabout"]:
		var button := _buttons.get(preset_name) as Button
		if button != null:
			button.button_pressed = preset_name == preset
			button.modulate = COLOUR_ACTIVE if preset_name == preset else COLOUR_TEXT
	var priority := str(_snapshot.get("priority_arm", ""))
	_main_label.text = "Main road: %s" % (arm_label(priority) if not priority.is_empty() else "none")
	var yielding: Array[String] = []
	for raw in _snapshot.get("arms", []):
		var arm_id := str((raw as Dictionary).get("id", ""))
		if arm_id != priority:
			yielding.append(arm_label(arm_id))
	_yield_label.text = "Yield: %s" % (", ".join(yielding) if not yielding.is_empty() else "none")
	_refresh_turns()
	_refresh_phases()
	var conflicts: Array = _snapshot.get("conflicts", [])
	_conflict_label.text = ("Conflict: %s" % _readable(str(conflicts[0]))) if not conflicts.is_empty() else ""
	_conflict_label.visible = not conflicts.is_empty()
	_roundabout_label.text = ("Compact roundabout: ring %.0f m, stop line %.0f m" % [float(_snapshot.get("ring_radius_m", 0.0)), float(_snapshot.get("stop_line_m", 0.0))]) if bool(_snapshot.get("roundabout", false)) else "Stop line: %.0f m" % float(_snapshot.get("stop_line_m", 0.0))
	var reason := str(_snapshot.get("reason", ""))
	_cost_label.text = _readable(reason) if not reason.is_empty() else "Cost: %s" % EconomyManager.format_cents(int(_snapshot.get("price_cents", 0)))
	var accept_button := _buttons.get("accept") as Button
	if accept_button != null:
		accept_button.disabled = not bool(_snapshot.get("can_apply", false))
	var arm_count := (_snapshot.get("arm_ids", []) as Array).size()
	_title.text = "Junction upgrade · %d roads · %s" % [arm_count, preset.capitalize()]
	_update_diagram()
	queue_redraw()
	_place.call_deferred()


func _refresh_turns() -> void:
	var turns := find_child("JunctionTurns", true, false) as VBoxContainer
	if turns == null:
		return
	for child in turns.get_children():
		turns.remove_child(child)
		child.queue_free()
	_arrows.clear()
	_turn_buttons.clear()
	var allowed_map: Dictionary = _snapshot.get("allowed_turns", {})
	_crossing_buttons.clear()
	for raw in _snapshot.get("movements", []):
		var movement: Dictionary = raw
		var movement_id := str(movement.get("id", ""))
		var allowed := bool(allowed_map.get(movement_id, movement.get("allowed", true)))
		var turn_kind := str(movement.get("turn", "straight"))
		var readable := _movement_label(movement)
		var arrow_text := "%s %s" % [str(ARROWS.get(turn_kind, "UP")), readable]
		var arrow := Label.new()
		arrow.name = "Arrow_%s" % movement_id.replace(">", "_to_")
		arrow.text = arrow_text + ("  [off]" if not allowed else ("  [main]" if bool(movement.get("priority", false)) else ""))
		arrow.modulate = COLOUR_ACTIVE if allowed else COLOUR_DIM
		arrow.set_meta("movement_id", movement_id)
		arrow.set_meta("turn_kind", turn_kind)
		turns.add_child(arrow)
		_arrows[movement_id] = arrow
		var toggle := Button.new()
		toggle.name = "Turn_%s" % movement_id.replace(">", "_to_")
		toggle.text = "%s: %s" % ["Allow" if not allowed else "Block", readable]
		toggle.pressed.connect(_on_turn.bind(movement_id))
		turns.add_child(toggle)
		_turn_buttons[movement_id] = toggle
	# CR-212: crossings are editable too. A crossing whose arm has no sidewalk
	# blocks every preset until the player turns it off, so the button has to be
	# in the panel and the block reason is a way out, not a dead end.
	var crossings: Array = _snapshot.get("crossings", [])
	if not crossings.is_empty():
		var heading := Label.new()
		heading.name = "CrossingsHeading"
		heading.text = "Crossings"
		turns.add_child(heading)
		for index in crossings.size():
			var crossing: Dictionary = crossings[index]
			var crossing_id := str(crossing.get("id", ""))
			var enabled := bool(crossing.get("enabled", true))
			var sidewalk_ok := bool(crossing.get("sidewalk_ok", true))
			var button := Button.new()
			button.name = "Crossing_%d" % index
			button.text = "%s: %s%s" % [_crossing_label(crossing), "On" if enabled else "Off", " · no sidewalk" if not sidewalk_ok else ""]
			button.modulate = COLOUR_ACTIVE if enabled and sidewalk_ok else (COLOUR_DIM if not enabled else COLOUR_WARN)
			button.set_meta("crossing_id", crossing_id)
			button.pressed.connect(_on_crossing.bind(crossing_id))
			turns.add_child(button)
			_crossing_buttons[crossing_id] = button


func _refresh_phases() -> void:
	for child in _phase_strip.get_children():
		_phase_strip.remove_child(child)
		child.queue_free()
	var phases: Array = _snapshot.get("phases", [])
	if phases.is_empty():
		var none := Label.new()
		none.name = "Phase_none"
		none.text = "No signal phases"
		_phase_strip.add_child(none)
		return
	if _play_index >= phases.size():
		_play_index = 0
	for index in phases.size():
		var phase: Dictionary = phases[index]
		var pid := str(phase.get("id", "phase_%d" % index))
		var chip := Label.new()
		chip.name = "Phase_%s" % pid
		chip.text = "Phase %d %ds%s" % [index + 1, int(round(float(phase.get("duration_s", 0.0)))), " [now]" if _playing and index == _play_index else ""]
		if _playing and index == _play_index:
			chip.modulate = COLOUR_ACTIVE
		elif not _playing:
			chip.modulate = COLOUR_TEXT
		else:
			chip.modulate = COLOUR_DIM
		chip.set_meta("phase_id", pid)
		chip.set_meta("order", index)
		_phase_strip.add_child(chip)


func focus_next() -> void:
	if _focus_ring.is_empty():
		return
	_focus_index = (_focus_index + 1) % _focus_ring.size()
	_apply_focus()


func focus_previous() -> void:
	if _focus_ring.is_empty():
		return
	_focus_index = (_focus_index - 1 + _focus_ring.size()) % _focus_ring.size()
	_apply_focus()


func _apply_focus() -> void:
	for index in _focus_ring.size():
		var node := find_child(_focus_ring[index], true, false) as Control
		if node != null:
			node.grab_focus() if index == _focus_index else node.release_focus()


func activate_focused() -> void:
	if _focus_ring.is_empty():
		return
	var node := find_child(_focus_ring[_focus_index], true, false) as Button
	if node != null and not node.disabled:
		node.pressed.emit()


func advance_preview() -> void:
	var phases: Array = _snapshot.get("phases", [])
	if phases.is_empty():
		return
	_playing = true
	_play_index = (_play_index + 1) % phases.size()
	_refresh_phases()


func get_current_phase_id() -> String:
	var phases: Array = _snapshot.get("phases", [])
	if phases.is_empty():
		return ""
	return str((phases[clamp(_play_index, 0, phases.size() - 1)] as Dictionary).get("id", ""))


func is_playing() -> bool:
	return _playing


func _on_preset(preset_name: String) -> void:
	ToolService.road_junction_intent(StringName(preset_name))
	_play_index = 0
	refresh()


func _on_turn(movement_id: String) -> void:
	ToolService.road_junction_intent(&"toggle_turn", movement_id)
	refresh()


func _on_crossing(crossing_id: String) -> void:
	ToolService.road_junction_intent(&"toggle_crossing", crossing_id)
	refresh()


func _on_action(action: String) -> void:
	match action:
		"reverse":
			ToolService.road_junction_intent(&"reverse_priority")
			refresh()
		"reset":
			var arm := str(_snapshot.get("priority_arm", ""))
			ToolService.road_junction_intent(&"reset_arm", arm)
			refresh()
		"play":
			_playing = not _playing
			_refresh_phases()
		"accept":
			if ToolService.road_junction_commit():
				closed.emit()
			refresh()
		"cancel":
			ToolService.road_junction_intent(&"cancel")
			refresh()
			closed.emit()


## --- Player entry: pick a junction on the map (CR-212) ----------------------

## Opens the map picker: every upgraded-capable junction gets a named marker.
func begin_pick() -> bool:
	_pick_mode = true
	_pick_hover = &""
	_refresh_pick_nodes()
	_panel.visible = false
	visible = true
	queue_redraw()
	return not _pick_nodes.is_empty()


func cancel_pick() -> void:
	if not _pick_mode:
		return
	_pick_mode = false
	_pick_hover = &""
	_pick_nodes.clear()
	refresh()
	queue_redraw()


func is_picking() -> bool:
	return _pick_mode


func get_pick_markers() -> Array[Dictionary]:
	_refresh_pick_nodes()
	return _pick_nodes.duplicate(true)


func _refresh_pick_nodes() -> void:
	_pick_nodes.clear()
	var network := RoadService.get_network()
	if network == null or not _project.is_valid():
		return
	for node in network.get_nodes():
		if node == null or node.segment_ids.size() < 3:
			continue
		var preset := str(node.junction.get("preset", "auto")) if not node.junction.is_empty() else "auto"
		var label := "%d roads" % node.segment_ids.size()
		if preset != "auto" and not preset.is_empty():
			label += " · " + preset.capitalize()
		_pick_nodes.append({
			"id": String(node.id), "world": node.position,
			"screen": _project.call(node.position), "label": label, "preset": preset,
		})


func _pick_at(screen: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := PICK_RADIUS_PX
	for raw in _pick_nodes:
		var marker: Dictionary = raw
		var distance := (marker.get("screen", Vector2.ZERO) as Vector2).distance_to(screen)
		if distance <= best_distance:
			best_distance = distance
			best = marker
	return best


## Opens the upgrade panel on one junction. Readable marker ids never show.
func pick_junction(node_id: String) -> bool:
	if node_id.is_empty() or RoadService.get_network() == null:
		return false
	if RoadService.get_network().get_road_node(StringName(node_id)) == null:
		return false
	_pick_mode = false
	_pick_hover = &""
	_pick_nodes.clear()
	var opened := ToolService.road_junction_begin(StringName(node_id), {})
	refresh()
	return not opened.is_empty()


## --- Wave 7: world-space junction diagram and stop-line drag ----------------
func set_world_projection(project: Callable) -> void:
	_project = project
	_update_diagram()
	if _pick_mode:
		_refresh_pick_nodes()
	queue_redraw()


func _update_diagram() -> void:
	if _snapshot.is_empty() or not _project.is_valid():
		_diagram = {}
		return
	_diagram = ToolService.road_junction_diagram(_project, StringName(str(_snapshot.get("node_id", ""))))


func get_diagram() -> Dictionary:
	return _diagram.duplicate(true)


func _draw() -> void:
	if _pick_mode:
		_draw_pick()
		return
	if _diagram.is_empty():
		return
	var font := ThemeDB.fallback_font
	var node_screen: Vector2 = _diagram.get("node_screen", Vector2.ZERO)
	var priority := str(_diagram.get("priority_arm", ""))
	var preset := str(_diagram.get("preset", "auto"))
	var ring := bool(_diagram.get("roundabout", false))
	if ring:
		draw_arc(node_screen, 46.0, 0.0, TAU, 32, COLOUR_ACTIVE, 2.0)
	for raw in _diagram.get("arms", []):
		var arm: Dictionary = raw
		var arm_id := str(arm.get("id", ""))
		var is_main := arm_id == priority
		draw_line(node_screen, arm.get("screen", node_screen) as Vector2, COLOUR_ACTIVE if is_main else COLOUR_DIM, 3.0 if is_main else 1.5)
		var label_pos: Vector2 = (arm.get("screen", node_screen) as Vector2) + Vector2(6, -6)
		var tag := ("MAIN · " if is_main else "Yield · ") + arm_label(arm_id)
		draw_string(font, label_pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COLOUR_ACTIVE if is_main else COLOUR_DIM)
	for raw in _diagram.get("handles", []):
		var handle: Dictionary = raw
		if str(handle.get("kind", "")) == "stop_line":
			var spot: Vector2 = handle.get("screen", node_screen)
			draw_line(spot + Vector2(-10, 0), spot + Vector2(10, 0), COLOUR_WARN, 3.0)
			draw_circle(spot, 4.0, COLOUR_WARN)
	draw_string(font, node_screen + Vector2(-24, -54), "%s stop line %.0f m" % [preset.capitalize(), float(_diagram.get("stop_line_m", 0.0))], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOUR_TEXT)


func _draw_pick() -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(24, 44), "Choose a junction to upgrade · right-click or Esc to cancel", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, COLOUR_TEXT)
	for raw in _pick_nodes:
		var marker: Dictionary = raw
		var spot: Vector2 = marker.get("screen", Vector2.ZERO)
		var hovered := StringName(str(marker.get("id", ""))) == _pick_hover
		var radius := PICK_RADIUS_PX if hovered else 17.0
		draw_circle(spot, radius, Color(COLOUR_ACTIVE.r, COLOUR_ACTIVE.g, COLOUR_ACTIVE.b, 0.28))
		draw_arc(spot, radius, 0.0, TAU, 28, COLOUR_ACTIVE, 2.5 if hovered else 2.0)
		var label := str(marker.get("label", "Junction"))
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var at := spot + Vector2(-width * 0.5, radius + 16.0)
		draw_rect(Rect2(at + Vector2(-5, -13), Vector2(width + 10, 18)), COLOUR_BACK)
		draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOUR_TEXT)


func begin_stop_line_drag(screen: Vector2, radius: float = 48.0) -> bool:
	if not _project.is_valid() or _snapshot.is_empty():
		return false
	var handles := ToolService.road_junction_handles(_project, StringName(str(_snapshot.get("node_id", ""))))
	var best_distance := radius
	var best_arm: StringName = &""
	for raw in handles:
		var handle: Dictionary = raw
		if str(handle.get("kind", "")) != "stop_line":
			continue
		var spot: Vector2 = handle.get("screen", Vector2.ZERO)
		var distance := spot.distance_to(screen)
		if distance <= best_distance:
			best_distance = distance
			best_arm = StringName(str(handle.get("arm_id", "")))
	if best_arm.is_empty():
		return false
	_drag_arm = best_arm
	return true


func drag_stop_line(screen: Vector2) -> bool:
	if _drag_arm.is_empty() or not _project.is_valid():
		return false
	var handles := ToolService.road_junction_handles(_project, StringName(str(_snapshot.get("node_id", ""))))
	for raw in handles:
		var handle: Dictionary = raw
		if str(handle.get("kind", "")) != "stop_line" or StringName(str(handle.get("arm_id", ""))) != _drag_arm:
			continue
		var node_screen: Vector2 = handle.get("node_screen", Vector2.ZERO)
		var direction: Vector2 = handle.get("arm_direction", Vector2.RIGHT)
		var half := float(handle.get("hub_half_m", 3.4))
		var world_center: Vector3 = (_diagram.get("handles", [])[0] as Dictionary).get("world", Vector3.ZERO) if not (_diagram.get("handles", []) as Array).is_empty() else Vector3.ZERO
		var probe_world := world_center + Vector3(direction.x, 0.0, direction.y) * 10.0
		var axis: Vector2 = (_project.call(probe_world) as Vector2) - node_screen
		if axis.length() < 0.001:
			return false
		var along_px := (screen - node_screen).dot(axis.normalized())
		var metres := along_px / axis.length() * 10.0
		var station := clampf(metres - half, 1.0, 12.0)
		ToolService.road_junction_update({"stop_line_m": station})
		refresh()
		return true
	return false


func end_stop_line_drag() -> void:
	_drag_arm = &""


func is_dragging_stop_line() -> bool:
	return not _drag_arm.is_empty()


## The overlay never takes clicks from the HUD; it listens on the viewport so the
## panel stays clickable and map picks work with the real mouse.
func _local_point(viewport_pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * viewport_pos


## True when the pointer is over a HUD control (Scenario card, flyout, mode bar)
## rather than the 3D world host. Pick mode must not swallow those clicks.
func _over_hud(screen_pos: Vector2) -> bool:
	if not is_inside_tree():
		return false
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered == null:
		return false
	var node: Node = hovered
	while node != null:
		if node is SubViewportContainer:
			return false
		node = node.get_parent()
	return true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _pick_mode:
		if event is InputEventMouseMotion:
			var motion := event as InputEventMouseMotion
			_pick_hover = StringName(str(_pick_at(_local_point(motion.position)).get("id", "")))
			queue_redraw()
		elif event is InputEventMouseButton:
			var button := event as InputEventMouseButton
			if button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
				# CR-212: HUD clicks belong to their buttons; only world clicks pick
				# a junction (or dismiss the picker on empty ground).
				if _over_hud(button.position):
					return
				var hit := _pick_at(_local_point(button.position))
				accept_event()
				get_viewport().set_input_as_handled()
				if not hit.is_empty():
					pick_junction(str(hit.get("id", "")))
				else:
					cancel_pick()
			elif button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
				cancel_pick()
				get_viewport().set_input_as_handled()
		elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			cancel_pick()
			get_viewport().set_input_as_handled()
		return
	if _snapshot.is_empty() or not _project.is_valid():
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if _panel != null and _panel.visible and _panel.get_global_rect().has_point(button.position):
			return
		var local := _local_point(button.position)
		if button.pressed and begin_stop_line_drag(local):
			get_viewport().set_input_as_handled()
		elif not button.pressed and is_dragging_stop_line():
			end_stop_line_drag()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and is_dragging_stop_line():
		drag_stop_line(_local_point((event as InputEventMouseMotion).position))
		get_viewport().set_input_as_handled()
