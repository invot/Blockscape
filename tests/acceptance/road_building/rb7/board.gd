extends Node
## Wave 7 windowed acceptance board: isolated trial, queue summary, fast playback,
## lane-change samples, world junction diagram and stop-line drag.

const OUT_DIR := "agent-runs/road-building/wave-7/RB7.1.evidence"

var _failures: Array[String] = []
var _net: RoadNetwork = null


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(ProjectSettings.globalize_path("res://%s/%s.png" % [OUT_DIR, shot_name]))


func _project(world: Vector3) -> Vector2:
	return Vector2(640.0 + world.x * 4.0, 360.0 + world.z * 4.0)


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_board"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.sanitise()
	p.recompute_cost()
	return p


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + OUT_DIR))
	ToolService.road_trial_intent(&"cancel")
	ToolService.road_junction_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var a := _net.add_node(Vector3(-60, 0, 0))
	var b := _net.add_node(Vector3.ZERO)
	var c := _net.add_node(Vector3(60, 0, 0))
	var s := _net.add_node(Vector3(0, 0, 60))
	_net.add_segment(a.id, b.id, _profile())
	_net.add_segment(b.id, c.id, _profile())
	_net.add_segment(b.id, s.id, _profile())
	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color("1c2724")
	backdrop.size = Vector2(1280, 720)
	layer.add_child(backdrop)
	var trial_overlay := TrafficTrialOverlay.new()
	layer.add_child(trial_overlay)
	trial_overlay.size = Vector2(1280, 720)
	trial_overlay.set_projection(_project)
	var junction_overlay := JunctionOverlay.new()
	layer.add_child(junction_overlay)
	junction_overlay.size = Vector2(1280, 720)
	junction_overlay.set_world_projection(_project)
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	var schedule := {"pairs": [{"id": "peak", "from": a.id, "to": c.id, "vph": 2200.0, "vehicle_class": "car", "release_tick": 0}]}
	var snap := ToolService.road_trial_begin({"ticks": 12, "seed": 12, "schedule": schedule})
	_check(bool(snap.get("active", false)), "trial opens")
	_check(not bool(snap.get("stale", true)), "trial is current")
	_check(_net.capture_state() == before, "live graph unchanged")
	_check(EconomyManager.get_balance_cents() == balance, "treasury unchanged")
	var baseline: Dictionary = snap.get("baseline_summary", {})
	_check((baseline.get("worst_queue", {}) as Dictionary).has("queue_m"), "worst queue measured")
	_check(str((baseline.get("worst_queue", {}) as Dictionary).get("cause", "")) != "", "queue cause named")
	await get_tree().process_frame
	trial_overlay.set_playing(false)
	trial_overlay.set_progress(1.2)
	trial_overlay.set_playback_speed(1.0)
	trial_overlay.queue_redraw()
	await _shot("01-trial-queues")
	var slow_start := trial_overlay.get_progress()
	trial_overlay.set_playback_speed(8.0)
	trial_overlay.advance(0.5)
	_check(trial_overlay.get_progress() - slow_start > 3.5, "fast playback advances eight times further")
	var changing := 0
	for step in 60:
		trial_overlay.set_progress(float(step) * 0.05)
		for raw in trial_overlay.get_samples():
			if bool((raw as Dictionary).get("changing_lane", false)):
				changing += 1
	_check(changing > 0, "lane-change blend samples exist")
	trial_overlay.set_progress(1.4)
	trial_overlay.queue_redraw()
	await _shot("02-lane-change-fast")
	_check(ToolService.road_trial_intent(&"fast"), "fast intent accepted")
	_check(ToolService.road_trial_snapshot().get("baseline_summary", {}) == baseline, "fast mode keeps measured result")
	# Junction diagram and stop-line drag.
	ToolService.road_junction_begin(b.id, {"preset": "signal"})
	junction_overlay.refresh()
	var diagram := junction_overlay.get_diagram()
	_check((diagram.get("arms", []) as Array).size() == 3, "diagram has three arms")
	var stop_spot: Vector2 = Vector2.ZERO
	for raw in ToolService.road_junction_handles(_project, b.id):
		if str((raw as Dictionary).get("kind", "")) == "stop_line":
			stop_spot = (raw as Dictionary).get("screen", Vector2.ZERO)
			break
	_check(junction_overlay.begin_stop_line_drag(stop_spot), "stop line grabbed")
	_check(junction_overlay.drag_stop_line(stop_spot + Vector2(0, 22)), "stop line dragged")
	_check(float(ToolService.road_junction_snapshot().get("stop_line_m", 0.0)) > 1.0, "stop line moved")
	junction_overlay.end_stop_line_drag()
	junction_overlay.queue_redraw()
	await _shot("03-junction-diagram")
	ToolService.road_junction_intent(&"cancel")
	# Stale guard and exit.
	_net.add_node(Vector3(200, 0, 200))
	_check(bool(ToolService.road_trial_snapshot().get("stale", false)), "changed graph marks trial stale")
	_check(not ToolService.road_trial_intent(&"apply"), "stale apply refused")
	ToolService.road_trial_intent(&"cancel")
	_check(not ToolService.road_trial_active(), "trial exits")
	print("RB7 window failures ", _failures)
	for item in _failures:
		print("  FAIL ", item)
	get_tree().quit(0 if _failures.is_empty() else 1)
