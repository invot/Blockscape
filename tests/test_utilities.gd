extends "res://tests/TestCase.gd"
## P3.1 — utilities: power, water and sewage grids, on-site sources, perimeter
## import tie-ins, the hourly bill, the &"grids" overlay and the lane's tool.
##
## Every assertion fails if its feature is removed. Services are built under the live
## tree (the prompt's degraded path is proven where it matters), then freed, so the
## next test file sees the same ServiceLocator and SaveService registry.

const HUD_SCENE := "res://ui/HUDRoot.tscn"
const ROOT_SCENE := "res://systems/utilities/UtilityRoot.tscn"
const IMPORT := "Utility imports"
const POWER := &"power"
const WATER := &"water"
const SEWAGE := &"sewage"


var _toasts: Array = []
var _ids: Dictionary = {}


# --- harness ----------------------------------------------------------------

func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	GameState.set_mode(GameState.Mode.BUILD)
	SelectionService.clear_hover()
	SelectionService.clear_selection()
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	OverlayService.unregister_provider(&"grids")
	_toasts.clear()
	if not EventBus.toast.is_connected(_record_toast):
		EventBus.toast.connect(_record_toast)


func _end() -> void:
	OverlayService.unregister_provider(&"grids")
	if EventBus.toast.is_connected(_record_toast):
		EventBus.toast.disconnect(_record_toast)
	Ids.restore(_ids)
	if ToolService.get_active_tool() != null:
		ToolService.deactivate()
	# The hourly publish writes the import fee here; leave the next file a clean zero.
	EconomyManager.set_hourly_cashflow(0)
	GameState.set_mode(GameState.Mode.COMMUNITY)


func _record_toast(severity: int, message: String) -> void:
	_toasts.append([severity, message])


func _toast_count(fragment: String) -> int:
	var count := 0
	for entry in _toasts:
		if String(entry[1]).contains(fragment):
			count += 1
	return count


func _make_service() -> UtilityService:
	var util := UtilityService.new()
	get_tree_root().add_child(util)
	return util


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _add_source(util: UtilityService, kind: StringName, at: Vector2) -> UtilityNode:
	var node := UtilityService.make_source_node(kind, at)
	check_true(util.insert_node(node), "source '%s' inserted" % kind)
	return node


func _add_lot(util: UtilityService, service_id: StringName, parcel_id: String, at: Vector2, demand: float) -> UtilityNode:
	var node := util.ensure_parcel_node(service_id, StringName(parcel_id), at, demand)
	check_true(node != null, "lot node '%s' created" % parcel_id)
	return node


func _link(util: UtilityService, service_id: StringName, node_a: StringName, node_b: StringName) -> UtilityEdge:
	var edge := UtilityEdge.new()
	edge.id = Ids.next(&"uedge")
	edge.service = service_id
	edge.node_a = node_a
	edge.node_b = node_b
	check_true(util.insert_edge(edge), "edge %s -> %s inserted" % [node_a, node_b])
	return edge


func _probe_node(id: StringName, service_id: StringName, kind: UtilityNode.Kind) -> UtilityNode:
	var node := UtilityNode.new()
	node.id = id
	node.service = service_id
	node.kind = kind
	return node


func _make_parcels() -> ParcelManager:
	var manager := ParcelManager.new()
	get_tree_root().add_child(manager)
	return manager


func _add_lot_parcel(manager: ParcelManager, id: String, origin: Vector2, zone: int = 0) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = StringName(id)
	parcel.zone = zone as ZoneParcel.Zone
	parcel.assign_polygon(PackedVector2Array([
		origin,
		origin + Vector2(20.0, 0.0),
		origin + Vector2(20.0, 20.0),
		origin + Vector2(0.0, 20.0),
	]), 0.0)
	check_true(manager.insert_parcel_at(manager.get_count(), parcel), "parcel '%s' inserted" % id)
	return parcel


func _make_tool(util: UtilityService) -> UtilityTool:
	var tool := UtilityTool.new()
	get_tree_root().add_child(tool)
	tool.service = util
	return tool


func _hit(x: float, z: float) -> Dictionary:
	return {"hit": true, "position": Vector3(x, 0.0, z), "normal": Vector3.UP}


func _button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = Vector2.ZERO
	event.global_position = Vector2.ZERO
	return event


func _press(tool: UtilityTool, at: Vector2) -> bool:
	return tool.handle_pointer(_button(true), _hit(at.x, at.y))


## Colours of every vertex on `surface` whose plan position is within the marker
## radius of `point`. Marker geometry is the only geometry on its own surface, so a
## hit proves the lot marker exists and has the status colour.
func _surface_colours_near(overlay: MeshInstance3D, surface: int, point: Vector2) -> Array:
	var found: Array = []
	if overlay == null or overlay.mesh == null:
		return found
	if surface < 0 or surface >= overlay.mesh.get_surface_count():
		return found
	var arrays: Array = overlay.mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for index in mini(vertices.size(), colors.size()):
		var vertex := vertices[index]
		# A marker sits at its line's sideways offset, up to SERVICE_LATERAL away.
		if Vector2(vertex.x, vertex.z).distance_to(point) <= UtilityOverlay.LOT_MARKER_RADIUS + 6.0:
			found.append(colors[index])
	return found


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	check_true(hud != null, "HUDRoot.tscn has the HUDRoot script")
	if hud == null:
		return null
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	return hud


# --- reachability, capacity and load ---------------------------------------

