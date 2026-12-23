extends "res://tests/TestCase.gd"
## UX1.2: right-button pan vs click (F3), Esc opens the game menu when idle (F7),
## one-press Delete with an Undo notice (F10), and camera controls settings (F18).


class FakeTool extends ToolBase:
	var consumed := true
	var cancelled := false
	var armed := false

	func _init() -> void:
		tool_id = &"ux12_fake"
		display_name = "Fake"

	func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
		return consumed

	func cancel() -> void:
		cancelled = true
		armed = false

	func is_armed() -> bool:
		return armed


## One owner-side removal, so CommandStack.undo() can restore the target.
class OwnerRemoveCommand extends EditorCommand:
	var state: Dictionary

	func _init(p_state: Dictionary) -> void:
		state = p_state
		super(&"ux12_owner_remove", 0)

	func execute() -> bool:
		if bool(state.get("removed", false)):
			return false
		state["removed"] = true
		return true

	func undo() -> bool:
		if not bool(state.get("removed", false)):
			return false
		state["removed"] = false
		return true


## One removal into a shared id list, for a multi-item drag gesture.
class ListRemoveCommand extends EditorCommand:
	var ids: Array[StringName]
	var id: StringName

	func _init(p_ids: Array[StringName], p_id: StringName) -> void:
		ids = p_ids
		id = p_id
		super(&"ux12_list_remove", 0)

	func execute() -> bool:
		if ids.has(id):
			return false
		ids.append(id)
		return true

	func undo() -> bool:
		var index := ids.find(id)
		if index < 0:
			return false
		ids.remove_at(index)
		return true


## A valid inspectable that is not a building, road, lot or prop (ISSUE-5).
class StrayInspectable extends Resource:
	func get_inspect_kind() -> StringName:
		return &"stray"

	func get_inspect_title() -> String:
		return "Stray"

	func get_inspect_rows() -> Array[Dictionary]:
		return []

	func get_inspect_actions() -> Array[Dictionary]:
		return []


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0, z), "normal": Vector3.UP}


func _mouse_button(button_index: int, pressed: bool, position: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	event.global_position = position
	return event


func _motion(position: Vector2, relative: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = relative
	return event


func _delete_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_DELETE
	event.physical_keycode = KEY_DELETE
	event.pressed = true
	return event


func _wheel_up() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_UP
	event.pressed = true
	return event


func _escape_key() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _controller() -> InteractionController:
	var controller := InteractionController.new()
	get_tree_root().add_child(controller)
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return _hit(0.0, 0.0)
	return controller


func test_right_drag_pans_the_camera_and_keeps_the_tool_active() -> void:
	var root := get_tree_root()
	var controller := _controller()
	var camera := RTSCamera3D.new()
	root.add_child(camera)
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	controller.camera_override = camera
	var tool := FakeTool.new()
	root.add_child(tool)
	ToolService.activate_tool(tool)
	tool.armed = true
	var before := camera.get_focus()

	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(100, 100)))
	controller._unhandled_input(_motion(Vector2(112, 100), Vector2(12, 0)))
	camera.snap_to_target()
	check_true(not camera.get_focus().is_equal_approx(before), "past 6 px the camera focus moves")
	check_false(tool.cancelled, "a right-drag pan does not cancel the stroke")
	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, false, Vector2(112, 100)))
	check_true(ToolService.get_active_tool() == tool, "release after a pan keeps the tool active")
	check_false(tool.cancelled, "the tool stays armed after a right-drag")

	ToolService.deactivate()
	tool.free()
	controller.free()
	camera.free()


