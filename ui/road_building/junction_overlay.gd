class_name JunctionOverlay
extends Control
## Wave 6 RB6.5: junction edit overlay. Reads only ToolService.road_junction_snapshot()
## and sends road_junction_intent(); it never edits the graph, money or history.
## Active movements show as local arrow labels over dimmed alternatives. Preset
## buttons come first; advanced turn, phase and crossing controls follow.

signal closed

const COLOUR_TEXT := Color(0.9, 0.93, 0.96, 1.0)
const COLOUR_DIM := Color(0.55, 0.6, 0.66, 1.0)
const COLOUR_ACTIVE := Color(0.3, 0.82, 0.74, 1.0)
const COLOUR_WARN := Color(0.95, 0.45, 0.35, 1.0)
const ARROWS := {"straight": "UP", "left": "LEFT", "right": "RIGHT"}

var ui_scale: float = 1.0
var _snapshot: Dictionary = {}
var _panel: PanelContainer = null
var _title: Label = null
var _main_label: Label = null
var _yield_label: Label = null
var _phase_strip: HBoxContainer = null
var _conflict_label: Label = null
var _cost_label: Label = null
var _roundabout_label: Label = null
var _buttons: Dictionary = {}
var _arrows: Dictionary = {}
var _turn_buttons: Dictionary = {}
var _playing: bool = false
var _play_index: int = 0
var _serial: int = -1
var _focus_index: int = 0
var _focus_ring: Array[String] = []


func _ready() -> void:
	set_process(true)
	_build()
	refresh()


func _process(_delta: float) -> void:
	var serial := ToolService.road_junction_changed_serial()
	if serial != _serial:
		_serial = serial
		refresh()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "JunctionPanel"
	_panel.position = Vector2(24, 96)
	_panel.custom_minimum_size = Vector2(460, 0)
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
	var turns := VBoxContainer.new()
	turns.name = "JunctionTurns"
	column.add_child(turns)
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


func refresh() -> void:
	if _panel == null:
		return
	_snapshot = ToolService.road_junction_snapshot()
	visible = not _snapshot.is_empty()
	if _snapshot.is_empty():
		return
	var preset := str(_snapshot.get("preset", "auto"))
	for preset_name in ["auto", "priority", "signal", "roundabout"]:
		var button := _buttons.get(preset_name) as Button
		if button != null:
			button.button_pressed = preset_name == preset
			button.modulate = COLOUR_ACTIVE if preset_name == preset else COLOUR_TEXT
	var priority := str(_snapshot.get("priority_arm", ""))
	_main_label.text = "Main road: %s" % priority
	var yielding: Array[String] = []
	for raw in _snapshot.get("arms", []):
		var arm_id := str((raw as Dictionary).get("id", ""))
		if arm_id != priority:
			yielding.append(arm_id)
	_yield_label.text = "Yield: %s" % (", ".join(yielding) if not yielding.is_empty() else "none")
	_refresh_turns()
	_refresh_phases()
	var conflicts: Array = _snapshot.get("conflicts", [])
	_conflict_label.text = ("Conflict: %s" % str(conflicts[0])) if not conflicts.is_empty() else ""
	_conflict_label.visible = not conflicts.is_empty()
	_roundabout_label.text = ("Compact roundabout: ring %.0f m, stop line %.0f m" % [float(_snapshot.get("ring_radius_m", 0.0)), float(_snapshot.get("stop_line_m", 0.0))]) if bool(_snapshot.get("roundabout", false)) else "Stop line: %.0f m" % float(_snapshot.get("stop_line_m", 0.0))
	var reason := str(_snapshot.get("reason", ""))
	_cost_label.text = reason if not reason.is_empty() else "Cost: %.2f" % (float(_snapshot.get("price_cents", 0)) / 100.0)
	var accept_button := _buttons.get("accept") as Button
	if accept_button != null:
		accept_button.disabled = not bool(_snapshot.get("can_apply", false))
	var title_node: String = str(_snapshot.get("node_id", ""))
	_title.text = "Junction %s - %s" % [title_node, preset.capitalize()]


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
	for raw in _snapshot.get("movements", []):
		var movement: Dictionary = raw
		var movement_id := str(movement.get("id", ""))
		var allowed := bool(allowed_map.get(movement_id, movement.get("allowed", true)))
		var turn_kind := str(movement.get("turn", "straight"))
		var arrow_text := "%s %s" % [str(ARROWS.get(turn_kind, "UP")), movement_id]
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
		toggle.text = "%s %s %s" % ["Allow" if not allowed else "Block", movement_id, turn_kind]
		toggle.pressed.connect(_on_turn.bind(movement_id))
		turns.add_child(toggle)
		_turn_buttons[movement_id] = toggle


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
		chip.text = "%s %ds%s" % [pid, int(round(float(phase.get("duration_s", 0.0)))), " [now]" if _playing and index == _play_index else ""]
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
