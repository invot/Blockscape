extends Node
## Fixed 20 Hz simulation step. 1x = one in-game hour per 10 real seconds.
## 30-day months, 12 months, starts 1 Jan Year 1. No Timer nodes.
## Contract: skills/01-architecture-contracts.md §2, docs/01 §3, docs/04 C12.
##
## The step rate is REAL-TIME and does not change with speed: sim_tick fires at
## 20 Hz on every speed, and 2 Hz/10-tick consumers stay at 2 Hz. A speed
## multiplier changes how much game time one step advances (18 s × speed), so
## 2x reaches two game hours in the same 200 steps that 1x spends on one.

const SIM_HZ := 20
## Integer microseconds: a float accumulator loses a tick at 10 s because 0.05 is
## not representable in binary (measured: 199 ticks instead of 200).
const SIM_STEP_USEC := 1_000_000 / SIM_HZ
const TICKS_PER_GAME_HOUR := 200 ## 1x: 200 steps * 18 s = 3600 s
const GAME_SECONDS_PER_TICK := 18.0
const HOURS_PER_DAY := 24
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const MAX_TICKS_PER_CALL := 10000

## 0 = paused, 1/2/3 = game-time multiplier per step.
var speed_index: int = 1

var _accumulator_usec: int = 0
var _sim_ticks: int = 0 ## real-time steps at 20 Hz, emitted by sim_tick
var _game_ticks: int = 0 ## game-time ticks; each step adds speed_index
var _last_nonzero_speed: int = 1


var _held_speed := -1


func hold_road_plan(enabled: bool) -> void:
	if enabled and _held_speed < 0:
		_held_speed = speed_index
		set_speed(0)
	elif not enabled and _held_speed >= 0:
		var previous := _held_speed
		_held_speed = -1
		set_speed(previous)


func _process(delta: float) -> void:
	advance(delta)


## Advance by real seconds. Public so tests (and save replay) never depend on a
## rendered frame.
func advance(delta_seconds: float) -> void:
	if speed_index <= 0 or delta_seconds <= 0.0:
		return
	_accumulator_usec += int(round(delta_seconds * 1_000_000.0))
	var steps := 0
	while _accumulator_usec >= SIM_STEP_USEC and steps < MAX_TICKS_PER_CALL:
		_accumulator_usec -= SIM_STEP_USEC
		_step()
		steps += 1
	# A huge hitch must not spiral: drop the remainder rather than simulate forever.
	if steps >= MAX_TICKS_PER_CALL:
		_accumulator_usec = 0


func _step() -> void:
	_sim_ticks += 1
	var hour_before := _game_ticks / TICKS_PER_GAME_HOUR
	_game_ticks += speed_index
	var hour_after := _game_ticks / TICKS_PER_GAME_HOUR
	EventBus.sim_tick.emit(_sim_ticks)
	# speed_index <= 3, so one step can cross at most one hour boundary.
	if hour_after > hour_before:
		EventBus.hour_changed.emit(get_hour(), get_day(), get_month(), get_year())


func set_speed(index: int) -> void:
	if _held_speed >= 0 and index != 0:
		return
	var clamped := clampi(index, 0, 3)
	if clamped == speed_index:
		return
	speed_index = clamped
	if clamped > 0:
		_last_nonzero_speed = clamped
	EventBus.speed_changed.emit(speed_index, speed_index == 0)


func get_speed_index() -> int:
	return speed_index


func is_paused() -> bool:
	return speed_index == 0


func toggle_pause() -> void:
	if speed_index == 0:
		set_speed(_last_nonzero_speed)
	else:
		_last_nonzero_speed = speed_index
		set_speed(0)


## 1 -> 2 -> 3 -> 1. Pausing is toggle_pause()'s job, not the cycle's.
func cycle_speed() -> void:
	if speed_index <= 0 or speed_index >= 3:
		set_speed(1)
	else:
		set_speed(speed_index + 1)


## Real-time 20 Hz steps since the start. Stable across speed changes.
func get_tick() -> int:
	return _sim_ticks


func get_total_hours() -> int:
	return _game_ticks / TICKS_PER_GAME_HOUR


func get_hour() -> int:
	return get_total_hours() % HOURS_PER_DAY


func get_minute() -> int:
	var tick_in_hour := _game_ticks % TICKS_PER_GAME_HOUR
	return int(tick_in_hour * GAME_SECONDS_PER_TICK / 60.0)


func get_day_index() -> int:
	return get_total_hours() / HOURS_PER_DAY


func get_day() -> int:
	return 1 + get_day_index() % DAYS_PER_MONTH


func get_month() -> int:
	var day_of_year := get_day_index() % (DAYS_PER_MONTH * MONTHS_PER_YEAR)
	return 1 + day_of_year / DAYS_PER_MONTH


func get_year() -> int:
	return 1 + get_day_index() / (DAYS_PER_MONTH * MONTHS_PER_YEAR)


## Reset to 1 Jan Year 1, 00:00. Silent: tests and load call it, nobody needs a toast.
func reset(new_speed: int = 1) -> void:
	_sim_ticks = 0
	_game_ticks = 0
	_accumulator_usec = 0
	speed_index = clampi(new_speed, 0, 3)
	_last_nonzero_speed = maxi(speed_index, 1)


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return 1


func save_state() -> Dictionary:
	return {
		"sim_ticks": _sim_ticks,
		"game_ticks": _game_ticks,
		"speed_index": _held_speed if _held_speed >= 0 else speed_index,
		"last_nonzero_speed": _last_nonzero_speed,
	}


func load_state(state: Dictionary) -> Error:
	_sim_ticks = maxi(0, int(state.get("sim_ticks", 0)))
	_game_ticks = maxi(0, int(state.get("game_ticks", 0)))
	speed_index = clampi(int(state.get("speed_index", 1)), 0, 3)
	_last_nonzero_speed = clampi(
		int(state.get("last_nonzero_speed", maxi(speed_index, 1))), 1, 3
	)
	_accumulator_usec = 0
	EventBus.speed_changed.emit(speed_index, speed_index == 0)
	return OK
