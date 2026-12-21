extends "res://tests/TestCase.gd"
## Lane I (P2.1): the pointer pipeline, the drag state machine, the marquee, the pick
## priority, the shared ghost, the generic options bar, the cursor toolbar, and the
## prop tool with its command, cap and refund.
##
## The Bulldoze tests come first: they exist since the tool landed and still describe
## its click-and-drag contract.

var _requests: Array = []


# --- fakes ------------------------------------------------------------------

## A tool that consumes what it is given; the state machine is what is under test.
class FakeTool extends ToolBase:
	var consumed := true
	var cancelled := false
	var armed := false

	func _init() -> void:
		tool_id = &"fake"
		display_name = "Fake"

	func handle_pointer(_event: InputEvent, _ground_hit: Dictionary) -> bool:
		return consumed

	func cancel() -> void:
		cancelled = true
		armed = false

	func is_armed() -> bool:
		return armed


## A command whose only job is to prove whether undo ran.
class UndoProbe extends EditorCommand:
	var executed := 0

	func _init() -> void:
		super(&"probe", 0)

	func execute() -> bool:
		executed += 1
		return true

	func undo() -> bool:
		executed -= 1
		return true


## One owner-side demolition, the shape RemoveRoadCommand / DemolishBuildingCommand /
## ZoneCommand.erase have when their lane answers EventBus.action_requested(&"demolish"):
## it applies its own cost in execute() and refunds it in undo(), and it records its
## order so a test can prove the group undoes newest first and redoes in order.
class OwnerDemolish extends EditorCommand:
	var trace: Array = []
	var applied := false

	func _init(p_name: StringName, cost: int, p_trace: Array) -> void:
		super(p_name, cost)
		trace = p_trace

	func execute() -> bool:
		if applied:
			return false
		applied = true
		if cost_cents != 0:
			EconomyManager.deduct(-cost_cents, String(command_name))
		trace.append(String(command_name))
		return true

	func undo() -> bool:
		if not applied:
			return false
		applied = false
		if cost_cents != 0:
			EconomyManager.credit(-cost_cents, String(command_name))
		trace.append("%s:undo" % String(command_name))
		return true


class FakeBuildings extends Node:
	var target: Object = null
	var polygon_hits: Array = []

	func query_at(_xz: Vector2) -> Object:
		return target

	func overlaps_polygon(_polygon: PackedVector2Array, _ignore: StringName = &"") -> Array:
		return polygon_hits


class FakeParcels extends Node:
	var target: Object = null
	var polygon_hits: Array = []

	func parcel_at(_xz: Vector2) -> Object:
		return target

	func parcels_intersecting_polygon(_polygon: PackedVector2Array) -> Array:
		return polygon_hits


## Five option kinds and one unaffordable total, so the bar can be driven generically.
class BarTool extends ToolBase:
	var affordable := false
	var valid := true
	var reason := ""
	var total_cents := -125_000
	var applied: Dictionary = {}

	func _init() -> void:
		tool_id = &"bar_test"
		display_name = "Bar Test"

	func get_option_specs() -> Array[ToolOption]:
		return [
			_option(&"toggle", "Toggle", ToolOption.Kind.TOGGLE, true),
			_option(&"slider", "Slider", ToolOption.Kind.SLIDER, applied.get(&"slider", 2.0), 0.0, 10.0, 1.0),
			_option(&"select", "Select", ToolOption.Kind.SELECT, 0, 0.0, 0.0, 0.0, PackedStringArray(["A", "B"])),
			_option(&"stepper", "Stepper", ToolOption.Kind.STEPPER, 3.0, 0.0, 5.0, 1.0),
			_option(&"button", "Apply", ToolOption.Kind.BUTTON, false),
		]

	func set_option(id: StringName, value: Variant) -> void:
		applied[id] = value

	func get_cost_preview() -> Dictionary:
		return {
			"items": [{"label": "Row", "cents": total_cents}],
			"total_cents": total_cents,
			"affordable": affordable,
			"valid": valid,
			"reason": reason,
		}

	func _option(
		id: StringName,
		label: String,
		kind: ToolOption.Kind,
		value: Variant,
		min_value: float = 0.0,
		max_value: float = 0.0,
		step: float = 0.0,
		options: PackedStringArray = PackedStringArray()
	) -> ToolOption:
		var option := ToolOption.new()
		option.id = id
		option.label = label
		option.kind = kind
		option.value = value
		option.min_value = min_value
		option.max_value = max_value
		option.step = step
		option.options = options
		return option


# --- helpers ----------------------------------------------------------------

func _begin() -> void:
	_requests.clear()
	if not EventBus.action_requested.is_connected(_record):
		EventBus.action_requested.connect(_record)


func _end() -> void:
	if EventBus.action_requested.is_connected(_record):
		EventBus.action_requested.disconnect(_record)


func _record(action_id: StringName, target: Object) -> void:
	_requests.append([action_id, target])


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0, z), "normal": Vector3.UP}


func _press(pressed: bool, position: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = position
	event.global_position = position
	return event


func _motion(position: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	return event


func _escape() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.pressed = true
	return event


func _square(centre: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array([
		centre + Vector2(-half, -half),
		centre + Vector2(half, -half),
		centre + Vector2(half, half),
		centre + Vector2(-half, half),
	])


## A fresh controller with a fixed ground hit, mounted on the live tree.
func _controller() -> InteractionController:
	var controller := InteractionController.new()
	get_tree_root().add_child(controller)
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return _hit(0.0, 0.0)
	return controller


# --- Bulldoze (pre-existing contract) ---------------------------------------

func test_click_asks_the_owner_to_demolish_what_is_under_the_cursor() -> void:
	_begin()
	var target := RoadSegment.new()
	var tool := DemolishTool.new()
	tool.picker = func(xz: Vector2) -> Object: return target if xz.x < 10.0 else null
	check_eq(tool.tool_id, &"demolish", "skills/11 tool id")
	check_false(tool.handle_pointer(InputEventMouseMotion.new(), _hit(2, 0)), "a hover alone is not consumed")
	check_true(tool.get_hovered() == target, "hover highlights the road under the cursor")
	check_true(tool.handle_pointer(_press(true), _hit(2, 0)), "the click is consumed")
	check_eq(_requests.size(), 1, "one demolish request")
	if _requests.size() == 1:
		check_eq(_requests[0][0], &"demolish", "action id is demolish")
		check_true(_requests[0][1] == target, "and names the picked target")
	check_true(tool.is_armed(), "a held button is a live stroke (Ctrl+Z waits)")
	tool.handle_pointer(_press(false), _hit(2, 0))
	check_false(tool.is_armed(), "release ends the stroke")
	tool.handle_pointer(_press(true), _hit(50, 0))
	check_eq(_requests.size(), 1, "clicking empty ground asks for nothing")
	tool.handle_pointer(_press(false), _hit(50, 0))
	tool.free()
	_end()


func test_drag_demolishes_each_thing_it_crosses() -> void:
	_begin()
	var a := ZoneParcel.new()
	var b := ZoneParcel.new()
	var tool := DemolishTool.new()
	tool.picker = func(xz: Vector2) -> Object:
		if xz.x < 10.0:
			return a
		if xz.x < 20.0:
			return b
		return null
	tool.handle_pointer(_press(true), _hit(5, 0))
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(15, 0))
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(25, 0))
	tool.handle_pointer(_press(false), _hit(25, 0))
	check_eq(_requests.size(), 2, "a drag over two lots asks twice")
	if _requests.size() == 2:
		check_true(_requests[0][1] == a and _requests[1][1] == b, "in the order they were crossed")
	tool.free()
	_end()


# --- InteractionRoot --------------------------------------------------------

func test_interaction_root_owns_the_pointer_from_a_child_of_world() -> void:
	_begin()
	var packed := load("res://systems/interaction/InteractionRoot.tscn") as PackedScene
	check_true(packed != null, "InteractionRoot.tscn loads (contract §10 list)")
	if packed == null:
		_end()
		return
	var tree_root := get_tree_root()
	var world := Node3D.new()
	world.name = "InteractionTestWorld"
	tree_root.add_child(world)
	var interaction := packed.instantiate() as InteractionRoot
	world.add_child(interaction)

	check_true(interaction.controller != null, "the root builds a controller")
	check_true(
		ServiceLocator.get_service(&"interaction") == interaction.controller,
		"the controller is the registered &\"interaction\" service"
	)
	check_true(interaction.controller.get_parent() == world, "the controller is a child of World")
	check_true(interaction.prop_field != null, "the prop field exists")
	check_true(interaction.ghost != null, "the shared ghost exists")

	EventBus.action_requested.emit(&"tool:demolish", null)
	check_true(ToolService.get_active_tool() == interaction.demolish_tool, "the Bulldoze tile arms the tool")
	ToolService.deactivate()
	EventBus.action_requested.emit(&"tool:prop", null)
	check_true(ToolService.get_active_tool() == interaction.prop_tool, "the Detailing tool arms from the bus")
	ToolService.deactivate()
	EventBus.action_requested.emit(&"tool:paint", null)
	check_true(ToolService.get_active_tool() == null, "paint is a 0.4 placeholder and arms nothing")

	interaction.free()
	check_true(ServiceLocator.get_service(&"interaction") == null, "the service unregisters on exit")
	world.free()
	_end()


## FX2/F2: lane I mounts the two tool bars into lane H's HUDRoot after that HUD is
## built. The bar must take its band from the HUD's own table, so it can never land
## above the scenario picker or the monthly report just because it was mounted last.
func test_the_tool_bars_take_the_hud_band_from_the_host_table() -> void:
	var tree_root := get_tree_root()
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "the HUD scene loads")
	if packed == null:
		return
	var hud := packed.instantiate() as Control
	check_true(hud != null, "the HUD instantiates")
	if hud == null:
		return
	tree_root.add_child(hud)
	var interaction := InteractionRoot.new()
	var bar := interaction._instantiate_ui(InteractionRoot.SCENE_TOOL_OPTIONS, hud)
	check_true(bar != null, "the options bar mounts into the HUD")
	if bar != null:
		check_eq(bar.z_index, HUDRoot.Z_TOOL_BAR, "the bar takes the HUD's tool-bar band")
		var modal := hud.get_node_or_null(^"ModalHost") as Control
		check_true(modal != null, "the HUD ships a modal host")
		if modal != null:
			check_true(modal.z_index > bar.z_index, "the modal sheet draws above the bar")
			check_true(
				bar.get_index() < modal.get_index(), "and the bar sits before it in child order"
			)
		# Godot picks GUI input by tree order and ignores z_index (CanvasItem docs),
		# so the bar must also sort before the picker it must not cover.
		var scenario := hud.get_node_or_null(^"ScenarioHud") as Control
		check_true(scenario != null, "the HUD ships the scenario panel")
		if scenario != null:
			check_true(
				bar.get_index() < scenario.get_index(), "the scenario picker takes clicks before the bar"
			)
			check_true(
				scenario.z_index > bar.z_index, "and draws above it"
			)
		bar.free()
	var cursor := interaction._instantiate_ui(InteractionRoot.SCENE_CURSOR_TOOLBAR, hud)
	check_true(cursor != null, "the cursor toolbar mounts too")
	if cursor != null:
		check_eq(cursor.z_index, HUDRoot.Z_TOOL_BAR, "with the same band")
		cursor.free()
	interaction.free()
	hud.free()


