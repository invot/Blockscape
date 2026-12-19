class_name UtilityService
extends Node
## Power, water and sewage: one UtilityNetwork per service, reachability from a
## source, per-parcel service status, and the hourly import bill.
##
## Registers as ServiceLocator &"utilities" in _ready() (contract §5c) and as the
## SaveService provider of the same id in _exit_tree()-guarded fashion. The frozen
## surface is is_served / get_load / get_capacity / get_outages / get_parcel_status;
## everything else here is additive for the tool, the overlay and the tests.
##
## Hourly order (P3.1 item 5): bill the active tie-ins with ONE EconomyManager
## transaction, re-evaluate every grid, then emit a toast only for lots that are
## newly unserved. A persistent outage is silent on later hours.
##
## The grids follow the district: `parcel_changed` re-prices and re-centres an
## existing connection point (rezoning, reshaping), and `parcel_removed` drops the
## lot's nodes and edges so a bulldozed lot is not charged, announced or saved. A
## load restores parcels before utilities (SaveSchema.SECTIONS), so the parcel clear
## at the start of a load cannot delete restored utility nodes.

signal network_changed()

const SAVE_VERSION := 1
const NODE_PREFIX := &"unode"
const EDGE_PREFIX := &"uedge"
const SERVICE_KEY := &"utilities"
const IMPORT_REASON := "Utility imports"
const UNPAID_MESSAGE := "Utility bills are unpaid, so outside water and power are cut off. Raise money, then reconnect."
const ACTION_CONNECT_UTILITIES := &"connect_utilities"

## service -> UtilityNetwork, in UtilityConfig.SERVICES order.
var _networks: Dictionary = {}
## service -> evaluate() result, rebuilt lazily after a change.
var _evaluations: Dictionary = {}
var _dirty: bool = true
## service -> {parcel_id: true} for the outage already announced this run.
var _outage_announced: Dictionary = {}
var _networks_ready := false
var _selection_refresh_queued := false


func _ready() -> void:
	_ensure_networks()
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SERVICE_KEY, self)
	if not EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.connect(_on_hour_changed)
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	if not EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.connect(_on_parcel_removed)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)
	if not network_changed.is_connected(_on_network_changed):
		network_changed.connect(_on_network_changed)


func _exit_tree() -> void:
	ServiceLocator.unregister(SERVICE_KEY, self)
	# Guarded form (CR-030): a freed instance must not erase a newer provider.
	SaveService.unregister_provider(SERVICE_KEY, self)
	if EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.disconnect(_on_hour_changed)
	if EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.disconnect(_on_parcel_changed)
	if EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.disconnect(_on_parcel_removed)
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if network_changed.is_connected(_on_network_changed):
		network_changed.disconnect(_on_network_changed)


# --- factories --------------------------------------------------------------

## An on-site source. The caller commits it through PlaceUtilityNodeCommand so the
## capital cost is charged (and refunded) by the command, never here.
static func make_source_node(kind: StringName, position: Vector2) -> UtilityNode:
	var node := UtilityNode.new()
	node.id = Ids.next(NODE_PREFIX)
	node.service = UtilityConfig.source_service(kind)
	node.kind = UtilityNode.Kind.SOURCE
	node.source_kind = kind
	node.position = position
	node.capacity = UtilityConfig.source_capacity(kind)
	return node


## A perimeter tie-in: buys fixed capacity for a flat hourly fee.
static func make_import_node(service_id: StringName, position: Vector2) -> UtilityNode:
	var node := UtilityNode.new()
	node.id = Ids.next(NODE_PREFIX)
	node.service = service_id
	node.kind = UtilityNode.Kind.INTERCONNECT
	node.position = position
	node.capacity = UtilityConfig.import_capacity(service_id)
	node.tariff_cents_per_hour = UtilityConfig.import_tariff(service_id)
	node.active = true
	return node


# --- networks and queries ---------------------------------------------------

func get_network(service_id: StringName) -> UtilityNetwork:
	_ensure_networks()
	return _networks.get(service_id) as UtilityNetwork


func get_nodes(service_id: StringName) -> Array[UtilityNode]:
	var network := get_network(service_id)
	if network == null:
		return []
	return network.get_nodes()


