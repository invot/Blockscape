class_name MassingHistory
extends RefCounted
## BC3.5 — a pure undo/redo record for massing plan edits.
##
## The draft history owns the story rows and has no public writer for a feature
## bucket, so the Studio needs a second, plan-only record for curves, split
## levels, access and stack grouping. This is that record: one successful
## MassingPlan edit envelope is one entry, and undo/redo restore the exact
## `before`/`plan` value the envelope carried.
##
## Order for one edit (BC4.1 dispatcher):
##   1. call the MassingPlan edit;
##   2. apply its `intents` to ExteriorDraftHistory inside ONE gesture;
##   3. push() the same envelope here.
## Step 2 and step 3 each record one entry in their own history. The draft owns
## story rows and heights; this record owns everything the draft cannot store.
##
## Pure: no draft, no Studio, no scene tree, no money. The stored plans are deep
## copies, so a later edit cannot mutate an undo entry.

const MAX_DEPTH := 100

var _entries: Array[Dictionary] = []
var _index := 0 ## entries applied; entries after it are redoable


## Record one successful edit envelope. A refused envelope, or one without a
## before/plan pair, is not recorded. Pushing after an undo drops the redo tail.
func push(result: Dictionary) -> bool:
	if not bool(result.get("ok", false)):
		return false
	var before: Variant = result.get("before", null)
	var after: Variant = result.get("plan", null)
	if not (before is Dictionary) or not (after is Dictionary):
		return false
	var changes: Array = []
	if result.get("changes", null) is Array:
		for raw in result["changes"] as Array:
			if raw is Dictionary:
				changes.append((raw as Dictionary).duplicate(true))
	# An ok envelope with no change rows is a no-op edit (for example a handle
	# that did not move); it must not add an empty undo entry.
	if changes.is_empty():
		return false
	while _entries.size() > _index:
		_entries.pop_back()
	_entries.append({
		"label": StringName(str(result.get("gesture", &"massing"))),
		"before": (before as Dictionary).duplicate(true),
		"plan": (after as Dictionary).duplicate(true),
		"changes": changes,
	})
	if _entries.size() > MAX_DEPTH:
		_entries.pop_front()
	_index = _entries.size()
	return true


## Restore the plan before the newest entry. Returns {} when nothing is applied.
func undo() -> Dictionary:
	if not can_undo():
		return {}
	_index -= 1
	return (_entries[_index]["before"] as Dictionary).duplicate(true)


## Re-apply the next entry. Returns {} when there is no redo tail.
func redo() -> Dictionary:
	if not can_redo():
		return {}
	var plan: Dictionary = (_entries[_index]["plan"] as Dictionary).duplicate(true)
	_index += 1
	return plan


func can_undo() -> bool:
	return _index > 0


func can_redo() -> bool:
	return _index < _entries.size()


## The plan value of the newest applied entry, or the first entry's before value
## when every entry is undone.
func current() -> Dictionary:
	if _entries.is_empty():
		return {}
	if _index <= 0:
		return (_entries[0]["before"] as Dictionary).duplicate(true)
	return (_entries[_index - 1]["plan"] as Dictionary).duplicate(true)


func get_undo_count() -> int:
	return _index


func get_redo_count() -> int:
	return _entries.size() - _index


func get_label() -> StringName:
	if _index <= 0:
		return &""
	return StringName(str(_entries[_index - 1]["label"]))


## The change rows of the newest applied entry, as copies.
func get_changes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _index <= 0:
		return out
	for raw in _entries[_index - 1]["changes"] as Array:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate(true))
	return out


func clear() -> void:
	_entries.clear()
	_index = 0
