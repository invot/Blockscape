class_name ScenarioObjectiveTracker
extends RefCounted
## Objective progress and completion for one scenario run. Pure logic: the service
## feeds it an observation per objective and the game-day index, it answers with the
## rows that changed. No tree, no signals, no money: the service owns the bus and the
## modal cue (skills/08 §4: test the state machine, not the pixels).
##
## Rules:
##  - Cumulative kinds (a budget or count with no hold) complete when the predicate
##    first holds and stay complete; their displayed progress never goes backwards.
##  - A hold (`required_days` > 0, on a metric or a budget) counts one game-day each
##    time the day rolls over while the predicate holds. A failed hour resets the
##    streak, so completion is never claimed on an average that was good earlier
##    today. The displayed progress keeps its best value: a truthful streak, a
##    monotone meter.
##  - "No data" is not a value: a missing observation (NAN, or no entry at all) fails
##    every predicate and freezes the meter. An AT_MOST threshold such as noise <= 65
##    must never complete just because the metrics service is absent.
##  - A preserve objective is a guard. It completes only when every other objective
##    is complete and the parcel is still unchanged at that evaluation, so it cannot
##    fire on turn one just because nobody has touched the lot yet.
##  - Completion is sticky everywhere: a completed objective never reopens, and its
##    row keeps 100% even when a preserve guard's lot changes afterwards. Undo of the
##    parcels that met it does not roll the district goal backwards.

const PROGRESS_EPSILON := 0.0005

var _objectives: Array[ScenarioObjective] = []
var _progress: Dictionary = {} ## StringName -> float 0..1
var _completed: Dictionary = {} ## StringName -> bool
var _days_held: Dictionary = {} ## StringName -> int, current streak
var _known: Dictionary = {} ## StringName -> bool, the last observation was a real number
var _last_day := 0
var _seen_day := false


func setup(objectives: Array[ScenarioObjective]) -> void:
	_objectives.clear()
	_progress.clear()
	_completed.clear()
	_days_held.clear()
	for objective in objectives:
		if objective == null or objective.id == &"":
			continue
		_objectives.append(objective)
		_progress[objective.id] = 0.0
		_completed[objective.id] = false
		_days_held[objective.id] = 0
		_known[objective.id] = false
	_last_day = 0
	_seen_day = false


## Feed one observation per objective (id -> value), plus the game-day index. A
## missing or non-finite value is "no data": it fails the predicate and holds progress.
## Returns the rows whose progress or completion changed, in definition order.
func evaluate(values: Dictionary, day_index: int) -> Array[Dictionary]:
	var changed: Array[Dictionary] = []
	if _objectives.is_empty():
		return changed
	var before_progress := _progress.duplicate()
	var before_completed := _completed.duplicate()

	var new_day := false
	if not _seen_day:
		_seen_day = true
		_last_day = day_index
	elif day_index > _last_day:
		new_day = true
		_last_day = day_index

	# Streaks first, so a day rollover and a value change in the same call agree.
	# A hold needs a real measurement: no data is not a good day.
	for objective in _objectives:
		if not _is_hold(objective):
			continue
		var value := _observed(values, objective.id)
		if not objective.predicate_met(value) or _is_waiting(objective):
			_days_held[objective.id] = 0
		elif new_day:
			_days_held[objective.id] = int(_days_held[objective.id]) + 1

	for objective in _objectives:
		if objective.kind == ScenarioObjective.Kind.PRESERVE:
			continue
		var id := objective.id
		var value := _observed(values, id)
		var met := objective.predicate_met(value) and not _is_waiting(objective)
		var progress := float(_progress.get(id, 0.0))
		var complete := bool(_completed.get(id, false))
		_known[id] = is_finite(value)
		if _is_hold(objective):
			var held := int(_days_held.get(id, 0))
			progress = maxf(
				progress, clampf(float(held) / float(objective.required_days), 0.0, 1.0)
			)
			complete = complete or (held >= objective.required_days and met)
		elif objective.kind == ScenarioObjective.Kind.METRIC:
			# A zero-day metric objective is a plain threshold, never met by no data.
			progress = maxf(progress, 1.0 if met else 0.0)
			complete = complete or met
		else:
			# Cumulative budget or count. A missing value holds the meter where it is.
			if is_finite(value) and not _is_waiting(objective):
				progress = maxf(progress, clampf(objective.ratio(value), 0.0, 1.0))
			complete = complete or met
		_progress[id] = progress
		_completed[id] = complete

	var others_done := true
	for objective in _objectives:
		if objective.kind == ScenarioObjective.Kind.PRESERVE:
			continue
		if not bool(_completed.get(objective.id, false)):
			others_done = false
			break
	for objective in _objectives:
		if objective.kind != ScenarioObjective.Kind.PRESERVE:
			continue
		var id := objective.id
		var preserved := objective.predicate_met(_observed(values, id))
		var was_complete := bool(_completed.get(id, false))
		# Completion is sticky, so the meter must be too: a done guard whose lot is
		# rezoned afterwards still reads 100% (B4).
		_progress[id] = 1.0 if (preserved or was_complete) else 0.0
		_completed[id] = was_complete or (preserved and others_done)
		_known[id] = true

	for objective in _objectives:
		var id := objective.id
		var progress_now := float(_progress.get(id, 0.0))
		var complete_now := bool(_completed.get(id, false))
		var moved := absf(progress_now - float(before_progress.get(id, 0.0))) > PROGRESS_EPSILON
		if moved or complete_now != bool(before_completed.get(id, false)):
			changed.append({"id": id, "progress": progress_now, "completed": complete_now})
	return changed


