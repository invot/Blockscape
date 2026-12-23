extends "res://tests/TestCase.gd"
## BM3.2: snapping in screen pixels with Shift release, handles before faces, picking by
## what is drawn, group selection, Ctrl-drag copies, and three tool repairs.

const VIEW := Vector2i(1280, 720)


class Placer extends Node:
	var registry: BuildingRegistry = null
	var tool: PlaceBuildingTool = null

	func activate_place_tool(blueprint: BuildingBlueprint) -> bool:
		drop()
		tool = PlaceBuildingTool.new(blueprint, registry)
		add_child(tool)
		return ToolService.activate_tool(tool)

	func drop() -> void:
		if tool != null:
			if ToolService.get_active_tool() == tool:
				ToolService.deactivate()
			tool.free()
			tool = null


var _rich := false


func _rig(elevation: float = 60.0) -> Dictionary:
	ToolService.deactivate()
	SelectionService.clear_selection()
	CommandStack.clear()
	GridManager.reset()
	_rich = EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = false
	EconomyManager.reset()
	var host := SubViewportContainer.new()
	host.stretch = true
	host.size = Vector2(VIEW)
	get_tree_root().add_child(host)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	host.add_child(viewport)
	var camera := RTSCamera3D.new()
	camera.fov = 65.0
	camera.edge_pan_enabled = false
	viewport.add_child(camera)
	camera.current = true
	camera.set_view(Vector3.ZERO, 0.0, 55.0, elevation)
	var ghost := GhostPreview.new()
	viewport.add_child(ghost)
	var field := PropField.new()
	viewport.add_child(field)
	field.setup(field)
	var controller := InteractionController.new()
	controller.ghost = ghost
	controller.prop_field = field
	viewport.add_child(controller)
	var previous := ServiceLocator.get_service(&"buildings")
	var registry := BuildingRegistry.new()
	registry.setup()
	return {"host": host, "camera": camera, "controller": controller, "field": field,
		"registry": registry, "previous": previous, "ghost": ghost}


func _drop(rig: Dictionary) -> void:
	ToolService.deactivate()
	SelectionService.clear_selection()
	CommandStack.clear()
	GridManager.reset()
	EconomyManager.is_infinite_funds = _rich
	EconomyManager.reset()
	var registry: BuildingRegistry = rig["registry"]
	registry.shutdown()
	registry.free()
	if rig["previous"] != null:
		ServiceLocator.register(&"buildings", rig["previous"])
	(rig["host"] as Node).free()


func _at(rig: Dictionary, x: float, z: float, y: float = NAN) -> Vector2:
	var height := TerrainService.get_height_at(x, z) if is_nan(y) else y
	return (rig["camera"] as Camera3D).unproject_position(Vector3(x, height, z))


func _button(pressed: bool, at: Vector2, shift: bool = false, ctrl: bool = false) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	event.global_position = at
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	return event


func _motion(at: Vector2, shift: bool = false, ctrl: bool = false) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	return event


func _send(rig: Dictionary, event: InputEvent) -> void:
	(rig["controller"] as InteractionController)._unhandled_input(event)


func _click(rig: Dictionary, at: Vector2, shift: bool = false, ctrl: bool = false) -> void:
	_send(rig, _button(true, at, shift, ctrl))
	_send(rig, _button(false, at, shift, ctrl))


func _drag(rig: Dictionary, from: Vector2, to: Vector2, shift: bool = false, ctrl: bool = false) -> void:
	_send(rig, _button(true, from, shift, ctrl))
	_send(rig, _motion(from.lerp(to, 0.5), shift, ctrl))
	_send(rig, _motion(to, shift, ctrl))
	_send(rig, _button(false, to, shift, ctrl))


func _prop(rig: Dictionary, id: StringName, x: float, z: float, entry: StringName = &"bench") -> void:
	check_true((rig["field"] as PropField).add_prop({
		"id": id, "entry_id": entry, "rotation_deg": 0.0, "parcel_id": &"",
		"position": Vector3(x, TerrainService.get_height_at(x, z), z),
	}), "prop %s placed" % id)


func _house(rig: Dictionary, id: StringName, x: float, z: float, floors: int) -> BuildingInstance:
	var house := BuildingInstance.new()
	house.id = id
	house.blueprint = BuildingBlueprint.new()
	house.blueprint.id = StringName("design_%s" % id)
	house.blueprint_id = house.blueprint.id
	house.blueprint.name = "Test house"
	for i in floors:
		var storey := FloorData.new()
		storey.rect_walls(Rect2(0, 0, 10, 8))
		house.blueprint.floors.append(storey)
	house.transform.origin = Vector3(x, TerrainService.get_height_at(x, z), z)
	check_true((rig["registry"] as BuildingRegistry).add(house), "house %s stands" % id)
	return house


func _guide(at: float) -> Dictionary:
	return {"at": at}


func _hit(x: float, z: float, free: bool = false) -> Dictionary:
	var out := {"hit": true, "position": Vector3(x, 0, z)}
	if free:
		out["snap_free"] = true
	return out


# --- thresholds --------------------------------------------------------------

