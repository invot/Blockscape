class_name TrafficSim
extends RefCounted
## Macroscopic traffic flow, 10 Hz, no individual vehicles (P3.3 item 3).
##
## Per directed lane-graph edge it keeps a volume in vehicles per hour, a capacity
## from the road profile, a BPR delay and a resulting speed. Junctions add a queue
## delay that grows with the saturation of every edge that feeds them.
##
##   delay factor = 1 + ALPHA * (volume / capacity) ^ BETA        (BPR, alpha .15, beta 4)
##   speed        = free-flow speed / factor
##   junction     = sum over incoming edges of BASE * (sat + 0.5 * sat^2)
##
## The 10 Hz beat is two GameClock ticks (GameClock runs at 20 Hz), so MobilityRoot
## calls advance_tick() on every sim_tick and this class steps on every second one.
##
## Volumes are keyed by the directed edge key, which is stable per segment, so a
## road edit that leaves a segment alone does not reset its load. Load relaxes
## toward the assigned target by RELAX_PER_STEP each step, so the overlay shows it
## rise over about half a second instead of jumping. settle() jumps for tests.
##
## A trip keeps the route it was assigned, so only setup() re-routes: a road rebuild
## invalidates every route, but a load change re-uses them (P3.3 fix B2).

const BPR_ALPHA := 0.15
const BPR_BETA := 4.0
## Never report a standstill: a speed of 0 would divide by zero in every consumer.
const MIN_SPEED_RATIO := 0.08
const RELAX_PER_STEP := 0.35
const JUNCTION_DELAY_BASE_S := 2.0
const TICKS_PER_STEP := 2

var _lanes: LaneGraph = null
var _volume: Dictionary = {} ## StringName edge key -> vph
## Target volume, always derived: manual load plus every routed trip.
var _target: Dictionary = {} ## StringName edge key -> vph
## The manual half of the target. Kept apart so a rebuild can re-derive the sum
## instead of adding the trips to last rebuild's target.
var _manual: Dictionary = {} ## StringName edge key -> vph
## Wave 5 RB4.3/RB7: lane strips and merge pockets consumed from LaneGraph.
var _lane_links: Dictionary = {}
var _lane_capacity: Dictionary = {}
var _lane_flow: Dictionary = {}
var _lane_saturation: Dictionary = {}
var _lane_trips: Array[Dictionary] = []
## Wave 7: authored junction records drive queue delay (signals, priority, rings).
var _junction_records: Dictionary = {}
var _speed: Dictionary = {} ## StringName edge key -> m/s
var _saturation: Dictionary = {} ## StringName edge key -> v/c
var _intersection_delay: Dictionary = {} ## StringName road node -> seconds
var _trips: Array[Dictionary] = []
var _tick_count := 0
var _revision := 0


## Attach a lane graph. Manual load and routed trips survive the swap, and the
## target is rebuilt from both. It is never carried over and then added to, or a
## road edit would double every routed trip.
##
## This is the only place that re-routes: the graph changed, so every cached trip
## route must be re-derived. set_load() and set_edge_volume() re-use the cached
## routes, or a volume slider would pay for one Dijkstra per trip.
func setup(lanes: LaneGraph) -> void:
	_lanes = lanes
	var kept_manual: Dictionary = {}
	var kept_volume: Dictionary = {}
	if lanes != null:
		for key in lanes.get_edge_keys():
			if _manual.has(key):
				kept_manual[key] = float(_manual[key])
			if _volume.has(key):
				kept_volume[key] = float(_volume[key])
	_manual = kept_manual
	_volume = kept_volume
	sync_lane_strips(lanes)
	_reroute_trips()
	_rebuild_target()
	_recompute()


func get_lane_graph() -> LaneGraph:
	return _lanes


func get_revision() -> int:
	return _revision


func is_ready() -> bool:
	return _lanes != null and _lanes.get_edge_count() > 0


# --- load -------------------------------------------------------------------

