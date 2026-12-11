# MIXED-FINAL — the two remaining mixed_400 blocks, item level

Net production change: **`systems/community/generation/LotTiler.gd` only.** No gate, tolerance,
golden, `PLAN_SHAPE` or test was touched, and `PlanEvaluator.gd` carries no edit from this work
(its working-tree diff is the pre-existing CP5.3 wave work; the temporary probes were removed).

---

## 1. Probe correction (this matters)

The first direct-tile comparison used `result["blocks"]`, whose public rows keep only
`key|polygon|holes|alley`. Re-tiling them rebuilds the frontage loop from the raw polygon, so it
was a **different block**, not an equivalence test — that is where the earlier "the evaluator
drops items" reading came from, and it was wrong.

The probe now tiles the internal blocks the evaluator actually tiled
(`result["_blocks_cache"]["blocks"]`, which keep `loop`, `street_graph`, `rear_line`,
`zone_areas`, `zone_holes`) with the same params and overrides:

```
INTERNAL BLOCKS 27 (public 27) loop_present=true
DIRECT TILE (internal block, plan overrides) block_19d8977d: items=9  area=719.98 err=0.07282
DIRECT TILE (internal block, plan overrides) block_31149304: items=14 area=571.17 err=0.14396
```

Identical to the evaluator, both cold and warm (`cold_items=9 warm_items=9`,
`cold_items=14 warm_items=14`, `same=true` on a repeat tile). `_block_params` equals
`worker_params` (no `set_block_depth` row) and `_block_override_rows` is empty (no override
kinds), so the gap is a **tiler defect on the real street frontages**, not an evaluator bug and
not a cache bug.

## 2. Root cause (measured, not inferred)

Items themselves were clean: every item CCW, no repeated vertices, deficit 0 for all 23 of them
(the single non-simple ring is `block_31149304/lot_8`, 49.386 m²). The loss was in the
completion pass, two independent faults:

1. **`_simple_parts()` returned 0 parts for a self-intersecting residual.**
   `block_19d8977d`'s residual is a 22-vertex, **56.547 m²** ring: `_split_self_touching()`
   produced no usable boundary loop, so the function returned early — and
   `_cover_parts()` therefore saw an empty residual, exactly the 56.55 m² the block was short
   (7.28 %). Neither the repeated-vertex split nor the 1 mm island slits describe that ring.
2. **A clashing residual was dropped whole.** `block_31149304`'s residuals (105.26 m² and
   38.77 m², both simple) overlapped `lot_5` by **26.04 m²** and **21.94 m²**; the guard
   discarded each piece entirely instead of removing the overlapped part, leaving 144.04 + 47.99
   = **192.03 m² untyped** (14.40 %).

## 3. The narrow fix (LotTiler only)

1. `_simple_parts()` falls through to a new `_clipper_parts()` when no loop of the split is a
   usable boundary and when the slit path yields nothing. `_clipper_parts()` unions the ring
   with itself (`Geometry2D.merge_polygons(piece, piece)`) — Clipper's union normalizes a
   self-intersecting subject into the simple rings of its filled interior — and convex-decomposes
   each. `clip_polygons()` cannot be used here: it **subtracts** its second polygon, so `a - a`
   returns nothing (that mistake is why the first attempt still produced 0 parts).
2. `_cover_residue()` no longer drops a clashing residual. It collects the rings the piece still
   touches, subtracts them with the existing `_isolate()` and emits the clear remainder, so an
   overlap is still refused (Gate 4 `overlaps` stays 0.00) but the clear land is typed.
3. Earlier in this item: `_isolate()` and the clash test compare an item by its simple parts
   (`_cutters_of`) instead of its raw ring, because `intersect_polygons()` against a
   self-intersecting ring reports area the ring does not cover.

## 4. Before / after (same probe, same seed, internal blocks)

| block | items | item area | err | sampler uncovered cells |
|---|---|---|---|---|
| `19d8977d` before | 9 | 719.98 | **7.282 %** | 180 / 3600 |
| `19d8977d` after | **12** | 775.85 | **0.087 %** | **1** / 3600 |
| `31149304` before | 14 | 571.17 | **14.396 %** | 257 / 3600 |
| `31149304` after | **17** | 667.21 | **0.001 %** | **0** / 3600 |

Gate 4 (`COVERAGE-DIAG`, internal blocks):

```
GATE4 mixed_400: failing blocks=0 of 27        (was 2 of 27)
GATE4 courts:    failing blocks=0 of 4
PROBE PASS (0 failures)                        outside=0.00 overlaps=0.00 on every block
```

The 0.087 % on `19d8977d` is the 1 mm corridor the hole-freeing step cuts (0.68 m² of a 776.53 m²
block), below the 0.5 % Gate 4 tolerance and reported as `untyped` for **0.00 m²**.

## 5. Canaries (same seed builder, internal block context)

* `courts` — Gate 4 **0 of 4** failing; `block_2ac50503` and `block_59a579e9` are inside that set
  and no longer produce an untyped or overlap row (`lot_3 × lot_15` at +4.1153 m² is gone).
* `mixed_400` — 0 of 27 failing (above).
* `grid_150` — Gate 4 clean since the remnant typing fix; `check.sh` OK, `cp14` 130/0,
  `cp45` 895/0.

## 6. Gates

| Gate | Result |
|---|---|
| `scripts/check.sh` | **OK**, 0 parse failures |
| `cp14_lot_tiling` | **130 / 0** |
| `cp45_presets` | **895 / 0** |
| `cp55_repro` | **143 / 2** — both scenario 2 rear-alley carve (`S2-R2: two distinct alley edges carve (got 0)`, `at least one lot takes its access from an alley`), the `AlleyCarver` refusal owned by CP3.4 |
| `cp53_perf` | **118 / 12** — goldens and `PLAN_SHAPE` deliberately untouched; they now differ because the plan really changed (mixed_400 has 0 failing blocks where the test pins `[block_b15f463f]`, block/lot counts moved) |
| warm preview | **15.1 s** wall clock for the whole perf test (21.1 s before this fix) |

## 7. Remnant fingerprint (diagnostic only)

Every interior street point shifted by 1 m in x, then re-extracted: `remnant_6bf23b7f`
(1.27 m²) and `remnant_f97126f1` (118.03 m²) keep **identical bounds, area and key**. Remnant
bounds are boundary-driven; a moved interior street does not move a remnant.

## 8. Open items (not mine)

* cp55_repro's two scenario-2 carve failures — `AlleyCarver`, CP3.4's file.
* cp53's goldens/`PLAN_SHAPE` — need an owner decision to re-baseline now that coverage is green.
* `19d8977d`'s 1 cell of double cover in the sampler is the 1 mm corridor seam; Gate 4 reports
  `overlaps=0.00` because it is below `OVERLAP_TOLERANCE_M2`.