# --- drag state machine -----------------------------------------------------

func test_drag_state_machine_armed_dragging_committed_and_cancelled() -> void:
	var controller := _controller()
	var tool := FakeTool.new()
	get_tree_root().add_child(tool)
	check_true(ToolService.activate_tool(tool), "the fake tool is active")
	check_eq(controller.get_state_name(), "IDLE", "starts idle")

	controller._unhandled_input(_press(true, Vector2(10, 10)))
	check_eq(controller.get_state_name(), "ARMED", "a press arms the stroke")
	controller._unhandled_input(_motion(Vector2(12, 10)))
	check_eq(controller.get_state_name(), "ARMED", "2 px is below the drag threshold")
	controller._unhandled_input(_motion(Vector2(40, 30)))
	check_eq(controller.get_state_name(), "DRAGGING", "past the threshold the stroke drags")
	controller._unhandled_input(_press(false, Vector2(40, 30)))
	check_eq(controller.get_state_name(), "COMMITTED", "release commits the gesture")

	controller._unhandled_input(_press(true, Vector2(10, 10)))
	check_eq(controller.get_state_name(), "ARMED", "a second press arms again")
	controller._unhandled_input(_motion(Vector2(30, 10)))
	controller._unhandled_input(_escape())
	check_eq(controller.get_state_name(), "CANCELLED", "Esc cancels the stroke")
	check_true(tool.cancelled, "the active tool's cancel() ran")

	ToolService.deactivate()
	tool.free()
	controller.free()


func test_a_tool_less_click_selects_the_inspector_target() -> void:
	var controller := _controller()
	ToolService.deactivate()
	var buildings := FakeBuildings.new()
	var parcels := FakeParcels.new()
	get_tree_root().add_child(buildings)
	get_tree_root().add_child(parcels)
	ServiceLocator.register(&"buildings", buildings)
	ServiceLocator.register(&"parcels", parcels)

	var building := BuildingInstance.new()
	building.id = &"bld_click"
	buildings.target = building
	SelectionService.clear_selection()
	controller._unhandled_input(_press(true, Vector2(400, 300)))
	check_true(SelectionService.get_selected() == building, "a click selects the building for the inspector")
	controller._unhandled_input(_press(false, Vector2(400, 300)))
	check_eq(controller.get_state_name(), "COMMITTED", "and the click is a committed gesture")

	buildings.target = null
	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_click"
	parcels.target = parcel
	controller._unhandled_input(_press(true, Vector2(400, 300)))
	check_true(SelectionService.get_selected() == parcel, "with no building, the lot is selected")
	controller._unhandled_input(_press(false, Vector2(400, 300)))

	parcels.target = null
	var segment := RoadSegment.new()
	segment.id = &"seg_click"
	controller.road_pick = func(_xz: Vector2) -> Object: return segment
	controller._unhandled_input(_press(true, Vector2(400, 300)))
	var selected := SelectionService.get_selected()
	check_true(selected is RoadInspectTarget, "with no lot, the road is selected through its wrapper")
	controller._unhandled_input(_press(false, Vector2(400, 300)))

	controller.road_pick = func(_xz: Vector2) -> Object: return null
	controller._unhandled_input(_press(true, Vector2(400, 300)))
	check_eq(SelectionService.get_selected(), null, "empty terrain clears the selection instead of keeping a stale one")
	controller._unhandled_input(_press(false, Vector2(400, 300)))

	SelectionService.clear_selection()
	ServiceLocator.unregister(&"buildings", buildings)
	ServiceLocator.unregister(&"parcels", parcels)
	buildings.free()
	parcels.free()
	controller.free()


func test_a_prop_is_picked_above_the_lot_and_deleted_in_one_press() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_pick",
		"entry_id": &"bench",
		"position": Vector3(5, 0, 5),
		"rotation_deg": 0.0,
		"parcel_id": &"parcel_pick",
	}), "the field accepts a prop")
	var handle := field.query_at(Vector2(5.0, 5.0))
	check_true(handle is PropHandle, "the prop is pickable")

	var controller := _controller()
	controller.prop_field = field
	var parcels := FakeParcels.new()
	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_pick"
	parcels.target = parcel
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	var buildings := FakeBuildings.new()
	var building := BuildingInstance.new()
	building.id = &"bld_over_prop"
	buildings.target = building
	tree_root.add_child(buildings)
	ServiceLocator.register(&"buildings", buildings)

	check_true(controller.pick_at(Vector2(5, 5)) == building, "a building still wins over everything")
	buildings.target = null
	var picked := controller.pick_at(Vector2(5, 5))
	check_true(picked is PropHandle, "the prop wins over the lot it stands on")
	if picked is PropHandle:
		check_eq((picked as PropHandle).id, &"prop_pick", "and it is the bench")
	check_true(controller.pick_at(Vector2(50, 50)) == parcel, "away from the prop the lot is picked")

	_begin()
	var notice_count := [0]
	var delistener := func(_notice: Dictionary) -> void: notice_count[0] += 1
	var demolish_prop := func(action_id: StringName, target: Object) -> void:
		if action_id == &"demolish" and target is PropHandle:
			CommandStack.commit(RemovePropCommand.new(field, target as PropHandle))
	EventBus.notice_posted.connect(delistener)
	EventBus.action_requested.connect(demolish_prop)
	SelectionService.set_selection(handle)
	check_true(controller.request_demolish_selection(), "one Delete removes the prop at once")
	check_eq(_requests.size(), 1, "one demolish request")
	if _requests.size() == 1:
		check_true(_requests[0][1] == handle, "and it names the prop")
	check_eq(field.get_count(), 0, "the prop is gone")
	check_eq(notice_count[0], 1, "one undo notice is posted")
	check_true(CommandStack.undo(), "undo restores the prop")
	check_eq(field.get_count(), 1, "the prop is back")
	EventBus.action_requested.disconnect(demolish_prop)
	EventBus.notice_posted.disconnect(delistener)
	CommandStack.clear()
	_end()
	SelectionService.clear_selection()
	ServiceLocator.unregister(&"buildings", buildings)
	ServiceLocator.unregister(&"parcels", parcels)
	buildings.free()
	parcels.free()
	controller.free()
	field.free()


