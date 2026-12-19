class_name ConnectUtilityCommand
extends EditorCommand
## Lay one or more utility lines in one gesture: a lot to a source, a source to a
## source, or a lot to a lot, for one service or all three. A parcel endpoint that has
## no node yet gets one here, and undo removes exactly the nodes this command created
## (the parcel nodes that already existed stay).
##
## Lines are free to lay; only the sources and tie-ins have a capital cost. The whole
## gesture is one undo entry (skills/11 §5). A refused gesture emits a toast naming the
## reason (contract §4 rule 2).
##
## A lot that already had a connection point keeps it, but takes the demand this
## gesture priced for it (review B5): rezone a lot, reconnect it, and the grid charges
## the new draw. Undo restores the previous draw.

const REASON := "Utility connection"

var service: UtilityService = null

## One entry per line: {"service": StringName, "a": endpoint, "b": endpoint}.
## An endpoint is {"kind": "node", "node_id": ...} or
## {"kind": "parcel", "parcel_id": ..., "position": Vector2, "demand": float}.
var _specs: Array[Dictionary] = []
var _edges: Array[UtilityEdge] = []
var _created_nodes: Array[UtilityNode] = []
## One entry per existing parcel node whose draw this gesture re-prices:
## {"service": StringName, "parcel_id": StringName, "previous": float, "next": float}.
var _demand_updates: Array[Dictionary] = []
var _paid := false


## `p_cost_cents` is the one-off connection cost this gesture charges inside
## execute() and refunds inside undo(). Zero for the free hand-laid lines the
## utility tool lays; the inspector's one-click hookup passes the normal fee.
func _init(p_service: UtilityService = null, specs: Array[Dictionary] = [], p_cost_cents: int = 0) -> void:
	super(&"utility_connect", -absi(p_cost_cents))
	service = p_service
	_specs = specs.duplicate()
	_paid = false
	_build()


func get_description() -> String:
	return "Connect %d utility line%s" % [_edges.size(), "" if _edges.size() == 1 else "s"]


func execute() -> bool:
	if service == null or not is_instance_valid(service):
		EventBus.toast.emit(2, "Utilities can't connect right now. Try again in a moment.")
		return false
	if _edges.is_empty():
		EventBus.toast.emit(1, "Pick two different utility points to connect.")
		return false
	var price := -cost_cents
	if price > 0:
		if not EconomyManager.can_afford(price):
			EventBus.toast.emit(1, _not_enough_money(price))
			return false
		if not EconomyManager.deduct(price, REASON):
			EventBus.toast.emit(1, _not_enough_money(price))
			return false
		_paid = true
	var inserted_nodes: Array[StringName] = []
	for node in _created_nodes:
		if service.get_utility_node(node.service, node.id) != null:
			continue
		if not service.insert_node(node):
			_remove_nodes(inserted_nodes)
			_refund()
			EventBus.toast.emit(2, "Couldn't add this lot to the utility grid. Try again.")
			return false
		inserted_nodes.append(node.id)
	var inserted_edges: Array[StringName] = []
	for edge in _edges:
		if service.get_utility_edge(edge.service, edge.id) != null:
			continue
		if not service.insert_edge(edge):
			for index in inserted_edges.size():
				service.remove_edge(edge.service, inserted_edges[index])
			_remove_nodes(inserted_nodes)
			_refund()
			EventBus.toast.emit(1, _refusal_reason(edge))
			return false
		inserted_edges.append(edge.id)
	_apply_demand(&"next")
	return true


func _not_enough_money(price: int) -> String:
	return "Not enough money: this costs %s and you have %s. Raise money, then try again." % [
		EconomyManager.format_cents(price),
		EconomyManager.format_cents(EconomyManager.get_balance_cents()),
	]


func _refund() -> void:
	if not _paid:
		return
	var price := -cost_cents
	if price > 0:
		EconomyManager.credit(price, "Undo utility connection")
	_paid = false


## Contract §4 rule 2: a refused command says why. The common case is a second line
## between two points that already share one, which UtilityNetwork refuses.
func _refusal_reason(edge: UtilityEdge) -> String:
	var network := service.get_network(edge.service)
	if network != null and network.edge_connected(edge.node_a, edge.node_b):
		return "These two points already have a line between them. Pick two different points."
	return "Couldn't lay this utility line. Pick two different points and try again."