## Manual load, the windowed acceptance's "add load" lever: sets both directions
## at once and applies it immediately.
func set_load(segment_id: StringName, vehicles_per_hour: float) -> void:
	if _lanes == null:
		return
	var volume := maxf(vehicles_per_hour, 0.0)
	var keys: Array[StringName] = []
	for direction in [LaneGraph.DIR_FORWARD, LaneGraph.DIR_BACKWARD]:
		var key := LaneGraph.edge_key(segment_id, direction)
		if not _lanes.has_edge(key):
			continue
		_manual[key] = volume
		keys.append(key)
	_rebuild_target()
	for key in keys:
		_volume[key] = float(_target.get(key, 0.0))
	_recompute()


func set_edge_volume(segment_id: StringName, direction: int, vehicles_per_hour: float) -> void:
	if _lanes == null:
		return
	var key := LaneGraph.edge_key(segment_id, direction)
	if not _lanes.has_edge(key):
		return
	_manual[key] = maxf(vehicles_per_hour, 0.0)
	_rebuild_target()
	_volume[key] = float(_target.get(key, 0.0))
	_recompute()


## Assign a route's worth of demand. Returns false when no route exists, which is
## a normal answer for two disconnected roads. `profile_id` restricts the route to
## one profile's edges (empty means any drivable edge). The route is computed once
## here and cached on the trip.
func add_trip(
	from_node: StringName,
	to_node: StringName,
	vehicles_per_hour: float,
	profile_id: StringName = &""
) -> bool:
	if _lanes == null or vehicles_per_hour <= 0.0:
		return false
	var route := _lanes.find_route(from_node, to_node, profile_id)
	if route.is_empty():
		return false
	_trips.append({
		"from": from_node,
		"to": to_node,
		"vph": vehicles_per_hour,
		"profile": profile_id,
		"route": route,
	})
	_rebuild_target()
	_recompute()
	return true


func clear_load() -> void:
	_volume.clear()
	_target.clear()
	_manual.clear()
	_trips.clear()
	_lane_trips.clear()
	_lane_flow.clear()
	_lane_saturation.clear()
	_recompute()


func get_trip_count() -> int:
	return _trips.size()


## Wave 7 RB7.5: read-only trip samples for the traffic test schedule.
func get_trip_samples() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in _trips:
		var trip: Dictionary = raw
		out.append({"from": StringName(str(trip.get("from", ""))), "to": StringName(str(trip.get("to", ""))), "vph": float(trip.get("vph", 0.0)), "vehicle_class": "car", "free_flow_s": 0.0})
	return out


## Wave 7: junction records from RoadNode.junction change node delay factors.
func set_junction_records(records: Dictionary) -> void:
	_junction_records = records.duplicate(true)
	if _lanes != null:
		_recompute()


## One 10 Hz step: move each edge's volume toward its target, then recompute.
func step() -> void:
	if _lanes != null:
		for key in _lanes.get_edge_keys():
			var volume := float(_volume.get(key, 0.0))
			var target := float(_target.get(key, 0.0))
			_volume[key] = volume + (target - volume) * RELAX_PER_STEP
	_recompute()


## Jump every volume to its target and recompute. Tests use this instead of
## stepping five times, so a delay assertion does not depend on the relax rate.
func settle() -> void:
	for key in _target.keys():
		_volume[key] = float(_target[key])
	_recompute()


## GameClock is 20 Hz; every second call is one 10 Hz step.
func advance_tick() -> void:
	_tick_count += 1
	if _tick_count % TICKS_PER_STEP == 0:
		step()


func get_tick_count() -> int:
	return _tick_count


# --- reads ------------------------------------------------------------------

## Speed of the slower direction of a segment, m/s. The slower direction is the one
## a player means by "this road is congested". 0 for a segment with no lane edge.
func get_edge_speed(segment_id: StringName) -> float:
	if _lanes == null:
		return 0.0
	var worst := INF
	for direction in [LaneGraph.DIR_FORWARD, LaneGraph.DIR_BACKWARD]:
		var key := LaneGraph.edge_key(segment_id, direction)
		if _speed.has(key):
			worst = minf(worst, float(_speed[key]))
	return 0.0 if worst == INF else worst