func test_a_parcel_far_from_a_source_is_unserved() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(-100.0, -100.0))
	check_true(source != null, "substation exists")
	var lot := _add_lot(util, POWER, "lot_far", Vector2(100.0, 100.0), 10.0)
	check_true(lot != null, "lot node exists")

	check_false(util.is_served(&"lot_far", POWER), "a lot with no line to a source is unserved")
	check_almost(util.get_load(POWER), 0.0, 0.001, "nothing is served, so the load is zero")
	check_almost(util.get_capacity(POWER), 120.0, 0.001, "the substation still has capacity")
	check_almost(util.get_demand(POWER), 0.0, 0.001, "unreachable demand is not on the grid")
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.OK, "the source itself is a healthy grid")
	check_true(util.get_outages().has(&"lot_far"), "the outage list names the lot")

	var status := util.get_parcel_status(&"lot_far")
	check_false(bool(status[POWER]), "power is false in the parcel status")
	check_false(bool(status[WATER]), "water is false when the lot has no water node")
	check_false(bool(status[SEWAGE]), "sewage is false when the lot has no sewage node")
	check_almost(float(status["load"]), 0.0, 0.001, "no served draw")
	check_almost(float(status["demand"]), 10.0, 0.001, "the connected draw is reported")
	_dispose(util)
	_end()


func test_connecting_the_parcel_flips_it_to_served() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_a", Vector2(40.0, 0.0), 10.0)
	_link(util, POWER, source.id, lot.id)

	check_true(util.is_served(&"lot_a", POWER), "one line to the source flips the lot to served")
	check_almost(util.get_load(POWER), 10.0, 0.001, "the served draw is the lot's demand")
	check_almost(util.get_utilisation(POWER), 10.0 / 120.0, 0.0001, "load / capacity")
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.OK, "under 90 % is green")
	check_true(util.get_outages().is_empty(), "a served lot is not an outage")

	# Water is a separate grid: the power line does not serve it.
	var water_lot := _add_lot(util, WATER, "lot_a", Vector2(40.0, 0.0), 1.6)
	check_true(water_lot != null, "the same lot gets its own water node")
	var status := util.get_parcel_status(&"lot_a")
	check_true(bool(status[POWER]), "power served")
	check_false(bool(status[WATER]), "water unserved on the same lot")
	check_true(util.get_outages().has(&"lot_a"), "one unserved service makes the lot an outage")

	# Cutting the line flips it back: reachability, not proximity, is the rule.
	var edges := util.get_edges(POWER)
	check_eq(edges.size(), 1, "one power edge")
	check_true(util.remove_edge(POWER, edges[0].id), "the line is cut")
	check_false(util.is_served(&"lot_a", POWER), "an unserved lot is back")
	_dispose(util)
	_end()


# --- overlay legibility (FU5 F4) -------------------------------------------

func test_lot_markers_use_the_three_status_colours() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot_a := _add_lot(util, POWER, "lot_a", Vector2(20.0, 0.0), 8.0)
	_link(util, POWER, source.id, lot_a.id)
	var overlay := UtilityOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_service(util)
	overlay.set_overlay_active(true)

	check_eq(overlay.marker_color(POWER, lot_a), UtilityOverlay.COLOR_OK, "a served lot under 90 % is green")
	check_true(
		_surface_colours_near(overlay, UtilityOverlay.SURFACE_MARKERS, lot_a.position).has(UtilityOverlay.COLOR_OK),
		"its own marker is green"
	)

	var lot_b := _add_lot(util, POWER, "lot_b", Vector2(60.0, 0.0), 100.0)
	_link(util, POWER, lot_a.id, lot_b.id)
	overlay.rebuild_now()
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.STRAINED, "108 / 120 is strained")
	check_eq(overlay.marker_color(POWER, lot_a), UtilityOverlay.COLOR_STRAINED, "a lot in an amber grid gets an amber marker")
	check_true(
		_surface_colours_near(overlay, UtilityOverlay.SURFACE_MARKERS, lot_a.position).has(UtilityOverlay.COLOR_STRAINED),
		"the amber marker is in the mesh"
	)

	var lot_c := _add_lot(util, POWER, "lot_c", Vector2(100.0, 0.0), 24.0)
	_link(util, POWER, lot_b.id, lot_c.id)
	overlay.rebuild_now()
	check_eq(overlay.marker_color(POWER, lot_c), UtilityOverlay.COLOR_OUT, "an unserved lot gets a red marker")
	check_eq(overlay.marker_color(POWER, lot_a), UtilityOverlay.COLOR_OUT, "a lot in a red grid gets a red marker")
	check_true(
		_surface_colours_near(overlay, UtilityOverlay.SURFACE_MARKERS, lot_c.position).has(UtilityOverlay.COLOR_OUT),
		"the red marker is in the mesh"
	)
	_dispose(overlay)
	_dispose(util)
	_end()


func test_capacity_usage_goes_amber_then_red() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot_a := _add_lot(util, POWER, "lot_a", Vector2(20.0, 0.0), 60.0)
	var lot_b := _add_lot(util, POWER, "lot_b", Vector2(40.0, 0.0), 48.0)
	var lot_c := _add_lot(util, POWER, "lot_c", Vector2(60.0, 0.0), 24.0)
	var edge_a := _link(util, POWER, source.id, lot_a.id)
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.OK, "60 / 120 is green")

	_link(util, POWER, lot_a.id, lot_b.id)
	check_almost(util.get_utilisation(POWER), 0.9, 0.0001, "108 / 120 is 90 %")
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.STRAINED, "90 % is amber")
	check_true(util.is_served(&"lot_b", POWER), "a lot that still fits is served")

	_link(util, POWER, lot_b.id, lot_c.id)
	check_almost(util.get_demand(POWER), 132.0, 0.001, "132 demand on 120 capacity")
	check_almost(util.get_load(POWER), 108.0, 0.001, "only 108 can be met")
	check_eq(util.get_service_status(POWER), UtilityNetwork.GridStatus.OVERLOADED, "over capacity is red")
	check_true(util.is_served(&"lot_a", POWER), "the first lot keeps its supply")
	check_true(util.is_served(&"lot_b", POWER), "the second lot keeps its supply")
	check_false(util.is_served(&"lot_c", POWER), "the lot that does not fit is unserved")
	check_eq(util.get_outages(), [&"lot_c"] as Array[StringName], "only the overflow lot is an outage")

	# The overlay's own colour rule: green, then amber, then red.
	var overlay := UtilityOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_service(util)
	overlay.set_overlay_active(true)
	check_eq(overlay.edge_color(POWER, edge_a), UtilityOverlay.COLOR_OUT, "over capacity paints every edge red")
	var cut := util.get_edges(POWER)
	for edge in cut:
		if edge.id == edge_a.id:
			continue
		util.remove_edge(POWER, edge.id)
	check_eq(overlay.edge_color(POWER, edge_a), UtilityOverlay.COLOR_OK, "under 90 % is green")
	_link(util, POWER, lot_a.id, lot_b.id)
	check_eq(overlay.edge_color(POWER, edge_a), UtilityOverlay.COLOR_STRAINED, "90 % is amber")
	_dispose(overlay)
	_dispose(util)
	_end()


