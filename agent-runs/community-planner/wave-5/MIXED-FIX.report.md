# MIXED-FIX — deterministic leftovers for the mixed_400 residuals

Scope: `LotTiler.gd` + `BlockExtractor.gd` only. **No commit, no gate, no tolerance and no
golden changed** (`PLAN_SHAPE` and the three hashes are untouched and still red).

**Result: 3 failing mixed blocks -> 2. One residual is fully closed, two are not; no block
overlaps and no block has outside land.** Details, including why the other two do not
close, are below rather than claimed as done.

---

## 1. What changed

1. **Completion pass** `_connect_residue`/`_cover_residue` after `_emit_leftover`: it does
   not trust the absorb path. It takes the item polygons that actually exist in `lots`,
   cuts them out of the block, and emits every uncovered simple part as `commons`
   (`_emit_commons`, the single place that builds the record).
2. **Hole-aware residual** (`_residual_parts`): an item fully inside the ring comes back
   from `clip_polygons()` as `[ring, -item]`. Dropping the negative does **not** subtract
   the item — the positive ring still spans it — which is what produced completion commons
   overlapping lots by 143.97 m² / 190.61 m² / 80.83 m² / 47.98 m² while this was being
   built. The negatives are now collected and opened out of the ring with the same corridor
   `_hole_free()` uses, together with the block's real holes.
3. **Isolation guard** (`_isolate`): every candidate is checked against the item set, and
   anything still intersecting an item is subtracted and re-checked (3 levels); a piece that
   cannot be made clear is **not emitted**. A second check against the *current* `lots` just
   before emission catches a commons emitted earlier in the same pass.
4. **Cheap gate**: the expensive union/subtraction only runs when
   `|Σ item areas − buildable|` exceeds 0.05 % of the block, so the pass costs nothing on a
   block that is already covered.
5. **Remnant with a hole** (`_remnant_items`): a remnant now emits **one commons per
   buildable part** (outer minus holes), not one item on the outer. Emitting the outer would
   cover reserved land; this is the "remnant-with-hole can emit parts" case.
6. **Degenerate remnant** (`BlockExtractor`): a sub-threshold region whose holes already
   cancel it has no land to type, and `check_coverage()` reports such a block as err 1.0
   (`town_centre/remnant_468ac704`). Such a region is no longer emitted as a block.

---

## 2. Exact mixed_400 state (`COVERAGE-DIAG.probe.gd`, strict Gate 4)

Before this pass:

```
block_19d8977d: err=0.07282 outside=0.00 overlaps=0.00 untyped=0.00   holes=0 items=9
block_31149304: err=0.14396 outside=0.00 overlaps=0.00 untyped=192.03 holes=0 items=14
block_94a3b180: err=0.04788 outside=0.00 overlaps=0.00 untyped=159.88 holes=0 items=14
failing blocks = 3 of 27
```

After:

```
block_19d8977d: err=0.07282 outside=0.00 overlaps=0.00 untyped=0.00   holes=0 items=9
block_31149304: err=0.14396 outside=0.00 overlaps=0.00 untyped=192.03 holes=0 items=14
failing blocks = 2 of 27
```

* `block_94a3b180` is **closed**: its 159.88 m² of `uncovered` commons is now emitted, and
  the block reports no overlap, no outside and no untyped row.
* `block_31149304` keeps its 192.03 m² gap (144.04 + 47.99). Every residual part the pass
  computes is rejected by the isolation guard: the two `uncovered` rows that
  `check_coverage()` finds there cannot be emitted without landing on an existing item
  (the earlier unguarded version produced 47.98 m² of overlap on exactly this block). The
  gap is in the disagreement between the item polygons and the residual, not in the
  completion pass; the guard is doing what strict no-overlap requires.
* `block_19d8977d` is unchanged and has **no untyped row at all**: its 7.28 % area error is
  not an uncovered polygon, so the completion pass has nothing to emit. Its items must be
  short for a reason the residual does not see (an item area that is counted but not
  covering, e.g. a self-touching ring), which needs the item-level audit below.

Nothing regressed elsewhere: `outside=0.00` and `overlaps=0.00` on every block of the
fixture, and `grid_150` still leaks 0 with the 200 m² cutoff active
(`usable 18194.78 + residual 4305.22 = 22500.00`, `unused_by_cutters 0.00`).

---

## 3. Gates

| Gate | Result |
|---|---|
| `check.sh` | **OK**, 500 scripts, 0 parse failures |
| `cp14_lot_tiling` | **130 / 0** |
| `cp45_presets` | **895 / 0** |
| `cp55_repro` | **135 / 3** (scenario 2 only; CP3.4's carve path) |
| `cp32_street_edit` | **212 / 6** (last run; owner runs separately) |
| `cp53_perf` | **118 / 12**, unchanged set: shape grid 48/3, mixed 535/27, courts 30/4; three hashes; Gate 4 mixed (now two blocks: `19d8977d`, `31149304`); `grid_150: every re-tiled block touches a moved edge: got 1, want 0` |

Goldens are kept exactly as they were.

## 4. Performance

* `cp53_perf` wall clock, warm: **16.1 s** (measured now), against **54.1 s** for the same
  suite earlier in this session (colder run, before the completion pass). The cheap gate is
  why the pass does not cost on already-covered blocks; the two blocks that do run it pay
  one union + one subtraction per guard iteration.
* `cp45_presets` (which contains the presets with the most remnants) stayed at its usual
  few-seconds range and gained no new failures.

## 5. Additive remnant schema seam

Two additions, both additive and invisible to callers that ignore them:

1. **Block flag** `"remnant": true` on a sub-threshold region block (`BlockExtractor`).
   `key`, `polygon`, `holes`, `street_graph`, `alley`, `loop`, `rear_line` keep their
   shape; `loop`/`rear_line` are empty for a remnant.
2. **Multi-part remnant items**: a remnant block tiles to **N `commons` items**
   (`<block>/commons_0 … commons_{N-1}`), one per buildable part, instead of exactly one.
   Consumers that assumed "a remnant has one item" must iterate. Degenerate remnants
   (holes cancel the region) are not emitted at all, so block counts can be one lower than
   the previous pass on such a plan.

## 6. Next patch (not applied)

1. **Item-level audit** for `block_19d8977d`: compare `Σ |item|` with
   `Σ area(item ∩ buildable)`, clipped per item, to find the item whose ring counts area it
   does not cover (a self-touching ring is the prime suspect). That is the same class the
   isolation guard hits on `block_31149304`.
2. Once both are closed, re-run `COVERAGE-DIAG` and only then consider the cp53 shape.
3. Leave `cp53`'s `grid_150` re-tile invariant to the perf lane: the remnant block is a
   block whose items change without touching the moved edge.
