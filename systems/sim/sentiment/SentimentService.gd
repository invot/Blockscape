class_name SentimentService
extends Node
## The subjective layer (lane S3, P4.3). Reads the live `AgentTable` through
## `SimService` (CR-035's system-to-system seam), samples the civic fields, scores
## each citizen with `SentimentScorer`, writes the score back through
## `SimService.set_agent_sentiment()` and keeps the top-2 causes per agent for the
## Citizen Card.
##
## Cadence, per skills/06 §5 and §7:
##   - one tenth of the index space per 20 Hz sim tick, so a change is scored
##     within 10 ticks (0.5 s) and no tick pays for the whole city;
##   - every input is read where the citizen lives: noise and pollution at the home
##     parcel (not the current plan position), so the card is about the home and a
##     walk across the district does not dirty the score (P4.3 check A5);
##   - a citizen is rescored only when its state, route node, home or work
##     changes (or its slot is recycled), never on a timer;
##   - parcel rollups (mean + count) are published at 1 Hz, one pass over the table,
##     never per draw call, and an emptied lot clears once with (0.0, 0).
##
## Every source degrades: a missing `MetricsService`, `UtilityService`,
## `MobilityService` or parcel manager yields the curve's neutral input, so a
## district without that lane still scores instead of crashing (contract §1). The
## canopy has no source at all yet, so it reports neutral unless a caller installs
## one through `set_canopy_provider()`.

const SERVICE_KEY := &"sentiment"
const SAVE_VERSION := 1
## 1/10 of the index space per sim tick: a full sweep every 10 ticks (0.5 s).
const SWEEP_STRIDE := 10
## 20 Hz sim ticks per 1 Hz rollup.
const TICKS_PER_ROLLUP := 20
## Follow-cam re-frame rate: every 5 ticks (4 Hz). The camera damps the rest.
const FOLLOW_TICKS := 5
## Cause slots are bytes into SentimentCurves.CAUSE_IDS; 255 is "none".
const NO_CAUSE := 255
const NO_PARCEL := -1
## Frame radius handed to the camera for one citizen.
const FOLLOW_RADIUS_M := 18.0
## Walking pace used to turn a route length into commute minutes (skills/06 §4).
const WALK_M_PER_MIN := 80.0
## A district with lots but no shop at all is a long trip, not a neutral one.
const NO_SHOP_DISTANCE_M := 1200.0
const METRICS_KEY := &"metrics"
const UTILITIES_KEY := &"utilities"
const MOBILITY_KEY := &"mobility"
const PARCELS_KEY := &"parcels"
const SIM_KEY := &"sim"
const UTILITY_SERVICES := [&"power", &"water", &"sewage"]

# --- per-agent columns, index-stable like AgentTable ------------------------
var _capacity := 0
var _cause_a: PackedByteArray = PackedByteArray()
var _cause_b: PackedByteArray = PackedByteArray()
var _delta_a: PackedInt32Array = PackedInt32Array()
var _delta_b: PackedInt32Array = PackedInt32Array()
var _scored: PackedByteArray = PackedByteArray()
var _last_id: PackedStringArray = PackedStringArray()
var _last_state: PackedByteArray = PackedByteArray()
var _last_route_node: PackedInt32Array = PackedInt32Array()
var _last_home: PackedInt32Array = PackedInt32Array()
var _last_work: PackedInt32Array = PackedInt32Array()

## Agent id -> index, so a card or an action can address a citizen by its stable id
## (contract §7) without an O(n) scan on every frame.
var _index_by_id: Dictionary = {} ## String -> int

# --- parcel snapshot (ids are what UtilityService keys on) ------------------
var _parcel_ids: PackedStringArray = PackedStringArray()
var _parcel_centroids: PackedVector2Array = PackedVector2Array()
var _parcel_commercial: PackedByteArray = PackedByteArray()
var _parcels_dirty := true

