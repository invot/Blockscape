# W5 checkpoint — stack-overflow regression, case 31, and the cp53 coverage fix

Four updates. §1 is the original freeze; §4 supersedes everything and is the current state.

| Update | Kernel md5 | Status |
|---|---|---|
| §1 (13:07) | `a8a83b78fbe94ff2793f652604c40ed2` | superseded |
| §2 | `7fe128019767272d75a66bcb51718291` | superseded |
| §3 | `7fe128019767272d75a66bcb51718291` | superseded (same bytes, re-verified) |
| §4 (current) | `6f34b82e78ac100e65b5c2e6cc78f853` | **frozen** |

---

# §1 — stack overflow + case 31 (superseded)

Written 2026-12-11 after the live six-land replay regression
(`_land_pieces` -> `_residual_parts` -> `_buildable_region` -> `_land_pieces`).

## What the regression was

The build behind `C:/Users/invot/AppData/Local/Temp/blockscape-wave5-six-land-repros.log` had
`LotTiler.gd` md5 `e5a106720c2b095dca036b459073d3bf`, whose `_residual_parts()` called
`_buildable_region(outer, holes)` for its subject. That closes the cycle above; the log shows 269
`Stack overflow` events on that build. Broken structurally by:

1. **`_base_land(outer, holes)`** — stage-1 only, no recovery callback, safe from any stage.
2. **`_land_pieces()`** = `_base_land()` + one `_residual_parts()` top-up, so the recovery only
   ever receives rings, never a region query.
3. **`_residual_parts()`** documents a leaf contract and starts from the `outer` it is handed.

## Case 31 (`block_3bde6ab7`)

`check_coverage()` measured the leftover against the **raw** block ring. That block's outer is
self-touching, so subtracting the merged items from it handed back a 5.04 m² patch that
`commons_37` (2.9666 m²) + `commons_38` (2.0325 m²) covered almost exactly. The subject is now the
same land the items were clipped against (`_buildable_region`), which returns `[outer]` unchanged
for a simple ring, so clean blocks keep their exact clip sequence.

- `case=31 grid alleys=0` and `alleys=1`: `coverage=0 overlaps=0 outside=0 untyped=0`.

---

# §2 — cp53 `block_94a3b180` (current, frozen)

`CP53-REBASELINE-PREP` measured this block on §1's hash as: area 814.31 m², **16 items,
808.80 m² typed, err 0.00676, gate=false** (`untyped=0`, so the 5.51 m² shortfall was invisible to
the checker). `CP53-GOLDEN-AUDIT` at 12:10 had 19 items and err 0.00000, so this was a live
regression on the pin, not a stale key.

## Actual residual, from the exact cp53 fixture

`CP53-BLOCK-PROBE.probe.gd` (new artifact, read-only) evaluates `mixed_400` through the test's own
`_snapshot()` + `PlanEvaluator.evaluate()`, then measures the block directly:

```
BLOCK block_94a3b180 outer_n=9 simple=true area=814.3056 holes=0 region=814.3056
TYPED items=16 sum=808.8014 block=814.3056 diff=5.5042
UNION rings=5 area=813.6269 item_sum=808.1228 delta=5.5040     <- the union was LARGER than the items
RESIDUAL pieces=0 area=0.0000
CHECK ok=false err=0.006759 overlaps=0 outside=0 untyped=0
```

The 5.50 m² was **not** an item being dropped: `_union_rings()` absorbs a merge that comes back as
one ring without checking simplicity, and a self-touching merged member (37 vertices) counted a
touched lobe twice — union 813.63 against a 808.12 item sum. The completion pass therefore saw the
block as covered and emitted nothing, so no item carried the area and `check_coverage()` had no row
to report.

## What was changed (two edits, both in `LotTiler.gd`)

1. **`_residual_parts(outer, holes, items, merged := true)`** — the normal path still subtracts the
   merged union. `merged = false` subtracts the items one at a time, for the case where the union
   reads as covering ground no item carries. The leaf contract from §1 is unchanged: both paths
   clip the rings they are given and call no region helper.
2. **`_cover_residue()` fallback** — when `_residual_parts()` returns nothing and the typed area is
   still short by more than `CORE_EPSILON_M2`, it retries once with `merged = false`, through the
   same `_cover_parts()` / `_without_overlap()` / per-item guard chain. Every other block takes the
   normal path unchanged, so the 42 + 4 + 31 gates are untouched by construction.

No tolerance was changed. `EMIT_OVERLAP_M2`, `RESIDUE_MIN_M2`, `OVERLAP_TOLERANCE_M2`,
`COVERAGE_TOLERANCE` and `CORE_EPSILON_M2` are all as they were.

## The recursive-emission attempt is gone

An intermediate attempt made `_emit_commons()` re-enter itself on the raw result of a split; a part
could come back non-simple and it recursed until the stack died (that is the >200 MB run). It is
**removed entirely**: `_emit_commons()` is the single record builder again, with no split, no
recursion and no helper functions left behind (`_append_commons`, `_placed_rings`, `_ring_key` are
all gone — `grep` finds zero). `_emit_commons` has one definition and four call sites.