func test_a_guide_pulls_holds_and_lets_go_at_every_zoom() -> void:
	for px: float in [0.02, 0.1]:
		var snap := ScreenSnap.new()
		var guides: Array[Dictionary] = [_guide(10.0)]
		var seen: Array[StringName] = []
		for away: float in [9.0, 7.0, 13.0, 15.0, 13.0]:
			snap.update(Vector2.ZERO, false)
			seen.append(snap.solve(&"x", 10.0 + away * px, guides, px)["source"])
		check_eq(seen, [&"free", &"guide", &"guide", &"free", &"free"] as Array[StringName],
			"9 px free, 7 caught, 13 held, 15 let go, 13 not caught again (%.2f m/px)" % px)
	var far := ScreenSnap.new()
	check_eq(far.solve(&"x", 12.0, [_guide(10.0)], 1.0)["source"], &"free",
		"zoomed far out, a guide two metres off does not pull")


func test_two_adjacent_guides_are_both_reachable_and_do_not_flicker() -> void:
	for gap: float in [0.05, 0.2, 0.6]:
		var snap := ScreenSnap.new()
		var px := 0.05
		var guides: Array[Dictionary] = [_guide(0.0), _guide(gap)]
		check_almost(float(snap.solve(&"x", -0.1, guides, px)["value"]), 0.0, 0.0001, "the first guide")
		check_almost(float(snap.solve(&"x", gap * 0.55, guides, px)["value"]), 0.0, 0.0001,
			"just past the middle the first still holds (gap %.2f)" % gap)
		check_almost(float(snap.solve(&"x", gap, guides, px)["value"]), gap, 0.0001,
			"on the second guide the second holds (gap %.2f)" % gap)
		check_almost(float(snap.solve(&"x", gap * 0.45, guides, px)["value"]), gap, 0.0001,
			"and it holds on the way back (gap %.2f)" % gap)


func test_letting_go_of_shift_moves_nothing_and_a_gap_survives() -> void:
	var snap := ScreenSnap.new()
	var px := 0.05
	var guides: Array[Dictionary] = [_guide(5.0)]
	snap.update(Vector2(100, 100), true)
	check_almost(float(snap.solve(&"x", 5.3, guides, px, 1.0)["value"]), 5.3, 0.0001, "Shift leaves a 0.3 m gap")
	snap.solve(&"z", 2.0, [], px, 1.0)
	snap.update(Vector2(100, 100), false)
	check_almost(float(snap.solve(&"x", 5.3, guides, px, 1.0)["value"]), 5.3, 0.0001, "Shift up: same place")
	check_true(snap.is_free(), "the pointer has not moved")
	# 60 px along z only: the gap in x stays, z snaps again.
	snap.update(Vector2(100, 160), false)
	check_false(snap.is_free(), "the pointer moved on")
	check_almost(float(snap.solve(&"x", 5.3, guides, px, 1.0)["value"]), 5.3, 0.0001, "the gap survives a slide along z")
	check_almost(float(snap.solve(&"z", 5.2, [], px, 1.0)["value"]), 5.0, 0.0001, "z is on the grid again")
	check_almost(float(snap.solve(&"x", 7.9, guides, px, 1.0)["value"]), 8.0, 0.0001, "x too, once it is carried on")
	snap.free_step = 0.25
	snap.update(Vector2.ZERO, true)
	check_almost(float(snap.solve(&"x", 5.3, guides, px, 1.0)["value"]), 5.25, 0.0001, "a freed builder value keeps its lattice")


func test_the_grid_does_not_flicker_between_two_cells() -> void:
	var snap := ScreenSnap.new()
	check_almost(float(snap.solve(&"x", 0.45, [], 0.02, 1.0)["value"]), 0.0, 0.0001, "first cell")
	check_almost(float(snap.solve(&"x", 0.55, [], 0.02, 1.0)["value"]), 0.0, 0.0001, "just past the middle")
	check_almost(float(snap.solve(&"x", 0.65, [], 0.02, 1.0)["value"]), 1.0, 0.0001, "clearly past it")
	check_almost(float(snap.solve(&"x", 0.45, [], 0.02, 1.0)["value"]), 1.0, 0.0001, "and back the same way")


func test_a_rectangle_lines_up_with_neighbours_and_shows_the_line() -> void:
	var snap := ScreenSnap.new()
	var others: Array[Rect2] = [Rect2(0, 0, 6, 4)]
	var out := snap.solve_rect(Rect2(6.2, 20.0, 4, 4), others, Vector2(0.05, 0.05))
	check_almost((out["rect"] as Rect2).position.x, 6.0, 0.0001, "the left edge meets the right edge")
	check_almost((out["rect"] as Rect2).position.y, 20.0, 0.0001, "z has no neighbour in reach")
	var lines: Array[PackedVector2Array] = out["guides"]
	check_eq(lines.size(), 1, "one guide")
	if lines.size() == 1:
		check_almost(lines[0][0].x, 6.0, 0.0001, "drawn on the shared edge")
		check_true(lines[0][0].y < 0.0 and lines[0][1].y > 24.0, "past both rectangles")


