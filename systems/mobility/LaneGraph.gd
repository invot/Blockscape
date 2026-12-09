class_name LaneGraph
extends RefCounted
## Directed lane-level graph for the traffic model (P3.3 item 2).
##
## Each drivable road segment becomes two directed edges, one per travel direction,
## carrying the profile's lane count for that direction, its capacity in vehicles
## per hour and its free-flow speed. Lane-less profiles (WALKWAY/BIKE) are not in
## this graph: they carry no motor traffic.
##
## Routing is a small Dijkstra over directed edges (not nodes), because a turn
## restriction is a property of a (previous edge, next edge) pair. The rule this
## wave implements: no U-turn where three or more segments meet, so a route through
## a 3-way cannot double back down the road it arrived on. At a dead end the U-turn
## stays legal, or the route would have no exit.
##
## The queue is a binary min-heap and the search is A* with a straight-line time
## heuristic at the graph's fastest speed (P3.3 fix B2): the first version popped
## from an unsorted array with a linear scan, so one route cost O(E^2) and re-routing
## 20 trips over a 264-segment district took 91-93 ms against a 16 ms budget. The
## heuristic is admissible and consistent, so the search may stop at the first goal
## edge it pops and still return the same cheapest route a full Dijkstra would.
##
## A route may be restricted to one profile: find_route(..., profile_id) uses only
## the edges that profile built, so a route for a profile cannot borrow a lane its
## cross-section does not have (P3.3 fix B3).
##
## Capacity is per direction: a road with two lanes in one direction carries twice
## the volume of a road with one, at the same speed.

const LANE_CAPACITY_VPH := 1800.0
const MIN_SEGMENT_LENGTH_M := 0.5
const MIN_SPEED_KPH := 5.0
const DIR_FORWARD := 1
const DIR_BACKWARD := -1
const JUNCTION_MIN_DEGREE := 3
const KEY_SEPARATOR := "|"

var _edges: Dictionary = {} ## StringName -> Dictionary
var _out_by_node: Dictionary = {} ## StringName -> Array[StringName]
var _in_by_node: Dictionary = {} ## StringName -> Array[StringName]
var _keys_by_profile: Dictionary = {} ## StringName -> Array[StringName]
var _node_degree: Dictionary = {} ## StringName -> int
var _node_position: Dictionary = {} ## StringName -> Vector3
## Fastest free-flow speed in the graph, m/s. The A* heuristic divides by it, which
## keeps the estimate admissible for every edge.
var _max_free_flow := 0.0
var _revision := 0


## Capacity of one direction with `lanes` lanes. Public so a test can state the
## doubling rule without building a graph.
static func capacity_for_lanes(lanes: int) -> float:
	return maxf(float(lanes), 0.0) * LANE_CAPACITY_VPH


## Stable key of one directed edge. The key is what TrafficSim keeps volumes under,
## so an unchanged segment keeps its volumes across a rebuild.
static func edge_key(segment_id: StringName, direction: int) -> StringName:
	return StringName("%s%s%d" % [String(segment_id), KEY_SEPARATOR, direction])


func build(nodes: Array[RoadNode], segments: Array[RoadSegment]) -> void:
	_edges.clear()
	_out_by_node.clear()
	_in_by_node.clear()
	_keys_by_profile.clear()
	_node_degree.clear()
	_node_position.clear()
	_max_free_flow = 0.0
	for raw in nodes:
		var node: RoadNode = raw
		if node == null:
			continue
		_node_degree[node.id] = node.incident_count()
		_node_position[node.id] = node.position
	for raw in segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		var length := segment.get_length()
		if length < MIN_SEGMENT_LENGTH_M:
			continue
		var speed_kph := maxf(segment.speed_limit_kph, MIN_SPEED_KPH)
		var free_flow := speed_kph / 3.6
		for direction in [DIR_FORWARD, DIR_BACKWARD]:
			var lanes := segment.profile.lane_fwd if direction == DIR_FORWARD else segment.profile.lane_back
			if lanes <= 0:
				continue
			var from_node := segment.start_node_id if direction == DIR_FORWARD else segment.end_node_id
			var to_node := segment.end_node_id if direction == DIR_FORWARD else segment.start_node_id
			if from_node.is_empty() or to_node.is_empty() or from_node == to_node:
				continue
			var key := edge_key(segment.id, int(direction))
			_edges[key] = {
				"segment_id": segment.id,
				"direction": int(direction),
				"from_node": from_node,
				"to_node": to_node,
				"length_m": length,
				"lanes": lanes,
				"capacity_vph": capacity_for_lanes(lanes),
				"free_flow_speed": free_flow,
				"free_flow_s": length / maxf(free_flow, 0.01),
				"profile_id": segment.profile.profile_id,
			}
			_max_free_flow = maxf(_max_free_flow, free_flow)
			_append(_out_by_node, from_node, key)
			_append(_in_by_node, to_node, key)
			var profile_id := segment.profile.profile_id
			if not _keys_by_profile.has(profile_id):
				_keys_by_profile[profile_id] = []
			var profile_keys: Array = _keys_by_profile[profile_id]
			profile_keys.append(key)
	_revision += 1


