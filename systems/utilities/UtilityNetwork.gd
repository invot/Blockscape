class_name UtilityNetwork
extends RefCounted
## One service's grid: nodes, undirected edges, and the evaluation that answers
## "capacity, load, reachability from a source, served or not" for every node.
##
## Capacity is per connected component: a substation on the other side of a missing
## cable gives this lot nothing, which is the failure the prompt asks us to prove.
## Parcels are served in insertion order until the component's capacity is used up;
## a lot is served whole or not at all, never half-supplied.
##
## Pure data + maths: no tree, no money, no signals. UtilityService owns the nodes
## and emits the change signal.

## Grid condition. EMPTY = nothing built; OK = below 90 %; STRAINED = 90..100 %
## (the overlay's amber); OVERLOADED = demand above capacity, or demand with no
## supply at all (the overlay's red).
enum GridStatus { EMPTY, OK, STRAINED, OVERLOADED }

const EPSILON := 0.000001

var service: StringName = &""

var _nodes: Dictionary = {} ## StringName -> UtilityNode
var _node_order: Array[StringName] = []
var _edges: Dictionary = {} ## StringName -> UtilityEdge
var _edge_order: Array[StringName] = []
var _adjacency: Dictionary = {} ## StringName -> Array[StringName] of edge ids


func _init(p_service: StringName = &"") -> void:
	service = p_service


# --- nodes ------------------------------------------------------------------

func add_node(node: UtilityNode) -> bool:
	if node == null or node.id == &"":
		return false
	if node.service != service:
		return false
	if _nodes.has(node.id):
		return false
	_nodes[node.id] = node
	_node_order.append(node.id)
	_adjacency[node.id] = []
	return true


func get_node(node_id: StringName) -> UtilityNode:
	var node: Variant = _nodes.get(node_id)
	if node == null:
		return null
	return node as UtilityNode


func has_node(node_id: StringName) -> bool:
	return _nodes.has(node_id)


## Insertion order, so a served/unserved split is deterministic.
func get_nodes() -> Array[UtilityNode]:
	var out: Array[UtilityNode] = []
	for node_id in _node_order:
		var node := get_node(node_id)
		if node != null:
			out.append(node)
	return out


## Remove a node and every edge attached to it. True when the node existed.
func remove_node(node_id: StringName) -> bool:
	if not _nodes.has(node_id):
		return false
	for edge_id in (_adjacency.get(node_id, []) as Array).duplicate():
		remove_edge(StringName(str(edge_id)))
	_nodes.erase(node_id)
	_node_order.erase(node_id)
	_adjacency.erase(node_id)
	return true


func get_node_count() -> int:
	return _node_order.size()


## Drop every node and edge. The service re-evaluates after this.
func clear() -> void:
	_nodes.clear()
	_node_order.clear()
	_edges.clear()
	_edge_order.clear()
	_adjacency.clear()


# --- edges ------------------------------------------------------------------

func add_edge(edge: UtilityEdge) -> bool:
	if edge == null or edge.id == &"":
		return false
	if edge.service != service:
		return false
	if _edges.has(edge.id):
		return false
	if edge.node_a == edge.node_b:
		return false
	if not _nodes.has(edge.node_a) or not _nodes.has(edge.node_b):
		return false
	if edge_connected(edge.node_a, edge.node_b):
		return false
	_edges[edge.id] = edge
	_edge_order.append(edge.id)
	(_adjacency[edge.node_a] as Array).append(edge.id)
	(_adjacency[edge.node_b] as Array).append(edge.id)
	return true


func get_edge(edge_id: StringName) -> UtilityEdge:
	var edge: Variant = _edges.get(edge_id)
	if edge == null:
		return null
	return edge as UtilityEdge


func get_edges() -> Array[UtilityEdge]:
	var out: Array[UtilityEdge] = []
	for edge_id in _edge_order:
		var edge := get_edge(edge_id)
		if edge != null:
			out.append(edge)
	return out


func remove_edge(edge_id: StringName) -> bool:
	var edge := get_edge(edge_id)
	if edge == null:
		return false
	_edges.erase(edge_id)
	_edge_order.erase(edge_id)
	for node_id in [edge.node_a, edge.node_b]:
		var attached: Array = _adjacency.get(node_id, [])
		attached.erase(edge_id)
	return true


func get_edge_count() -> int:
	return _edge_order.size()


func edge_connected(node_a: StringName, node_b: StringName) -> bool:
	for edge_id in _adjacency.get(node_a, []):
		var edge := get_edge(StringName(str(edge_id)))
		if edge != null and edge.touches(node_b):
			return true
	return false


# --- reachability -----------------------------------------------------------

