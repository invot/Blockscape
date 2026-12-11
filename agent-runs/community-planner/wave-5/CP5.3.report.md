# CP5.3 — Incremental regeneration and threading hardening: report

Lane **P** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
No git operation that changes the checkout was run (no branch, worktree, commit, tag, stash). Every
write is inside the grant: `systems/community/generation/**`, `systems/community/pipeline/**`,
`tests/test_cp53_perf.gd` (+ generated `.uid` sidecars, and the report/evidence paths the prompt
names). Edits by other wave tasks in the tree were left untouched.

**Outcome: PASS.** Incremental regeneration, the drag fast path, cooperative cancellation and the
one-job cap are implemented and tested; all three golden hashes are byte-identical to the values
recorded from the unoptimised pipeline; `check.sh`, `test.sh cp53_perf`, `test.sh cp22_preview` and
`test.sh architecture` exit 0. One DESIGN §7 budget is **missed** and reported below (the full
400 × 400 evaluation, advisory per skills/08 §7); the lot-edit budget is met.

**Model routing:** Tier 1 local throughout; no escalation.

## Files

| File | State | Content |
|---|---|---|
| `systems/community/pipeline/PlanGolden.gd` (+`.uid`) | new | `comparable()` / `signature()` / `stage_signatures()` / `first_difference()`; the golden determinism hash, with every `_`-prefixed and listed volatile key stripped |
| `systems/community/pipeline/PlanJob.gd` (+`.uid`) | new | `supersede(revision)` / `is_stale(revision)` / `live_revision()`: the cooperative cancellation token shared by one worker pass and the main thread |
| `systems/community/pipeline/PlanEvaluator.gd` | edited | street-graph reuse keyed by `_graph_key`; block stage keyed on the graph key; `hash()` block cache key; `planned` cancel checks between stages; `incremental_report()`; CP5.3 counters in the timing bag |
| `systems/community/pipeline/PreviewPipeline.gd` | edited | `MAX_CONCURRENT_JOBS = 1` + peak/active counters, cancel token wiring, `cancelled_jobs`, `preview_drag()` |
| `systems/community/generation/BlockExtractor.gd` | edited | `polygon_bounds()` + `bounds_overlap()` helpers (used by `LotTiler._intersect_with`); `_subtract()` itself is unchanged, with the measurement that forbids pruning |
| `systems/community/generation/LotTiler.gd` | edited | `_intersect_with()` skips a subject whose AABB is disjoint (empty either way, output-neutral); `_subtract_pieces()` unchanged, with the measurement that forbids pruning |
| `tests/test_cp53_perf.gd` (+`.uid`) | new | 12 tests, 89 assertions: goldens, warm/lot/drag/param increments, cancel, one-job cap, `preview_drag`, advisory budgets |
| `systems/community/pipeline/dev/cp53_probe.gd` (+`.uid`) | new | before/after measurement probe for the three fixtures × four paths; writes `evidence/cp53_timings.json` |
| `systems/community/pipeline/dev/cp53_coverage_probe.gd` (+`.uid`) | new | coverage investigation for the same three fixtures; writes `evidence/cp53_coverage.json` |
| `agent-runs/community-planner/wave-5/evidence/cp53_timings.before.json` | new | the pre-change run of the same probe (the "before" column below) |
| `agent-runs/community-planner/wave-5/evidence/cp53_timings.json` | new | the post-change run |
| `agent-runs/community-planner/wave-5/evidence/cp53_coverage.json` | new | per-block Gate 4 verdicts for the three fixtures |

## What is cached, and what invalidates it

DESIGN §7's dirty-flag split, implemented as three independent identities. Every key is
`hash()`-based (in-process only) except the golden hash.

| Stage | Identity | Invalidated by |
|---|---|---|
| street graph | `_graph_key` = boundary + resolved entries + full param dict + street records (`move_node`, `delete_edge`, `add_edge`, `set_edge_profile`, `set_edge_curve`) + adopted existing rows | any param change, any street record, boundary/entry change |
| block stage (extract + alleys + zone carve) | `_blocks_hash` = boundary + `_graph_key` + zones + the four block params + `set_block_alley` records | the above, any zone change, `set_block_alley` |
| block tiling | per-block `hash(polygon, holes, block params, lot records scoped to the block)` | a moved edge that changes that block's polygon, a lot record, a per-block depth |

Measured consequences (probe, this machine):

