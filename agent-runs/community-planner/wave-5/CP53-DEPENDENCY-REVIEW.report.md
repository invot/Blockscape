# CP53-DEPENDENCY-REVIEW — option 1 in `tests/test_cp53_perf.gd`

Scope: **`tests/test_cp53_perf.gd` only.** No production file edited (`PlanEvaluator`,
`LotTiler`, `BlockExtractor`, the session are untouched), no golden, `PLAN_SHAPE` value or Gate 4
pin changed, no fuzz run, no git writes.

**Result: `scripts/test.sh cp53_perf` → 131 assertions, 11 failures, exit 1** (was 118 / 12). The
owned failure is gone and the drag test now passes on all three fixtures. The 11 left are the
pinned goldens / `PLAN_SHAPE` / Gate-4 expectations that the wave-5 geometry passes moved; §4 lists
them exactly and §5 records one determinism caveat about the `mixed_400` row.

---

## 1. What the invariant is now

The old line counts every re-tiled key against `dirty_block_keys`, which cannot be right for a key
that did not exist before the gesture (CP53-DEPENDENCY: the offender is `remnant_66a14deb`, a
0.69 m² three-point wedge that replaced the 17.84 m² `remnant_34ee5efd`; 17.15 m² of that land was
swept into the moved collector band, 0.00 m² lost). Option 1 splits it into the three claims that
are actually true, and keeps each strict:

| Assertion | What it catches |
|---|---|
| **every re-tiled block that already existed touches a moved edge** — `retiled ∩ keys(cold) ⊆ dirty` | a stale reuse: an affected block that kept its old tiling |
| **every new block key is tiled** — `keys(result) \ keys(cold) ⊆ retiled` | a new region silently served from some cache entry |
| **the new block is new geometry, not a re-ordered copy of a before-ring** — point-set comparison, winding/start-vertex independent | "rotation-only" or "winding-only" churn being counted as a change (measured: none exists in this fixture) |

`dirty_block_keys` stays exactly as it is on the production side; it is a frontage/edge-keyed
diagnostic, so a remnant (`"loop": {}`) is deliberately not asserted into it. The comment in the
test records the measured geometry so the exemption cannot be misread as "remnants are churn".

Per fixture the loop adds: the two set claims (all three fixtures), the new-ring check and the
per-new-block item comparison (only where a new key exists — `grid_150`'s remnant; `mixed_400` and
`courts` produce no new key under their drag).

## 2. Warm equals fresh cold, remnant included

The drag test now ends with all three paths on the same result:

```
fresh := PlanEvaluator.evaluate(drag)            # cold
warm  := PlanEvaluator.evaluate(drag, result)    # warm over the drag result
```

* `_signature(result) == _signature(fresh)` (kept from before)
* `_report(warm)["tile_calls"] == 0` — a second pass reuses every block
* `_signature(warm) == _signature(result)` — byte-identical, so the plan is path-free
* for each new block: `_block_items(warm, key) == _block_items(fresh, key)` — ordered
  `key|polygon` rows, so the new remnant's one `commons` item is identical warm and cold, not just
  equal in area.

The item comparison is what makes "including remnant" checkable: the remnant is the only new block
on the fixture, and it is the one key whose tiling has no previous entry to fall back on. Measured
for `grid_150`: `remnant_66a14deb/commons_0` at 0.6875 m², identical in both passes; the warm pass
over the drag result reuses all 3 blocks (`tile_calls 0`) and equals both the drag result and a
fresh cold evaluation.

`mixed_400` (27 blocks) keeps its "the drag does not re-tile the whole plan" claim, and its drag
re-tiles only keys that are in the dirty set (0 existing-without-touch).

## 3. Why the earlier reading of the failure is not weakened

Nothing was relaxed to get green:

* the existing-without-touch direction is the one that catches stale reuse, and it is still a
  strict equality against an empty list (fails with the exact key names);
* new keys are still required to be tiled, with the same exact-empty-list form;
* the new-geometry check forbids the one loophole a key-set rule could hide (a re-started or
  reversed ring being treated as a new region);
* `_signature` equality against a fresh evaluation, the Shift/snap assertions, per-block Gate 4 in
  `test_items_partition_each_blocks_buildable_area`, `PLAN_SHAPE` and the three golden constants
  are untouched (still red — see §4 — by design, for the geometry lane).

## 4. Exact remaining failures (all pre-existing pins, none owned here)

