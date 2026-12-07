# 08 — Testing & Verification

Owner lane: **core** (harness is part of Wave 0). Every lane writes its own `tests/test_*.gd`.

## 1. What "done" means

A prompt is done when **all four** are true. An agent that cannot show all four is not done:

```bash
scripts/check.sh        # 1. parses: exit 0
scripts/test.sh         # 2. all tests pass: exit 0
scripts/test.sh <lane>  # 3. your lane's tests pass and you added at least one
# 4. windowed run: the feature is visible and usable, and undo reverses it
```

"No test failures" is not the same as "verified". If you did not run it, say so in the report.

## 2. Harness design

- `tests/run_tests.gd` — `extends SceneTree`, discovers `tests/test_*.gd`, runs each `TestCase`,
  prints one line per failure plus a summary, and `quit(0|1)`.
- `tests/TestCase.gd` — base class with `run_all()`, `check_*` helpers, and a failure list.
- **Exit code is the gate.** Verified on 4.8-beta3: `quit(n)` reaches the shell and a parse error
  exits 1 before any test runs. Never parse test output with `grep`; use the exit code.

```gdscript
# tests/run_tests.gd  (skeleton — the real one is written in P0.1)
extends SceneTree

func _initialize() -> void:
	var filter := ""
	var user_args := OS.get_cmdline_user_args()
	if user_args.size() > 0:
		filter = user_args[0]

	var total_assertions := 0
	var failures: Array[String] = []
	var dir := DirAccess.open("res://tests")
	if dir == null:
		push_error("cannot open res://tests")
		quit(1)
		return

	for file_name in dir.get_files():
		if not file_name.begins_with("test_") or not file_name.ends_with(".gd"):
			continue
		if not filter.is_empty() and not file_name.contains(filter):
			continue
		var script := load("res://tests/" + file_name) as GDScript
		if script == null:
			failures.append("%s: failed to load" % file_name)
			continue
		var case: Object = script.new()          # untyped on purpose, see §2b
		var result: Dictionary = case.run_all()
		total_assertions += int(result.get("assertions", 0))
		for f in result.get("failures", []):
			failures.append("%s: %s" % [file_name, f])

	for f in failures:
		printerr("FAIL  ", f)
	print("tests: %d assertions, %d failures" % [total_assertions, failures.size()])
	quit(0 if failures.is_empty() else 1)
```

Notes that matter:

- **Autoloads do not exist in `_init()`.** They are added to `/root` after the GDScript constructor
  and before `SceneTree.initialize()` calls `_initialize()`. A runner that touches `EventBus` from
  `_init()` sees null; start in `_initialize()` (verified on 4.8-beta3).
- `OS.get_cmdline_user_args()` returns the args after `--`, which is how `scripts/test.sh <filter>`
  passes the filter. Do not read `OS.get_cmdline_args()` (that includes engine flags).
- **Free what you create.** Nodes allocated in a `-s` script and left alive produce
  `RID allocations ... were leaked` at exit, which buries the real failure line.
- No `assert()` for test outcomes: `assert()` aborts the process in debug and reports nothing
  useful. Use `check_*` so the runner can report every failure in one pass.

## 2b. Clean-checkout bootstrap (verified gotcha — read before debugging a phantom error)

On a fresh clone there is no `.godot/` yet, so **no `class_name` is registered** and a correct file
fails to parse:

```
SCRIPT ERROR: Parse Error: Identifier "Foo" not declared in the current scope.
```

Measured on 4.8-beta3: both `-s` and `--check-only` exit 1 on that clean tree; after one
`"$GODOT" --headless --path . --editor --quit` the same file parses and runs (exit 0). Two remedies,
both in use:

1. `scripts/check.sh` and `scripts/test.sh` run that editor pass **once**, guarded by
   `[ -f .godot/global_script_class_cache.cfg ]`. Costs ~10 s on the first run of a checkout, free
   afterwards.
2. **Test files extend by path**, not by class name:
   `extends "res://tests/TestCase.gd"`. Then test discovery never depends on the cache, even if
   someone runs a test before the gate has bootstrapped it.

Do not "fix" this by deleting `class_name` — that is the typing the whole architecture relies on.

## 3. `TestCase`