# --- handles -----------------------------------------------------------------

func _handle(key: StringName, x: float, y: float, depth: float = 10.0, hidden: bool = false) -> Dictionary:
	return {"key": key, "screen": Vector2(x, y), "depth": depth, "hidden": hidden}


func test_visible_handles_beat_faces_and_hidden_ones_do_not() -> void:
	var handles: Array[Dictionary] = [_handle(&"front", 200, 200), _handle(&"rear", 200, 100, 20.0, true)]
	check_eq(HandlePick.pick(Vector2(210, 205), handles, true), 0, "a visible handle over a face")
	check_eq(HandlePick.pick(Vector2(200, 100), handles, true), -1, "the rear handle does not steal the wall in front")
	check_eq(HandlePick.pick(Vector2(203, 100), handles, false), 1, "with no face there it can be grabbed")
	check_eq(HandlePick.pick(Vector2(222, 200), handles, true), -1, "22 px is out of reach")
	check_eq(HandlePick.pick(Vector2(222, 200), handles, true, &"front"), 0, "unless it was hovered already")
	var stacked: Array[Dictionary] = [_handle(&"far", 200, 200, 30.0), _handle(&"near", 201, 200, 12.0)]
	check_eq(HandlePick.pick(Vector2(199, 200), stacked, true), 1, "overlapping handles: the nearer to the camera")


func test_a_zoomed_out_building_keeps_a_body_to_grab() -> void:
	var handles: Array[Dictionary] = [
		_handle(&"n", 100, 85), _handle(&"e", 115, 100), _handle(&"s", 100, 115), _handle(&"w", 85, 100),
	]
	check_eq(HandlePick.pick(Vector2(100, 100), handles, true), -1, "the middle is the body")
	check_eq(HandlePick.pick(Vector2(112, 101), handles, true), 1, "the handle itself still answers")


func test_a_handle_behind_a_volume_is_hidden() -> void:
	var boxes: Array[AABB] = [AABB(Vector3.ZERO, Vector3(10, 6, 10))]
	var eye := Vector3(5, 12, 30)
	check_true(HandlePick.is_hidden(eye, Vector3(5, 1.5, -0.45), boxes), "the rear handle")
	check_false(HandlePick.is_hidden(eye, Vector3(5, 1.5, 10.45), boxes), "the front handle")
	check_false(HandlePick.is_hidden(eye, Vector3(5, 6, 10), boxes), "one resting on the edge")


# --- picking -----------------------------------------------------------------

func test_a_tower_is_picked_by_its_wall_and_not_the_house_behind() -> void:
	var rig := _rig()
	var tower := _house(rig, &"tower", 0, 0, 8)
	var behind := _house(rig, &"behind", 0, -16, 1)
	var controller: InteractionController = rig["controller"]
	var base := tower.transform.origin.y
	var wall := _at(rig, 0, 4, base + 18.0)
	var ground := controller._ground_hit(wall)
	check_ne((rig["registry"] as BuildingRegistry).query_at(
		Vector2((ground["position"] as Vector3).x, (ground["position"] as Vector3).z)), tower,
		"the ground behind that wall is not the tower")
	check_eq(controller.pick(ground), tower, "the wall is")
	check_eq(controller.pick(controller._ground_hit(_at(rig, 0, 0, base + tower.blueprint.total_height()))),
		tower, "and so is the roof")
	check_eq(controller.pick(controller._ground_hit(_at(rig, 9, 4))), null, "bare ground beside it is not")
	_send(rig, _button(true, wall))
	check_eq(SelectionService.get_selected(), tower, "a click selects what was clicked")
	_send(rig, _button(false, wall))
	check_eq(controller.pick({"hit": true, "position": behind.transform.origin}), behind,
		"a bare ground hit still picks by the ground")
	_drop(rig)


func test_a_small_prop_is_picked_from_high_up_and_its_hover_holds() -> void:
	var rig := _rig(300.0)
	_prop(rig, &"bin", 0, 0, &"bin")
	var controller: InteractionController = rig["controller"]
	var px := controller._metres_per_pixel(Vector3.ZERO).x
	check_true(px > 0.2, "far away: %.2f m per pixel" % px)
	var beside := _at(rig, 0, 0) + Vector2(5, 0)
	check_true((rig["field"] as PropField).query_at(Vector2(5 * px, 0)) == null, "the ground pick misses it")
	var picked := controller.pick(controller._ground_hit(beside)) as PropHandle
	check_true(picked != null and picked.id == &"bin", "5 px beside it still picks it")
	check_true(controller.pick(controller._ground_hit(_at(rig, 0, 0) + Vector2(40, 0))) == null, "40 px does not")
	controller._set_hover(picked)
	var before := SelectionService.get_hovered()
	controller._set_hover(controller.pick(controller._ground_hit(beside)))
	check_eq(SelectionService.get_hovered(), before, "the same prop is not a new hover")
	_drop(rig)


# --- group -------------------------------------------------------------------

