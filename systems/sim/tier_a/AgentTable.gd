class_name AgentTable
extends RefCounted
## The statically-simulated citizen table (skills/06 §2). Struct of arrays, one
## index per agent, no Node and no Dictionary per agent in the hot loop.
##
## Index stability is the load-bearing promise: an agent keeps its index for the
## life of a save. Removal writes a tombstone (`alive[index] = 0`) and pushes the
## slot on a free list; only a load may rebuild the layout, because nothing live
## holds a stale index across a load.
##
## Two instances are used by SimService: the main thread owns `_front`, the worker
## writes `_back`. Identity columns (id, household, home/work, alive, sentiment)
## belong to the main thread and are shared into `_back` just before a swap, so the
## worker never needs a lock (skills/06 §8).

const MAX_CAPACITY := 6000
const DEFAULT_CAPACITY := 800
const NO_PARCEL := -1
const NO_HOUSEHOLD := -1
const ID_PREFIX := &"cit"
const STATE_COUNT := 5
const DEFAULT_SENTIMENT := 50

var capacity: int = 0
## Live agents, tombstones excluded.
var live_count: int = 0
## Next index to hand out when the free list is empty.
var high_water: int = 0

# --- the skills/06 §2 layout ------------------------------------------------
var id: PackedStringArray = PackedStringArray()
var household: PackedInt32Array = PackedInt32Array()
var home_parcel: PackedInt32Array = PackedInt32Array()
var work_parcel: PackedInt32Array = PackedInt32Array()
var age_group: PackedByteArray = PackedByteArray()
var income_tier: PackedByteArray = PackedByteArray()
var state: PackedByteArray = PackedByteArray()
var route_node: PackedInt32Array = PackedInt32Array()
var route_progress: PackedFloat32Array = PackedFloat32Array()
var sentiment: PackedByteArray = PackedByteArray()
var rng_state: PackedInt64Array = PackedInt64Array()

# --- additive columns the Tier A step and Tier B need ------------------------
## 0 = tombstone, 1 = live. Kept next to `live_count` because a save restores both.
var alive: PackedByteArray = PackedByteArray()
## Per-agent schedule shift in minutes, drawn once from the seed.
var jitter_minutes: PackedInt32Array = PackedInt32Array()
## Plan position (x, z), metres. Tier B projects it; Tier A is the truth.
var plan_x: PackedFloat32Array = PackedFloat32Array()
var plan_z: PackedFloat32Array = PackedFloat32Array()
## Metres walked since creation, a replay fingerprint (skills/06 §8).
var distance_m: PackedFloat32Array = PackedFloat32Array()

var _free: PackedInt32Array = PackedInt32Array()
var _scratch_occupancy: PackedInt32Array = PackedInt32Array()


## Allocate a fresh layout. Destructive: any live agent loses its index.
func setup(new_capacity: int) -> void:
	capacity = clampi(new_capacity, 1, MAX_CAPACITY)
	live_count = 0
	high_water = 0
	_free.clear()
	# resize() keeps whatever an earlier layout held, so every column is filled
	# explicitly: a reused table must not keep a stale tombstone or sentiment.
	id.resize(capacity)
	id.fill("")
	household.resize(capacity)
	household.fill(NO_HOUSEHOLD)
	home_parcel.resize(capacity)
	home_parcel.fill(NO_PARCEL)
	work_parcel.resize(capacity)
	work_parcel.fill(NO_PARCEL)
	age_group.resize(capacity)
	age_group.fill(ScheduleTable.AgeGroup.ADULT)
	income_tier.resize(capacity)
	income_tier.fill(0)
	state.resize(capacity)
	state.fill(ScheduleTable.State.HOME)
	route_node.resize(capacity)
	route_node.fill(NO_PARCEL)
	route_progress.resize(capacity)
	route_progress.fill(0.0)
	sentiment.resize(capacity)
	sentiment.fill(DEFAULT_SENTIMENT)
	rng_state.resize(capacity)
	rng_state.fill(0)
	alive.resize(capacity)
	alive.fill(0)
	jitter_minutes.resize(capacity)
	jitter_minutes.fill(0)
	plan_x.resize(capacity)
	plan_x.fill(0.0)
	plan_z.resize(capacity)
	plan_z.fill(0.0)
	distance_m.resize(capacity)
	distance_m.fill(0.0)


