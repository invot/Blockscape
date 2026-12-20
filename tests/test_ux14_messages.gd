extends "res://tests/TestCase.gd"
## UX1.4 — player-facing messages. Every rewritten refusal names the cause and the
## next step, in plain player words, and never exposes an error code, internal id,
## class name or banned developer word. Failures that happen at a place post
## EventBus.notice_posted with `focus` set to that place. Headless: no scene.

const PIXELS_PER_METRE := 4.0


class RoadEdges extends RefCounted:
	var edges: Array = []

	func query_edges_in_rect(_rect: Rect2) -> Array:
		return edges

	func get_segment(_segment_id: StringName) -> Resource:
		return null


class FakeParcels extends RefCounted:
	var rows: Array = []

	func get_parcels() -> Array:
		return rows


var _notices: Array[Dictionary] = []
var _toasts: Array = []


func _begin() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	Ids.reset()
	GridManager.reset()
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	_notices.clear()
	_toasts.clear()
	if not EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.connect(_on_notice)
	if not EventBus.toast.is_connected(_on_toast):
		EventBus.toast.connect(_on_toast)


func _end() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	if EventBus.notice_posted.is_connected(_on_notice):
		EventBus.notice_posted.disconnect(_on_notice)
	if EventBus.toast.is_connected(_on_toast):
		EventBus.toast.disconnect(_on_toast)
	_notices.clear()
	_toasts.clear()


func _on_notice(notice: Dictionary) -> void:
	_notices.append(notice)


func _on_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _assert_notice(text: String, severity: int, with_focus: bool = true) -> void:
	check_false(_notices.is_empty(), "a notice was posted for: %s" % text)
	if _notices.is_empty():
		return
	var notice := _notices[_notices.size() - 1]
	var got := str(notice.get("text", ""))
	check_eq(got, text, "message text")
	check_eq(int(notice.get("severity", -1)), severity, "message severity")
	_check_player_words(got)
	if with_focus:
		var focus: Variant = notice.get("focus", null)
		check_true(focus is Vector3, "failure with a place carries a Vector3 focus: %s" % got)
		if focus is Vector3:
			check_false((focus as Vector3).is_equal_approx(Vector3.ZERO), "focus sits at the failure's place: %s" % got)


func _check_player_words(text: String) -> void:
	check_true(text.ends_with("."), "message ends as a sentence: %s" % text)
	var lower := text.to_lower()
	for word in ["registry", "service", "profile library", "not ready", "error", "landscape"]:
		check_false(lower.contains(word), "banned word '%s' in: %s" % [word, text])
	var code_regex := RegEx.new()
	code_regex.compile("[\\[\\(]\\s*[0-9]+\\s*[\\]\\)]")
	check_true(code_regex.search(text) == null, "no digits-in-brackets code in: %s" % text)
	check_false(text.contains("_"), "no internal identifier in: %s" % text)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _make_manager() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _network() -> RoadNetwork:
	var net := RoadNetwork.new()
	get_tree_root().add_child(net)
	return net


func _line(net: RoadNetwork, from: Vector3, to: Vector3, profile: RoadProfile) -> void:
	var start := net.add_node(from)
	var end := net.add_node(to)
	net.add_segment(start.id, end.id, profile)


func _rect(x: float, z: float, width: float, height: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x, z),
		Vector2(x + width, z),
		Vector2(x + width, z + height),
		Vector2(x, z + height),
	])


func _box(width: float, depth: float) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"ux14_box"
	blueprint.name = "UX14 Box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(pressed: bool, at: Vector2 = Vector2.ZERO) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at * PIXELS_PER_METRE
	event.global_position = event.position
	return event