# --- rollups ----------------------------------------------------------------
var _rollup_mean: PackedFloat32Array = PackedFloat32Array()
var _rollup_count: PackedInt32Array = PackedInt32Array()
## 1 = this parcel's current mean was published, so an emptied lot can clear it
## exactly once (P4.3 check A3). Parcel indices are positional: a rebuild resets it.
var _rollup_published: PackedByteArray = PackedByteArray()

# --- cadence and test observability ----------------------------------------
var _ticks := 0
var _rollup_ticks := 0
var _follow_ticks := 0
var _recompute_count := 0
var _last_sweep_visits := 0

# --- follow cam -------------------------------------------------------------
var _followed_id: StringName = &""
var _follow_index := -1
var _camera_override: Object = null
var _canopy_provider: Callable = Callable()


func _ready() -> void:
	ServiceLocator.register(SERVICE_KEY, self)
	SaveService.register_provider(SERVICE_KEY, self)
	if not EventBus.sim_tick.is_connected(_on_sim_tick):
		EventBus.sim_tick.connect(_on_sim_tick)
	if not EventBus.parcel_changed.is_connected(_on_parcel_changed):
		EventBus.parcel_changed.connect(_on_parcel_changed)
	if not EventBus.parcel_removed.is_connected(_on_parcel_changed):
		EventBus.parcel_removed.connect(_on_parcel_changed)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)


func _exit_tree() -> void:
	stop_follow()
	_forget(EventBus.sim_tick, _on_sim_tick)
	_forget(EventBus.parcel_changed, _on_parcel_changed)
	_forget(EventBus.parcel_removed, _on_parcel_changed)
	_forget(EventBus.action_requested, _on_action_requested)
	ServiceLocator.unregister(SERVICE_KEY, self)
	SaveService.unregister_provider(SERVICE_KEY, self)


func _forget(source: Signal, target: Callable) -> void:
	if source.is_connected(target):
		source.disconnect(target)


func _on_parcel_changed(_parcel_id: StringName) -> void:
	_parcels_dirty = true
	# Parcel indices are positional: an erase shifts every later lot, so a cached
	# grocery, utility or commute input can belong to another place until the next
	# score. A parcel edit is rare; rescoring the city over ten ticks is cheap.
	mark_all_dirty()


# --- the 20 Hz path ---------------------------------------------------------

func _on_sim_tick(_tick: int) -> void:
	advance_tick()


## One full beat: the 1/10 sweep, the 1 Hz rollup and the follow re-frame. Public
## so a test can drive the exact sequence without GameClock.
func advance_tick() -> void:
	_ticks += 1
	sweep()
	_rollup_ticks += 1
	if _rollup_ticks >= TICKS_PER_ROLLUP:
		_rollup_ticks = 0
		publish_rollups()
	_advance_follow()


## Visit every agent whose index falls in this tick's tenth and score the ones
## whose state, route node, home or work changed. Returns how many were scored.
func sweep() -> int:
	var sim := _sim_service()
	if sim == null:
		return 0
	var table := sim.get_table()
	if table == null or table.capacity <= 0:
		return 0
	_ensure_columns(table.capacity)
	if _parcels_dirty:
		_refresh_parcels()

	var lane := _ticks % SWEEP_STRIDE
	var visits := 0
	var scored := 0
	for index in table.high_water:
		if index % SWEEP_STRIDE != lane:
			continue
		visits += 1
		if table.alive[index] == 0:
			continue
		var agent_id := table.id[index]
		if _is_dirty(index, table, agent_id):
			_score_agent(sim, table, index, agent_id)
			scored += 1
			_recompute_count += 1
			# Only a scored agent caches its index; index_of_agent() scans when the
			# map misses, so a card never waits for the next sweep.
			if int(_index_by_id.get(agent_id, -1)) != index:
				_index_by_id[agent_id] = index
	_last_sweep_visits = visits
	return scored


## Force the next visit to rescore every citizen. A metric-field or utility change
## has no per-agent signal, so its owner calls this.
func mark_all_dirty() -> void:
	_scored.fill(0)