# --- allocation --------------------------------------------------------------

## Insert one agent and return its index, or -1 when the table is full.
## A blank `agent_id` is allocated through core/ids.gd; a restored agent passes the
## id the save carried, so a shared id never moves.
func add(
	household_index: int,
	home: int,
	work: int,
	age: int,
	income: int,
	agent_seed: int,
	agent_id: StringName = &""
) -> int:
	if capacity <= 0:
		return -1
	var index := _take_slot()
	if index < 0:
		return -1
	var resolved_id := agent_id
	if resolved_id == &"":
		resolved_id = Ids.next(ID_PREFIX)
	_write_row(index, resolved_id, household_index, home, work, age, income, agent_seed)
	live_count += 1
	return index


func _take_slot() -> int:
	if not _free.is_empty():
		var reused := _free[_free.size() - 1]
		_free.remove_at(_free.size() - 1)
		return reused
	if high_water >= capacity:
		return -1
	var index := high_water
	high_water += 1
	return index


func _write_row(
	index: int,
	agent_id: StringName,
	household_index: int,
	home: int,
	work: int,
	age: int,
	income: int,
	agent_seed: int
) -> void:
	id[index] = String(agent_id)
	household[index] = household_index
	home_parcel[index] = home
	work_parcel[index] = work
	age_group[index] = clampi(age, 0, ScheduleTable.AgeGroup.ELDER)
	income_tier[index] = clampi(income, 0, 4)
	state[index] = ScheduleTable.State.HOME
	route_node[index] = NO_PARCEL
	route_progress[index] = 0.0
	sentiment[index] = DEFAULT_SENTIMENT
	rng_state[index] = agent_seed
	jitter_minutes[index] = ScheduleResolver.jitter_from_seed(agent_seed)
	plan_x[index] = 0.0
	plan_z[index] = 0.0
	distance_m[index] = 0.0
	alive[index] = 1


## Tombstone one agent. False when the index is dead or out of range; a tombstone
## is not an error, so a double removal is safe for a caller.
func remove(index: int) -> bool:
	if not is_alive(index):
		return false
	alive[index] = 0
	id[index] = ""
	live_count = maxi(live_count - 1, 0)
	_free.append(index)
	return true


func is_alive(index: int) -> bool:
	return index >= 0 and index < capacity and alive[index] != 0


func get_free_count() -> int:
	return _free.size() + maxi(capacity - high_water, 0)


func set_plan_position(index: int, plan: Vector2) -> void:
	if not is_alive(index):
		return
	plan_x[index] = plan.x
	plan_z[index] = plan.y


func get_plan_position(index: int) -> Vector2:
	if not is_alive(index):
		return Vector2.ZERO
	return Vector2(plan_x[index], plan_z[index])


# --- schedules ---------------------------------------------------------------

## What this agent is doing at `hour` (0..23), jitter included. P4.1's `Resolve`.
func resolve_at_hour(index: int, hour: int) -> int:
	return resolve_at_minute(index, posmod(hour, 24) * 60)


func resolve_at_minute(index: int, minute_of_day: int) -> int:
	if not is_alive(index):
		return ScheduleTable.State.HOME
	return ScheduleResolver.resolve_at(age_group[index], jitter_minutes[index], minute_of_day)


# --- aggregates --------------------------------------------------------------

## Mean sentiment of the agents who live in `parcel_index` (0..100) and how many
## answered. `{mean, count}`; count 0 means "nobody lives there", never an error.
func mean_sentiment(parcel_index: int) -> Dictionary:
	var total := 0
	var count := 0
	for index in high_water:
		if alive[index] == 0 or home_parcel[index] != parcel_index:
			continue
		total += sentiment[index]
		count += 1
	if count == 0:
		return {"mean": 0.0, "count": 0}
	return {"mean": float(total) / float(count), "count": count}