# --- reads ------------------------------------------------------------------

func get_revision() -> int:
	return _revision


func get_edge_count() -> int:
	return _edges.size()


func has_edge(key: StringName) -> bool:
	return _edges.has(key)


func get_edge(key: StringName) -> Dictionary:
	var raw: Variant = _edges.get(key)
	if raw == null:
		return {}
	return raw


func get_length(key: StringName) -> float:
	return float(get_edge(key).get("length_m", 0.0))


func get_capacity(key: StringName) -> float:
	return float(get_edge(key).get("capacity_vph", 0.0))


func get_free_flow_speed(key: StringName) -> float:
	return float(get_edge(key).get("free_flow_speed", 0.0))


func get_edge_keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw_key in _edges.keys():
		out.append(StringName(raw_key))
	return out


func get_edges_for_profile(profile_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var raw: Variant = _keys_by_profile.get(profile_id)
	if raw == null:
		return out
	for key in raw:
		out.append(StringName(key))
	return out


func get_out_edges(node_id: StringName) -> Array[StringName]:
	return _copy_edges(_out_by_node, node_id)


func get_in_edges(node_id: StringName) -> Array[StringName]:
	return _copy_edges(_in_by_node, node_id)


func get_node_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for raw_id in _node_position.keys():
		out.append(StringName(raw_id))
	return out


func get_node_position(node_id: StringName) -> Vector3:
	var raw: Variant = _node_position.get(node_id)
	if raw == null:
		return Vector3.ZERO
	return raw


func is_junction(node_id: StringName) -> bool:
	return int(_node_degree.get(node_id, 0)) >= JUNCTION_MIN_DEGREE


func nearest_node(xz: Vector2) -> StringName:
	var best: StringName = &""
	var best_distance := INF
	for raw_id in _node_position.keys():
		var position: Vector3 = _node_position[raw_id]
		var distance := xz.distance_squared_to(Vector2(position.x, position.z))
		if distance < best_distance:
			best_distance = distance
			best = StringName(raw_id)
	return best


## The reverse edge of this one, or &"" when it was not built.
func reverse_key(key: StringName) -> StringName:
	var edge := get_edge(key)
	if edge.is_empty():
		return &""
	var segment_id: StringName = edge["segment_id"]
	var direction := -int(edge["direction"])
	return edge_key(segment_id, direction)


## A U-turn is allowed everywhere except at a junction of three or more segments.
func is_u_turn_allowed(previous_key: StringName, next_key: StringName) -> bool:
	var previous := get_edge(previous_key)
	if previous.is_empty():
		return false
	if next_key != reverse_key(previous_key):
		return true
	return not is_junction(previous["to_node"])


## Edge keys of the cheapest (free-flow time) route from one road node to another,
## honouring the U-turn rule. With `profile_id` set, only that profile's edges are
## used; a route that cannot stay on the profile is empty. Empty also means "no
## route", which callers report as an answer, never as an error.
func find_route(
	from_node: StringName, to_node: StringName, profile_id: StringName = &""
) -> Array[StringName]:
	var out: Array[StringName] = []
	if from_node.is_empty() or to_node.is_empty() or from_node == to_node:
		return out
	var filtered := not profile_id.is_empty()
	var allowed: Dictionary = {}
	if filtered:
		for key in get_edges_for_profile(profile_id):
			allowed[key] = true
		if allowed.is_empty():
			return out
	var goal := get_node_position(to_node)
	var max_speed := maxf(_max_free_flow, 0.01)
	var heap := MinHeap.new()
	var dist: Dictionary = {} ## edge key -> best known free-flow time from the start
	var previous: Dictionary = {}
	var closed: Dictionary = {} ## edge key -> settled; a consistent A* settles once
	for key in get_out_edges(from_node):
		if filtered and not allowed.has(key):
			continue
		var start_edge := get_edge(key)
		var start_cost := float(start_edge.get("free_flow_s", INF))
		dist[key] = start_cost
		previous[key] = &""
		heap.push(start_cost + _heuristic(start_edge, goal, max_speed), key)
	while heap.pop():
		var best_key := heap.top_key
		if closed.has(best_key):
			continue # stale copy: this edge was settled at a lower cost
		closed[best_key] = true
		var edge := get_edge(best_key)
		if edge.is_empty():
			continue
		if StringName(edge["to_node"]) == to_node:
			return _reconstruct(previous, best_key)
		var best_cost := float(dist.get(best_key, INF))
		for raw_next in _out_by_node.get(edge["to_node"], []):
			var next_key := StringName(raw_next)
			if filtered and not allowed.has(next_key):
				continue
			if not is_u_turn_allowed(best_key, next_key):
				continue
			var next_edge := get_edge(next_key)
			if next_edge.is_empty():
				continue
			var cost := best_cost + float(next_edge.get("free_flow_s", INF))
			if not dist.has(next_key) or cost < float(dist[next_key]):
				dist[next_key] = cost
				previous[next_key] = best_key
				heap.push(cost + _heuristic(next_edge, goal, max_speed), next_key)
	return out


# --- internals --------------------------------------------------------------

## Straight-line time from an edge's exit node to the goal at the graph's fastest
## speed. Never more than the true remaining time: every edge is at least as long
## as its plan distance and at most `max_speed` fast.
func _heuristic(edge: Dictionary, goal: Vector3, max_speed: float) -> float:
	var raw: Variant = _node_position.get(edge.get("to_node", &""))
	if raw == null:
		return 0.0
	var point: Vector3 = raw
	return Vector2(point.x, point.z).distance_to(Vector2(goal.x, goal.z)) / max_speed


func _reconstruct(previous: Dictionary, last_key: StringName) -> Array[StringName]:
	var reversed: Array[StringName] = []
	var cursor: StringName = last_key
	while not cursor.is_empty():
		reversed.append(cursor)
		cursor = StringName(previous.get(cursor, &""))
	var out: Array[StringName] = []
	for i in range(reversed.size() - 1, -1, -1):
		out.append(reversed[i])
	return out


func _copy_edges(source: Dictionary, node_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var raw: Variant = source.get(node_id)
	if raw == null:
		return out
	for key in raw:
		out.append(StringName(key))
	return out


func _append(source: Dictionary, node_id: StringName, key: StringName) -> void:
	if not source.has(node_id):
		source[node_id] = []
	var bucket: Array = source[node_id]
	bucket.append(key)


## Binary min-heap of (cost, edge key). find_route pushes a new entry on every
## relaxation and skips a stale copy when it pops, which keeps the edge set a plain
## Dictionary instead of an indexed heap. One route is O(E log E); the linear scan
## it replaces was O(E^2) (B2).
class MinHeap:
	var top_cost := 0.0
	var top_key: StringName = &""

	var _cost := PackedFloat64Array()
	var _keys: Array[StringName] = []


	func push(cost: float, key: StringName) -> void:
		_cost.append(cost)
		_keys.append(key)
		var index := _cost.size() - 1
		while index > 0:
			var parent := (index - 1) >> 1
			if _cost[parent] <= _cost[index]:
				break
			_swap(parent, index)
			index = parent


	## Take the cheapest entry. False when the heap is empty.
	func pop() -> bool:
		var last := _cost.size() - 1
		if last < 0:
			return false
		top_cost = _cost[0]
		top_key = _keys[0]
		_cost[0] = _cost[last]
		_keys[0] = _keys[last]
		_cost.remove_at(last)
		_keys.remove_at(last)
		var size := _cost.size()
		var index := 0
		while true:
			var left := index * 2 + 1
			if left >= size:
				break
			var smallest := left
			var right := left + 1
			if right < size and _cost[right] < _cost[left]:
				smallest = right
			if _cost[index] <= _cost[smallest]:
				break
			_swap(index, smallest)
			index = smallest
		return true


	func _swap(a: int, b: int) -> void:
		var cost := _cost[a]
		_cost[a] = _cost[b]
		_cost[b] = cost
		var key := _keys[a]
		_keys[a] = _keys[b]
		_keys[b] = key