func get_edges(service_id: StringName) -> Array[UtilityEdge]:
	var network := get_network(service_id)
	if network == null:
		return []
	return network.get_edges()


## Named get_utility_node, not get_node: UtilityService extends Node and must not
## override the engine's scene-tree accessor.
func get_utility_node(service_id: StringName, node_id: StringName) -> UtilityNode:
	var network := get_network(service_id)
	if network == null:
		return null
	return network.get_node(node_id)


func get_utility_edge(service_id: StringName, edge_id: StringName) -> UtilityEdge:
	var network := get_network(service_id)
	if network == null:
		return null
	return network.get_edge(edge_id)


## Whole-grid numbers: capacity, demand, load, ratio, status, unserved, served map.
## Read-only for callers; the service rebuilds it after every mutation.
func get_service_state(service_id: StringName) -> Dictionary:
	_ensure_evaluated()
	return _evaluations.get(service_id, {})


func get_service_status(service_id: StringName) -> int:
	return int(get_service_state(service_id).get("status", UtilityNetwork.GridStatus.EMPTY))


func get_capacity(service_id: StringName) -> float:
	return float(get_service_state(service_id).get("capacity", 0.0))


func get_load(service_id: StringName) -> float:
	return float(get_service_state(service_id).get("load", 0.0))


func get_demand(service_id: StringName) -> float:
	return float(get_service_state(service_id).get("demand", 0.0))


func get_utilisation(service_id: StringName) -> float:
	return float(get_service_state(service_id).get("ratio", 0.0))


func is_node_served(service_id: StringName, node_id: StringName) -> bool:
	var state := get_service_state(service_id)
	var served: Dictionary = state.get("served", {})
	return bool(served.get(node_id, false))


## GridStatus of the connected component that holds `node_id` (UtilityNetwork
## publishes it per node). The overlay colours each line by this, so a healthy grid
## stays green while a second, disconnected grid is over capacity. EMPTY when the
## node is unknown.
func get_node_status(service_id: StringName, node_id: StringName) -> int:
	var statuses: Dictionary = get_service_state(service_id).get("node_status", {})
	return int(statuses.get(node_id, UtilityNetwork.GridStatus.EMPTY))


func is_served(parcel_id: StringName, service_id: StringName) -> bool:
	var state := get_service_state(service_id)
	var parcels: Dictionary = state.get("parcels", {})
	var row: Variant = parcels.get(parcel_id)
	if not (row is Dictionary):
		return false
	return bool((row as Dictionary).get("served", false))


## Lots with at least one unserved service, de-duplicated, in node insertion order.
func get_outages() -> Array[StringName]:
	_ensure_evaluated()
	var out: Array[StringName] = []
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var parcels: Dictionary = get_service_state(service_id).get("parcels", {})
		for raw_id in parcels.keys():
			var parcel_id := StringName(str(raw_id))
			var row: Dictionary = parcels[raw_id]
			if not bool(row.get("served", false)) and not out.has(parcel_id):
				out.append(parcel_id)
	return out


## Per-parcel card data (contract §5c). Service keys are booleans; "load" is the
## combined served draw in kW-equivalent, "demand" the combined connected draw.
func get_parcel_status(parcel_id: StringName) -> Dictionary:
	var out: Dictionary = {
		&"power": false,
		&"water": false,
		&"sewage": false,
		"load": 0.0,
		"demand": 0.0,
	}
	var demand: Dictionary = {&"power": 0.0, &"water": 0.0, &"sewage": 0.0}
	var served_demand: Dictionary = {&"power": 0.0, &"water": 0.0, &"sewage": 0.0}
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var node := find_parcel_node(service_id, parcel_id)
		if node == null:
			continue
		var served := is_served(parcel_id, service_id)
		out[service_id] = served
		demand[service_id] = node.demand
		if served:
			served_demand[service_id] = node.demand
	out["demand"] = UtilityConfig.combined_load(demand)
	out["load"] = UtilityConfig.combined_load(served_demand)
	return out


func find_parcel_node(service_id: StringName, parcel_id: StringName) -> UtilityNode:
	if parcel_id == &"":
		return null
	var network := get_network(service_id)
	if network == null:
		return null
	for node in network.get_nodes():
		if node.kind == UtilityNode.Kind.PARCEL and node.parcel_id == parcel_id:
			return node
	return null


