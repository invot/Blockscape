class_name TrafficTrialOverlay
extends Control
## Wave 7 RB7.3: measured traffic markers, queues and lane-change blend at 1x or
## fast playback. Reads ToolService trial snapshots and samples only.
##
## CR-212: the player opens this from Landscape > Roads > Traffic test. The panel owns
## Start, Stop and Compare controls (ToolService.road_trial_begin / road_trial_intent)
## and every queue line names roads and causes in words, never raw ids.

const COLOUR_CAR := Color(0.35, 0.85, 0.78, 1.0)
const COLOUR_CHANGE := Color(0.98, 0.72, 0.28, 1.0)
const COLOUR_QUEUE := Color(0.95, 0.38, 0.32, 1.0)
const MARKER_RADIUS_PX := 5.0
const PANEL_WIDTH := 380.0
const TEXT_WIDTH := 340.0

var _project: Callable = Callable()
var _progress: float = 0.0
var _speed: float = 1.0
var _playing: bool = true
var _samples: Array[Dictionary] = []
var _queues: Array[Dictionary] = []
var _serial: int = -1
var _state_hash: String = ""
var _panel_open: bool = false
var _compare_on: bool = true
var _panel: PanelContainer = null
var _status_label: Label = null
var _compare_label: Label = null
var _queues_label: Label = null
var _start_button: Button = null
var _stop_button: Button = null
var _compare_button: Button = null
var _fast_button: Button = null
var _replay_button: Button = null
var _apply_button: Button = null
var _close_button: Button = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_build_panel()
	if is_inside_tree() and get_viewport() != null:
		get_viewport().size_changed.connect(_place)
	_refresh_from_snapshot()
	_refresh_panel()


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.name = "TrialPanel"
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.visible = false
	add_child(_panel)
	var column := VBoxContainer.new()
	column.name = "TrialColumn"
	_panel.add_child(column)
	var title := Label.new()
	title.name = "TrialTitle"
	title.text = "Traffic test"
	title.add_theme_font_size_override("font_size", 17)
	column.add_child(title)
	_status_label = Label.new()
	_status_label.name = "TrialStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(TEXT_WIDTH, 0)
	_status_label.add_theme_font_size_override("font_size", 13)
	column.add_child(_status_label)
	var primary := HBoxContainer.new()
	primary.name = "TrialControls"
	column.add_child(primary)
	_start_button = _make_button("Start test", "TrialButton_start", "Start a measured traffic test on the current district or open draft.", primary)
	_start_button.pressed.connect(_on_start)
	_stop_button = _make_button("Stop test", "TrialButton_stop", "Stop the running test and clear its markers.", primary)
	_stop_button.pressed.connect(_on_stop)
	_compare_button = _make_button("Compare", "TrialButton_compare", "Show before and after numbers for this test.", primary)
	_compare_button.toggle_mode = true
	_compare_button.button_pressed = _compare_on
	_compare_button.pressed.connect(_on_compare)
	_fast_button = _make_button("Fast", "TrialButton_fast", "Switch playback between 1x and 8x speed.", primary)
	_fast_button.toggle_mode = true
	_fast_button.pressed.connect(_on_fast)
	var secondary := HBoxContainer.new()
	secondary.name = "TrialActions"
	column.add_child(secondary)
	_replay_button = _make_button("Replay", "TrialButton_replay", "Measure the test again from the start.", secondary)
	_replay_button.pressed.connect(_on_replay)
	_apply_button = _make_button("Apply draft", "TrialButton_apply", "Apply the lane or junction draft this test measured.", secondary)
	_apply_button.pressed.connect(_on_apply)
	_close_button = _make_button("Close", "TrialButton_close", "Close the traffic test panel.", secondary)
	_close_button.pressed.connect(_on_close)
	_compare_label = Label.new()
	_compare_label.name = "TrialCompare"
	_compare_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_compare_label.custom_minimum_size = Vector2(TEXT_WIDTH, 0)
	_compare_label.add_theme_font_size_override("font_size", 13)
	column.add_child(_compare_label)
	_queues_label = Label.new()
	_queues_label.name = "TrialQueues"
	_queues_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_queues_label.custom_minimum_size = Vector2(TEXT_WIDTH, 0)
	_queues_label.add_theme_font_size_override("font_size", 13)
	column.add_child(_queues_label)