func test_a_shared_lot_marker_shows_the_worst_service_status() -> void:
	_begin()
	var util := _make_service()
	var power_source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var power_lot := _add_lot(util, POWER, "lot_shared", Vector2(20.0, 0.0), 200.0)
	_link(util, POWER, power_source.id, power_lot.id)
	var water_source := _add_source(util, &"water_tower", Vector2(0.0, 20.0))
	var water_lot := _add_lot(util, WATER, "lot_shared", Vector2(20.0, 0.0), 8.0)
	_link(util, WATER, water_source.id, water_lot.id)
	var overlay := UtilityOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_service(util)
	overlay.set_overlay_active(true)

	check_eq(
		overlay.marker_color(POWER, power_lot),
		UtilityOverlay.COLOR_OUT,
		"200 kW on 120 kW leaves the power lot unserved"
	)
	check_eq(overlay.marker_color(WATER, water_lot), UtilityOverlay.COLOR_OK, "the same lot's water is healthy")
	var colours := _surface_colours_near(overlay, UtilityOverlay.SURFACE_MARKERS, power_lot.position)
	check_true(colours.has(UtilityOverlay.COLOR_OUT), "the shared marker shows the red power status")
	check_false(colours.has(UtilityOverlay.COLOR_OK), "a green water diamond does not cover the red power diamond")
	_dispose(overlay)
	_dispose(util)
	_end()


# --- import billing and outages --------------------------------------------

func test_import_billing_charges_the_tariff_per_hour() -> void:
	_begin()
	var util := _make_service()
	EconomyManager.reset(1_000_000)
	var import := UtilityService.make_import_node(POWER, Vector2(190.0, 0.0))
	check_true(util.insert_node(import), "import tie-in inserted")
	check_eq(util.get_import_cost_per_hour(), UtilityConfig.import_tariff(POWER), "one tariff per hour")
	check_almost(util.get_capacity(POWER), UtilityConfig.import_capacity(POWER), 0.001, "the tie-in buys capacity")

	var posted: Array = []
	var on_posted := func(amount: int, reason: String) -> void: posted.append([amount, reason])
	EventBus.transaction_posted.connect(on_posted)
	for hour in 3:
		EventBus.hour_changed.emit(hour, 1, 1, 1)
	EventBus.transaction_posted.disconnect(on_posted)

	var tariff := UtilityConfig.import_tariff(POWER)
	check_eq(EconomyManager.get_balance_cents(), 1_000_000 - tariff * 3, "three hours cost exactly three tariffs")
	check_eq(posted, [[-tariff, IMPORT], [-tariff, IMPORT], [-tariff, IMPORT]], "one transaction per hour, no more")
	check_eq(
		EconomyManager.get_hourly_cashflow_cents(),
		-tariff,
		"the HUD's hourly figure carries the import fee, not a cold zero"
	)

	import.active = false
	util.set_parcel_demand(&"unused", POWER, 0.0)
	check_eq(util.get_import_cost_per_hour(), 0, "an inactive tie-in is not billed")
	EventBus.hour_changed.emit(4, 1, 1, 1)
	check_eq(EconomyManager.get_hourly_cashflow_cents(), 0, "a cut tie-in leaves no hourly charge behind")
	_dispose(util)
	_end()


func test_an_unpaid_import_disconnects_and_warns() -> void:
	_begin()
	var util := _make_service()
	EconomyManager.reset(0)
	var import := UtilityService.make_import_node(SEWAGE, Vector2(0.0, 190.0))
	check_true(util.insert_node(import), "sewage tie-in inserted")
	check_true(import.active, "it starts active")

	EventBus.hour_changed.emit(1, 1, 1, 1)

	check_false(import.active, "an unpaid tie-in is cut off, not kept for free")
	check_almost(util.get_capacity(SEWAGE), 0.0, 0.001, "its capacity leaves the grid")
	check_true(_toast_count("unpaid") >= 1, "the player is told why")
	_dispose(util)
	_end()


func test_new_outages_toast_once_not_every_hour() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_dark", Vector2(20.0, 0.0), 8.0)
	check_true(source != null and lot != null, "grid built")

	EventBus.hour_changed.emit(1, 1, 1, 1)
	check_eq(_toast_count("Power is out"), 1, "a new outage is announced once")
	EventBus.hour_changed.emit(2, 1, 1, 1)
	EventBus.hour_changed.emit(3, 1, 1, 1)
	check_eq(_toast_count("Power is out"), 1, "a persistent outage is not repeated")

	_link(util, POWER, source.id, lot.id)
	EventBus.hour_changed.emit(4, 1, 1, 1)
	check_eq(_toast_count("Power is out"), 1, "a cleared outage stays silent")
	var edges := util.get_edges(POWER)
	util.remove_edge(POWER, edges[0].id)
	EventBus.hour_changed.emit(5, 1, 1, 1)
	check_eq(_toast_count("Power is out"), 2, "a new outage after a repair is announced again")
	_dispose(util)
	_end()