## The closest node of this service within `radius`, or null.
func nearest_node(service_id: StringName, point: Vector2, radius: float) -> UtilityNode:
	var network := get_network(service_id)
	if network == null:
		return null
	var best: UtilityNode = null
	var best_distance := maxf(radius, 0.0)
	for node in network.get_nodes():
		var distance := node.position.distance_to(point)
		if distance <= best_distance:
			best = node
			best_distance = distance
	return best


func has_node_near(service_id: StringName, point: Vector2, radius: float) -> bool:
	return nearest_node(service_id, point, radius) != null


## The closest node of this service that is already served (fed by a working
## source or tie-in) within `radius`, or null. The inspector's one-click hookup
## uses it to join a lot to the nearest live main.
func nearest_served_node(service_id: StringName, point: Vector2, radius: float) -> UtilityNode:
	var network := get_network(service_id)
	if network == null:
		return null
	var best: UtilityNode = null
	var best_distance := maxf(radius, 0.0)
	for node in network.get_nodes():
		if not is_node_served(service_id, node.id):
			continue
		var distance := node.position.distance_to(point)
		if distance <= best_distance:
			best = node
			best_distance = distance
	return best


## Flat cost of every active tie-in, per in-game hour. One transaction, not one per
## node (P3.1 item 5).
func get_import_cost_per_hour() -> int:
	_ensure_networks()
	var total := 0
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var network := get_network(service_id)
		if network == null:
			continue
		for node in network.get_nodes():
			if node.kind == UtilityNode.Kind.INTERCONNECT and node.active:
				total += maxi(node.tariff_cents_per_hour, 0)
	return total


# --- mutations --------------------------------------------------------------

func insert_node(node: UtilityNode) -> bool:
	if node == null or node.id == &"":
		return false
	var network := get_network(node.service)
	if network == null or not network.add_node(node):
		return false
	Ids.observe(node.id)
	_mark_dirty()
	return true


func remove_node(service_id: StringName, node_id: StringName) -> bool:
	var network := get_network(service_id)
	if network == null or not network.remove_node(node_id):
		return false
	_mark_dirty()
	return true


func insert_edge(edge: UtilityEdge) -> bool:
	if edge == null or edge.id == &"":
		return false
	var network := get_network(edge.service)
	if network == null or not network.add_edge(edge):
		return false
	Ids.observe(edge.id)
	_mark_dirty()
	return true


func remove_edge(service_id: StringName, edge_id: StringName) -> bool:
	var network := get_network(service_id)
	if network == null or not network.remove_edge(edge_id):
		return false
	_mark_dirty()
	return true


## The lot's connection point on one service. Reuses the existing node; a new one is
## inserted here, so a command that calls this must record the id for its undo.
func ensure_parcel_node(service_id: StringName, parcel_id: StringName, position: Vector2, demand: float) -> UtilityNode:
	if parcel_id == &"":
		return null
	var existing := find_parcel_node(service_id, parcel_id)
	if existing != null:
		if not is_equal_approx(existing.demand, maxf(demand, 0.0)):
			existing.demand = maxf(demand, 0.0)
			_mark_dirty()
		return existing
	var node := UtilityNode.new()
	node.id = Ids.next(NODE_PREFIX)
	node.service = service_id
	node.kind = UtilityNode.Kind.PARCEL
	node.parcel_id = parcel_id
	node.position = position
	node.demand = maxf(demand, 0.0)
	if not insert_node(node):
		return null
	return node


func set_parcel_demand(parcel_id: StringName, service_id: StringName, demand: float) -> bool:
	var node := find_parcel_node(service_id, parcel_id)
	if node == null:
		return false
	var next := maxf(demand, 0.0)
	if is_equal_approx(node.demand, next):
		return true
	node.demand = next
	_mark_dirty()
	return true


## Drop every node and edge (load path). One change signal, not one per row.
func clear() -> void:
	_ensure_networks()
	for network in _networks.values():
		var service_network := network as UtilityNetwork
		if service_network != null:
			service_network.clear()
	_outage_announced.clear()
	_mark_dirty()


# --- parcel lifecycle -------------------------------------------------------