func test_escape_lets_go_of_the_selection_before_the_menu() -> void:
	var controller := _controller()
	var asked := [0]
	var listen := func(id: StringName, _target: Object) -> void: asked[0] += int(id == &"open_game_menu")
	EventBus.action_requested.connect(listen)
	var parcel := ZoneParcel.new()
	SelectionService.set_selection(parcel)
	controller._unhandled_input(_escape())
	check_false(SelectionService.has_selection(), "the first Esc clears the selection")
	check_eq(asked[0], 0, "and opens no menu")
	controller._unhandled_input(_escape())
	check_eq(asked[0], 1, "the next Esc opens the menu")
	EventBus.action_requested.disconnect(listen)
	controller.free()


func test_escape_mid_drag_leaves_nothing_behind() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.snap_enabled = false
	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_escape"
	parcel.assign_polygon(_square(Vector2.ZERO, 40.0), 0.0)
	var parcels := FakeParcels.new()
	parcels.target = parcel
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)

	var controller := _controller()
	ToolService.activate_tool(tool)
	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()
	controller._unhandled_input(_press(true, Vector2(10, 10)))
	check_true(controller.is_stroke_active(), "the placement is a live stroke")
	controller._unhandled_input(_motion(Vector2(40, 40)))
	check_eq(controller.get_state_name(), "DRAGGING", "and it drags")
	controller._unhandled_input(_escape())
	check_eq(controller.get_state_name(), "CANCELLED", "Esc cancels it")
	controller._unhandled_input(_press(false, Vector2(40, 40)))
	check_eq(field.get_count(), 0, "nothing was placed")
	check_eq(EconomyManager.get_balance_cents(), balance, "nothing was charged")
	check_eq(CommandStack.get_undo_count(), 0, "no command reached the stack")

	ToolService.deactivate()
	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	controller.free()
	tool.free()
	field.free()


func test_ctrl_z_is_a_noop_while_a_stroke_is_armed() -> void:
	var controller := _controller()
	var tool := FakeTool.new()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)
	CommandStack.clear()
	var probe := UndoProbe.new()
	check_true(CommandStack.commit(probe), "a command is on the stack")
	check_eq(probe.executed, 1, "and it executed once")

	controller._unhandled_input(_press(true, Vector2(10, 10)))
	check_true(controller.is_stroke_active(), "the press is a live stroke")
	check_false(controller.request_undo(), "Ctrl+Z is refused mid-stroke")
	check_eq(CommandStack.get_undo_count(), 1, "nothing was popped")
	check_eq(probe.executed, 1, "and the command did not undo")

	controller._unhandled_input(_press(false, Vector2(10, 10)))
	check_false(controller.is_stroke_active(), "release ends the stroke")
	check_true(controller.request_undo(), "Ctrl+Z works again after release")
	check_eq(probe.executed, 0, "the command undid exactly once")

	CommandStack.clear()
	ToolService.deactivate()
	tool.free()
	controller.free()


# --- marquee ----------------------------------------------------------------

func test_marquee_drops_a_corner_behind_the_camera() -> void:
	var down := Vector3(0, -1, 0)
	var rays: Array[Dictionary] = [
		{"origin": Vector3(0, 10, 0), "direction": down},
		{"origin": Vector3(1, 10, 0), "direction": down},
		{"origin": Vector3(1, 10, 1), "direction": down},
		# Points away from the ground: t < 0, so this corner must be dropped.
		{"origin": Vector3(0, 10, 1), "direction": Vector3(0, 1, 0.5)},
	]
	var polygon := InteractionController.marquee_from_rays(rays)
	check_eq(polygon.size(), 3, "the corner behind the camera is dropped, not projected")
	var finite := true
	for point in polygon:
		finite = finite and is_finite(point.x) and is_finite(point.y)
	check_true(finite, "every surviving point is finite")

	var parallel := InteractionController.marquee_from_rays([
		{"origin": Vector3(0, 10, 0), "direction": Vector3(1, 0, 0)},
	])
	check_eq(parallel.size(), 0, "a ray parallel to the ground has no corner at all")


func test_marquee_from_the_live_camera_is_a_quad_on_the_ground() -> void:
	var tree_root := get_tree_root()
	var packed := load("res://scenes/Main.tscn") as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return
	var main := packed.instantiate() as Control
	tree_root.add_child(main)
	var camera := main.get_node_or_null("%RTSCamera3D") as Camera3D
	check_true(camera != null, "the world camera exists")
	if camera == null:
		main.free()
		return
	camera.set_view(Vector3.ZERO, 0.0, 60.0, 140.0)
	var controller := InteractionController.new()
	controller.camera_override = camera
	tree_root.add_child(controller)
	var polygon := controller.get_marquee_world_polygon(Rect2(620, 380, 220, 140))
	check_eq(polygon.size(), 4, "four corners project onto the Y = 0 plane")
	var sane := true
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for point in polygon:
		sane = sane and is_finite(point.x) and is_finite(point.y) \
			and absf(point.x) < 1000.0 and absf(point.y) < 1000.0
		low = Vector2(minf(low.x, point.x), minf(low.y, point.y))
		high = Vector2(maxf(high.x, point.x), maxf(high.y, point.y))
	check_true(sane, "no corner explodes to 1e9")
	check_true(high.x - low.x > 0.5 and high.y - low.y > 0.5, "the quad has area")
	controller.free()
	main.free()


# --- pick priority ----------------------------------------------------------

func test_the_marquee_overlay_follows_a_marquee_drag_only() -> void:
	var controller := _controller()
	var overlay := MarqueeOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.controller = controller
	var tool := DemolishTool.new()
	get_tree_root().add_child(tool)
	ToolService.activate_tool(tool)

	controller._unhandled_input(_press(true, Vector2(10, 10)))
	controller._unhandled_input(_motion(Vector2(60, 40)))
	check_eq(controller.get_state_name(), "DRAGGING", "the drag is live")
	check_false(controller.is_dragging_marquee(), "a Drag-mode stroke is not a marquee")
	overlay._process(0.016)
	check_false(overlay.visible, "so the overlay stays hidden")

	tool.set_option(&"gesture", 1)
	controller._unhandled_input(_press(true, Vector2(10, 10)))
	controller._unhandled_input(_motion(Vector2(60, 40)))
	check_true(controller.is_dragging_marquee(), "a Marquee-mode stroke is")
	var rect := controller.get_marquee_screen_rect()
	check_almost(rect.position.x, 10.0, 0.01, "the rectangle starts at the press")
	check_almost(rect.size.x, 50.0, 0.01, "and spans the pointer")
	check_almost(rect.size.y, 30.0, 0.01, "in both axes")
	overlay._process(0.016)
	check_true(overlay.visible, "the overlay is visible during the drag")
	controller._unhandled_input(_escape())
	overlay._process(0.016)
	check_false(overlay.visible, "and hidden once the stroke is cancelled")
	check_eq(controller.get_marquee_screen_rect(), Rect2(), "no rectangle when idle")

	ToolService.deactivate()
	overlay.free()
	tool.free()
	controller.free()