func _is_dirty(index: int, table: AgentTable, agent_id: String) -> bool:
	if _scored[index] == 0:
		return true
	if _last_id[index] != agent_id:
		return true
	if _last_state[index] != table.state[index]:
		return true
	if _last_route_node[index] != table.route_node[index]:
		return true
	if _last_home[index] != table.home_parcel[index]:
		return true
	if _last_work[index] != table.work_parcel[index]:
		return true
	return false


func _score_agent(
	sim: SimService, table: AgentTable, index: int, agent_id: String
) -> void:
	var traits := AgentProfile.traits_for_seed(int(table.rng_state[index]))
	var position := Vector2(table.plan_x[index], table.plan_z[index])
	var home := int(table.home_parcel[index])
	var home_point := _parcel_centroid(home, position)
	var work := int(table.work_parcel[index])

	# Sample at the home parcel, not at the current plan position (A5): the card
	# reads as "where I live", and a citizen who walks onto an arterial must not
	# change the opinion of the place it lives in. A citizen with no home parcel
	# falls back to its position in `_parcel_centroid()`, the only place left.
	var noise := SentimentCurves.neutral_input(SentimentCurves.NOISE_DB)
	var pollution := SentimentCurves.neutral_input(SentimentCurves.POLLUTION_AQI)
	var metrics := ServiceLocator.get_service(METRICS_KEY)
	if metrics != null:
		if metrics.has_method("sample_noise"):
			noise = float(metrics.call("sample_noise", home_point))
		if metrics.has_method("sample_pollution"):
			pollution = float(metrics.call("sample_pollution", home_point))

	var result := SentimentScorer.score(
		noise,
		_grocery_distance(home),
		_canopy_pct(home_point),
		_commute_minutes(home, work, home_point),
		_utility_reliability(home),
		pollution,
		traits
	)

	sim.set_agent_sentiment(index, int(result["score"]))
	_write_causes(index, result["causes"])

	_scored[index] = 1
	_last_id[index] = agent_id
	_last_state[index] = table.state[index]
	_last_route_node[index] = table.route_node[index]
	_last_home[index] = table.home_parcel[index]
	_last_work[index] = table.work_parcel[index]


func _write_causes(index: int, raw_causes: Variant) -> void:
	_cause_a[index] = NO_CAUSE
	_cause_b[index] = NO_CAUSE
	_delta_a[index] = 0
	_delta_b[index] = 0
	if not (raw_causes is Array):
		return
	var causes: Array = raw_causes
	if causes.is_empty():
		return
	_cause_a[index] = _cause_byte(causes[0])
	_delta_a[index] = int(_cause_delta(causes[0]))
	if causes.size() > 1:
		_cause_b[index] = _cause_byte(causes[1])
		_delta_b[index] = int(_cause_delta(causes[1]))


func _cause_byte(raw: Variant) -> int:
	if not (raw is Dictionary):
		return NO_CAUSE
	var cause: Dictionary = raw
	var index := SentimentCurves.CAUSE_IDS.find(
		StringName(str(cause.get("cause", "")))
	)
	if index < 0:
		return NO_CAUSE
	return index


func _cause_delta(raw: Variant) -> int:
	if not (raw is Dictionary):
		return 0
	var cause: Dictionary = raw
	return int(cause.get("delta", 0))


# --- sources ----------------------------------------------------------------

func _parcel_centroid(parcel_index: int, fallback: Vector2) -> Vector2:
	if parcel_index < 0 or parcel_index >= _parcel_centroids.size():
		return fallback
	return _parcel_centroids[parcel_index]


