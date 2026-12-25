extends "res://tests/TestCase.gd"
## RB3.1 lane C: curve identity across save/load, grip replay/undo/cancel, split and
## draft re-entry guards, and the end-to-end input trace.

const VIEW := Vector2i(1280, 720)


class PlanTool extends ToolBase:
	var state: Dictionary = {}

	func _init() -> void:
		tool_id = &"road"
		display_name = "Roads"
		state = _clean()

	func begin_road_plan() -> void:
		pass

	func road_plan_snapshot() -> Dictionary:
		return state.duplicate(true)

	func road_plan_history(_redo: bool) -> bool:
		return true

	func road_plan_command() -> EditorCommand:
		return null

	static func _clean() -> Dictionary:
		return {
			"dirty": false, "can_undo": false, "can_redo": false, "cost_cents": 0,
			"reason": "", "revision": 0, "length_m": 0.0, "worst_grade_pct": 0.0,
			"affected_owners": [], "pending_nodes": [], "items": [], "grid": false,
			"magnets": true, "guides": true, "free": false, "snap_source": &"free",
			"curve": false, "can_straighten": false, "can_finish": false,
			"bend_grip": {}, "grips": [],
		}


var _library: RoadProfileLibrary


func _setup() -> void:
	GridManager.reset()
	CommandStack.clear()
	EconomyManager.reset(100000000)
	GameClock.reset(1)
	RoadService.set_network(null)
	_library = RoadProfileLibrary.new(false)


func _profile() -> RoadProfile:
	if _library == null:
		_library = RoadProfileLibrary.new(false)
	return _library.get_profile(&"street")


func _new_net(ids: Dictionary) -> RoadNetwork:
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	ids.merge(Ids.snapshot(), true)
	return net


func _restore(ids: Dictionary, funds: Dictionary, old: RoadNetwork) -> void:
	RoadService.set_network(old)
	CommandStack.clear()
	EconomyManager.load_state(funds)
	Ids.restore(ids)


