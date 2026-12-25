extends "res://tests/TestCase.gd"
## RB4.4 lane I: outside plus handles on both sides, 32 px hit slop, stable ties,
## curved-host signed displacement, Follow/Branch hysteresis, mode locks,
## separate arrival choice, side flip, cursor capture through zoom and focus loss.

var _net: RoadNetwork
var _host: RoadSegment
var _curve: RoadSegment


func _fixture() -> void:
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	RoadService.set_network(null)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var p := _profile()
	var a := _net.add_node(Vector3(0, 0, 0))
	var b := _net.add_node(Vector3(0, 0, -120))
	_host = _net.add_segment(a.id, b.id, p)
	var c := _net.add_node(Vector3(80, 0, 0))
	var d := _net.add_node(Vector3(95, 0, -100))
	var pts := PackedVector3Array()
	for i in 21:
		var t := float(i) / 20.0
		pts.append(Vector3(80.0 + 15.0 * t * t, 0.0, -100.0 * t))
	_curve = _net.add_segment(c.id, d.id, p, pts)
	_curve.is_curve = true


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb4_i"
	p.lane_fwd = 1
	p.lane_back = 1
	p.lane_width = 3.4
	p.sidewalk_l = 1.5
	p.sidewalk_r = 1.5
	p.parking_l = RoadProfile.Parking.NONE
	p.parking_r = RoadProfile.Parking.NONE
	p.one_way = 1
	p.sanitise()
	p.recompute_cost()
	return p


static func _project(world: Vector3) -> Vector2:
	return Vector2(400.0 + world.x * 8.0, 300.0 - world.z * 8.0)


static func _zoom_project(world: Vector3) -> Vector2:
	return Vector2(400.0 + world.x * 16.0, 300.0 - world.z * 16.0)


func test_both_sides_at_nodes_and_mid_station() -> void:
	_fixture()
	var handles := RoadLaneInput.collect_handles(_net, _project, _host.id)
	check_eq(handles.size(), 6, "two sides at both nodes and at the mid station")
	var sides_at_start := []
	var sides_at_end := []
	var sides_mid := []
	var seen := {}
	for raw in handles:
		var h: Dictionary = raw
		check_false(seen.has(h["id"]), "handle ID is unique")
		seen[h["id"]] = true
		if str(h["kind"]) == "node" and float(h["station_m"]) <= 0.01:
			sides_at_start.append(int(h["side"]))
		elif str(h["kind"]) == "node":
			sides_at_end.append(int(h["side"]))
		else:
			sides_mid.append(int(h["side"]))
		check_eq(int(h["side"]), 1 if int(h["side"]) > 0 else -1, "side is left or right")
		check_true((h["screen"] as Vector2).distance_to(_project(h["world"])) < 0.01, "screen position comes from the projection")
	sides_at_start.sort()
	sides_at_end.sort()
	sides_mid.sort()
	check_eq(sides_at_start, [-1, 1], "both sides at the start node")
	check_eq(sides_at_end, [-1, 1], "both sides at the end node")
	check_eq(sides_mid, [-1, 1], "a hollow candidate exists on both sides mid-road")
	check_eq(RoadLaneInput.collect_handles(_net, _project, &"missing").size(), 0, "unknown selection offers no handles")


