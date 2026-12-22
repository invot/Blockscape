class_name PreviewPipeline
extends RefCounted
## CP2.2 - the live preview's threaded driver (DESIGN.md §7, §10).
##
## `submit(snapshot)` stamps a fresh revision and remembers the latest snapshot; the next
## main-thread frame starts at most one `WorkerThreadPool` job (bursts coalesce). A finished
## job whose revision is no longer the latest is **discarded**, so a fast drag never paints an
## older plan over a newer one. The accepted result is delivered on the main thread through
## `call_deferred`, and `get_latest()` always holds the accepted result.
##
## `evaluate_now(snapshot)` is the synchronous path: the session's first paint, the commit's
## dry run and the tests use it. Both paths call `PlanEvaluator.evaluate()`, so their results
## are identical for identical input (minus the revision stamp).
##
## Tests drive `poll()` directly instead of waiting for a frame; production connects to
## `SceneTree.process_frame` in `_init()` and disconnects on predelete.
##
## CP5.3 hardening: exactly `MAX_CONCURRENT_JOBS` (one) planner job runs at a time, a
## superseded job is cancelled cooperatively between stages through `PlanJob`, and
## `preview_drag()` gives the drag fast path - a synchronous pass that reuses every
## unchanged block, while the same snapshot goes to the worker for the authoritative one.

signal result_ready(revision: int, result: Dictionary)

## One planner job at a time: the work is memory-heavy and the newest snapshot is the only
## one worth computing, so a queue would only add latency and peak memory.
const MAX_CONCURRENT_JOBS := 1

var _tree: SceneTree = null
var _latest: Dictionary = {}
var _latest_revision := 0
var _requested_snapshot: Dictionary = {}
var _requested_revision := 0
var _previous: Dictionary = {}
var _task_id := -1
var _task_revision := 0
var _task_snapshot: Dictionary = {}
var _task_previous: Dictionary = {}
## 4.8-beta3 returns 0 from `wait_for_task_completion()` instead of the Callable's value
## (measured in a probe), so the worker writes into this dictionary instead. Dictionaries
## are references: the worker is the only writer, the main thread reads after completion.
var _task_output: Dictionary = {}
var _delivered_revision := -1
var _delivery_log: Array[int] = []
var _jobs_started := 0
var _stale_discarded := 0
var _cancelled_jobs := 0
## Written by the worker (`_work_into`) and read by the main thread (`get_stats`), so the
## pair is guarded: GDScript requires explicit synchronisation for shared mutable memory.
var _stats_mutex := Mutex.new()
var _active_jobs := 0
var _peak_jobs := 0
var _shut_down := false
## The cooperative cancellation token. One per pipeline, shared with the running job.
var _job := PlanJob.new()
## Incremented from `_notification(NOTIFICATION_PREDELETE)`; tests assert the guarded
## predelete path ran without the 4.8-beta3 "base 'null instance'" error.
static var _predelete_count := 0


func _init(tree: SceneTree = null) -> void:
	_tree = tree if tree != null else Engine.get_main_loop() as SceneTree
	if _tree != null:
		_tree.process_frame.connect(_on_process_frame)
	# Resolve CP2.5's modules once, on the main thread, so a worker only reads the cache.
	PlanEvaluator.zone_modules()


## Returns the revision this snapshot was submitted under, or 0 when the snapshot is not
## plain data. The dictionary is deep-copied, so the caller may keep editing its own snapshot
## and the worker never sees an Object or Resource.
func submit(snapshot: Dictionary) -> int:
	var copy := _plain_copy(snapshot)
	if copy.is_empty() and not snapshot.is_empty():
		push_error("PreviewPipeline.submit: snapshot is not plain data; ignored.")
		return 0
	_requested_revision += 1
	copy["revision"] = _requested_revision
	_requested_snapshot = copy
	# Any running pass for an older revision now stops between stages instead of
	# finishing work the preview will discard.
	_job.supersede(_requested_revision)
	return _requested_revision


## Synchronous evaluation. Accepts and returns the result exactly as the threaded path does.
## An explicit caller revision above the pipeline's sequence is adopted, so a later `submit()`
## continues above it and a pending older job is discarded instead of poisoning the sequence.
## A revision below the sequence is evaluated but cannot regress `get_latest()`.
func evaluate_now(snapshot: Dictionary) -> Dictionary:
	var copy := _plain_copy(snapshot)
	if copy.is_empty() and not snapshot.is_empty():
		push_error("PreviewPipeline.evaluate_now: snapshot is not plain data; ignored.")
		return {}
	var revision := int(copy.get("revision", 0))
	if revision <= 0:
		_requested_revision += 1
		revision = _requested_revision
		copy["revision"] = revision
	elif revision > _requested_revision:
		_requested_revision = revision
	var result := PlanEvaluator.evaluate(copy, _previous)
	_accept(revision, result)
	return result


## One frame's work: finish a completed job, or start the latest snapshot. Public so a test
## can step the pipeline without a live frame loop.
func poll() -> void:
	if _shut_down:
		return
	if _task_id >= 0:
		if not WorkerThreadPool.is_task_completed(_task_id):
			return
		WorkerThreadPool.wait_for_task_completion(_task_id)
		var finished_revision := _task_revision
		_task_id = -1
		var outcome: Variant = _task_output.get("result", null)
		_task_output = {}
		if finished_revision != _requested_revision:
			_stale_discarded += 1
			return
		if outcome is Dictionary and bool((outcome as Dictionary).get("cancelled", false)):
			_cancelled_jobs += 1
			_stale_discarded += 1
			return
		if outcome is Dictionary:
			_accept(finished_revision, outcome as Dictionary)
			call_deferred("deliver_pending")
		return
	if _requested_revision <= 0 or _requested_revision == _latest_revision:
		return
	if _requested_revision == _task_revision:
		return
	_task_revision = _requested_revision
	_task_snapshot = _requested_snapshot
	# The worker gets its own copy of the previous result: `_previous` is also `_latest`,
	# which `get_latest()` hands to callers, so sharing it across threads is not safe.
	_task_previous = _previous.duplicate(true)
	if not is_plain(_task_snapshot) or not is_plain(_task_previous):
		push_error("PreviewPipeline: refusing a non-plain worker handoff.")
		_task_revision = 0
		return
	_task_output = {}
	_jobs_started += 1
	_task_id = WorkerThreadPool.add_task(
		_work_into.bind(_task_snapshot, _task_previous, _job, _task_output), true
	)