func test_pick_priority_is_building_then_parcel_then_road_then_terrain() -> void:
	var controller := _controller()
	var buildings := FakeBuildings.new()
	var parcels := FakeParcels.new()
	get_tree_root().add_child(buildings)
	get_tree_root().add_child(parcels)
	ServiceLocator.register(&"buildings", buildings)
	ServiceLocator.register(&"parcels", parcels)

	var building := BuildingInstance.new()
	building.id = &"bld_pick"
	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_pick"
	var segment := RoadSegment.new()
	segment.id = &"seg_pick"
	var profile := RoadProfile.new()
	profile.sidewalk_l = 2.0
	profile.sidewalk_r = 2.0
	segment.profile = profile
	segment.control_points = PackedVector3Array([Vector3.ZERO, Vector3(20, 0, 0)])

	buildings.target = building
	parcels.target = parcel
	controller.road_pick = func(_xz: Vector2) -> Object: return segment

	check_true(controller.pick_at(Vector2(1, 1)) == building, "a building beats the lot it stands on")
	buildings.target = null
	check_true(controller.pick_at(Vector2(1, 1)) == parcel, "then the lot")
	parcels.target = null
	var road := controller.pick_at(Vector2(1, 1))
	check_true(road is RoadInspectTarget, "a road is wrapped as an inspectable (CR-020)")
	if road is RoadInspectTarget:
		check_eq((road as RoadInspectTarget).get_segment_id(), &"seg_pick", "the wrapper names the segment")
		check_eq((road as RoadInspectTarget).get_inspect_kind(), &"road", "and reports the road kind")
		check_true((road as RoadInspectTarget).get_inspect_rows().size() >= 2, "and renders rows")
	controller.road_pick = func(_xz: Vector2) -> Object: return null
	check_eq(controller.pick_at(Vector2(1, 1)), null, "terrain has no inspectable")

	ServiceLocator.unregister(&"buildings", buildings)
	ServiceLocator.unregister(&"parcels", parcels)
	buildings.free()
	parcels.free()
	controller.free()


# --- props ------------------------------------------------------------------

func test_tooltip_total_equals_the_command_charge() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var ghost := GhostPreview.new()
	tree_root.add_child(ghost)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, ghost)
	tool.snap_enabled = false

	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_tooltip"
	check_true(parcel.assign_polygon(_square(Vector2.ZERO, 40.0), 0.0), "the test lot is valid")
	var parcels := FakeParcels.new()
	parcels.target = parcel
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)

	check_true(tool.handle_pointer(_motion(), _hit(0, 0)), "a hover builds a placement preview")
	var preview := tool.get_cost_preview()
	var entry_cost := PropCatalog.cost_cents(&"bench")
	check_eq(int(preview.get("total_cents", 0)), -entry_cost, "the preview quotes the catalogue price")
	check_eq(tool.current_count(), 0, "the lot starts empty")

	var before := EconomyManager.get_balance_cents()
	check_true(tool.handle_pointer(_press(true), _hit(0, 0)), "press starts the placement")
	check_true(tool.handle_pointer(_press(false), _hit(0, 0)), "release places one prop")
	var after := EconomyManager.get_balance_cents()
	check_eq(field.get_count(), 1, "one prop exists")
	check_eq(before - after, -int(preview.get("total_cents", 0)), "the charge is the previewed total, to the cent")
	check_eq(tool.current_count(), 1, "the live count followed the placement")

	check_true(CommandStack.undo(), "undo removes the placement")
	check_eq(field.get_count(), 0, "the prop is gone")
	check_eq(EconomyManager.get_balance_cents(), before, "and the whole charge is refunded")

	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	tool.free()
	ghost.free()
	field.free()


func test_a_full_lot_refuses_the_next_prop() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.parcel_cap = 2
	tool.snap_enabled = false

	var parcel := ZoneParcel.new()
	parcel.id = &"parcel_cap"
	check_true(parcel.assign_polygon(_square(Vector2.ZERO, 40.0), 0.0), "the test lot is valid")
	var parcels := FakeParcels.new()
	parcels.target = parcel
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)

	var balance := EconomyManager.get_balance_cents()
	_place_at(tool, 0.0, 0.0)
	_place_at(tool, 3.0, 0.0)
	check_eq(field.get_count(), 2, "the cap allows two props")

	tool.handle_pointer(_motion(), _hit(6, 0))
	var preview := tool.get_cost_preview()
	check_eq(tool.current_count(), 2, "the live count reads the cap")
	check_false(bool(preview.get("affordable", true)), "a full lot is flagged on the options bar")
	check_false(tool.commit(), "the third placement is refused")
	check_eq(field.get_count(), 2, "and nothing was placed")

	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	EconomyManager.set_balance_cents(balance)
	tool.free()
	field.free()


## Helper for the cap test: click-place one prop at a plan point.
func _place_at(tool: PropTool, x: float, z: float) -> void:
	tool.handle_pointer(_press(true), _hit(x, z))
	tool.handle_pointer(_press(false), _hit(x, z))


func test_bulldozing_a_prop_is_one_reversible_command() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_test",
		"entry_id": &"bench",
		"position": Vector3(5, 0, 5),
		"rotation_deg": 0.0,
		"parcel_id": &"",
	}), "the field accepts a prop")
	var handle := field.query_at(Vector2(5.0, 5.0))
	check_true(handle != null, "a prop is pickable at its own position")
	check_eq(handle.get_inspect_kind(), &"prop", "and reports the prop kind")

	var command := RemovePropCommand.new(field, handle)
	check_true(CommandStack.commit(command), "the demolish command runs")
	check_eq(field.get_count(), 0, "the prop is gone")
	check_true(CommandStack.undo(), "undo restores it")
	check_eq(field.get_count(), 1, "exactly one prop is back")
	check_eq(field.get_record(&"prop_test").get("entry_id"), &"bench", "with its catalogue entry")

	CommandStack.clear()
	field.free()


func test_the_demolish_marquee_asks_for_every_centre_inside() -> void:
	_begin()
	var a := ZoneParcel.new()
	a.id = &"parcel_marquee_a"
	check_true(a.assign_polygon(_square(Vector2.ZERO, 5.0), 0.0), "the inside candidate has a footprint")
	var b := ZoneParcel.new()
	b.id = &"parcel_marquee_b"
	check_true(b.assign_polygon(_square(Vector2(200.0, 0.0), 5.0), 0.0), "the outside candidate has one too")
	var buildings := FakeBuildings.new()
	# b is returned by the intersection query but its centre is far outside the marquee.
	buildings.polygon_hits = [a, b, a]
	get_tree_root().add_child(buildings)
	ServiceLocator.register(&"buildings", buildings)
	var tool := DemolishTool.new()
	tool.set_option(&"gesture", 1)
	check_eq(tool.mode, DemolishTool.Mode.MARQUEE, "the gesture option switches the mode")
	var count := tool.demolish_in_polygon(_square(Vector2.ZERO, 20.0))
	check_eq(count, 1, "a duplicate is asked once and a clipped corner is dropped")
	check_eq(_requests.size(), 1, "one demolish request per target whose centre is inside")
	ServiceLocator.unregister(&"buildings", buildings)
	buildings.free()
	tool.free()
	_end()


# --- eyedropper -------------------------------------------------------------

func test_eyedropper_clones_a_blueprint_and_a_road_profile() -> void:
	var tool := EyedropperTool.new()
	var instance := BuildingInstance.new()
	instance.id = &"bld_sample"
	instance.blueprint = StockBlueprints.default_blueprint()
	var clip := tool.copy_from(instance)
	check_eq(clip.get("kind"), &"building", "a building yields a blueprint clip")
	var blueprint_clone := clip.get("clone") as BuildingBlueprint
	check_true(blueprint_clone != null, "the clip holds a blueprint")
	check_true(blueprint_clone != instance.blueprint, "it is a clone, not the placed blueprint")
	check_eq(blueprint_clone.name, instance.blueprint.name, "with the same name")

	var profile := RoadProfile.new()
	profile.display_name = "Sampled street"
	profile.sidewalk_l = 3.0
	profile.sidewalk_r = 3.0
	var segment := RoadSegment.new()
	segment.id = &"seg_sample"
	segment.profile = profile
	segment.control_points = PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)])
	var road_clip := tool.copy_from(RoadInspectTarget.wrap(segment))
	check_eq(road_clip.get("kind"), &"road", "a road yields a profile clip")
	var profile_clone := road_clip.get("clone") as RoadProfile
	check_true(profile_clone != null and profile_clone != profile, "the profile is cloned")
	check_almost(profile_clone.get_total_width(), profile.get_total_width(), 0.001, "with the same width")
	check_eq(tool.get_clip_kind(), &"road", "the last clip is readable")

	tool.free()


# --- options bar ------------------------------------------------------------