func test_hit_slop_is_32_logical_pixels_and_ties_use_stable_id() -> void:
	_fixture()
	var handles := RoadLaneInput.collect_handles(_net, _project, _host.id)
	var target: Dictionary = handles[0]
	var center: Vector2 = target["screen"]
	var inside := RoadLaneInput.hit_test(handles, center + Vector2(0, 31.8))
	check_true(bool(inside["hit"]), "31.8 px hits")
	check_eq(inside["handle"]["id"], target["id"], "the nearest handle wins inside 32 px")
	var outside := RoadLaneInput.hit_test(handles, center + Vector2(0, 32.2))
	check_false(bool(outside["hit"]) and String(outside["handle"]["id"]) == String(target["id"]), "32.2 px does not pick that handle")
	var opposite: Dictionary = {}
	for raw in handles:
		var h: Dictionary = raw
		if str(h["kind"]) == str(target["kind"]) and is_equal_approx(float(h["station_m"]), float(target["station_m"])) and int(h["side"]) == -int(target["side"]):
			opposite = h
			break
	check_false(opposite.is_empty(), "the opposite side handle exists")
	var mid_screen: Vector2 = (center + (opposite["screen"] as Vector2)) * 0.5
	var side_only: Array[Dictionary] = []
	var locked := RoadLaneInput.hit_test(handles, mid_screen, -int(target["side"]))
	check_true(bool(locked["hit"]), "the opposite side is also within slop")
	check_eq(int(locked["handle"]["side"]), -int(target["side"]), "locked side filters the hit")
	check_eq(int(locked["handle"]["id"] == opposite["id"]), 1, "locked side picks the opposite handle")
	var fake: Array[Dictionary] = [
		{"id": &"b:handle", "screen": Vector2(100, 100), "side": 1, "available": true},
		{"id": &"a:handle", "screen": Vector2(100, 100), "side": 1, "available": true},
	]
	var tied := RoadLaneInput.hit_test(fake, Vector2(100, 100))
	check_eq(tied["handle"]["id"], &"a:handle", "equal distance uses the smaller stable ID")
	var unavailable: Array[Dictionary] = [
		{"id": &"z", "screen": Vector2(100, 100), "side": 1, "available": false, "reason": "Protected edge"},
	]
	check_false(bool(RoadLaneInput.hit_test(unavailable, Vector2(100, 100))["hit"]), "unavailable handles do not hit")


func test_signed_displacement_follows_the_curved_host() -> void:
	_fixture()
	var station := 40.0
	var frame := RoadLaneEdit.frame_at(_curve, station)
	var center: Vector2 = frame["xz"]
	var right: Vector2 = frame["right"]
	var tangent: Vector2 = frame["tangent"]
	var outward := center + right * 5.0
	var inward := center - right * 5.0
	check_true(RoadLaneInput.signed_displacement(_curve, station, 1, outward) > 0.0, "right side outward is positive")
	check_true(RoadLaneInput.signed_displacement(_curve, station, 1, inward) < 0.0, "right side inward is negative")
	check_true(RoadLaneInput.signed_displacement(_curve, station, -1, inward) > 0.0, "left side outward is positive on the other side")
	check_true(RoadLaneInput.signed_displacement(_curve, station, -1, outward) < 0.0, "left side sees the opposite sign")
	var along := center + tangent * 10.0
	check_almost(RoadLaneInput.signed_displacement(_curve, station, 1, along), 0.0, 0.01, "moving along the travel arrow does not change the side")
	check_true(absf(right.x) > 0.01 or absf(right.y - 1.0) > 0.01, "curved host has a turned normal")


func test_follow_branch_hysteresis_and_click_only_lock() -> void:
	check_eq(RoadLaneInput.resolve_mode(0.0, 0.0, RoadLaneInput.MODE_FOLLOW), RoadLaneInput.MODE_FOLLOW, "inside the host stays Follow")
	check_eq(RoadLaneInput.resolve_mode(23.9, 0.0, RoadLaneInput.MODE_FOLLOW), RoadLaneInput.MODE_FOLLOW, "23.9 px beyond the outer edge stays Follow")
	check_eq(RoadLaneInput.resolve_mode(24.1, 0.0, RoadLaneInput.MODE_FOLLOW), RoadLaneInput.MODE_BRANCH, "24.1 px beyond switches to Branch")
	check_eq(RoadLaneInput.resolve_mode(12.1, 0.0, RoadLaneInput.MODE_BRANCH), RoadLaneInput.MODE_BRANCH, "12.1 px stays Branch")
	check_eq(RoadLaneInput.resolve_mode(11.9, 0.0, RoadLaneInput.MODE_BRANCH), RoadLaneInput.MODE_FOLLOW, "inside 12 px returns to Follow")
	check_eq(RoadLaneInput.resolve_mode(200.0, 0.0, RoadLaneInput.MODE_FOLLOW, RoadLaneInput.MODE_FOLLOW), RoadLaneInput.MODE_FOLLOW, "explicit Follow lock ignores the pointer")
	check_eq(RoadLaneInput.resolve_mode(0.0, 0.0, RoadLaneInput.MODE_FOLLOW, RoadLaneInput.MODE_BRANCH), RoadLaneInput.MODE_BRANCH, "explicit Branch lock ignores the pointer")
	var state := {"active": true, "capture": true, "mode": &"follow", "mode_lock": &"", "side": 1, "arrival": &"continue", "segment_id": _host.id}
	state = RoadLaneInput.gesture_intent(state, &"lock_branch")
	check_eq(state["mode"], RoadLaneInput.MODE_BRANCH, "click-only lock selects Branch")
	check_eq(state["mode_lock"], RoadLaneInput.MODE_BRANCH, "lock is stored")
	state = RoadLaneInput.gesture_intent(state, &"flip")
	check_eq(int(state["side"]), -1, "flip changes side and keeps the mode lock")
	check_eq(state["mode_lock"], RoadLaneInput.MODE_BRANCH, "flip does not clear the lock")
	state = RoadLaneInput.gesture_intent(state, &"merge")
	check_eq(state["arrival"], &"merge", "arrival is chosen separately from the mode")
	check_eq(state["mode"], RoadLaneInput.MODE_BRANCH, "arrival choice keeps the mode")
	state = RoadLaneInput.gesture_intent(state, &"unlock")
	check_eq(state["mode_lock"], &"", "unlock clears the lock")
	check_eq(RoadLaneInput.arrival_from_action(&"Continue beside"), &"continue", "Continue beside action resolves")
	check_eq(RoadLaneInput.arrival_from_action(&"Merge into lane"), &"merge", "Merge into lane action resolves")