```
COVERAGE grid_150: 0 of 3 blocks fail, worst 0.0001, 0 overlap pairs
COVERAGE mixed_400: 0 of 27 blocks fail, worst 0.0009, 0 overlap pairs
COVERAGE courts: 0 of 4 blocks fail, worst 0.0001, 0 overlap pairs
FAIL  test_items_partition_each_blocks_buildable_area :: mixed_400: only the three pinned blocks fail Gate 4: got [], want ["block_b15f463f"]
FAIL  test_golden_hashes_are_unchanged_after_the_optimisation :: grid_150 keeps its golden hash: got 108040-97c735fd-b8f40aa1, want 111826-bd3bcab8-79589cf2
FAIL  test_golden_hashes_are_unchanged_after_the_optimisation :: mixed_400 keeps its golden hash: got 904774-c2b26964-c779a816, want 1185655-95c76c02-a160d976
FAIL  test_golden_hashes_are_unchanged_after_the_optimisation :: courts keeps its golden hash: got 99859-b75cc9be-2b75db52, want 79787-47e3e95f-437d2a27
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: grid_150: the lot count is unchanged: got 48, want 53
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: grid_150: the block count is unchanged: got 3, want 4
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: mixed_400: the lot count is unchanged: got 535, want 754
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: mixed_400: the block count is unchanged: got 27, want 54
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: courts: the lot count is unchanged: got 30, want 27
FAIL  test_the_plan_shape_did_not_move_with_the_fixes :: courts: the block count is unchanged: got 4, want 2
FAIL  test_a_live_job_is_not_cancelled :: and the result is the golden plan: got 99859-b75cc9be-2b75db52, want 79787-47e3e95f-437d2a27
tests: 131 assertions, 11 failures
```

9 of the 11 are the three golden constants and the six `PLAN_SHAPE` numbers (all still at their
pre-wave-5 values), 1 is the `mixed_400` Gate-4 key pin, 1 is the `courts` golden repeated by
`test_a_live_job_is_not_cancelled`. Nothing here is a behavioural assertion: the slow-tier gate
reports `0 of 3`, `0 of 27`, `0 of 4` blocks failing Gate 4 on the current tree. They stay as they
are until the geometry lane re-records them from a clean seeded gate, as instructed.

## 5. One determinism caveat on the `mixed_400` row (not caused by this edit)

The run immediately before this edit (`cp53_dependency_test.log`) reported
`COVERAGE mixed_400: 1 of 27 blocks fail, worst 0.1440` and golden
`901416-b3ec6a68-ae4a2caa`; the current tree reports `0 of 27`, `worst 0.0009`, and
`904774-c2b26964-c779a816`. I could not reproduce the earlier numbers afterwards: five fresh
processes and two full `test.sh cp53_perf` runs all give `0 of 27 / 0.0009 / 904774`.

It is not an effect of the added passes. `CP53-MUTATION.probe.gd` takes a deep copy of the cold
result, then runs incremental, warm and fresh evaluations of the drag, and compares the cold
result each time — signature, per-stage signatures and the Gate-4 worst error are identical for all
three fixtures (`same=true`, `stages_moved=[]`, `worst 0.1440`-class drift absent):

```
MUT mixed_400 baseline        sig=904774-c2b26964-c779a816 worst=0.0009 lots=899
MUT mixed_400 after_incremental sig=904774-c2b26964-c779a816 same=true stages_moved=[]
MUT mixed_400 after_warm        sig=904774-c2b26964-c779a816 same=true stages_moved=[]
MUT mixed_400 after_fresh_cold  sig=904774-c2b26964-c779a816 same=true stages_moved=[]
```

The test file cannot influence a cold evaluation — the diff adds no call to `_cold_result`,
`_snapshot` or `PlanEvaluator.evaluate` before the cold result exists; the new calls run inside the
drag test. So the earlier `901416 / 0.1440 / ["block_31149304"]` reading is either a stale
pre-compile in that run or a generation-side ordering effect that has since settled. **I am
flagging it, not claiming it fixed:** if the `mixed_400` Gate-4 pin is to be re-recorded, the
geometry lane should confirm `904774` across several processes first, because the previous reading
of that fixture was the one MIXED-FINAL pinned.

## 6. Checks run

| Command | Result |
|---|---|
| `bash scripts/check.sh res://tests/test_cp53_perf.gd` | **OK**, 1 script, 0 parse failures |
| `bash scripts/test.sh cp53_perf` | exit 1 — **131 assertions, 11 failures** (§4) |
| `CP53-MUTATION.probe.gd` (`-s`, headless) | cold result unchanged by incremental/warm/fresh on all three fixtures |

No full-suite run and no fuzz (per instruction). Error output in the log is the known
`Convex decomposing failed!` advisory from `LotTiler._convex_parts`, present before this change.

## 7. Files

* `tests/test_cp53_perf.gd` — the only file changed: the drag invariant split into the three
  claims of §1, warm/fresh assertions of §2, and four helpers (`_block_key_set`, `_block_ring`,
  `_same_point_set`/`_point_set`, `_block_items`).
* `agent-runs/community-planner/wave-5/cp53_dependency_review_test.log` — the run in §4.
* `agent-runs/community-planner/wave-5/CP53-MUTATION.probe.gd` / `cp53_mutation_probe.log` — the
  mutation check in §5.

## 8. Contract requests

**None.** Test-only change; no signature, schema or production behaviour touched.
