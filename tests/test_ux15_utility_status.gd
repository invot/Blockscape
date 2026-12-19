extends "res://tests/TestCase.gd"
## UX1.5 — utility status on buildings: inspector rows and the connect action
## (PLAN §3.6, §3.4), the world marker set, and player-word utility messages.

const POWER := &"power"
const WATER := &"water"
const SEWAGE := &"sewage"
const POWER_KIND := &"substation"
const WATER_KIND := &"water_tower"
const SEWAGE_KIND := &"compactor"


class FakeBuildings extends RefCounted:
	var items: Array = []

	func get_all() -> Array:
		return items


var _ids: Dictionary = {}
var _notices: Array = []
var _toasts: Array = []


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	GameState.set_mode(GameState.Mode.BUILD)
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	_notices.clear()
	_toasts.clear()
	if not EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.connect(_record_notice)
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)


func _end(nodes: Array = []) -> void:
	for node in nodes:
		_dispose(node as Node)
	if EventBus.notice_posted.is_connected(_record_notice):
		EventBus.notice_posted.disconnect(_record_notice)
	if EventBus.toast.is_connected(_record_toast):
		EventBus.toast.disconnect(_record_toast)
	ServiceLocator.unregister(&"buildings")
	ServiceLocator.unregister(&"parcels")
	ServiceLocator.unregister(&"utilities")
	Ids.restore(_ids)
	GameState.set_mode(GameState.Mode.COMMUNITY)


func _record_notice(notice: Dictionary) -> void:
	_notices.append(notice)


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _make_service() -> UtilityService:
	var util := UtilityService.new()
	get_tree_root().add_child(util)
	return util


func _make_parcels() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _add_lot_parcel(manager: ParcelManager, id: String, origin: Vector2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(id)
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	parcel.assign_polygon(PackedVector2Array([
		origin,
		origin + Vector2(20.0, 0.0),
		origin + Vector2(20.0, 20.0),
		origin + Vector2(0.0, 20.0),
	]), 0.0)
	check_true(manager.insert_parcel_at(manager.get_count(), parcel), "parcel '%s' inserted" % id)
	return parcel


func _add_source(util: UtilityService, kind: StringName, at: Vector2) -> UtilityNode:
	var node := UtilityService.make_source_node(kind, at)
	check_true(util.insert_node(node), "source '%s' inserted" % kind)
	return node


func _add_lot_node(util: UtilityService, service_id: StringName, parcel_id: String, at: Vector2, demand: float) -> UtilityNode:
	var node := util.ensure_parcel_node(service_id, StringName(parcel_id), at, demand)
	check_true(node != null, "lot node '%s|%s' created" % [parcel_id, service_id])
	return node


func _link(util: UtilityService, service_id: StringName, node_a: StringName, node_b: StringName) -> UtilityEdge:
	var edge := UtilityEdge.new()
	edge.id = Ids.next(&"uedge")
	edge.service = service_id
	edge.node_a = node_a
	edge.node_b = node_b
	check_true(util.insert_edge(edge), "edge %s -> %s inserted" % [node_a, node_b])
	return edge


func _make_building(id: String, parcel_id: String, origin: Vector2) -> BuildingInstance:
	var instance := BuildingInstance.new()
	instance.id = StringName(id)
	instance.blueprint = StockBlueprints.default_blueprint()
	instance.blueprint_id = instance.blueprint.id
	instance.parcel_id = StringName(parcel_id)
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(origin.x, 0.0, origin.y))
	return instance