func _make_button(text: String, node_name: String, tooltip: String, parent: Control) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(0, 32)
	parent.add_child(button)
	return button


func _place() -> void:
	if _panel == null or not is_inside_tree():
		return
	var room := get_viewport().get_visible_rect().size
	_panel.position = Vector2(504.0, 60.0) if room.x >= 1100.0 else Vector2(24.0, 60.0)
	_fit_panel.call_deferred()


## Shrinks the panel to its content. Autowrap labels use TEXT_WIDTH, so the minimum
## height is right even while the panel has no width yet (CR-212).
func _fit_panel() -> void:
	if _panel == null or not is_inside_tree():
		return
	_panel.size = Vector2(PANEL_WIDTH, 0)
	_panel.size = Vector2(PANEL_WIDTH, _panel.get_combined_minimum_size().y)


## Opened by Landscape > Roads > Traffic test. The panel stays until Close.
func open_panel() -> void:
	_panel_open = true
	visible = true
	_refresh_panel()
	_place.call_deferred()
	queue_redraw()


func close_panel() -> void:
	_panel_open = false
	if ToolService.road_trial_active():
		ToolService.road_trial_intent(&"cancel")
	_playing = false
	visible = false
	_samples.clear()
	_queues.clear()
	queue_redraw()


func is_panel_open() -> bool:
	return _panel_open


func _process(delta: float) -> void:
	var snap := ToolService.road_trial_snapshot()
	if snap.is_empty():
		if not _samples.is_empty() or not _queues.is_empty() or _serial != -1:
			_samples.clear()
			_queues.clear()
			_serial = -1
			_state_hash = ""
			_refresh_panel()
			queue_redraw()
		if _panel_open:
			visible = true
			if _panel != null:
				_panel.visible = true
			_refresh_panel()
		elif visible:
			visible = false
			queue_redraw()
		return
	visible = true
	if _panel != null:
		_panel.visible = _panel_open
	var snap_serial := int(snap.get("serial", 0))
	var graph_now := str((snap.get("candidate_summary", {}) as Dictionary).get("graph_hash", ""))
	if snap_serial != _serial or graph_now != _state_hash:
		_serial = snap_serial
		_state_hash = graph_now
		_refresh_from_snapshot()
		_refresh_panel()
	if _playing and delta > 0.0:
		advance(delta)


func set_projection(project: Callable) -> void:
	_project = project
	queue_redraw()


func set_progress(progress_s: float) -> void:
	_progress = maxf(0.0, progress_s)
	refresh_samples()
	queue_redraw()


func set_playing(playing: bool) -> void:
	_playing = playing


func set_playback_speed(speed: float) -> void:
	_speed = maxf(speed, 0.01)


func get_progress() -> float:
	return _progress


func get_playback_speed() -> float:
	return _speed


func advance(delta: float) -> void:
	_progress += maxf(delta, 0.0) * _speed
	refresh_samples()
	queue_redraw()


func refresh_samples() -> void:
	_samples = ToolService.road_trial_display_samples(_progress, _speed)


func _refresh_from_snapshot() -> void:
	var snap := ToolService.road_trial_snapshot()
	if snap.is_empty():
		_samples.clear()
		_queues.clear()
		return
	_speed = float(snap.get("playback_speed", 1.0))
	_queues = (snap.get("candidate_queues", []) as Array).duplicate(true)
	refresh_samples()


func get_samples() -> Array[Dictionary]:
	return _samples.duplicate(true)


func get_queues() -> Array[Dictionary]:
	return _queues.duplicate(true)


## --- Controls (CR-212) ------------------------------------------------------

func _on_start() -> void:
	_progress = 0.0
	_playing = true
	var snap := ToolService.road_trial_begin({})
	if snap.is_empty():
		_playing = false
	else:
		_serial = int(snap.get("serial", 0))
		_state_hash = str((snap.get("candidate_summary", {}) as Dictionary).get("graph_hash", ""))
		_refresh_from_snapshot()
	_refresh_panel()
	queue_redraw()