## Distance from home to the nearest commercial lot, i.e. the nearest errand. A
## POI layer does not exist yet, so a zone is the documented proxy.
func _grocery_distance(home_parcel: int) -> float:
	if _parcel_centroids.is_empty():
		return SentimentCurves.neutral_input(SentimentCurves.GROCERY_M)
	if home_parcel < 0 or home_parcel >= _parcel_centroids.size():
		return SentimentCurves.neutral_input(SentimentCurves.GROCERY_M)
	var origin: Vector2 = _parcel_centroids[home_parcel]
	var best := INF
	for index in _parcel_centroids.size():
		if _parcel_commercial[index] == 0:
			continue
		var distance := origin.distance_to(_parcel_centroids[index])
		if distance < best:
			best = distance
	if best == INF:
		return NO_SHOP_DISTANCE_M
	return best


## No canopy/vegetation field exists in the Wave 3 metrics, so the documented stub
## is a neutral 25 %. A later wave installs a real provider.
func _canopy_pct(home_point: Vector2) -> float:
	if not _canopy_provider.is_valid():
		return SentimentCurves.neutral_input(SentimentCurves.CANOPY_PCT)
	return clampf(float(_canopy_provider.call(home_point)), 0.0, 100.0)


func _commute_minutes(home: int, work: int, home_point: Vector2) -> float:
	if work == NO_PARCEL or work == home or _parcel_centroids.is_empty():
		return SentimentCurves.neutral_input(SentimentCurves.COMMUTE_DELAY_MIN)
	if work < 0 or work >= _parcel_centroids.size():
		return SentimentCurves.neutral_input(SentimentCurves.COMMUTE_DELAY_MIN)
	var work_point: Vector2 = _parcel_centroids[work]
	return _route_length(home_point, work_point) / WALK_M_PER_MIN


## Sidewalk length when lane V is present, the straight line when it is not. Either
## answer is metres, so the curve never sees a null.
func _route_length(from_xz: Vector2, to_xz: Vector2) -> float:
	var mobility := ServiceLocator.get_service(MOBILITY_KEY)
	if mobility != null and mobility.has_method("get_route_length"):
		var length := float(mobility.call("get_route_length", from_xz, to_xz))
		if length > 0.0:
			return length
	return from_xz.distance_to(to_xz)


## Fraction of the three grids that reach the home lot. No utility service means
## the neutral input: a missing lane must not read as a power cut.
func _utility_reliability(home: int) -> float:
	var neutral := SentimentCurves.neutral_input(SentimentCurves.UTILITY_RELIABILITY)
	var utilities := ServiceLocator.get_service(UTILITIES_KEY)
	if utilities == null or not utilities.has_method("is_served"):
		return neutral
	if home < 0 or home >= _parcel_ids.size():
		return neutral
	var parcel_id := StringName(_parcel_ids[home])
	if parcel_id == &"":
		return neutral
	var served := 0
	for service in UTILITY_SERVICES:
		if bool(utilities.call("is_served", parcel_id, service)):
			served += 1
	return float(served) / float(UTILITY_SERVICES.size())


func _refresh_parcels() -> void:
	# Indices are positional: after a rebuild a published flag could name another
	# lot, so the next publish clears a lot that is empty instead of trusting it.
	_rollup_published.clear()
	_parcel_ids.clear()
	_parcel_centroids.clear()
	_parcel_commercial.clear()
	var parcels := ServiceLocator.get_service(PARCELS_KEY)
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
				var zone := int(parcel.get("zone"))
				_parcel_ids.append(str(parcel.get("id")))
				_parcel_centroids.append(centroid)
				_parcel_commercial.append(
					1 if zone == ZoneParcel.Zone.COMMERCIAL else 0
				)
	_parcels_dirty = false


# --- causes (read side, contract §7) ---------------------------------------