func _motion(at: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.position = at * PIXELS_PER_METRE
	event.global_position = event.position
	return event


func _road_press(tool: RoadTool, x: float, z: float) -> bool:
	return tool.handle_pointer(_button(true), _hit(x, z))


func _parcel_drag(tool: ParcelTool, from: Vector2, to: Vector2) -> void:
	tool.handle_pointer(_button(true, from), _hit(from.x, from.y))
	tool.handle_pointer(_motion(to), _hit(to.x, to.y))
	tool.handle_pointer(_button(false, to), _hit(to.x, to.y))


# --- money: one shared whole-§ sentence -------------------------------------


func test_a_road_out_of_money_uses_the_shared_sentence() -> void:
	_begin()
	EconomyManager.set_balance_cents(123_450)
	var net := _network()
	var plan := {"ok": true, "charge_cents": 5_000_000, "end_position": Vector3(12.0, 0.0, 34.0)}
	var command := RoadCommand.new(net, plan)
	check_false(command.execute(), "the road is refused when the treasury is short")
	_assert_notice("Not enough money: this costs § 50,000 and you have § 1,234.", 1)
	check_eq(EconomyManager.get_balance_cents(), 123_450, "nothing was charged")
	_dispose(net)
	_end()


func test_a_lot_out_of_money_uses_the_shared_sentence() -> void:
	_begin()
	EconomyManager.set_balance_cents(250_000)
	var manager := _make_manager()
	var parcel := ZoneParcel.new()
	parcel.id = Ids.next(&"parcel")
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	parcel.assign_polygon(_rect(0.0, 0.0, 20.0, 20.0), 0.0)
	var command := ZoneCommand.create(manager, parcel)
	check_false(CommandStack.commit(command), "the lot is refused when the treasury is short")
	_assert_notice("Not enough money: this costs § 6,000 and you have § 2,500.", 1)
	check_eq(manager.get_count(), 0, "no lot was left behind")
	_dispose(manager)
	_end()


func test_a_prop_out_of_money_uses_the_shared_sentence() -> void:
	_begin()
	EconomyManager.set_balance_cents(100_000)
	var field := PropField.new()
	get_tree_root().add_child(field)
	field.setup(field)
	var record := {
		"id": Ids.next(&"prop"),
		"entry_id": &"bench",
		"position": Vector3(5.0, 0.0, 5.0),
		"rotation_deg": 0.0,
		"parcel_id": &"",
	}
	var command := PlacePropCommand.new(field, record, 900_000)
	check_false(command.execute(), "the prop is refused when the treasury is short")
	_assert_notice("Not enough money: this costs § 9,000 and you have § 1,000.", 1)
	check_eq(field.get_count(), 0, "no prop was added")
	_dispose(field)
	_end()


## Whole-§ rounding: costs and balance drop cents, never showing cents in player text.
func test_a_road_out_of_money_names_whole_currency_only() -> void:
	_begin()
	EconomyManager.set_balance_cents(100_099)
	var plan := {
		"ok": true,
		"charge_cents": 450_750,
		"start_position": Vector3(2.0, 0.0, 3.0),
		"end_position": Vector3(16.0, 0.0, 3.0),
	}
	var net := _network()
	var command := RoadCommand.new(net, plan)
	check_false(command.execute(), "the short treasury refuses")
	_assert_notice("Not enough money: this costs § 4,507 and you have § 1,000.", 1)
	_dispose(net)
	_end()


# --- road refusals with a place ---------------------------------------------


func test_a_road_that_cannot_join_names_the_angle_and_the_place() -> void:
	_begin()
	var net := _network()
	var library := RoadProfileLibrary.new(false)
	_line(net, Vector3(0.0, 0.0, 0.0), Vector3(40.0, 0.0, 0.0), library.get_profile(&"street"))
	var tool := RoadTool.new()
	get_tree_root().add_child(tool)
	tool.setup(net, null, library)
	tool.set_option(&"angle_step", 2)
	check_true(_road_press(tool, 0.0, 0.0), "arming on the existing road node")
	tool.handle_pointer(_motion(), _hit(25.98, 15.0))
	check_false(_road_press(tool, 25.98, 15.0), "the 30 degree sliver is refused")
	_assert_notice("Roads must join at 45° or wider. Move the end point.", 1)
	var preview_reason := str(tool.get_cost_preview().get("reason", ""))
	check_eq(preview_reason, "Roads must join at 45° or wider. Move the end point.", "the preview reason is player words too")
	_check_player_words(preview_reason)
	_dispose(tool)
	_dispose(net)
	_end()


func test_a_road_that_is_too_short_names_the_next_step() -> void:
	_begin()
	var net := _network()
	var tool := RoadTool.new()
	get_tree_root().add_child(tool)
	tool.setup(net, null, RoadProfileLibrary.new(false))
	check_true(_road_press(tool, 10.0, 10.0), "arming on open ground")
	tool.handle_pointer(_motion(), _hit(10.5, 10.0))
	check_false(_road_press(tool, 10.5, 10.0), "the tiny road is refused")
	_assert_notice("Roads need to be at least 2 m long. Drag farther.", 1)
	_dispose(tool)
	_dispose(net)
	_end()


# --- lot refusals with a place -----------------------------------------------


func test_a_lot_over_a_road_is_refused_with_a_place() -> void:
	_begin()
	var manager := _make_manager()
	var tool := ParcelTool.new()
	get_tree_root().add_child(tool)
	tool.manager = manager
	tool.mode = ParcelTool.Mode.MARQUEE
	var roads := RoadEdges.new()
	roads.edges = [{
		"segment_id": &"seg_ux14",
		"a": Vector2(-100.0, 60.0),
		"b": Vector2(100.0, 60.0),
		"side": 1,
		"half_width": 100.0,
	}]
	tool.road_service = roads
	_parcel_drag(tool, Vector2(0.0, 0.0), Vector2(20.0, 20.0))
	_assert_notice("No free land there. Lots can't overlap a road or another lot. Try a clear spot.", 1)
	check_eq(manager.get_count(), 0, "no lot was created over the road")
	_dispose(tool)
	_dispose(manager)
	_end()


func test_a_lot_that_is_too_small_is_refused_with_a_place() -> void:
	_begin()
	var manager := _make_manager()
	var tool := ParcelTool.new()
	get_tree_root().add_child(tool)
	tool.manager = manager
	tool.mode = ParcelTool.Mode.MARQUEE
	_parcel_drag(tool, Vector2(0.0, 0.0), Vector2(3.0, 3.0))
	_assert_notice("This lot is too small. Drag a larger area.", 1)
	check_eq(manager.get_count(), 0, "no lot was created")
	_dispose(tool)
	_dispose(manager)
	_end()


# --- building and community refusals -----------------------------------------


func test_a_building_too_big_for_its_lot_names_the_reason_and_place() -> void:
	_begin()
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var blueprint := _box(12.0, 12.0)
	var instance := BuildingInstance.new()
	instance.id = &"bld_ux14"
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(20.0, 0.0, 20.0))
	var placement := {"cost": {"total_cents": 0}, "parcel_id": &"lot_ux14"}
	var gate := {
		"can_apply": false,
		"blocking": [{"code": &"lot_too_small", "reason": "The lot would be too small."}],
	}
	var command := PlaceBuildingCommand.new(registry, instance, placement, gate)
	check_false(CommandStack.commit(command), "the oversized design is refused")
	_assert_notice("This lot is too small for that building. Pick a smaller design or merge lots.", 1)
	check_eq(registry.get_count(), 0, "nothing was placed")
	registry.shutdown()
	registry.free()
	_end()


