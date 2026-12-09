class_name AgentSimulation
extends RefCounted
## The pure Tier A step: schedule -> state -> walk toward the current destination.
## Static and free of Nodes, services and RNG, so it runs unchanged on a worker
## thread and a test can replay it without a scene (skills/06 §3, §8).
##
## Routing is deliberately a straight line in P4.1. The sidewalk graph
## (MobilityService) is a main-thread Node API, so a worker may not call it; Wave 5
## wires a pre-fetched polyline into `route_node`/`route_progress` and this step
## samples it. Until then a destination is a parcel centroid, which is enough for
## demand, sentiment and the replay test.

const ARRIVE_EPSILON_M := 0.05
## Errand and leisure destinations are a deterministic neighbouring parcel until
## the mobility graph is wired: home + 2 and home + 5, wrapped.
const ERRAND_OFFSET := 2
const LEISURE_OFFSET := 5


static func step_table(
	table: AgentTable, anchors: ParcelAnchors, minute_of_day: int, step_seconds: float
) -> void:
	if table == null or anchors == null or table.capacity <= 0:
		return
	var minute := posmod(minute_of_day, ScheduleTable.MINUTES_PER_DAY)
	for index in table.high_water:
		if table.alive[index] == 0:
			continue
		var next_state := ScheduleResolver.resolve_at(
			int(table.age_group[index]), table.jitter_minutes[index], minute
		)
		table.state[index] = next_state
		table.route_progress[index] = 0.0
		var target := target_parcel_for(table, index, next_state, anchors)
		_advance(table, index, target, anchors, step_seconds)


## The parcel this agent is heading for in `state`. -1 when it has no home, which
## the move step skips.
static func target_parcel_for(
	table: AgentTable, index: int, current_state: int, anchors: ParcelAnchors
) -> int:
	var home := table.home_parcel[index]
	var work := table.work_parcel[index]
	match current_state:
		ScheduleTable.State.COMMUTING, ScheduleTable.State.WORKING:
			if work != AgentTable.NO_PARCEL and work != home:
				return work
			return home
		ScheduleTable.State.ERRAND:
			return _side_parcel(home, ERRAND_OFFSET, anchors)
		ScheduleTable.State.LEISURE:
			return _side_parcel(home, LEISURE_OFFSET, anchors)
	return home


static func _side_parcel(home: int, offset: int, anchors: ParcelAnchors) -> int:
	if home < 0 or anchors.count <= 1:
		return home
	var candidate := posmod(home + offset, anchors.count)
	if candidate == home:
		candidate = posmod(home + 1, anchors.count)
	return candidate


static func _advance(
	table: AgentTable, index: int, parcel: int, anchors: ParcelAnchors, step_seconds: float
) -> void:
	if not anchors.has_parcel(parcel):
		return
	var target := anchors.get_centroid(parcel)
	var dx := target.x - table.plan_x[index]
	var dz := target.y - table.plan_z[index]
	var distance := sqrt(dx * dx + dz * dz)
	if distance <= ARRIVE_EPSILON_M:
		return
	var travel := minf(
		ScheduleResolver.step_distance_m(int(table.age_group[index]), step_seconds), distance
	)
	if travel <= 0.0:
		return
	table.plan_x[index] += dx / distance * travel
	table.plan_z[index] += dz / distance * travel
	table.distance_m[index] += travel
	table.route_progress[index] = clampf(travel / distance, 0.0, 1.0)