Splitting non-simple rings at emission was also *wrong* on its own terms: tried, it broke
`block_31149304` (real 144 m² gap, err 0.1440) and `block_19d8977d` (0.0728). Reverting it and
keeping only the two edits above is what makes all three fixtures exact at once.

## Result on the frozen hash

```
COVERAGE grid_150:  0 of 3 blocks fail,  worst area error 0.0001, 0 overlap pairs
COVERAGE mixed_400: 0 of 27 blocks fail, worst area error 0.0003, 0 overlap pairs
COVERAGE courts:    0 of 4 blocks fail,  worst area error 0.0001, 0 overlap pairs
```

`block_94a3b180` now: 17 items, `sum=814.3055` against `block=814.3056`, `err=0.000000`,
`ok=true`, `overlaps=0 outside=0 untyped=0`.

## Verification on this hash

| Check | Command | Result |
|---|---|---|
| parse | `bash scripts/check.sh` | exit 0, 501 scripts, 0 parse failures |
| cp53 three shapes + strict Gate 4 | `cp53_coverage_probe.gd` | exit 0, **`SCRIPT ERROR` 0, `Stack overflow` 0**, 0/3, 0/27, 0/4 failing |
| cp53 pinned block | `CP53-BLOCK-PROBE.probe.gd` | exit 0, err 0.000000, `ok=true` |
| cp55 fixtures replay (42 rows, stack-detected) | `CP55-LAND-MATRIX.run.gd` | **42 pass / 0 fail / 0 stack overflow** |
| `case=31 grid`, `case=76 grid` | same | clean, `stack=0` |
| `scripts/test.sh cp55_repro` | — | 266 assertions, 0 failures |
| `scripts/test.sh cp14_lot_tiling` | — | 154 assertions, 0 failures |
| `scripts/test.sh be_street_loops` | — | 31 assertions, 0 failures |
| `scripts/test.sh cp53_perf` | — | exit 1, **131 assertions, 11 failures — all pinned values, none about coverage** |

## CP53 owner — what to write, and the one thing still open

`test.sh cp53_perf` now reports `COVERAGE mixed_400: 0 of 27 blocks fail, worst 0.0003`, and the
pin assertion reads `got [], want ["block_b15f463f"]`. The 11 failures are exactly the approved
edit: 3 signature constants, 6 `PLAN_SHAPE` numbers, the mixed Gate-4 pin (now the strict
`failures == []`), and the live-job `courts` golden.

Current values to write (measured on `7fe128019767272d75a66bcb51718291`):

| Fixture | Signature | Lots / blocks |
|---|---|---|
| `grid_150` | `107977-b764fd76-201626ce` | 48 / 3 |
| `mixed_400` | `959278-2ad4489a-6a9a2cf4` | 535 / 27 |
| `courts` | `99899-865755fe-813269ca` | 30 / 4 |

I wrote no goldens and edited no test.

