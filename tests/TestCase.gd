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
