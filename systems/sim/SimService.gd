class_name SimService
extends Node
## The statistical citizen tier (lane S1). Owns AgentTable, HouseholdTable and the
## 2 Hz step, and publishes read-only accessors for the HUD and Tier B under
## ServiceLocator key &"sim" (contract §5c, §9).
##
## Threading (P4.1 item 4, skills/06 §8): the step runs on WorkerThreadPool against
## a back buffer and the result is swapped into the front buffer when the task has
## finished. `_process` only polls `is_task_completed()`; it never waits, never
## locks, and the main thread is the only writer to the front buffer.
##
## Ordering inside one GameClock tick: publish the previous result, then dispatch
## the next step. A slow machine therefore skips a step instead of queueing them.
##
## Demand (item 5) runs once per game day at 03:00: households leave a game-week
## after their mean sentiment fell below 25, and move-in pressure from land value,
## utility coverage and sentiment fills the free slots, never past the parcel's
## capacity. The 1 Hz parcel rollup has exactly one writer, lane S3's
## SentimentService (CR-038): this file owns the sentiment bytes, not the publish.

signal agents_changed()
signal demand_settled(parcel_index: int, moved_in: int, moved_out: int)

const SERVICE_KEY := &"sim"
const SAVE_VERSION := 1
## 20 Hz GameClock ticks -> 2 Hz Tier A (skills/06 §3).
const TICKS_PER_STEP := 10
const DEMAND_HOUR := 3
## One Tier A step advances three game minutes at 1x: 9 game seconds per 20 Hz tick,
## ten ticks. The step rate stays 2 Hz at every speed (skills/06 §3).
const TICK_GAME_SECONDS := 180.0
## ADR-007 defaults: a quiet suburb. A scenario overrides them through
## configure_from_scenario(); ScenarioDef itself is P5.1 and does not exist yet
## (CR-034).
const DEFAULT_STATISTICAL := 800
const DEFAULT_VISIBLE := 200
const MAX_STATISTICAL := AgentTable.MAX_CAPACITY
const HOUSEHOLD_PREFIX := &"hh"

var _front: AgentTable = null
var _back: AgentTable = null
var _households: HouseholdTable = null
var _anchors: ParcelAnchors = null
var _statistical_target: int = DEFAULT_STATISTICAL
var _visible_target: int = DEFAULT_VISIBLE
var _ticks_since_step: int = 0
var _tick_count: int = 0
var _job: AgentTickJob = null
var _job_task: int = -1
## Indices added or tombstoned since the last publish; their rows are copied into
## the back buffer before the swap so a birth during a step is not lost.
var _pending_rows: PackedInt32Array = PackedInt32Array()
var _parcels_dirty: bool = true
var _demand_seed: int = 0
## Saved with the seed: the demand RNG stream must continue after a reload, not
## restart from zero on the same game day.
var _demand_pass_count: int = 0
var _last_demand_total_hours: int = -1


func _ready() -> void:
	_ensure_tables()
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SERVICE_KEY, self)
	if not EventBus.sim_tick.is_connected(_on_sim_tick):
		EventBus.sim_tick.connect(_on_sim_tick)
	if not EventBus.hour_changed.is_connected(_on_hour_changed):
		EventBus.hour_changed.connect(_on_hour_changed)
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	if not EventBus.parcel_removed.is_connected(_on_parcel_removed):
		EventBus.parcel_removed.connect(_on_parcel_removed)
	if not agents_changed.is_connected(_sync_population):
		agents_changed.connect(_sync_population)
	refresh_parcels()
	set_process(true)


func _exit_tree() -> void:
	set_process(false)
	_join_pending()
	_forget(EventBus.sim_tick, _on_sim_tick)
	_forget(EventBus.hour_changed, _on_hour_changed)
	_forget(EventBus.parcel_changed, _on_parcel_changed)
	_forget(EventBus.parcel_removed, _on_parcel_removed)
	if agents_changed.is_connected(_sync_population):
		agents_changed.disconnect(_sync_population)
	ServiceLocator.unregister(SERVICE_KEY, self)
	SaveService.unregister_provider(SERVICE_KEY, self)


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