## The top-2 causes for an agent index, strongest first. Empty for a tombstone,
## and empty for a recycled slot that has not been scored yet: a chip scored for
## the previous occupant is that person's opinion, not this one's (A2). A chip the
## same citizen already earned stays readable until a rescore replaces it.
func get_causes(agent_index: int) -> Array[Dictionary]:
	var sim := _sim_service()
	if sim == null or not sim.has_agent(agent_index):
		return []
	if agent_index < 0 or agent_index >= _cause_a.size():
		return []
	var table := sim.get_table()
	if table == null or agent_index >= table.id.size():
		return []
	# Identity only: `_scored` means "needs a rescore", so a dirty mark (a parcel
	# edit) must not blank a chip the card can still read while the clock is paused.
	if _last_id[agent_index] != table.id[agent_index]:
		return []
	var out: Array[Dictionary] = []
	_append_cause(out, _cause_a[agent_index], _delta_a[agent_index])
	_append_cause(out, _cause_b[agent_index], _delta_b[agent_index])
	return out


## The same, addressed by the stable StringName id (contract §7: a card survives a
## reload, an index is an implementation detail).
func get_causes_for_agent(agent_id: StringName) -> Array[Dictionary]:
	return get_causes(index_of_agent(agent_id))


## The score the service last wrote into the table, or 50 for an unknown citizen.
func get_score(agent_index: int) -> int:
	var sim := _sim_service()
	if sim == null or not sim.has_agent(agent_index):
		return SentimentScorer.neutral_score()
	var table := sim.get_table()
	if table == null:
		return SentimentScorer.neutral_score()
	return int(table.sentiment[agent_index])


func get_citizen_name(agent_id: StringName) -> String:
	var index := index_of_agent(agent_id)
	if index < 0:
		return ""
	var sim := _sim_service()
	if sim == null:
		return ""
	var table := sim.get_table()
	if table == null:
		return ""
	return SentimentCurves.display_name_for_seed(int(table.rng_state[index]))


## Index for a stable id, or -1. The table is the authority: a recycled slot whose
## id changed is not the same citizen.
func index_of_agent(agent_id: StringName) -> int:
	if agent_id == &"":
		return -1
	var sim := _sim_service()
	if sim == null:
		return -1
	var key := String(agent_id)
	var cached := int(_index_by_id.get(key, -1))
	var table := sim.get_table()
	if table == null:
		return -1
	if cached >= 0:
		if table.is_alive(cached) and StringName(table.id[cached]) == agent_id:
			return cached
		_index_by_id.erase(key)
	for index in table.high_water:
		if table.alive[index] == 0 or StringName(table.id[index]) != agent_id:
			continue
		_index_by_id[key] = index
		return index
	return -1


func _append_cause(out: Array[Dictionary], cause_byte: int, delta: int) -> void:
	if cause_byte == NO_CAUSE or cause_byte >= SentimentCurves.CAUSE_IDS.size():
		return
	if delta == 0:
		return
	var cause: StringName = SentimentCurves.CAUSE_IDS[cause_byte]
	# Same rule as the scorer's chips: praise copy for a positive delta (A1).
	out.append({
		"cause": cause,
		"delta": delta,
		"label": SentimentCurves.cause_label(cause, delta),
		"tone": SentimentScorer.TONE_GOOD if delta > 0 else SentimentScorer.TONE_BAD,
	})


# --- parcel rollups ---------------------------------------------------------

## One pass over the table, then one `set_sentiment()` per inhabited parcel. The
## draw path never averages agents (skills/06 §5).
func publish_rollups() -> void:
	var sim := _sim_service()
	if sim == null:
		return
	var table := sim.get_table()
	if table == null or _parcel_ids.is_empty():
		return
	var parcel_count := _parcel_ids.size()
	var totals := PackedInt32Array()
	var counts := PackedInt32Array()
	totals.resize(parcel_count)
	counts.resize(parcel_count)
	for index in table.high_water:
		if table.alive[index] == 0:
			continue
		var home := int(table.home_parcel[index])
		if home >= 0 and home < parcel_count:
			totals[home] += int(table.sentiment[index])
			counts[home] += 1

	_rollup_mean.resize(parcel_count)
	_rollup_mean.fill(0.0)
	_rollup_count.resize(parcel_count)
	_rollup_count.fill(0)

	var metrics := ServiceLocator.get_service(METRICS_KEY)
	var can_publish := metrics != null and metrics.has_method("set_sentiment")
	if _rollup_published.size() != parcel_count:
		_rollup_published.resize(parcel_count)
		_rollup_published.fill(0)
	for parcel in parcel_count:
		if counts[parcel] <= 0:
			# A lot that was published and is now empty must clear its published
			# rollup once (A3, CR-038): the metrics meter otherwise keeps
			# residents who moved out. `get_parcel_rollup()` already answers zero.
			if can_publish and _rollup_published[parcel] != 0:
				_rollup_published[parcel] = 0
				metrics.call("set_sentiment", parcel, 0.0, 0)
			continue
		var mean := float(totals[parcel]) / float(counts[parcel])
		_rollup_mean[parcel] = mean
		_rollup_count[parcel] = counts[parcel]
		if can_publish:
			_rollup_published[parcel] = 1
			metrics.call("set_sentiment", parcel, mean, int(counts[parcel]))


