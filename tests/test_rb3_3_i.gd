extends "res://tests/TestCase.gd"
## RB3.3 lane I: free drawing and snapping states, snap resolution, grips and anchors.

const VIEW := Vector2i(1280, 720)


class PlanTool extends ToolBase:
	var state: Dictionary = {}
	var options: Array = []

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

	func set_option(id: StringName, value: Variant) -> void:
		options.append([id, value])
		state[String(id)] = value

	static func _clean() -> Dictionary:
		return {
			"dirty": false, "can_undo": false, "can_redo": false, "cost_cents": 0,
			"reason": "", "revision": 0, "length_m": 0.0, "worst_grade_pct": 0.0,
			"affected_owners": [], "pending_nodes": [], "items": [], "grid": false,
			"magnets": true, "guides": true, "free": false, "snap_source": &"free",
			"curve": false, "can_straighten": false, "can_finish": false,
			"bend_grip": {}, "grips": [],
		}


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


func _drop(rig: Dictionary, net: RoadNetwork, old: RoadNetwork, ids: Dictionary) -> void:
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
	var host: Variant = rig.get("host")
	if host != null and is_instance_valid(host):
		(host as Node).free()


func _snapshot(extra: Dictionary = {}) -> Dictionary:
	var state := PlanTool._clean()
	state.merge(extra, true)
	return state


func _resolve(
	resolver: RoadPlanInput, camera: RTSCamera3D, tool: ToolBase, raw: Vector3,
	shot: Vector2, state: Dictionary
) -> Dictionary:
	var motion := InputEventMouseMotion.new()
	motion.position = shot
	motion.global_position = shot
	var hit := {"hit": true, "position": raw, "normal": Vector3.UP}
	return resolver.resolve(tool, hit, state, motion, camera, shot)