func test_right_click_without_motion_cancels_then_deactivates() -> void:
	var root := get_tree_root()
	var controller := _controller()
	var tool := FakeTool.new()
	root.add_child(tool)
	ToolService.activate_tool(tool)

	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)))
	check_eq(controller.get_state_name(), "ARMED", "a left press makes the stroke live")
	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(30, 30)))
	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, false, Vector2(30, 30)))
	check_true(tool.cancelled, "a right click with no motion cancels the live stroke")
	check_true(ToolService.get_active_tool() == tool, "the tool stays active after the cancel")
	check_eq(controller.get_state_name(), "CANCELLED", "the controller reports the cancelled stroke")

	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, true, Vector2(30, 30)))
	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_RIGHT, false, Vector2(30, 30)))
	check_true(ToolService.get_active_tool() == null, "a second right click puts the tool away")

	ToolService.deactivate()
	tool.free()
	controller.free()


func test_esc_opens_the_game_menu_only_when_nothing_is_active() -> void:
	var root := get_tree_root()
	var controller := _controller()
	ToolService.deactivate()
	var requests: Array = []
	var listener := func(action_id: StringName, target: Object) -> void:
		requests.append([action_id, target])
	EventBus.action_requested.connect(listener)

	controller._unhandled_input(_escape_key())
	check_eq(requests.size(), 1, "Esc with nothing active emits one request")
	if requests.size() == 1:
		check_eq(requests[0][0], &"open_game_menu", "the request is open_game_menu")
		check_eq(requests[0][1], null, "with no target")

	var tool := FakeTool.new()
	root.add_child(tool)
	ToolService.activate_tool(tool)
	controller._unhandled_input(_escape_key())
	check_eq(requests.size(), 1, "Esc with a tool active does not open the game menu")
	check_true(ToolService.get_active_tool() == null, "it puts the tool away")

	ToolService.activate_tool(tool)
	controller._unhandled_input(_mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)))
	check_eq(controller.get_state_name(), "ARMED", "a stroke is live")
	tool.cancelled = false
	controller._unhandled_input(_escape_key())
	check_true(tool.cancelled, "Esc cancels the live stroke first")
	check_true(ToolService.get_active_tool() == tool, "and keeps the tool active")
	check_eq(requests.size(), 1, "cancelling a stroke does not open the game menu")

	EventBus.action_requested.disconnect(listener)
	ToolService.deactivate()
	tool.free()
	controller.free()


func test_delete_removes_the_selection_at_once_with_an_undo_notice() -> void:
	var root := get_tree_root()
	var controller := _controller()
	var building := BuildingInstance.new()
	building.id = &"bld_ux12"
	building.transform.origin = Vector3(12.0, 0.0, -4.0)
	var state := {"removed": false}
	var calls: Array = []
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target == building:
			calls.append(target)
			CommandStack.commit(OwnerRemoveCommand.new(state))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()
	SelectionService.set_selection(building)

	check_true(controller.request_demolish_selection(), "one Delete removes at once")
	check_eq(calls.size(), 1, "one demolish request")
	check_true(bool(state.get("removed", false)), "the owner's command ran")
	check_eq(notices.size(), 1, "one notice is posted")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "Removed Building.", "the notice names the target")
		check_eq(notices[0].get("undo"), true, "the notice offers Undo")
		var focus: Variant = notices[0].get("focus")
		check_true(
			focus is Vector3 and (focus as Vector3).is_equal_approx(Vector3(12.0, 0.0, -4.0)),
			"the notice focuses the target position"
		)
	check_true(CommandStack.undo(), "CommandStack.undo runs")
	check_false(bool(state.get("removed", true)), "and restores the target")

	notices.clear()
	SelectionService.clear_selection()
	check_false(controller.request_demolish_selection(), "Delete with no selection is refused")
	check_eq(notices.size(), 1, "the refusal is one notice")
	if notices.size() == 1:
		check_true(str(notices[0].get("text", "")).length() > 0, "in one sentence")
		check_eq(int(notices[0].get("severity", 0)), 1, "as a warning")

	notices.clear()
	var stray := StrayInspectable.new()
	SelectionService.set_selection(stray)
	check_false(controller.request_demolish_selection(), "Delete on an unsupported target is refused")
	check_eq(notices.size(), 1, "the unsupported-target refusal is one notice")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")),
				"Only buildings, roads, lots, fences and props can be removed. Select one of those, then try again.",
				"the unsupported-target refusal names the cause and the next step")
		check_eq(int(notices[0].get("severity", 0)), 1, "as a warning")
		check_false(notices[0].has("undo"), "with no undo key")

	notices.clear()
	calls.clear()
	state["removed"] = true
	SelectionService.set_selection(building)
	check_false(controller.request_demolish_selection(), "Delete on an already-gone building is refused")
	check_eq(calls.size(), 1, "the owner is asked once")
	check_eq(notices.size(), 1, "the already-gone refusal is one notice")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")),
				"That is already gone. Select another target to remove.",
				"the already-gone refusal names the cause and the next step")
		check_eq(int(notices[0].get("severity", 0)), 1, "as a warning")
		check_false(notices[0].has("undo"), "with no undo key")

	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	SelectionService.clear_selection()
	CommandStack.clear()
	controller.free()