# --- commands ---------------------------------------------------------------

func test_place_command_charges_and_undo_refunds() -> void:
	_begin()
	var util := _make_service()
	var before := EconomyManager.get_balance_cents()
	var node := UtilityService.make_source_node(&"water_tower", Vector2(20.0, 20.0))
	var command := PlaceUtilityNodeCommand.new(util, node, UtilityConfig.source_cost(&"water_tower"), "Water tower")
	check_eq(command.cost_cents, -UtilityConfig.source_cost(&"water_tower"), "cost comes from the table")

	check_true(CommandStack.commit(command), "place commits")
	check_eq(EconomyManager.get_balance_cents(), before - 1_200_000, "the exact capital cost is charged")
	check_eq(util.get_utility_node(WATER, node.id), node, "the node is in the water grid")
	check_almost(util.get_capacity(WATER), 90.0, 0.001, "the tower's capacity is live")
	check_eq(CommandStack.get_undo_count(), 1, "one gesture, one entry")

	check_true(CommandStack.undo(), "undo")
	check_eq(EconomyManager.get_balance_cents(), before, "undo refunds exactly")
	check_eq(util.get_utility_node(WATER, node.id), null, "the node is gone")
	check_true(CommandStack.redo(), "redo")
	check_eq(util.get_utility_node(WATER, node.id), node, "redo restores the same node")
	check_eq(EconomyManager.get_balance_cents(), before - 1_200_000, "redo re-charges")

	var poor := UtilityService.make_source_node(&"compactor", Vector2(40.0, 40.0))
	EconomyManager.set_balance_cents(1_000)
	check_false(
		CommandStack.commit(PlaceUtilityNodeCommand.new(util, poor, UtilityConfig.source_cost(&"compactor"), "Compactor")),
		"an unaffordable source is refused"
	)
	check_eq(EconomyManager.get_balance_cents(), 1_000, "a refusal moves no money")
	check_eq(util.get_utility_node(SEWAGE, poor.id), null, "a refused source is not in the grid")
	_dispose(util)
	_end()


func test_connect_command_is_one_undo_entry_and_removes_only_its_nodes() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var existing := _add_lot(util, POWER, "lot_b", Vector2(80.0, 0.0), 6.0)
	var specs: Array[Dictionary] = [
		{
			"service": POWER,
			"a": {"kind": "node", "node_id": source.id},
			"b": {"kind": "parcel", "parcel_id": &"lot_a", "position": Vector2(40.0, 0.0), "demand": 8.0},
		},
		{
			"service": POWER,
			"a": {"kind": "parcel", "parcel_id": &"lot_a", "position": Vector2(40.0, 0.0), "demand": 8.0},
			"b": {"kind": "node", "node_id": existing.id},
		},
	]
	var command := ConnectUtilityCommand.new(util, specs)
	check_eq(command.get_description(), "Connect 2 utility lines", "the description counts the lines")

	check_true(CommandStack.commit(command), "both lines commit as one gesture")
	check_eq(util.get_edges(POWER).size(), 2, "two lines")
	check_eq(util.get_nodes(POWER).size(), 3, "source, the new lot node and the existing lot node")
	check_eq(CommandStack.get_undo_count(), 1, "one undo entry")
	check_true(util.is_served(&"lot_a", POWER), "the new lot is served")
	check_true(util.is_served(&"lot_b", POWER), "the existing lot is served")

	check_true(CommandStack.undo(), "undo the whole gesture")
	check_eq(util.get_edges(POWER).size(), 0, "both lines are removed")
	check_eq(util.find_parcel_node(POWER, &"lot_a"), null, "the node the command created is removed")
	check_eq(util.find_parcel_node(POWER, &"lot_b"), existing, "the node that already existed stays")
	check_true(CommandStack.redo(), "redo")
	check_true(util.is_served(&"lot_a", POWER), "redo serves the new lot again")
	_dispose(util)
	_end()


# --- tool -------------------------------------------------------------------

func test_tool_places_a_substation_and_connects_two_lots() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	_add_lot_parcel(manager, "lot_a", Vector2(30.0, 0.0))
	_add_lot_parcel(manager, "lot_b", Vector2(60.0, 0.0))
	var tool := _make_tool(util)

	var specs := tool.get_option_specs()
	check_eq(specs.size(), 3, "mode, source and grid are exposed to the options bar")
	check_eq(specs[0].id, &"mode", "mode first")
	check_eq(specs[1].id, &"source", "source second")
	check_eq(specs[2].id, &"service", "grid third")

	tool.mode = UtilityTool.Mode.SOURCE
	tool.source_kind = 0
	var before := EconomyManager.get_balance_cents()
	var preview := tool.get_cost_preview()
	check_eq(int(preview["total_cents"]), -UtilityConfig.source_cost(&"substation"), "the preview quotes the source price")
	check_true(_press(tool, Vector2(0.0, 0.0)), "a click places the substation")
	check_eq(util.get_nodes(POWER).size(), 1, "one source node")
	check_eq(EconomyManager.get_balance_cents(), before - UtilityConfig.source_cost(&"substation"), "the click charged it")
	check_eq(CommandStack.get_undo_count(), 1, "one click, one command")

	tool.mode = UtilityTool.Mode.CONNECT
	tool.service_choice = 0
	check_true(_press(tool, Vector2(0.0, 0.0)), "the first click picks the substation")
	check_true(tool.is_armed(), "a first end is pending")
	check_true(_press(tool, Vector2(40.0, 10.0)), "the second click commits the line")
	check_false(tool.is_armed(), "the pending end is cleared")
	check_eq(util.get_edges(POWER).size(), 1, "substation -> lot A")
	check_true(util.is_served(&"lot_a", POWER), "lot A is served")
	check_almost(util.get_load(POWER), UtilityConfig.demand_for(POWER, 0, 400.0, 0), 0.001, "the lot's own demand was priced in")

	check_true(_press(tool, Vector2(40.0, 10.0)), "lot A starts the second line")
	check_true(_press(tool, Vector2(70.0, 10.0)), "lot B ends it")
	check_eq(util.get_edges(POWER).size(), 2, "lot A -> lot B")
	check_true(util.is_served(&"lot_b", POWER), "lot B is served through lot A")

	tool.mode = UtilityTool.Mode.IMPORT
	tool.service_choice = 3
	check_false(tool.get_cost_preview()["valid"], "All grids cannot be imported as one tie-in")
	tool.service_choice = 1
	check_true(tool.get_cost_preview()["valid"], "water can")
	check_true(_press(tool, Vector2(150.0, 199.0)), "a click buys a water tie-in")
	var import := util.nearest_node(WATER, Vector2(150.0, 194.0), 2.0)
	check_true(import != null, "the tie-in sits on the inset perimeter band")
	if import != null:
		check_eq(int(import.kind), int(UtilityNode.Kind.INTERCONNECT), "it is an interconnect node")
		check_eq(import.tariff_cents_per_hour, UtilityConfig.import_tariff(WATER), "the tariff is on the node")
		check_almost(import.capacity, UtilityConfig.import_capacity(WATER), 0.001, "so is its capacity")

	_dispose(tool)
	_dispose(manager)
	_dispose(util)
	_end()