func test_a_community_that_is_too_small_is_refused_with_a_place() -> void:
	_begin()
	var manager := _make_manager()
	var polygon := PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(4.0, 4.0), Vector2(0.0, 4.0),
	])
	var command := CommunityCommand.create(manager, polygon)
	check_false(CommandStack.commit(command), "the tiny community is refused")
	_assert_notice("A community needs to be at least 25 m². Drag out a larger area.", 1)
	_dispose(manager)
	_end()


# --- prop refusals with a place ----------------------------------------------


func test_a_prop_off_the_map_is_refused_with_the_spot() -> void:
	_begin()
	var field := PropField.new()
	get_tree_root().add_child(field)
	field.setup(field)
	var tool := PropTool.new()
	get_tree_root().add_child(tool)
	tool.setup(field, null)
	tool.snap_enabled = false
	tool.handle_pointer(_motion(), _hit(260.0, 0.0))
	check_false(tool.commit(), "the off-map prop is refused")
	_assert_notice("That spot is outside the district. Move the prop inside the map.", 1)
	check_eq(field.get_count(), 0, "nothing was placed")
	_dispose(tool)
	_dispose(field)
	_end()


func test_a_prop_that_is_already_gone_is_refused_with_its_last_place() -> void:
	_begin()
	var field := PropField.new()
	get_tree_root().add_child(field)
	field.setup(field)
	var handle := PropHandle.from_record({
		"id": &"prop_gone",
		"entry_id": &"bench",
		"position": Vector3(7.0, 0.0, 8.0),
		"rotation_deg": 0.0,
		"parcel_id": &"",
	})
	var command := RemovePropCommand.new(field, handle)
	check_false(CommandStack.commit(command), "the missing prop is refused")
	_assert_notice("That prop is already gone. Pick another prop.", 1)
	_dispose(field)
	_end()


