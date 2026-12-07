class_name Ids
extends RefCounted
## One source of ids: <kind>_<base36 counter>, e.g. parcel_1f.
## Contract: skills/01-architecture-contracts.md §8. Never build an id inline.

const DIGITS := "0123456789abcdefghijklmnopqrstuvwxyz"

static var _counters: Dictionary = {} ## String -> int


static func next(prefix: StringName) -> StringName:
	var key := String(prefix)
	if key.is_empty():
		push_error("Ids.next(): empty prefix.")
		return &""
	var counter: int = int(_counters.get(key, 0)) + 1
	_counters[key] = counter
	return StringName("%s_%s" % [key, _to_base36(counter)])


## Test/load helper: forget the counters. Save/load must restore ids from the save,
## not from this table.
static func reset() -> void:
	_counters.clear()


static func _to_base36(value: int) -> String:
	if value <= 0:
		return "0"
	var out := ""
	var remaining := value
	while remaining > 0:
		out = DIGITS[remaining % 36] + out
		remaining /= 36
	return out
