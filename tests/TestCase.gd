class_name TestCase
extends RefCounted
## Base class for headless tests. Every test file extends this BY PATH:
##   extends "res://tests/TestCase.gd"
## so discovery never depends on the global class cache (skills/08 §2b).
##
## No assert(): a failed assert() aborts the process and hides the rest of the suite.
## Each helper counts one assertion; one failure must not skip the remaining tests.

var _failures: Array[String] = []
var _assertions := 0
var _current := ""


## Tests extend RefCounted, so the SceneTree is not in scope; autoloads live at
## <main_loop>.root. Returns null outside a SceneTree run.
func get_tree_root() -> Window:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root


## A fixture folder this process owns. Two suites on one checkout share `user://`,
## so a fixed path lets one run delete another's file mid-test (P6.2 report gap 6).
## The process id in the path makes the folder unique even for the same test file.
func session_dir(tag: String) -> String:
	return "user://test_sessions/%d/%s" % [OS.get_process_id(), tag]


## A save slot name this process owns (`SaveSlots` allows lower-case letters,
## digits, `_` and `-` only). Tests that need `user://saves` pass this to
## SaveSlots.path_for() so a parallel run cannot delete their slot.
func session_slot(tag: String) -> StringName:
	return StringName("%s_%d" % [tag, OS.get_process_id()])


func run_all() -> Dictionary:
	for method in get_method_list():
		var method_name: String = method.get("name", "")
		if method_name.begins_with("test_"):
			_current = method_name
			call(method_name)
	return {"assertions": _assertions, "failures": _failures}


func check_true(condition: bool, what: String) -> void:
	_assertions += 1
	if not condition:
		_failures.append("%s :: %s" % [_current, what])


func check_false(condition: bool, what: String) -> void:
	check_true(not condition, what)


func check_eq(got: Variant, want: Variant, what: String) -> void:
	_assertions += 1
	if got != want:
		_failures.append("%s :: %s: got %s, want %s" % [_current, what, got, want])


func check_ne(got: Variant, unwanted: Variant, what: String) -> void:
	_assertions += 1
	if got == unwanted:
		_failures.append("%s :: %s: got %s, wanted anything else" % [_current, what, got])


func check_almost(got: float, want: float, tolerance: float, what: String) -> void:
	_assertions += 1
	if absf(got - want) > tolerance:
		_failures.append("%s :: %s: got %.4f, want %.4f ± %.4f" % [_current, what, got, want, tolerance])


func check_lt(got: float, limit: float, what: String) -> void:
	_assertions += 1
	if got >= limit:
		_failures.append("%s :: %s: got %.4f, want < %.4f" % [_current, what, got, limit])


## Order-free canonical form for a save section: a hash must not depend on the order
## in which a provider happened to insert its dictionary keys. Arrays keep their
## order, which is meaningful (registry order, node order).
func canonical_value(value: Variant) -> Variant:
	if value is Dictionary:
		var source: Dictionary = value
		var keys: Array = source.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
		var out := {}
		for key in keys:
			out[key] = canonical_value(source[key])
		return out
	if value is Array:
		var rows: Array = []
		for row in value as Array:
			rows.append(canonical_value(row))
		return rows
	return value


func hash_of(value: Variant) -> int:
	return hash(var_to_bytes(canonical_value(value)))


## 0 when the two trees are equal. Counts differing leaves so a failure says how many
## fields moved, without printing a 2 MB heightmap.
func count_differences(a: Variant, b: Variant, _path: String) -> int:
	if typeof(a) != typeof(b):
		return 1
	if a is Dictionary:
		var left: Dictionary = a
		var right: Dictionary = b
		var differences := 0
		for key in left.keys():
			if not right.has(key):
				differences += 1
				continue
			differences += count_differences(left[key], right[key], _path)
		for key in right.keys():
			if not left.has(key):
				differences += 1
		return differences
	if a is Array:
		var left_rows: Array = a
		var right_rows: Array = b
		if left_rows.size() != right_rows.size():
			return 1
		var differences := 0
		for index in left_rows.size():
			differences += count_differences(left_rows[index], right_rows[index], _path)
		return differences
	return 0 if a == b else 1


## The path of the first differing leaf, or "" when the trees match. A failure names
## the exact field that moved, which a bare hash cannot.
func first_difference(a: Variant, b: Variant, path: String) -> String:
	if typeof(a) != typeof(b):
		return "%s (type %d vs %d)" % [path, typeof(a), typeof(b)]
	if a is Dictionary:
		var left: Dictionary = a
		var right: Dictionary = b
		for key in left.keys():
			if not right.has(key):
				return "%s.%s (missing)" % [path, str(key)]
			var difference := first_difference(left[key], right[key], path + "." + str(key))
			if not difference.is_empty():
				return difference
		for key in right.keys():
			if not left.has(key):
				return "%s.%s (invented)" % [path, str(key)]
		return ""
	if a is Array:
		var left_rows: Array = a
		var right_rows: Array = b
		if left_rows.size() != right_rows.size():
			return "%s (size %d vs %d)" % [path, left_rows.size(), right_rows.size()]
		for index in left_rows.size():
			var difference := first_difference(left_rows[index], right_rows[index], path + "[%d]" % index)
			if not difference.is_empty():
				return difference
		return ""
	return "" if a == b else path