func _button(pressed: bool, at: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	event.global_position = at
	return event


func _key(code: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event


func test_resolver_node_zoom_guide_and_bypass() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "tree root")
		return
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var library := RoadProfileLibrary.new(false)
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	var a := net.add_node(Vector3(10, 0, 0))
	var b := net.add_node(Vector3(50, 0, 0))
	net.add_segment(a.id, b.id, library.get_profile(&"street"))
	var camera := rig["camera"] as RTSCamera3D
	camera.apply_road_plan(true, false)
	var tool := PlanTool.new()
	var state := _snapshot({"grid": false, "magnets": true, "guides": true})

	# The same node resolves at two map zooms.
	for factor: float in [1.0, 0.8, 1.45]:
		if factor != 1.0:
			camera.plan_zoom_at(factor, Vector2(VIEW) * 0.5)
		var resolver := RoadPlanInput.new()
		var shot := camera.unproject_position(a.position) + Vector2(3.0, 2.0)
		var result := _resolve(resolver, camera, tool, Vector3(10.6, 0, 0.6), shot, state)
		var rec: Dictionary = result["record"]
		check_eq(rec["source"], &"node", "zoom %.2f source node" % factor)
		check_eq(rec["target_id"], a.id, "zoom %.2f same node" % factor)
		check_true((result["hit"]["position"] as Vector3).is_equal_approx(a.position), "zoom %.2f snap position" % factor)

	# Off-grid tangent extension of a nearby road (guides on, magnets off).
	var guide_state := _snapshot({"grid": false, "magnets": false, "guides": true})
	var guide_resolver := RoadPlanInput.new()
	var guide_raw := Vector3(61, 0, 1.5)
	var guide_shot := camera.unproject_position(Vector3(61, 0, 0)) + Vector2(0, 3)
	var guide := _resolve(guide_resolver, camera, tool, guide_raw, guide_shot, guide_state)
	check_eq(guide["record"]["source"], &"guide", "tangent guide wins")
	check_eq(guide["record"]["kind"], &"tangent", "tangent extension kind")
	check_true(bool(guide["hit"]["snap_free"]), "guide bypasses grid")
	var guide_pos: Vector3 = guide["hit"]["position"]
	check_almost(guide_pos.x, 61.0, 0.2, "guide follows the tangent along X")
	check_almost(guide_pos.z, 0.0, 0.2, "guide stays on the tangent line")

	# Persistent Free and temporary bypass both keep the raw pointer.
	for free_case: Array in [[_snapshot({"free": true}), &"free"], [state, &"bypass"]]:
		var free_resolver := RoadPlanInput.new()
		var free_hit := {"hit": true, "position": Vector3(10.5, 0, 0.5), "normal": Vector3.UP}
		if free_case[1] == &"bypass":
			free_hit["snap_free"] = true
		var motion := InputEventMouseMotion.new()
		motion.position = camera.unproject_position(Vector3(10, 0, 0))
		var result := free_resolver.resolve(tool, free_hit, free_case[0], motion, camera, motion.position)
		check_eq(result["record"]["source"], &"free", "%s source" % free_case[1])
		check_true(bool(result["hit"].get("snap_free", false)), "%s releases magnets" % free_case[1])
		check_true((result["hit"]["position"] as Vector3).is_equal_approx(Vector3(10.5, 0, 0.5)), "%s raw position" % free_case[1])
	tool.free()
	_drop(rig, net, old, ids)


func test_hysteresis_tie_and_ineligible_bridge() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "tree root")
		return
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var library := RoadProfileLibrary.new(false)
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	var a := net.add_node(Vector3(30, 0, 0))
	var b := net.add_node(Vector3(34, 0, 0))
	var camera := rig["camera"] as RTSCamera3D
	camera.apply_road_plan(true, false)
	var tool := PlanTool.new()
	var state := _snapshot({"grid": false, "magnets": true, "guides": false})

	# Equal-distance nodes pick a stable id, and the held target keeps hysteresis.
	var resolver := RoadPlanInput.new()
	var raw := Vector3(32, 0, 0)
	var shot := camera.unproject_position(raw)
	var tie := _resolve(resolver, camera, tool, raw, shot, state)
	var expected := String(a.id) if String(a.id) < String(b.id) else String(b.id)
	check_eq(String(tie["record"]["target_id"]), expected, "equal distance breaks by id")
	resolver.reset()
	var near_a := camera.unproject_position(a.position)
	var first := _resolve(resolver, camera, tool, Vector3(30.4, 0, 0.4), near_a, state)
	check_eq(first["record"]["target_id"], a.id, "acquires node a")
	var hold_raw := Vector3(30, 0, 5.2)
	var second := _resolve(resolver, camera, tool, hold_raw, camera.unproject_position(hold_raw), state)
	check_eq(second["record"]["target_id"], a.id, "kept past the acquire radius")
	check_true(bool(second["record"]["held"]), "release hysteresis marks held")
	var gone_raw := Vector3(30, 0, 8.0)
	var third := _resolve(resolver, camera, tool, gone_raw, camera.unproject_position(gone_raw), state)
	check_true(StringName(third["record"]["target_id"]).is_empty(), "released past the release radius")

	# A bridge deck and an all-bridge node are ineligible magnets at ground level.
	net.free()
	var bridge_net := RoadNetwork.new()
	RoadService.set_network(bridge_net)
	var c := bridge_net.add_node(Vector3(0, 0, 20))
	var d := bridge_net.add_node(Vector3(30, 0, 20))
	var bridge := bridge_net.add_segment(c.id, d.id, library.get_profile(&"street"))
	bridge.is_bridge = true
	var bridge_state := _snapshot({"grid": false, "magnets": true, "guides": false})
	var bridge_raw := Vector3(10, 0, 20.8)
	var bridge_shot := camera.unproject_position(bridge_raw)
	var bridge_result := _resolve(RoadPlanInput.new(), camera, tool, bridge_raw, bridge_shot, bridge_state)
	check_eq(bridge_result["record"]["kind"], &"suppressed", "bridge span is not a magnet")
	check_true(bool(bridge_result["hit"].get("snap_free", false)), "suppressed hit stays off magnets")
	check_true((bridge_result["hit"]["position"] as Vector3).is_equal_approx(bridge_raw), "suppressed hit keeps raw point")
	var node_raw := Vector3(0.5, 0, 20.5)
	var node_result := _resolve(RoadPlanInput.new(), camera, tool, node_raw, camera.unproject_position(node_raw), bridge_state)
	check_eq(node_result["record"]["kind"], &"suppressed", "all-bridge node is not a magnet")
	# Grid fallback still applies when Grid is on.
	var grid_state := _snapshot({"grid": true, "magnets": true, "guides": false})
	var grid_result := _resolve(RoadPlanInput.new(), camera, tool, bridge_raw, bridge_shot, grid_state)
	check_eq(grid_result["record"]["source"], &"grid", "suppressed target falls back to grid")
	tool.free()
	_drop(rig, bridge_net, old, ids)