func test_options_bar_renders_every_option_kind_generically() -> void:
	var tree_root := get_tree_root()
	var tool := BarTool.new()
	tree_root.add_child(tool)
	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed != null, "ToolOptionsBar.tscn loads")
	if packed == null:
		tool.free()
		return
	var bar := packed.instantiate() as ToolOptionsBar
	tree_root.add_child(bar)
	check_true(ToolService.activate_tool(tool), "the unknown tool activates")
	bar.refresh()

	for id in [&"toggle", &"slider", &"select", &"stepper", &"button"]:
		check_true(bar.get_option_control(id) != null, "a %s control is built" % String(id))
	check_eq(bar.get_title_text(), "Bar Test", "the bar shows the tool's own name")
	check_eq(bar.get_total_cents(), -125_000, "the total is the preview's total")
	check_eq(bar.get_total_text(), EconomyManager.format_cents(-125_000), "formatted by the one formatter")
	check_true(bar.is_total_red(), "an unaffordable total is red")

	tool.affordable = true
	tool.total_cents = 0
	EventBus.tool_options_changed.emit()
	check_false(bar.is_total_red(), "an affordable total is not red")
	check_eq(bar.get_total_text(), EconomyManager.format_cents(0), "and reads the new total")

	ToolService.deactivate()
	bar.free()
	tool.free()


func test_cursor_toolbar_lists_the_four_tools_and_paint_is_disabled() -> void:
	var tree_root := get_tree_root()
	var packed := load("res://ui/CursorToolbar.tscn") as PackedScene
	check_true(packed != null, "CursorToolbar.tscn loads")
	if packed == null:
		return
	var bar := packed.instantiate() as CursorToolbar
	tree_root.add_child(bar)
	check_eq(bar.get_tool_count(), 4, "Select, Sample, Demolish and Paint")
	check_true(bar.is_tool_enabled(&"select"), "select is enabled")
	check_true(bar.is_tool_enabled(&"demolish"), "demolish is enabled")
	check_false(bar.is_tool_enabled(&"paint"), "paint waits for 0.4")

	_begin()
	var button := bar.get_tool_button(&"select")
	check_true(button != null, "the select button exists")
	if button != null:
		button.pressed.emit()
	check_true(_requests.size() >= 1, "a button asks for its tool")
	if _requests.size() >= 1:
		check_eq(_requests[_requests.size() - 1][0], &"tool:select", "on the shared tool: channel")
	_end()
	bar.free()


# --- P2.1 fix round ---------------------------------------------------------

func test_the_ghost_fill_is_translucent_and_owns_a_lane_i_shader() -> void:
	var ghost := GhostPreview.new()
	get_tree_root().add_child(ghost)
	var material := ghost.get_fill_material()
	check_true(material != null, "the ghost builds a fill material")
	if material != null:
		check_true(material.shader != null, "the fill has a shader")
		if material.shader != null:
			check_eq(
				material.shader.resource_path,
				"res://systems/interaction/ghost_preview.gdshader",
				"lane I owns its copy, not lane B's file"
			)
			check_true(material.shader.code.contains("depth_draw_never"), "depth write is off")
			check_true(material.shader.code.contains("unshaded"), "the ghost is unshaded")
	check_almost(ghost.get_fill_alpha(), 0.42, 0.001, "the fill writes the intended 42 % alpha")
	check_lt(ghost.get_fill_alpha(), 1.0, "the fill is translucent, not an opaque slab")
	ghost.free()


func test_a_click_outside_the_district_is_refused_before_the_clamp() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.snap_enabled = false
	var parcels := FakeParcels.new()
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()

	# 260 m from the centre: outside the 400 m district. The point must be refused, not
	# clamped onto the edge and placed there with its cost charged.
	tool.handle_pointer(_motion(), _hit(260.0, 0.0))
	var preview := tool.get_cost_preview()
	check_false(bool(preview.get("valid", true)), "the off-district preview is invalid")
	check_eq(str(preview.get("reason", "")), "That spot is outside the district. Move the prop inside the map.", "with the honest reason")
	check_false(tool.commit(), "a click there is refused")
	check_eq(field.get_count(), 0, "nothing was placed on the boundary")
	check_eq(EconomyManager.get_balance_cents(), balance, "and nothing was charged")
	check_eq(CommandStack.get_undo_count(), 0, "no command reached the stack")

	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	tool.free()
	field.free()


func test_the_options_bar_turns_red_on_an_invalid_preview_and_follows_it() -> void:
	var tree_root := get_tree_root()
	var tool := BarTool.new()
	tree_root.add_child(tool)
	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed != null, "ToolOptionsBar.tscn loads")
	if packed == null:
		tool.free()
		return
	var bar := packed.instantiate() as ToolOptionsBar
	tree_root.add_child(bar)
	check_true(ToolService.activate_tool(tool), "the fake tool activates")
	bar.refresh()
	check_true(bar.is_total_red(), "the unaffordable preview starts red")

	# The tool only changes its preview on pointer motion and emits no signal for it,
	# so the bar must poll the preview instead of waiting for tool_options_changed.
	tool.affordable = true
	tool.valid = false
	tool.reason = "That is on the road."
	bar._process(ToolOptionsBar.PREVIEW_POLL_SEC)
	check_eq(bar.get_total_cents(), -125_000, "the polled preview reaches the bar")
	check_true(bar.is_total_red(), "an affordable but invalid spot is red")
	check_eq(bar.get_reason_text(), "That is on the road.", "and the bar says why, in the tool's words")

	tool.valid = true
	tool.reason = ""
	tool.total_cents = -5_000
	bar._process(ToolOptionsBar.PREVIEW_POLL_SEC)
	check_eq(bar.get_total_text(), EconomyManager.format_cents(-5_000), "a changed total follows the pointer")
	check_false(bar.is_total_red(), "and a valid, affordable spot is green")
	check_eq(bar.get_reason_text(), "", "with no reason row left behind")

	ToolService.deactivate()
	bar.free()
	tool.free()


func test_the_options_bar_live_prop_count_follows_the_pointer() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.parcel_cap = 2
	tool.snap_enabled = false

	var lot_a := ZoneParcel.new()
	lot_a.id = &"lot_bar_a"
	check_true(lot_a.assign_polygon(_square(Vector2.ZERO, 10.0), 0.0), "lot A is valid")
	var lot_b := ZoneParcel.new()
	lot_b.id = &"lot_bar_b"
	check_true(lot_b.assign_polygon(_square(Vector2(100.0, 0.0), 10.0), 0.0), "lot B is valid")
	var parcels := FakeParcels.new()
	parcels.target = lot_a
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)

	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed != null, "ToolOptionsBar.tscn loads")
	if packed == null:
		ServiceLocator.unregister(&"parcels", parcels)
		parcels.free()
		tool.free()
		field.free()
		return
	var bar := packed.instantiate() as ToolOptionsBar
	tree_root.add_child(bar)
	ToolService.activate_tool(tool)

	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()
	_place_at(tool, 0.0, 0.0)
	_place_at(tool, 5.0, 0.0)
	check_eq(field.get_count(), 2, "two props fill the lot")

	parcels.target = lot_b
	tool.handle_pointer(_motion(), _hit(100.0, 0.0))
	bar._process(ToolOptionsBar.PREVIEW_POLL_SEC)
	check_eq(_stepper_label(bar, &"count"), "0 / 2", "the count follows the pointer into the empty lot")
	check_false(bar.is_total_red(), "which is affordable")

	parcels.target = lot_a
	tool.handle_pointer(_motion(), _hit(0.0, 0.0))
	bar._process(ToolOptionsBar.PREVIEW_POLL_SEC)
	check_eq(_stepper_label(bar, &"count"), "2 / 2", "and shows the full lot")
	check_true(bar.is_total_red(), "a full lot is red on hover, before the click")

	ToolService.deactivate()
	bar.free()
	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	EconomyManager.set_balance_cents(balance)
	tool.free()
	field.free()


## The rendered text of a read-only stepper ("2 / 2").
func _stepper_label(bar: ToolOptionsBar, id: StringName) -> String:
	var control := bar.get_option_control(id)
	if control == null:
		return ""
	var label := control.get_meta(&"value_label") as Label
	return label.text if label != null else ""


