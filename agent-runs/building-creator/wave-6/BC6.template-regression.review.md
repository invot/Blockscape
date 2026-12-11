# BC6 template ID collision — diagnosis review

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator` (no production, test, ledger or Git change)
- Engine: `scripts/godot.sh` → `Godot 4.8.beta3.official.c51ff06e8`
- Input: `agent-runs/building-creator/wave-6/BC6.transaction.fix.report.md` §"Full-suite
  failures outside this lane", item 1
- Method: local model first (AGENTS.md §3), then headless runs with a fresh isolated
  `APPDATA` per run. Every run used `cd /d/projects/Blockscape-creator` and an absolute
  evidence path.

## Verdict

The collision is **not a template-id mint bug**. It is a wrong premise in one assertion:
`test_a_fresh_process_write_mints_new_ids` assumes the process-wide `Ids` counter for
`tmpl` is 0 when `test_bc43_templates.gd` starts, so that the file's own first test stores
a template that owns `tmpl_1`. When an earlier file leaves that counter moved, nothing owns
`tmpl_1`, `TemplateLibrary.save()` correctly sees no clash and keeps `tmpl_1`, and the
assertion fails.

- Exact failure: `test_bc43_templates.gd: test_a_fresh_process_write_mints_new_ids ::
  the saved clash takes a free template id` (`tests/test_bc43_templates.gd:964`).
- Observed id: the saved clash record keeps `template_id = "tmpl_1"`. The earlier
  assertion at line 958 (`the fresh capture re-mints the stored template id`) still
  **passes**, because the test resets the counters to `{}` right before that capture — so
  the capture is `tmpl_1` in every run. No engine error; only the one test failure.
- It is **order-dependent, not timing-dependent**. No seed is involved.
- Current tree under the normal sorted full suite: **green**, twice. It reproduces only
  when a file that mints `tmpl` runs before `test_bc43_templates.gd`. Today
  `test_bc61_workflows.gd` does that and sorts after bc43.

## What I ran

All runs: `run_tests.gd` order (file names sorted), isolated `APPDATA`/`LOCALAPPDATA`.

| Run | Command | Result |
|---|---|---|
| bc43 alone, fresh APPDATA | `bash scripts/test.sh bc43_templates` | 344 assertions, **0 failures**, exit 0 |
| bc43 alone, **reused** APPDATA | same, same `APPDATA` as the run above | 344, **0 failures**, exit 0 |
| full suite, fresh APPDATA (run 1) | `bash scripts/test.sh` | 37,631, **0 failures**, exit 0 |
| full suite, fresh APPDATA (run 2) | `bash scripts/test.sh` | 37,631, **0 failures**, exit 0 |
| all 16 files that sort before bc43, then bc43, one process | ordered runner, list in `runner_prefix.log` | 6,310, **0 failures**, exit 0; `tmpl=0` at bc43 (PRE probe) |
| **bc61_workflows → bc43_templates**, one process, fresh APPDATA | ordered runner | 571, **1 failure** = the exact assertion; repeated 2/2 identical |
| bc43 with `tmpl` counter pre-set to 1 | ordered runner `--premint 1` | 344, **1 failure** = the same assertion |
| bc45_catalog → bc43, bc64 → bc43, bc14 → bc42 → bc43 | ordered runner | all 0 failures (`tmpl=0` at bc43) |

The full-suite failure count is 0 in both runs. `grep -c '^FAIL'` = 0 for both logs.
`test_bc43_templates.gd` printed `344 assertions, 0 failures` in both.

## Mechanism (proved)

1. `test_bc43_templates.gd` runs its tests in declaration order. The first test captures
   and saves a template with whatever id the process counter next mints. In a fresh
   process that is `tmpl_1`, and the stored record owns it.
2. `test_a_fresh_process_write_mints_new_ids` later does `Ids.restore({})` (line 952),
   captures again → `tmpl_1`, then calls `BlueprintLibrary.save_template()`.
3. `TemplateLibrary.save()` (line 71) calls `_template_id_taken("tmpl_1", own_blueprint_id)`
   (line 458). It scans `list_templates()`: a clash exists only if a **stored** template
   already owns `tmpl_1` under a different blueprint id.
4. If step 1 ran with a moved counter (say 2), the stored fixture owns `tmpl_3`, not
   `tmpl_1`. Nothing owns `tmpl_1`; `_template_id_taken` is false; the record keeps
   `tmpl_1`; line 964 fails.
5. The library is right here: "no clash, keep the id" is its contract. The assertion's
   setup is what is not deterministic.

Controlled proof, independent of any test file (`fix_check.log`), with the counter pre-set
to 2:

```
A today: stored=tmpl_3 clash_capture=tmpl_1 clash_saved=tmpl_1 reminted=false   <- the failure
B fix:   stored=tmpl_1 clash_capture=tmpl_1 clash_saved=tmpl_2 reminted=true    <- passes
```

## Contamination source

Bisect of `test_bc61_workflows.gd` (`bisect_bc61.log`, one method at a time, counter after
each):

```
... test_live_move_preview_and_cancel_leave_the_city_untouched  tmpl=0
    test_live_presentation_frames_and_restores_camera_clock_and_view  tmpl=2
    test_place_tool_quotes_commits_and_relocates_through_w5        tmpl=2
```

`test_bc61_workflows.gd:661` (`test_live_presentation_frames_and_restores_camera_clock_and_view`)
is the only method in that file with **no `_begin()`/`_end()` guard**. It loads `Main.tscn`,
opens a live lot and saves twice, so it moves `tmpl` 0 → 2 and leaves `bp_5.tres`,
`bp_t.tres`, `bc61_plain.tres` plus a `tmpl_2` template in `user://blueprints`. The next
test's `_begin()` snapshots 2, so its `_end()` restores 2 and the leak sticks to the end of
the file.

