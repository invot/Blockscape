# CP5.3 follow-up — real coverage defect: aliased identities and the leftover partition

Lane **P** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
No git operation that changes the checkout was run. Writes stayed inside the existing kernel
grant (`systems/community/generation/**`, `systems/community/pipeline/**`,
`tests/test_cp53_perf.gd`) plus this report and its evidence. Other lanes' edits untouched.

**Outcome: PASS.** Two real defects are fixed with failing-off / passing-on evidence, the third is
pinned and routed with exact numbers. Performance is unchanged, the three golden constants are
re-recorded with the reason, and the plan's shape (lots, blocks, street length, quote) is proven
unchanged. No full-suite run was made: CP5.5 and the integrator own that gate.

## What was actually wrong

The CP5.3 report left 22 of 54 blocks failing Gate 4 on the 400 m mixed plan and 1 of 4 on a plain
150 m grid. Two independent defects, both in the kernel, both pre-existing:

### Defect 1 — two different components shared one block key

`BlockExtractor._block_key()` hashed only the sorted set of frontage edge keys. Two components that
front the same edges — both sides of one street, both sides of a loop — therefore produced the same
key. Measured on `mixed_400`:

| key | component A | component B |
|---|---|---|
| `block_05a602d0` | 553.1 m², centroid (70.0, 325.7) | 783.3 m², centroid (104.1, 298.7) |
| `block_2a07c493` | 579.7 m², centroid (185.5, 295.0) | 386.9 m², centroid (159.1, 280.3) |

Consequences, all silent: lot keys aliased (`block_05a602d0/lot_3` existed twice in one plan), a
`set_lot_garage` record keyed on a lot hit **both** components, `_walk_gap_rows()`'s `by_key` index
kept only one of them, `dirty_block_keys` could not name one of them, and the per-block coverage
bucket summed both blocks' lots — which is why the coverage probe reported area errors above 1.0
(149 %) on 241–553 m² blocks with *no* overlaps at all.

### Defect 2 — the leftover was subtracted ring by ring, so `commons` covered the lots

`LotTiler._append_core()` built the block's leftover by subtracting every lot polygon from the block
one at a time. Lots share their divider edges exactly, and Godot's `clip_polygons()` encodes
`subject − interior cutter` as a *keyhole* ring (a non-simple ring that traces the outer boundary
into the hole and back). Subtracting 30+ rings that touch the subject edge-on leaves those keyhole
twins in the result, and the outer twin still spans the region it was supposed to have removed.
Measured on the 150 m grid block `block_f77396ec` (5 889.8 m², 36 items):

