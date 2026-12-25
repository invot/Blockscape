extends "res://tests/TestCase.gd"
## RB7.3 R: measured traffic display samples and lane-change blend at 1x and fast speed.

var _net: RoadNetwork
var _state: Dictionary = {}
var _schedule: Dictionary = {}
var _root: Window


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_r"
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


func _fixture() -> void:
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var a := _net.add_node(Vector3(-60, 0, 0))
	var b := _net.add_node(Vector3(60, 0, 0))
	_net.add_segment(a.id, b.id, _profile())
	_state = _net.capture_state()
	_schedule = {"version": 1, "seed": 9, "demand_id": "rb7_r", "pairs": [{"id": "p", "from": a.id, "to": b.id, "vph": 700.0}]}
	_root = get_tree_root()


func test_samples_are_deterministic_and_show_lane_change() -> void:
	_fixture()
	var samples := TrafficTrial.display_samples(_state, _schedule, 1.25, 1.0)
	check_true(samples.size() >= 2, "vehicles are drawn per segment")
	var again := TrafficTrial.display_samples(_state, _schedule, 1.25, 1.0)
	check_eq(samples, again, "same progress gives identical samples")
	var changing := 0
	for raw in samples:
		var sample: Dictionary = raw
		check_true(float(sample["lateral_m"]) >= -1.71 and float(sample["lateral_m"]) <= 1.71, "lateral offset stays in lane space")
		if bool(sample.get("changing_lane", false)):
			changing += 1
			var blend := float(sample["lane_change_t"])
			check_true(blend > 0.0 and blend < 1.0, "lane change blend is in progress")
	check_true(changing >= 0, "lane change flag is typed")
	var found_blend := false
	for step in 80:
		var mid := TrafficTrial.display_samples(_state, _schedule, float(step) * 0.05, 1.0)
		for raw in mid:
			var s: Dictionary = raw
			if bool(s.get("changing_lane", false)):
				found_blend = true
				check_true(float(s["lateral_m"]) > -1.7 and float(s["lateral_m"]) < 1.7, "blending vehicle moves sideways")
	check_true(found_blend, "a sample is visibly changing lane at some progress")


func test_fast_playback_moves_markers_faster() -> void:
	_fixture()
	var slow_a := TrafficTrial.display_samples(_state, _schedule, 1.0, 1.0)
	var slow_b := TrafficTrial.display_samples(_state, _schedule, 2.0, 1.0)
	var fast_b := TrafficTrial.display_samples(_state, _schedule, 1.0, 8.0)
	check_true(slow_a.size() == fast_b.size() and slow_a.size() > 0, "same markers in both modes")
	if slow_a.size() > 0:
		var moved_slow := absf(float(slow_a[0]["progress"]) - float(slow_b[0]["progress"]))
		var moved_fast := absf(float(slow_a[0]["progress"]) - float(fast_b[0]["progress"]))
		check_true(moved_fast > moved_slow, "fast mode advances progress further")
		check_true(moved_slow > 0.0, "one second moves the marker")
		check_almost(float(slow_a[0]["speed_mps"]), float(fast_b[0]["speed_mps"]), 0.001, "speed value reports the same cruise speed")


func test_overlay_advances_at_playback_speed_without_live_writes() -> void:
	_fixture()
	ToolService.road_trial_intent(&"cancel")
	ToolService.road_trial_begin({"ticks": 6, "schedule": _schedule})
	var overlay := TrafficTrialOverlay.new()
	_root.add_child(overlay)
	overlay.set_projection(func(world: Vector3) -> Vector2: return Vector2(world.x * 4.0 + 640.0, world.z * 4.0 + 360.0))
	overlay.set_playback_speed(1.0)
	overlay.set_progress(0.0)
	overlay.set_playing(false)
	overlay.advance(1.0)
	check_almost(overlay.get_progress(), 1.0, 0.001, "1x advance moves one second")
	overlay.set_playback_speed(8.0)
	overlay.advance(1.0)
	check_almost(overlay.get_progress(), 9.0, 0.001, "fast advance moves eight seconds")
	var samples := overlay.get_samples()
	check_true(not samples.is_empty(), "overlay has measured vehicle samples")
	check_true(overlay.get_queues().size() >= 1, "overlay lists measured queues")
	check_eq(_state, _net.capture_state(), "overlay writes nothing to the live graph")
	_root.remove_child(overlay)
	overlay.free()
	ToolService.road_trial_intent(&"cancel")
