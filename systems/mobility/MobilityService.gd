class_name MobilityService
extends Node
## The &"mobility" service (contract §5c, P3.3 item 4). Plan positions, never
## parcel ids: every public query takes XZ and answers metres, m/s or a 0..1 index.
##
## Null-safe everywhere: with no road network every graph is empty and each method
## answers its documented empty value (an empty path, 0 m, 0 m/s, 0 delay, 0
## index). A caller never has to know whether the road lane has landed.
##
## MobilityRoot owns the graphs and registers this node from its _ready(); the
## tests construct one directly and call setup().

var _sidewalk: SidewalkGraph = null
var _lanes: LaneGraph = null
var _traffic: TrafficSim = null
var _rebuild_usec := 0
var _walks: WalkQuery = null
var _refresh := Callable() ## brings the graphs up to date if an edit is still waiting


func setup(sidewalk: SidewalkGraph, lanes: LaneGraph, traffic: TrafficSim) -> void:
	_sidewalk = sidewalk
	_lanes = lanes
	_traffic = traffic


func set_refresh(refresh: Callable) -> void:
	_refresh = refresh


func is_ready() -> bool:
	return _sidewalk != null and _lanes != null and _traffic != null


# --- reads ------------------------------------------------------------------

## Shortest walk between two plan positions, as a world-space polyline. The ends
## are snapped to the nearest sidewalk node; an unreachable pair answers an empty
## array, which is a normal answer for two disconnected curbs.
func get_sidewalk_path(from_xz: Vector2, to_xz: Vector2) -> PackedVector3Array:
	if _sidewalk == null:
		return PackedVector3Array()
	return _sidewalk.find_path(from_xz, to_xz)


## Length of that walk in metres. 0.0 when there is no path.
func get_route_length(from_xz: Vector2, to_xz: Vector2) -> float:
	return SidewalkGraph.polyline_length(get_sidewalk_path(from_xz, to_xz))


## The way people really take between two places, through doors, down the steps of porches,
## along garden paths and through gates (BM11.5). get_sidewalk_path() measures along the street
## network only and knows none of these. A dictionary:
##   "reachable": bool
##   "blocked": &"" | &"start" (no way out of there) | &"destination" (no way in) | &"no_way"
##              (nothing to walk on near one of them, or two networks that do not meet)
##   "points": PackedVector3Array, on the ground and on floors; to a closed destination it ends
##             outside, else it is empty when blocked
##   "metres": float, its length
## It follows every edit, undo and load by itself. The first question after a change works the
## network out anew and waits for it: for a click or a report, not for every frame.
func get_walk_route(from_xz: Vector2, to_xz: Vector2) -> Dictionary:
	if _refresh.is_valid():
		_refresh.call()
	if _walks == null:
		_walks = WalkQuery.new()
	return _walks.ask(from_xz, to_xz)


## Speed of a road segment in m/s, the slower direction. 0.0 for an unknown
## segment or a lane-less path.
func get_edge_speed(segment_id: StringName) -> float:
	if _traffic == null:
		return 0.0
	return _traffic.get_edge_speed(segment_id)


## Queue delay at a road node, seconds. 0.0 for an unknown node.
func get_intersection_delay(node_id: StringName) -> float:
	if _traffic == null:
		return 0.0
	return _traffic.get_intersection_delay(node_id)


## 0..1 quality of the drive between two plan positions: free-flow time divided by
## actual time (segment speed plus junction queues). 1.0 is an empty road; 0.0
## means no route or no traffic graph, which reads as "cannot commute", not as an
## error. The two positions snap to their nearest road nodes.
func get_commute_index(a: Vector2, b: Vector2) -> float:
	if _lanes == null or _traffic == null:
		return 0.0
	var from_node := _lanes.nearest_node(a)
	var to_node := _lanes.nearest_node(b)
	if from_node.is_empty() or to_node.is_empty():
		return 0.0
	if from_node == to_node:
		# Two addresses on the same stretch of road snap to the same node. Reporting
		# 1.0 would call a jammed street free-flowing, so answer with the load of the
		# streets at that node instead.
		return _local_speed_index(from_node)
	var route := _lanes.find_route(from_node, to_node)
	if route.is_empty():
		return 0.0
	var free_s := 0.0
	var actual_s := 0.0
	for key in route:
		var length := _lanes.get_length(key)
		free_s += length / maxf(_lanes.get_free_flow_speed(key), 0.01)
		actual_s += length / maxf(_traffic.get_edge_speed_for_key(key), 0.01)
	for i in range(1, route.size()):
		var edge := _lanes.get_edge(route[i])
		if edge.is_empty():
			continue
		actual_s += _traffic.get_intersection_delay(StringName(edge["from_node"]))
	if actual_s <= 0.0:
		return 0.0
	return clampf(free_s / actual_s, 0.0, 1.0)


# --- lane-internal access (tests, overlay, the root) -------------------------

## The slower direction's speed ratio over every edge that touches the node.
func _local_speed_index(node_id: StringName) -> float:
	if _lanes == null or _traffic == null:
		return 0.0
	var worst := INF
	var keys: Array[StringName] = []
	keys.append_array(_lanes.get_in_edges(node_id))
	keys.append_array(_lanes.get_out_edges(node_id))
	for key in keys:
		var free := _lanes.get_free_flow_speed(key)
		if free <= 0.0:
			continue
		worst = minf(worst, _traffic.get_edge_speed_for_key(key) / free)
	if worst == INF:
		return 0.0
	return clampf(worst, 0.0, 1.0)


func get_sidewalk_graph() -> SidewalkGraph:
	return _sidewalk


func get_lane_graph() -> LaneGraph:
	return _lanes


func get_traffic() -> TrafficSim:
	return _traffic


func set_last_rebuild_usec(usec: int) -> void:
	_rebuild_usec = maxi(usec, 0)


func get_last_rebuild_usec() -> int:
	return _rebuild_usec
