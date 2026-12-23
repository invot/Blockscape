class_name AbortGestureCommand
extends EditorCommand
## Takes back everything the open CommandStack group has done and leaves no history
## (BM3.2). It always refuses: a refused member makes the stack undo the members before it,
## newest first, and keep the group open but empty. The caller's `end_group()` then adds
## no entry, and the redo list is untouched.


func _init() -> void:
	super(&"abort_gesture", 0)


func execute() -> bool:
	return false


## Undo every command committed since `begin_group()` and close the group.
static func roll_back_group() -> void:
	if not CommandStack.is_group_open():
		return
	CommandStack.commit(AbortGestureCommand.new())
	CommandStack.end_group()
