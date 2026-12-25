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
## The search runs on packed index tables (FU4): build() fills `_edge_*` and `_node_*`
## beside the dictionaries, so a relaxation is an int index and an array read, not a
## rebound StringName and a dictionary probe. Reverse edges and junction flags are
## precomputed too, which removed a formatted key per neighbour. Re-routing 20 trips
## fell from ~11 ms to ~2.4 ms with the same routes: the pre-FU4 search from HEAD was
## run beside this one on 1,190 origin/destination pairs and answered every route
## identically.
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
const MIN_POCKET_PARALLEL_M := 5.0

var _edges: Dictionary = {} ## StringName -> Dictionary
var _out_by_node: Dictionary = {} ## StringName -> Array[StringName]
var _in_by_node: Dictionary = {} ## StringName -> Array[StringName]
var _keys_by_profile: Dictionary = {} ## StringName -> Array[StringName]
var _node_degree: Dictionary = {} ## StringName -> int
var _node_position: Dictionary = {} ## StringName -> Vector3
## The same graph in dense index form. A route search touches an edge or a node
## thousands of times, and a StringName-keyed Dictionary lookup per touch was the
## cost that kept one re-route of 20 trips at 11 ms (FU4). The indexed tables are
## filled beside the dictionaries, which stay the public face of the graph.
var _edge_keys: Array[StringName] = [] ## edge index -> key, in build order
var _edge_index: Dictionary = {} ## StringName key -> edge index
var _edge_to_idx := PackedInt32Array()
var _edge_free_flow_s := PackedFloat64Array()
var _edge_profile_idx := PackedInt32Array()
var _edge_reverse_idx := PackedInt32Array()
var _node_index: Dictionary = {} ## StringName id -> node index
var _node_xz := PackedVector2Array()
var _node_junction := PackedByteArray()
var _out_indices: Array = [] ## node index -> PackedInt32Array of outgoing edge indices
var _profile_index: Dictionary = {} ## StringName profile id -> profile index
## Fastest free-flow speed in the graph, m/s. The A* heuristic divides by it, which
## keeps the estimate admissible for every edge.
var _max_free_flow := 0.0
var _revision := 0
## Scratch state of one route search, reused across calls (see find_route).
var _dist := PackedFloat64Array()
var _previous := PackedInt32Array()
var _closed := PackedByteArray()
var _seen := PackedByteArray()
var _heap := EdgeHeap.new()
## Wave 4 RB4.3: explicit directed lane strips from RoadSegment.lane_edits. These
## supplement the aggregate segment edges above; segments without lane edits leave
## every legacy query unchanged.
var _lane_links: Dictionary = {} ## StringName lane_id -> Array[StringName] successors
var _lane_capacity: Dictionary = {} ## StringName lane_id -> capacity vph
var _lane_segment: Dictionary = {} ## StringName lane_id -> StringName segment
var _lane_ids: Array[StringName] = []
var _lane_role: Dictionary = {} ## StringName lane_id -> String role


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
	_edge_keys.clear()
	_edge_index.clear()
	_edge_to_idx.clear()
	_edge_free_flow_s.clear()
	_edge_profile_idx.clear()
	_edge_reverse_idx.clear()
	_node_index.clear()
	_node_xz.clear()
	_node_junction.clear()
	_out_indices.clear()
	_profile_index.clear()
	_lane_links.clear()
	_lane_capacity.clear()
	_lane_segment.clear()
	_lane_ids.clear()
	_lane_role.clear()
	for raw in nodes:
		var node: RoadNode = raw
		if node == null:
			continue
		_node_degree[node.id] = node.incident_count()
		_node_position[node.id] = node.position
		_node_index[node.id] = _out_indices.size()
		_node_xz.append(Vector2(node.position.x, node.position.z))
		_node_junction.append(1 if node.incident_count() >= JUNCTION_MIN_DEGREE else 0)
		_out_indices.append(PackedInt32Array())
	var last_index := -1 ## index of the edge just added, to link a segment's two directions
	var last_segment: StringName = &""
	var last_direction := 0
	for raw in segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		var length := segment.get_length()
		if length < MIN_SEGMENT_LENGTH_M:
			continue
		var start_index := int(_node_index.get(segment.start_node_id, -1))
		var end_index := int(_node_index.get(segment.end_node_id, -1))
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
			# The search costs an edge in seconds: length / speed, floored at 0.01 m/s,
			# which is exactly what the dictionary's "free_flow_s" holds.
			var index := _index_edge(
				key,
				start_index if direction == DIR_FORWARD else end_index,
				end_index if direction == DIR_FORWARD else start_index,
				length / maxf(free_flow, 0.01),
				profile_id
			)
			# The two directions of one segment are added back to back, so a reverse
			# edge is the previous index when the segment has both. Linking them here
			# saves a second formatted key per edge and a lookup pass (FU4).
			if last_index >= 0 and last_segment == segment.id and last_direction != int(direction):
				_edge_reverse_idx[last_index] = index
				_edge_reverse_idx[index] = last_index
			last_index = index
			last_segment = segment.id
			last_direction = int(direction)
	_build_lane_strips(segments)
	_revision += 1


