extends "res://tests/TestCase.gd"
## RB7.1 C: isolated traffic trial lifecycle, stale rejection, cancel and playback equality.

var _net: RoadNetwork
var _center_ids: Dictionary = {}


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_street"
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


func _fixture(with_parking_lane: bool = false) -> void:
	ToolService.road_trial_intent(&"cancel")
	ToolService.road_lane_intent(&"cancel")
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
	_center_ids = {"a": a.id, "b": b.id, "c": c.id}
	_net.add_segment(a.id, b.id, _profile())
	_net.add_segment(b.id, c.id, _profile())


func _params() -> Dictionary:
	return {"ticks": 12, "seed": 11, "schedule": {"pairs": [{"id": "peak", "from": _center_ids["a"], "to": _center_ids["c"], "vph": 900.0}]}}


func test_live_state_stays_untouched_and_fast_equals_one_x() -> void:
	_fixture()
	var before := _net.capture_state()
	var balance := EconomyManager.get_balance_cents()
	var snap := ToolService.road_trial_begin(_params())
	check_true(bool(snap.get("active", false)), "trial opens")
	check_false(bool(snap.get("stale", true)), "fresh trial is current")
	check_eq(_net.capture_state(), before, "baseline trial leaves the live graph")
	check_eq(EconomyManager.get_balance_cents(), balance, "trial spends nothing")
	var baseline: Dictionary = snap.get("baseline_summary", {})
	var candidate: Dictionary = snap.get("candidate_summary", {})
	check_eq(str(baseline.get("graph_hash", "")), str(candidate.get("graph_hash", "")), "same layout has the same hash")
	check_eq(int(baseline.get("trips_total", 0)), 1, "schedule trip total is available")
	check_eq(str(snap.get("schedule", {}).get("source", "")), "schedule", "explicit schedule is identified")
	var one_x := TrafficTrial.simulate(before, snap.get("schedule", {}), 12)
	check_eq(one_x.get("summary", {}), baseline, "same fixed steps give the same baseline summary")
	check_true(ToolService.road_trial_intent(&"fast"), "fast intent accepted")
	check_almost(float(ToolService.road_trial_snapshot().get("playback_speed", 1.0)), 8.0, 0.001, "fast playback is 8x")
	var after_fast := ToolService.road_trial_snapshot()
	check_eq(after_fast.get("baseline_summary", {}), baseline, "fast playback does not change the measured result")
	check_eq(after_fast.get("candidate_summary", {}), candidate, "candidate result is unchanged by speed")
	check_true(ToolService.road_trial_intent(&"cancel"), "exit accepted")
	check_false(ToolService.road_trial_active(), "exit closes the trial")
	check_true(ToolService.road_trial_snapshot().is_empty(), "snapshot is empty after exit")
	check_eq(_net.capture_state(), before, "exit leaves the live graph")


func test_mutating_live_network_makes_plan_stale_until_replay() -> void:
	_fixture()
	var snap := ToolService.road_trial_begin(_params())
	var stored_hash := str(snap.get("graph_hash", ""))
	check_true(stored_hash != "", "result is bound to the graph hash")
	_net.add_node(Vector3(200, 0, 200))
	var stale := ToolService.road_trial_snapshot()
	check_true(bool(stale.get("stale", false)), "live graph change marks the result stale")
	check_true(str(stale.get("reason", "")).contains("Replay"), "stale reason asks for a replay")
	check_false(bool(stale.get("can_apply", true)), "stale trial cannot apply")
	check_false(ToolService.road_trial_intent(&"apply"), "stale apply refuses")
	check_true(ToolService.road_trial_intent(&"replay"), "replay accepted")
	var fresh := ToolService.road_trial_snapshot()
	check_false(bool(fresh.get("stale", true)), "replay refreshes the graph binding")
	check_true(str(fresh.get("graph_hash", "")) != stored_hash, "replay binds the new graph hash")
	ToolService.road_trial_intent(&"cancel")


func test_mutating_draft_during_trial_marks_stale_and_apply_does_not_leak() -> void:
	_fixture(true)
	var host: RoadSegment = _net.get_segments()[0]
	ToolService.road_lane_begin(host.id, {"start_m": 8.0, "end_m": 40.0, "side": 1, "arrival": "continue"})
	var snap := ToolService.road_trial_begin(_params())
	check_false(bool(snap.get("stale", true)), "draft trial is current")
	check_eq(str(snap.get("draft_kind", "")), "lane", "trial sees the lane draft")
	ToolService.road_lane_update({"end_m": 34.0})
	var stale := ToolService.road_trial_snapshot()
	check_true(bool(stale.get("stale", false)), "draft change marks the trial stale")
	check_false(ToolService.road_trial_intent(&"apply"), "stale draft apply refuses")
	check_eq(_net.get_segments()[0].lane_edits.size(), 0, "refused apply writes nothing")
	ToolService.road_trial_intent(&"replay")
	var fresh := ToolService.road_trial_snapshot()
	check_false(bool(fresh.get("stale", true)), "replay binds the edited draft")
	check_true(str(fresh.get("draft_id", "")) != "", "draft identity is published")
	ToolService.road_trial_intent(&"cancel")
	ToolService.road_lane_intent(&"cancel")