func undo() -> bool:
	if service == null or not is_instance_valid(service):
		return false
	for edge in _edges:
		service.remove_edge(edge.service, edge.id)
	for node in _created_nodes:
		service.remove_node(node.service, node.id)
	_apply_demand(&"previous")
	_refund()
	return true


## Save shape (contract §5b): ids and primitives, no Resource references.
func to_dict() -> Dictionary:
	var links: Array = []
	for edge in _edges:
		links.append(edge.to_row())
	return {
		"kind": "utility_connect",
		"cost_cents": cost_cents,
		"links": links,
	}


# --- construction -----------------------------------------------------------

## Resolve the endpoints once, at construction, so execute/redo always create the
## same node and edge ids.
func _build() -> void:
	if service == null:
		return
	var seen_links: Dictionary = {}
	var created_parcels: Dictionary = {}
	for raw_spec in _specs:
		if not (raw_spec is Dictionary):
			continue
		var spec: Dictionary = raw_spec
		var service_id := StringName(str(spec.get("service", "")))
		if not UtilityConfig.is_service(service_id):
			continue
		var endpoint_a: Dictionary = spec.get("a", {})
		var endpoint_b: Dictionary = spec.get("b", {})
		var node_a := _resolve_node(service_id, endpoint_a, created_parcels)
		var node_b := _resolve_node(service_id, endpoint_b, created_parcels)
		if node_a == null or node_b == null or node_a.id == node_b.id:
			continue
		var link_key := "%s|%s|%s" % [String(service_id), String(node_a.id), String(node_b.id)]
		var reverse_key := "%s|%s|%s" % [String(service_id), String(node_b.id), String(node_a.id)]
		if seen_links.has(link_key) or seen_links.has(reverse_key):
			continue
		seen_links[link_key] = true
		var edge := UtilityEdge.new()
		edge.id = Ids.next(&"uedge")
		edge.service = service_id
		edge.node_a = node_a.id
		edge.node_b = node_b.id
		_edges.append(edge)


## The node for one endpoint, creating and remembering a parcel node when needed.
## `created_parcels` prevents two lines to the same lot from making two nodes.
func _resolve_node(service_id: StringName, endpoint: Dictionary, created_parcels: Dictionary) -> UtilityNode:
	if endpoint.is_empty():
		return null
	var kind := str(endpoint.get("kind", ""))
	if kind == "node":
		return service.get_utility_node(service_id, StringName(str(endpoint.get("node_id", ""))))
	if kind != "parcel":
		return null
	var parcel_id := StringName(str(endpoint.get("parcel_id", "")))
	if parcel_id == &"":
		return null
	var existing := service.find_parcel_node(service_id, parcel_id)
	if existing != null:
		_note_demand(service_id, parcel_id, existing, endpoint)
		return existing
	var parcel_key := "%s|%s" % [String(service_id), String(parcel_id)]
	if created_parcels.has(parcel_key):
		return created_parcels[parcel_key] as UtilityNode
	var node := UtilityNode.new()
	node.id = Ids.next(&"unode")
	node.service = service_id
	node.kind = UtilityNode.Kind.PARCEL
	node.parcel_id = parcel_id
	node.position = endpoint.get("position", Vector2.ZERO)
	node.demand = maxf(float(endpoint.get("demand", 0.0)), 0.0)
	created_parcels[parcel_key] = node
	_created_nodes.append(node)
	return node


## Record the draw this gesture priced for an existing point, once per parcel and
## service, with the value undo puts back.
func _note_demand(service_id: StringName, parcel_id: StringName, node: UtilityNode, endpoint: Dictionary) -> void:
	if not endpoint.has("demand"):
		return
	var next := maxf(float(endpoint.get("demand", 0.0)), 0.0)
	if is_equal_approx(node.demand, next):
		return
	for entry in _demand_updates:
		if entry.get("parcel_id", &"") == parcel_id and entry.get("service", &"") == service_id:
			return
	_demand_updates.append({
		"service": service_id,
		"parcel_id": parcel_id,
		"previous": node.demand,
		"next": next,
	})


func _apply_demand(role: StringName) -> void:
	if service == null or not is_instance_valid(service):
		return
	for entry in _demand_updates:
		var parcel_id: StringName = entry.get("parcel_id", &"")
		var service_id: StringName = entry.get("service", &"")
		service.set_parcel_demand(parcel_id, service_id, float(entry.get(role, 0.0)))


func _remove_nodes(node_ids: Array[StringName]) -> void:
	for node_id in node_ids:
		for node in _created_nodes:
			if node.id == node_id:
				service.remove_node(node.service, node_id)
				break