func test_shift_click_and_shift_drag_build_a_group_and_del_is_one_step() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var field: PropField = rig["field"]
	var house := _house(rig, &"house", -12, 0, 1)
	_prop(rig, &"a", 4, 0)
	_prop(rig, &"b", 8, 0)
	_prop(rig, &"c", 8, 4)
	var counts: Array[int] = []
	controller.group_changed.connect(func(count: int) -> void: counts.append(count))
	_click(rig, _at(rig, 4, 0))
	check_eq(controller.get_group().size(), 0, "one thing is no group")
	_click(rig, _at(rig, 8, 0), true)
	check_eq(controller.get_group().size(), 2, "the selected one joins the clicked one")
	check_eq((SelectionService.get_selected() as PropHandle).id, &"b", "the last pick is the selection")
	_click(rig, _at(rig, 8, 0), true)
	check_eq(controller.get_group().size(), 0, "Shift-click again takes it out")
	var focus := (rig["camera"] as RTSCamera3D).global_position
	_drag(rig, _at(rig, -20, -12), _at(rig, 12, 10), true)
	check_eq(controller.get_group().size(), 4, "a Shift-drag picks everything inside")
	check_eq((rig["camera"] as RTSCamera3D).global_position, focus, "and does not pan")
	check_eq(counts, [2, 0, 4] as Array[int], "each change is told once")
	var answer := func(action: StringName, target: Object) -> void:
		if action == &"demolish" and target is PropHandle:
			CommandStack.commit(RemovePropCommand.new(field, target as PropHandle))
		elif action == &"demolish" and target is BuildingInstance:
			CommandStack.commit(DemolishBuildingCommand.new(rig["registry"], target as BuildingInstance))
	EventBus.action_requested.connect(answer)
	check_true(controller.request_demolish_selection(), "Del removes the group")
	check_eq(field.get_count(), 0, "props gone")
	check_false((rig["registry"] as BuildingRegistry).has(house.id), "house gone")
	check_eq(CommandStack.get_undo_count(), 1, "one undo entry")
	check_true(CommandStack.undo(), "undo")
	check_eq(field.get_count(), 3, "props back")
	check_true((rig["registry"] as BuildingRegistry).has(house.id), "house back")
	EventBus.action_requested.disconnect(answer)
	_drop(rig)


func test_a_group_that_cannot_go_whole_stays_whole() -> void:
	var rig := _rig()
	var controller: InteractionController = rig["controller"]
	var field: PropField = rig["field"]
	_prop(rig, &"a", 4, 0)
	_house(rig, &"kept", -12, 0, 1)
	var answer := func(action: StringName, target: Object) -> void:
		if action == &"demolish" and target is PropHandle:
			CommandStack.commit(RemovePropCommand.new(field, target as PropHandle))
	EventBus.action_requested.connect(answer)
	_click(rig, _at(rig, 4, 0))
	_click(rig, _at(rig, -12, 0), true)
	check_eq(controller.get_group().size(), 2, "a prop and a house")
	check_false(controller.request_demolish_selection(), "the house's owner refuses")
	check_eq(field.get_count(), 1, "so the prop is back")
	check_eq(CommandStack.get_undo_count(), 0, "with no history")
	_click(rig, _at(rig, 20, 15))
	check_eq(controller.get_group().size(), 0, "a plain click elsewhere ends the group")
	EventBus.action_requested.disconnect(answer)
	_drop(rig)


# --- copies ------------------------------------------------------------------

func test_ctrl_drag_copies_a_group_of_props_as_one_paid_step() -> void:
	var rig := _rig()
	var field: PropField = rig["field"]
	_prop(rig, &"a", 0, 0)
	_prop(rig, &"b", 3, 0)
	_click(rig, _at(rig, 0, 0))
	_click(rig, _at(rig, 3, 0), true)
	var before := EconomyManager.get_balance_cents()
	_drag(rig, _at(rig, 0, 0), _at(rig, 0, 9), false, true)
	check_eq(field.get_count(), 4, "two copies")
	check_eq(EconomyManager.get_balance_cents(), before - 2 * PropCatalog.cost_cents(&"bench"), "both paid")
	check_true(field.query_at(Vector2(0, 9)) != null and field.query_at(Vector2(3, 9)) != null, "same spacing, under the pointer")
	check_eq(CommandStack.get_undo_count(), 1, "one step")
	check_true(CommandStack.undo(), "undo")
	check_eq(field.get_count(), 2, "copies gone")
	check_eq(EconomyManager.get_balance_cents(), before, "exact refund")
	_drop(rig)


func test_a_refused_or_cancelled_copy_leaves_nothing() -> void:
	var rig := _rig()
	var field: PropField = rig["field"]
	var controller: InteractionController = rig["controller"]
	_prop(rig, &"a", 0, 0)
	var before := EconomyManager.get_balance_cents()
	_drag(rig, _at(rig, 0, 0), _at(rig, 0.5, 0), false, true)
	check_eq(field.get_count(), 1, "a copy on top of the original is refused")
	_send(rig, _button(true, _at(rig, 0, 0), false, true))
	_send(rig, _motion(_at(rig, 0, 8), false, true))
	check_true(controller.has_held_gesture(), "the copy is held")
	controller.cancel_gesture(&"focus_lost")
	_send(rig, _button(false, _at(rig, 0, 8), false, true))
	check_eq(field.get_count(), 1, "focus loss drops it")
	check_eq(EconomyManager.get_balance_cents(), before, "free of charge")
	check_eq(CommandStack.get_undo_count(), 0, "no history")
	_click(rig, _at(rig, 0, 0), false, true)
	check_eq((SelectionService.get_selected() as PropHandle).id, &"a", "Ctrl-click without a drag selects")
	_drop(rig)


