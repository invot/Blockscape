extends "res://tests/TestCase.gd"
## RB7.5 C/S: repeatable schedules, session best, restore best and old saves.

var _net: RoadNetwork
var _a: StringName
var _b: StringName
var _c: StringName


func _profile(lanes: int = 1) -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_cs"
	p.lane_fwd = lanes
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
	ToolService.road_trial_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var a := _net.add_node(Vector3(-60, 0, 0))
	var b := _net.add_node(Vector3.ZERO)
	var c := _net.add_node(Vector3(60, 0, 0))
	_a = a.id
	_b = b.id
	_c = c.id
	_net.add_segment(a.id, b.id, _profile())
	_net.add_segment(b.id, c.id, _profile())


func _schedule(vph: float = 900.0) -> Dictionary:
	return {"pairs": [{"id": "peak", "from": _a, "to": _c, "vph": vph, "vehicle_class": "car", "release_tick": 0, "free_flow_s": 0.0}]}


func test_seed_and_definition_stability_and_live_source() -> void:
	_fixture()
	var first := TrafficTrial.make_schedule(_net, {"seed": 3, "schedule": _schedule()})
	var second := TrafficTrial.make_schedule(_net, {"seed": 3, "schedule": _schedule()})
	check_eq(str(first.get("demand_id", "")), str(second.get("demand_id", "")), "same schedule has the same demand id")
	check_eq(int(first.get("trips_total", 0)), 1, "trip total is reported")
	check_eq(str(first.get("source", "")), "schedule", "explicit schedule is labelled")
	var other_seed := TrafficTrial.make_schedule(_net, {"seed": 4, "schedule": _schedule()})
	check_eq(str(other_seed.get("demand_id", "")), str(first.get("demand_id", "")), "demand id follows demand, not seed")
	check_eq(int(other_seed.get("seed", 0)), 4, "seed is kept with the schedule")
	var live := TrafficTrial.make_schedule(_net, {}, [{"from": _a, "to": _c, "vph": 450.0, "vehicle_class": "van"}])
	check_eq(str(live.get("source", "")), "live", "usable live trips become the schedule")
	check_almost(float((live["pairs"] as Array)[0]["vph"]), 450.0, 0.001, "live demand is copied")
	var sample := TrafficTrial.make_schedule(_net, {})
	check_eq(str(sample.get("source", "")), "sample_peak", "empty demand falls back to a named sample peak")
	check_true(int(sample.get("trips_total", 0)) >= 1, "sample peak has trips for existing roads")


func test_rerun_after_edit_and_deleted_endpoint_keeps_trip_totals() -> void:
	_fixture()
	var schedule := TrafficTrial.make_schedule(_net, {"seed": 2, "schedule": _schedule(1200.0)})
	var before_total := int(schedule.get("trips_total", 0))
	var baseline := ToolService.road_trial_begin({"ticks": 8, "schedule": _schedule(1200.0)})
	check_true(bool(baseline.get("valid", false)), "schedule validates on the intact graph")
	check_eq(int(baseline.get("baseline_summary", {}).get("trips_total", 0)), before_total, "run reports the schedule total")
	# Remove the middle road so the endpoint route disappears.
	_net.remove_segment(_net.get_segments()[0].id)
	check_true(bool(ToolService.road_trial_snapshot().get("stale", false)), "removed road marks the old result stale")
	ToolService.road_trial_intent(&"replay")
	var after := ToolService.road_trial_snapshot()
	check_false(bool(after.get("valid", true)), "deleted endpoint invalidates the rerun")
	check_true((after.get("missing", []) as Array).has("peak"), "missing pair is named")
	check_eq(int(after.get("baseline_summary", {}).get("trips_total", 0)), before_total, "trip total stays constant after removing a road")
	check_eq(int(schedule.get("trips_total", 0)), before_total, "schedule itself is unchanged")
	ToolService.road_trial_intent(&"cancel")


func test_zero_baseline_and_old_save_without_trial_state() -> void:
	_fixture()
	var empty := RoadNetwork.new()
	RoadService.set_network(empty)
	var empty_schedule := TrafficTrial.make_schedule(empty, {})
	check_eq(int(empty_schedule.get("trips_total", 0)), 0, "empty graph has a zero-trip baseline")
	var validation := TrafficTrial.validate_schedule(empty.capture_state(), empty_schedule)
	check_false(bool(validation.get("ok", true)), "zero baseline is clearly invalid for runs")
	check_false(ToolService.road_trial_active(), "no trial starts on an empty graph")
	var old := RoadNetwork.new()
	var old_a := old.add_node(Vector3.ZERO)
	var old_b := old.add_node(Vector3(40, 0, 0))
	old.add_segment(old_a.id, old_b.id, _profile())
	var saved := old.save_state()
	var loaded := RoadNetwork.new()
	check_eq(loaded.load_state(saved), OK, "old save loads")
	check_false(loaded.capture_state().has("trial"), "old save has no trial state")
	check_false(ToolService.road_trial_active(), "old save opens with no active test")
	old.free()
	loaded.free()


func test_restore_best_keeps_best_result_and_matching_plan() -> void:
	_fixture()
	var base_state := _net.capture_state()
	var improved := base_state.duplicate(true)
	var segment_row: Dictionary = (improved["segments"] as Array)[0]
	var profile_data: Dictionary = segment_row["profile"]
	profile_data["lane_fwd"] = 3
	segment_row["profile"] = profile_data
	var params := {"ticks": 12, "schedule": _schedule(1800.0), "candidate_state": improved}
	var snap := ToolService.road_trial_begin(params)
	check_true(bool(snap.get("has_best", false)), "improving candidate becomes the session best")
	check_true(bool(snap.get("improved", false)), "candidate is better than baseline")
	var best_summary: Dictionary = snap.get("best", {}).get("summary", {})
	check_true(int(best_summary.get("score_cents", 0)) > 0, "best carries its measured summary")
	# Replace the candidate with a worse graph: best must stay.
	var worse := base_state.duplicate(true)
	var p2: Dictionary = ((worse["segments"] as Array)[0] as Dictionary)["profile"]
	p2["lane_fwd"] = 1
	((worse["segments"] as Array)[0] as Dictionary)["profile"] = p2
	ToolService.road_trial_update({"candidate_state": worse})
	var after_worse := ToolService.road_trial_snapshot()
	check_true(bool(after_worse.get("has_best", false)), "best survives a worse candidate")
	check_eq(int(after_worse.get("best", {}).get("summary", {}).get("score_cents", 0)), int(best_summary.get("score_cents", 0)), "best score stays the same")
	check_true(ToolService.road_trial_intent(&"restore_best"), "restore best accepted")
	var restored := ToolService.road_trial_snapshot()
	check_false(bool(restored.get("stale", true)), "restored best is current")
	check_eq(str(restored.get("draft_id", "")), str(snap.get("best", {}).get("draft_id", "")), "restored draft matches the best plan")
	check_eq(int(restored.get("candidate_summary", {}).get("score_cents", 0)), int(best_summary.get("score_cents", 0)), "restored candidate reproduces the best result")
	check_eq(_net.capture_state(), base_state, "restore best does not secretly apply to the city")
	ToolService.road_trial_intent(&"cancel")