func get_edge_speed_dir(segment_id: StringName, direction: int) -> float:
	return get_edge_speed_for_key(LaneGraph.edge_key(segment_id, direction))


func get_edge_speed_for_key(key: StringName) -> float:
	return float(_speed.get(key, 0.0))


## Fraction of free-flow speed, 0..1, of the slower direction. The overlay colours
## by this so the map reads as "how fast traffic actually moves".
func get_edge_speed_ratio(segment_id: StringName) -> float:
	if _lanes == null:
		return 0.0
	var worst := INF
	for direction in [LaneGraph.DIR_FORWARD, LaneGraph.DIR_BACKWARD]:
		var key := LaneGraph.edge_key(segment_id, direction)
		var free := _lanes.get_free_flow_speed(key)
		if free <= 0.0:
			continue
		worst = minf(worst, float(_speed.get(key, 0.0)) / free)
	if worst == INF:
		return 0.0
	return clampf(worst, 0.0, 1.0)


func get_saturation(segment_id: StringName) -> float:
	if _lanes == null:
		return 0.0
	var worst := 0.0
	for direction in [LaneGraph.DIR_FORWARD, LaneGraph.DIR_BACKWARD]:
		var key := LaneGraph.edge_key(segment_id, direction)
		worst = maxf(worst, float(_saturation.get(key, 0.0)))
	return worst


func get_volume(segment_id: StringName, direction: int) -> float:
	if _lanes == null:
		return 0.0
	var key := LaneGraph.edge_key(segment_id, direction)
	return float(_volume.get(key, 0.0))


## Queue delay at a road node, seconds. Zero for a node that traffic does not feed.
func get_intersection_delay(node_id: StringName) -> float:
	return float(_intersection_delay.get(node_id, 0.0))


## Mean saturation over every directed edge, 0 when there is no traffic graph.
func get_average_saturation() -> float:
	if _lanes == null or _lanes.get_edge_count() == 0:
		return 0.0
	var total := 0.0
	var count := 0
	for key in _lanes.get_edge_keys():
		total += float(_saturation.get(key, 0.0))
		count += 1
	if count == 0:
		return 0.0
	return total / float(count)


# --- internals --------------------------------------------------------------

## Re-derive the target as manual load plus every trip's cached route. No routing
## happens here, so a manual load change costs O(trips x route length), not one
## Dijkstra per trip.
func _rebuild_target() -> void:
	_target = _manual.duplicate()
	for trip in _trips:
		var route: Array = trip["route"]
		for key in route:
			_target[key] = float(_target.get(key, 0.0)) + float(trip["vph"])


## Re-route every trip on the current graph, keeping its profile restriction. A
## trip whose route no longer exists is dropped, so it cannot resurrect later;
## every kept trip contributes exactly its own vph, once.
func _reroute_trips() -> void:
	if _lanes == null:
		_trips.clear()
		return
	var kept: Array[Dictionary] = []
	for trip in _trips:
		var profile_id := StringName(trip.get("profile", &""))
		var route := _lanes.find_route(trip["from"], trip["to"], profile_id)
		if route.is_empty():
			continue
		trip["route"] = route
		kept.append(trip)
	_trips = kept


func sync_lane_strips(lanes: LaneGraph = null) -> void:
	if lanes != null:
		_lanes = lanes
	_lane_links.clear()
	_lane_capacity.clear()
	_lane_flow.clear()
	_lane_saturation.clear()
	if _lanes == null:
		return
	for lane_id in _lanes.get_lane_ids():
		_lane_links[lane_id] = _lanes.get_lane_links(lane_id)
		_lane_capacity[lane_id] = _lanes.get_lane_capacity(lane_id)
		_lane_flow[lane_id] = 0.0
		_lane_saturation[lane_id] = 0.0
	_recompute_lane_flows()