func test_ctrl_drag_copies_a_building_through_the_placement_tool() -> void:
	var rig := _rig()
	var registry: BuildingRegistry = rig["registry"]
	var house := _house(rig, &"house", 0, 0, 1)
	var previous := ServiceLocator.get_service(&"building_placement")
	var placer := Placer.new()
	placer.registry = registry
	get_tree_root().add_child(placer)
	ServiceLocator.register(&"building_placement", placer)
	_drag(rig, _at(rig, 1, 1), _at(rig, 21, 1), false, true)
	check_eq(registry.get_count(), 2, "a second house")
	for instance in registry.get_all():
		if instance != house:
			check_almost(instance.transform.origin.x, 20.0, 0.6, "moved as far as the pointer")
			check_true(instance.blueprint != house.blueprint, "with its own design")
	check_true(ToolService.get_active_tool() == null, "the placement tool is put away")
	check_eq(CommandStack.get_undo_count(), 1, "one step")
	placer.drop()
	ServiceLocator.unregister(&"building_placement", placer)
	if previous != null:
		ServiceLocator.register(&"building_placement", previous)
	placer.free()
	_drop(rig)


# --- Shift in the tools ------------------------------------------------------

func test_shift_places_a_prop_exactly_and_letting_go_does_not_jump() -> void:
	var rig := _rig()
	var tool := PropTool.new()
	get_tree_root().add_child(tool)
	tool.setup(rig["field"], rig["ghost"], &"bench")
	ToolService.activate_tool(tool)
	var spot := _at(rig, 5.4, 3.4)
	_send(rig, _motion(spot))
	check_almost((tool._preview["position"] as Vector3).x, 5.0, 0.01, "the grid holds it")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	_send(rig, shift)
	check_almost((tool._preview["position"] as Vector3).x, 5.4, 0.05, "Shift frees it before any motion")
	_send(rig, _button(true, spot))
	_send(rig, _button(false, spot))
	check_true((rig["field"] as PropField).get_count() == 1, "placed")
	var placed := (rig["field"] as PropField).get_all()[0]["position"] as Vector3
	check_almost(placed.x, 5.4, 0.05, "where it was shown, with Shift already up")
	_send(rig, _motion(_at(rig, 15.4, 12.4)))
	check_almost((tool._preview["position"] as Vector3).x, 15.0, 0.01, "further on the grid is back")
	ToolService.deactivate()
	tool.free()
	_drop(rig)


func test_repeated_props_line_up_with_a_guide() -> void:
	var rig := _rig()
	_prop(rig, &"a", 5.4, 0)
	var tool := PropTool.new()
	get_tree_root().add_child(tool)
	tool.setup(rig["field"], rig["ghost"], &"bench")
	ToolService.activate_tool(tool)
	_send(rig, _motion(_at(rig, 5.5, 6.0)))
	check_almost((tool._preview["position"] as Vector3).x, 5.4, 0.01, "in line with the bench that stands off the grid")
	var cue: GhostPreview = (rig["controller"] as InteractionController)._cue_ghost
	check_true(cue != null and cue.is_showing(), "and a guide shows it")
	tool.set_option(&"snap", false)
	_send(rig, _motion(_at(rig, 5.5, 6.0)))
	check_almost((tool._preview["position"] as Vector3).x, 5.5, 0.05, "Snap off means no guide either")
	check_false(cue.is_showing(), "nor its line")
	ToolService.deactivate()
	tool.free()
	_drop(rig)


