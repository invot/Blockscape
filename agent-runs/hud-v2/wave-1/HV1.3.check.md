# HV1.3 reviewer check

Reviewer run 2026-12-13, main at e93d84d then the fix commit, D:\projects\Blockscape. Prompt
(`docs/hud-v2/prompts/HV1.3.prompt.txt`), report, code and suite checked.

**Verdict: PASS** — the first review returned FAIL for the missing prompt fixture, the missing
CP55 matrix and two false report claims. The tests are now added and the report is corrected. No
product code changed.

## Checks run

- `bash scripts/test.sh hv13_commit_quality` → exit 0, **848 assertions**, 0 failures (184
  before this review; 84 at the task's own run).
- `bash scripts/check.sh` → exit 0, 519 scripts, 0 parse failures.
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- The other HUD suites in the same pass: `hv11_regions` 146/0, `hv12_outline_tools` 84/0,
  `hv14_tools` 17/0, `hv15_preview` 27/0, `hv21_catalog` 282/0, `hv41_release` 1,166/0, all exit 0.
- The full gate was not run in this task (the user runs it separately).

## Gaps from the first review, and their closure

- **The prompt's 1 m² / 5 m² / 34 m² fixture was missing.** Closed by
  `test_the_one_five_thirty_four_square_metre_fixture_merges_to_none`. A 60 m × 4.8 m block with
  explicit front stations makes lots of 1.00, 5.00 and 34.0 m² through `tile_with_stations`
  (asserted before the merge), then `LotTiler.tile` merges all three away (no lot within 2 m² of
  any of the three survives), the block still covers itself with no overlaps or untyped land, and
  the total frontage is kept within 0.5 m.
  - One 22.8 m² wedge stays. It is not one of the fixture's lots; dropping its station would leave
    untyped land, and the code's bound is two. The test asserts the count stays at or under
    `left <= 2` and prints the number in the assertion text.
- **The CP55 matrix id check was missing.** Closed by
  `test_the_cp55_fixture_matrix_names_no_internal_ids`: the four `EDGES_0/3/113/163` fixtures and
  `_scenario_two_plan` from `tests/test_cp55_repro.gd` go through
  `to_snapshot` → `PlanEvaluator.evaluate` → `ValidationGates.run`/`annotate`. Every annotated
  reason is asserted free of `(block|lot)_[0-9a-f]` ids and to carry `group`, `group_label` and
  `focus`.
- **The manual-lot skip had no test.** Closed by `test_a_manual_sliver_is_never_merged`:
  `LotTiler._sliver_station` returns −1 for a lot with `manual = true`
  (`LotTiler.gd:455-463`).
- **Report claims corrected** (`agent-runs/hud-v2/wave-1/HV1.3.report.md`):
  - The task's run was 84 assertions, not 184; the report now says so and names the current 848.
  - The delivered id loop used `courts` + `grid`, and `grid` is not a preset id, so that half
    built no plan; the report now says that, and that Wave 3 changed it to `alley_grid`.
  - The end-to-end sliver bound is `left <= 2`, not "none"; the report now says that.

## Claims that held (unchanged from the first review)

- `_sliver_station` merges into the smaller neighbour, pinned lots are kept with one advisory,
  and the generated plans are checked for ids, group/label/focus presence, the pruned note once as
  info, grouping and sorting, and same-seed determinism.
- No product code changed for this review; the merge logic is the delivered code.

## Remaining notes (not gaps)

- The station-level merge bound is still a heuristic; the fixture covers the prompt's three sizes
  and the two-sliver allowance, not every shape of block.
- `_is_manual` is now tested directly; an end-to-end manual lot on a plate is not.
