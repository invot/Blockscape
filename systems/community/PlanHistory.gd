class_name PlanHistory
extends RefCounted
## Snapshot-based planner undo/redo (DESIGN.md §2.6, §11).
##
## The document is a `CommunityPlan.to_snapshot()` dictionary — plain data with no
## Resource references — so an entry survives a plan swap and compares exactly.
## The session converts the returned dictionary back with
## `CommunityPlan.from_snapshot()`. Entries are capped at MAX_ENTRIES; the oldest is
## dropped first. The session, not this class, decides when a gesture is open: a
## history call during an unfinished gesture is ignored before it reaches here.

const MAX_ENTRIES := 200

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []


## Record the state a completed edit started from. A new edit drops the redo chain.
func push(before_snapshot: Dictionary) -> void:
	_undo.append(before_snapshot.duplicate(true))
	if _undo.size() > MAX_ENTRIES:
		_undo.pop_front()
	_redo.clear()


## The snapshot to restore, or {} when there is nothing to undo. `current` becomes
## the redo entry, so a later redo lands back on exactly this state.
func undo(current: Dictionary) -> Dictionary:
	if _undo.is_empty():
		return {}
	var before: Dictionary = _undo.pop_back()
	_redo.append(current.duplicate(true))
	return before


## The snapshot to reapply, or {} when there is nothing to redo.
func redo(current: Dictionary) -> Dictionary:
	if _redo.is_empty():
		return {}
	var after: Dictionary = _redo.pop_back()
	_undo.append(current.duplicate(true))
	if _undo.size() > MAX_ENTRIES:
		_undo.pop_front()
	return after


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo_depth() -> int:
	return _undo.size()


func redo_depth() -> int:
	return _redo.size()


func clear() -> void:
	_undo.clear()
	_redo.clear()
