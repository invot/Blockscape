extends "res://tests/TestCase.gd"
## RB7.4 H: world-space junction diagram, stop-line drag and trial overlay mount.

var _net: RoadNetwork
var _center: StringName
var _root: Window
var _overlay: JunctionOverlay


func _profile() -> RoadProfile:
	var p := RoadProfile.new()
	p.profile_id = &"rb7_h"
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


func _project(world: Vector3) -> Vector2:
	return Vector2(world.x * 4.0 + 640.0, world.z * 4.0 + 360.0)


func _fixture() -> void:
	ToolService.road_junction_intent(&"cancel")
	ToolService.road_trial_intent(&"cancel")
	GridManager.reset()
	Ids.reset()
	CommandStack.clear()
	EconomyManager.reset(50000000)
	_net = RoadNetwork.new()
	RoadService.set_network(_net)
	var c := _net.add_node(Vector3.ZERO)
	_center = c.id
	for raw_offset in [Vector3(-60, 0, 0), Vector3(60, 0, 0), Vector3(0, 0, 60), Vector3(0, 0, -60)]:
		var offset: Vector3 = raw_offset
		var other := _net.add_node(offset)
		_net.add_segment(c.id, other.id, _profile())
	_root = get_tree_root()
	_overlay = JunctionOverlay.new()
	_root.add_child(_overlay)


func test_world_diagram_matches_arms_and_priority() -> void:
	_fixture()
	ToolService.road_junction_begin(_center, {"preset": "signal"})
	_overlay.set_world_projection(_project)
	_overlay.refresh()
	var diagram := _overlay.get_diagram()
	check_false(diagram.is_empty(), "world diagram exists")
	check_eq((diagram.get("arms", []) as Array).size(), 4, "diagram has one line per arm")
	check_eq(str(diagram.get("preset", "")), "signal", "diagram shows the current preset")
	check_true((diagram.get("handles", []) as Array).size() >= 5, "diagram exposes node and stop-line handles")
	for raw in diagram.get("arms", []):
		var arm: Dictionary = raw
		check_true((arm.get("screen", Vector2.ZERO) as Vector2).distance_to(Vector2(640, 360)) > 20.0, "arm endpoints project away from the node")
	ToolService.road_junction_intent(&"roundabout")
	_overlay.refresh()
	check_true(bool(_overlay.get_diagram().get("roundabout", false)), "roundabout diagram flag updates")
	_root.remove_child(_overlay)
	_overlay.free()


func test_pointer_drag_moves_stop_line_within_limits() -> void:
	_fixture()
	ToolService.road_junction_begin(_center, {"preset": "priority"})
	_overlay.set_world_projection(_project)
	_overlay.refresh()
	var handles := ToolService.road_junction_handles(_project, _center)
	var stop_handle: Dictionary = {}
	for raw in handles:
		if str((raw as Dictionary).get("kind", "")) == "stop_line":
			stop_handle = raw
			break
	check_false(stop_handle.is_empty(), "a stop-line handle exists")
	var spot: Vector2 = stop_handle.get("screen", Vector2.ZERO)
	check_true(_overlay.begin_stop_line_drag(spot), "pointer can grab the stop line")
	check_true(_overlay.is_dragging_stop_line(), "drag state is held")
	var direction: Vector2 = stop_handle.get("arm_direction", Vector2.RIGHT)
	var target: Vector2 = _project.call(Vector3(direction.x, 0.0, direction.y) * (float(stop_handle.get("hub_half_m", 3.4)) + 9.0))
	check_true(_overlay.drag_stop_line(target), "pointer drag updates the stop line")
	check_almost(float(ToolService.road_junction_snapshot().get("stop_line_m", 0.0)), 9.0, 0.6, "stop line follows the pointer")
	_overlay.end_stop_line_drag()
	check_false(_overlay.is_dragging_stop_line(), "drag release ends")
	var handles_two := ToolService.road_junction_handles(_project, _center)
	for raw in handles_two:
		if str((raw as Dictionary).get("kind", "")) == "stop_line":
			_overlay.begin_stop_line_drag(raw["screen"])
			break
	var far: Vector2 = _project.call(Vector3(direction.x, 0.0, direction.y) * (float(stop_handle.get("hub_half_m", 3.4)) + 99.0))
	_overlay.drag_stop_line(far)
	check_almost(float(ToolService.road_junction_snapshot().get("stop_line_m", 0.0)), 12.0, 0.001, "stop line clamps at the far limit")
	_overlay.end_stop_line_drag()
	check_eq(ToolService.road_junction_changed_serial() > 0, true, "drag ticks the junction serial")
	ToolService.road_junction_intent(&"cancel")
	_root.remove_child(_overlay)
	_overlay.free()


func test_trial_overlay_getter_and_no_snapshot_hides() -> void:
	_fixture()
	var trial := TrafficTrialOverlay.new()
	_root.add_child(trial)
	trial.set_projection(_project)
	trial._process(0.0)
	check_false(trial.visible, "overlay is hidden with no trial")
	ToolService.road_trial_begin({"ticks": 4, "schedule": {"pairs": [{"id": "p", "from": _net.get_segments()[0].start_node_id, "to": _net.get_segments()[0].end_node_id, "vph": 300.0}]}})
	trial._process(0.0)
	check_true(trial.visible, "overlay shows during a trial")
	_root.remove_child(trial)
	trial.free()
	ToolService.road_trial_intent(&"cancel")
	_root.remove_child(_overlay)
	_overlay.free()