func test_the_road_wrapper_is_cached_so_a_road_hover_stops_refiring() -> void:
	var controller := _controller()
	var buildings := FakeBuildings.new()
	var parcels := FakeParcels.new()
	get_tree_root().add_child(buildings)
	get_tree_root().add_child(parcels)
	ServiceLocator.register(&"buildings", buildings)
	ServiceLocator.register(&"parcels", parcels)
	var segment := RoadSegment.new()
	segment.id = &"seg_hover"
	segment.profile = RoadProfile.new()
	segment.control_points = PackedVector3Array([Vector3.ZERO, Vector3(20, 0, 0)])
	controller.road_pick = func(_xz: Vector2) -> Object: return segment

	var first := controller.pick_at(Vector2(1, 1))
	var second := controller.pick_at(Vector2(1, 1))
	check_true(first is RoadInspectTarget, "a road is still wrapped as an inspectable")
	check_true(first == second, "the same segment reuses its wrapper, not a new Resource per pick")

	SelectionService.clear_hover()
	var emissions := [0]
	var listener := func(_target: Object) -> void: emissions[0] += 1
	EventBus.hover_changed.connect(listener)
	controller._set_hover(first)
	controller._set_hover(second)
	EventBus.hover_changed.disconnect(listener)
	check_eq(emissions[0], 1, "holding the pointer over a road fires hover_changed once, not 30x/s")

	SelectionService.clear_hover()
	ServiceLocator.unregister(&"buildings", buildings)
	ServiceLocator.unregister(&"parcels", parcels)
	buildings.free()
	parcels.free()
	controller.free()


func test_a_drag_over_props_is_one_undo_entry() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	for index in 3:
		check_true(field.add_prop({
			"id": StringName("prop_drag_%d" % index),
			"entry_id": &"bench",
			"position": Vector3(5.0 + 10.0 * float(index), 0.0, 0.0),
			"rotation_deg": 0.0,
			"parcel_id": &"lot_drag",
		}), "the field accepts prop %d" % index)
	var tool := DemolishTool.new()
	tree_root.add_child(tool)
	tool.prop_field = field
	tool.picker = func(xz: Vector2) -> Object:
		if xz.x < 10.0:
			return field.query_at(Vector2(5, 0))
		if xz.x < 20.0:
			return field.query_at(Vector2(15, 0))
		return field.query_at(Vector2(25, 0))
	CommandStack.clear()
	_begin()
	tool.handle_pointer(_press(true), _hit(5, 0))
	tool.handle_pointer(_motion(), _hit(15, 0))
	tool.handle_pointer(_motion(), _hit(25, 0))
	tool.handle_pointer(_press(false), _hit(25, 0))
	check_eq(_requests.size(), 0, "props go through lane I's own command, not the bus")
	check_eq(field.get_count(), 0, "the drag removed all three")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture is one undo entry")
	check_true(CommandStack.undo(), "one Ctrl+Z")
	check_eq(field.get_count(), 3, "restores the whole gesture")
	check_true(field.has_prop(&"prop_drag_0") and field.has_prop(&"prop_drag_2"), "with the same ids")
	_end()
	CommandStack.clear()
	tool.free()
	field.free()


## One Bulldoze gesture over a prop, a road, a building and a lot is one undo entry:
## the tool opens the CommandStack group and each owner's answer to the bus commits
## inside it (CR-024, option a).
func test_a_mixed_gesture_is_one_undo_entry_and_one_redo_entry() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_mixed",
		"entry_id": &"bench",
		"position": Vector3(5, 0, 0),
		"rotation_deg": 0.0,
		"parcel_id": &"lot_mixed",
	}), "the prop exists")
	var handle := field.query_at(Vector2(5, 0))
	check_true(handle is PropHandle, "the prop is pickable")

	var lot := ZoneParcel.new()
	lot.id = &"lot_mixed"
	check_true(lot.assign_polygon(_square(Vector2(35, 0), 5.0), 0.0), "the lot is valid")
	var building := BuildingInstance.new()
	building.id = &"bld_mixed"
	var segment := RoadSegment.new()
	segment.id = &"seg_mixed"
	segment.profile = RoadProfile.new()
	segment.control_points = PackedVector3Array([Vector3(10, 0, 0), Vector3(20, 0, 0)])

	var tool := DemolishTool.new()
	tree_root.add_child(tool)
	tool.prop_field = field
	tool.picker = func(xz: Vector2) -> Object:
		if xz.x < 10.0:
			return handle
		if xz.x < 20.0:
			return segment
		if xz.x < 30.0:
			return building
		return lot

	var trace: Array = []
	var answer := _answer_demolish.bind(trace)
	EventBus.action_requested.connect(answer)
	var start := EconomyManager.get_balance_cents()
	CommandStack.clear()
	tool.handle_pointer(_press(true), _hit(5, 0))
	tool.handle_pointer(_motion(), _hit(15, 0))
	tool.handle_pointer(_motion(), _hit(25, 0))
	tool.handle_pointer(_motion(), _hit(35, 0))
	tool.handle_pointer(_press(false), _hit(35, 0))
	EventBus.action_requested.disconnect(answer)

	check_eq(field.get_count(), 0, "the prop is gone")
	check_eq(trace, ["road", "building", "lot"], "each owner answered inside the gesture")
	check_eq(CommandStack.get_undo_count(), 1, "a prop, a road, a building and a lot: one undo entry")
	check_eq(EconomyManager.get_balance_cents(), start - 8_000, "the gesture charged both owner commands")
	check_true(CommandStack.undo(), "one Ctrl+Z")
	check_eq(EconomyManager.get_balance_cents(), start, "and the whole gesture is refunded, to the cent")
	check_eq(field.get_count(), 1, "the prop is back")
	check_eq(
		trace,
		["road", "building", "lot", "lot:undo", "building:undo", "road:undo"],
		"members undo in reverse order"
	)
	check_eq(CommandStack.get_redo_count(), 1, "one redo entry")
	check_true(CommandStack.redo(), "one Ctrl+Shift+Z")
	check_eq(trace.slice(6), ["road", "building", "lot"], "and redo re-applies them in commit order")
	check_eq(EconomyManager.get_balance_cents(), start - 8_000, "re-charging exactly")
	check_eq(field.get_count(), 0, "the prop is gone again")
	check_eq(CommandStack.get_undo_count(), 1, "still exactly one entry")

	CommandStack.clear()
	EconomyManager.set_balance_cents(start)
	tool.free()
	field.free()


## The same rule for the marquee, with a real RoadNetwork attached to RoadService so
## the road is covered by the marquee path too: building, lot, prop and road.
func test_a_mixed_marquee_is_one_undo_entry() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_marquee_mixed",
		"entry_id": &"bench",
		"position": Vector3(5, 0, 0),
		"rotation_deg": 0.0,
		"parcel_id": &"parcel_marquee_mixed",
	}), "the prop exists")
	var lot := ZoneParcel.new()
	lot.id = &"parcel_marquee_mixed"
	check_true(lot.assign_polygon(_square(Vector2.ZERO, 4.0), 0.0), "the lot is valid")
	var building := BuildingInstance.new()
	building.id = &"bld_marquee_mixed"
	var buildings := FakeBuildings.new()
	buildings.polygon_hits = [building]
	var parcels := FakeParcels.new()
	parcels.polygon_hits = [lot]
	tree_root.add_child(buildings)
	tree_root.add_child(parcels)
	ServiceLocator.register(&"buildings", buildings)
	ServiceLocator.register(&"parcels", parcels)

	# A real road whose midpoint (20, 0) is inside the marquee, so the road loop in
	# DemolishTool.targets_in_polygon() runs against lane R's own network.
	var network := RoadNetwork.new()
	tree_root.add_child(network)
	var profile := RoadProfile.new()
	profile.sidewalk_l = 2.0
	profile.sidewalk_r = 2.0
	var from_node := network.add_node(Vector3(10, 0, 0))
	var to_node := network.add_node(Vector3(30, 0, 0))
	check_true(network.add_segment(from_node.id, to_node.id, profile) != null, "the test road exists")
	RoadService.set_network(network)

	var tool := DemolishTool.new()
	tree_root.add_child(tool)
	tool.prop_field = field
	tool.prop_collector = Callable(field, &"handles_in_polygon")
	tool.set_option(&"gesture", 1)
	var trace: Array = []
	var answer := _answer_demolish.bind(trace)
	EventBus.action_requested.connect(answer)
	var start := EconomyManager.get_balance_cents()
	CommandStack.clear()
	# The real gesture path: the press opens the group, the release hands the polygon
	# to demolish_in_polygon(), which must reuse that group, not nest a second one.
	tool.handle_pointer(_press(true), _hit(0, 0))
	tool.set_marquee_polygon(_square(Vector2.ZERO, 20.0))
	tool.handle_pointer(_press(false), _hit(0, 0))
	EventBus.action_requested.disconnect(answer)

	check_false(CommandStack.is_group_open(), "the release closed the group the press opened")
	check_eq(trace.size(), 3, "the marquee asked for the building, the lot and the road")
	check_eq(trace, ["building", "lot", "road"], "every owner answered inside the marquee")
	check_eq(CommandStack.get_undo_count(), 1, "the whole marquee is one undo entry")
	check_eq(EconomyManager.get_balance_cents(), start - 8_000, "both owner commands were charged")
	check_true(CommandStack.undo(), "one Ctrl+Z")
	check_eq(field.get_count(), 1, "the prop is back")
	check_eq(EconomyManager.get_balance_cents(), start, "and the treasury is restored exactly")
	check_eq(
		trace,
		["building", "lot", "road", "road:undo", "lot:undo", "building:undo"],
		"members undo newest first"
	)
	check_eq(CommandStack.get_redo_count(), 1, "exactly one redo entry")
	check_true(CommandStack.redo(), "one Ctrl+Shift+Z")
	check_eq(field.get_count(), 0, "redo re-applies the whole marquee")
	check_eq(trace.slice(6), ["building", "lot", "road"], "in commit order")
	check_eq(EconomyManager.get_balance_cents(), start - 8_000, "re-charging exactly")
	check_eq(CommandStack.get_undo_count(), 1, "and the gesture is one entry again")

	RoadService.set_network(null)
	CommandStack.clear()
	EconomyManager.set_balance_cents(start)
	ServiceLocator.unregister(&"buildings", buildings)
	ServiceLocator.unregister(&"parcels", parcels)
	buildings.free()
	parcels.free()
	network.free()
	tool.free()
	field.free()


