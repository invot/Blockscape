# W5 GATE-REVIEW — Gate 4 coverage slack and the residual gap handoff

Lane **P (commit)** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
Grant: `systems/community/commit/ValidationGates.gd`, its lane test `tests/test_cp41_commit.gd`, and
this report/marker plus evidence. **No git operation was run.** No other lane's file was edited.

**Outcome: PASS for the Gate-4 reading, with one exact kernel handoff.** Gate 4 no longer refuses a
plan for a sub-0.5 % `uncovered` leftover (DESIGN §6.4's slack), still refuses untyped land, outside
occupancy, overlaps over 0.05 m² and area error over 0.5 %, and fails closed on anything it cannot
classify. The measured tree no longer *produces* uncovered-only leftovers: every residual failure in
the samples is an overlap/outside/area error owned by CP5.3's kernel, so the Garage scenario (2.13 %)
still refuses — correctly — and is handed off with exact block keys and areas.

## The DESIGN reading this implements

DESIGN §6.4, verbatim:

> **Coverage invariant.** For every block, `area(block) = sum(lots) + sum(gaps) + sum(paths) +
> sum(commons)` within 0.5 %, and no two items overlap by more than 0.05 m². Every test fixture
> asserts it.

DESIGN §9 Gate 4 blocks when "coverage invariant fails". So the invariant *is* a 0.5 % slack, not a
byte-exact partition: no untyped land is required beyond it. CP5.5 Bug 2 was the opposite reading in
code — `if not coverage.ok: blocking` — and `LotTiler.check_coverage().ok` is false for *any* nonzero
`untyped` list, including a millimetre-wide Clipper leftover, and for any overlap. That conflated
three different findings under one boolean.

## What changed

One file, one new helper, no new issue code, no frozen signature touched.

| File | Change |
|---|---|
| `systems/community/commit/ValidationGates.gd` | new `COVERAGE_TOLERANCE_RATIO := 0.005` (DESIGN §6.4, restated so a kernel relaxation cannot relax the gate) and `_coverage_issue(block_key, block, coverage)`; `_parcels()` calls it instead of `if not coverage.ok` |
| `tests/test_cp41_commit.gd` | 4 tests (16 assertions) for the classification |
| `agent-runs/community-planner/wave-5/W5-GATE-REVIEW.probe.gd` | new evidence probe (not a gate) |
| `agent-runs/community-planner/wave-5/evidence/w5_gate_review.json` | probe output |

`_coverage_issue()` classifies the kernel's own rows, in this order:

| Signal | Verdict |
|---|---|
| `untyped` reason `untyped_kind` / `unknown_kind` (empty or non-DESIGN item kind) | **blocking at any size** — untyped land is a schema mistake, not float noise |
| any other `untyped` reason the gate does not know | **blocking** — fail closed, so a future kernel finding cannot be laundered as tolerance |
| `outside` non-empty (item outside the block or over a hole) | **blocking at any size** — the 0.5 % slack cannot hide off-block occupancy |
| `overlaps` non-empty (> 0.05 m², DESIGN's number) | **blocking**, reason names the worst pair |
| `uncovered` total over 0.5 % of the block, or `area_error_ratio` over 0.5 % | **blocking**, reason reports the measured ratio (the 2.13 % Garage scenario) |
| `uncovered` inside the slack and nothing else | **not blocking** — the DESIGN invariant holds |

No advisory was added for a tolerated leftover, so the commit review card does not grow a new row on
every generated plan; the finding is measured and reported here and in the probe instead.

## Evidence — the four kernel scenarios

`W5-GATE-REVIEW.probe.gd` runs the real `PlanEvaluator` and the real `ValidationGates.run()` over the
CP5.5 Bug-2 repro, the Garage release scenario and the three CP5.3 fixtures
(`evidence/w5_gate_review.json`, log in `wave-5/w5_gate_review.log`):

| Case | Blocks | Kernel `ok=false` | Gate 4 blocking | Tolerated |
|---|---|---|---|---|
| `cp55_bug2_case3_mixed_alleys` | 1 | 1 | 1 | 0 |
| `cp55_scenario2_alleys` | 3 | 2 | 2 | 0 |
| `grid_150` | 4 | 0 | 0 | 0 |
| `mixed_400` | 54 | 2 | 2 | 0 |
| `courts` | 2 | 0 | 0 | 0 |

Every failing block, with what the leftover actually is:

| Block | Area error | `uncovered` | Overlap | Outside | Typed `commons` in block |
|---|---|---|---|---|---|
| `block_6d26b117` (Bug-2 repro) | 0.03 % | **0.00 m²** | 1 pair, 1.00 m² | — | 338.0 m² |
| `block_2ba21e98` (Garage scenario) | **2.13 %** | **0.00 m²** | 3 pairs, 10.51 m² | — | 37.2 m² |
| `block_a4a86021` (Garage scenario) | 0.81 % | **0.00 m²** | — | 111.25 m² | 11 512.6 m² |
| `block_250e5383/alley_a` (mixed_400) | 1.53 % | **0.00 m²** | — | 2 560.06 m² | 29 288.4 m² |
| `block_b15f463f` (mixed_400) | 1.46 % | **0.00 m²** | 1 pair, 12.13 m² | — | 2.4 m² |

A 480-case fuzz sample (60 CP5.5 boundaries × 4 patterns × alleys on/off) confirms it is not one
lucky repro:

```
W5GR sweep: cases=480 blocks=745 kernel_fail=48 gate_fail=48 tolerated=0
            uncovered_within_slack=0 uncovered_over_slack=0
            tolerated_with_commons=0 tolerated_without_commons=0 untyped_kind_blocks=0
```

**Answer to "is the residual tiny gap typed commons by CP5.3?"** Yes, and stronger: there is no
`uncovered` piece left at all in 745 sampled blocks — CP5.3's merged-subtraction + typed-`commons`
allocation holds, and every residual failure is `overlaps` / `outside` / area error. CP5.5 Bug 2's
"0.07–0.4 % gap" no longer reproduces on this tree: the case-3 block is refused for a **1.00 m²
overlap** with a 0.03 % area error, i.e. a DESIGN-forbidden double cover, not a gap. The 2.13 %
Garage case is refused for its overlaps and its area ratio, not for a slack-sized gap. So the
tolerance is defensive on today's kernel — 0 of 745 sampled blocks needed it — and is covered by
unit fixtures that construct the exact classifications.

## Residual handoff (exact, no Gate change can absorb it)

All four failing blocks are the CP5.3 follow-up's **P1 representation limit**: an item is one simple
ring, so a leftover region that contains an island comes back as a non-simple keyhole ring and the
kernel emits a second, overlapping `commons` (or a small double cover after a merge). Owner and
route unchanged: **lane P, `LotTiler` (CP1.4)** — give a `commons` an optional `holes` list, or split
an island leftover into a band + island pair. `agent-runs/community-planner/wave-5/CP5.3.followup.report.md`
§"Residual defect" already pins the family; this report adds the post-fix keys/areas above.

Gate 4 must keep refusing these: DESIGN forbids a > 0.05 m² overlap and a > 0.5 % area error, so the
right fix is the kernel, not a wider slack. The Garage scenario's current refusal string is:

```
Block 'block_2ba21e98' has lots overlapping by 3.5 m².
```

(3.5 m² is the worst pair; the three pairs sum to 10.51 m². The 2.13 % area error is also over the
0.5 % bound, so the plan stays refused even if the overlaps are fixed first.)

No contract request: the helper is private, the issue code/severity/shape are unchanged, and no
caller of `ValidationGates.run()` changes.

## Protected world pathways kept

- `CommunityTransaction._gate_world()` was not touched: a committed revision still excludes its own
  community polygon and its own parcel ids before Gate 1.
- Gate 1 (topology), Gate 2 (access) and Gate 3 (angles) were not touched.
- The zero-lot block path and the carved-zone `_block_holds_a_lot()` path were not touched; a
  zone-carved block is still not a false blocker.
- No issue code, severity or issue shape changed; `signature()` (what the commit/revise commands
  compare after a re-prepare) is unchanged in structure.
- `CommunityCommitCommand` / `CommunityReviseCommand` / `CommunityTransaction` untouched.

## Commands (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 501 scripts, 0 parse failures` |
| `bash scripts/test.sh cp41_commit` | **0** | `233 assertions, 0 failures` |
| `bash scripts/test.sh cp51_revise` | **0** | `254 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **0** | `103 assertions, 0 failures` |
| `bash scripts/test.sh cp45_presets` | **0** | `965 assertions, 0 failures` |
| `bash scripts/test.sh cp55_invariants` | **1** | `343 assertions, 7 failures` — bugs 1 and 3, both outside this grant; coverage failures fell from 569 to **215**; scenario 2 still refused (kernel, above) |
| `-s wave-5/W5-GATE-REVIEW.probe.gd` | **0** | `PROBE OK`, tables above |

The four new tests (in `test_cp41_commit.gd`):

| Test | Proves |
|---|---|
| `test_gate_four_tolerates_a_float_grid_gap_within_the_design_slack` | a 0.5 m² / 0.17 % clipped-wedge leftover raises no blocking issue while the kernel still reports it |
| `test_gate_four_fails_closed_on_untyped_kind_items_at_any_size` | a 0.2 m² item with `kind ""` blocks (0.07 %), and a 0.2 m² `"parking"` item blocks, with the kind named |
| `test_gate_four_blocks_a_gap_beyond_the_design_slack` | a 2.1 % gap still blocks and the reason reports `2.1%` |
| `test_gate_four_keeps_outside_and_overlap_blocking_within_the_slack` | a 0.03 %-of-area tab outside the block blocks as `outside`; a 0.4 m² overlap blocks as `overlapping` while the summed area is inside the slack |

`cp41_commit` fails without the helper (the tolerated-gap test reports `coverage_incomplete` for the
0.17 % strip); the other three would fail if the slack were applied as a blanket ignore.

## Known gaps / NOT RUN

- The sweep covers 60 of CP5.5's 300 fuzz boundaries (480 of 2,400 cases) to keep the run short; the
  full-suite numbers above come from CP5.5's own run. CP5.5's coverage oracle calls
  `LotTiler.check_coverage().ok`, so its 215 failures still conflate overlap/outside with gaps; that
  file is QA's and was not edited.
- The 2.13 % Garage scenario still cannot commit; that is the kernel handoff, not a Gate gap.
- No windowed check applies (headless gate/commit work); nothing visual changed.
- `W5-GATE-REVIEW.probe.gd` prints the kernel's pre-existing
  `ERROR: Convex decomposing failed!` lines from `LotTiler._simple_parts()`; they are kernel
  diagnostics, unrelated to this change and present in `cp55_invariants` too.