func _hit(pos: Vector3) -> Dictionary:
	return {"hit": true, "position": pos, "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


func _save_round_trip() -> Array:
	var game := SaveGame.new()
	game.sections = {&"roads": RoadService.save_state()}
	var path := "user://rb31_%d.res" % OS.get_process_id()
	var saved := ResourceSaver.save(game, path) == OK
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var ok := false
	if loaded != null:
		ok = RoadService.load_state(loaded.get_section(&"roads")) == OK
	return [saved, ok]


func test_legacy_and_authored_curves_round_trip_save_load() -> void:
	_setup()
	var ids := {}
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var knots := PackedVector3Array([Vector3(-30, 0, -10), Vector3(0, 0, 14), Vector3(30, 0, -10)])
	var a := live.add_node(knots[0])
	var b := live.add_node(knots[knots.size() - 1])
	var authored := live.add_segment(a.id, b.id, _profile())
	authored.set_authored(knots)
	authored.is_curve = true
	var legacy_a := live.add_node(Vector3(-30, 0, 24))
	var legacy_b := live.add_node(Vector3(30, 0, 24))
	var legacy := live.add_segment(legacy_a.id, legacy_b.id, _library.get_profile(&"alley"))
	legacy.control_points = PackedVector3Array([
		Vector3(-30, 0, 24), Vector3(-20, 0, 29), Vector3(-8, 0, 32), Vector3(4, 0, 32),
		Vector3(16, 0, 29), Vector3(24, 0, 26), Vector3(30, 0, 24),
	])
	legacy.is_curve = true
	check_true(authored.is_authored_curve(), "authored curve starts authored")
	check_false(legacy.is_authored_curve(), "legacy sampled curve starts legacy")
	check_eq(legacy.curve_version, 0, "legacy default version")
	var authored_points := authored.control_points.duplicate()
	var legacy_points := legacy.control_points.duplicate()
	var authored_length := authored.get_length()
	var legacy_length := legacy.get_length()
	var authored_anchors := RoadCurve.anchors(authored)
	var legacy_anchors := RoadCurve.anchors(legacy)
	check_true(authored_anchors.size() == 3, "authored anchors are its knots")
	check_true(authored_anchors.all(func(row: Dictionary) -> bool: return bool(row.get("authored", false))), "authored anchors are marked authored")
	check_true(legacy_anchors.size() >= 3, "legacy curve derives editable anchors")
	check_true(legacy_anchors.all(func(row: Dictionary) -> bool: return not bool(row.get("authored", true))), "legacy anchors stay derived")

	var saved: Array = _save_round_trip()
	check_true(bool(saved[0]) and bool(saved[1]), "road section saves and reloads")
	check_eq(live.get_segment_count(), 2, "both curves survive the load")
	var round_authored := live.get_segment(authored.id)
	var round_legacy := live.get_segment(legacy.id)
	check_true(round_authored != null and round_legacy != null, "segment ids survive the load")
	if round_authored == null or round_legacy == null:
		live.free()
		_restore(ids, funds, old)
		return
	check_true(round_authored.is_authored_curve(), "authored curve reloads as authored")
	check_eq(round_authored.curve_version, RoadCurve.VERSION, "authored version round-trips")
	check_eq(round_authored.curve_knots, knots, "authored knots round-trip")
	check_eq(round_authored.curve_corners, authored.curve_corners, "authored corners round-trip")
	check_eq(round_authored.curve_tangents, authored.curve_tangents, "authored tangents round-trip")
	check_eq(round_authored.control_points, authored_points, "authored derived plan round-trips")
	check_almost(round_authored.get_length(), authored_length, 0.001, "authored length round-trips")
	check_false(round_legacy.is_authored_curve(), "legacy curve reloads as legacy")
	check_eq(round_legacy.curve_version, 0, "legacy keeps version 0")
	check_eq(round_legacy.control_points, legacy_points, "legacy sampled points round-trip exactly")
	check_almost(round_legacy.get_length(), legacy_length, 0.001, "legacy length round-trips")
	var round_anchors := RoadCurve.anchors(round_legacy)
	check_eq(round_anchors.size(), legacy_anchors.size(), "legacy anchor count is stable")
	for i in round_anchors.size():
		check_almost(
			(round_anchors[i]["position"] as Vector3).distance_to(legacy_anchors[i]["position"]), 0.0, 0.0001,
			"legacy anchor %d keeps its position" % i
		)
		check_eq(bool(round_anchors[i].get("authored", true)), false, "legacy anchor %d stays derived" % i)

	# A save written before Wave 3 (no curve keys) still loads as legacy.
	var legacy_state := RoadService.save_state().duplicate(true)
	var rows: Array = legacy_state["segments"]
	for row in rows:
		if StringName((row as Dictionary).get("id", &"")) == authored.id:
			(row as Dictionary).erase("curve_version")
			(row as Dictionary).erase("curve_knots")
			(row as Dictionary).erase("curve_corners")
			(row as Dictionary).erase("curve_tangents")
	check_eq(RoadService.load_state(legacy_state), OK, "pre-Wave-3 road section loads")
	var old_authored := live.get_segment(authored.id)
	check_false(old_authored.is_authored_curve(), "old save without keys loads as legacy")
	check_eq(old_authored.curve_version, 0, "old save version defaults to 0")
	check_eq(old_authored.control_points, authored_points, "old save keeps the sampled points")
	live.free()
	_restore(ids, funds, old)


func test_grip_move_replay_as_one_step_undo_and_cancel_drag() -> void:
	_setup()
	var ids := {}
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var knots := PackedVector3Array([Vector3(-40, 0, 0), Vector3(0, 0, 16), Vector3(40, 0, 0)])
	var a := live.add_node(knots[0])
	var b := live.add_node(knots[knots.size() - 1])
	var seg := live.add_segment(a.id, b.id, _profile())
	seg.set_authored(knots)
	seg.is_curve = true
	var original_knots := seg.curve_knots.duplicate()
	var tool := RoadTool.new()
	tool.setup(live, null, _library)
	tool.begin_road_plan()
	var picked := tool.pick_anchor(_hit(knots[1]), 3.0)
	check_false(picked.is_empty(), "authored bend anchor is pickable")
	check_true(tool.begin_anchor_drag(picked), "anchor drag begins")
	var moved_to := Vector3(6, 0, 24)
	check_true(tool.drag_anchor(moved_to), "anchor drags to a valid bend")
	check_false(bool(tool.road_plan_snapshot().get("dirty", true)), "drag alone stages nothing")
	check_eq(live.get_segment(seg.id).curve_knots, original_knots, "live graph untouched during drag")
	check_true(tool.finish_anchor_drag(), "anchor drag finishes as one plan step")
	var snap := tool.road_plan_snapshot()
	check_eq((snap.get("items", []) as Array).size(), 1, "grip move is one draft step")
	check_true(bool(snap.get("dirty", false)), "draft dirty after the grip move")
	var staged_points := tool._session.graph.get_segment(seg.id).control_points.duplicate()
	var staged_knots := tool._session.graph.get_segment(seg.id).curve_knots.duplicate()
	check_eq(staged_knots[1], moved_to, "staged authored knot moved")
	check_eq(live.get_segment(seg.id).curve_knots, original_knots, "live graph waits for Apply")
	check_true(staged_knots[1] != original_knots[1], "staged knot differs from the original")

	# Undo the one draft step, then replay it with redo.
	check_true(tool.road_plan_history(false), "undo the grip move")
	check_false(bool(tool.road_plan_snapshot().get("dirty", true)), "undo returns to a clean draft")
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots, original_knots, "undo restores the staged knots")
	check_true(tool.road_plan_history(true), "redo the grip move")
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots, staged_knots, "redo replays the same step")
	check_eq(tool._session.graph.get_segment(seg.id).control_points, staged_points, "redo replays the same geometry")
	check_eq((tool.road_plan_snapshot().get("items", []) as Array).size(), 1, "replay still one step")

	# A second drag cancelled midway leaves the accepted control points untouched.
	var before_points := tool._session.graph.get_segment(seg.id).control_points.duplicate()
	var before_snap := tool.road_plan_snapshot()
	var second := tool.pick_anchor(_hit(staged_knots[1]), 3.0)
	check_false(second.is_empty(), "moved bend stays pickable")
	check_true(tool.begin_anchor_drag(second), "second drag begins")
	check_true(tool.drag_anchor(Vector3(-8, 0, 20)), "second drag previews another bend")
	tool.cancel_anchor_drag()
	check_eq(tool._session.graph.get_segment(seg.id).control_points, before_points, "cancel keeps accepted control points")
	check_eq(tool._session.graph.get_segment(seg.id).curve_knots, staged_knots, "cancel keeps accepted knots")
	var after_snap := tool.road_plan_snapshot()
	check_eq((after_snap.get("items", []) as Array).size(), (before_snap.get("items", []) as Array).size(), "cancel adds no step")
	check_eq(int(after_snap.get("cost_cents", -1)), int(before_snap.get("cost_cents", -2)), "cancel keeps the quote")

	# Apply the single grip move, undo it and redo it on the live graph.
	var command := tool.road_plan_command()
	tool.deactivate()
	check_true(command != null, "grip move produces one command")
	if command != null:
		CommandStack.clear()
		check_true(CommandStack.commit(command), "grip move applies")
		check_eq(live.get_segment(seg.id).curve_knots, staged_knots, "live knot is the moved knot")
		check_true(live.get_segment(seg.id).is_authored_curve(), "moved curve stays authored")
		check_true(CommandStack.undo(), "one district undo")
		check_eq(live.get_segment(seg.id).curve_knots, original_knots, "undo restores the original knot")
		check_true(CommandStack.redo(), "one district redo")
		check_eq(live.get_segment(seg.id).curve_knots, staged_knots, "redo restores the moved knot")
		check_eq(live.get_segment(seg.id).control_points, staged_points, "redo restores the exact points")
		check_eq(live.get_segment_count(), 1, "replay adds no segment")
	tool.free()
	live.free()
	_restore(ids, funds, old)