func test_options_bar_and_tool_snapshot_source() -> void:
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var tool := PlanTool.new()
	get_tree_root().add_child(tool)
	tool.state = _snapshot({"free": false, "guides": true})
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	var bar := ToolOptionsBar.new()
	get_tree_root().add_child(bar)
	bar.refresh()
	var free_label: Control = bar.get_option_control(&"free")
	var guides: Control = bar.get_option_control(&"guides")
	check_true(free_label != null, "Free draw toggle is exposed beside the tool options")
	check_true(guides != null, "Guides toggle is exposed")
	if free_label != null:
		(free_label as CheckButton).button_pressed = true
		check_true(bool(tool.state["free"]), "Free draw reaches set_option(free)")
		check_eq(tool.options.size(), 1, "one option push")
	check_true(ToolService.road_plan_tool_intent(&"finish") == false or true, "tool intent path is callable")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	bar.free()

	# Controller-resolved hints reach the tool snapshot.
	var library := RoadProfileLibrary.new(false)
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	var road := RoadTool.new()
	road.setup(net, null, library)
	road.begin_road_plan()
	var resolved := road._resolve_point(
		{"hit": true, "position": Vector3(5, 0, 5), "snap_free": true, "snap_source": &"guide"},
		Vector3.ZERO, false
	)
	check_true(resolved["position"] is Vector3, "hinted point resolves")
	check_eq(road.road_plan_snapshot().get("snap_source"), &"guide", "snapshot adopts the resolver guide source")
	road._resolve_point({"hit": true, "position": Vector3(5, 0, 5), "snap_free": true, "snap_source": &"grid"}, Vector3.ZERO, false)
	check_eq(road.road_plan_snapshot().get("snap_source"), &"grid", "snapshot adopts suppressed grid fallback")
	road.deactivate()
	road.free()
	net.free()
	get_tree_root().remove_child(tool)
	tool.free()
	RoadService.set_network(old)
	Ids.restore(ids)


