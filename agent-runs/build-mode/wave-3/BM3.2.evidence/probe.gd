extends SceneTree
## BM3.2 windowed probe: synthetic input through the real Main scene, screenshots to <out dir>.
## Run: godot --path . -s res://agent-runs/build-mode/wave-3/BM3.2.evidence/probe.gd -- <out dir>
var main: Node
var controller: Node
var camera: Node
var tools: Node
var stack: Node
var at := Vector2.ZERO
var mask := 0
var shift := false
var ctrl := false
var bad := 0

func _initialize() -> void:
	await process_frame
	main = (load("res://scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(40)
	var services: Node = root.get_node("ServiceLocator")
	controller = services.get_service(&"interaction")
	camera = main.get_node("%RTSCamera3D")
	camera.edge_pan_enabled = false
	tools = root.get_node("ToolService")
	stack = root.get_node("CommandStack")
	var state: Node = root.get_node("GameState")
	var bus: Node = root.get_node("EventBus")
	var registry: Object = services.get_service(&"buildings")
	var parcels: Object = services.get_service(&"parcels")
	var field: Object = controller.prop_field
	parcels.add_community(_box(-60, -40, 120, 100), "Probe", &"probe")
	for spot: Vector2 in [Vector2(-24, -14), Vector2(0, -14), Vector2(24, -14), Vector2(-24, 14)]:
		var lot: Object = load("res://data/ZoneParcel.gd").new()
		lot.id = StringName("lot_%d_%d" % [spot.x, spot.y])
		lot.assign_polygon(_box(spot.x - 11, spot.y - 11, 22, 22))
		_ok("lot %s" % lot.id, parcels.add_parcel(lot))
	state.set_mode(state.Mode.BUILD)
	tools.deactivate()
	await _frames(10)
	var stock: Script = load("res://systems/building_editor/StockBlueprints.gd")
	var kind: Script = load("res://data/BuildingInstance.gd")
	var designs: Array = stock.all()
	for i in 3:
		var house: Object = kind.new()
		house.id = StringName("probe_%d" % i)
		house.blueprint = designs[i % designs.size()].duplicate_blueprint()
		house.blueprint_id = house.blueprint.id
		house.transform.origin = Vector3(-24 + i * 24, _height(-24 + i * 24, -14), -14)
		house.parcel_id = StringName("lot_%d_-14" % (-24 + i * 24))
		_ok("house %d stands (%s, %.1f m)" % [i, house.blueprint.name, house.blueprint.total_height()], registry.add(house))
		parcels.assign_building(house.parcel_id, house.id)
	for i in 3:
		field.add_prop({"id": StringName("bin_%d" % i), "entry_id": &"bin", "rotation_deg": 0.0,
			"parcel_id": &"", "position": Vector3(-8.0 + i * 4, _height(-8.0 + i * 4, 4), 4)})
	camera.set_view(Vector3(0, 0, 0), 20.0, 50.0, 40.0)
	await _frames(60)
	# Picking by the wall.
	var tall: Object = registry.get_instance(&"probe_1")
	var wall: Vector3 = tall.transform.origin + Vector3(0, tall.blueprint.total_height() * 0.8, 0)
	_click(camera.unproject_position(wall))
	_ok("a click on the upper part selects the building", root.get_node("SelectionService").get_selected() == tall)
	# Group by rectangle.
	shift = true
	_move(_px(-14, 0)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(0, 6)); _move(_px(6, 10))
	await _frames(4)
	_shot("1_marquee")
	_button(MOUSE_BUTTON_LEFT, false)
	shift = false
	controller.clear_group()
	root.get_node("SelectionService").clear_selection()
	# Mid-screen, a plain click first: the card opens beside the prop, not over its neighbours.
	await _frames(40)
	_click(_px(0, 4)); await _frames(40)
	var card: Control = main.find_child("InspectorCard", true, false)
	print("  card at ", card.get_global_rect(), " prop at ", _px(0, 4))
	_ok("the card opens at the prop", card.visible and card.get_global_rect().position.distance_to(_px(0, 4)) < 60.0)
	for x: float in [-4.0, -8.0]:
		_move(_px(x, 4))
		_ok("the card leaves the bin at %d free" % int(x), root.gui_get_hovered_control().name == &"ViewportHost")
	shift = true
	_click(_px(-4, 4)); await _frames(40)
	_click(_px(-8, 4)); await _frames(40)
	shift = false
	_ok("three bins picked in mid-screen", controller.get_group().size() == 3)
	_shot("2a_group")
	controller.clear_group()
	root.get_node("SelectionService").clear_selection()
	camera.set_view(Vector3(16, 0, 6), 20.0, 50.0, 40.0)
	await _frames(60)
	shift = true
	_click(_px(0, 4)); await _frames(40)
	_click(_px(-4, 4)); await _frames(40)
	_click(_px(-8, 4)); await _frames(40)
	shift = false
	_ok("three bins picked", controller.get_group().size() == 3)
	await _frames(4)
	# Ctrl-drag, held.
	stack.clear()
	ctrl = true
	_move(_px(-8, 4)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(-8, 7)); _move(_px(-7.8, 12.3))
	await _frames(4)
	_shot("2b_copy_group")
	_button(MOUSE_BUTTON_LEFT, false)
	ctrl = false
	_ok("three copies in one step", field.get_count() == 6 and stack.get_undo_count() == 1)
	root.get_node("SelectionService").clear_selection()
	await _frames(30)
	# Middle drag while a copy is held still orbits.
	ctrl = true
	_move(_px(-8, 12)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(-6, 18))
	var yaw: float = camera.global_rotation.y
	_button(MOUSE_BUTTON_MIDDLE, true); _move(at + Vector2(60, 0)); await _frames(20)
	_ok("the camera still orbits", absf(camera.global_rotation.y - yaw) > 0.05)
	_button(MOUSE_BUTTON_MIDDLE, false)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	mask = 0; ctrl = false
	_ok("focus loss drops the copy", field.get_count() == 6 and not controller.has_held_gesture())
	camera.set_view(Vector3(0, 0, 0), 20.0, 50.0, 40.0)
	await _frames(60)
	root.get_node("SelectionService").clear_selection()
	await _frames(30)
	# A building copy.
	ctrl = true
	var count: int = registry.get_count()
	_move(_px(-24, -14)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(-24, 0)); _move(_px(-24, 16))
	await _frames(4)
	_shot("3_copy_building")
	_button(MOUSE_BUTTON_LEFT, false)
	ctrl = false
	_ok("a fourth building", registry.get_count() == count + 1)
	_ok("no tool left behind", tools.get_active_tool() == null)
	# Repeated props, a guide, then Shift across a panel.
	bus.action_requested.emit(&"tool:prop", null)
	await _frames(6)
	field.add_prop({"id": &"off", "entry_id": &"bin", "rotation_deg": 0.0, "parcel_id": &"",
		"position": Vector3(12.4, _height(12.4, 4.3), 4.3)})
	_move(_px(12.5, 12))
	await _frames(4)
	_shot("4_guide")
	var tool: Node = tools.get_active_tool()
	_ok("lined up off the grid", absf(tool._preview["position"].x - 12.4) < 0.01)
	shift = true
	_move(_px(12.8, 12))
	var freed: Vector3 = tool._preview["position"]
	shift = false
	_move(at + Vector2(1, 0))
	_ok("Shift up: moved %.3f m" % freed.distance_to(tool._preview["position"]), freed.distance_to(tool._preview["position"]) < 0.15)
	tools.deactivate()
	root.get_node("SelectionService").clear_selection()
	await _frames(30)
	# A bulldoze drag that loses focus.
	bus.action_requested.emit(&"tool:demolish", null)
	await _frames(4)
	var before: int = field.get_count()
	var money: int = root.get_node("EconomyManager").get_balance_cents()
	stack.clear()
	_move(_px(-8, 4)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(-4, 4)); _move(_px(0, 4))
	_ok("bulldozed three", field.get_count() == before - 3)
	root.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	mask = 0
	_ok("focus loss put them back, no step, no money", field.get_count() == before and not stack.can_undo()
		and money == root.get_node("EconomyManager").get_balance_cents())
	tools.deactivate()
	root.get_node("EconomyManager").is_infinite_funds = true # the scene has spent its money by now
	# A house with a garage: Relocate shows and moves both, Ctrl-drag copies both.
	for spot: Array in [[&"estate", -45.0], [&"empty", 5.0]]:
		var lot: Object = load("res://data/ZoneParcel.gd").new()
		lot.id = spot[0]
		lot.assign_polygon(_box(spot[1], 26, 40, 32))
		_ok("lot %s" % lot.id, parcels.add_parcel(lot))
	var property: Script = load("res://systems/building_editor/build_mode/bm3_1_b/BuildingProperty.gd")
	var parts := []
	for row: Array in [["House", -33.0], ["Garage", -15.0]]:
		var design: Object = stock.find(&"stock_cottage").duplicate_blueprint()
		design.name = row[0]
		parts.append({"kind": &"new", "blueprint": design, "anchor": Vector2(row[1], 42), "rotation": 0.0,
			"snap": false, "parcel_id": &"estate", "registry": registry, "terrain": root.get_node("TerrainService")})
	var request := {"parts": parts}
	var quote: Dictionary = property.quote(request)
	request["acknowledged"] = quote["codes"]
	request["acknowledged_revision"] = quote["issue_revision"]
	_ok("house and garage built %s" % quote["reason"], stack.commit(property.command(request)))
	var home: Object = registry.get_instance(parcels.get_parcel(&"estate").get_building_ids()[0])
	camera.set_view(Vector3(0, 0, 40), 0.0, 55.0, 55.0)
	await _frames(60)
	count = registry.get_count()
	stack.clear()
	bus.action_requested.emit(&"relocate", home)
	await _frames(4)
	_move(_px(17, 42)); await _frames(4)
	tool = tools.get_active_tool()
	_ok("Relocate is armed", tool != null and tool.is_relocating())
	if tool != null and not (tool.placement["quote"]["unacknowledged"] as Array).is_empty():
		tool.acknowledge_advisories()
	await _frames(4)
	_shot("5_move_property")
	print("  move: ", tool.placement.get("reason", ""), " parts ", tool.placement["quote"]["parts"].size())
	_click(_px(17, 42))
	await _frames(4)
	_ok("both moved in one step", parcels.get_parcel(&"empty").get_building_ids().size() == 2
		and parcels.get_parcel(&"estate").get_building_ids().is_empty() and stack.get_undo_count() == 1)
	stack.undo()
	_ok("undo brings both back", parcels.get_parcel(&"estate").get_building_ids().size() == 2)
	tools.deactivate()
	root.get_node("SelectionService").clear_selection()
	await _frames(40)
	ctrl = true
	_move(_px(-33, 42)); _button(MOUSE_BUTTON_LEFT, true); _move(_px(-10, 42)); _move(_px(25, 42))
	tool = tools.get_active_tool()
	if tool != null and not (tool.placement["quote"]["unacknowledged"] as Array).is_empty():
		tool.acknowledge_advisories()
	await _frames(4)
	_shot("6_copy_property")
	_button(MOUSE_BUTTON_LEFT, false)
	ctrl = false
	_ok("the copy has its own garage", registry.get_count() == count + 2)
	tools.deactivate()
	# Zoomed out, and what picking costs.
	camera.set_view(Vector3(0, 0, 0), 20.0, 60.0, 250.0)
	await _frames(60)
	_click(_px(-8, 4) + Vector2(3, 0))
	var got: Object = root.get_node("SelectionService").get_selected()
	_ok("a bin is picked from 250 m", got != null and got.get_inspect_kind() == &"prop")
	var start := Time.get_ticks_usec()
	for i in 200: controller.pick(controller._ground_hit(_px(-20 + i * 0.2, -10)))
	print("  pick: %.3f ms each" % ((Time.get_ticks_usec() - start) / 200000.0))
	print("PROBE failures: ", bad)
	quit(1 if bad else 0)

func _ok(what: String, passed: bool) -> void:
	bad += 0 if passed else 1
	print("  ", "ok   " if passed else "FAIL ", what)

func _box(x: float, z: float, w: float, h: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x, z), Vector2(x + w, z), Vector2(x + w, z + h), Vector2(x, z + h)])