```gdscript
class_name TestCase
extends RefCounted

var _failures: Array[String] = []
var _assertions := 0
var _current := ""

func run_all() -> Dictionary:
	for m in get_method_list():
		var n: String = m.get("name", "")
		if n.begins_with("test_"):
			_current = n
			call(n)
	return {"assertions": _assertions, "failures": _failures}

func check_true(cond: bool, what: String) -> void:
	_assertions += 1
	if not cond:
		_failures.append("%s :: %s" % [_current, what])

func check_eq(got: Variant, want: Variant, what: String) -> void:
	_assertions += 1
	if got != want:
		_failures.append("%s :: %s: got %s, want %s" % [_current, what, got, want])

func check_almost(got: float, want: float, tol: float, what: String) -> void:
	_assertions += 1
	if absf(got - want) > tol:
		_failures.append("%s :: %s: got %.4f, want %.4f ± %.4f" % [_current, what, got, want, tol])

func check_lt(got: float, limit: float, what: String) -> void:
	_assertions += 1
	if got >= limit:
		_failures.append("%s :: %s: got %.4f, want < %.4f" % [_current, what, got, limit])
```

Every test file starts with `extends "res://tests/TestCase.gd"` (see §2b).

Each helper increments `_assertions` and, on failure, appends
`"<method> :: <what>: got X, want Y"`. One failing assertion must not skip the rest of the file.

## 4. What to test, and what not to

Test the **math and the state machine**, not the pixels:

| Test | Don't test |
|---|---|
| Arc-length sampling, tangents, acute-angle rejection | that a mesh "looks right" |
| Cost arithmetic down to the cent, undo refunds | the exact vertex count of a decorative prop |
| Polygon winding, triangulation, clipping | font rendering |
| Determinism (same seed -> same bytes) | animation timing |
| Save -> load -> save equality | that a button is at x = 812 |
| Layer rules (no `ui/` -> `systems/`) | Godot's own `Node` behaviour |

Headless limits (verified): no rendering, so no screenshots and no `--write-movie`. Anything visual
is a **windowed** check by a human or a recorded `--write-movie` run.

## 5. The architecture test (`tests/test_architecture.gd`)

This one test is what keeps five lanes parallel-safe. It walks the real tree and fails on:

1. `ui/**` containing `res://systems/`
2. `systems/**` containing `res://ui/`
3. `data/**` containing `res://systems/` or `res://ui/`
4. a file referencing `._` private members of another lane's script (best-effort string scan)
5. a `project.godot` autoload whose file does not exist
6. an autoload listed in `skills/01-architecture-contracts.md` §2 but missing from `project.godot`

Implementation: `DirAccess` recursion + `FileAccess.get_as_text()` + `String.contains()`. It is
ugly, fast, and catches the failure that actually happens: an agent "just importing one node" from
a sibling lane.

## 6. Golden files and determinism

- `tests/golden/<name>.txt` holds serialised output (e.g. a road mesh's AABB list, a cost table).
- Write mode: `BLOCKS_UPDATE_GOLDEN=1 scripts/test.sh` rewrites goldens. A golden diff must be
  reviewed in the commit, never blindly accepted.
- Determinism tests are the highest-value tests in this project: terrain strokes, road splits and
  citizen sentiment all have "looks fine but drifts" failure modes.

## 7. Performance assertions are advisory

```gdscript
func check_budget(label: String, usec: int, budget_usec: int) -> void:
	if usec > budget_usec:
		push_warning("PERF %s: %d µs > budget %d µs" % [label, usec, budget_usec])  # warn, never fail
```

Wall-clock budgets are machine-dependent; making them fatal produces flaky gates that agents learn
to disable. Warn, and record the numbers in the wave report. A budget that regresses 3× wave over
wave is a real problem — a single run over budget is not.

## 8. Visual smoke (windowed, manual or recorded)

```bash
# 90 frames at 30 fps -> shots/frame0001.png ... ; open the last one
"$(bash scripts/godot.sh)" --path . --write-movie shots/frame.png --quit-after 90
```

Checklist per wave (30 seconds, not a full QA pass):

- the thing you built is visible from the default camera;
- nothing z-fights or disappears at a grazing angle;
- the HUD is legible over both bright sky and dark asphalt;
- `Ctrl+Z` reverses your change exactly once, not twice and not zero times.

## 9. CI-shaped one-liner

```bash
scripts/check.sh && scripts/test.sh || echo "GATE FAILED"
```

Never chain with `| tail`: it hides the exit code and the first useful error.

## 10. Verify

```bash
scripts/check.sh
scripts/test.sh
scripts/test.sh architecture
```

Expected: `tests: N assertions, 0 failures` and exit 0. A run with **0 assertions is a failure, not a
pass** — the runner must warn `no tests discovered` and exit non-zero.