## CR-081: the HUD population displays and the onboarding checklist read
## GameState.population. While the sim is mounted it is the live source, so mirror
## the visible agent count on every change and the two can never disagree.
func _sync_population() -> void:
	GameState.set_population(get_agent_count())


func _process(_delta: float) -> void:
	if _job != null:
		publish_if_done()


# --- configuration ----------------------------------------------------------

## Set the two tier budgets. Capacity follows the statistical target; changing it
## with agents already alive is refused (an index would move), so the table keeps
## its size until it is empty.
func configure(statistical_target: int, visible_target: int = DEFAULT_VISIBLE) -> void:
	_ensure_tables()
	var statistical := clampi(statistical_target, 0, MAX_STATISTICAL)
	_statistical_target = statistical
	_visible_target = clampi(visible_target, 0, maxi(statistical, 0))
	if _front.live_count == 0 and _front.capacity != maxi(statistical, 1):
		_front.setup(maxi(statistical, 1))
		_back = _front.duplicate_full()
		_pending_rows.clear()
		_tick_count = 0


## Read `target_agents` off a scenario object without importing the P5.1 type:
## an int (statistical budget), a Vector2i (visible, statistical) or a Dictionary
## {"visible": int, "statistical": int}. False means "nothing to read", and the
## ADR-007 defaults stay (the degraded path, tested).
func configure_from_scenario(scenario: Object) -> bool:
	if scenario == null:
		return false
	var raw: Variant = scenario.get("target_agents")
	if raw == null:
		return false
	if raw is int:
		var total := int(raw)
		configure(total, maxi(total / 4, 0))
		return true
	if raw is Vector2i:
		var pair := raw as Vector2i
		configure(maxi(pair.x, pair.y), mini(pair.x, pair.y))
		return true
	if raw is Dictionary:
		var row := raw as Dictionary
		var statistical := int(row.get("statistical", row.get("total", DEFAULT_STATISTICAL)))
		var visible := int(row.get("visible", DEFAULT_VISIBLE))
		configure(statistical, visible)
		return true
	return false


func set_demand_seed(new_seed: int) -> void:
	_demand_seed = new_seed


# --- read-only accessors (contract §5c) -------------------------------------

func is_ready() -> bool:
	return _front != null and _front.capacity > 0


## Live agents. Tombstones are excluded, so this is the number the HUD shows.
func get_agent_count() -> int:
	return _front.live_count if _front != null else 0


func get_capacity() -> int:
	return _front.capacity if _front != null else 0


func get_statistical_target() -> int:
	return _statistical_target


func get_visible_target() -> int:
	return _visible_target


func get_household_count() -> int:
	return _households.count if _households != null else 0


func get_tick_count() -> int:
	return _tick_count


func is_step_pending() -> bool:
	return _job != null


## The live table. This is the Tier B seam (P4.2): projecting 1 200 agents at
## 20 Hz cannot go through one getter per field per agent. It is NOT the HUD seam —
## a widget uses get_agent_row()/get_inspectable()/the parcel aggregates, so it
## never holds an index into a buffer that can swap (contract §5c, CR-035).
func get_table() -> AgentTable:
	return _front


func has_agent(index: int) -> bool:
	return _front != null and _front.is_alive(index)


## One agent as primitives, for Tier B's selection and a debug readout.
func get_agent_row(index: int) -> Dictionary:
	if _front == null or not _front.is_alive(index):
		return {}
	return {
		"index": index,
		"id": _front.id[index],
		"household": _front.household[index],
		"home_parcel": _front.home_parcel[index],
		"work_parcel": _front.work_parcel[index],
		"age_group": int(_front.age_group[index]),
		"income_tier": int(_front.income_tier[index]),
		"state": int(_front.state[index]),
		"sentiment": int(_front.sentiment[index]),
		"plan_position": _front.get_plan_position(index),
		"distance_m": _front.distance_m[index],
	}