## A bulldozed lot takes its connection points with it: no demand, no outage, no row
## in save_state(). Removal goes straight to the networks so the three services emit
## one change, not one each.
func _on_parcel_removed(parcel_id: StringName) -> void:
	if parcel_id == &"":
		return
	var removed := false
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var node := find_parcel_node(service_id, parcel_id)
		if node == null:
			continue
		var network := get_network(service_id)
		if network != null and network.remove_node(node.id):
			removed = true
	if not removed:
		return
	for raw_service in UtilityConfig.SERVICES:
		var announced: Dictionary = _outage_announced.get(StringName(str(raw_service)), {})
		announced.erase(parcel_id)
	_mark_dirty()


## A lot that was rezoned or reshaped re-prices and re-centres its existing connection
## point (review B5). A lot with no node yet is left alone: nothing is connected to it.
func _on_parcel_changed(parcel_id: StringName) -> void:
	if parcel_id == &"":
		return
	var registry := ServiceLocator.get_service(&"parcels") as ParcelManager
	if registry == null or not is_instance_valid(registry):
		return
	var parcel := registry.get_parcel(parcel_id)
	if parcel == null:
		return
	var demand := UtilityConfig.parcel_demand(int(parcel.zone), parcel.get_area(), parcel.density)
	var centroid := parcel.get_centroid()
	var changed := false
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var node := find_parcel_node(service_id, parcel_id)
		if node == null:
			continue
		var next := maxf(float(demand.get(service_id, 0.0)), 0.0)
		if not is_equal_approx(node.demand, next):
			node.demand = next
			changed = true
		if not node.position.is_equal_approx(centroid):
			node.position = centroid
			changed = true
	if changed:
		_mark_dirty()


# --- one-click lot hookup (UX1.5, PLAN §3.4) --------------------------------

## The lot a placed building belongs to, resolved the way the building lane
## does: the stored parcel_id when that lot still exists, then the lots that
## name the building, then the lot under the building's origin.
static func resolve_building_parcel_id(instance: Object) -> StringName:
	if instance == null or not is_instance_valid(instance):
		return &""
	var lot_id := &""
	var raw_lot: Variant = instance.get("parcel_id")
	if raw_lot != null:
		lot_id = StringName(str(raw_lot))
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels == null:
		return lot_id
	if lot_id != &"" and parcels.has_method("get_parcel"):
		if not (parcels.call("get_parcel", lot_id) is ZoneParcel):
			lot_id = &""
	if lot_id == &"" and parcels.has_method("get_parcels_for_building"):
		var raw_id: Variant = instance.get("id")
		var building_id := StringName(str(raw_id)) if raw_id != null else &""
		if building_id != &"":
			var lots: Variant = parcels.call("get_parcels_for_building", building_id)
			if lots is Array and not (lots as Array).is_empty():
				var first: Variant = (lots as Array)[0]
				if first is ZoneParcel:
					lot_id = (first as ZoneParcel).id
	if lot_id == &"" and parcels.has_method("parcel_at"):
		var raw_transform: Variant = instance.get("transform")
		if raw_transform is Transform3D:
			var origin: Vector3 = (raw_transform as Transform3D).origin
			var found: Variant = parcels.call("parcel_at", Vector2(origin.x, origin.z))
			if found is ZoneParcel:
				lot_id = (found as ZoneParcel).id
	return lot_id


func _on_action_requested(action_id: StringName, target: Object) -> void:
	if action_id == ACTION_CONNECT_UTILITIES:
		connect_building_utilities(target)


## A selected building's card shows live service status, so a utility change
## re-reads it. Deferred: the change can fire while the card's own action button
## is still emitting, and the card rebuilds its buttons on a selection change.
func _on_network_changed() -> void:
	if _selection_refresh_queued:
		return
	_selection_refresh_queued = true
	_refresh_selected_building.call_deferred()


func _refresh_selected_building() -> void:
	_selection_refresh_queued = false
	if not is_inside_tree():
		return
	var selected: Object = SelectionService.get_selected()
	if selected == null or not is_instance_valid(selected):
		return
	if not selected.has_method("get_inspect_kind"):
		return
	if StringName(str(selected.call("get_inspect_kind"))) != &"building":
		return
	SelectionService.set_selection(null)
	SelectionService.set_selection(selected)