func test_a_drag_demolish_over_seven_items_is_one_undo_entry_and_one_notice() -> void:
	var root := get_tree_root()
	var parcels: Array[ZoneParcel] = []
	for index in 7:
		var parcel := ZoneParcel.new()
		parcel.id = StringName("parcel_ux12_%d" % index)
		parcels.append(parcel)
	var tool := DemolishTool.new()
	root.add_child(tool)
	tool.picker = func(xz: Vector2) -> Object:
		var index := int(floor((xz.x + 0.5) / 10.0))
		return parcels[index] if index >= 0 and index < parcels.size() else null
	var removed_ids: Array[StringName] = []
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target is ZoneParcel:
			CommandStack.commit(ListRemoveCommand.new(removed_ids, (target as ZoneParcel).id))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()

	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)), _hit(5, 0))
	for index in range(1, 7):
		tool.handle_pointer(_motion(Vector2(10, 10)), _hit(5 + 10 * index, 0))
	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(10, 10)), _hit(65, 0))

	check_eq(removed_ids.size(), 7, "the drag removed seven lots")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one undo entry")
	check_eq(notices.size(), 1, "one notice for the whole drag")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "Removed 7 items.", "the notice counts the items")
		check_eq(notices[0].get("undo"), true, "the notice offers Undo")
	check_true(CommandStack.undo(), "one undo")
	check_eq(removed_ids.size(), 0, "restores every item")

	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	CommandStack.clear()
	tool.free()


func test_camera_controls_settings_change_matching_properties() -> void:
	var root := get_tree_root()
	var camera := RTSCamera3D.new()
	root.add_child(camera)
	check_true(camera.edge_pan_enabled, "default edge_pan_enabled is the old true")
	check_almost(camera.pan_speed, RTSCamera3D.PAN_SPEED, 0.0001, "default pan_speed is the old constant")
	check_almost(camera.pan_speed_scale, 1.0, 0.0001, "default pan_speed_scale is 1.0")
	check_almost(camera.zoom_speed_scale, 1.0, 0.0001, "default zoom_speed_scale is 1.0")
	check_false(camera.invert_orbit, "default invert_orbit is the old false")

	EventBus.setting_changed.emit(&"controls/edge_pan", false)
	check_false(camera.edge_pan_enabled, "controls/edge_pan sets edge_pan_enabled")
	EventBus.setting_changed.emit(&"controls/pan_speed", 150)
	check_almost(camera.pan_speed_scale, 1.5, 0.0001, "controls/pan_speed sets pan_speed_scale as percent / 100")
	EventBus.setting_changed.emit(&"controls/zoom_speed", 50)
	check_almost(camera.zoom_speed_scale, 0.5, 0.0001, "controls/zoom_speed sets zoom_speed_scale as percent / 100")
	EventBus.setting_changed.emit(&"controls/invert_orbit", true)
	check_true(camera.invert_orbit, "controls/invert_orbit sets invert_orbit")

	# Defaults reproduce the old wheel step exactly.
	EventBus.setting_changed.emit(&"controls/zoom_speed", 100)
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	camera.zoom_by(0.88)
	camera.snap_to_target()
	check_almost(camera.get_elevation(), 88.0, 0.001, "100 % zoom keeps the old 0.88 step")

	camera.free()