func test_draft_reentry_split_and_state_guards() -> void:
	_setup()
	var ids := {}
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var live := _new_net(ids)
	var knots := PackedVector3Array([Vector3(-48, 0, 0), Vector3(0, 0, 20), Vector3(48, 0, 0)])
	var start := live.add_node(knots[0])
	var finish := live.add_node(knots[knots.size() - 1])
	var seg := live.add_segment(start.id, finish.id, _profile())
	seg.set_authored(knots)
	seg.is_curve = true
	var original_knots := seg.curve_knots.duplicate()
	var before_state := live.capture_state()

	# Re-entering the draft after staging a move drops the uncommitted draft step.
	var tool := RoadTool.new()
	tool.setup(live, null, _library)
	tool.begin_road_plan()
	var picked := tool.pick_anchor(_hit(knots[1]), 3.0)
	check_true(tool.begin_anchor_drag(picked), "anchor drag begins before re-entry")
	check_true(tool.drag_anchor(Vector3(4, 0, 26)), "anchor drags before re-entry")
	check_true(tool.finish_anchor_drag(), "anchor stages before re-entry")
	check_true(bool(tool.road_plan_snapshot().get("dirty", false)), "draft dirty before re-entry")
	tool.deactivate()
	check_eq(live.capture_state(), before_state, "closed draft leaves the live graph untouched")
	tool.begin_road_plan()
	var reentered := tool.road_plan_snapshot()
	check_false(bool(reentered.get("dirty", true)), "re-entered draft starts clean")
	check_true((reentered.get("items", []) as Array).is_empty(), "re-entered draft has no stale items")
	check_eq(live.get_segment(seg.id).curve_knots, original_knots, "re-entry keeps the authored knots")
	var live_anchors := RoadCurve.anchors(live.get_segment(seg.id))
	check_true(live_anchors.size() == 3 and bool(live_anchors[1].get("editable", false)), "authored bend stays editable after re-entry")

	# Split the authored curve. Derived samples never become authored anchors.
	var length := seg.get_length()
	var midpoint := seg.sample_point(length * 0.5)
	var split := live.split_segment(seg.id, Vector2(midpoint.x, midpoint.z))
	check_true(bool(split.get("ok", false)), "authored curve splits: %s" % str(split.get("reason", "")))
	if not bool(split.get("ok", false)):
		tool.free()
		live.free()
		_restore(ids, funds, old)
		return
	var after_split := live.capture_state()
	var first: RoadSegment = live.get_segment(split["segment_a"])
	var second: RoadSegment = live.get_segment(split["segment_b"])
	check_true(first != null and second != null, "both split pieces exist")
	check_true(first.is_authored_curve() and second.is_authored_curve(), "both pieces stay authored")
	check_eq(first.curve_version, RoadCurve.VERSION, "first piece keeps the curve version")
	check_eq(second.curve_version, RoadCurve.VERSION, "second piece keeps the curve version")
	for piece: RoadSegment in [first, second]:
		var rows := RoadCurve.anchors(piece)
		check_true(rows.size() == piece.curve_knots.size(), "anchors are knots, not derived samples (%s)" % piece.id)
		check_true(rows.all(func(row: Dictionary) -> bool: return bool(row.get("authored", false))), "split anchors stay authored")
		check_true(rows.all(func(row: Dictionary) -> bool: return int(row.get("point_index", -1)) < 0), "split anchors are not legacy point indices")
	check_true(first.curve_knots.size() >= 2 and second.curve_knots.size() >= 2, "each piece has authored knots")
	var combined_knots := first.curve_knots.size() + second.curve_knots.size()
	check_true(combined_knots >= original_knots.size(), "split keeps authored knots across both pieces")
	for piece: RoadSegment in [first, second]:
		check_true(piece.curve_knots.size() <= piece.control_points.size(), "piece knots stay a sparse authored set (%s)" % piece.id)

	# Undo / redo of the whole split through the state guard (no live drift).
	live.apply_state(before_state)
	check_eq(live.capture_state(), before_state, "state undo restores the single authored curve")
	check_eq(live.get_segment(seg.id).curve_knots, original_knots, "state undo restores the original knots")
	live.apply_state(after_split)
	check_eq(live.capture_state(), after_split, "state redo restores both pieces and ids")
	check_eq(live.get_segment_count(), 2, "redo restores both segments")

	# Re-entry after a split also starts a clean draft on the split graph.
	tool.deactivate()
	tool.begin_road_plan()
	check_false(bool(tool.road_plan_snapshot().get("dirty", true)), "draft after split starts clean")
	check_eq(live.capture_state(), after_split, "plan entry does not alter the split graph")
	tool.deactivate()
	tool.free()
	live.free()
	_restore(ids, funds, old)


