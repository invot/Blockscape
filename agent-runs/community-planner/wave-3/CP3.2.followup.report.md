# CP3.2 follow-up — live preview plumbing and manual-node pruning: report

- **Outcome:** PASS on the targeted gates. Both follow-ups are implemented and proved; the only
  red suites are other Wave 3 tasks' files.
- **Checkout:** `D:/projects/Blockscape`, branch `main`, shared. No git operation of any kind.
- **Grant:** `systems/community/pipeline/PlanEvaluator.gd` (this follow-up only), plus my own
  `systems/community/pipeline/StreetOverrides.gd` and `tests/test_cp32_street_edit.gd`.

## 1. Pending street preview record in `PlanEvaluator` (follow-up 1)

`PlanEvaluator.effective_overrides(snapshot) -> Array` is new and is now the single override list
the whole pass uses:

- it **duplicates** `snapshot["overrides"]` and appends `snapshot["preview_edit"]` when that is a
  non-empty Dictionary that `PlanRecords.validate()` accepts; a malformed pending record is
  ignored, never fatal;
- the same list feeds `StreetOverrides.apply()` **and** the block/lot pass, so the lots re-slice
  with the drag, not only after the release;
- the caller's array is never appended to, and the function writes nothing back into the
  snapshot: the preview is ephemeral, is not persisted by the session, and records no
  `PlanHistory` entry (`preview_edit` never touches the plan).

No change to the frozen `evaluate(snapshot, previous)` signature or to result keys.

## 2. Orphaned manual nodes in `StreetOverrides` (follow-up 5)

- New final pass `_prune_orphaned_manual_nodes(nodes, edges, baseline_nodes)`: removes a node that
  is **not** in the generated baseline, is **not** an `entry`, is **not** `pinned`, and has **no
  incident edge** in the edited graph.
- The eager per-record `_drop_created()` call in `delete_edge` is gone. Removing it is what lets a
  pinned (or later-referenced) manual node survive a delete and still be pruned when it is truly
  idle at the end of the pass.
- Generated nodes, entries, pinned anchors, split nodes that still carry their street halves, and
  bulb ring nodes are all untouched. Zero-degree manual nodes written by an `add_edge` whose edge
  was later deleted disappear from the graph the road lane and the block extractor see.

## Files

| File | Change |
|---|---|
| `systems/community/pipeline/PlanEvaluator.gd` | `+effective_overrides()`, one local override list used by both stages (−1 duplicate read of `snapshot["overrides"]`) |
| `systems/community/pipeline/StreetOverrides.gd` | `_prune_orphaned_manual_nodes()`, drop the eager `_drop_created` on delete |
| `tests/test_cp32_street_edit.gd` | 3 new tests (23 assertions), 172 total |

## Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 449 scripts, 0 parse failures` |
| `bash scripts/check.sh <each edited file>` | 0 | 3 × `0 parse failures` |
| `bash scripts/test.sh cp32_street_edit` | 0 | `172 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | 0 | `151 assertions, 0 failures` (the edited evaluator's own suite) |
| `bash scripts/test.sh architecture` | 0 | `787 assertions, 0 failures` |
| `bash scripts/test.sh cp` | 1 | `5346 assertions, 3 failures` — none in a CP3.2 file (below) |
| `bash scripts/test.sh cp21_session` (retry) | 1 | same 2 failures, stable |

### The 3 red assertions belong to other tasks

1. `test_cp01_baseline :: test_p_is_not_bound_to_anything_else` —
   `res://ui/community/dev/cp35_probe_body.gd` (CP3.5) reads `KEY_P`.
2. `test_cp21_session :: test_inactive_session_consumes_no_pointer_events` (×2) — **new since my
   first run**: CP3.1's `systems/community/editing/AreaEditModule.gd` landed between runs. That
   test registers its `FakeModule` (step `area`) on a session whose `setup()` already loaded
   `EDIT_MODULE_PATHS`; `_activate_module_for("area")` now picks `AreaEditModule` first, so the
   fake never sees the motion. Root cause is CP3.1's file plus a CP2.1 test that does not call
   `session.clear_modules()`, not CP3.2. My own suites clear modules before registering, which is
   why they are unaffected; `test_cp33`/`cp34`/`cp35` are green.

## Tests added (all passing)

- `test_the_pending_preview_is_ephemeral_and_the_saved_state_matches` — during a drag the pipeline
  result shows the projected node; `get_plan_snapshot()` is byte-identical to before, `overrides`
  stays empty and `undo_depth() == 0`; after release one override is stored and
  `PlanEvaluator.evaluate(saved_snapshot)` reproduces the previewed node exactly.
- `test_evaluate_does_not_touch_the_callers_override_list` — the pending record is applied, the
  caller's `overrides` array is unchanged and not appended to, the stored plan evaluates without
  it, and a malformed pending record is dropped by `effective_overrides()`.
- `test_idle_manual_nodes_are_pruned_and_a_pin_survives` — deleting a drawn street removes its
  idle manual end; the same node pinned first survives as a usable anchor and stays `pinned`;
  generated nodes are never pruned.

## Measured behaviour

Live preview now applies the record. Cost is still one full evaluation:
`PERF cp22_150_plan: 143.71 ms` (standalone) and `149.88 ms` (inside the planner-wide run) for
122 lots — ≈7 Hz, so the drag re-slices but is **not** interactive. `lots` (~94–103 ms) and
`blocks` (~38–41 ms) dominate; the override stage itself is ~0.1 ms. Dirty-block reuse for a
one-node edit remains the fix (follow-up 3 of the previous report).

## Not done, by instruction

- **Context routing** (`context_action` → active module, selection writer) is left for the serial
  integration pass.
- **Windowed check** NOT RUN: no probe in the grant; the visual procedure is unchanged from
  `CP3.2.report.md` and now actually shows live re-slicing, at ~7 Hz until the perf follow-up.

## Follow-ups

1. **CP2.1 test / CP3.1 owner (P0):** `test_inactive_session_consumes_no_pointer_events` must
   `session.clear_modules()` before registering its fake (or `_activate_module_for` must prefer the
   last registered match). Until then the planner-wide gate is red on ordering, not on behaviour.
2. **Session (P1):** route `context_action` and selection to the active `PlanEditModule`.
3. **Performance (P1):** reuse untouched blocks on a one-node drag so the now-live preview runs at
   interactive rate.
4. **Integrator:** re-run `scripts/check.sh`, `scripts/test.sh cp32_street_edit`,
   `scripts/test.sh cp22_preview`, `scripts/test.sh architecture`, then the full suite; expect the
   two failures above to clear once CP3.1/CP3.5 settle.