## The owner's side of the bus, for the two tests above: one command per target,
## committed through the stack while the tool's group is open.
func _answer_demolish(action_id: StringName, target: Object, trace: Array) -> void:
	if action_id != &"demolish":
		return
	if target is RoadSegment:
		CommandStack.commit(OwnerDemolish.new(&"road", -5_000, trace))
	elif target is BuildingInstance:
		CommandStack.commit(OwnerDemolish.new(&"building", -3_000, trace))
	elif target is ZoneParcel:
		CommandStack.commit(OwnerDemolish.new(&"lot", 0, trace))


## The ways a stroke can end without a release all close the group: cancel (Esc) and
## deactivate (tool switch or mode change). A leaked group would leave every later
## Ctrl+Z returning false, so the entry must exist and the group must be closed.
func test_cancel_and_deactivate_close_the_gesture_group() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	check_true(field.add_prop({
		"id": &"prop_cancel",
		"entry_id": &"bench",
		"position": Vector3(5, 0, 0),
		"rotation_deg": 0.0,
		"parcel_id": &"",
	}), "the prop exists")
	var tool := DemolishTool.new()
	tree_root.add_child(tool)
	tool.prop_field = field
	tool.picker = func(_xz: Vector2) -> Object: return field.query_at(Vector2(5, 0))
	CommandStack.clear()

	tool.handle_pointer(_press(true), _hit(5, 0))
	check_true(CommandStack.is_group_open(), "the press opened the gesture group")
	check_eq(field.get_count(), 0, "and removed the prop")
	tool.cancel()
	check_false(CommandStack.is_group_open(), "cancel closes the group")
	check_eq(CommandStack.get_undo_count(), 1, "with the gesture as one undo entry")
	check_true(CommandStack.undo(), "which Ctrl+Z still reverses")
	check_eq(field.get_count(), 1, "the prop is back")

	tool.handle_pointer(_press(true), _hit(5, 0))
	check_true(CommandStack.is_group_open(), "the second press opened a group")
	tool.deactivate()
	check_false(CommandStack.is_group_open(), "deactivate closes it")
	check_eq(CommandStack.get_undo_count(), 1, "one entry for the second gesture")
	check_true(CommandStack.undo(), "and it undoes")
	check_eq(field.get_count(), 1, "the prop is back again")

	CommandStack.clear()
	tool.free()
	field.free()


func test_a_marquee_that_hits_the_cap_says_so() -> void:
	_begin()
	var buildings := FakeBuildings.new()
	var hits: Array = []
	for index in DemolishTool.MAX_MARQUEE_TARGETS + 3:
		var building := BuildingInstance.new()
		building.id = StringName("bld_cap_%d" % index)
		hits.append(building)
	buildings.polygon_hits = hits
	get_tree_root().add_child(buildings)
	ServiceLocator.register(&"buildings", buildings)
	var toasts: Array = []
	var listener := func(severity: int, message: String) -> void: toasts.append([severity, message])
	EventBus.toast.connect(listener)
	var tool := DemolishTool.new()
	tool.set_option(&"gesture", 1)
	var count := tool.demolish_in_polygon(_square(Vector2.ZERO, 20.0))
	EventBus.toast.disconnect(listener)
	check_eq(count, DemolishTool.MAX_MARQUEE_TARGETS, "the marquee stops at the cap")
	check_eq(_requests.size(), DemolishTool.MAX_MARQUEE_TARGETS, "one request per kept target")
	check_eq(toasts.size(), 1, "the clip is announced, not silent")
	if toasts.size() == 1:
		check_eq(int(toasts[0][0]), 1, "as a warning")
		check_true(str(toasts[0][1]).contains("64"), "naming the cap")
	ServiceLocator.unregister(&"buildings", buildings)
	buildings.free()
	_requests.clear()
	tool.free()
	_end()


func test_a_prop_cannot_be_stacked_on_another() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.snap_enabled = false
	var parcel := ZoneParcel.new()
	parcel.id = &"lot_stack"
	check_true(parcel.assign_polygon(_square(Vector2.ZERO, 40.0), 0.0), "the test lot is valid")
	var parcels := FakeParcels.new()
	parcels.target = parcel
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()

	_place_at(tool, 0.0, 0.0)
	check_eq(field.get_count(), 1, "the first bench is placed")
	tool.handle_pointer(_motion(), _hit(0.2, 0.0))
	var preview := tool.get_cost_preview()
	check_false(bool(preview.get("valid", true)), "a second prop on the same footprint is invalid")
	check_true(str(preview.get("reason", "")).length() > 0, "with a reason")
	check_false(tool.commit(), "and the click is refused")
	check_eq(field.get_count(), 1, "one prop, not two")
	check_eq(balance - EconomyManager.get_balance_cents(), PropCatalog.cost_cents(&"bench"), "charged once")

	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	EconomyManager.set_balance_cents(balance)
	tool.free()
	field.free()


func test_a_prop_outside_every_lot_is_capped_too() -> void:
	var tree_root := get_tree_root()
	var field := PropField.new()
	tree_root.add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	tree_root.add_child(tool)
	tool.setup(field, null)
	tool.loose_cap = 2
	tool.snap_enabled = false
	var parcels := FakeParcels.new()
	tree_root.add_child(parcels)
	ServiceLocator.register(&"parcels", parcels)
	var balance := EconomyManager.get_balance_cents()
	CommandStack.clear()

	_place_at(tool, 0.0, 0.0)
	_place_at(tool, 5.0, 0.0)
	check_eq(field.get_count(), 2, "two loose props are allowed")
	tool.handle_pointer(_motion(), _hit(10.0, 0.0))
	var preview := tool.get_cost_preview()
	check_false(bool(preview.get("valid", true)), "the third is refused instead of uncapped")
	check_true(str(preview.get("reason", "")).contains("2"), "with the cap in the reason")
	check_false(tool.commit(), "and no command runs")
	check_eq(field.get_count(), 2, "still two")

	ServiceLocator.unregister(&"parcels", parcels)
	parcels.free()
	CommandStack.clear()
	EconomyManager.set_balance_cents(balance)
	tool.free()
	field.free()


func test_bulldozing_a_road_names_it_from_its_profile() -> void:
	var tool := DemolishTool.new()
	var segment := RoadSegment.new()
	segment.id = &"seg_name"
	var profile := RoadProfile.new()
	profile.display_name = "Cobble Lane"
	segment.profile = profile
	segment.control_points = PackedVector3Array([Vector3.ZERO, Vector3(10, 0, 0)])
	tool.picker = func(_xz: Vector2) -> Object: return segment
	tool.handle_pointer(_motion(), _hit(1, 0))
	var preview := tool.get_cost_preview()
	var items: Array = preview.get("items", [])
	check_eq(items.size(), 1, "one row for the hovered road")
	if items.size() == 1:
		check_true(str((items[0] as Dictionary).get("label", "")).contains("Cobble Lane"), "the row names the road, not \"it\"")
	tool.free()