func add_lane_trip(from_lane: StringName, to_lane: StringName, vehicles_per_hour: float) -> bool:
	if _lanes == null or vehicles_per_hour <= 0.0:
		return false
	var route := _lanes.find_lane_route(from_lane, to_lane)
	if route.size() < 2:
		return false
	_lane_trips.append({"from": from_lane, "to": to_lane, "vph": vehicles_per_hour, "route": route})
	_recompute_lane_flows()
	return true


func get_lane_flow(lane_id: StringName) -> float:
	return float(_lane_flow.get(lane_id, 0.0))


func get_lane_saturation(lane_id: StringName) -> float:
	return float(_lane_saturation.get(lane_id, 0.0))


func get_lane_links(lane_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in _lane_links.get(lane_id, []):
		out.append(StringName(str(raw)))
	return out


func get_lane_delay_s(lane_id: StringName) -> float:
	var saturation := get_lane_saturation(lane_id)
	if saturation <= 0.0:
		return 0.0
	return JUNCTION_DELAY_BASE_S * (saturation + 0.5 * saturation * saturation)


func get_lane_trip_count() -> int:
	return _lane_trips.size()


func _recompute_lane_flows() -> void:
	for lane_id in _lane_capacity.keys():
		_lane_flow[lane_id] = 0.0
		_lane_saturation[lane_id] = 0.0
	for raw in _lane_trips:
		var trip: Dictionary = raw
		var route: Array = trip.get("route", [])
		for i in range(route.size() - 1):
			var lane_id := StringName(str(route[i]))
			if not _lane_capacity.has(lane_id):
				continue
			_lane_flow[lane_id] = float(_lane_flow.get(lane_id, 0.0)) + float(trip.get("vph", 0.0))
	for lane_id in _lane_capacity.keys():
		var capacity := maxf(float(_lane_capacity[lane_id]), 0.001)
		_lane_saturation[lane_id] = float(_lane_flow.get(lane_id, 0.0)) / capacity


func _recompute() -> void:
	_recompute_lane_flows()
	_speed.clear()
	_saturation.clear()
	_intersection_delay.clear()
	if _lanes == null:
		_revision += 1
		return
	for key in _lanes.get_edge_keys():
		var capacity := maxf(_lanes.get_capacity(key), 0.001)
		var volume := maxf(float(_volume.get(key, 0.0)), 0.0)
		var saturation := volume / capacity
		_saturation[key] = saturation
		var free := _lanes.get_free_flow_speed(key)
		var factor := 1.0 + BPR_ALPHA * pow(saturation, BPR_BETA)
		_speed[key] = maxf(free / factor, free * MIN_SPEED_RATIO)
	for node_id in _lanes.get_node_ids():
		var delay := 0.0
		for key in _lanes.get_in_edges(node_id):
			var saturation := float(_saturation.get(key, 0.0))
			delay += JUNCTION_DELAY_BASE_S * (saturation + 0.5 * saturation * saturation)
		var record: Dictionary = _junction_records.get(node_id, {}) if _junction_records.get(node_id, {}) is Dictionary else {}
		if not record.is_empty():
			delay *= _junction_delay_factor(record)
		if delay > 0.0:
			_intersection_delay[node_id] = delay
	_revision += 1


## Wave 7: record consequences. Signals scale by the main green share, rings cut
## crossing delay, priority gives a small reduction on the main approach.
func _junction_delay_factor(record: Dictionary) -> float:
	var preset := str(record.get("preset", "auto"))
	if preset == "roundabout":
		return 0.55
	if preset == "priority":
		return 0.85
	if preset == "signal":
		var phases: Array = record.get("phases", []) if record.get("phases", []) is Array else []
		if phases.is_empty():
			return 1.0
		var total := 0.0
		var longest := 0.0
		for raw in phases:
			if raw is Dictionary:
				var duration := maxf(float((raw as Dictionary).get("duration_s", 0.0)), 1.0)
				total += duration
				longest = maxf(longest, duration)
		if total <= 0.0:
			return 1.0
		var share := clampf(longest / total, 0.2, 1.0)
		return 1.0 / (share * share)
	return 1.0