# --- save / load ------------------------------------------------------------

func test_save_state_round_trip() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_saved", Vector2(40.0, 0.0), 8.0)
	_link(util, POWER, source.id, lot.id)
	var import := UtilityService.make_import_node(WATER, Vector2(190.0, 0.0))
	util.insert_node(import)
	check_eq(util.get_save_version(), 1, "save version")
	check_true(SaveService.has_provider(&"utilities"), "registered as a save provider")

	var state := util.save_state()
	_dispose(util)
	check_false(SaveService.has_provider(&"utilities"), "unregistered with the service")

	var loaded := _make_service()
	check_eq(loaded.load_state(state), OK, "load_state accepts its own save")
	check_eq(loaded.get_nodes(POWER).size(), 2, "source and lot node restored")
	check_eq(loaded.get_edges(POWER).size(), 1, "the line restored")
	check_true(loaded.is_served(&"lot_saved", POWER), "service survives the round trip")
	check_eq(loaded.get_import_cost_per_hour(), UtilityConfig.import_tariff(WATER), "the tariff survives")
	check_true(loaded.get_utility_node(POWER, source.id) != null, "the source keeps its id")

	check_eq(loaded.load_state({}), OK, "a missing section is tolerated")
	check_eq(loaded.get_nodes(POWER).size(), 0, "missing means empty, not broken")
	check_eq(loaded.get_edges(POWER).size(), 0, "no stale edges")
	_dispose(loaded)
	_end()


# --- overlay provider and HUD degradation ----------------------------------

func test_the_overlay_serves_the_provider_api_and_colours_edges() -> void:
	_begin()
	var util := _make_service()
	var overlay := UtilityOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_service(util)
	check_eq(overlay.get_overlay_group(), &"grids", "the HUD's grids group")
	check_eq(overlay.get_overlay_label(), "Grids", "the strip's label")
	check_eq(overlay.get_heatmap(), null, "geometry, not a raster")
	check_true(overlay.has_method("draw_overlay"), "the legend sees live data")

	overlay.set_overlay_active(true)
	check_true(overlay.mesh == null, "nothing is drawn before a line exists")
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_line", Vector2(40.0, 0.0), 8.0)
	_link(util, POWER, source.id, lot.id)
	overlay.rebuild_now()
	check_true(overlay.mesh != null, "a line builds a mesh")
	if overlay.mesh != null:
		check_eq(overlay.mesh.get_surface_count(), 3, "ribbons, lot markers and source posts")
		check_eq(
			overlay.mesh.surface_get_primitive_type(UtilityOverlay.SURFACE_LINES),
			Mesh.PRIMITIVE_TRIANGLES,
			"service lines are wide ribbons, not 1-px primitives"
		)
		var arrays: Array = overlay.mesh.surface_get_arrays(UtilityOverlay.SURFACE_LINES)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		check_true(vertices.size() >= 6, "the line is stepped")
		check_eq(uvs.size(), vertices.size(), "every ribbon vertex carries its sideways direction")
		check_true(uvs[0].length() > 0.5, "a ribbon has a unit sideways direction to expand along")
		check_almost(
			vertices[0].y,
			0.0 + float(UtilityConfig.SERVICE_HEIGHT[&"power"]),
			0.001,
			"the power line sits above the ground"
		)
		check_true(colors.has(UtilityOverlay.COLOR_OK), "a healthy grid is green")
		var material := overlay.mesh.surface_get_material(UtilityOverlay.SURFACE_LINES) as ShaderMaterial
		check_true(material != null, "the ribbons use a shader material")
		if material != null:
			check_true(material.shader != null, "the line shader loads")
			if material.shader != null:
				check_true(
					material.shader.code.contains("VIEWPORT_SIZE"),
					"the ribbon width is measured in screen pixels"
				)
			check_almost(
				float(material.get_shader_parameter("pixel_width")),
				UtilityOverlay.LINE_PIXEL_WIDTH,
				0.001,
				"the material carries the tuned pixel width"
			)
		check_true(UtilityOverlay.LINE_PIXEL_WIDTH >= 4.0, "a service line is a few pixels wide, not a hairline")
		check_eq(
			overlay.mesh.surface_get_primitive_type(UtilityOverlay.SURFACE_MARKERS),
			Mesh.PRIMITIVE_TRIANGLES,
			"lot markers are filled triangles"
		)
		check_true(
			not _surface_colours_near(overlay, UtilityOverlay.SURFACE_MARKERS, lot.position).is_empty(),
			"the lot gets a visible marker of its own"
		)

	overlay.set_overlay_active(false)
	check_true(overlay.mesh == null, "switching the overlay off draws nothing")
	overlay.set_overlay_active(true)
	check_true(overlay.mesh != null, "switching it back on rebuilds")
	_dispose(overlay)
	_dispose(util)
	_end()


