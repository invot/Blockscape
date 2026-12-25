class_name TrafficTrial
extends RefCounted
## Wave 7: isolated, deterministic traffic tests. Runs a fixed-seed schedule on an
## immutable copy of the road graph and a private TrafficSim. It never reads or
## writes the live district clock, treasury, statistics or live traffic state.

const VERSION := 1
const DEFAULT_TICKS := 40
const DEFAULT_SEED := 7001
const LANE_HALF_M := 1.7


static func state_hash(state: Dictionary) -> String:
	return str(state).sha256_text()


static func _state_hash(state: Dictionary) -> String:
	return state_hash(state)


static func _schedule_id(rows: Array) -> String:
	return str(rows).sha256_text()


## Build a versioned schedule. Uses explicit pairs when given, usable live trips
## when present, otherwise a clearly identified sample peak.
static func make_schedule(network: RoadNetwork, params: Dictionary = {}, live_trips: Array = []) -> Dictionary:
	var seed_value := int(params.get("seed", DEFAULT_SEED))
	var challenge_version := int(params.get("challenge_version", VERSION))
	var rows: Array[Dictionary] = []
	var source := "sample_peak"
	if params.get("schedule", {}) is Dictionary and not ((params.get("schedule", {}) as Dictionary).get("pairs", []) as Array).is_empty():
		source = "schedule"
		var incoming: Array = (params.get("schedule", {}) as Dictionary).get("pairs", [])
		var index := 0
		for raw in incoming:
			if raw is Dictionary:
				var row: Dictionary = raw
				rows.append({
					"id": str(row.get("id", "pair_%d" % index)),
					"from": StringName(str(row.get("from", ""))),
					"to": StringName(str(row.get("to", ""))),
					"vph": maxf(float(row.get("vph", 300.0)), 0.0),
					"vehicle_class": str(row.get("vehicle_class", "car")),
					"release_tick": int(row.get("release_tick", index * 4)),
					"free_flow_s": float(row.get("free_flow_s", 0.0)),
				})
			index += 1
	elif not live_trips.is_empty():
		source = "live"
		var live_index := 0
		for raw in live_trips:
			if raw is Dictionary:
				var trip: Dictionary = raw
				if StringName(str(trip.get("from", ""))) == &"" or StringName(str(trip.get("to", ""))) == &"":
					continue
				rows.append({
					"id": "live_%d" % live_index,
					"from": StringName(str(trip.get("from", ""))),
					"to": StringName(str(trip.get("to", ""))),
					"vph": maxf(float(trip.get("vph", 300.0)), 0.0),
					"vehicle_class": str(trip.get("vehicle_class", "car")),
					"release_tick": live_index * 4,
					"free_flow_s": float(trip.get("free_flow_s", 0.0)),
				})
				live_index += 1
	if rows.is_empty() and network != null:
		source = "sample_peak"
		var segments := network.get_segments()
		var classes := ["car", "van", "bus", "truck"]
		for i in segments.size():
			var segment := segments[i]
			if segment == null:
				continue
			var free_s := segment.get_length() / 13.9
			rows.append({
				"id": "sample_%d" % i,
				"from": segment.start_node_id,
				"to": segment.end_node_id,
				"vph": 300.0 + 60.0 * float(i % 3),
				"vehicle_class": classes[i % classes.size()],
				"release_tick": i * 3,
				"free_flow_s": free_s,
			})
	return {
		"version": VERSION, "challenge_version": challenge_version, "seed": seed_value,
		"source": source, "pairs": rows, "demand_id": _schedule_id(rows),
		"trips_total": rows.size(),
	}


static func validate_schedule(state: Dictionary, schedule: Dictionary) -> Dictionary:
	var copy := RoadNetwork.new()
	copy.apply_state(state.duplicate(true))
	var graph := LaneGraph.new()
	graph.build(copy.get_nodes(), copy.get_segments())
	var missing: Array[String] = []
	var usable := 0
	for raw in schedule.get("pairs", []):
		var row: Dictionary = raw
		var from_id := StringName(str(row.get("from", "")))
		var to_id := StringName(str(row.get("to", "")))
		var route := graph.find_route(from_id, to_id)
		if route.is_empty():
			missing.append(str(row.get("id", "")))
		else:
			usable += 1
	copy.free()
	return {"ok": missing.is_empty() and usable > 0, "usable": usable, "missing": missing}


static func _junction_records(network: RoadNetwork) -> Dictionary:
	var out: Dictionary = {}
	if network == null:
		return out
	for node in network.get_nodes():
		if node != null and not node.junction.is_empty():
			out[node.id] = node.junction.duplicate(true)
	return out