## The last published rollup for a parcel, `{mean, count}`. count 0 means nobody
## lives there, never an error.
func get_parcel_rollup(parcel_index: int) -> Dictionary:
	if parcel_index < 0 or parcel_index >= _rollup_count.size():
		return {"mean": 0.0, "count": 0}
	return {
		"mean": float(_rollup_mean[parcel_index]),
		"count": int(_rollup_count[parcel_index]),
	}


# --- follow cam -------------------------------------------------------------

func _on_action_requested(action_id: StringName, target: Object) -> void:
	match action_id:
		&"follow", &"follow_cam":
			var agent_id := _agent_id_of(target)
			if agent_id != &"":
				start_follow(agent_id)
		&"follow_stop":
			stop_follow()


## Frame one citizen and keep re-framing while it moves. False when the id is not
## a live citizen, so a stale card can answer honestly.
func start_follow(agent_id: StringName) -> bool:
	var index := index_of_agent(agent_id)
	if index < 0:
		return false
	_followed_id = agent_id
	_follow_index = index
	_follow_ticks = 0
	_frame_follow()
	return true


func stop_follow() -> void:
	if _followed_id == &"":
		return
	_followed_id = &""
	_follow_index = -1


func is_following() -> bool:
	return _followed_id != &""


func get_followed_id() -> StringName:
	return _followed_id


## Camera seam for tests: a fake with `frame_position(Vector3, float)`. Null means
## "ask the world viewport", which is what the game does.
func set_camera_override(camera: Object) -> void:
	_camera_override = camera


## Canopy seam: a Callable `(Vector2) -> float` returning 0..100. Absent reports
## the neutral input (no vegetation field exists in Wave 4).
func set_canopy_provider(provider: Callable) -> void:
	_canopy_provider = provider


func _advance_follow() -> void:
	if _followed_id == &"":
		return
	_follow_ticks += 1
	if _follow_ticks < FOLLOW_TICKS:
		return
	_follow_ticks = 0
	var index := index_of_agent(_followed_id)
	if index < 0:
		stop_follow()
		return
	_follow_index = index
	_frame_follow()


func _frame_follow() -> bool:
	var sim := _sim_service()
	if sim == null:
		return false
	var table := sim.get_table()
	if table == null or not table.is_alive(_follow_index):
		return false
	var camera := get_camera()
	if camera == null or not camera.has_method("frame_position"):
		return false
	var point := table.get_plan_position(_follow_index)
	camera.call("frame_position", Vector3(point.x, 0.0, point.y), FOLLOW_RADIUS_M)
	return true


## The camera the follow uses: the test override, else the active camera of the
## world SubViewport this root lives in (contract §10). Duck-typed, so the systems
## layer never imports lane I's class.
func get_camera() -> Object:
	if _camera_override != null and is_instance_valid(_camera_override):
		return _camera_override
	if not is_inside_tree():
		return null
	var viewport := get_viewport()
	if viewport == null:
		return null
	return viewport.get_camera_3d()