func _height(x: float, z: float) -> float:
	return root.get_node("TerrainService").get_height_at(x, z)

func _px(x: float, z: float) -> Vector2:
	return camera.unproject_position(Vector3(x, _height(x, z), z))

func _frames(count: int) -> void:
	for i in count: await process_frame

func _shot(title: String) -> void:
	if DisplayServer.get_name() == "headless": return
	var image := root.get_texture().get_image()
	image.resize(1280, int(1280.0 * image.get_height() / image.get_width()))
	image.save_jpg(OS.get_cmdline_user_args()[0].path_join(title + ".jpg"), 0.8)

func _click(to: Vector2) -> void:
	_move(to); _button(MOUSE_BUTTON_LEFT, true); _button(MOUSE_BUTTON_LEFT, false)

func _move(to: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = to; event.global_position = to; event.relative = to - at; event.button_mask = mask
	event.shift_pressed = shift; event.ctrl_pressed = ctrl
	at = to
	root.push_input(event, true)

func _button(index: int, pressed: bool) -> void:
	var bit := 1 << (index - 1)
	mask = mask | bit if pressed else mask & ~bit
	var event := InputEventMouseButton.new()
	event.position = at; event.global_position = at
	event.button_index = index; event.button_mask = mask; event.pressed = pressed
	event.shift_pressed = shift; event.ctrl_pressed = ctrl
	root.push_input(event, true)
