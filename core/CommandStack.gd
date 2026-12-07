extends Node
## Undo/redo stack. max_depth = 100, oldest dropped first.
## Contract: skills/01-architecture-contracts.md §4.
##
## Only the stack emits command_committed / command_undone / command_redone /
## stack_changed, and only after the command succeeded.

const MAX_DEPTH := 100

var max_depth: int = MAX_DEPTH
## True while a command is executing or undoing. A command that tries to commit from
## inside execute()/undo() is a bug and is rejected.
var is_executing: bool = false

var _undo: Array[EditorCommand] = []
var _redo: Array[EditorCommand] = []


## Execute and push. Returns false for null, reentrant or refused commands.
func commit(cmd: EditorCommand) -> bool:
	if cmd == null:
		return false
	if is_executing:
		push_error("CommandStack.commit() re-entered from inside execute()/undo(); command rejected.")
		return false

	is_executing = true
	var ok := cmd.execute()
	is_executing = false
	if not ok:
		return false

	if not _undo.is_empty() and _undo.back().can_merge_with(cmd):
		_undo.back().merge_with(cmd)
	else:
		_undo.append(cmd)
		while _undo.size() > max_depth:
			_undo.pop_front()

	_redo.clear()
	EventBus.command_committed.emit(cmd)
	_emit_stack_changed()
	return true


func undo() -> bool:
	if is_executing or _undo.is_empty():
		return false

	var cmd: EditorCommand = _undo.pop_back()
	is_executing = true
	var ok := cmd.undo()
	is_executing = false
	if not ok:
		_undo.append(cmd)
		return false

	_redo.append(cmd)
	EventBus.command_undone.emit(cmd)
	_emit_stack_changed()
	return true


func redo() -> bool:
	if is_executing or _redo.is_empty():
		return false

	var cmd: EditorCommand = _redo.pop_back()
	is_executing = true
	var ok := cmd.execute()
	is_executing = false
	if not ok:
		_redo.append(cmd)
		return false

	_undo.append(cmd)
	while _undo.size() > max_depth:
		_undo.pop_front()
	EventBus.command_redone.emit(cmd)
	_emit_stack_changed()
	return true


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func get_undo_count() -> int:
	return _undo.size()


func get_redo_count() -> int:
	return _redo.size()


## Drop the whole history. Used by save/load: a loaded city has no undo history.
func clear() -> void:
	var had_history := not _undo.is_empty() or not _redo.is_empty()
	_undo.clear()
	_redo.clear()
	if had_history:
		_emit_stack_changed()


func _emit_stack_changed() -> void:
	EventBus.stack_changed.emit(can_undo(), can_redo())
