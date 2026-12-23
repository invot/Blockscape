extends SceneTree
## Headless test runner. Discovers tests/test_*.gd, runs every test_* method through
## TestCase.run_all(), prints each failure, and exits 0 only when the suite ran and
## passed. Contract: skills/08-testing-and-verification.md §2.
##
##   scripts/test.sh                 # everything
##   scripts/test.sh economy         # files whose name contains "economy"
##
## Runs in _initialize(), not _init(): autoloads are added to /root before
## SceneTree.initialize() calls this, and are absent in the GDScript constructor.
## The suite body lives in _run_suite() so that even a runtime error inside a test
## still reaches quit() instead of leaving the engine idling forever.

const TEST_DIR := "res://tests"
const TEST_PREFIX := "test_"


func _initialize() -> void:
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() > 0 and user_args[0] == "--parse-only":
		var target := ""
		if user_args.size() > 1:
			target = user_args[1]
		quit(_check_all_scripts_parse(target))
		return

	# Scene tests need a live tree. Nodes added during _initialize() are parented but
	# not yet inside the tree (verified on 4.8-beta3): _enter_tree/_ready are deferred
	# and Node3D.look_at() refuses. One frame makes add_child() behave normally.
	await process_frame
	var exit_code: Variant = await _run_suite()
	quit(exit_code if exit_code is int else 1)


func _run_suite() -> int:
	var user_args := OS.get_cmdline_user_args()
	var filter := ""
	if user_args.size() > 0:
		filter = user_args[0]

	var directory := DirAccess.open(TEST_DIR)
	if directory == null:
		printerr("FAIL  cannot open ", TEST_DIR)
		return 1

	var file_names: Array[String] = []
	for file_name in directory.get_files():
		if file_name.begins_with(TEST_PREFIX) and file_name.ends_with(".gd"):
			if filter.is_empty() or file_name.contains(filter):
				file_names.append(file_name)
	file_names.sort()

	# Designs saved by tests belong to this run, never to the player's library.
	(load("res://systems/building_editor/BlueprintLibrary.gd") as GDScript).set(
		"user_dir", "user://test_sessions/%d/blueprints" % OS.get_process_id())
	(load("res://core/build_mode/bm1_1_c/BuildDraftStore.gd") as GDScript).set(
		"root_dir", "user://test_sessions/%d/drafts" % OS.get_process_id())

	var failures: Array[String] = []
	var total_assertions := 0
	var files_run := 0

	for file_name in file_names:
		var path := "%s/%s" % [TEST_DIR, file_name]
		var script := load(path) as GDScript
		if script == null:
			failures.append("%s: failed to load" % file_name)
			continue
		if not script.can_instantiate():
			failures.append("%s: parse error (script cannot instantiate)" % file_name)
			continue
		var test_case: Object = script.new()
		if test_case == null or not test_case.has_method("run_all"):
			failures.append("%s: not a TestCase (missing run_all)" % file_name)
			continue
		var result: Dictionary = test_case.run_all()
		files_run += 1
		var assertions := int(result.get("assertions", 0))
		var case_failures: Array = result.get("failures", [])
		total_assertions += assertions
		for failure in case_failures:
			failures.append("%s: %s" % [file_name, failure])
		print("%-30s %4d assertions, %d failures" % [file_name, assertions, case_failures.size()])
		# Let deferred UI layout and queue_free work run between suites. Without a
		# frame here the whole run shares one MessageQueue, and UI-heavy suites
		# overflow it at shutdown (Godot 4.8-beta3 crashes in statistics()).
		await process_frame

	for failure in failures:
		printerr("FAIL  ", failure)

	if file_names.is_empty():
		printerr("tests: no test files matched filter '%s'" % filter)
		return 1
	if total_assertions == 0:
		printerr("tests: %d file(s) ran but produced 0 assertions — that is a failure" % files_run)
		return 1

	print("tests: %d assertions, %d failures" % [total_assertions, failures.size()])
	return 0 if failures.is_empty() else 1


## Parse gate. Runs here, not in a per-file --check-only loop, because autoload
## globals only exist inside a live SceneTree. An optional target checks one file.
func _check_all_scripts_parse(target: String = "") -> int:
	if not target.is_empty():
		var wanted := target
		if not wanted.begins_with("res://"):
			wanted = "res://" + wanted.trim_prefix("./")
		var single := load(wanted) as GDScript
		if single == null or not single.can_instantiate():
			printerr("PARSE FAIL  ", wanted)
			return 1
		print("check: 1 script, 0 parse failures")
		return 0

	var roots: Array[String] = [
		"res://core", "res://data", "res://systems", "res://ui", "res://tests", "res://scenes"
	]
	var missing: Array[String] = []
	for root in roots:
		if DirAccess.open(root) == null:
			missing.append(root)
	if not missing.is_empty():
		printerr("PARSE FAIL  missing required root(s): ", ", ".join(missing))
		return 1

	var scripts: Array[String] = []
	for root in roots:
		_collect_scripts(root, scripts)
	scripts.sort()
	if scripts.is_empty():
		printerr("PARSE FAIL  no .gd files discovered")
		return 1

	var failures := 0
	for path in scripts:
		var script := load(path) as GDScript
		if script == null or not script.can_instantiate():
			printerr("PARSE FAIL  ", path)
			failures += 1

	print("check: %d scripts, %d parse failures" % [scripts.size(), failures])
	return 0 if failures == 0 else 1


func _collect_scripts(directory_path: String, out: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			out.append(directory_path.path_join(file_name))
	for subdirectory in directory.get_directories():
		_collect_scripts(directory_path.path_join(subdirectory), out)