## Node ids from `from_id` to `to_id` over the edges, both ends included. Empty
## when either end is missing or no path exists.
func find_path(from_id: StringName, to_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if not _nodes.has(from_id) or not _nodes.has(to_id):
		return out
	if from_id == to_id:
		out.append(from_id)
		return out
	var parent: Dictionary = {from_id: &""}
	var queue: Array[StringName] = [from_id]
	while not queue.is_empty():
		var current := StringName(str(queue.pop_front()))
		for raw_edge in _adjacency.get(current, []):
			var edge := get_edge(StringName(str(raw_edge)))
			if edge == null:
				continue
			var neighbour := edge.other(current)
			if neighbour == &"" or not _nodes.has(neighbour) or parent.has(neighbour):
				continue
			parent[neighbour] = current
			if neighbour == to_id:
				var cursor := to_id
				while cursor != &"":
					out.push_front(cursor)
					cursor = StringName(str(parent.get(cursor, "")))
				return out
			queue.append(neighbour)
	return out


func is_reachable(from_id: StringName, to_id: StringName) -> bool:
	return not find_path(from_id, to_id).is_empty()


# --- evaluation -------------------------------------------------------------

## Everything the service, the overlay and the tests ask about this grid.
##
##   capacity  sum of active source + tie-in capacity in every component
##   demand    draw of the parcel nodes that can reach a source
##   load      draw actually met (parcels served, whole units)
##   ratio     worst demand / capacity over the components that have supply, 0 when
##             nothing in the grid has capacity
##   status    GridStatus of the worst component that has capacity: two disconnected
##             grids are judged one by one, never as one shared pool (review B1). A
##             component with no capacity is not a grid, so an isolated lot beside a
##             live source leaves the service OK.
##   reachable {node_id: bool}   the node's component has capacity
##   served    {node_id: bool}   sources are true; a parcel is true when it is met
##   parcels   {parcel_id: {"served": bool, "demand": float, "node_id": StringName}}
##   node_status {node_id: int} GridStatus of that node's component (EMPTY without supply),
##             which is what the overlay colours a line by
func evaluate() -> Dictionary:
	var component_of: Dictionary = {}
	var component_capacity: Dictionary = {}
	var component_remaining: Dictionary = {}
	var component_demand: Dictionary = {}
	var next_component := 0

	for node_id in _node_order:
		if component_of.has(node_id):
			continue
		var members: Array[StringName] = []
		var queue: Array[StringName] = [node_id]
		component_of[node_id] = next_component
		while not queue.is_empty():
			var current := StringName(str(queue.pop_back()))
			members.append(current)
			for raw_edge in _adjacency.get(current, []):
				var edge := get_edge(StringName(str(raw_edge)))
				if edge == null:
					continue
				var neighbour := edge.other(current)
				if neighbour == &"" or not _nodes.has(neighbour) or component_of.has(neighbour):
					continue
				component_of[neighbour] = next_component
				queue.append(neighbour)
		var capacity := 0.0
		for member in members:
			var node := get_node(member)
			if node == null or not node.active:
				continue
			if node.kind == UtilityNode.Kind.SOURCE or node.kind == UtilityNode.Kind.INTERCONNECT:
				if node.capacity > 0.0:
					capacity += node.capacity
		component_capacity[next_component] = capacity
		component_remaining[next_component] = capacity
		component_demand[next_component] = 0.0
		next_component += 1

	var total_capacity := 0.0
	for raw_capacity in component_capacity.values():
		total_capacity += float(raw_capacity)

	var reachable: Dictionary = {}
	var served: Dictionary = {}
	var parcels: Dictionary = {}
	var total_demand := 0.0
	var total_load := 0.0

	for node_id in _node_order:
		var node := get_node(node_id)
		if node == null:
			continue
		var component := int(component_of.get(node_id, -1))
		var on_grid := float(component_capacity.get(component, 0.0)) > 0.0
		reachable[node_id] = on_grid
		if node.kind != UtilityNode.Kind.PARCEL:
			# Sources, tie-ins and junctions are the grid itself; a junction cut off
			# from every source is dark like the lots behind it.
			served[node_id] = on_grid
			continue
		var demand := maxf(node.demand, 0.0)
		if on_grid:
			total_demand += demand
			component_demand[component] = float(component_demand.get(component, 0.0)) + demand
		var remaining := float(component_remaining.get(component, 0.0))
		var met := on_grid and remaining + EPSILON >= demand
		served[node_id] = met
		if met:
			remaining = maxf(remaining - demand, 0.0)
			total_load += demand
		component_remaining[component] = remaining
		if node.parcel_id != &"":
			parcels[node.parcel_id] = {
				"served": met,
				"demand": demand,
				"node_id": node.id,
			}

	# One status per supplied component, then the worst of them: a spare grid must not
	# average away a local overload (review B1).
	var component_status: Dictionary = {}
	var worst_status := GridStatus.EMPTY
	var ratio := 0.0
	for raw_component in component_capacity.keys():
		var component := int(raw_component)
		var capacity := float(component_capacity[raw_component])
		if capacity <= 0.0:
			continue
		var demand := float(component_demand.get(raw_component, 0.0))
		var component_ratio := demand / capacity
		var component_state := GridStatus.OK
		if component_ratio > 1.0 + EPSILON:
			component_state = GridStatus.OVERLOADED
		elif component_ratio >= UtilityConfig.STRAIN_FRACTION - EPSILON:
			component_state = GridStatus.STRAINED
		component_status[component] = int(component_state)
		ratio = maxf(ratio, component_ratio)
		worst_status = maxi(worst_status, int(component_state))

	var status := GridStatus.EMPTY
	if not _node_order.is_empty():
		if total_capacity <= 0.0:
			status = GridStatus.OVERLOADED
		else:
			status = worst_status

	var node_status: Dictionary = {}
	for node_id in _node_order:
		var component := int(component_of.get(node_id, -1))
		node_status[node_id] = int(component_status.get(component, GridStatus.EMPTY))

	var unserved := 0
	for node in get_nodes():
		if node.kind == UtilityNode.Kind.PARCEL and not bool(served.get(node.id, false)):
			unserved += 1

	return {
		"capacity": total_capacity,
		"demand": total_demand,
		"load": total_load,
		"ratio": ratio,
		"status": status,
		"unserved": unserved,
		"reachable": reachable,
		"served": served,
		"parcels": parcels,
		"node_status": node_status,
	}
