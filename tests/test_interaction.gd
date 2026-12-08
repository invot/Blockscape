extends "res://tests/TestCase.gd"
## Lane I: the Bulldoze tool. It picks and asks; the owning lanes remove (their own tests
## cover the commands). skills/11 §9-10.

var _requests: Array = []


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


func _press(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	return event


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


func test_interaction_root_arms_from_the_flyout_and_leaves_the_fallbacks_alone() -> void:
	_begin()
	var packed := load("res://systems/interaction/InteractionRoot.tscn") as PackedScene
	check_true(packed != null, "InteractionRoot.tscn loads (contract §10 list)")
	if packed == null:
		_end()
		return
	var root := packed.instantiate() as InteractionRoot
	get_tree_root().add_child(root)
	check_true(ServiceLocator.get_service(&"interaction") == null, "it does not claim the pointer for every lane")
	EventBus.action_requested.emit(&"tool:demolish", null)
	check_true(ToolService.get_active_tool() == root.demolish_tool, "the Bulldoze tile arms the tool")
	ToolService.deactivate()
	root.free()
	_end()