func _on_stop() -> void:
	ToolService.road_trial_intent(&"cancel")
	_playing = false
	_progress = 0.0
	_samples.clear()
	_queues.clear()
	_serial = -1
	_state_hash = ""
	_refresh_panel()
	queue_redraw()


func _on_compare() -> void:
	_compare_on = _compare_button.button_pressed if _compare_button != null else not _compare_on
	if _compare_button != null:
		_compare_button.button_pressed = _compare_on
	_refresh_panel()


func _on_fast() -> void:
	if ToolService.road_trial_active():
		ToolService.road_trial_intent(&"fast")
		_speed = float(ToolService.road_trial_snapshot().get("playback_speed", 1.0))
	_refresh_panel()


func _on_replay() -> void:
	if not ToolService.road_trial_active():
		return
	ToolService.road_trial_intent(&"replay")
	_progress = 0.0
	_playing = true
	_refresh_from_snapshot()
	_refresh_panel()
	queue_redraw()


func _on_apply() -> void:
	if not ToolService.road_trial_active():
		return
	var snap := ToolService.road_trial_snapshot()
	if snap.is_empty() or not bool(snap.get("can_apply", false)):
		return
	ToolService.road_trial_intent(&"apply")
	_refresh_from_snapshot()
	_refresh_panel()
	queue_redraw()


func _on_close() -> void:
	close_panel()


func _refresh_panel() -> void:
	if _panel == null:
		return
	var snap := ToolService.road_trial_snapshot()
	var active := not snap.is_empty()
	if _start_button != null:
		_start_button.disabled = active
	_stop_button.disabled = not active
	_compare_button.disabled = not active
	_compare_button.button_pressed = _compare_on
	_fast_button.disabled = not active
	_fast_button.button_pressed = active and float(snap.get("playback_speed", 1.0)) > 4.0
	_replay_button.disabled = not active
	_apply_button.visible = active and bool(snap.get("can_apply", false))
	_fit_panel.call_deferred()
	if not active:
		_status_label.text = "No test running. Start a sample test on the current district, or on an open lane or junction draft."
		_compare_label.visible = false
		_compare_label.text = ""
		_queues_label.text = ""
		return
	var schedule: Dictionary = snap.get("schedule", {}) if snap.get("schedule", {}) is Dictionary else {}
	var source := str(schedule.get("source", "sample_peak"))
	var source_label := "sample peak demand"
	match source:
		"live": source_label = "live trips"
		"schedule": source_label = "fixed schedule"
	var draft_kind := str(snap.get("draft_kind", "none"))
	var draft_label := "the current district"
	match draft_kind:
		"lane": draft_label = "an added lane draft"
		"junction": draft_label = "a junction upgrade draft"
		"state": draft_label = "a saved snapshot"
	var summary: Dictionary = snap.get("candidate_summary", {}) if snap.get("candidate_summary", {}) is Dictionary else {}
	var trips := int(summary.get("trips_total", (schedule.get("pairs", []) as Array).size()))
	var ticks := int(summary.get("ticks", 0))
	_status_label.text = "Running · %s · %d trips · %d ticks · testing %s" % [source_label, trips, ticks, draft_label]
	var reason := str(snap.get("reason", ""))
	if not reason.is_empty():
		_status_label.text += "\n" + reason
	_compare_label.visible = _compare_on
	_compare_label.text = _comparison_text(snap) if _compare_on else ""
	_queues_label.text = "\n".join(_queue_lines(snap.get("candidate_queues", [])))
	_fit_panel.call_deferred()


