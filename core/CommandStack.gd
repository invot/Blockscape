extends Node
## Undo/redo stack. max_depth = 100, oldest dropped first.
## Contract: skills/01-architecture-contracts.md §4.
##
## Only the stack emits command_committed / command_undone / command_redone /
## stack_changed, and only after the command succeeded.
##
## Groups (CR-024, option a): begin_group() / end_group() record every command
## committed in between as ONE undo entry. That includes a command another lane's
## owner commits while answering EventBus.action_requested — the signal is
## synchronous, so the owner's command lands inside the open group. undo() reverses
## the members in reverse order, redo() re-applies them in order. A nested
## begin_group() is refused, an empty group adds no entry, and a failed member rolls
## back the members already executed.

const MAX_DEPTH := 100


## The one undo entry of a group, named `&"command_group"` on the stack. Its members
## already executed when the group closed, so execute() is only used to redo them; the
## first run happens one commit at a time and each member applies its own cost.
class CommandGroup extends EditorCommand:
	var commands: Array[EditorCommand] = []
	var label: StringName = &""

	var _applied := false

	func _init(p_label: StringName = &"group") -> void:
		super(&"command_group", 0)
		label = p_label

	## Record a member that already executed. Its cost is informational: the member
	## applied and refunds it itself.
	func append_applied(command: EditorCommand) -> void:
		commands.append(command)
		cost_cents += command.cost_cents
		_applied = true

	## Redo path. Roll back the members already re-applied if one refuses.
	func execute() -> bool:
		if _applied or commands.is_empty():
			return false
		for index in commands.size():
			if commands[index].execute():
				continue
			for back in range(index - 1, -1, -1):
				commands[back].undo()
			return false
		_applied = true
		return true

	## Reverse the members newest first. If one refuses, the members already reversed
	## are applied again, so the entry stays whole and can be undone later.
	func undo() -> bool:
		if not _applied:
			return false
		for index in range(commands.size() - 1, -1, -1):
			if commands[index].undo():
				continue
			for back in range(index + 1, commands.size()):
				if not commands[back].execute():
					push_error("CommandGroup.undo(): a member could not be put back; the group is inconsistent.")
			return false
		_applied = false
		return true

	func get_description() -> String:
		return "%s: %d %s" % [
			String(label), commands.size(), "thing" if commands.size() == 1 else "things",
		]

	func to_dict() -> Dictionary:
		var children: Array = []
		for command in commands:
			children.append(command.to_dict())
		return {"kind": "command_group", "label": String(label), "commands": children}


var max_depth: int = MAX_DEPTH
## True while a command is executing or undoing. A command that tries to commit from
## inside execute()/undo() is a bug and is rejected.
var is_executing: bool = false

## True while the stack tells its listeners. A listener that commits, undoes or redoes
## from there would add a second entry to one gesture, or call itself for ever (CR-100).
var _announcing := false

var _undo: Array[EditorCommand] = []
var _redo: Array[EditorCommand] = []
var _group: CommandGroup = null


## Execute and push. Returns false for null, reentrant or refused commands.
## While a group is open the command joins the group instead of the stack.
func commit(cmd: EditorCommand) -> bool:
	if cmd == null:
		return false
	if is_executing:
		push_error("CommandStack.commit() re-entered from inside execute()/undo(); command rejected.")
		return false
	if _announcing:
		push_error("CommandStack.commit() from a listener of the stack; command rejected.")
		return false

	is_executing = true
	var ok := cmd.execute()
	is_executing = false
	if not ok:
		if _group != null:
			_abort_group()
		return false

	if _group != null:
		_group.append_applied(cmd)
		return true

	_push(cmd, true)
	return true


## Open a group. Every commit until end_group() is one undo entry. A nested call is
## refused (push_error) and leaves the outer group open.
func begin_group(label: StringName) -> void:
	if is_executing:
		push_error("CommandStack.begin_group() from inside execute()/undo(); group refused.")
		return
	if _group != null:
		push_error("CommandStack.begin_group() while a group is open; nested group refused.")
		return
	_group = CommandGroup.new(label)


## Close the group and push it as one undo entry. An empty group adds nothing.
## Without an open group this is a bug and is refused.
func end_group() -> void:
	if is_executing:
		push_error("CommandStack.end_group() from inside execute()/undo(); group not closed.")
		return
	if _group == null:
		push_error("CommandStack.end_group() with no open group; ignored.")
		return
	var group := _group
	_group = null
	if group.commands.is_empty():
		return
	_push(group, false)


func is_group_open() -> bool:
	return _group != null


## A live group is a gesture in progress. Ctrl+Z waits for end_group(), the same rule
## InteractionController applies to a stroke: undoing mid-gesture corrupts its
## before/after snapshot.
func undo() -> bool:
	if ToolService.road_plan_active():
		return ToolService.road_plan_intent(&"undo")
	if is_executing or _announcing or _group != null or _undo.is_empty():
		return false

	var cmd: EditorCommand = _undo.pop_back()
	is_executing = true
	var ok := cmd.undo()
	is_executing = false
	if not ok:
		_undo.append(cmd)
		return false

	_redo.append(cmd)
	_announce(EventBus.command_undone, cmd)
	return true


func redo() -> bool:
	if ToolService.road_plan_active():
		return ToolService.road_plan_intent(&"redo")
	if is_executing or _announcing or _group != null or _redo.is_empty():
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
	_announce(EventBus.command_redone, cmd)
	return true


func can_undo() -> bool:
	if ToolService.road_plan_active():
		return bool(ToolService.road_plan_snapshot().get("can_undo", false))
	return not _undo.is_empty()


func can_redo() -> bool:
	if ToolService.road_plan_active():
		return bool(ToolService.road_plan_snapshot().get("can_redo", false))
	return not _redo.is_empty()


func get_undo_count() -> int:
	return _undo.size()


func get_redo_count() -> int:
	return _redo.size()


## Drop the whole history. Used by save/load: a loaded city has no undo history.
## A live group is dropped too: no gesture survives a reload.
func clear() -> void:
	var had_history := not _undo.is_empty() or not _redo.is_empty()
	_undo.clear()
	_redo.clear()
	_group = null
	if had_history:
		_emit_stack_changed()


## Push an already-applied command. `allow_merge` is false for a group: a gesture is
## its own entry even when its label could merge into the previous stroke.
func _push(cmd: EditorCommand, allow_merge: bool) -> void:
	if allow_merge and not _undo.is_empty() and _undo.back().can_merge_with(cmd):
		_undo.back().merge_with(cmd)
	else:
		_undo.append(cmd)
		while _undo.size() > max_depth:
			_undo.pop_front()

	_redo.clear()
	_announce(EventBus.command_committed, cmd)


## A member failed: reverse the members already executed, newest first, and keep the
## group open but empty, so the caller's matching end_group() is valid and adds no
## entry. A later commit in the same gesture starts the group again.
## is_executing is true for the rollback: a member's undo() that commits another
## command would land in the group and then be wiped by the clear (contract §4 rule 4).
func _abort_group() -> void:
	is_executing = true
	for index in range(_group.commands.size() - 1, -1, -1):
		if not _group.commands[index].undo():
			push_error("CommandStack: a group member could not roll back; the group is inconsistent.")
	is_executing = false
	_group.commands.clear()
	_group.cost_cents = 0


func _announce(event: Signal, cmd: EditorCommand) -> void:
	_announcing = true
	event.emit(cmd)
	_emit_stack_changed()
	_announcing = false


func _emit_stack_changed() -> void:
	EventBus.stack_changed.emit(can_undo(), can_redo())