func test_gesture_capture_through_zoom_cancel_and_focus_loss() -> void:
	_fixture()
	var handles := RoadLaneInput.collect_handles(_net, _project, _host.id)
	var target: Dictionary = {}
	for raw in handles:
		var h: Dictionary = raw
		if str(h["kind"]) == "mid" and int(h["side"]) == -1:
			target = h
			break
	check_false(target.is_empty(), "mid-left handle exists")
	var start_screen: Vector2 = target["screen"]
	var world: Vector3 = target["world"]
	var state := RoadLaneInput.begin_gesture(_net, _project, _host.id, start_screen, Vector2(world.x, world.z))
	check_true(bool(state["active"]) and bool(state["capture"]), "pointer capture starts on a hit")
	check_eq(state["handle_id"], target["id"], "captured handle is the nearest one")
	check_eq(int(state["side"]), -1, "captured side is left")
	var missed := RoadLaneInput.begin_gesture(_net, _project, _host.id, start_screen + Vector2(500, 500), Vector2.ZERO)
	check_false(bool(missed["active"]), "a miss starts no gesture")
	check_false(bool(missed["capture"]), "a miss captures nothing")
	# Zoom changes the projection; the same handle and side stay captured.
	state = RoadLaneInput.update_gesture(_net, _zoom_project, state, _zoom_project(world) + Vector2(0, -150), Vector2(world.x, world.z - 20.0))
	check_true(bool(state["active"]), "zoom keeps the gesture active")
	check_eq(state["handle_id"], target["id"], "zoom keeps the same handle")
	check_eq(int(state["side"]), -1, "zoom keeps the side")
	check_true(bool(state["capture"]), "capture survives zoom")
	check_true(float(state.get("displacement_px", 0.0)) > 0.0, "dragging away is beyond the curved outer edge")
	var branch_like := RoadLaneInput.gesture_intent(state, &"focus_lost")
	check_false(bool(branch_like["active"]), "focus loss ends the gesture")
	check_false(bool(branch_like["capture"]), "focus loss clears capture")
	check_true(bool(branch_like["cancelled"]), "focus loss cancels safely")
	check_true(bool(branch_like["lost_focus"]), "focus loss is recorded")
	var cancelled := RoadLaneInput.gesture_intent({"active": true, "capture": true, "side": 1}, &"cancel")
	check_true(bool(cancelled["cancelled"]), "Escape cancels the drag")
	var ended := RoadLaneInput.end_gesture({"active": true, "capture": true, "side": 1, "mode": &"branch"})
	check_false(bool(ended["active"]), "release ends the gesture")
	check_false(bool(ended["capture"]), "release clears capture")
	check_eq(ended["mode"], &"branch", "release keeps the chosen mode")