## The four sentiment traits for one agent, drawn from its stored seed. The seed
## survives a save, so lane S3 needs no extra columns (skills/06 §2, §5).
func get_agent_traits(index: int) -> Dictionary:
	if _front == null or not _front.is_alive(index):
		return {}
	return AgentProfile.traits_for_seed(int(_front.rng_state[index]))


func get_household_row(household_index: int) -> Dictionary:
	if _households == null:
		return {}
	var household := _households.get_household(household_index)
	if household == null:
		return {}
	return household.to_row()


## Inspectable proxy by index (contract §7). A freed or recycled slot answers
## is_valid() == false instead of showing another citizen's data. The proxy binds
## to this service and resolves the front buffer on every read, so a step's swap
## cannot make a card read the worker's table.
func get_inspectable(index: int) -> AgentInspector:
	var inspector := AgentInspector.new()
	inspector.setup_live(self, index)
	return inspector


func get_parcel_population(parcel_index: int) -> int:
	if _front == null:
		return 0
	return _front.count_at_parcel(parcel_index)


## `{mean: 0..100, count: int}` for the agents who live in a parcel. count 0 means
## nobody lives there, not an error.
func get_parcel_sentiment(parcel_index: int) -> Dictionary:
	if _front == null:
		return {"mean": 0.0, "count": 0}
	return _front.mean_sentiment(parcel_index)


func get_state_histogram() -> PackedInt32Array:
	if _front == null:
		return PackedInt32Array()
	return _front.state_histogram()


func get_total_distance_m() -> float:
	return _front.total_distance_m() if _front != null else 0.0


func get_parcel_count() -> int:
	return _anchors.count if _anchors != null else 0


# --- mutation seams ---------------------------------------------------------

## Install an explicit parcel snapshot. The normal path is refresh_parcels(); this
## seam exists for headless tests and for a scenario that ships its layout as data
## (P5.1), where no ParcelManager is in the tree.
func use_parcel_anchors(anchors: ParcelAnchors) -> void:
	_anchors = anchors if anchors != null else ParcelAnchors.new()
	_parcels_dirty = false


func add_household(home_parcel_index: int, income_tier: int = 1) -> int:
	_ensure_tables()
	var household := Household.make(
		Ids.next(HOUSEHOLD_PREFIX), home_parcel_index, income_tier
	)
	var index := _households.add(household)
	if index >= 0:
		agents_changed.emit()
	return index


## Low-level creation seam. Capacity is checked against the table, not against the
## parcel: the demand pass owns the parcel-capacity rule, and a caller that spawns
## an agent directly (a test, a scenario load) owns that rule itself.
func add_agent(
	household_index: int,
	home_parcel_index: int,
	work_parcel_index: int,
	age_group_value: int,
	income_tier_value: int,
	agent_seed: int
) -> int:
	_ensure_tables()
	var index := _front.add(
		household_index,
		home_parcel_index,
		work_parcel_index,
		age_group_value,
		income_tier_value,
		agent_seed
	)
	if index < 0:
		return -1
	_front.set_plan_position(index, _anchors.get_centroid(home_parcel_index))
	_pending_rows.append(index)
	agents_changed.emit()
	return index


func remove_agent(index: int) -> bool:
	if _front == null or not _front.is_alive(index):
		return false
	if _households != null:
		var household_index := int(_front.household[index])
		var household := _households.get_household(household_index)
		if household != null:
			household.remove_member(index)
	if not _front.remove(index):
		return false
	_pending_rows.append(index)
	agents_changed.emit()
	return true


## Writer seam for lane S3 (P4.3): Tier A owns the sentiment bytes, the sentiment
## system is the only scorer and the only writer of the parcel rollup (CR-038).
## Clamped to 0..100.
func set_agent_sentiment(index: int, score: int) -> bool:
	if _front == null or not _front.is_alive(index):
		return false
	_front.sentiment[index] = clampi(score, 0, 100)
	return true


# --- parcels ----------------------------------------------------------------

