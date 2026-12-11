class_name PlanJob
extends RefCounted
## CP5.3 - the cooperative cancellation token shared by one preview worker pass and the
## main thread that owns the pipeline.
##
## The worker calls `is_stale(revision)` between pipeline stages (after generation, after
## block extraction, after tiling); the main thread calls `supersede(revision)` whenever a
## newer snapshot is submitted. A superseded pass returns a `cancelled` result instead of
## finishing a plan nobody will paint, so a fast drag never queues minutes of work behind
## itself.
##
## Deliberately a plain `RefCounted` with one int: no Resource, no scene tree, no service,
## no autoload. The worker handoff stays object-free apart from this token, which is the
## only cross-thread state `PreviewPipeline` shares.
##
## **Threading (CP5.3 review-fix).** The int is read by the worker and written by the main
## thread, so every access goes through a `Mutex`. GDScript's threading contract is that
## shared mutable memory needs explicit synchronisation - an unsynchronised int read is a
## data race even when the value is "just a number", and the engine makes no atomicity
## promise for it. The critical section is two instructions, so the cost is noise next to
## the stages it guards.

var _mutex := Mutex.new()
var _live_revision := 0


## The pipeline submitted a newer snapshot. Monotonic: a late submission never lowers the
## bar, so two racing frames cannot un-cancel each other.
func supersede(revision: int) -> void:
	_mutex.lock()
	_live_revision = maxi(_live_revision, revision)
	_mutex.unlock()


## True when `revision` is no longer the newest snapshot the pipeline asked for.
func is_stale(revision: int) -> bool:
	_mutex.lock()
	var live := _live_revision
	_mutex.unlock()
	return revision < live


func live_revision() -> int:
	_mutex.lock()
	var live := _live_revision
	_mutex.unlock()
	return live