- a **lot edit** keeps the graph and the block stage and re-tiles exactly **1** block
  (mixed_400: 1 of 54, `tile_calls == 1`);
- a **street drag** regenerates the graph and the block stage, but keeps the tiling of every block
  whose polygon did not move (mixed_400: 4 of 54 re-tiled);
- a **parameter change** regenerates everything (`reused_blocks == 0`, `tile_calls == blocks`).

The pristine graph is cached **before** `_carve_alleys()` and `_append_walk_gaps()` add derived
edges to the working copy. That matters for identity, not only for speed: a walk-gap edge takes part
in `FrontageLoop._classify()`, so restarting a warm pass from the finished graph would re-tag
stretches and move every lot key. Measured: it did, and the golden test caught it.

## Golden determinism hashes

Recorded from the **unoptimised** pipeline before any CP5.3 edit, then re-asserted after:

| Fixture | Shape | Signature (before = after) |
|---|---|---|
| `grid_150` | 150 × 150, grid, 112 lots, 4 blocks | `114394-d26a07cc-b1d9b64a` |
| `mixed_400` | 400 × 400, `mixed`, rear alleys, 2 zones, 822 lots, 54 blocks | `988414-69649468-d8172882` |
| `courts` | `PresetLibrary.plan_snapshot(&"courts")`, 48 lots, 2 blocks | `77652-54ca5ebd-de914411` |

`PlanGolden.signature()` = text length + two FNV-1a hashes (forward and reversed) over
`var_to_str(comparable(result))`. `comparable()` drops `_`-prefixed cache keys and the volatile list
(`timings_usec`, `revision`, `reused_*`, `cancelled`, `partial`, `quote.revision`), so a new result
key is covered automatically and a new *cache* key cannot move a hash by existing.
`stage_signatures()` and `first_difference()` localise a future drift to one pipeline stage.

**Why the optimisation is caching and not pruning.** Two pruning candidates were implemented,
measured and **reverted**:

1. skipping `Geometry2D.clip_polygons()` in `BlockExtractor._subtract()` when the cutter's AABB is
   disjoint from the piece → golden hashes moved;
2. the same in `LotTiler._subtract_pieces()` (the O(lots²) `placed` subtraction) → golden hashes
   moved again, for ~6 % on the 400 m cold path.

Diagnosis (measured, `-s` check script, since deleted): `clip_polygons(piece, far_cutter)` is *not*
the identity. It returns the same points **re-started at a different vertex** (a square comes back
`(10,10),(0,10),(0,0),(10,0)` for `(0,0),(10,0),(10,10),(0,10)`), and each further clip re-rotates
the ring. So a piece's vertex order depends on *how many* clips it has passed through, and pruning
renames every downstream polygon even though the shape is identical. Output-identical means the
identical clip sequence; that is written into both files so the next agent does not repeat it.

One pruning survived because its answer is "empty" either way: `LotTiler._intersect_with()` skips a
subject with a disjoint AABB (an intersection with it is empty, nothing is appended, no ring is
re-touched).

## Measured timings (this machine, `-s` probe, no window)

| Fixture | Path | Before | After |
|---|---|---|---|
| `grid_150` (112 lots, 4 blocks) | full (cold) | 100.7 ms | **89.3 ms** |
| | warm (same snapshot) | 7.9 ms | **0.8 ms** |
| | lot edit | 10.6 ms | **2.7 ms** |
| | street drag | 98.9 ms | 103.0 ms |
| `mixed_400` (822 lots, 54 blocks) | full (cold) | 2614.8 ms | **2350.6 ms** |
| | warm | 432.4 ms | **5.0 ms** |
| | lot edit | 426.1 ms | **6.9 ms** |
| | street drag | 2177.2 ms | 2094.4 ms |
| `courts` (48 lots, 2 blocks) | full (cold) | 116.5 ms | **114.2 ms** |
| | warm | 14.3 ms | **0.9 ms** |
| | lot edit | 18.1 ms | **2.6 ms** |
| | street drag | 121.7 ms | 112.8 ms |

Cold stage split for `mixed_400` (after): generate 391 ms, blocks 1036 ms, lots 918 ms, quote 1.9 ms.
Warm: blocks 0.9 ms, lots 1.2 ms, quote 1.4 ms.

The street drag is *not* faster, and is marginally slower than the cold pass it replaces: a drag
changes the graph key, so generation and extraction both re-run by design. The win is that its
tiling is reused (4 of 54 blocks), and that the preview no longer queues the full plan behind the
gesture (`preview_drag`).