## Connect one building's lot to the nearest served network of every service it
## lacks, as one undoable group. Charges the normal connection fee per service.
## Returns true when every missing service is now served.
func connect_building_utilities(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var raw_transform: Variant = target.get("transform")
	var origin := Vector3.ZERO
	if raw_transform is Transform3D:
		origin = (raw_transform as Transform3D).origin
	var parcel_id := resolve_building_parcel_id(target)
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	var parcel: ZoneParcel = null
	if parcel_id != &"" and parcels != null and parcels.has_method("get_parcel"):
		var found: Variant = parcels.call("get_parcel", parcel_id)
		if found is ZoneParcel:
			parcel = found as ZoneParcel
	if parcel == null:
		EventBus.notice_posted.emit({
			"text": "This building is not on a lot, so it can't connect. Place it on a lot first.",
			"severity": 1,
			"focus": origin,
		})
		return false
	var anchor := parcel.get_centroid()
	var status: Dictionary = get_parcel_status(parcel_id)
	var missing: Array[StringName] = []
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		if not bool(status.get(service_id, false)):
			missing.append(service_id)
	if missing.is_empty():
		EventBus.notice_posted.emit({
			"text": "Water and power are already connected.",
			"severity": 0,
			"focus": origin,
		})
		return true
	var specs: Array[Dictionary] = []
	var reach := int(UtilityConfig.CONNECT_REACH_M)
	for service_id in missing:
		var existing := find_parcel_node(service_id, parcel_id)
		if existing != null:
			var reachable: Dictionary = get_service_state(service_id).get("reachable", {})
			if bool(reachable.get(existing.id, false)):
				var grid_name := UtilityConfig.service_label(service_id).to_lower()
				EventBus.notice_posted.emit({
					"text": "The %s grid is full, so this lot still has no %s. Add a %s or tie-in first." % [
						grid_name,
						grid_name,
						UtilityConfig.service_main_label(service_id),
					],
					"severity": 1,
					"focus": origin,
				})
				return false
		var nearest := nearest_served_node(service_id, anchor, UtilityConfig.CONNECT_REACH_M)
		if nearest == null:
			EventBus.notice_posted.emit({
				"text": "No %s within %d m. Lay a %s toward this lot first." % [
					UtilityConfig.service_main_label(service_id),
					reach,
					UtilityConfig.service_line_label(service_id),
				],
				"severity": 1,
				"focus": origin,
			})
			return false
		var demand := UtilityConfig.demand_for(service_id, int(parcel.zone), parcel.get_area(), parcel.density)
		specs.append({
			"service": service_id,
			"a": {"kind": "node", "node_id": nearest.id},
			"b": {
				"kind": "parcel",
				"parcel_id": parcel_id,
				"position": anchor,
				"demand": demand,
			},
		})
	var fee := UtilityConfig.CONNECT_FEE_CENTS
	var total_cost := fee * missing.size()
	if total_cost > 0 and not EconomyManager.can_afford(total_cost):
		EventBus.notice_posted.emit({
			"text": "Not enough money to connect. This costs %s and you have %s. Raise money, then try again." % [
				EconomyManager.format_cents(total_cost),
				EconomyManager.format_cents(EconomyManager.get_balance_cents()),
			],
			"severity": 1,
			"focus": origin,
		})
		return false
	CommandStack.begin_group(&"connect_utilities")
	var ok := true
	for spec in specs:
		var command := ConnectUtilityCommand.new(self, [spec], fee)
		if not CommandStack.commit(command):
			ok = false
			break
	CommandStack.end_group()
	if not ok:
		return false
	EventBus.notice_posted.emit({
		"text": "Connected water and power.",
		"severity": 0,
		"undo": true,
	})
	return true


# --- hourly tick ------------------------------------------------------------

func _on_hour_changed(_hour: int, _day: int, _month: int, _year: int) -> void:
	_bill_imports()
	_dirty = true
	_evaluate_all(true)
	_publish_hourly_cashflow()


## The HUD's hourly figure (ui/vitals/vitals_module.gd) reads
## EconomyManager.hourly_cashflow_cents. EconomyManager exposes only a whole-value
## setter, so this lane publishes its own contribution to that number: minus the
## import reservation fee, recomputed every hour, so it follows tie-ins that are
## bought or cut. CR-033 asks for an additive API instead, because a second producer
## of hourly cash flow would overwrite this one.
func _publish_hourly_cashflow() -> void:
	EconomyManager.set_hourly_cashflow(-get_import_cost_per_hour())


func _bill_imports() -> void:
	var total := get_import_cost_per_hour()
	if total <= 0:
		return
	if EconomyManager.deduct(total, IMPORT_REASON):
		return
	# Refuse to run a grid we cannot pay for: cut every tie-in, tell the player once.
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var network := get_network(service_id)
		if network == null:
			continue
		for node in network.get_nodes():
			if node.kind == UtilityNode.Kind.INTERCONNECT and node.active:
				node.active = false
	_mark_dirty()
	EventBus.toast.emit(2, UNPAID_MESSAGE)


# --- internals --------------------------------------------------------------

func _ensure_networks() -> void:
	if _networks_ready:
		return
	_networks.clear()
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		_networks[service_id] = UtilityNetwork.new(service_id)
	_networks_ready = true


func _mark_dirty() -> void:
	_dirty = true
	_evaluations.clear()
	network_changed.emit()


func _ensure_evaluated() -> void:
	if _dirty:
		_evaluate_all(false)


func _evaluate_all(announce_outages: bool) -> void:
	_ensure_networks()
	_evaluations.clear()
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var network := get_network(service_id)
		if network != null:
			_evaluations[service_id] = network.evaluate()
	_dirty = false
	if announce_outages:
		_announce_new_outages()


## One toast per service per newly unserved lot; a persistent outage is silent.
func _announce_new_outages() -> void:
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var seen: Dictionary = _outage_announced.get(service_id, {})
		var still: Dictionary = {}
		var fresh := 0
		var parcels: Dictionary = get_service_state(service_id).get("parcels", {})
		for raw_id in parcels.keys():
			var parcel_id := StringName(str(raw_id))
			var row: Dictionary = parcels[raw_id]
			if bool(row.get("served", false)):
				continue
			still[parcel_id] = true
			if not seen.has(parcel_id):
				fresh += 1
		_outage_announced[service_id] = still
		if fresh == 0:
			continue
		var label := UtilityConfig.service_label(service_id)
		var main := UtilityConfig.service_main_label(service_id)
		var pronoun := "it" if fresh == 1 else "them"
		EventBus.toast.emit(1, "%s is out on %d lot%s. Connect %s to a working %s." % [
			label, fresh, "" if fresh == 1 else "s", pronoun, main
		])


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	_ensure_networks()
	var node_rows: Array = []
	var edge_rows: Array = []
	for raw_service in UtilityConfig.SERVICES:
		var service_id := StringName(str(raw_service))
		var network := get_network(service_id)
		if network == null:
			continue
		for node in network.get_nodes():
			node_rows.append(node.to_row())
		for edge in network.get_edges():
			edge_rows.append(edge.to_row())
	return {"nodes": node_rows, "edges": edge_rows}


func load_state(state: Dictionary) -> Error:
	clear()
	var node_rows: Variant = state.get("nodes", [])
	if node_rows is Array:
		for raw_row in node_rows:
			if not (raw_row is Dictionary):
				push_warning("UtilityService.load_state(): skipping a non-dictionary node row.")
				continue
			var node := UtilityNode.from_row(raw_row)
			if node == null or not UtilityConfig.is_service(node.service):
				push_warning("UtilityService.load_state(): skipped an unusable node row.")
				continue
			var network := get_network(node.service)
			if network == null or not network.add_node(node):
				push_warning("UtilityService.load_state(): node '%s' could not be restored." % node.id)
				continue
			Ids.observe(node.id)
	var edge_rows: Variant = state.get("edges", [])
	if edge_rows is Array:
		for raw_row in edge_rows:
			if not (raw_row is Dictionary):
				push_warning("UtilityService.load_state(): skipping a non-dictionary edge row.")
				continue
			var edge := UtilityEdge.from_row(raw_row)
			if edge == null or not UtilityConfig.is_service(edge.service):
				push_warning("UtilityService.load_state(): skipped an unusable edge row.")
				continue
			var network := get_network(edge.service)
			if network == null or not network.add_edge(edge):
				push_warning("UtilityService.load_state(): edge '%s' could not be restored." % edge.id)
				continue
			Ids.observe(edge.id)
	_mark_dirty()
	return OK