func _comparison_text(snap: Dictionary) -> String:
	var base: Dictionary = snap.get("baseline_summary", {}) if snap.get("baseline_summary", {}) is Dictionary else {}
	var cand: Dictionary = snap.get("candidate_summary", {}) if snap.get("candidate_summary", {}) is Dictionary else {}
	var base_worst: Dictionary = base.get("worst_queue", {}) if base.get("worst_queue", {}) is Dictionary else {}
	var cand_worst: Dictionary = cand.get("worst_queue", {}) if cand.get("worst_queue", {}) is Dictionary else {}
	var lines: Array[String] = []
	lines.append("Before: mean speed %.0f km/h · total delay %.1f s · worst queue %.0f m" % [
		float(base.get("mean_speed_mps", 0.0)) * 3.6, float(base.get("total_delay_s", 0.0)), float(base_worst.get("queue_m", 0.0)),
	])
	lines.append("After: mean speed %.0f km/h · total delay %.1f s · worst queue %.0f m" % [
		float(cand.get("mean_speed_mps", 0.0)) * 3.6, float(cand.get("total_delay_s", 0.0)), float(cand_worst.get("queue_m", 0.0)),
	])
	var d_delay := float(snap.get("delta_delay_s", 0.0))
	var d_queue := float(snap.get("delta_queue_m", 0.0))
	var verdict := "Better"
	if not bool(snap.get("improved", false)):
		verdict = "Worse" if d_delay > 0.05 or d_queue > 0.05 else "No change"
	lines.append("Change: delay %+.1f s · worst queue %+.0f m — %s" % [d_delay, d_queue, verdict])
	if bool(snap.get("stale", false)):
		lines.append("Result is out of date. Press Replay.")
	return "\n".join(lines)


## --- Readable queue lines (CR-212) -----------------------------------------

func _segment_label(segment_id: String) -> String:
	var network := RoadService.get_network()
	if network == null or segment_id.is_empty():
		return "Road segment"
	var segment := network.get_segment(StringName(segment_id))
	if segment == null:
		return "Road segment"
	var road_name := segment.profile.display_name if segment.profile != null else "Road"
	var from_node := network.get_road_node(segment.start_node_id)
	var to_node := network.get_road_node(segment.end_node_id)
	if from_node != null and to_node != null:
		var delta := to_node.position - from_node.position
		var direction := "northbound"
		if absf(delta.x) >= absf(delta.z):
			direction = "eastbound" if delta.x >= 0.0 else "westbound"
		elif delta.z > 0.0:
			direction = "southbound"
		return "%s (%s)" % [road_name, direction]
	return road_name


func _cause_label(cause: String) -> String:
	if cause.begins_with("junction "):
		var preset := "auto"
		var open := cause.find("(")
		var close := cause.rfind(")")
		if open >= 0 and close > open:
			preset = cause.substr(open + 1, close - open - 1)
		match preset:
			"signal": return "waiting at traffic signals"
			"priority": return "waiting at the priority junction"
			"roundabout": return "waiting at the roundabout"
			_: return "waiting at the junction"
	match cause:
		"capacity": return "over capacity"
		"demand": return "demand"
	return "traffic"


func _queue_lines(rows: Array) -> Array[String]:
	var out: Array[String] = []
	for i in mini(rows.size(), 4):
		var row: Dictionary = rows[i]
		out.append("%s — queue %.0f m, spillback %.0f m, %s" % [
			_segment_label(str(row.get("segment_id", ""))), float(row.get("queue_m", 0.0)),
			float(row.get("spillback_m", 0.0)), _cause_label(str(row.get("cause", ""))),
		])
	return out


func _draw() -> void:
	if _queues.is_empty() and _samples.is_empty():
		return
	var font := ThemeDB.fallback_font
	var origin := Vector2(32, 190)
	# The open panel already lists the queue lines; drawing them again on the world
	# would sit under the panels and make both unreadable.
	if not _panel_open:
		var lines := _queue_lines(_queues)
		for i in lines.size():
			draw_string(font, origin + Vector2(0, 18 * i), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOUR_QUEUE)
	if not _project.is_valid():
		return
	for raw in _samples:
		var sample: Dictionary = raw
		var world: Vector3 = sample.get("position", Vector3.ZERO)
		var screen: Vector2 = _project.call(world)
		var changing := bool(sample.get("changing_lane", false))
		draw_circle(screen, MARKER_RADIUS_PX + (2.0 if changing else 0.0), COLOUR_CHANGE if changing else COLOUR_CAR)
		if changing:
			draw_arc(screen, MARKER_RADIUS_PX + 3.0, 0.0, TAU, 16, COLOUR_CHANGE, 1.5)