In today's sorted order bc61 sorts after bc43, so the leak only reaches bc62…test_zoning,
which do not assert on the `tmpl` counter. The failure appears as soon as a
template-sensitive file runs after bc61, or when any earlier file mints a template id.

## Reproduction limits

- I could **not** reproduce with the normal sorted full suite: 2/2 green, with fresh
  APPDATA. The reported red run happened before the current tree state (its own report
  lists bc41 and contract_requests failures that are now green), so its exact file order
  and mid-flight sibling changes are not reconstructable.
- Reusing an `APPDATA` does not reproduce it (bc43 alone: 2/2 green). The condition is
  process memory (`Ids._counters`), not disk state.
- A deterministic reproduction **does** exist, with two real test files and nothing
  synthetic: run `test_bc61_workflows.gd` first, then `test_bc43_templates.gd`, in one
  process. It fails 2/2 with exactly one assertion.
- `--premint 1` is the smallest synthetic control; it isolates the counter as the only
  variable.

## Probable owner

1. **`tests/test_bc43_templates.gd`** (BC4.3 template lane / QA). The assertion needs a
   stored `tmpl_1`; the test never creates one deterministically.
2. **`tests/test_bc61_workflows.gd`** (BC6.1 lane). The presentation test moves the shared
   counter outside the file's guard and leaves three `.tres` files in `user://blueprints`.
3. **Not** `TemplateLibrary` / `BlueprintLibrary`: no-clash-keeps-id is correct, and
   `save_template` already remints when a real clash exists.

## Smallest suggested fix

One line, test-side, at the top of `test_a_fresh_process_write_mints_new_ids`
(`tests/test_bc43_templates.gd:834`), before the fixture is built:

```gdscript
func test_a_fresh_process_write_mints_new_ids() -> void:
	Ids.restore({})          # a fresh process, not whatever the suite left behind
	var blueprint := _blueprint("restart")
```

`run_all()` already restores the pre-file snapshot, so nothing leaks out of the file. The
first capture then deterministically stores `tmpl_1`, the later `Ids.restore({})` +
capture clashes with it, and `save_template` remints. Verified by `fix_check.log` case B.

Optional hardening, same file: record the two saved designs with `_keep()` in
`test_a_write_by_the_published_handle_keeps_one_file` and in the restart test. The POST
probe shows `bp_bc43_handle_*.tres` and `bp_bc43_restart_*.tres` survive every run in
`user://blueprints`. Not the cause (reused APPDATA alone is green), but it makes the next
run's library differ from this one's.

At the source, bc61's presentation test should take `_begin()`/`_end()` (or snapshot and
restore `Ids` itself) and delete its `user://` files.

## Other full-suite failures

None. Both full runs: `tests: 37631 assertions, 0 failures`, exit 0, no `FAIL` lines.
`test_contract_requests.gd` (the CR-059/CR-060 case in the BC6 report) passed in both
runs; the ledger itself was not investigated, as instructed.

## Evidence index (`shots/bc6_template_regression/`, gitignored)

| File | Content |
|---|---|
| `alone_run1.log` | bc43 alone, fresh APPDATA: 344/0 |
| `alone_run2_reused_appdata.log` | bc43 alone, reused APPDATA: 344/0 |
| `full_run1.log`, `full_run2.log` | full suite, fresh APPDATA: 37,631/0 each |
| `runner_alone.log` | ordered runner, bc43 alone: 344/0, PRE `tmpl=0` |
| `runner_premint1.log` | counter pre-set to 1: 344/**1**, exact assertion |
| `runner_prefix.log` | all 16 files before bc43 + bc43: 6,310/0, PRE `tmpl=0` |
| `runner_seq_bc61_first.log`, `runner_seq_bc61_first_run2.log` | bc61 → bc43: 571/**1** each, exact assertion |
| `runner_seq_bc45_first.log`, `runner_seq_bc64_first.log`, `runner_seq1.log` | other orders: 0 failures |
| `bisect_bc61.log` | per-method counter: the presentation test moves `tmpl` 0 → 2 |
| `fix_check.log` | controlled A/B: today keeps `tmpl_1`; `Ids.restore({})` first remints to `tmpl_2` |
| `ordered_runner.gd`, `fix_check.gd` | evidence tools only, not tests, not discovered by `run_tests.gd` |

Reproduce the failure:

```bash
cd /d/projects/Blockscape-creator
export APPDATA="$(cygpath -w /tmp/bc6_tmpl_repro)" LOCALAPPDATA="$(cygpath -w /tmp/bc6_tmpl_repro_local)"
rm -rf /tmp/bc6_tmpl_repro && mkdir -p /tmp/bc6_tmpl_repro
"$(bash scripts/godot.sh)" --headless --path . \
  -s res://shots/bc6_template_regression/ordered_runner.gd -- bc61_workflows,bc43_templates
# ordered: 571 assertions, 1 failures
# FAIL test_bc43_templates.gd: test_a_fresh_process_write_mints_new_ids ::
#      the saved clash takes a free template id
```

## Local model

Bionic `qwen4-35b-a3b` was reachable on `127.0.0.1:1235` and was asked first, per
AGENTS.md. It ran out of tokens mid-reasoning (`finish_reason: length`) and returned no
usable answer (`local_model_answer.json`). No escalation: the diagnosis came from the
headless runs above, which are the authoritative evidence.