func test_unregistering_the_service_does_not_crash_the_hud() -> void:
	_begin()
	var hud := _make_hud()
	if hud == null:
		_end()
		return
	# HUD v2: the overlay toggles live in the picker under the view panel's dropdown.
	var picker := hud.get_overlay_picker()
	picker.refresh()
	var grids := picker.get_chip(&"grids")
	check_true(grids != null, "the overlay picker has the Grids chip")
	if grids == null:
		hud.free()
		_end()
		return
	check_true(grids.disabled, "disabled with no provider")
	check_true(grids.tooltip_text.contains("coming in 0.2"), "and it says when it arrives")

	var packed := load(ROOT_SCENE) as PackedScene
	check_true(packed != null, "UtilityRoot.tscn loads")
	if packed == null:
		hud.free()
		_end()
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	var util := root.get_node("%UtilityService") as UtilityService
	var overlay := root.get_node("%UtilityOverlay") as UtilityOverlay
	check_true(util != null, "the root owns the service")
	check_true(overlay != null, "the root owns the overlay")
	check_eq(ServiceLocator.get_service(&"utilities"), util, "registered under &\"utilities\"")
	check_eq(OverlayService.get_provider(&"grids"), overlay, "registered as the grids provider")
	check_true(OverlayService.is_active(&"grids"), "grids start on")
	picker.refresh()
	check_false(grids.disabled, "the provider lights the toggle")

	_dispose(root)
	picker.refresh()
	check_true(grids.disabled, "losing the provider returns the toggle to disabled")
	check_eq(ServiceLocator.get_service(&"utilities"), null, "the service unregisters in _exit_tree")
	check_false(SaveService.has_provider(&"utilities"), "so does its save section")
	check_false(OverlayService.has_provider(&"grids"), "so does the overlay")
	check_false(OverlayService.is_active(&"grids"), "and it is no longer active")
	hud.free()
	_end()


# --- per-component status (review B1) ---------------------------------------

func test_a_local_overload_is_not_hidden_by_a_spare_grid() -> void:
	_begin()
	var util := _make_service()
	# Grid A: 8 kW on 120 kW. Grid B: 132 kW on 120 kW, disconnected from A.
	var source_a := _add_source(util, &"substation", Vector2(-150.0, -150.0))
	var lot_a := _add_lot(util, POWER, "lot_a", Vector2(-120.0, -150.0), 8.0)
	var edge_a := _link(util, POWER, source_a.id, lot_a.id)
	var source_b := _add_source(util, &"substation", Vector2(150.0, 150.0))
	var lot_b := _add_lot(util, POWER, "lot_b", Vector2(120.0, 150.0), 60.0)
	var lot_c := _add_lot(util, POWER, "lot_c", Vector2(90.0, 150.0), 48.0)
	var lot_d := _add_lot(util, POWER, "lot_d", Vector2(60.0, 150.0), 24.0)
	_link(util, POWER, source_b.id, lot_b.id)
	_link(util, POWER, lot_b.id, lot_c.id)
	_link(util, POWER, lot_c.id, lot_d.id)

	check_almost(util.get_capacity(POWER), 240.0, 0.001, "two substations hold 240 kW together")
	check_almost(util.get_demand(POWER), 140.0, 0.001, "8 kW on grid A, 132 kW on grid B")
	check_eq(
		util.get_service_status(POWER),
		UtilityNetwork.GridStatus.OVERLOADED,
		"grid B is over capacity, so the service is red even though 140 / 240 looks fine"
	)
	check_almost(util.get_utilisation(POWER), 1.1, 0.0001, "the worst component's ratio, not 140 / 240")
	check_true(util.is_served(&"lot_a", POWER), "grid A keeps its lot supplied")
	check_eq(util.get_outages(), [&"lot_d"] as Array[StringName], "only grid B's overflow lot is dark")
	check_eq(
		util.get_node_status(POWER, source_a.id),
		UtilityNetwork.GridStatus.OK,
		"grid A's own component is healthy"
	)
	check_eq(
		util.get_node_status(POWER, source_b.id),
		UtilityNetwork.GridStatus.OVERLOADED,
		"grid B's own component is not"
	)

	var overlay := UtilityOverlay.new()
	get_tree_root().add_child(overlay)
	overlay.set_service(util)
	check_eq(overlay.edge_color(POWER, edge_a), UtilityOverlay.COLOR_OK, "grid A's line stays green")
	_dispose(overlay)
	_dispose(util)
	_end()


# --- parcel lifecycle (review B2 and B5) ------------------------------------