func count_at_parcel(parcel_index: int) -> int:
	var count := 0
	for index in high_water:
		if alive[index] != 0 and home_parcel[index] == parcel_index:
			count += 1
	return count


## Residents per parcel index, sized `parcel_count`. One pass, for demand/rollups.
func occupancy_by_parcel(parcel_count: int) -> PackedInt32Array:
	if parcel_count <= 0:
		return PackedInt32Array()
	if _scratch_occupancy.size() != parcel_count:
		_scratch_occupancy.resize(parcel_count)
	_scratch_occupancy.fill(0)
	for index in high_water:
		if alive[index] == 0:
			continue
		var home := home_parcel[index]
		if home >= 0 and home < parcel_count:
			_scratch_occupancy[home] += 1
	return _scratch_occupancy


func state_histogram() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(STATE_COUNT)
	out.fill(0)
	for index in high_water:
		if alive[index] == 0:
			continue
		var value := int(state[index])
		if value >= 0 and value < STATE_COUNT:
			out[value] += 1
	return out


func total_distance_m() -> float:
	var total := 0.0
	for index in high_water:
		if alive[index] != 0:
			total += distance_m[index]
	return total


# --- double buffer -----------------------------------------------------------

## Copy one agent's whole row. Used at publish time for slots that were born or
## died during the worker's step; the two tables must stay index-aligned.
func copy_row_from(source: AgentTable, index: int) -> void:
	if source == null or index < 0 or index >= capacity or index >= source.capacity:
		return
	id[index] = source.id[index]
	household[index] = source.household[index]
	home_parcel[index] = source.home_parcel[index]
	work_parcel[index] = source.work_parcel[index]
	age_group[index] = source.age_group[index]
	income_tier[index] = source.income_tier[index]
	state[index] = source.state[index]
	route_node[index] = source.route_node[index]
	route_progress[index] = source.route_progress[index]
	sentiment[index] = source.sentiment[index]
	rng_state[index] = source.rng_state[index]
	alive[index] = source.alive[index]
	jitter_minutes[index] = source.jitter_minutes[index]
	plan_x[index] = source.plan_x[index]
	plan_z[index] = source.plan_z[index]
	distance_m[index] = source.distance_m[index]


## Share the main-thread-owned columns into this table. Packed arrays are
## copy-on-write, so this is a handful of reference assignments, not a loop; the
## worker never writes these columns, and the swap happens only when no task runs.
## `_free` is one of them: a removal between two steps tombstones a slot in the
## front buffer, and the swapped-in table must be able to hand that slot out
## again instead of answering -1 while a dead slot is present.
func adopt_columns_from(source: AgentTable) -> void:
	if source == null:
		return
	capacity = source.capacity
	live_count = source.live_count
	high_water = source.high_water
	id = source.id
	household = source.household
	home_parcel = source.home_parcel
	work_parcel = source.work_parcel
	age_group = source.age_group
	income_tier = source.income_tier
	sentiment = source.sentiment
	alive = source.alive
	jitter_minutes = source.jitter_minutes
	rng_state = source.rng_state
	_free = source._free


## An independent copy of every column. The load path needs it: before the first
## tick the back buffer must hold exactly what the front does.
func duplicate_full() -> AgentTable:
	var copy := AgentTable.new()
	copy.setup(capacity)
	copy.live_count = live_count
	copy.high_water = high_water
	copy.id = id.duplicate()
	copy.household = household.duplicate()
	copy.home_parcel = home_parcel.duplicate()
	copy.work_parcel = work_parcel.duplicate()
	copy.age_group = age_group.duplicate()
	copy.income_tier = income_tier.duplicate()
	copy.state = state.duplicate()
	copy.route_node = route_node.duplicate()
	copy.route_progress = route_progress.duplicate()
	copy.sentiment = sentiment.duplicate()
	copy.rng_state = rng_state.duplicate()
	copy.alive = alive.duplicate()
	copy.jitter_minutes = jitter_minutes.duplicate()
	copy.plan_x = plan_x.duplicate()
	copy.plan_z = plan_z.duplicate()
	copy.distance_m = distance_m.duplicate()
	copy._free = _free.duplicate()
	return copy