func _build_lane_strips(segments: Array[RoadSegment]) -> void:
	for raw in segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null or segment.profile.is_path():
			continue
		if segment.lane_edits.is_empty():
			continue
		for raw_row in segment.lane_edits:
			if not raw_row is Dictionary:
				continue
			var row: Dictionary = raw_row
			var lane_id := StringName(str(row.get("lane_id", "")))
			if lane_id.is_empty():
				continue
			if not _lane_capacity.has(lane_id):
				_lane_ids.append(lane_id)
				_lane_links[lane_id] = []
				_lane_segment[lane_id] = StringName(str(row.get("segment_id", segment.id)))
				_lane_role[lane_id] = str(row.get("role", "full"))
			var role := str(row.get("role", "full"))
			var capacity := LANE_CAPACITY_VPH
			if role == "merge":
				var span := maxf(float(row.get("to_m", 0.0)) - float(row.get("from_m", 0.0)), 0.0)
				var room_factor := clampf(span / (MIN_POCKET_PARALLEL_M + 17.0), 0.25, 1.0)
				var width_from := float(row.get("width_from", 1.0))
				var width_to := float(row.get("width_to", 0.0))
				var shape_factor := clampf((width_from + width_to) * 0.5 / maxf(width_from, 0.01), 0.25, 1.0)
				capacity = LANE_CAPACITY_VPH * minf(room_factor, shape_factor)
			_lane_capacity[lane_id] = float(_lane_capacity.get(lane_id, capacity)) if role != "merge" else minf(float(_lane_capacity.get(lane_id, capacity)), capacity)
			var successor := StringName(str(row.get("successor_lane_id", "")))
			if not successor.is_empty():
				_append_lane_link(lane_id, successor)
			var predecessor := StringName(str(row.get("predecessor_lane_id", "")))
			if not predecessor.is_empty():
				_append_lane_link(predecessor, lane_id)


func _append_lane_link(from_lane: StringName, to_lane: StringName) -> void:
	if from_lane.is_empty() or to_lane.is_empty() or from_lane == to_lane:
		return
	if not _lane_links.has(from_lane):
		_lane_ids.append(from_lane)
		_lane_links[from_lane] = []
		_lane_capacity[from_lane] = LANE_CAPACITY_VPH
	if not _lane_links.has(to_lane):
		_lane_ids.append(to_lane)
		_lane_links[to_lane] = []
		_lane_capacity[to_lane] = LANE_CAPACITY_VPH
	var links: Array = _lane_links[from_lane]
	if not links.has(to_lane):
		links.append(to_lane)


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


