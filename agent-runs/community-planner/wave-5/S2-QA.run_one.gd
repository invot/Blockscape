extends SceneTree
## Runs ONE test method from tests/test_cp55_invariants.gd. The file also contains the
## 2,400-case fuzz (minutes long); this runner is for verifying the changed S2 fixture
## without waiting for it. No test file is modified by this runner.
##
##   "$(bash scripts/godot.sh)" --headless --path . \
##       -s res://agent-runs/community-planner/wave-5/S2-QA.run_one.gd

const TEST_PATH := "res://tests/test_cp55_invariants.gd"
const DEFAULT_METHOD := "test_release_scenario_two_alleys_and_garages"


func _initialize() -> void:
	# Same one-frame delay as tests/run_tests.gd: nodes added during _initialize() are
	# parented but not yet inside the tree, so their _ready() (the `parcels` registration)
	# has not run when a test starts.
	await process_frame
	var script := load(TEST_PATH) as GDScript
	if script == null:
		push_error("run_one: cannot load %s" % TEST_PATH)
		quit(2)
		return
	var method := DEFAULT_METHOD
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		method = str(args[0])
	var test: RefCounted = script.new()
	if not test.has_method(method):
		push_error("run_one: %s has no %s" % [TEST_PATH, method])
		quit(2)
		return
	test.call(method)
	var failures: Array = test.get("_failures")
	print("run_one %s: assertions=%d failures=%d" % [
		method, int(test.get("_assertions")), failures.size(),
	])
	for row in failures:
		print("FAIL %s" % str(row))
	quit(0 if failures.is_empty() else 1)