func test_shift_frees_lots_roads_and_buildings() -> void:
	var rig := _rig()
	GridManager.set_snap_increment(5.0)
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var lots := ParcelTool.new()
	get_tree_root().add_child(lots)
	lots.manager = manager
	lots.mode = ParcelTool.Mode.MARQUEE
	var money := EconomyManager.get_balance_cents()
	lots.handle_pointer(_button(true, Vector2.ZERO), _hit(1.3, 1.3, true))
	lots.handle_pointer(_motion(Vector2(200, 200)), _hit(13.7, 12.6, true))
	var shown := lots.get_preview_polygon()
	lots.handle_pointer(_button(false, Vector2(200, 200)), _hit(13.7, 12.6, true))
	check_eq(manager.get_count(), 1, "a lot is drawn")
	if manager.get_count() == 1:
		check_almost(ZoneGeom.area(manager.get_parcels()[0].get_polygon()), ZoneGeom.area(shown), 0.01,
			"off the grid, exactly as previewed")
		check_true(CommandStack.undo(), "undo")
		check_eq(manager.get_count(), 0, "takes the lot away")
		check_eq(EconomyManager.get_balance_cents(), money, "with an exact refund")
	var net := RoadNetwork.new()
	var roads := RoadTool.new()
	get_tree_root().add_child(roads)
	roads.setup(net, null, RoadProfileLibrary.new(false))
	roads.set_option(&"angle_step", 1)
	roads.handle_pointer(_button(true, Vector2.ZERO), _hit(-40.0, 40.0))
	roads.handle_pointer(_motion(Vector2(99, 0)), _hit(-11.3, 47.6))
	check_true(roads._end.distance_to(Vector3(-11.3, 0, 47.6)) > 1.0, "a road snaps to grid and angle")
	roads.handle_pointer(_motion(Vector2(99, 0)), _hit(-11.3, 47.6, true))
	check_almost(Vector2(roads._end.x, roads._end.z).distance_to(Vector2(-11.3, 47.6)), 0.0, 0.01, "Shift frees both")
	roads.cancel()
	var place := PlaceBuildingTool.new(StockBlueprints.default_blueprint(), rig["registry"])
	place.set_option(&"snap_mode", "Snap to grid")
	place.handle_pointer(_motion(Vector2.ZERO), _hit(-61.3, -62.4))
	check_eq(place.placement["anchor"], Vector2(-60, -60), "a building sits on the grid")
	place.handle_pointer(_motion(Vector2.ZERO), _hit(-61.3, -62.4, true))
	check_true((place.placement["anchor"] as Vector2).is_equal_approx(Vector2(-61.3, -62.4)), "and Shift frees it")
	for node: Node in [place, roads, net, lots, manager]:
		node.free()
	_drop(rig)


func test_a_freed_lot_follows_the_pointer_without_a_step() -> void:
	var rig := _rig()
	GridManager.set_snap_increment(5.0)
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	var lot := ZoneParcel.new()
	lot.id = &"moved"
	lot.assign_polygon(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]))
	check_true(manager.insert_parcel_at(0, lot), "a lot")
	var tool := ParcelTool.new()
	get_tree_root().add_child(tool)
	tool.manager = manager
	tool.mode = ParcelTool.Mode.MOVE
	tool.handle_pointer(_button(true, Vector2.ZERO), _hit(4.0, 4.0))
	tool.handle_pointer(_motion(Vector2(50, 0)), _hit(4.5, 4.0, true))
	check_almost(tool.get_preview_polygon()[0].x, 0.5, 0.001, "half a metre of pointer is half a metre of lot")
	tool.cancel()
	tool.free()
	manager.free()
	_drop(rig)


# --- Bulldoze and placement repairs -------------------------------------------

func test_focus_loss_and_esc_put_back_what_a_bulldoze_drag_removed() -> void:
	var rig := _rig()
	var field: PropField = rig["field"]
	var controller: InteractionController = rig["controller"]
	var tool := DemolishTool.new(rig["ghost"])
	get_tree_root().add_child(tool)
	tool.prop_field = field
	tool.prop_picker = Callable(field, &"query_at")
	for reason: StringName in [&"focus_lost", &"escape"]:
		for id: StringName in [&"a", &"b"]:
			if not field.has_prop(id):
				_prop(rig, id, 0 if id == &"a" else 5, 0)
		ToolService.activate_tool(tool)
		var before := EconomyManager.get_balance_cents()
		_send(rig, _button(true, _at(rig, 0, 0)))
		_send(rig, _motion(_at(rig, 5, 0)))
		check_eq(field.get_count(), 0, "the drag removed both")
		controller.cancel_gesture(reason)
		check_eq(field.get_count(), 2, "%s puts them back" % reason)
		check_eq(EconomyManager.get_balance_cents(), before, "with the money")
		check_eq(CommandStack.get_undo_count(), 0, "and no history")
		check_false(CommandStack.is_group_open(), "the group is closed")
		_send(rig, _button(false, _at(rig, 5, 0)))
		check_eq(field.get_count(), 2, "the late release removes nothing")
	_send(rig, _button(true, _at(rig, 0, 0)))
	_send(rig, _button(false, _at(rig, 0, 0)))
	check_eq(field.get_count(), 1, "the next click works")
	check_eq(CommandStack.get_undo_count(), 1, "as one step")
	ToolService.deactivate()
	tool.free()
	_drop(rig)


func test_cancelling_a_turn_restores_the_angle() -> void:
	var rig := _rig()
	var tool := PlaceBuildingTool.new(StockBlueprints.default_blueprint(), rig["registry"])
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	tool.set_option(&"rotation", 15.0)
	var start := tool.rotation_rad
	tool.handle_pointer(_button(true, Vector2.ZERO), _hit(30, 30))
	var turn := _motion(Vector2(100, 0))
	turn.relative = Vector2(100, 0)
	tool.handle_pointer(turn, _hit(30, 30))
	check_true(absf(tool.rotation_rad - start) > 0.1, "the drag turns it")
	tool.cancel()
	check_almost(tool.rotation_rad, start, 0.0001, "cancel turns it back")
	tool.cancel()
	check_almost(tool.rotation_rad, start, 0.0001, "an angle set before stays")
	ToolService.deactivate()
	tool.free()
	_drop(rig)