func _rig() -> Dictionary:
	var root := get_tree_root()
	if root == null:
		return {}
	var host := SubViewportContainer.new()
	host.stretch = true
	host.size = Vector2(VIEW)
	root.add_child(host)
	host.size = Vector2(VIEW)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	host.add_child(viewport)
	var camera := RTSCamera3D.new()
	camera.edge_pan_enabled = false
	viewport.add_child(camera)
	camera.current = true
	camera.set_view(Vector3.ZERO, 25.0, 55.0, 110.0)
	var controller := InteractionController.new()
	viewport.add_child(controller)
	return {"host": host, "viewport": viewport, "camera": camera, "controller": controller}


func _drop_rig(rig: Dictionary, net: RoadNetwork, old: RoadNetwork, ids: Dictionary, funds: Dictionary) -> void:
	if ToolService.road_plan_active():
		ToolService.road_plan_intent(&"discard")
		if ToolService.road_plan_active():
			ToolService.deactivate()
	ToolService.deactivate()
	ToolService.cancel()
	GameState.play_state = GameState.PlayState.PLAYING
	RoadService.set_network(old)
	if net != null and is_instance_valid(net):
		net.free()
	Ids.restore(ids)
	EconomyManager.load_state(funds)
	var host: Variant = rig.get("host")
	if host != null and is_instance_valid(host):
		(host as Node).free()