func _agent_id_of(target: Object) -> StringName:
	if target == null or not is_instance_valid(target):
		return &""
	if target.has_method("get_agent_id"):
		return StringName(str(target.call("get_agent_id")))
	var sim := _sim_service()
	if sim == null or not target.has_method("get_agent_index"):
		return &""
	var table := sim.get_table()
	if table == null:
		return &""
	var index := int(target.call("get_agent_index"))
	if not table.is_alive(index):
		return &""
	return StringName(table.id[index])


# --- internals --------------------------------------------------------------

func _sim_service() -> SimService:
	return ServiceLocator.get_service(SIM_KEY) as SimService


func get_recompute_count() -> int:
	return _recompute_count


func get_last_sweep_visits() -> int:
	return _last_sweep_visits


func _ensure_columns(capacity: int) -> void:
	if capacity <= 0:
		return
	if capacity == _capacity and _cause_a.size() == capacity:
		return
	var old := _cause_a.size()
	_capacity = capacity
	_cause_a.resize(capacity)
	_cause_b.resize(capacity)
	_delta_a.resize(capacity)
	_delta_b.resize(capacity)
	_scored.resize(capacity)
	_last_id.resize(capacity)
	_last_state.resize(capacity)
	_last_route_node.resize(capacity)
	_last_home.resize(capacity)
	_last_work.resize(capacity)
	for index in range(old, capacity):
		_cause_a[index] = NO_CAUSE
		_cause_b[index] = NO_CAUSE
		_delta_a[index] = 0
		_delta_b[index] = 0
		_scored[index] = 0
		_last_id[index] = ""
		_last_state[index] = 0
		_last_route_node[index] = NO_PARCEL
		_last_home[index] = NO_PARCEL
		_last_work[index] = NO_PARCEL


# --- save contract §5b ------------------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	return {
		"capacity": _capacity,
		"cause_a": _cause_a.duplicate(),
		"cause_b": _cause_b.duplicate(),
		"delta_a": _delta_a.duplicate(),
		"delta_b": _delta_b.duplicate(),
		# The ids the cached causes belong to (A2). Without them a load cannot tell
		# a restored opinion from a recycled slot's stale one.
		"last_id": _last_id.duplicate(),
	}


## An absent save section means "this system was empty" (contract §5b): drop the
## cached opinions instead of showing the previous district's chips.
func _clear_columns() -> void:
	if _capacity <= 0:
		return
	_cause_a.fill(NO_CAUSE)
	_cause_b.fill(NO_CAUSE)
	_delta_a.fill(0)
	_delta_b.fill(0)
	_scored.fill(0)
	_last_id.fill("")


## Missing keys keep their defaults (contract §5b: an older save must load). The
## state/last_* columns are a cache and are rebuilt by the first sweep; only the id
## the cached causes belong to is saved, so a restored chip can be trusted (A2).
func load_state(state: Dictionary) -> Error:
	if state.is_empty():
		_clear_columns()
		return OK
	var capacity := int(state.get("capacity", 0))
	if capacity <= 0:
		return OK
	_ensure_columns(capacity)
	var raw: Variant = state.get("cause_a")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		_cause_a = (raw as PackedByteArray).duplicate()
	raw = state.get("cause_b")
	if raw is PackedByteArray and (raw as PackedByteArray).size() == capacity:
		_cause_b = (raw as PackedByteArray).duplicate()
	raw = state.get("delta_a")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		_delta_a = (raw as PackedInt32Array).duplicate()
	raw = state.get("delta_b")
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == capacity:
		_delta_b = (raw as PackedInt32Array).duplicate()
	# Without a saved id (an older section) nothing proves the causes belong to the
	# live citizens, so `get_causes()` answers empty until a score binds the id.
	_last_id.fill("")
	raw = state.get("last_id")
	if raw is PackedStringArray and (raw as PackedStringArray).size() == capacity:
		_last_id = (raw as PackedStringArray).duplicate()
	_scored.fill(0)
	return OK