# --- the panel and the camera -------------------------------------------------

func _push(event: InputEventMouse, mask: int) -> void:
	event.button_mask = mask
	get_tree_root().push_input(event, true)


func test_a_copy_does_not_jump_across_a_panel() -> void:
	var rig := _rig()
	var field: PropField = rig["field"]
	var controller: InteractionController = rig["controller"]
	_prop(rig, &"a", 0, 0)
	var panel := Panel.new()
	panel.position = Vector2(700, 0)
	panel.size = Vector2(200, VIEW.y)
	get_tree_root().add_child(panel)
	var left := MOUSE_BUTTON_MASK_LEFT
	var last := _at(rig, 0, 6)
	check_true(last.x < 700.0, "the last map point is beside the panel")
	_push(_motion(_at(rig, 0, 0), false, true), 0)
	_push(_button(true, _at(rig, 0, 0), false, true), left)
	_push(_motion(_at(rig, 0, 4), false, true), left)
	_push(_motion(last, false, true), left)
	_push(_motion(Vector2(800, 300), false, true), left)
	check_true(controller.has_held_gesture(), "still held over the panel")
	_push(_motion(last, false, true), left)
	_push(_motion(Vector2(800, 500), false, true), left)
	_push(_button(false, Vector2(800, 500), false, true), 0)
	check_false(controller.has_held_gesture(), "the release over the panel ends it")
	check_eq(field.get_count(), 2, "one copy")
	check_true(field.query_at(Vector2(0, 6)) != null, "at the last map point, not under the panel")
	panel.free()
	_drop(rig)


func test_the_camera_orbits_while_a_copy_is_held() -> void:
	var rig := _rig()
	var camera: RTSCamera3D = rig["camera"]
	var field: PropField = rig["field"]
	_prop(rig, &"a", 0, 0)
	var left := MOUSE_BUTTON_MASK_LEFT
	var both := left | MOUSE_BUTTON_MASK_MIDDLE
	_push(_motion(_at(rig, 0, 0), false, true), 0)
	_push(_button(true, _at(rig, 0, 0), false, true), left)
	_push(_motion(_at(rig, 0, 6), false, true), left)
	var middle := _button(true, _at(rig, 0, 6), false, true)
	middle.button_index = MOUSE_BUTTON_MIDDLE
	_push(middle, both)
	check_true(camera.is_capturing(), "the camera took the middle button")
	var yaw := camera.get_yaw_degrees()
	var turn := _motion(_at(rig, 0, 6) + Vector2(80, 0), false, true)
	turn.relative = Vector2(80, 0)
	_push(turn, both)
	camera._process(0.5)
	var after := camera.get_yaw_degrees()
	check_true(absf(after - yaw) > 0.001, "and turns")
	(rig["controller"] as InteractionController).cancel_gesture(&"focus_lost")
	check_eq(field.get_count(), 1, "nothing was placed")
	_drop(rig)


# --- a house and its garage ----------------------------------------------------

const HOME_LOT := &"home"
const FREE_LOT := &"free"


func _part(rig: Dictionary, design: StringName, name: String, at: Vector2) -> Dictionary:
	var blueprint := StockBlueprints.find(design).duplicate_blueprint()
	blueprint.name = name
	return {"kind": &"new", "blueprint": blueprint, "anchor": at, "rotation": 0.0, "snap": false,
		"parcel_id": HOME_LOT, "registry": rig["registry"], "terrain": TerrainService}


func _accept(tool: PlaceBuildingTool) -> void:
	var quote: Dictionary = tool.placement.get("quote", {})
	if not (quote.get("unacknowledged", []) as Array).is_empty():
		check_true(tool.acknowledge_advisories(), "warnings accepted")


func _estate(rig: Dictionary) -> Array[BuildingInstance]:
	var lots := ParcelManager.new()
	get_tree_root().add_child(lots)
	rig["lots"] = lots
	lots.add_community(ZoneGeom.rect_polygon(Rect2(-60, -60, 200, 120)))
	for row: Array in [[HOME_LOT, -30.0], [FREE_LOT, 50.0]]:
		var lot := ZoneParcel.new()
		lot.id = row[0]
		lot.assign_polygon(ZoneGeom.rect_polygon(Rect2(row[1], -30.0, 60.0, 60.0)), 0.0)
		check_true(lots.add_parcel(lot), "lot %s" % lot.id)
	lots.enforce_communities = true
	var request := {"parts": [_part(rig, &"stock_cottage", "House", Vector2(-10, 0)),
		_part(rig, &"stock_cottage", "Garage", Vector2(14, 6))]}
	var quote := BuildingProperty.quote(request)
	request["acknowledged"] = quote["codes"]
	request["acknowledged_revision"] = quote["issue_revision"]
	check_true(CommandStack.commit(BuildingProperty.command(request)), "house and garage: %s" % quote["reason"])
	CommandStack.clear()
	for instance: BuildingInstance in rig["registry"].get_all():
		if instance.primary_id == &"":
			return rig["registry"].get_property(instance.id)
	return []