## Deterministic fixed-step run. Calls the same tick count regardless of playback
## speed; 1x and fast playback therefore compare equal.
static func simulate(state: Dictionary, schedule: Dictionary, ticks: int = DEFAULT_TICKS) -> Dictionary:
	var graph_hash := _state_hash(state)
	var copy := RoadNetwork.new()
	copy.apply_state(state.duplicate(true))
	var graph := LaneGraph.new()
	graph.build(copy.get_nodes(), copy.get_segments())
	var sim := TrafficSim.new()
	sim.setup(graph)
	sim.set_junction_records(_junction_records(copy))
	var added := 0
	var total_vph := 0.0
	for raw in schedule.get("pairs", []):
		var row: Dictionary = raw
		var vph := float(row.get("vph", 0.0))
		total_vph += vph
		if sim.add_trip(StringName(str(row.get("from", ""))), StringName(str(row.get("to", ""))), vph):
			added += 1
	var settle_at_release := maxi(1, ticks)
	sim.settle()
	for tick in ticks:
		sim.advance_tick()
		if tick + 1 >= settle_at_release:
			pass
	var queues: Array[Dictionary] = []
	var worst: Dictionary = {}
	var mean_speed := 0.0
	var speed_count := 0
	var total_delay := 0.0
	for segment in copy.get_segments():
		if segment == null or segment.profile == null:
			continue
		var saturation := sim.get_saturation(segment.id)
		var speed := sim.get_edge_speed(segment.id)
		var length_m := segment.get_length()
		var capacity := 0.0
		for key in graph.get_edge_keys():
			var edge: Dictionary = graph.get_edge(key)
			if StringName(str(edge.get("segment_id", ""))) == segment.id:
				capacity += graph.get_capacity(key)
		var volume := saturation * capacity
		var queue_vehicles := maxf(0.0, (saturation - 0.85) * maxf(capacity, 1.0) * 0.08) + saturation * 3.0
		var vehicle_space_m := 7.0
		var queue_m := minf(length_m, queue_vehicles * vehicle_space_m)
		var spillback_m := maxf(0.0, queue_m - length_m * 0.75)
		var node_id := segment.start_node_id
		var record: Dictionary = _junction_records(copy).get(node_id, {})
		var cause := "demand"
		if not record.is_empty():
			cause = "junction %s (%s)" % [str(node_id), str(record.get("preset", "auto"))]
		elif saturation > 1.0:
			cause = "capacity"
		var row := {
			"segment_id": segment.id, "node_id": node_id, "start_node_id": segment.start_node_id,
			"end_node_id": segment.end_node_id, "saturation": saturation, "speed_mps": speed,
			"volume_vph": volume, "capacity_vph": capacity, "length_m": length_m,
			"queue_m": queue_m, "spillback_m": spillback_m, "cause": cause,
			"delay_s": sim.get_intersection_delay(node_id),
		}
		queues.append(row)
		if speed > 0.0:
			mean_speed += speed
			speed_count += 1
		total_delay += float(row["delay_s"])
		if worst.is_empty() or float(row["queue_m"]) > float(worst.get("queue_m", -1.0)):
			worst = row.duplicate(true)
	queues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["queue_m"]) > float(b["queue_m"]))
	var summary := {
		"mean_speed_mps": mean_speed / float(maxi(speed_count, 1)),
		"total_delay_s": total_delay,
		"worst_queue": worst,
		"trips_added": added, "trips_total": (schedule.get("pairs", []) as Array).size(),
		"total_vph": total_vph, "ticks": ticks,
		"score_cents": int(round((total_delay * 100.0 + float(worst.get("queue_m", 0.0)) * 10.0) * 100.0)),
		"graph_hash": graph_hash,
		"demand_id": str(schedule.get("demand_id", "")),
		"version": VERSION,
	}
	copy.free()
	return {"summary": summary, "queues": queues, "graph_hash": graph_hash, "demand_id": str(schedule.get("demand_id", "")), "ticks": ticks}


## Deterministic display samples for the measured traffic overlay. Every segment
## carries two vehicles; the lane-change blend moves sideways over progress 0.35..0.65.
static func display_samples(state: Dictionary, schedule: Dictionary, progress_s: float, speed: float = 1.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seed_value := int(schedule.get("seed", DEFAULT_SEED))
	var nodes: Dictionary = {}
	for raw in state.get("nodes", []):
		var row: Dictionary = raw
		var pos: Array = row.get("pos", [0.0, 0.0, 0.0])
		if pos.size() >= 3:
			nodes[StringName(str(row.get("id", "")))] = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
	var index := 0
	for raw in state.get("segments", []):
		var seg: Dictionary = raw
		var a: Vector3 = nodes.get(StringName(str(seg.get("a", ""))), Vector3.ZERO)
		var b: Vector3 = nodes.get(StringName(str(seg.get("b", ""))), Vector3.ZERO)
		var delta := b - a
		var length := delta.length()
		if length < 0.1:
			continue
		var tangent := delta / length
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		if side.length() < 0.1:
			side = Vector3.RIGHT
		for car in 2:
			var cruise_mps := 8.0 + float((index + car) % 4) * 2.0 + float(seed_value % 3)
			var phase := fposmod(float(car) * 0.5 + float(index) * 0.173 + float(seed_value % 17) * 0.031, 1.0)
			var progress := fposmod(progress_s * maxf(speed, 0.01) * 0.25 + phase, 1.0)
			var along := progress * length
			var lane_change_t := clampf((progress - 0.35) / 0.30, 0.0, 1.0)
			var lateral := lerpf(-LANE_HALF_M, LANE_HALF_M, lane_change_t)
			var position := a + tangent * along + side * lateral
			out.append({
				"id": "car_%d_%d" % [index, car], "segment_id": seg.get("id", &""),
				"progress": progress, "along_m": along, "lateral_m": lateral,
				"lane_change_t": lane_change_t, "speed_mps": cruise_mps,
				"position": position, "from": a, "to": b,
				"changing_lane": lane_change_t > 0.01 and lane_change_t < 0.99,
			})
		index += 1
	return out
