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


## Bump a prefix's counter past an id restored from a save, so post-load creation
## cannot collide with loaded entities. Accepts "<prefix>_<base36>"; ignores
## malformed ids rather than failing a load.
static func observe(id: StringName) -> void:
	var text := String(id)
	var underscore := text.rfind("_")
	if underscore <= 0 or underscore >= text.length() - 1:
		return
	var prefix := text.substr(0, underscore)
	var value := _from_base36(text.substr(underscore + 1))
	if value <= 0:
		return
	if value > int(_counters.get(prefix, 0)):
		_counters[prefix] = value


## Test/load helper: forget the counters. Save/load must restore ids from the save,
## not from this table.
static func reset() -> void:
	_counters.clear()


static func _from_base36(text: String) -> int:
	if text.is_empty():
		return -1
	var value := 0
	for i in text.length():
		var digit := DIGITS.find(text[i].to_lower())
		if digit < 0:
			return -1
		value = value * 36 + digit
	return value


static func _to_base36(value: int) -> String:
	if value <= 0:
		return "0"
	var out := ""
	var remaining := value
	while remaining > 0:
		out = DIGITS[remaining % 36] + out
		remaining /= 36
	return out