## Rebuild the parcel snapshot from the services that own the data. Null-safe: with
## no ParcelManager the district has no parcels and therefore no residents.
func refresh_parcels() -> void:
	var fresh := ParcelAnchors.new()
	var parcels: Object = ServiceLocator.get_service(&"parcels")
	if parcels != null and parcels.has_method("get_parcels"):
		var rows: Variant = parcels.call("get_parcels")
		if rows is Array:
			for raw in rows:
				var parcel: Object = raw
				if parcel == null or not is_instance_valid(parcel):
					continue
				var centroid := Vector2.ZERO
				if parcel.has_method("get_centroid"):
					centroid = parcel.call("get_centroid")
				var area := 0.0
				if parcel.has_method("get_area"):
					area = float(parcel.call("get_area"))
				var density := int(parcel.get("density"))
				var zone := int(parcel.get("zone"))
				fresh.add_parcel(
					centroid,
					DemandModel.parcel_capacity_for_zone(zone, area, density),
					_sample_land_value(centroid),
					_utility_coverage(parcel)
				)
	_anchors = fresh
	_parcels_dirty = false


func _refresh_if_dirty() -> void:
	if _parcels_dirty:
		refresh_parcels()


func _sample_land_value(xz: Vector2) -> float:
	var metrics: Object = ServiceLocator.get_service(&"metrics")
	if metrics == null or not metrics.has_method("sample_land_value"):
		return 50.0
	return clampf(float(metrics.call("sample_land_value", xz)), 0.0, 100.0)


## Fraction of the three grids that reach the lot. No utility service yet means
## 0.5: better than "no water" and far short of encouraging a boom.
func _utility_coverage(parcel: Object) -> float:
	var utilities: Object = ServiceLocator.get_service(&"utilities")
	if utilities == null or not utilities.has_method("is_served"):
		return 0.5
	var parcel_id := StringName(str(parcel.get("id")))
	var served := 0
	if bool(utilities.call("is_served", parcel_id, &"power")):
		served += 1
	if bool(utilities.call("is_served", parcel_id, &"water")):
		served += 1
	if bool(utilities.call("is_served", parcel_id, &"sewage")):
		served += 1
	return float(served) / 3.0


# --- the 2 Hz step ----------------------------------------------------------

func _on_sim_tick(_tick: int) -> void:
	if _front == null:
		return
	publish_if_done()
	_ticks_since_step += 1
	if _ticks_since_step >= TICKS_PER_STEP:
		_ticks_since_step = 0
		dispatch_step()


## Queue one step on WorkerThreadPool. False when a step is already in flight or
## nobody lives in the district.
func dispatch_step() -> bool:
	if _front == null or _back == null:
		return false
	if _job != null:
		return false
	if _front.live_count == 0:
		return false
	_refresh_if_dirty()
	var minute := GameClock.get_hour() * 60 + GameClock.get_minute()
	_job = AgentTickJob.new(_back, _anchors, minute, TICK_GAME_SECONDS)
	_job_task = WorkerThreadPool.add_task(_job.run, false, "sim tier A")
	if _job_task < 0:
		var job := _job
		_job = null
		job.run()
		_after_step()
	return true


## Run one step on the calling thread. Tests and a scenario replay use this; the
## game uses dispatch_step(). `minute_of_day < 0` reads GameClock.
func step_now(minute_of_day: int = -1, step_seconds: float = TICK_GAME_SECONDS) -> void:
	if _front == null:
		return
	_join_pending()
	_refresh_if_dirty()
	var minute := minute_of_day
	if minute < 0:
		minute = GameClock.get_hour() * 60 + GameClock.get_minute()
	AgentSimulation.step_table(_back, _anchors, minute, step_seconds)
	_after_step()


## Apply a finished worker task. False while it is still running, so `_process`
## never blocks (P4.1 item 4).
func publish_if_done() -> bool:
	if _job == null or _job_task < 0:
		return false
	if not WorkerThreadPool.is_task_completed(_job_task):
		return false
	_join_pending()
	return true