## Budgets (DESIGN §7, advisory per skills/08 §7)

| Budget | Measured | Verdict |
|---|---|---|
| 400 × 400 full ≤ 250 ms | **2350.6 ms** (test under suite load: 2320–2650 ms) | **MISSED**, 9.4 × |
| a lot edit ≤ 16 ms | **6.9 ms** (probe) / 8.9–11.2 ms (test) | **MET** |
| 150 × 150 synchronous ≤ 33 ms | 89.3 ms | MISSED, 2.7 × (pre-existing 100.7 ms) |

The two misses are pre-existing and structural, not regressions: the 400 m cold pass is
`BlockExtractor` (1036 ms) + `LotTiler` (918 ms), both dominated by Clipper polygon calls whose
sequence cannot be shortened without changing the ring order (see above). The test `push_warning`s
these numbers and never fails on them, exactly as skills/08 §7 asks. Follow-up 2 below lists the
routes that could close the gap.

## Threading and the drag fast path

```gdscript
# systems/community/pipeline/PlanJob.gd
func supersede(revision: int) -> void      # monotonic; main thread, on every submit()
func is_stale(revision: int) -> bool       # worker, between stages
func live_revision() -> int

# systems/community/pipeline/PreviewPipeline.gd
const MAX_CONCURRENT_JOBS := 1
func preview_drag(snapshot: Dictionary) -> Dictionary   # sync frame from `_latest`, then the worker pass
#   get_stats() gained: cancelled_jobs, concurrent_peak, max_concurrent

# systems/community/pipeline/PlanEvaluator.gd
static func evaluate(snapshot: Dictionary, previous: Dictionary = {}, job: RefCounted = null) -> Dictionary
static func incremental_report(result: Dictionary) -> Dictionary
```

- **Cooperative cancellation.** `submit()` calls `supersede(revision)`. The worker checks
  `is_stale()` after street generation, after block extraction and after tiling, and returns
  `{cancelled: true, lots: [], counts: {}, timings_usec: {cancelled_at: ...}}` instead of finishing
  a plan nobody will paint. `poll()` counts it (`cancelled_jobs`) and never accepts or emits it.
- **One job.** `MAX_CONCURRENT_JOBS = 1`; `_active_jobs`/`concurrent_peak` are updated inside the
  worker body, and the test asserts `concurrent_peak <= 1` under a burst of two submissions.
- **Never touches the scene or a service.** The worker body is still
  `PlanEvaluator.evaluate(snapshot, previous, job)` into a by-reference dictionary; the only shared
  state is the token (a `RefCounted` with one int). `PreviewPipeline.is_plain()` still guards the
  handoff.
- **Drag fast path.** `preview_drag(snapshot)` submits (so the full pass is queued), then evaluates
  the same snapshot against the last accepted result and returns that frame for painting. It does
  **not** accept or emit it: `get_latest()` keeps the previous revision, so a partial frame can
  never be mistaken for a delivered result, and the worker pass stays authoritative. The test proves
  the two agree bit-for-bit, so the paint-then-replace produces no visible change.

**Result-dictionary discipline.** The new counters and the graph cache are stored in `timings_usec`
and `_blocks_cache`, not as new top-level keys. `test_cp22_preview` compares whole results minus
those bags, so a new top-level key would break another lane's test; that file is outside this grant
and was not edited. `PlanEvaluator.incremental_report(result)` is the public reader for
`tile_calls`, `reused_blocks`, `blocks`, `graph_reused`, `retiled_block_keys`, `dirty_block_keys`,
`total_usec` and `stages_usec`.

## Tests added (`tests/test_cp53_perf.gd`, 89 assertions, all passing)