# --- save contract §5b ------------------------------------------------------

## Columns, not rows: a 6 000-agent save stays struct-sized (skills/06 §7) and no
## Object or Resource reference is written. Every column is duplicated: a save that
## aliased the live buffers would be erased by the next `setup()` on this table.
func save_columns() -> Dictionary:
	return {
		"capacity": capacity,
		"live_count": live_count,
		"high_water": high_water,
		"id": id.duplicate(),
		"household": household.duplicate(),
		"home": home_parcel.duplicate(),
		"work": work_parcel.duplicate(),
		"age_group": age_group.duplicate(),
		"income_tier": income_tier.duplicate(),
		"state": state.duplicate(),
		"route_node": route_node.duplicate(),
		"route_progress": route_progress.duplicate(),
		"sentiment": sentiment.duplicate(),
		"rng_state": rng_state.duplicate(),
		"alive": alive.duplicate(),
		"jitter": jitter_minutes.duplicate(),
		"plan_x": plan_x.duplicate(),
		"plan_z": plan_z.duplicate(),
		"distance": distance_m.duplicate(),
	}


## Rebuild from save_columns(). A missing or wrongly sized column keeps its fresh
## default and warns once, so one unfamiliar field never fails a load (contract §5b).
func load_columns(columns: Dictionary) -> Error:
	var wanted := clampi(int(columns.get("capacity", DEFAULT_CAPACITY)), 1, MAX_CAPACITY)
	setup(wanted)
	var skipped := 0
	var raw: Variant = null

	raw = columns.get("id")
	if raw is PackedStringArray and (raw as PackedStringArray).size() == capacity:
		id = (raw as PackedStringArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("household")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		household = (raw as PackedInt32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("home")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		home_parcel = (raw as PackedInt32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("work")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		work_parcel = (raw as PackedInt32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("age_group")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		age_group = (raw as PackedByteArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("income_tier")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		income_tier = (raw as PackedByteArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("state")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		state = (raw as PackedByteArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("route_node")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		route_node = (raw as PackedInt32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("route_progress")
	if raw is PackedFloat32Array and (raw as PackedFloat32Array).size() == capacity:
		route_progress = (raw as PackedFloat32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("sentiment")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		sentiment = (raw as PackedByteArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("rng_state")
	if raw is PackedInt64Array and (raw as PackedInt64Array).size() == capacity:
		rng_state = (raw as PackedInt64Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("alive")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		alive = (raw as PackedByteArray).duplicate()
	else:
		skipped += 1
	raw = columns.get("jitter")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		jitter_minutes = (raw as PackedInt32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("plan_x")
	if raw is PackedFloat32Array and (raw as PackedFloat32Array).size() == capacity:
		plan_x = (raw as PackedFloat32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("plan_z")
	if raw is PackedFloat32Array and (raw as PackedFloat32Array).size() == capacity:
		plan_z = (raw as PackedFloat32Array).duplicate()
	else:
		skipped += 1
	raw = columns.get("distance")
	if raw is PackedFloat32Array and (raw as PackedFloat32Array).size() == capacity:
		distance_m = (raw as PackedFloat32Array).duplicate()
	else:
		skipped += 1

	# An empty dictionary is the "section absent, clear it" path (contract §5b) and
	# is not worth a warning; a half-missing section is.
	if skipped > 0 and not columns.is_empty():
		push_warning(
			"AgentTable.load_columns(): %d column(s) were missing or the wrong size; they keep their defaults."
			% skipped
		)

	# Rebuild the derived state from the loaded columns, never from the file:
	# a save cannot desynchronise live_count, high_water or the free list.
	# high_water is the highest live index + 1, not the capacity, so every
	# `for index in high_water` accessor stays proportional to the population and
	# not to 6 000. The dead tail above it is the implicit free range that
	# _take_slot() walks once _free is spent, so no slot is lost.
	live_count = 0
	high_water = 0
	_free.clear()
	for index in capacity:
		if alive[index] != 0:
			live_count += 1
			high_water = index + 1
	for index in high_water:
		if alive[index] == 0:
			_free.append(index)
	return OK