func _rect_points(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		rect.position,
		rect.position + Vector2(rect.size.x, 0.0),
		rect.position + rect.size,
		rect.position + Vector2(0.0, rect.size.y),
	])


func _add_park_lot(manager: ParcelManager, lot_id: StringName, rect: Rect2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = lot_id
	parcel.zone = ZoneParcel.Zone.PARK
	parcel.density = 0
	parcel.assign_polygon(_rect_points(rect), 0.0)
	manager.add_parcel(parcel)
	return parcel


func _lot_tool(root: Window, lots: Array[ZoneParcel]) -> DemolishTool:
	var tool := DemolishTool.new()
	root.add_child(tool)
	tool.picker = func(xz: Vector2) -> Object:
		for lot in lots:
			if lot != null and Geom2D.point_in_polygon(xz, lot.get_polygon()):
				return lot
		return null
	return tool


func _drag_delta(camera: RTSCamera3D, relative: Vector2, pan_percent: int, middle: bool) -> Vector3:
	EventBus.setting_changed.emit(&"controls/pan_speed", pan_percent)
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	if middle:
		camera._drag_pan(relative)
	else:
		camera.drag_pan(relative)
	camera.snap_to_target()
	return camera.get_focus()


func test_modal_blocks_delete_shortcuts_and_camera_keys() -> void:
	var root := get_tree_root()
	var controller := _controller()
	var building := BuildingInstance.new()
	building.id = &"bld_ux12_modal"
	building.transform.origin = Vector3(4.0, 0.0, 4.0)
	var state := {"removed": false}
	var calls: Array = []
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target == building:
			calls.append(target)
			CommandStack.commit(OwnerRemoveCommand.new(state))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()
	SelectionService.set_selection(building)
	var camera := RTSCamera3D.new()
	root.add_child(camera)
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 100.0)
	var delete_key := _delete_key()
	var zoom := _wheel_up()

	GameState.play_state = GameState.PlayState.MODAL
	controller._unhandled_input(delete_key)
	check_false(bool(state.get("removed", false)), "Delete behind a modal does not remove the building")
	check_eq(calls.size(), 0, "the owner handler is not called behind a modal")
	check_eq(notices.size(), 0, "no notice is posted behind a modal")
	check_false(controller._handle_shortcut(delete_key), "a direct shortcut call does not act behind a modal")
	check_false(bool(state.get("removed", false)), "the building survives a direct shortcut call")
	check_eq(calls.size(), 0, "the owner handler stays uncalled")
	check_eq(notices.size(), 0, "still no notice")
	var elevation_before := camera.get_elevation()
	camera._unhandled_input(zoom)
	camera.snap_to_target()
	check_almost(camera.get_elevation(), elevation_before, 0.0001, "camera zoom does not change the elevation behind a modal")

	GameState.play_state = GameState.PlayState.PLAYING
	controller._unhandled_input(delete_key)
	check_eq(calls.size(), 1, "with PLAYING the same Delete key reaches the world")
	check_true(bool(state.get("removed", false)), "and the building is removed")
	check_eq(notices.size(), 1, "and one notice is posted")
	camera._unhandled_input(zoom)
	camera.snap_to_target()
	check_true(camera.get_elevation() < elevation_before, "with PLAYING the camera zoom changes the elevation")

	GameState.play_state = GameState.PlayState.PLAYING
	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	SelectionService.clear_selection()
	CommandStack.clear()
	controller.free()
	camera.free()