func _join_pending() -> void:
	if _job == null or _job_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_job_task)
	_job = null
	_job_task = -1
	_after_step()


func _after_step() -> void:
	if _front == null or _back == null:
		return
	for index in _pending_rows:
		_back.copy_row_from(_front, index)
	_pending_rows.clear()
	_back.adopt_columns_from(_front)
	var previous := _front
	_front = _back
	_back = previous
	_tick_count += 1
	agents_changed.emit()


# --- demand -----------------------------------------------------------------

func _on_hour_changed(hour: int, _day: int, _month: int, _year: int) -> void:
	if hour != DEMAND_HOUR:
		return
	var total_hours := GameClock.get_total_hours()
	if total_hours == _last_demand_total_hours:
		return
	_last_demand_total_hours = total_hours
	run_demand_pass()


## One demand pass: move-outs first (they free slots), then move-ins. Returns the
## net change in residents. Public so a test and a scenario replay can drive it.
func run_demand_pass() -> int:
	if _front == null or _households == null:
		return 0
	_refresh_if_dirty()
	var occupancy := PackedInt32Array()
	if _anchors.count > 0:
		occupancy = _front.occupancy_by_parcel(_anchors.count).duplicate()
	var moved_out := 0
	var moved_in := 0

	for household_index in _households.high_water:
		var household := _households.get_household(household_index)
		if household == null:
			continue
		var mean := _households.mean_sentiment(_front, household_index)
		if mean < DemandModel.MOVE_OUT_SENTIMENT:
			household.bad_days += 1
		else:
			household.bad_days = 0
		if not DemandModel.should_move_out(household.bad_days):
			continue
		var home := household.home_parcel_index
		var removed := _remove_household_agents(household_index)
		moved_out += removed
		if home >= 0 and home < occupancy.size():
			occupancy[home] = maxi(occupancy[home] - removed, 0)
		_households.remove(household_index)

	# One aggregate pass, not one scan per parcel: 6 000 agents x 800 parcels would
	# be 4.8 M iterations for the same two sums.
	var totals: PackedInt32Array = PackedInt32Array()
	var counts: PackedInt32Array = PackedInt32Array()
	totals.resize(_anchors.count)
	counts.resize(_anchors.count)
	for index in _front.high_water:
		if _front.alive[index] == 0:
			continue
		var home := _front.home_parcel[index]
		if home >= 0 and home < counts.size():
			totals[home] += _front.sentiment[index]
			counts[home] += 1

	_demand_pass_count += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = _demand_seed + GameClock.get_day_index() * 7919 + _demand_pass_count
	for parcel in _anchors.count:
		var slots := _anchors.capacity[parcel]
		if slots <= 0:
			continue
		var free_slots := slots - occupancy[parcel]
		if free_slots <= 0:
			continue
		var mean := 50.0
		if counts[parcel] > 0:
			mean = float(totals[parcel]) / float(counts[parcel])
		var parcel_moved_in := 0
		var pressure := DemandModel.move_in_pressure(
			_anchors.land_value[parcel],
			_anchors.utility_score[parcel],
			mean,
			DemandModel.occupancy_ratio(occupancy[parcel], slots)
		)
		var quota := DemandModel.move_in_quota(pressure, free_slots)
		while quota > 0 and free_slots > 0:
			var members := _create_household(parcel, rng, free_slots)
			if members <= 0:
				break
			free_slots -= members
			occupancy[parcel] += members
			moved_in += members
			parcel_moved_in += members
			quota -= 1
		if parcel_moved_in > 0:
			demand_settled.emit(parcel, parcel_moved_in, 0)

	if moved_in > 0 or moved_out > 0:
		agents_changed.emit()
	return moved_in - moved_out