**Still open (owner's call, not hidden):** `mixed_400/block_94a3b180` still emits two commons items
whose rings are not simple (`commons_14` 32.8079 m², 18 vertices; `commons_15` 0.6781 m²,
5 vertices). Coverage is exact and Gate 4 passes, but the `_finalize_items()` doc claims one simple
ring per item and this block does not honour it. Emission-side splitting was tried twice today and
made coverage worse both times, so it was reverted rather than shipped half-working.

---

# §3 — freeze check (superseded by §4)

Re-verified on the exact frozen bytes, no source written in between:

```
7fe128019767272d75a66bcb51718291 *systems/community/generation/LotTiler.gd
```

| Check (quick all-fixture) | Result |
|---|---|
| `cp53_coverage_probe.gd` — grid_150 / mixed_400 / courts | exit 0, `SCRIPT ERROR` 0, `Stack overflow` 0 — **0/3, 0/27, 0/4 blocks fail**, worst 0.0001 / 0.0003 / 0.0001 |
| `CP55-LAND-MATRIX.fixtures` — 42 rows, stack-detected | **42 pass / 0 fail / 0 stack overflow** |
| `CP53-BLOCK-PROBE.probe.gd` — `block_94a3b180` | 17 items, typed **814.3055 / 814.3056**, err 0.000000, overlaps/outside/untyped/residue = 0/0/0/0 |

The cp53 owner reproduced the block independently: same 17 items, same 814.3055 / 814.3056,
zero overlaps/outside/untyped/residue, no stack error. Integrated suite is the owner's run.

Writes from this lane are stopped here. Artifacts added this session, all under
`agent-runs/community-planner/wave-5/`: `CP53-BLOCK-PROBE.probe.gd` and this checkpoint; evidence
refreshed in `evidence/cp53_coverage.json`. No test and no golden was edited.

---

# §4 — full-gate-seed reds: case 162 overlap + cp25 zone hole (current)

Two reds from the integrated gate seed, both fixed **at the emission boundary**, no tolerance
changed, no test and no golden edited.

```
6f34b82e78ac100e65b5c2e6cc78f853 *systems/community/generation/LotTiler.gd
```

## 4.1 `case=162 pattern=mixed alleys=0/1` — `commons_96` x `commons_98` = 0.0361 m²

Measured first (`CP162-OVERLAP-PROBE.probe.gd`): `block_0ef01fb2`, 99 items, `sum=913.5565` vs
`913.6894`; `commons_96` (0.0674 m², **simple=false**) and `commons_98` (0.0361 m²) overlap by
0.0361 m² — i.e. `commons_98` sits entirely on `commons_96`. The emit stack showed both leaving
from the direct branch of `_cover_residue()`.

Cause: a non-simple item has no well-defined interior, so it is excluded from `blockers` in
`_residual_parts()` and cannot be subtracted; the residual then carries a piece that lands on it,
and `_isolate()` reads the item through its SPLIT parts while the QA gate reads the ring as
stored. Fix: `_cover_residue()` snapshots the non-simple items as `rough` and passes every piece
it emits through `_without_overlap(piece, rough)` — the existing hairline inset that stops when
the gate's own reading is clear. `_without_overlap()` returns the piece untouched when it is
clear, so a block without a non-simple item keeps its exact ring and start vertex.

## 4.2 `cp25_zones :: test_buffer_over_a_reserved_hole_is_subtracted_once`

Measured first (`CP25-HOLE-PROBE.probe.gd`): `block_33e43996`, holes 50 m² (reserved) + 907.8825 m²
(zone, both CW as stored), region 7442.1175; `commons_22` was **907.8825 m² and 100 % `in_hole`**.
The trace was `_residual_parts -> _cover_parts -> _hole_free(1027.89)- -> 907.88`: `_hole_free()`
opens one hole at a time and `_opened()` keeps only the LARGEST piece of the cut, so the 1027.89 m²
piece holding both holes came back as the 907.88 m² zone hole and the real 70.007 m² remainder was
discarded with it.

Fix: `_opened()`'s corridor construction is extracted to `_hole_cutter()` (unchanged maths, and
`_opened()` still returns one ring), and a new `_open_parts(ring, holes)` opens every hole and
keeps **every** resulting piece, dropping a piece that IS the reserved hole (≥99 % inside it).
`_cover_parts()` uses it only when `_hole_free()`'s own result is ≥99 % inside a hole — the exact
defect — so every clean block keeps the trim it had.

Block now: 23 items, typed **7442.1174 / 7442.1175**, `err 0.000000`, `outside=0 untyped=0`, and
the residual it emits is the real 70.0069 m² core with `in_holes=0`.

## Verification on `6f34b82e78ac100e65b5c2e6cc78f853`

| Check | Result |
|---|---|
| `case=162 pattern=mixed alleys=0` and `alleys=1` | `coverage=0 overlaps=0 outside=0 untyped=0` (was `overlaps=1`) |
| `scripts/test.sh cp25_zones` | **266 assertions, 0 failures** (was 3) |
| `cp53_coverage_probe.gd` — 3 shapes, strict Gate 4 | exit 0, `SCRIPT ERROR` 0, `Stack overflow` 0, **0/3, 0/27, 0/4**, worst 0.0001 / 0.0003 / 0.0001 |
| `scripts/test.sh cp53_perf` | **131 assertions, 0 failures** — pinned signatures and `PLAN_SHAPE` unchanged |
| `CP55-LAND-MATRIX.fixtures` — 44 rows (42 + the two new case-162 rows), stack-detected | **44 pass / 0 fail / 0 stack overflow** |
| `scripts/check.sh` | exit 0, 501 scripts, 0 parse failures |
| `scripts/test.sh cp55_repro` / `cp14_lot_tiling` / `be_street_loops` / `cp36_integration` | 266 / 154 / 31 / 103 assertions, 0 failures |

**CP53 owner:** no measured change. `cp53_perf` now reports 0 failures on this hash (the approved
pins are in the tree), and the three shape probes are unchanged at worst 0.0001 / 0.0003 / 0.0001,
so no signature, `PLAN_SHAPE` or Gate-4 value moved. The one open item from §2 is unchanged:
`block_94a3b180` still emits two non-simple commons while coverage is exact.

Artifacts added: `CP162-OVERLAP-PROBE.probe.gd`, `CP25-HOLE-PROBE.probe.gd`, the two case-162 rows
in `CP55-LAND-MATRIX.fixtures`, and this section. No test, no golden.

---

## W5-KERNEL-FREEZE — declared (supersedes §1–§3)

Frozen hash: `6f34b82e78ac100e65b5c2e6cc78f853` (`systems/community/generation/LotTiler.gd`).

This session has stopped writing `systems/community/generation/LotTiler.gd`. Any further change
must be preceded by a new checkpoint and a new hash line.