func test_a_removed_parcel_drops_its_utility_nodes() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_x", Vector2(0.0, 0.0))
	var source := _add_source(util, &"substation", Vector2(-40.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_x", parcel.get_centroid(), 8.0)
	_link(util, POWER, source.id, lot.id)
	var water_lot := _add_lot(util, WATER, "lot_x", parcel.get_centroid(), 1.6)
	check_true(water_lot != null, "the lot is on two grids")
	check_almost(util.get_load(POWER), 8.0, 0.001, "the lot draws before it is bulldozed")

	check_true(manager.remove_parcel(&"lot_x"), "the lot is bulldozed")
	check_eq(util.find_parcel_node(POWER, &"lot_x"), null, "its power connection point is gone")
	check_eq(util.find_parcel_node(WATER, &"lot_x"), null, "and its water connection point")
	check_almost(util.get_load(POWER), 0.0, 0.001, "the substation stops carrying a dead lot")
	check_true(util.get_outages().is_empty(), "a removed lot is not an outage")

	var saved := util.save_state()
	check_eq((saved["nodes"] as Array).size(), 1, "only the substation is saved")
	for row in saved["nodes"]:
		check_true(String(row["parcel_id"]).is_empty(), "no saved node names the dead lot")
	check_eq((saved["edges"] as Array).size(), 0, "the line went with the node")

	EventBus.hour_changed.emit(1, 1, 1, 1)
	check_eq(_toast_count("outage"), 0, "an hour later the dead lot raises no outage")
	_dispose(manager)
	_dispose(util)
	_end()


func test_rezoning_a_parcel_updates_its_demand_and_point() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	var parcel := _add_lot_parcel(manager, "lot_r", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_r", parcel.get_centroid(), UtilityConfig.demand_for(POWER, 0, 400.0, 0))
	var source := _add_source(util, &"substation", Vector2(-40.0, 0.0))
	_link(util, POWER, source.id, lot.id)
	check_almost(lot.demand, 8.0, 0.001, "400 m² residential draws 8 kW")
	check_almost(util.get_demand(POWER), 8.0, 0.001, "the wired lot is on the grid")

	parcel.zone = ZoneParcel.Zone.INDUSTRIAL
	manager.touch(&"lot_r")
	check_almost(lot.demand, 14.4, 0.0001, "a rezoned industrial lot charges 1.8x at once")
	check_almost(util.get_demand(POWER), 14.4, 0.0001, "and the grid sees the new draw")

	parcel.assign_polygon(PackedVector2Array([
		Vector2(100.0, 0.0),
		Vector2(120.0, 0.0),
		Vector2(120.0, 20.0),
		Vector2(100.0, 20.0),
	]), 0.0)
	manager.touch(&"lot_r")
	check_true(lot.position.is_equal_approx(Vector2(110.0, 10.0)), "a reshaped lot moves its connection point")
	_dispose(manager)
	_dispose(util)
	_end()


func test_reconnecting_an_existing_lot_applies_its_new_demand() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_g", Vector2(40.0, 0.0), 8.0)
	_link(util, POWER, source.id, lot.id)
	var other := _add_lot(util, POWER, "lot_h", Vector2(80.0, 0.0), 12.0)
	check_almost(util.get_demand(POWER), 8.0, 0.001, "only the wired lot is on the grid")

	var specs: Array[Dictionary] = [{
		"service": POWER,
		"a": {"kind": "parcel", "parcel_id": &"lot_g", "position": Vector2(40.0, 0.0), "demand": 14.4},
		"b": {"kind": "node", "node_id": other.id},
	}]
	check_true(CommandStack.commit(ConnectUtilityCommand.new(util, specs)), "the new line commits")
	check_almost(lot.demand, 14.4, 0.0001, "the existing node takes the rezoned draw")
	check_almost(util.get_demand(POWER), 26.4, 0.001, "14.4 + 12 on the grid")

	check_true(CommandStack.undo(), "undo the line")
	check_almost(lot.demand, 8.0, 0.0001, "undo puts the old draw back")
	check_almost(util.get_demand(POWER), 8.0, 0.001, "and the grid is back to one wired lot")
	_dispose(util)
	_end()


# --- refusals (review B3) and a freed service (B7) --------------------------

func test_a_refused_connection_toasts_the_reason() -> void:
	_begin()
	var util := _make_service()
	var source := _add_source(util, &"substation", Vector2(0.0, 0.0))
	var lot := _add_lot(util, POWER, "lot_d", Vector2(40.0, 0.0), 8.0)
	_link(util, POWER, source.id, lot.id)

	var duplicate: Array[Dictionary] = [{
		"service": POWER,
		"a": {"kind": "node", "node_id": source.id},
		"b": {"kind": "node", "node_id": lot.id},
	}]
	check_false(CommandStack.commit(ConnectUtilityCommand.new(util, duplicate)), "the same pair twice is refused")
	check_eq(_toast_count("already have a line"), 1, "and the refusal names the reason (contract §4 rule 2)")
	check_eq(util.get_edges(POWER).size(), 1, "no second line was laid")
	check_eq(CommandStack.get_undo_count(), 0, "a refused command is not pushed")

	check_false(
		CommandStack.commit(ConnectUtilityCommand.new(util, [] as Array[Dictionary])),
		"a gesture with no line is refused"
	)
	check_eq(_toast_count("Pick two different utility points to connect"), 1, "and that refusal is announced too")
	_dispose(util)
	_end()


func test_the_tool_survives_a_service_freed_between_two_clicks() -> void:
	_begin()
	var util := _make_service()
	var manager := _make_parcels()
	_add_lot_parcel(manager, "lot_z", Vector2(30.0, 0.0))
	var tool := _make_tool(util)
	tool.mode = UtilityTool.Mode.CONNECT
	check_true(_press(tool, Vector2(40.0, 10.0)), "the first click arms the lot")
	check_true(tool.is_armed(), "an end is pending")

	_dispose(util)
	check_false(_press(tool, Vector2(70.0, 10.0)), "the second click refuses a freed service")
	check_false(tool.is_armed(), "the stale end is cleared")
	check_true(_toast_count("can't connect right now") >= 1, "and the player is told why")
	_dispose(tool)
	_dispose(manager)
	_end()


# --- pure graph and demand maths -------------------------------------------

func test_network_reachability_and_removal() -> void:
	var network := UtilityNetwork.new(POWER)
	var node_a := _probe_node(&"unode_a", POWER, UtilityNode.Kind.SOURCE)
	node_a.capacity = 100.0
	node_a.active = true
	var node_b := _probe_node(&"unode_b", POWER, UtilityNode.Kind.JUNCTION)
	var node_c := _probe_node(&"unode_c", POWER, UtilityNode.Kind.PARCEL)
	node_c.parcel_id = &"lot_c"
	node_c.demand = 10.0
	check_true(network.add_node(node_a), "A added")
	check_true(network.add_node(node_b), "B added")
	check_true(network.add_node(node_c), "C added")
	check_false(network.add_node(node_a), "a duplicate node is refused")

	var edge_ab := UtilityEdge.new()
	edge_ab.id = &"uedge_ab"
	edge_ab.service = POWER
	edge_ab.node_a = &"unode_a"
	edge_ab.node_b = &"unode_b"
	var edge_bc := UtilityEdge.new()
	edge_bc.id = &"uedge_bc"
	edge_bc.service = POWER
	edge_bc.node_a = &"unode_b"
	edge_bc.node_b = &"unode_c"
	check_true(network.add_edge(edge_ab), "A-B added")
	check_true(network.add_edge(edge_bc), "B-C added")
	check_false(network.add_edge(edge_ab), "a duplicate edge is refused")

	check_true(network.is_reachable(&"unode_a", &"unode_c"), "A reaches C through B")
	check_eq(network.find_path(&"unode_a", &"unode_c"), [&"unode_a", &"unode_b", &"unode_c"] as Array[StringName], "the path is in order")
	check_almost(float(network.evaluate()["load"]), 10.0, 0.001, "C is served through the chain")

	check_true(network.remove_edge(&"uedge_bc"), "cut B-C")
	check_false(network.is_reachable(&"unode_a", &"unode_c"), "C is cut off")
	check_eq(network.find_path(&"unode_a", &"unode_c"), [] as Array[StringName], "no path")
	check_eq(int(network.evaluate()["status"]), int(UtilityNetwork.GridStatus.OK), "the A-B component is healthy")

	check_true(network.remove_node(&"unode_b"), "removing B")
	check_eq(network.get_edge_count(), 0, "its edge went with it")
	check_eq(network.get_node_count(), 2, "two nodes remain")


# --- placement ghost legibility (FU5 F7) ------------------------------------

func test_the_ghost_rim_and_footprint_read_on_top() -> void:
	var host := Node3D.new()
	get_tree_root().add_child(host)
	var ghost := BuildingGhost.new()
	ghost.setup(host, StockBlueprints.default_blueprint())
	var body := ghost.get_node_or_null("Body") as MeshInstance3D
	var outline := ghost.get_node_or_null("Footprint") as MeshInstance3D
	check_true(body != null, "the ghost carries its shell")
	check_true(outline != null, "the ghost carries its footprint outline")
	var material: ShaderMaterial = null
	if body != null:
		material = body.material_override as ShaderMaterial
	check_true(material != null, "the shell uses the ghost shader material")
	if material != null:
		check_true(material.shader != null, "the ghost shader loads")
		if material.shader != null:
			check_true(material.shader.code.contains("rim_alpha"), "the shader has a visible rim alpha term")
		check_true(
			float(material.get_shader_parameter("rim_strength")) >= 2.5,
			"the rim is strengthened past the old 1.4"
		)
		check_lt(float(material.get_shader_parameter("rim_power")), 2.0, "the rim is wide, not a 1-px edge")
		check_true(float(material.get_shader_parameter("rim_alpha")) > 0.0, "the rim adds opacity to the silhouette")
	var outline_material: StandardMaterial3D = null
	if outline != null:
		outline_material = outline.material_override as StandardMaterial3D
	check_true(outline_material != null, "the footprint has a material")
	if outline_material != null:
		check_true(outline_material.no_depth_test, "the footprint ignores depth, so the shell cannot hide it")
		check_true(outline_material.render_priority > 0, "the footprint sorts in front")
		ghost.update({"valid": false, "transform": Transform3D.IDENTITY})
		check_eq(outline_material.albedo_color, BuildingGhost.INVALID_COLOR, "invalid keeps the red outline")
		ghost.update({"valid": true, "transform": Transform3D.IDENTITY})
		check_eq(outline_material.albedo_color, BuildingGhost.VALID_COLOR, "valid keeps the blue outline")
	host.free()


func test_parcel_demand_scales_with_zone_and_density() -> void:
	var base := UtilityConfig.parcel_demand(0, 400.0, 0)
	check_almost(float(base[POWER]), 8.0, 0.0001, "400 m² residential, low density -> 8 kW")
	check_almost(float(base[WATER]), 1.6, 0.0001, "-> 1.6 m³/h")
	check_almost(float(base[SEWAGE]), 1.4, 0.0001, "-> 1.4 m³/h")
	check_almost(UtilityConfig.combined_load(base), 8.0 + 1.6 * 0.6 + 1.4 * 0.4, 0.0001, "kW-equivalent total")

	var dense := UtilityConfig.parcel_demand(0, 400.0, 2)
	check_almost(float(dense[POWER]), 19.2, 0.0001, "high density is 2.4x")
	var industrial := UtilityConfig.parcel_demand(3, 400.0, 0)
	check_almost(float(industrial[POWER]), 14.4, 0.0001, "industrial is 1.8x")
	var park := UtilityConfig.parcel_demand(4, 400.0, 0)
	check_almost(float(park[POWER]), 1.2, 0.0001, "a park draws 0.15x")
	check_eq(UtilityConfig.demand_for(WATER, 0, 400.0, 0), 1.6, "the per-service lookup agrees")
	check_eq(float(UtilityConfig.parcel_demand(0, 0.0, 0)[POWER]), 0.0, "no area, no demand")
	check_eq(UtilityConfig.service_unit(POWER), "kW", "the power unit")
	check_eq(UtilityConfig.source_service(&"compactor"), SEWAGE, "a compactor is a sewage source")