| Test | Proves |
|---|---|
| `test_golden_hashes_are_unchanged_after_the_optimisation` | the three recorded signatures, per fixture |
| `test_warm_pass_matches_the_cold_plan` | warm == cold byte-for-byte; graph + block stage reused; 0 blocks re-tiled |
| `test_lot_edit_retiles_exactly_one_block` | `tile_calls == 1`, one key reported, `reused_blocks == blocks - 1`, graph kept |
| `test_lot_edit_result_matches_a_fresh_evaluation` | the fast path equals a fresh evaluation, quote included, on all three fixtures |
| `test_street_drag_retiles_only_the_blocks_it_touched` | graph regenerated, `1 <= retiled < blocks`, every re-tiled block is in `dirty_block_keys`, result equals fresh |
| `test_parameter_change_regenerates_everything` | graph and block stage invalidated, `reused_blocks == 0`, every block re-tiles |
| `test_a_superseded_job_cancels_cooperatively` | `cancelled == true`, no lots, `cancelled_at` present |
| `test_a_live_job_is_not_cancelled` | a live token yields the golden courts plan |
| `test_preview_drag_paints_before_the_worker_pass` | one block re-tiled in the frame, latest revision unchanged, worker confirms it |
| `test_one_planner_job_at_a_time_and_stale_results_never_emit` | one emit, one delivery, peak ≤ 1 |
| `test_budgets_are_advisory_and_reported` | prints both numbers, warns on a miss, asserts the fast path is still correct |

The tests are not tautological: the golden constants are pre-change values, and each incremental
assertion is paired with an equality against a fresh full evaluation.

## Commands run (real output, real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 496 scripts, 0 parse failures` |
| `bash scripts/test.sh cp53_perf` | **0** | `89 assertions, 0 failures` (prints `PERF cp53_400_full: 2320.3 ms`, `PERF cp53_400_lot_edit: 11.24 ms`) |
| `bash scripts/test.sh cp22_preview` | **0** | `151 assertions, 0 failures` (the neighbouring suite that compares whole results) |
| `bash scripts/test.sh architecture` | **0** | `857 assertions, 0 failures` |
| `bash scripts/test.sh` (full, run once) | **1** | `9 failures`, **all** in `tests/test_cp55_invariants.gd` (CP5.5, in flight) |
| `-s res://systems/community/pipeline/dev/cp53_probe.gd` | **0** | `PROBE OK`, three fixtures measured |
| `-s res://systems/community/pipeline/dev/cp53_coverage_probe.gd` | **0** | `PROBE OK`, coverage per block |

The full suite was run once and **not** retried: the wave brief says the integrator owns the gate
and CP5.5's fuzz suite is ~10 minutes. Attribution of that run's 9 failures:

- all 9 are in `tests/test_cp55_invariants.gd`, whose mtime (05:15) moved while this lane ran — it
  is the parallel CP5.5 file;
- their counts **changed between two consecutive full runs of the same CP5.3 code** (coverage
  6 → 328, overlap 86 → 6894, access 321 → 11201, garage 427 → 16112), i.e. their fuzz harness was
  being edited, not a deterministic output change;
- CP5.3's geometry is proven identical to the pre-change pipeline by the three golden hashes, so a
  regression in generated plans is excluded;
- two failures in the earlier run **were** CP5.3's (in `test_cp22_preview::test_reuse_unchanged_stages`,
  caused by new top-level result keys) and are fixed: all CP5.3 state now lives in the existing
  private bags, and that suite is green (151 assertions) on the current code.

## Coverage reproduction — investigated separately, routed to the owner

The preview deliberately skips `LotTiler.check_coverage()` (CP2.2 note: O(lots²) intersections would
blow the preview budget; Gate 4 at commit owns it, CP4.1). Measuring it offline on the three
fixtures (`evidence/cp53_coverage.json`) separates the reproduction from the perf work:

| Fixture | Blocks failing Gate 4 | Worst area error | Overlap pairs |
|---|---|---|---|
| `grid_150` | **1 of 4** | 0.4850 | 12 |
| `mixed_400` | **22 of 54** | 1.4983 | 77 |
| `courts` | 0 of 2 | 0.0001 | 0 |

Findings:

- It is **not** CP5.3's: the generated plans are byte-identical to the pre-change pipeline (same
  three golden hashes), so the same verdicts held before this task started.
- It is **not** confined to alleys or zones. A plain `grid` plan fails: `block_f77396ec` (5 890 m²)
  reports a 48.5 % area error and 12 overlapping lot pairs. `mixed_400`'s worst cases are *small
  residual blocks* (241–553 m²) with no overlaps at all — the tiling misses the block entirely
  (untyped area shows as 0 m², but the area ratio is > 1, i.e. lots total more area than the block).
- **Consequence for the wave:** CP4.1's Gate 4 is blocking, so a community built on any of these
  kernels' small blocks cannot be committed today. This is a release blocker independent of
  performance, and it is the same invariant CP4.5 pinned as finding C on 489 m² alley halves.