# --- the one developer-only catalog message ----------------------------------


func test_an_industrial_lot_in_a_residential_scenario_names_what_to_remove() -> void:
	# Starting a scenario rewrites global district state; put it back afterwards so
	# later tests (test_ux21_chrome's strip width) see the sandbox HUD they expect.
	var saved_district := GameState.district_name
	var saved_scenario := GameState.scenario_id
	_begin()
	var fake := FakeParcels.new()
	var industrial := ZoneParcel.new()
	industrial.id = &"parcel_ux14_industrial"
	industrial.zone = ZoneParcel.Zone.INDUSTRIAL
	fake.rows = [industrial]
	ServiceLocator.register(&"parcels", fake)
	var service := ScenarioService.new()
	check_true(service.start_scenario(&"quiet_residential_haven"), "the residential scenario starts")
	check_false(_toasts.is_empty(), "the industrial lot raises a toast")
	if not _toasts.is_empty():
		var toast: Array = _toasts[_toasts.size() - 1]
		var text := str(toast[1])
		check_eq(int(toast[0]), 1, "the industrial-lot toast is a warning")
		check_eq(text, "This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules.", "the toast names the industrial lots to remove")
		_check_player_words(text)
	ServiceLocator.unregister(&"parcels", fake)
	service.free()
	GameState.district_name = saved_district
	GameState.scenario_id = saved_scenario
	_end()


func test_a_building_that_is_already_gone_is_refused_with_its_last_place() -> void:
	_begin()
	var registry := BuildingRegistry.new()
	registry.setup(null)
	var instance := BuildingInstance.new()
	instance.id = &"bld_ux14_gone"
	instance.blueprint = _box(6.0, 6.0)
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(20.0, 0.0, 20.0))
	var command := RelocateBuildingCommand.new(registry, instance, {"cost": {"total_cents": 0}})
	check_false(CommandStack.commit(command), "the missing building is refused")
	_assert_notice("That building is no longer there. Pick another building.", 1)
	if not _notices.is_empty():
		var focus: Variant = _notices[_notices.size() - 1].get("focus", null)
		check_true(focus is Vector3, "the gone-building notice has a World focus")
		if focus is Vector3:
			check_true((focus as Vector3).is_equal_approx(instance.transform.origin), "the focus equals the building's last place")
	check_eq(registry.get_count(), 0, "nothing was added to the registry")
	registry.shutdown()
	registry.free()
	_end()


func test_a_missing_scenario_only_warns_for_developers() -> void:
	_begin()
	var service := ScenarioService.new()
	check_false(service.start_scenario(&"ux14_missing_scenario"), "an unknown scenario does not start")
	check_true(_notices.is_empty(), "no notice for a missing catalog scenario")
	check_true(_toasts.is_empty(), "no toast for a missing catalog scenario")
	service.free()
	_end()
