class_name EditorCommand
extends RefCounted
## One user gesture, reversible. The command applies its own cost inside execute()
## and reverses it inside undo(); the stack never touches EconomyManager.
## Contract: skills/01-architecture-contracts.md §4.

var command_name: StringName = &""
var timestamp_msec: int = 0
var cost_cents: int = 0 ## signed: <0 spends, >0 refunds


func _init(p_command_name: StringName = &"", p_cost_cents: int = 0) -> void:
	command_name = p_command_name
	cost_cents = p_cost_cents
	timestamp_msec = Time.get_ticks_msec()


## Apply the world change and the cost. Return false on refusal, after emitting
## EventBus.toast with the reason. A refused command leaves no trace.
func execute() -> bool:
	return false


## Reverse execute() exactly. Return false only if the reversal itself failed.
func undo() -> bool:
	return false


func get_description() -> String:
	return ""


## True when this command and the incoming tick of the same stroke should collapse
## into one undo entry (terrain brush, road drag).
func can_merge_with(_other: EditorCommand) -> bool:
	return false


## Absorb the other command's state AND cost_cents: the merged command is the only
## undo entry and must refund the whole stroke. Only called when can_merge_with() is true.
func merge_with(_other: EditorCommand) -> void:
	pass


## Save/replay representation. Required from Wave 2 on.
func to_dict() -> Dictionary:
	return {}