func test_options_bar_pushes_a_changed_control_back_to_the_tool() -> void:
	var tree_root := get_tree_root()
	var tool := BarTool.new()
	tree_root.add_child(tool)
	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed != null, "ToolOptionsBar.tscn loads")
	if packed == null:
		tool.free()
		return
	var bar := packed.instantiate() as ToolOptionsBar
	tree_root.add_child(bar)
	check_true(ToolService.activate_tool(tool), "the fake tool activates")
	bar.refresh()

	var stepper := bar.get_option_control(&"stepper")
	check_true(stepper != null, "the stepper exists")
	if stepper != null:
		var plus := stepper.get_meta(&"plus") as Button
		check_true(plus != null, "the stepper has a plus button")
		if plus != null:
			plus.pressed.emit()
		check_almost(float(tool.applied.get(&"stepper", 0.0)), 4.0, 0.001, "the plus reached set_option")

	var picker := bar.get_option_control(&"select") as OptionButton
	check_true(picker != null, "the select exists")
	if picker != null:
		picker.item_selected.emit(1)
	check_eq(int(tool.applied.get(&"select", -1)), 1, "the picker reached set_option")

	var toggle := bar.get_option_control(&"toggle") as CheckButton
	check_true(toggle != null, "the toggle exists")
	if toggle != null:
		toggle.toggled.emit(false)
	check_false(bool(tool.applied.get(&"toggle", true)), "the toggle reached set_option")

	var slider_box := bar.get_option_control(&"slider")
	check_true(slider_box != null, "the slider exists")
	if slider_box != null:
		var slider := slider_box.get_child(0) as HSlider
		check_true(slider != null, "the slider control is the first child")
		if slider != null:
			slider.value = 5.0
		check_almost(float(tool.applied.get(&"slider", 0.0)), 5.0, 0.001, "the slider reached set_option")
		for button in slider_box.find_children("*", "Button", false, false):
			check_true(button.custom_minimum_size.x >= 44 and button.custom_minimum_size.y >= 44, "large slider adjustment")
			button.pressed.emit()
			var expected := 4.0 if button.text == "−" else 5.0
			check_almost(float(tool.applied[&"slider"]), expected, 0.001, "one step per click")
		check_eq(slider_box.find_children("*", "Button", false, false).size(), 2, "adjust without dragging")

	ToolService.deactivate()
	bar.free()
	tool.free()


## P5.5: the bar used to sit 12 px above the bottom bar, inside the flyout's 250 px
## drawer, so it covered the District/Zones tab row at every UI scale. It now reads the
## drawer's real rect from the HUD and docks in the free band above it. The cases are
## the two acceptance windows at 80/100/150 %, at the factor GameSettings will apply.
## A scale is clamped to GameSettings.MIN_LOGICAL_WIDTH (1120 px), so 150 % needs
## 1680 px of window width and a 1280 px window applies 114 %, not 150 %.
func test_the_options_bar_docks_clear_of_the_flyout_and_the_bottom_bar() -> void:
	var root := get_tree_root()
	var packed_hud := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed_hud != null, "HUDRoot.tscn loads")
	var packed_bar := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	check_true(packed_bar != null, "ToolOptionsBar.tscn loads")
	if packed_hud == null or packed_bar == null:
		return
	# Arm the tool before the HUD exists and disarm it after the HUD is freed: the HUD's
	# audio hooks play a cue on tool_activated/deactivated, and a playback freed with the
	# tree is noise in a filtered run.
	var tool := BarTool.new()
	root.add_child(tool)
	check_true(ToolService.activate_tool(tool), "the fake tool activates")
	var hud := packed_hud.instantiate() as Control
	root.add_child(hud)
	var bar := packed_bar.instantiate() as ToolOptionsBar
	hud.add_child(bar)
	bar.refresh()
	var flyout := hud.get_node_or_null(^"FlyoutDrawer") as Control
	var bottom := hud.get_node_or_null(^"BottomBar") as Control
	check_true(flyout != null, "the HUD names its drawer FlyoutDrawer")
	check_true(bottom != null, "the HUD names its bar BottomBar")
	if flyout == null or bottom == null:
		bar.free()
		hud.free()
		ToolService.deactivate()
		tool.free()
		root.content_scale_factor = 1.0
		return

	# The HUD is anchored full rect with grow BOTH, so pinning it to its top-left keeps
	# the test's logical viewport from shifting the whole HUD on a size change.
	hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	hud.grow_horizontal = Control.GROW_DIRECTION_END
	hud.grow_vertical = Control.GROW_DIRECTION_END
	hud.size = Vector2(1280, 720)
	hud.position = Vector2.ZERO
	hud.layout_for_size(Vector2(1280, 720))

	# Lifecycle first: the dock must follow the drawer's own open/close signals, never a
	# test-only layout call. Removing the visibility_changed connection in _bind_host()
	# fails the open assertions (the bar would stay in the bottom slot, under the drawer).
	flyout.call(&"open_with", &"data")
	flyout.call(&"advance_transition", 0.08)
	check_false(bar.get_bar_rect().intersects(flyout.get_global_rect()), "mid-open: the bar clears the drawer")
	flyout.call(&"advance_transition", 0.2)
	check_false(bar.get_bar_rect().intersects(flyout.get_global_rect()), "open: the bar clears the drawer")
	check_false(bar.get_bar_rect().intersects(bottom.get_global_rect()), "open: the bar clears the bottom bar")

	flyout.call(&"close")
	flyout.call(&"advance_transition", 0.08)
	check_false(bar.get_bar_rect().intersects(flyout.get_global_rect()), "mid-close: the bar stays above the drawer")
	flyout.call(&"advance_transition", 0.2)
	check_false(flyout.visible, "the drawer hides when the close finishes")
	check_false(bar.get_bar_rect().intersects(bottom.get_global_rect()), "closed: the bar clears the bottom bar")
	check_lt(bar.get_bar_rect().end.y, bottom.get_global_rect().position.y + 1.0, "closed: the bar sits above it")

	# The acceptance sizes. GameSettings clamps a scale to the window (MIN_LOGICAL_WIDTH):
	# 150 % needs 1680 px of width, so a 1280 px window shows 114 %. Measure the factor
	# the engine applies — the raw 853 x 480 layout is a size no player can reach.
	var clamped := GameSettings.factor_for(150, 1280.0)
	check_lt(clamped, 1.5, "150 %% is clamped on a 1280 px window (%.3f)" % clamped)
	check_almost(
		clamped * GameSettings.MIN_LOGICAL_WIDTH, 1280.0, 0.01,
		"the clamp keeps the HUD at its minimum logical width"
	)
	check_eq(GameSettings.factor_for(150, 2560.0), 1.5, "a 2560 px window can show 150 %")
	for window: Vector2 in [Vector2(1280, 720), Vector2(2560, 1440)]:
		for percent: int in [80, 100, 150]:
			var factor := GameSettings.factor_for(percent, window.x)
			var logical := window / factor
			hud.size = logical
			hud.position = Vector2.ZERO
			hud.layout_for_size(logical)
			flyout.call(&"open_with", &"data")
			flyout.call(&"finish_transition")
			var label := "%d %% of %dx%d (%.0f x %.0f logical)" % [
				percent, int(window.x), int(window.y), logical.x, logical.y
			]
			var bar_rect := bar.get_bar_rect()
			var flyout_rect := flyout.get_global_rect()
			var bottom_rect := bottom.get_global_rect()
			check_false(bar_rect.intersects(flyout_rect), "%s: the bar clears the flyout" % label)
			check_false(bar_rect.intersects(bottom_rect), "%s: the bar clears the bottom bar" % label)
			check_true(bar_rect.position.y >= 0.0, "%s: the bar stays on screen" % label)
			check_true(bar_rect.end.y <= logical.y + 0.5, "%s: the bar stays inside the HUD" % label)
			check_lt(
				bar_rect.size.y,
				flyout_rect.position.y + 1.0,
				"%s: the bar fits above the drawer (bar %.0f px, drawer top %.0f px)" % [
					label, bar_rect.size.y, flyout_rect.position.y
				]
			)

	bar.free()
	hud.free()
	ToolService.deactivate()
	tool.free()
	root.content_scale_factor = 1.0