## The reverse edge of this one, or &"" when it was not built. Reads the link the
## build computed, so no String is formatted per call.
func reverse_key(key: StringName) -> StringName:
	var raw: Variant = _edge_index.get(key)
	if raw == null:
		return &""
	var reverse := int(_edge_reverse_idx[int(raw)])
	if reverse < 0:
		return &""
	return _edge_keys[reverse]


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
##
## The search runs on the dense index tables built beside the dictionaries (FU4):
## the keys, the cost function, the heuristic, the neighbour order and the heap
## algorithm are the ones the key-based search used, so the route is the same route
## and only the lookups are cheaper. A rebound string key and dictionary probing per
## relaxation kept one re-route of 20 trips at 11 ms.
func find_route(
	from_node: StringName, to_node: StringName, profile_id: StringName = &""
) -> Array[StringName]:
	var out: Array[StringName] = []
	if from_node.is_empty() or to_node.is_empty() or from_node == to_node:
		return out
	var start_index := int(_node_index.get(from_node, -1))
	var goal_index := int(_node_index.get(to_node, -1))
	if start_index < 0 or goal_index < 0 or start_index >= _out_indices.size():
		return out
	var edge_count := _edge_keys.size()
	if edge_count == 0:
		return out
	var filtered := not profile_id.is_empty()
	var wanted_profile := -1
	if filtered:
		var raw_profile: Variant = _profile_index.get(profile_id)
		if raw_profile == null:
			return out
		wanted_profile = int(raw_profile)
	var goal := _node_xz[goal_index]
	var max_speed := maxf(_max_free_flow, 0.01)
	# Scratch space, reused across calls: a rebuild routes many trips in a row and a
	# fresh dictionary per route was part of the cost.
	if _dist.size() != edge_count:
		_dist.resize(edge_count)
		_previous.resize(edge_count)
		_closed.resize(edge_count)
		_seen.resize(edge_count)
	_dist.fill(INF)
	_previous.fill(-1)
	_closed.fill(0)
	_seen.fill(0)
	var heap := _heap
	heap.clear()
	for raw_index in _out_indices[start_index]:
		var edge_index := int(raw_index)
		if filtered and int(_edge_profile_idx[edge_index]) != wanted_profile:
			continue
		var start_cost := float(_edge_free_flow_s[edge_index])
		_dist[edge_index] = start_cost
		_seen[edge_index] = 1
		heap.push(start_cost + _estimate(edge_index, goal, max_speed), edge_index)
	while heap.pop():
		var best := heap.top_edge
		if _closed[best] != 0:
			continue # stale copy: this edge was settled at a lower cost
		_closed[best] = 1
		var exit_index := int(_edge_to_idx[best])
		if exit_index == goal_index:
			return _reconstruct(best)
		if exit_index < 0 or exit_index >= _out_indices.size():
			continue
		var best_cost := float(_dist[best])
		# Inlined is_u_turn_allowed(): the previous edge is already in hand, so the
		# test is one int comparison plus the junction byte, not two more dictionary
		# lookups and a formatted key per neighbour (FU4).
		var previous_reverse := int(_edge_reverse_idx[best])
		var exit_is_junction := _node_junction[exit_index] != 0
		for raw_next in _out_indices[exit_index]:
			var next := int(raw_next)
			if filtered and int(_edge_profile_idx[next]) != wanted_profile:
				continue
			if next == previous_reverse and exit_is_junction:
				continue
			var cost := best_cost + float(_edge_free_flow_s[next])
			if _seen[next] == 0 or cost < float(_dist[next]):
				_dist[next] = cost
				_seen[next] = 1
				_previous[next] = best
				heap.push(cost + _estimate(next, goal, max_speed), next)
	return out


# --- Wave 4 lane-strip reads (RB4.3, additive) -------------------------------

func get_lane_ids() -> Array[StringName]:
	return _lane_ids.duplicate()