func test_drag_pan_follows_the_pan_speed_setting() -> void:
	var root := get_tree_root()
	var camera := RTSCamera3D.new()
	root.add_child(camera)
	var default_right := _drag_delta(camera, Vector2(10, 0), 100, false)
	var double_right := _drag_delta(camera, Vector2(10, 0), 200, false)
	var half_right := _drag_delta(camera, Vector2(10, 0), 50, false)
	check_true(default_right.length() > 0.001, "the default right drag moves the focus")
	check_almost(double_right.x, default_right.x * 2.0, 0.001, "200 % pan speed doubles the right-drag distance")
	check_almost(double_right.z, default_right.z, 0.001, "200 % keeps the right-drag direction")
	check_almost(half_right.x, default_right.x * 0.5, 0.001, "50 % pan speed halves the right-drag distance")
	var default_middle := _drag_delta(camera, Vector2(10, 0), 100, true)
	var double_middle := _drag_delta(camera, Vector2(10, 0), 200, true)
	var half_middle := _drag_delta(camera, Vector2(10, 0), 50, true)
	check_true(default_middle.length() > 0.001, "the default middle drag moves the focus")
	check_almost(double_middle.x, default_middle.x * 2.0, 0.001, "200 % pan speed doubles the middle-drag distance")
	check_almost(half_middle.x, default_middle.x * 0.5, 0.001, "50 % pan speed halves the middle-drag distance")
	EventBus.setting_changed.emit(&"controls/pan_speed", 100)
	camera.free()


func test_a_drag_refusal_does_not_name_or_focus_the_refused_lot() -> void:
	var root := get_tree_root()
	var manager := ParcelManager.new()
	root.add_child(manager)
	ServiceLocator.register(&"parcels", manager)
	var first := _add_park_lot(manager, &"parcel_ux12_first", Rect2(0, 0, 20, 20))
	var second := _add_park_lot(manager, &"parcel_ux12_second", Rect2(100, 0, 20, 20))
	var first_centre := first.get_centroid()
	var expected_focus := Vector3(first_centre.x, 0.0, first_centre.y)
	var lots: Array[ZoneParcel] = [first, second]
	var tool := _lot_tool(root, lots)
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target == first:
			var hit: Array[ZoneParcel] = [first]
			CommandStack.commit(ZoneCommand.erase(manager, hit))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()

	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)), _hit(5, 0))
	tool.handle_pointer(_motion(Vector2(10, 10), Vector2(90, 0)), _hit(105, 0))
	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(10, 10)), _hit(105, 0))

	check_true(manager.get_parcel(first.id) == null, "the first lot is removed")
	check_true(manager.get_parcel(second.id) == second, "the refused lot stays in the manager")
	check_eq(CommandStack.get_undo_count(), 1, "the drag is one undo entry")
	check_eq(notices.size(), 1, "one notice for the drag")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "Removed %s." % first.get_inspect_title(),
				"the notice names the removed lot, not the refused one")
		check_eq(notices[0].get("undo"), true, "the notice offers Undo")
		var focus: Variant = notices[0].get("focus")
		check_true(focus is Vector3 and (focus as Vector3).is_equal_approx(expected_focus),
				"the notice focuses the removed lot's centre")
	check_true(CommandStack.undo(), "undo runs")
	check_true(manager.get_parcel(first.id) != null, "the erased lot returns")

	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	CommandStack.clear()
	SelectionService.clear_selection()
	ServiceLocator.unregister(&"parcels", manager)
	tool.free()
	manager.free()


