class_name DemolishGestureCommand
extends EditorCommand
## One Bulldoze gesture as one undo entry (skills/11 §5, "one command per gesture").
##
## The tool commits the composite on the first prop it removes, then appends each later
## prop to the same command; `append()` executes a child at once when the composite is
## already applied, so a prop still disappears under the pointer. One Ctrl+Z reverses
## the whole drag or marquee.
##
## Children are lane-I commands only (`RemovePropCommand`). A road, building or lot is
## removed by its owner lane's command, which lane I may neither import nor construct;
## the Demolish tool groups those with `CommandStack.begin_group()` / `end_group()`
## (CR-024 option a) instead. This composite remains for the calls that arrive without
## an open group: a direct `demolish()` and a unit test.

var commands: Array[EditorCommand] = []

var _applied := false
var _label := "Bulldoze"


func _init(p_label: String = "Bulldoze") -> void:
	_label = p_label
	super(&"demolish_gesture", 0)


## Record one child. Before the composite is committed the child is only queued;
## after, it runs immediately so the world matches the pointer.
func append(command: EditorCommand) -> bool:
	if command == null:
		return false
	if _applied and not command.execute():
		return false
	commands.append(command)
	cost_cents += command.cost_cents
	return true


func execute() -> bool:
	if _applied or commands.is_empty():
		return false
	for index in commands.size():
		if commands[index].execute():
			continue
		# Refuse the whole gesture: leave no half-applied stroke behind.
		for back in range(index - 1, -1, -1):
			commands[back].undo()
		return false
	_applied = true
	return true


func undo() -> bool:
	if not _applied:
		return false
	for index in range(commands.size() - 1, -1, -1):
		if not commands[index].undo():
			return false
	_applied = false
	return true


func get_description() -> String:
	return "%s %d %s" % [_label, commands.size(), "thing" if commands.size() == 1 else "things"]


func to_dict() -> Dictionary:
	var children: Array = []
	for command in commands:
		children.append(command.to_dict())
	return {"kind": "demolish_gesture", "commands": children}
