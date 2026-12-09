class_name ScheduleResolver
extends RefCounted
## Turns an agent's age group, jitter and the current minute into a state, and
## answers the walk speed the step needs. The blocks themselves live in
## data/ScheduleTable.gd (content); this file holds the numeric rules.
##
## Jitter comes from the agent's seed, never the global RNG (skills/06 §8), so two
## runs of the same save produce the same schedule.

## Base walk speed, skills/06 §4. Tier B walks the same 1.35 m/s ±10 %.
const WALK_SPEED_MPS := 1.35
## Children dawdle, elders shuffle. Indexed by ScheduleTable.AgeGroup.
const SPEED_BY_AGE := [1.10, 1.25, WALK_SPEED_MPS, 0.90]


static func jitter_from_seed(agent_seed: int) -> int:
	return ScheduleTable.jitter_for_seed(agent_seed)


## The state at `minute_of_day` for this age group once the agent's own jitter is
## applied. Stable for a given (age, jitter, minute) triple.
static func resolve_at(age_group: int, jitter_minutes: int, minute_of_day: int) -> int:
	return ScheduleTable.resolve_state(age_group, minute_of_day, jitter_minutes)


static func move_speed_mps(age_group: int) -> float:
	return float(SPEED_BY_AGE[clampi(age_group, 0, SPEED_BY_AGE.size() - 1)])


## Metres covered in one Tier A step. The step is game seconds, not real seconds:
## a 2 Hz update still advances three game minutes at 1x (skills/06 §3).
static func step_distance_m(age_group: int, step_seconds: float) -> float:
	return maxf(move_speed_mps(age_group) * maxf(step_seconds, 0.0), 0.0)