func get_lane_links(lane_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _lane_links.get(lane_id, []):
		out.append(StringName(str(raw)))
	return out


func get_lane_capacity(lane_id: StringName) -> float:
	return float(_lane_capacity.get(lane_id, 0.0))


func get_lane_role(lane_id: StringName) -> String:
	return str(_lane_role.get(lane_id, ""))


func get_lane_segment(lane_id: StringName) -> StringName:
	return StringName(str(_lane_segment.get(lane_id, "")))


func get_lane_movement_count(lane_id: StringName) -> int:
	return get_lane_links(lane_id).size()


## Explicit allowed movements out of a directed segment edge: default exits plus
## any lane links whose predecessor belongs to that segment edge's lane strips.
func get_allowed_movements(segment_id: StringName, direction: int) -> Array[StringName]:
	var out: Array[StringName] = []
	var key := edge_key(segment_id, int(direction))
	if not _edges.has(key):
		return out
	var to_node := StringName(str((_edges[key] as Dictionary).get("to_node", "")))
	for raw in get_out_edges(to_node):
		var next := StringName(str(raw))
		if is_u_turn_allowed(key, next):
			out.append(next)
	for lane_id in _lane_ids:
		if get_lane_segment(lane_id) != segment_id:
			continue
		for successor in get_lane_links(lane_id):
			if not out.has(successor):
				out.append(successor)
	return out


## BFS over allowed lane transitions. Empty means the destination is unreachable.
func find_lane_route(from_lane: StringName, to_lane: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if from_lane.is_empty() or to_lane.is_empty():
		return out
	if not _lane_links.has(from_lane) and not _lane_links.has(to_lane):
		return out
	if from_lane == to_lane:
		return [from_lane]
	var queue: Array[StringName] = [from_lane]
	var previous: Dictionary = {from_lane: &""}
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for next in get_lane_links(current):
			if previous.has(next):
				continue
			previous[next] = current
			if next == to_lane:
				var node := next
				while not node.is_empty():
					out.push_front(node)
					node = StringName(str(previous.get(node, "")))
				return out
			queue.append(next)
	return out


# --- internals --------------------------------------------------------------

## Straight-line time from an edge's exit node to the goal at the graph's fastest
## speed. Never more than the true remaining time: every edge is at least as long
## as its plan distance and at most `max_speed` fast.
func _estimate(edge_index: int, goal: Vector2, max_speed: float) -> float:
	var to_index := int(_edge_to_idx[edge_index])
	if to_index < 0:
		return 0.0
	return _node_xz[to_index].distance_to(goal) / max_speed


func _reconstruct(last_edge: int) -> Array[StringName]:
	var reversed: Array[StringName] = []
	var cursor := last_edge
	while cursor >= 0:
		reversed.append(_edge_keys[cursor])
		cursor = int(_previous[cursor])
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


## Add one edge to the dense tables find_route() searches. The dictionaries above
## stay authoritative for the public API; these arrays are the fast copy.
func _index_edge(
	key: StringName,
	from_index: int,
	to_index: int,
	free_flow_s: float,
	profile_id: StringName
) -> int:
	var index := _edge_keys.size()
	_edge_keys.append(key)
	_edge_index[key] = index
	_edge_to_idx.append(to_index)
	_edge_free_flow_s.append(free_flow_s)
	_edge_reverse_idx.append(-1)
	var raw_profile: Variant = _profile_index.get(profile_id)
	var profile_index := 0
	if raw_profile == null:
		profile_index = _profile_index.size()
		_profile_index[profile_id] = profile_index
	else:
		profile_index = int(raw_profile)
	_edge_profile_idx.append(profile_index)
	if from_index >= 0 and from_index < _out_indices.size():
		var bucket: PackedInt32Array = _out_indices[from_index]
		bucket.append(index)
		_out_indices[from_index] = bucket
	return index


## Binary min-heap of (cost, edge index). find_route pushes a new entry on every
## relaxation and skips a stale copy when it pops. One route is O(E log E); the
## linear scan it replaces was O(E^2) (B2). The sift rules are the ones B2 wrote, so
## equal costs pop in the same order a key-based heap popped them (FU4).
class EdgeHeap:
	var top_cost := 0.0
	var top_edge := -1

	var _cost := PackedFloat64Array()
	var _edge := PackedInt32Array()


	func clear() -> void:
		_cost.clear()
		_edge.clear()


	func push(cost: float, edge_index: int) -> void:
		_cost.append(cost)
		_edge.append(edge_index)
		var index := _cost.size() - 1
		while index > 0:
			var parent := (index - 1) >> 1
			if _cost[parent] <= _cost[index]:
				break
			# Swapped inline: one sift is ~1,000 swaps per district re-route and a
			# method call per swap was a measurable part of it (FU4).
			var swap_cost := _cost[parent]
			_cost[parent] = _cost[index]
			_cost[index] = swap_cost
			var swap_edge := _edge[parent]
			_edge[parent] = _edge[index]
			_edge[index] = swap_edge
			index = parent


	## Take the cheapest entry. False when the heap is empty.
	func pop() -> bool:
		var last := _cost.size() - 1
		if last < 0:
			return false
		top_cost = _cost[0]
		top_edge = _edge[0]
		_cost[0] = _cost[last]
		_edge[0] = _edge[last]
		_cost.remove_at(last)
		_edge.remove_at(last)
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
			var swap_cost := _cost[index]
			_cost[index] = _cost[smallest]
			_cost[smallest] = swap_cost
			var swap_edge := _edge[index]
			_edge[index] = _edge[smallest]
			_edge[smallest] = swap_edge
			index = smallest
		return true