- items summed to **8 746.3 m² = 148 %** of the block;
- **12 overlap pairs**, every one of them `lot × commons` or `commons × commons`, e.g.
  `lot_2 × commons_33 = 734.9 m²` (exactly `lot_2`'s area) and `commons_31` was **non-simple**;
- the same defect made `LotTiler.check_coverage()` itself wrong: its own leftover subtraction
  reported 2 856 m² of "untyped" area on a block whose items summed to the block exactly — Gate 4
  was failing correct plans.

## The fixes (bounded, kernel-only)

1. **`BlockExtractor._unique_block_key()`** — the base key is unchanged (a moved street keeps it, so
   pins survive, DESIGN §6.4); a colliding twin gets the smallest free `_bN` suffix, assigned in the
   deterministic component order the extractor already produces. Measured after: `block_05a602d0_b2`
   and `block_2a07c493_b2` exist, and every block key in all three fixtures is unique.
2. **`LotTiler._union_rings()` + union subtraction** in `_append_core()` and in
   `check_coverage()`/`_net_area_inside()` — the lots (and the holes) are merged into as few disjoint
   rings as Clipper can produce and subtracted **once**, so the leftover is disjoint from every lot
   by construction and the measurement stops double-counting.

Both are inside the kernel grant, both are pure (no new state), and neither changes a public
signature. `_union_rings()` is O(lots²) merges *per block* (≤ 40 lots), not per plan.

## Failing-off / passing-on evidence

Gate 4 verdicts per block, measured by `dev/cp53_coverage_probe.gd` before and after:

| Fixture | Blocks failing before | after | Worst area error before → after | Overlap pairs before → after |
|---|---|---|---|---|
| `grid_150` | 1 of 4 | **0 of 4** | 0.4850 → **0.0023** | 12 → **0** |
| `mixed_400` | 22 of 54 | **3 of 54** | 1.4983 → **0.1712** | 77 → **7** |
| `courts` | 0 of 2 | 0 of 2 | 0.0001 → 0.0001 | 0 → 0 |

The specific block that motivated the report:

```
before  block_f77396ec  err 0.4850  overlaps 12  items 8746.3 m² (148 % of 5889.8 m²)
after   block_f77396ec  err 0.0023  overlaps  0  items 5889.8 m² (100 %)
```

Which test fails without each fix:

| Test | Without the fix |
|---|---|
| `test_block_keys_are_unique_across_a_plan` | fails on `mixed_400` (2 duplicate keys) |
| `test_lot_keys_are_unique_across_a_plan` | fails on `mixed_400` (aliased lot keys) |
| `test_items_partition_each_blocks_buildable_area` | fails on `grid_150` (1 block, 12 overlaps) and on `mixed_400` (22 blocks, not the 3 pinned) |
| `test_the_plan_shape_did_not_move_with_the_fixes` | passes both ways — it is the guard that the fix did not change the plan |

## Performance: unchanged

Same probe, same machine, after the fixes:

| Fixture | cold | warm | lot edit | street drag |
|---|---|---|---|---|
| `grid_150` | 98.1 ms | 0.9 ms | 2.9 ms | 94.7 ms |
| `mixed_400` | 2 478.8 ms | 6.4 ms | 9.4 ms | 2 182.4 ms |
| `courts` | 113.9 ms | 0.9 ms | 2.8 ms | 105.9 ms |

Against the CP5.3 numbers (89.3 / 2 350.6 / 114.2 cold; 0.8–5.0 warm; 2.6–6.9 lot edit) this is
within run-to-run noise: the union pass runs once per block and the coverage work is Gate 4's, not
the preview's. The 400 m full budget (250 ms) is still missed and still advisory; the lot-edit
budget (16 ms) is still met.

## Golden hashes: re-recorded, and why

The fixes change *itemisation and identity*, so the constants moved. Old → new, all three recorded
from the same fixtures:

| Fixture | Before the follow-up | After |
|---|---|---|
| `grid_150` | `114394-d26a07cc-b1d9b64a` | `110144-a8e3b363-7e9a148b` |
| `mixed_400` | `988414-69649468-d8172882` | `945602-ef979038-bf527dce` |
| `courts` | `77652-54ca5ebd-de914411` | `77638-ad3d8e5c-2c55bc9a` |

Why each moved: `grid_150` and `mixed_400` because the leftover `commons` is now one merged
subtraction (different decomposition, no overlaps) and because two components were re-keyed;
`courts` only because its residual `commons` decomposition changed — it had no aliasing and no
coverage failure before or after.

**The performance-only proof is kept, and it is the stronger one:** the golden test still asserts
that a cold pass, a warm pass, a lot edit, a street drag and a parameter change all produce the same
plan, and `test_the_plan_shape_did_not_move_with_the_fixes` pins the pre-fix shape — 112/4, 822/54,
48/2 lots/blocks — plus cold-vs-warm equality of street length and quote. So the fixes changed how a
block's leftover is itemised and which key a twin carries, not what the plan is.

## Files

| File | State | Change |
|---|---|---|
| `systems/community/generation/BlockExtractor.gd` | edited | `_unique_block_key()`; `extract()` disambiguates a colliding twin; `polygon_bounds()`/`bounds_overlap()` helpers |
| `systems/community/generation/LotTiler.gd` | edited | `_union_rings()`; union subtraction in `_append_core()`, `check_coverage()`, `_net_area_inside()` |
| `tests/test_cp53_perf.gd` | edited | 4 new tests (110 assertions total), re-recorded goldens, `PRE_FIX_SHAPE` |
| `systems/community/pipeline/dev/cp53_coverage_probe.gd` | unchanged | re-run for the evidence |
| `agent-runs/community-planner/wave-5/evidence/cp53_coverage.json` | regenerated | per-block Gate 4 verdicts after the fix |
| `agent-runs/community-planner/wave-5/evidence/cp53_timings.json` | regenerated | timings after the fix |

No new public signature, no new file in `data/`, no contract request.

## Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 497 scripts, 0 parse failures` |
| `bash scripts/test.sh cp53_perf` | **0** | `110 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | **0** | `151 assertions, 0 failures` |
| `bash scripts/test.sh cp32_street_edit` | **0** | `212 assertions, 0 failures` |
| `bash scripts/test.sh cp34_gaps_alleys` | **0** | `175 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **0** | `103 assertions, 0 failures` |
| `bash scripts/test.sh cp45_presets` | **0** | `916 assertions, 0 failures` |
| `bash scripts/test.sh cp41_commit` | **0** | `216 assertions, 0 failures` |
| `bash scripts/test.sh cp25_zones` | **0** | `265 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `859 assertions, 0 failures` |
| `-s dev/cp53_probe.gd` | **0** | three fixtures measured |
| `-s dev/cp53_coverage_probe.gd` | **0** | per-block Gate 4 verdicts |

`cp45_presets` and `cp41_commit` are the two suites that consume block keys, lot keys and coverage
directly; both are green, which is the cross-check that the re-keying did not break a consumer.

**Not run:** the full suite. Per the wave brief CP5.5 and the integrator own it; the last full run
(CP5.3) was red only on `test_cp55_invariants.gd`, a parallel in-flight file. No windowed check
applies (headless kernel work).

## Residual defect — pinned and routed

Three blocks still fail Gate 4, all on `mixed_400`, all `lot × commons` overlaps:

| Block | Area | Area error | Overlap pairs | Overlap size |
|---|---|---|---|---|
| `block_250e5383/alley_a` | 74 866.8 m² | 0.1712 | 3 | 318.4 m² each |
| `block_79b52cf1` | 545.4 m² | 0.1219 | 3 | 33.2 m² each |
| `block_b15f463f` | 791.7 m² | 0.0146 | 1 | small |

Signature: the same region is emitted twice — a non-simple `commons` (the keyhole twin) and a simple
one — and both overlap one lot by exactly the same area. That is the *representation* limit, not a
subtraction bug: an item is a single ring, so a leftover region that contains an island (uncovered
area inside covered area) cannot be expressed exactly; the keyhole ring is the only encoding Godot
offers, and it is non-simple by construction.

**Owner:** lane P, `LotTiler` (CP1.4) — the fix is a schema decision (a `commons` item that carries
`holes`, or splitting an island leftover into a ring band plus an island item), and it touches the
lot item shape that `PlanOverlay`, `ValidationGates` and the commit transaction read. CP4.2's kernel
creates the shapes that expose it (CP4.5 finding C: 489 m² alley halves), so it should be fixed
together with that kernel work, not before it.

The test pins the three keys, so a fourth failure or a new key is a regression, and a fix that
removes them will need the pinned list updated in the same commit.

## Prioritised follow-ups

1. **P1 — region-with-island items.** Give a `commons` item an optional `holes` list (or split the
   island into a band + island pair) so the last three blocks pass Gate 4. Owner: lane P CP1.4, with
   CP4.2's alley halves; consumers to update: `PlanOverlay`, `ValidationGates` gate 4, the commit
   transaction's lot rows.
2. **P1 — CP4.5 finding C** (489 m² alley halves, 18 m presets failing) is the same kernel family;
   fix it with #1 and re-check `cp45_presets` and the preset depths (20 m was chosen to dodge it).
3. **P2 — Gate 4 cost.** `check_coverage()` is O(items²) intersections per block; it is commit-only
   today, but a 74 866 m² block with 198 items is the slow case. The union pass added here is O(n²)
   merges; measure before wiring coverage into any preview path.
4. **P3 — key stability note for saves.** A twin's key is `block_<hash>_b2`; a plan saved before this
   fix that had records on an aliased key now applies them to the first component only. That is the
   intended repair, but a save-migration note belongs in the CP5.5 save work.
5. **P3 — integrator:** re-run the full suite once CP5.5 settles; the CP5.3 report's CR-CP5.3-a
   (optional third `evaluate()` argument) is still open.