## 1 to 3 agents, deterministic for a given RNG state, never more than the free
## slots the caller still has.
func _create_household(parcel_index: int, rng: RandomNumberGenerator, free_slots: int) -> int:
	var tier := rng.randi_range(0, Household.MONTHLY_INCOME_CENTS.size() - 1)
	var household_index := add_household(parcel_index, tier)
	if household_index < 0:
		return 0
	var household := _households.get_household(household_index)
	if household == null:
		return 0
	var work := _pick_work_parcel(parcel_index, rng)
	var first := add_agent(
		household_index, parcel_index, work, ScheduleTable.AgeGroup.ADULT, tier, int(rng.randi())
	)
	if first < 0:
		_households.remove(household_index)
		return 0
	household.add_member(first)
	var members := 1
	if members < free_slots and rng.randf() < 0.35:
		var child := add_agent(
			household_index, parcel_index, work,
			ScheduleTable.AgeGroup.CHILD, tier, int(rng.randi())
		)
		if child >= 0:
			household.add_member(child)
			members += 1
	if members < free_slots and rng.randf() < 0.20:
		var partner := add_agent(
			household_index, parcel_index, work,
			ScheduleTable.AgeGroup.ADULT, tier, int(rng.randi())
		)
		if partner >= 0:
			household.add_member(partner)
			members += 1
	return members


## Any parcel but home, so a commute has a direction. NO_PARCEL in a one-parcel
## district: there is nowhere to go, and a straight-line stub must not pretend.
func _pick_work_parcel(home: int, rng: RandomNumberGenerator) -> int:
	if _anchors.count <= 1 or home < 0:
		return AgentTable.NO_PARCEL
	var offset := rng.randi_range(1, _anchors.count - 1)
	var candidate := posmod(home + offset, _anchors.count)
	return candidate


func _remove_household_agents(household_index: int) -> int:
	var household := _households.get_household(household_index)
	if household == null:
		return 0
	var removed := 0
	var members := household.members.duplicate()
	for member in members:
		if _front.remove(member):
			_pending_rows.append(member)
			removed += 1
	household.members.clear()
	return removed


# --- internals --------------------------------------------------------------

func _ensure_tables() -> void:
	if _front == null:
		_front = AgentTable.new()
		_front.setup(maxi(_statistical_target, 1))
	if _back == null:
		_back = _front.duplicate_full()
	if _households == null:
		_households = HouseholdTable.new()
	if _anchors == null:
		_anchors = ParcelAnchors.new()


func _on_parcel_changed(_parcel_id: StringName) -> void:
	_parcels_dirty = true


func _on_parcel_removed(_parcel_id: StringName) -> void:
	_parcels_dirty = true


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	_ensure_tables()
	return {
		"capacity": _front.capacity,
		"statistical_target": _statistical_target,
		"visible_target": _visible_target,
		"seed": _demand_seed,
		"demand_pass_count": _demand_pass_count,
		"tick_count": _tick_count,
		"agents": _front.save_columns(),
		"households": _households.to_rows(),
	}


func load_state(state: Dictionary) -> Error:
	_join_pending()
	_ensure_tables()
	_statistical_target = clampi(
		int(state.get("statistical_target", DEFAULT_STATISTICAL)), 0, MAX_STATISTICAL
	)
	_visible_target = clampi(int(state.get("visible_target", DEFAULT_VISIBLE)), 0, maxi(_statistical_target, 0))
	_demand_seed = int(state.get("seed", 0))
	var columns: Variant = state.get("agents", {})
	if columns is Dictionary:
		_front.load_columns(columns as Dictionary)
	else:
		_front.setup(maxi(_statistical_target, 1))
	_back = _front.duplicate_full()
	_pending_rows.clear()
	var rows: Variant = state.get("households", [])
	if rows is Array:
		_households.load_rows(rows as Array)
	else:
		_households.clear()
	for index in _front.high_water:
		if _front.alive[index] != 0:
			Ids.observe(StringName(_front.id[index]))
	_tick_count = maxi(int(state.get("tick_count", 0)), 0)
	_ticks_since_step = 0
	_demand_pass_count = maxi(int(state.get("demand_pass_count", 0)), 0)
	_last_demand_total_hours = -1
	_parcels_dirty = true
	agents_changed.emit()
	return OK