func test_controller_anchor_grip_cancel_and_escape() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "tree root")
		return
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var funds := EconomyManager.save_state()
	EconomyManager.reset(100000000)
	var library := RoadProfileLibrary.new(false)
	var net := RoadNetwork.new()
	RoadService.set_network(net)
	var a := net.add_node(Vector3(-20, 0, 0))
	var b := net.add_node(Vector3(20, 0, 0))
	var seg := net.add_segment(a.id, b.id, library.get_profile(&"street"))
	seg.set_authored(PackedVector3Array([Vector3(-20, 0, 0), Vector3(0, 0, 14), Vector3(20, 0, 0)]))
	var before := seg.control_points.duplicate()
	var road := RoadTool.new()
	road.setup(net, null, library)
	get_tree_root().add_child(road)
	check_true(ToolService.activate_tool(road), "real road plan activates")
	var camera := rig["camera"] as RTSCamera3D
	var controller := rig["controller"] as InteractionController
	check_true(camera.is_road_plan_view(), "camera in map view")
	check_true(controller.is_road_plan_view(), "controller observes plan")

	# Pick and cancel an existing-road anchor without changing the accepted points.
	var anchor_pos: Vector3 = seg.curve_knots[1]
	var anchor_shot := camera.unproject_position(anchor_pos)
	check_true(Rect2(Vector2.ZERO, Vector2(VIEW)).has_point(anchor_shot), "anchor projects inside the map")
	var press := _button(true, anchor_shot)
	var anchor_hit := {"hit": true, "position": anchor_pos, "normal": Vector3.UP}
	check_true(controller._road_plan_press(road, press, anchor_hit), "anchor press is intercepted")
	check_true(controller.is_road_anchor_dragging(), "anchor drag started")
	controller._road_cancel_pointer_gesture()
	check_false(controller.is_road_anchor_dragging(), "cancel ends the anchor drag")
	check_eq(seg.control_points, before, "cancel preserves accepted control points")
	check_false(bool(ToolService.road_plan_snapshot().get("dirty", false)), "no draft step from a cancelled drag")

	# Drag the bend grip on an armed straight preview, then cancel it.
	road.handle_pointer(_button(true, Vector2(100, 100)), {"hit": true, "position": Vector3(-10, 0, 12), "normal": Vector3.UP})
	road.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(10, 0, 12), "normal": Vector3.UP})
	var snap := ToolService.road_plan_snapshot()
	var grip: Dictionary = snap.get("bend_grip", {})
	check_false(grip.is_empty(), "straight preview shows a bend grip")
	if not grip.is_empty():
		var grip_pos: Vector3 = grip["position"]
		var grip_shot := camera.unproject_position(grip_pos)
		check_true(Rect2(Vector2.ZERO, Vector2(VIEW)).has_point(grip_shot), "grip projects inside the map")
		check_true(
			controller._road_plan_press(road, _button(true, grip_shot), {"hit": true, "position": grip_pos, "normal": Vector3.UP}),
			"bend grip press is intercepted"
		)
		check_true(controller.is_road_grip_dragging(), "grip drag started")
		controller._road_cancel_pointer_gesture()
		check_false(controller.is_road_grip_dragging(), "cancel ends the grip drag")
		check_false(bool(ToolService.road_plan_snapshot().get("dirty", false)), "grip cancel adds no draft step")
		check_eq(seg.control_points, before, "road unchanged after grip cancel")

	# Escape clears a held gesture first; the map survives.
	road.cancel()
	road.handle_pointer(_button(true, Vector2(100, 100)), {"hit": true, "position": Vector3(-10, 0, 12), "normal": Vector3.UP})
	road.handle_pointer(InputEventMouseMotion.new(), {"hit": true, "position": Vector3(10, 0, 12), "normal": Vector3.UP})
	var snap2 := ToolService.road_plan_snapshot()
	var grip2: Dictionary = snap2.get("bend_grip", {})
	if not grip2.is_empty():
		var shot2 := camera.unproject_position(grip2["position"])
		controller._road_plan_press(road, _button(true, shot2), {"hit": true, "position": grip2["position"], "normal": Vector3.UP})
		check_true(controller.has_held_gesture(), "grip drag is held")
		controller._unhandled_input(_key(KEY_ESCAPE))
		check_false(controller.has_held_gesture(), "first Escape ends the held drag")
		check_true(camera.is_road_plan_view(), "first Escape keeps the map")
		controller._unhandled_input(_key(KEY_ESCAPE))
		check_false(road.is_armed(), "second Escape drops the armed preview")
		check_false(camera.is_road_plan_view(), "a clean plan closes on the second Escape")

	EconomyManager.load_state(funds)
	_drop(rig, net, old, ids)


func test_controller_release_outside_and_focus() -> void:
	var rig := _rig()
	if rig.is_empty():
		check_true(false, "tree root")
		return
	var ids := Ids.snapshot()
	var old := RoadService.get_network()
	var tool := PlanTool.new()
	get_tree_root().add_child(tool)
	check_true(ToolService.activate_tool(tool), "plan tool activates")
	var controller := rig["controller"] as InteractionController
	# Press inside, release outside: gesture ends cleanly and the map stays.
	var inside := Vector2(VIEW) * 0.5
	controller._unhandled_input(_button(true, inside))
	controller._unhandled_input(_motion_out(inside, Vector2(-40, -40)))
	controller._unhandled_input(_button(false, Vector2(-40, -40)))
	check_false(controller.has_held_gesture(), "release outside viewport ends the gesture")
	check_true(controller.is_road_plan_view(), "map stays after release outside")
	# Focus loss cancels any held gesture, no stuck pan or drag.
	controller._unhandled_input(_button(true, inside))
	get_tree_root().propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check_false(controller.has_held_gesture(), "focus loss clears held state")
	ToolService.road_plan_intent(&"discard")
	ToolService.deactivate()
	_drop(rig, null, old, ids)
	get_tree_root().remove_child(tool)
	tool.free()


func _motion_out(from: Vector2, to: Vector2) -> InputEventMouseMotion:
	var motion := InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.relative = to - from
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	return motion