func _leave(rig: Dictionary) -> void:
	ToolService.deactivate()
	CommandStack.clear()
	var lots: ParcelManager = rig["lots"]
	_drop(rig)
	get_tree_root().remove_child(lots)
	lots.free()


func _spots(members: Array) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for member: BuildingInstance in members:
		out.append(member.transform)
	return out


func test_moving_a_house_takes_its_garage_along_with_a_ghost_for_each() -> void:
	var rig := _rig()
	var members := _estate(rig)
	check_eq(members.size(), 2, "a house with a garage")
	if members.size() == 2:
		var registry: BuildingRegistry = rig["registry"]
		var world := Node3D.new()
		get_tree_root().add_child(world)
		var before := _spots(members)
		var gap := before[0].affine_inverse() * before[1]
		var tool := PlaceBuildingTool.new(members[0].blueprint, registry, world)
		check_true(tool.begin_relocate(members[0]), "armed")
		check_true(ToolService.activate_tool(tool), "active")
		tool.handle_pointer(_motion(Vector2.ZERO), _hit(70, 0))
		_accept(tool)
		check_true(bool(tool.placement["valid"]), "fits: %s" % tool.placement["reason"])
		check_eq(world.get_child_count(), 2, "two ghosts")
		var shown: Array = tool.placement["quote"]["parts"]
		for index in 2:
			check_true((world.get_child(index) as Node3D).transform.is_equal_approx(shown[index]["transform"]), "ghost %d stands on its row" % index)
		check_true(tool.commit(), "moved")
		check_eq([members[0].parcel_id, members[1].parcel_id], [FREE_LOT, FREE_LOT], "both on the new lot")
		var now := members[0].transform.affine_inverse() * members[1].transform
		check_true(Vector2(now.origin.x - gap.origin.x, now.origin.z - gap.origin.z).length() < 0.001, "same distance")
		check_eq(CommandStack.get_undo_count(), 1, "one step")
		check_true(CommandStack.undo(), "undo")
		check_eq(_spots(members), before, "both back")
		world.free()
		tool.free()
	_leave(rig)


func test_ctrl_drag_copies_the_whole_property() -> void:
	var rig := _rig(150.0)
	var members := _estate(rig)
	var registry: BuildingRegistry = rig["registry"]
	var previous := ServiceLocator.get_service(&"building_placement")
	var placer := Placer.new()
	placer.registry = registry
	get_tree_root().add_child(placer)
	ServiceLocator.register(&"building_placement", placer)
	if members.size() == 2:
		var from := _at(rig, -10, 0)
		_send(rig, _button(true, from, false, true))
		_send(rig, _motion(_at(rig, 30, 0), false, true))
		_send(rig, _motion(_at(rig, 80, 0), false, true))
		_accept(placer.tool)
		check_true(bool(placer.tool.placement["valid"]), "fits: %s" % placer.tool.placement["reason"])
		_send(rig, _button(false, _at(rig, 80, 0), false, true))
		check_eq(registry.get_count(), 4, "house and garage again")
		var ids := (rig["lots"] as ParcelManager).get_parcel(FREE_LOT).get_building_ids()
		check_eq(ids.size(), 2, "both on the free lot")
		if ids.size() == 2:
			check_eq(registry.get_instance(ids[1]).primary_id, ids[0], "the copy belongs to the copy")
		check_eq(CommandStack.get_undo_count(), 1, "one step")
		check_true(CommandStack.undo(), "undo")
		check_eq(registry.get_count(), 2, "the originals stay")
	placer.drop()
	ServiceLocator.unregister(&"building_placement", placer)
	if previous != null:
		ServiceLocator.register(&"building_placement", previous)
	placer.free()
	_leave(rig)


func test_a_copied_garage_joins_the_house_on_its_own_lot() -> void:
	var rig := _rig()
	var members := _estate(rig)
	if members.size() == 2:
		var registry: BuildingRegistry = rig["registry"]
		var tool := PlaceBuildingTool.new(members[1].blueprint.duplicate_blueprint(), registry)
		tool.copy_source = members[1]
		check_true(ToolService.activate_tool(tool), "active")
		tool.handle_pointer(_motion(Vector2.ZERO), _hit(14, -16))
		_accept(tool)
		check_true(tool.commit(), "placed: %s" % tool.placement.get("reason", ""))
		check_eq(registry.get_accessories(members[0].id).size(), 2, "the house has two garages")
		check_true(CommandStack.undo(), "undo")
		check_eq(registry.get_accessories(members[0].id).size(), 1, "and one again")
		ToolService.deactivate()
		tool.free()
	_leave(rig)


func test_a_props_card_opens_at_the_prop() -> void:
	var rig := _rig()
	_prop(rig, &"a", 6, 3)
	_click(rig, _at(rig, 6, 3))
	var picked := SelectionService.get_selected() as PropHandle
	check_true(picked != null, "picked")
	if picked != null:
		check_eq(picked.get_inspect_anchor(), picked.position, "the card's anchor is the prop")
		check_almost(picked.get_inspect_anchor().x, 6.0, 0.001, "where it stands")
	_drop(rig)