func _row_map(rows: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for row in rows:
		out[str(row.get("label", ""))] = row
	return out


func _action_ids(actions: Array[Dictionary]) -> Array[StringName]:
	var out: Array[StringName] = []
	for action in actions:
		out.append(StringName(str(action.get("id", ""))))
	return out


func _serve_lot(util: UtilityService, parcel_id: String, centroid: Vector2, source_at: Vector2) -> void:
	var p_src := _add_source(util, POWER_KIND, source_at)
	var w_src := _add_source(util, WATER_KIND, source_at + Vector2(0.0, 10.0))
	var s_src := _add_source(util, SEWAGE_KIND, source_at + Vector2(0.0, 20.0))
	var p_lot := _add_lot_node(util, POWER, parcel_id, centroid, 8.0)
	var w_lot := _add_lot_node(util, WATER, parcel_id, centroid, 1.6)
	var s_lot := _add_lot_node(util, SEWAGE, parcel_id, centroid, 1.4)
	_link(util, POWER, p_src.id, p_lot.id)
	_link(util, WATER, w_src.id, w_lot.id)
	_link(util, SEWAGE, s_src.id, s_lot.id)


# --- inspector rows and action (PLAN §3.6) ---------------------------------

func test_unconnected_building_lists_missing_services_and_connect_action() -> void:
	_begin()
	var util := _make_service()
	var building := _make_building("bld_1", "lot_a", Vector2(40.0, 10.0))

	var rows := building.get_inspect_rows()
	var by_label := _row_map(rows)
	for label in ["Power", "Water", "Sewer"]:
		check_true(by_label.has(label), "row '%s' is listed" % label)
		if by_label.has(label):
			var row: Dictionary = by_label[label]
			check_eq(str(row.get("value", "")), "Not connected", "%s says Not connected" % label)
			check_eq(int(row.get("tone", -1)), 2, "%s row uses the warning tone" % label)

	var actions := building.get_inspect_actions()
	var ids := _action_ids(actions)
	check_true(ids.has(&"edit_shell"), "the base Edit action stays")
	check_true(ids.has(&"relocate"), "the base Relocate action stays")
	check_true(ids.has(&"connect_utilities"), "the connect action is offered")
	var connect_label := ""
	for action in actions:
		if StringName(str(action.get("id", ""))) == &"connect_utilities":
			connect_label = str(action.get("label", ""))
	check_eq(connect_label, "Connect water and power", "the action keeps its frozen label")
	_end([util])


func test_connected_building_shows_no_utility_rows_or_action() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	var building := _make_building("bld_connected", "lot_a", Vector2(40.0, 10.0))
	_serve_lot(util, "lot_a", parcel.get_centroid(), Vector2(0.0, 0.0))

	var rows := building.get_inspect_rows()
	check_eq(rows.size(), 4, "a served building keeps exactly the four base rows")
	var served_by_label := _row_map(rows)
	for label in ["Power", "Water", "Sewer"]:
		check_false(served_by_label.has(label), "no '%s' row on a served lot" % label)
	for row in rows:
		check_true(str(row.get("value", "")) != "Not connected", "no Not connected row on a served lot")
	var ids := _action_ids(building.get_inspect_actions())
	check_false(ids.has(&"connect_utilities"), "no connect action when every service is served")
	_end([manager, util])


func test_rows_tolerate_a_missing_or_partial_utilities_service() -> void:
	_begin()
	var building := _make_building("bld_none", "lot_a", Vector2(40.0, 10.0))

	# No utilities service at all.
	check_false(ServiceLocator.has_service(&"utilities"), "no utilities service is registered")
	var base_rows := _row_map(building.get_inspect_rows())
	check_eq(base_rows.size(), 4, "the four base rows stay")
	check_false(base_rows.has("Power"), "no utility rows without the service")
	check_eq(_action_ids(building.get_inspect_actions()), [&"edit_shell", &"relocate"] as Array[StringName], "no connect action without the service")

	# A service that does not answer get_parcel_status behaves the same.
	var partial := RefCounted.new()
	ServiceLocator.register(&"utilities", partial)
	check_eq(building.get_inspect_rows().size(), 4, "rows ignore a service without the status call")
	check_eq(building.get_inspect_actions().size(), 2, "actions ignore a service without the status call")
	ServiceLocator.unregister(&"utilities", partial)
	_end()


# --- connect action (PLAN §3.4, §3.6) --------------------------------------

func test_connect_action_connects_in_one_undo_step_and_charges() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	var building := _make_building("bld_c", "lot_a", parcel.get_centroid())
	_add_source(util, POWER_KIND, Vector2(0.0, 0.0))
	_add_source(util, WATER_KIND, Vector2(0.0, 20.0))
	_add_source(util, SEWAGE_KIND, Vector2(0.0, 40.0))
	var before := EconomyManager.get_balance_cents()
	var fee := UtilityConfig.CONNECT_FEE_CENTS * 3

	EventBus.action_requested.emit(&"connect_utilities", building)

	var status := util.get_parcel_status(&"lot_a")
	for service_id in [POWER, WATER, SEWAGE]:
		check_true(bool(status.get(service_id, false)), "%s is served after the action" % String(service_id))
		check_true(util.find_parcel_node(service_id, &"lot_a") != null, "%s got a connection point" % String(service_id))
	check_almost(util.find_parcel_node(POWER, &"lot_a").demand, 8.0, 0.001, "the lot's own power draw is attached")
	check_eq(CommandStack.get_undo_count(), 1, "the whole hookup is one undo step")
	check_eq(EconomyManager.get_balance_cents(), before - fee, "the normal connection fee is charged per service")
	var messages: Array = []
	var success_notice: Dictionary = {}
	for notice in _notices:
		messages.append(str((notice as Dictionary).get("text", "")))
		if str((notice as Dictionary).get("text", "")) == "Connected water and power.":
			success_notice = notice as Dictionary
	check_true(messages.has("Connected water and power."), "the success notice is posted")
	check_eq(success_notice, {"text": "Connected water and power.", "severity": 0, "undo": true}, "the success notice carries the exact text, severity and the Undo offer")
	check_true(bool(success_notice.get("undo", false)), "the success notice offers Undo")
	check_eq(_action_ids(building.get_inspect_actions()).has(&"connect_utilities"), false, "the action disappears once connected")

	check_true(CommandStack.undo(), "undo the hookup")
	check_eq(EconomyManager.get_balance_cents(), before, "undo refunds exactly")
	check_eq(CommandStack.get_undo_count(), 0, "undo empties the stack")
	status = util.get_parcel_status(&"lot_a")
	for service_id in [POWER, WATER, SEWAGE]:
		check_false(bool(status.get(service_id, false)), "%s is unserved again after undo" % String(service_id))
	check_true(_action_ids(building.get_inspect_actions()).has(&"connect_utilities"), "the action returns after undo")

	check_true(CommandStack.redo(), "redo the hookup")
	check_eq(EconomyManager.get_balance_cents(), before - fee, "redo charges again")
	check_true(bool(util.get_parcel_status(&"lot_a").get(POWER, false)), "redo serves the lot again")
	_end([manager, util])


func test_failing_connect_posts_a_notice_with_focus() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	var building := _make_building("bld_f", "lot_a", parcel.get_centroid())
	# Power is close enough; the water tower is 140 m away, beyond the 120 m reach.
	_add_source(util, POWER_KIND, Vector2(0.0, 0.0))
	_add_source(util, WATER_KIND, Vector2(180.0, 10.0))
	var before := EconomyManager.get_balance_cents()

	EventBus.action_requested.emit(&"connect_utilities", building)

	check_eq(_notices.size(), 1, "one failure notice is posted")
	if not _notices.is_empty():
		var notice: Dictionary = _notices[0]
		var text := str(notice.get("text", ""))
		check_true(text.contains("No water main within 120 m"), "the notice names the missing service and reach")
		check_true(text.contains("Lay a water line toward this lot first."), "the notice says what to do next")
		check_eq(int(notice.get("severity", 0)), 1, "a fixable failure is a warning")
		check_false(notice.has("undo"), "a failed connect does not offer Undo")
		check_true(notice.has("focus"), "the notice carries a focus point")
		if notice.has("focus"):
			var focus: Vector3 = notice["focus"]
			check_almost(focus.x, building.transform.origin.x, 0.01, "focus x is the building")
			check_almost(focus.z, building.transform.origin.z, 0.01, "focus z is the building")
	check_eq(CommandStack.get_undo_count(), 0, "a refused hookup pushes no command")
	check_eq(EconomyManager.get_balance_cents(), before, "a refused hookup charges nothing")
	check_false(bool(util.get_parcel_status(&"lot_a").get(POWER, false)), "power is not left half-connected")
	_end([manager, util])


func test_failing_connect_with_no_grid_names_power_first() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	var building := _make_building("bld_g", "lot_a", parcel.get_centroid())

	EventBus.action_requested.emit(&"connect_utilities", building)

	check_eq(_notices.size(), 1, "one failure notice is posted")
	if not _notices.is_empty():
		var notice: Dictionary = _notices[0]
		var text := str(notice.get("text", ""))
		check_true(text.contains("No power line within 120 m"), "the first missing service is named")
		check_true(text.contains("Lay a power line toward this lot first."), "the fix is named")
		check_false(notice.has("undo"), "a no-grid failure does not offer Undo")
	_end([manager, util])


# --- world markers ----------------------------------------------------------

func test_marker_set_matches_unserved_buildings_after_a_re_evaluation() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var lot_a := _add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	var lot_b := _add_lot_parcel(manager, "lot_b", Vector2(70.0, 0.0))
	var building_a := _make_building("bld_a", "lot_a", lot_a.get_centroid())
	var building_b := _make_building("bld_b", "lot_b", lot_b.get_centroid())
	var registry := FakeBuildings.new()
	registry.items = [building_a, building_b]
	ServiceLocator.register(&"buildings", registry)
	_add_source(util, POWER_KIND, Vector2(0.0, 0.0))
	_add_source(util, WATER_KIND, Vector2(0.0, 20.0))
	_add_source(util, SEWAGE_KIND, Vector2(0.0, 40.0))
	check_true(util.connect_building_utilities(building_b), "lot B connects")
	check_true(bool(util.get_parcel_status(&"lot_b").get(POWER, false)), "lot B is served")

	var marker := UtilityStatusMarkers.new()
	get_tree_root().add_child(marker)
	marker.set_service(util)
	check_eq(marker.get_marker_count(), 1, "only the unserved building has a badge")
	check_eq(marker.get_marked_ids(), [&"bld_a"] as Array[StringName], "the badge names the unserved building")
	var marker_transforms := marker.get_marker_transforms()
	if marker_transforms.size() == 1:
		var transform: Transform3D = marker_transforms[0]
		check_almost(transform.origin.x, building_a.transform.origin.x, 0.01, "badge sits over the building x")
		check_almost(transform.origin.z, building_a.transform.origin.z, 0.01, "badge sits over the building z")
		check_true(transform.origin.y > building_a.transform.origin.y, "badge floats above the roof")

	# Connecting lot A re-evaluates the network; the marker follows the signal.
	EventBus.action_requested.emit(&"connect_utilities", building_a)
	check_eq(marker.get_marker_count(), 0, "a served building loses its badge on the next evaluation")

	# A new building on the served lot A has no badge.
	var building_c := _make_building("bld_c", "lot_a", lot_a.get_centroid())
	registry.items.append(building_c)
	EventBus.building_placed.emit(&"bld_c")
	check_eq(marker.get_marked_ids(), [] as Array[StringName], "a placed building on a served lot has no badge")

	# Cutting a power line re-evaluates the network: both lot-A buildings show.
	var power_edges := util.get_edges(POWER)
	var cut := false
	for edge in power_edges:
		var node_a := util.get_utility_node(POWER, edge.node_a)
		var node_b := util.get_utility_node(POWER, edge.node_b)
		if (node_a != null and node_a.parcel_id == &"lot_a") or (node_b != null and node_b.parcel_id == &"lot_a"):
			cut = util.remove_edge(POWER, edge.id)
			if cut:
				break
	check_true(cut, "the lot-A power line is cut")
	check_eq(marker.get_marked_ids(), [&"bld_a", &"bld_c"] as Array[StringName], "the marker set matches the unserved buildings")

	# Above 250 m elevation the badges hide; at 200 m they show again.
	var camera := Camera3D.new()
	get_tree_root().add_child(camera)
	camera.global_position = Vector3(0.0, 300.0, 0.0)
	camera.current = true
	marker._process(0.0)
	check_false(marker.visible, "badges hide above 250 m")
	camera.global_position = Vector3(0.0, 200.0, 0.0)
	marker._process(0.0)
	check_true(marker.visible, "badges show again below 250 m")
	_end([camera, marker, manager, util])


# --- player-word messages ---------------------------------------------------

func test_unpaid_message_is_the_frozen_player_wording() -> void:
	check_eq(
		UtilityService.UNPAID_MESSAGE,
		"Utility bills are unpaid, so outside water and power are cut off. Raise money, then reconnect.",
		"the unpaid-bill notice uses the player wording"
	)
	_begin()
	var util := _make_service()
	EconomyManager.reset(0)
	var import := UtilityService.make_import_node(SEWAGE, Vector2(0.0, 190.0))
	check_true(util.insert_node(import), "sewage tie-in inserted")
	EventBus.hour_changed.emit(1, 1, 1, 1)
	var texts: Array = []
	for entry in _toasts:
		texts.append(str(entry[1]))
	check_true(texts.has(UtilityService.UNPAID_MESSAGE), "the unpaid-bill hour posts the exact message")
	_end([util])