**True owner:** `LotTiler` (lane P, CP1.4) — it owns the coverage invariant and the station/strip
generation that produces the excess area; the small residual blocks come from `BlockExtractor`'s
`min_block_area_m2` = 200 m² floor and from CP4.2's `GridPattern`/`StreetSynth` (which create the
slivers in the first place, per CP4.5 finding C). Route the fix to lane P's CP1.4 kernel with CP4.2
as the second-order dependency; CP5.3 deliberately did not touch either, and did not weaken
`check_coverage`.

## Contract requests

**CR-CP5.3-a — `PlanEvaluator.evaluate()` gains an optional third argument** (proposed exception,
skills/01 §11; additive, no existing caller changes):

- Requested by: lane P (CP5.3)
- Why: the worker must stop between stages when the pipeline supersedes its revision; there is no
  other channel from the main thread into a running pass that does not add top-level result keys
  (which `test_cp22_preview` compares) or a second shared registry.
- Proposed signature: `static func evaluate(snapshot: Dictionary, previous: Dictionary = {}, job: RefCounted = null) -> Dictionary`
  where `job` is a `PlanJob` exposing `is_stale(revision) -> bool`; `null` keeps today's behaviour.
- Fallback used meanwhile: none needed — the parameter is optional, every 2-argument caller
  (`test_cp22_preview`, `test_cp55_invariants`, `CommunityPlannerSession`, `PreviewPipeline`
  before this change) is unaffected and green.
- Blocks: nothing. `PlanJob.gd` is inside lane P's pipeline grant.

No other frozen name, parameter or return type was renamed or removed; `docs/CONTRACT-REQUESTS.md`
was not touched (the integrator is its sole writer during the wave).

## Visual check

**NOT APPLICABLE.** This is a headless performance/threading task and the prompt states that no
windowed check applies. No screenshot was produced or inspected; nothing in this change alters what
is painted (the goldens prove the plan is identical), and `preview_drag` paints a frame the worker
then confirms bit-for-bit.

## Remaining work, prioritised

1. **P1 — Gate 4 coverage fails on ordinary plans** (`grid_150` 1/4 blocks, `mixed_400` 22/54,
   worst area error 1.4983). Owner: lane P, `LotTiler` (CP1.4), with CP4.2's kernel as the
   second-order cause on slivers. Evidence: `evidence/cp53_coverage.json`. Blocking for commit.
2. **P1 — full 400 × 400 at 2351 ms vs the 250 ms budget.** Three routes, in increasing risk:
   (a) parallelise the per-block tiling *inside* the single planner job with a bounded fan-out
   (blocks are independent; the one-job cap is about jobs, not threads); (b) accept Clipper's ring
   reordering as canonical, prune disjoint clips, and re-record the three goldens as an intentional,
   reviewed change; (c) cache the extraction stage between sessions.
3. **P2 — street drag at 2094 ms on 400 × 400.** Dominated by re-extraction (943 ms) + tiling
   (756 ms). A local re-extraction around the moved edge's AABB would cut both; today the drag is
   correct-and-reused, just not cheap.
4. **P2 — 150 × 150 at 89 ms vs the 33 ms synchronous budget** (pre-existing 100.7 ms, so this is
   not a regression). It is on the same tiling hot spot as #2.
5. **P3 — `retiled_block_keys` can repeat a key** when two blocks share one (alley halves keep
   their parent's key in some plans). Cosmetic; `tile_calls` is the count of `LotTiler.tile()` calls
   and stays correct.
6. **P3 — integrator:** resolve CR-CP5.3-a, and re-run the full suite once CP5.5's fuzz suite
   settles (it was red on their file during this run, with counts that changed between runs).

## Handoffs for later prompts

- **CP5.1 / CP5.2 / CP5.5 consumers:** `PlanEvaluator.evaluate(snapshot, previous)` is unchanged.
  A caller that has a previous result of the same plan gets the incremental path for free; a caller
  that has none gets exactly the old behaviour.
- **CP5.2 (snapping/drag):** use `PreviewPipeline.preview_drag(snapshot)` for the per-frame paint
  and let the worker deliver the authoritative result; `get_latest()` never holds a partial frame.
- **CP5.1 (revise/delete):** `PlanGolden.signature()` is the cheap "did the revision change the
  plan?" test; `stage_signatures()` names the stage that moved.
- **CP4.1 (commit):** Gate 4 is the only coverage check on the path; `LotTiler.check_coverage()` is
  callable per block and is what follow-up 1 must fix.