## Emits `result_ready` once per accepted revision. Called through `call_deferred` by
## `poll()`; tests call it directly to drain the deferred delivery.
func deliver_pending() -> void:
	if _shut_down or _latest.is_empty() or _delivered_revision == _latest_revision:
		return
	# A newer snapshot was submitted after this result was accepted: emitting it would paint
	# an older plan over the newer one. The newer job will deliver its own result.
	if _latest_revision != _requested_revision:
		return
	_delivered_revision = _latest_revision
	_delivery_log.append(_latest_revision)
	result_ready.emit(_latest_revision, _latest)


func get_latest() -> Dictionary:
	return _latest


func get_latest_revision() -> int:
	return _latest_revision


func has_pending() -> bool:
	if _shut_down:
		return false
	return _task_id >= 0 or _requested_revision != _latest_revision


func get_delivery_log() -> Array[int]:
	return _delivery_log.duplicate()


func get_stats() -> Dictionary:
	_stats_mutex.lock()
	var peak := _peak_jobs
	_stats_mutex.unlock()
	return {
		"jobs_started": _jobs_started,
		"stale_discarded": _stale_discarded,
		"cancelled_jobs": _cancelled_jobs,
		"concurrent_peak": peak,
		"max_concurrent": MAX_CONCURRENT_JOBS,
		"requested_revision": _requested_revision,
		"latest_revision": _latest_revision,
	}


## The drag fast path (DESIGN §7, CP5.3): evaluate against the accepted result so only
## the blocks this gesture touched are re-tiled on the calling thread, hand the result
## back for the next paint, and queue the same snapshot for the worker's full pass.
##
## The returned result is NOT accepted: `get_latest()` still holds the previous revision,
## so the worker pass is the authoritative one and a caller cannot mistake a partial frame
## for a delivered result. Result identity is preserved - `PlanEvaluator.evaluate()` with
## `previous` re-tiles only blocks whose geometry hash moved, so the partial pass and the
## full pass produce the same plan.
func preview_drag(snapshot: Dictionary) -> Dictionary:
	var revision := submit(snapshot)
	if revision == 0:
		return {}
	if _latest.is_empty() or _latest_revision == 0:
		# No base to reuse: the full pass is already queued, so return the same shape the
		# threaded path will deliver instead of painting a half-evaluated plan.
		return {}
	var copy := _plain_copy(snapshot)
	if copy.is_empty():
		return {}
	copy["revision"] = revision
	return PlanEvaluator.evaluate(copy, _latest)


func shutdown() -> void:
	if _shut_down:
		return
	_shut_down = true
	if _tree != null and is_instance_valid(_tree) and _tree.process_frame.is_connected(_on_process_frame):
		_tree.process_frame.disconnect(_on_process_frame)
	if _task_id >= 0:
		_job.supersede(_requested_revision + 1)
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	_task_output = {}
	_task_snapshot = {}
	_task_previous = {}


## 4.8-beta3 logs `Invalid access to property or key '_on_process_frame' on a base object
## of type 'null instance'` when a PREDELETE handler touches an instance method reference,
## so this path touches only fields and static APIs. Godot removes the `process_frame`
## connection itself when the object is freed; a pending job is waited on before it dies.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	_predelete_count += 1
	_shut_down = true
	if _task_id >= 0:
		_job.supersede(_requested_revision + 1)
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


static func get_predelete_count() -> int:
	return _predelete_count


## True when `value` is plain data: primitives, vectors/transforms, packed arrays, and
## arrays/dictionaries of those. Objects, Resources and Callables are not plain.
static func is_plain(value: Variant) -> bool:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, \
		TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, \
		TYPE_RECT2, TYPE_RECT2I, TYPE_COLOR, TYPE_PLANE, TYPE_QUATERNION, TYPE_AABB, \
		TYPE_BASIS, TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_PROJECTION, \
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, \
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, \
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			return true
		TYPE_ARRAY:
			for item in (value as Array):
				if not is_plain(item):
					return false
			return true
		TYPE_DICTIONARY:
			var rows: Dictionary = value
			for key in rows.keys():
				if not is_plain(key) or not is_plain(rows[key]):
					return false
			return true
	return false


static func _plain_copy(snapshot: Dictionary) -> Dictionary:
	var copy: Dictionary = snapshot.duplicate(true)
	if not is_plain(copy):
		return {}
	return copy


func _on_process_frame() -> void:
	poll()


func _work_into(
	snapshot: Dictionary, previous: Dictionary, job: PlanJob, out: Dictionary
) -> void:
	_stats_mutex.lock()
	_active_jobs += 1
	_peak_jobs = maxi(_peak_jobs, _active_jobs)
	_stats_mutex.unlock()
	out["result"] = PlanEvaluator.evaluate(snapshot, previous, job)
	_stats_mutex.lock()
	_active_jobs -= 1
	_stats_mutex.unlock()


func _accept(revision: int, result: Dictionary) -> void:
	if revision < _latest_revision:
		return
	_latest_revision = revision
	_latest = result
	_previous = result