func test_a_drag_with_a_refused_middle_lot_averages_only_committed_lots() -> void:
	var root := get_tree_root()
	var manager := ParcelManager.new()
	root.add_child(manager)
	ServiceLocator.register(&"parcels", manager)
	var first := _add_park_lot(manager, &"parcel_ux12_m_first", Rect2(0, 0, 20, 20))
	var middle := _add_park_lot(manager, &"parcel_ux12_m_middle", Rect2(100, 0, 20, 20))
	var last := _add_park_lot(manager, &"parcel_ux12_m_last", Rect2(200, 0, 20, 20))
	var average_centre := (first.get_centroid() + last.get_centroid()) * 0.5
	var expected_focus := Vector3(average_centre.x, 0.0, average_centre.y)
	var lots: Array[ZoneParcel] = [first, middle, last]
	var tool := _lot_tool(root, lots)
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and (target == first or target == last):
			var hit: Array[ZoneParcel] = [target as ZoneParcel]
			CommandStack.commit(ZoneCommand.erase(manager, hit))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()

	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, true, Vector2(10, 10)), _hit(5, 0))
	tool.handle_pointer(_motion(Vector2(10, 10), Vector2(100, 0)), _hit(105, 0))
	tool.handle_pointer(_motion(Vector2(10, 10), Vector2(200, 0)), _hit(205, 0))
	tool.handle_pointer(_mouse_button(MOUSE_BUTTON_LEFT, false, Vector2(10, 10)), _hit(205, 0))

	check_true(manager.get_parcel(first.id) == null, "the first lot is removed")
	check_true(manager.get_parcel(middle.id) == middle, "the refused middle lot stays in the manager")
	check_true(manager.get_parcel(last.id) == null, "the last lot is removed")
	check_eq(CommandStack.get_undo_count(), 1, "the drag is one undo entry")
	check_eq(notices.size(), 1, "one notice for the drag")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "Removed 2 items.", "the notice counts only the committed lots")
		check_eq(notices[0].get("undo"), true, "the notice offers Undo")
		var focus: Variant = notices[0].get("focus")
		check_true(focus is Vector3 and (focus as Vector3).is_equal_approx(expected_focus),
				"the focus averages only the committed lots' centres")
	check_true(CommandStack.undo(), "undo runs")
	check_true(manager.get_parcel(first.id) != null and manager.get_parcel(last.id) != null,
			"both erased lots return")

	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	CommandStack.clear()
	SelectionService.clear_selection()
	ServiceLocator.unregister(&"parcels", manager)
	tool.free()
	manager.free()


func test_delete_on_a_stale_prop_posts_one_warning_and_no_request() -> void:
	var root := get_tree_root()
	var field := PropField.new()
	root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_ux12_stale",
		"entry_id": &"bench",
		"position": Vector3(5.0, 0.0, 5.0),
		"rotation_deg": 0.0,
		"parcel_id": &"parcel_ux12_stale",
	}), "the field accepts the prop")
	var handle := field.query_at(Vector2(5.0, 5.0))
	check_true(handle is PropHandle, "the prop is pickable")
	var controller := _controller()
	controller.prop_field = field
	var requests: Array = []
	var handler := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target is PropHandle:
			requests.append(target)
			CommandStack.commit(RemovePropCommand.new(field, target as PropHandle))
	var notices: Array = []
	var on_notice := func(notice: Dictionary) -> void:
		notices.append(notice.duplicate())
	EventBus.action_requested.connect(handler)
	EventBus.notice_posted.connect(on_notice)
	CommandStack.clear()
	SelectionService.set_selection(handle)
	if handle is PropHandle:
		field.remove_prop((handle as PropHandle).id)
	check_true(SelectionService.get_selected() == null, "removing the prop clears it from the selection")
	# Something may still hold the old handle, such as a click already on its way.
	SelectionService.set_selection(handle)
	notices.clear()

	check_false(controller.request_demolish_selection(), "Delete on a stale prop is refused")
	check_eq(requests.size(), 0, "no demolish request is emitted for a prop known to be gone")
	check_eq(notices.size(), 1, "exactly one warning notice is posted")
	if notices.size() == 1:
		check_eq(str(notices[0].get("text", "")), "That prop is already gone. Pick another prop.",
				"the notice says what to do next")
		check_eq(int(notices[0].get("severity", 0)), 1, "as a warning")
		check_false(notices[0].has("undo"), "with no undo key")

	EventBus.action_requested.disconnect(handler)
	EventBus.notice_posted.disconnect(on_notice)
	SelectionService.clear_selection()
	CommandStack.clear()
	controller.free()
	field.free()