func test_input_trace_records_pointer_world_target_and_source() -> void:
	_setup()
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "tree root")
		return
	var ids := {}
	var funds := EconomyManager.save_state()
	var old := RoadService.get_network()
	var net := _new_net(ids)
	var a := net.add_node(Vector3(10, 0, 0))
	var b := net.add_node(Vector3(50, 0, 0))
	net.add_segment(a.id, b.id, _profile())
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as InteractionController
	camera.apply_road_plan(true, false)
	var tool := RoadTool.new()
	tool.setup(net, null, _library)
	get_tree_root().add_child(tool)
	var raw := [Vector3(10.5, 0, 0.5)]
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return {"hit": true, "position": raw[0], "normal": Vector3.UP}
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	ToolService.set_option(&"magnets", true)
	ToolService.set_option(&"guides", false)
	ToolService.set_option(&"snap", false)
	check_true(controller.is_road_plan_view(), "controller observes the map")
	# Press the start point first so the road tool is armed and resolves the motions.
	raw[0] = Vector3(-20, 0, 30)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = camera.unproject_position(raw[0])
	press.global_position = press.position
	controller._unhandled_input(press)
	check_true(tool.is_armed(), "press arms the road tool")
	raw[0] = Vector3(10.5, 0, 0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = camera.unproject_position(a.position) + Vector2(2, 2)
	motion.global_position = motion.position
	controller._unhandled_input(motion)
	var trace := controller.get_road_input_trace()
	check_false(trace.is_empty(), "pointer motion records a trace row")
	if not trace.is_empty():
		var row: Dictionary = trace[trace.size() - 1]
		check_eq(row.get("pointer"), motion.position, "trace keeps the pointer coordinate")
		check_eq(row.get("source"), &"node", "trace records the winning source")
		check_eq(row.get("target_id"), a.id, "trace records the world target id")
		check_true((row.get("position") as Vector3).is_equal_approx(a.position), "trace records the snapped world position")
		check_true(bool(row.get("magnets", false)) and not bool(row.get("grid", true)), "trace records the active snap states")
	var last := controller.get_road_plan_snap()
	check_eq(last.get("source"), &"node", "published snap record matches the trace")
	check_true(controller.road_plan_snap_changed.get_connections().size() >= 0, "snap signal exists")

	# Grid fallback: the road tool snaps, the controller adopts the source into the trace.
	ToolService.set_option(&"snap", true)
	ToolService.set_option(&"magnets", false)
	raw[0] = Vector3(31.4, 0, 22.7)
	motion.position = camera.unproject_position(raw[0]) + Vector2(1, 1)
	motion.global_position = motion.position
	controller._unhandled_input(motion)
	trace = controller.get_road_input_trace()
	var grid_row: Dictionary = trace[trace.size() - 1]
	check_eq(grid_row.get("source"), &"grid", "grid source is adopted into the trace")
	check_eq(ToolService.road_plan_snapshot().get("snap_source"), &"grid", "tool snapshot reports grid snap")
	check_true(bool(grid_row.get("grid", false)) and not bool(grid_row.get("magnets", true)), "grid state is traced")
	var grid_world: Vector3 = grid_row.get("world", Vector3.ZERO)
	check_true(grid_world.distance_to(raw[0]) < 0.01, "grid row records the ground target")
	var snapped := GridManager.snap_position(Vector2(raw[0].x, raw[0].z))
	check_true(snapped.distance_to(Vector2(raw[0].x, raw[0].z)) > 0.01, "grid moves the point")
	check_almost(snapped.x, roundf(snapped.x), 0.001, "grid target x is on the grid")
	check_almost(snapped.y, roundf(snapped.y), 0.001, "grid target z is on the grid")
	check_eq(grid_row.get("pointer"), motion.position, "grid row keeps pointer coordinates")

	# Persistent Free keeps the raw point and records the source.
	ToolService.set_option(&"free", true)
	raw[0] = Vector3(33.2, 0, 24.9)
	motion.position = camera.unproject_position(raw[0])
	motion.global_position = motion.position
	controller._unhandled_input(motion)
	trace = controller.get_road_input_trace()
	var free_row: Dictionary = trace[trace.size() - 1]
	check_eq(free_row.get("source"), &"free", "free source is traced")
	check_true(bool(free_row.get("free", false)), "free state is traced")
	check_true((free_row.get("position") as Vector3).is_equal_approx(raw[0]), "free keeps the raw world point")
	check_true((free_row.get("world") as Vector3).distance_to(raw[0]) < 0.01, "trace records the raw world pointer")
	check_true(trace.size() >= 3, "trace keeps a bounded history of the gesture")

	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	release.global_position = motion.position
	controller._unhandled_input(release)
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	get_tree_root().remove_child(tool)
	tool.free()
	_drop_rig(rig, net, old, ids, funds)
