class_name TrafficTrialOverlay
extends Control
## Wave 7 RB7.3: measured traffic markers, queues and lane-change blend at 1x or
## fast playback. Reads ToolService trial snapshots and samples only.

const COLOUR_CAR := Color(0.35, 0.85, 0.78, 1.0)
const COLOUR_CHANGE := Color(0.98, 0.72, 0.28, 1.0)
const COLOUR_QUEUE := Color(0.95, 0.38, 0.32, 1.0)
const MARKER_RADIUS_PX := 5.0

var _project: Callable = Callable()
var _progress: float = 0.0
var _speed: float = 1.0
var _playing: bool = true
var _samples: Array[Dictionary] = []
var _queues: Array[Dictionary] = []
var _serial: int = -1
var _state_hash: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_refresh_from_snapshot()


func _process(delta: float) -> void:
	var snap := ToolService.road_trial_snapshot()
	if snap.is_empty():
		if visible:
			visible = false
			_samples.clear()
			queue_redraw()
		return
	visible = true
	var snap_serial := int(snap.get("serial", 0))
	var graph_now := str((snap.get("candidate_summary", {}) as Dictionary).get("graph_hash", ""))
	if snap_serial != _serial or graph_now != _state_hash:
		_serial = snap_serial
		_state_hash = graph_now
		_refresh_from_snapshot()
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


func _draw() -> void:
	if _queues.is_empty() and _samples.is_empty():
		return
	var font := ThemeDB.fallback_font
	var origin := Vector2(32, 120)
	for i in mini(_queues.size(), 4):
		var row: Dictionary = _queues[i]
		var text := "%s queue %.0f m, spill %.0f m, cause %s" % [str(row.get("segment_id", "")), float(row.get("queue_m", 0.0)), float(row.get("spillback_m", 0.0)), str(row.get("cause", ""))]
		draw_string(font, origin + Vector2(0, 18 * i), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOUR_QUEUE)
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
