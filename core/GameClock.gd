extends Node
## Fixed 20 Hz simulation clock. 1x = one in-game hour per 10 real seconds.
## 30-day months, 12 months, starts 1 Jan Year 1. No Timer nodes.
## Contract: skills/01-architecture-contracts.md §2, docs/04 C12.

const SIM_HZ := 20
## Integer microseconds: a float accumulator loses a tick at 10 s because 0.05 is
## not representable in binary (measured: 199 ticks instead of 200).
const SIM_STEP_USEC := 1_000_000 / SIM_HZ
const TICKS_PER_GAME_HOUR := 200 ## 200 * 0.05 s = 10 real seconds at 1x
const GAME_SECONDS_PER_TICK := 18.0
const HOURS_PER_DAY := 24
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const MAX_TICKS_PER_CALL := 10000

## 0 = paused, 1/2/3 = speed multiplier.
var speed_index: int = 1

var _accumulator_usec: int = 0
var _total_ticks: int = 0
var _last_nonzero_speed: int = 1


func _process(delta: float) -> void:
	advance(delta)


## Advance by real seconds, scaled by speed. Public so tests (and save replay) never
## depend on a rendered frame.
func advance(delta_seconds: float) -> void:
	if speed_index <= 0 or delta_seconds <= 0.0:
		return
	_accumulator_usec += int(round(delta_seconds * float(speed_index) * 1_000_000.0))
	var steps := 0
	while _accumulator_usec >= SIM_STEP_USEC and steps < MAX_TICKS_PER_CALL:
		_accumulator_usec -= SIM_STEP_USEC
		_step()
		steps += 1
	# A huge hitch must not spiral: drop the remainder rather than simulate forever.
	if steps >= MAX_TICKS_PER_CALL:
		_accumulator_usec = 0


func _step() -> void:
	_total_ticks += 1
	EventBus.sim_tick.emit(_total_ticks)
	if _total_ticks % TICKS_PER_GAME_HOUR == 0:
		EventBus.hour_changed.emit(get_hour(), get_day(), get_month(), get_year())


func set_speed(index: int) -> void:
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


func get_tick() -> int:
	return _total_ticks


func get_total_hours() -> int:
	return _total_ticks / TICKS_PER_GAME_HOUR


func get_hour() -> int:
	return get_total_hours() % HOURS_PER_DAY


func get_minute() -> int:
	var tick_in_hour := _total_ticks % TICKS_PER_GAME_HOUR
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
	_total_ticks = 0
	_accumulator_usec = 0
	speed_index = clampi(new_speed, 0, 3)
	_last_nonzero_speed = maxi(speed_index, 1)
