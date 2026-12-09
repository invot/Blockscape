class_name ScheduleTable
extends RefCounted
## Day blocks for the statistical tier (skills/06 §3). Content, not behaviour: the
## block list is data; ScheduleResolver and AgentTable add the per-agent jitter.
##
## A block is [start, end) in minutes since midnight, wrap-around allowed. A minute
## in no block resolves to HOME — 06:00-07:00 is the gap after sleep. Every age group
## uses the same blocks; the *destination* differs (school, work, errand), which the
## simulation picks, not this table.

enum State { HOME, COMMUTING, WORKING, ERRAND, LEISURE }
enum AgeGroup { CHILD, TEEN, ADULT, ELDER }

const MINUTES_PER_DAY := 1440
## ±40 min, skills/06 §3. One constant, so the table and the tests cannot drift.
const JITTER_MINUTES := 40

const BLOCKS := [
	{"id": &"sleep", "start": 22, "end": 6, "state": State.HOME},
	{"id": &"commute", "start": 7, "end": 9, "state": State.COMMUTING},
	{"id": &"work", "start": 9, "end": 17, "state": State.WORKING},
	{"id": &"errand", "start": 17, "end": 19, "state": State.ERRAND},
	{"id": &"leisure", "start": 19, "end": 22, "state": State.LEISURE},
]

const STATE_NAMES := ["Home", "Commuting", "Working", "Errand", "Leisure"]
const AGE_GROUP_NAMES := ["Child", "Teen", "Adult", "Elder"]


static func state_name(state_value: int) -> String:
	return String(STATE_NAMES[clampi(state_value, 0, STATE_NAMES.size() - 1)])


static func age_group_name(age_value: int) -> String:
	return String(AGE_GROUP_NAMES[clampi(age_value, 0, AGE_GROUP_NAMES.size() - 1)])


## Block index containing `minute_of_day` once `jitter_minutes` is applied, or -1
## for a gap. The jitter shifts every boundary with the agent, so the blocks keep
## their lengths and the city does not depart on one tick.
static func block_index_at(minute_of_day: int, jitter_minutes: int = 0) -> int:
	var minute := posmod(minute_of_day - jitter_minutes, MINUTES_PER_DAY)
	for index in BLOCKS.size():
		var block: Dictionary = BLOCKS[index]
		var start := int(block.get("start", 0)) * 60
		var end := int(block.get("end", 0)) * 60
		if start == end:
			continue
		if start < end:
			if minute >= start and minute < end:
				return index
		elif minute >= start or minute < end:
			return index
	return -1


static func resolve_state(age_group: int, minute_of_day: int, jitter_minutes: int = 0) -> int:
	var index := block_index_at(minute_of_day, jitter_minutes)
	if index < 0:
		return State.HOME
	var block: Dictionary = BLOCKS[index]
	return resolve_for_age(age_group, int(block.get("state", State.HOME)))


## Elders have no workplace: their commute and work blocks become errand and
## leisure (skills/06 §3). Children and teens keep WORKING — their destination is
## the school parcel, chosen by the simulation.
static func resolve_for_age(age_group: int, block_state: int) -> int:
	if age_group != AgeGroup.ELDER:
		return block_state
	match block_state:
		State.COMMUTING:
			return State.ERRAND
		State.WORKING:
			return State.LEISURE
	return block_state


static func is_work_state(state_value: int) -> bool:
	return state_value == State.WORKING


## One draw from the agent's seed. Stable across reloads because it depends on the
## seed only (skills/06 §8), never on the global RNG.
static func jitter_for_seed(agent_seed: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = agent_seed
	return rng.randi_range(-JITTER_MINUTES, JITTER_MINUTES)