## True while the objective this one comes after is still open.
func _is_waiting(objective: ScenarioObjective) -> bool:
	return objective.after_id != &"" and not bool(_completed.get(objective.after_id, false))


## A hold is a metric or budget objective that must stay good for N game-days.
func _is_hold(objective: ScenarioObjective) -> bool:
	return (
		objective.required_days > 0
		and (
			objective.kind == ScenarioObjective.Kind.METRIC
			or objective.kind == ScenarioObjective.Kind.BUDGET
		)
	)


## NAN when the service had nothing to measure, so no predicate can meet it.
func _observed(values: Dictionary, objective_id: StringName) -> float:
	if not values.has(objective_id):
		return NAN
	return float(values[objective_id])


func progress_of(objective_id: StringName) -> float:
	return float(_progress.get(objective_id, 0.0))


func is_complete(objective_id: StringName) -> bool:
	return bool(_completed.get(objective_id, false))


func completed_count() -> int:
	var count := 0
	for objective in _objectives:
		if bool(_completed.get(objective.id, false)):
			count += 1
	return count


func objective_count() -> int:
	return _objectives.size()


## A scenario with zero objectives (a stub, or sandbox) is never complete: there is
## nothing to finish.
func all_complete() -> bool:
	if _objectives.is_empty():
		return false
	for objective in _objectives:
		if not bool(_completed.get(objective.id, false)):
			return false
	return true


func days_held(objective_id: StringName) -> int:
	return int(_days_held.get(objective_id, 0))


## True when the last evaluation had a real number for this objective.
func has_data(objective_id: StringName) -> bool:
	return bool(_known.get(objective_id, false))


func get_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for objective in _objectives:
		rows.append({
			"id": objective.id,
			"label": objective.label,
			"kind": int(objective.kind),
			"progress": float(_progress.get(objective.id, 0.0)),
			"completed": bool(_completed.get(objective.id, false)),
			"known": bool(_known.get(objective.id, false)),
		})
	return rows


# --- save contract §5b ------------------------------------------------------
# Primitives only: String keys, floats, booleans, ints. No Objective resources, so a
# save survives a content-file edit that renames a label.

func save_state() -> Dictionary:
	var progress: Dictionary = {}
	var completed: Dictionary = {}
	var days: Dictionary = {}
	for objective in _objectives:
		var key := String(objective.id)
		progress[key] = float(_progress.get(objective.id, 0.0))
		completed[key] = bool(_completed.get(objective.id, false))
		days[key] = int(_days_held.get(objective.id, 0))
	return {
		"progress": progress,
		"completed": completed,
		"days_held": days,
		"last_day": _last_day,
		"seen_day": _seen_day,
	}


## Tolerant of missing and unknown keys (contract §5b). An older save missing a
## field leaves that field at its starting value; an unknown objective id is ignored.
func load_state(state: Dictionary) -> Error:
	var progress: Variant = state.get("progress", {})
	var completed: Variant = state.get("completed", {})
	var days: Variant = state.get("days_held", {})
	_last_day = maxi(0, int(state.get("last_day", 0)))
	_seen_day = bool(state.get("seen_day", false))
	for objective in _objectives:
		var key := String(objective.id)
		if progress is Dictionary and (progress as Dictionary).has(key):
			_progress[objective.id] = clampf(float((progress as Dictionary)[key]), 0.0, 1.0)
		if completed is Dictionary and (completed as Dictionary).has(key):
			_completed[objective.id] = bool((completed as Dictionary)[key])
		if days is Dictionary and (days as Dictionary).has(key):
			_days_held[objective.id] = maxi(0, int((days as Dictionary)[key]))
	return OK
