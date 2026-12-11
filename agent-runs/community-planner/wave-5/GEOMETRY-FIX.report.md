# GEOMETRY-FIX — CP5.5 / Wave-5 geometry remediation

Owner: local geometry lane (`systems/community/generation/BlockExtractor.gd`,
`systems/community/generation/LotTiler.gd` + owner probes).
Write grant after handoff: **LotTiler / BlockExtractor only**. `AlleyCarver.gd` and
`PlanEvaluator.gd` are handed off and were not touched after the handoff (see §7).

**No gate, tolerance or golden was changed in this pass.** `tests/test_cp53_perf.gd`
`PLAN_SHAPE` and its three hashes are untouched and are red by design (§4).

---

## 1. Exact current state (headless, this tree)

| Gate | Command | Result |
|---|---|---|
| parse | `bash scripts/check.sh` | **OK** — 500 scripts, 0 parse failures |
| cp14 lot tiling | `bash scripts/test.sh cp14_lot_tiling` | **130 / 0** |
| cp32 street edit | `bash scripts/test.sh cp32` | **212 / 0** |
| cp45 presets | `bash scripts/test.sh cp45_presets` | **830 / 1** — `courts covers block_23f3465c (err 0.0008, untyped 0, overlaps 0, outside 2)` |
| cp55 repro | `bash scripts/test.sh cp55_repro` | **38 / 7** — 4x scenario 2, 1x scenario 2 prepare (4.3 m²), 2x scenario 3 reload maps |
| cp53 perf | `bash scripts/test.sh cp53_perf` | **117 / 12** — shape 3/3 moved, 3 hashes moved, mixed pinned-block identity, courts outside 2 (54 s) |
| cp41 commit | `bash scripts/test.sh cp41_commit` | **233 / 0** |
| architecture | `bash scripts/test.sh architecture` | **863 / 0** |
| diff hygiene | `git diff --check` | clean |

`cp55_repro` assertion count moves with the tiler (38 vs 39/50) because QA's file
guards later assertions behind earlier ones; the failure **set** is what matters.

---

## 2. Fixed and verified in this pass

1. **Block overlap (BUG 1) — phantom islands.** `Geometry2D.clip_polygons()` treats its
   *subject* as filled whatever its winding, so clipping a clockwise hole ring with the
   next cutter returned the overlap as a POSITIVE island.
   Proof: `clip(hole_cw, small_ccw)` -> `[+400, -25]`; `intersect_polygons` is symmetric
   and winding-insensitive (all four winding combinations identical).
   `BlockExtractor` now tracks `{outer, holes}` regions (`_regions_after`,
   `_subtract_region`, `_hole_belongs`, `_clockwise`) and never re-clips a hole as land.
   Repro that was phantom: QA case 0 `curving`, one block 1364.87 m² with a 216.24 m²
   junction hole; the 140×100 release scenario now returns one block
   (`block_a4a86021`, 13845.49 m², 23 holes) instead of a 309.02 m² disc block nested
   inside it. `cp55_repro` BUG 1 assertions are green.
2. **Equal-length corner frontage tie-break (BUG 3).** `LotTiler.FRONTAGE_TIE_M = 0.001`
   plus a tie-break that prefers a non-empty `edge_key`, i.e. a real street/alley over a
   boundary segment. BUG 3 access assertions green; `cp14` 130/0.
3. **Parent-hole alley clipping (Town Centre halves).** `AlleyCarver._holes_for` clips
   each parent hole to the half it is applied to (before: the whole parent ring was
   attached to BOTH halves, so the area was subtracted twice). `cp45_presets` Town
   Centre halves: 7.83 % / 11.29 % errors -> 0. **This file is handed off; see §7.**
4. **Final lot polygon re-clipped after merge/straighten/fill, respecting holes.**
   `LotTiler._hole_free` runs on the final polygon of every lot path (freeform, wedge,
   sliver-merge) and on every commons piece. A hole wholly inside the polygon is
   connected to the boundary with a 1 mm corridor (`_opened`, four axis retries) and the
   union is subtracted, because a lot is one simple ring and cannot carry a hole ring;
   a hole that straddles the edge is a plain difference.
   `_hole_covered` decides "wholly inside" by **area**, not vertices: a hole touching the
   item edge has a vertex ON the edge, and a vertex test read it as straddling and handed
   the ring back unchanged — that was the second 4.26 m² junction disc (8.51 m² outside).
   Measured: S2/S3 outside went 27.6 / 15.9 m² -> 4.3 m² (§5).
5. **Keyhole twins.** `_simple_largest` splits a non-simple piece after subtracting the
   placed lots and, only for a split keyhole, re-checks the chosen part against the
   placed items (`_overlaps_placed`). Same guard for commons pieces. This removed the
   mixed fixture's `lot_19` 0.99 m² twin of `lot_6` (BUG 2 overlap) and the
   `alley_grid` commons-on-lot overlap.

---

## 3. Root cause of the remaining red: street bands are being stored as holes

`BlockExtractor._subtract_region` attaches **every** negative ring returned by
`clip_polygons(outer, cutter)` to the containing outer as a hole. For a street band that
only *touches* the outer boundary (a stub, or a band whose junction disc was cut away by
an earlier cutter), Clipper returns one positive outer plus a negative ring instead of
splitting the block. The negative then becomes a hole, and:

* a hole is not frontage — `FrontageLoop` reads `outer` only, so the block loses the
  street side that the band represented;
* the tiler must tile around a ring it cannot front, so lots are dropped or demoted.

Evidence (QA probe log `ALLEY-HANDOFF.probe.log`, scenario 2):

```
BLOCK block_a4a86021 [alleys_on] area=13845.49 holes=23 ring_vertices=15 loop_len=491.29
  stretch 28.16 m street  g:bulb:trunk:0 collector
  stretch 460.00 m boundary
  stretch 3.13 m street  g:bulb:trunk:0 collector
  street_len=31.29  non_street_len=460.00
```

13 845 m² of block with **31.29 m** of street frontage and 23 hole fragments that are all
pieces of the same two road cutters. That is why the block ends up with 3 lots / 49
commons.

Consequence on the perf fixtures (this is the shape movement, not a tiler bug):

| fixture | blocks (was -> now) | lots (was -> now) |
|---|---|---|
| grid_150 | 4 -> 2 | 53 -> 34 |
| mixed_400 | 54 -> 3 | 754 -> 343 |
| courts | 2 -> 1 | 27 -> 21 |

Per the standing rule, none of these numbers may be accepted into `PLAN_SHAPE` until an
area oracle shows the removed area is street/zone, not usable land. **No oracle proof has
been obtained, so no shape or golden was touched.**

Mixed fixture: the single Gate-4 residual block is now `block_250e5383` instead of
`block_b15f463f`. Same physical block, new key: block keys come from
`FrontageLoop`'s edge set, and the edge set of a block changes when bands stop splitting
it. `cp53`'s pinned-block list is therefore stale for the same reason as the shape.

---

## 4. Union-first street subtraction — measured, reverted, recommended

Per the handoff note ("road bands/disks should first be represented as their actual
union incl signed inner islands"), I implemented `_union_parts` in `BlockExtractor`:
merge all street cutters into one geometry, subtract the merged outers once, and re-add
the union's signed inner islands as land blocks. Measured, then **reverted** (it is not in
the tree):

| Gate | per-cutter (current) | union-first |
|---|---|---|
| cp45_presets | 830 / 1 | **887 / 0** |
| cp55_repro | 38 / 7 | **50 / 2** (S2 carve succeeds, S3 gap gone; only the 2 reload-map assertions left) |
| cp32_street_edit | 212 / 0 | 212 / **5** |
| cp14_lot_tiling | 130 / 0 | 131 / **3** |

Two interactions, both real, neither in my lane:

* **cp14 `test_l_block_and_zone_hole`** — "the zone is an explicit hole: got 0, want 1".
  Cause: re-adding the union's inner islands as blocks turned the *zone* cutter into an
  island (land) and lost the hole. My last attempt (zones kept out of the union, islands
  still re-added) still failed, so the island re-add is the part to drop, not the union.
* **cp32** — the committed drag node lands 0.334 / 0.128 m off `AngleGuard.project()`.
  Cause: block keys move with the block's edge set, and the node override is resolved
  against a block-scoped key; street-edit's override re-scoping belongs to that lane.

**Recommended next patch (do not apply blind):** street cutters -> union -> subtract once
-> **no island re-add** -> then zones as separate cutters. Run cp14 first; it is the
cheapest discriminator for the island rule. Only then re-measure cp32 with its owner.

---

## 5. Scenario 2 / scenario 3 — exact remaining root causes

**Scenario 3 (prepare rejects a block at a sub-percent gap).** Was 0.8 % /
15.9 m² on `block_5bae3956`; after `_hole_covered` it is **4.3 m² outside** on
`block_a4a86021`, one 4.26 m² junction disc that still lands under one item. That is the
`_opened` failure mode: the corridor union with the disc does not stay a single ring for
any of the four axis hints, so the ring is returned unchanged and covers the disc.
Next patch: try the ring's own edges (nearest edge midpoint, not only the centroid's
nearest point); if none opens, drop the item and let it become untyped rather than
reserved — outside must be 0, an untyped item is at least visible.

**Scenario 2 (no alley edges, no `rear_alley` garage).** `AlleyCarver` refuses before
tiling:

```
CARVE block_a4a86021 [alleys_on]: ok=false reason=alley_too_shallow
  pair 0(street 28.16 m g:bulb:trunk:0) x 1(boundary 460.00 m): opposing=0.988 score=27.81 accepted=true
  spine points=9 length=224.16 band_area=1187.21 half_width=3.00
  split pieces=2  piece area=9542.44 depth=60.51 | piece area=3179.52 depth=12.91
```

The pair it accepts is *street x boundary*, and one half is 12.91 m deep. Root cause is
upstream in this report: the block has 31.29 m of street frontage because the trunk band
is stored as holes (§3), so the only "opposing" pair left is the plan edge. Fixing §3 is
what gives this block a second real street side; the refusal threshold itself is
`AlleyCarver` and is **CP3.4's** (`alley_too_shallow` is the small-refusal path they own).
No tolerance change is proposed.

---

## 6. Union-area oracle (recommended, not written)

A test independent of the tiler, in `tests/`, that for each fixture asserts

```
area(boundary) == Σ signed(block.outer) + Σ |signed(block.hole)| + area(street_union) + area(zone_union)
```

with `street_union` computed by the *test* from the street graph (bands + junction discs,
merged) and `zone_union` from the zones, both via `Geometry2D` only. Tolerance 0.01 m².
This is the proof the shape rule asks for: it says whether the 54 -> 3 block collapse
moved usable land into holes or into street, and it is the gate that should precede any
`PLAN_SHAPE`/golden edit. It also catches the reverse error (a cutter resurrected as
land) immediately, because the identity breaks in both directions.

---

## 7. Ownership

* I made **one** `AlleyCarver.gd` change in this pass — `_holes_for` now clips each parent
  hole to the half (§2.3). It is in the tree and is the last AlleyCarver edit from me.
* **I do not own further AlleyCarver edits**; its geometry can be handed off
  independently. `PlanEvaluator.gd` was not edited by me at all.
* My write grant from here: `LotTiler.gd`, `BlockExtractor.gd`, owner probes under
  `agent-runs/community-planner/wave-5/`. Any shared-file edit will be announced first.
* Not touched: `tests/test_cp55_repro.gd` (QA-owned), `tests/test_cp55_invariants.gd`,
  `tests/test_cp53_perf.gd` (shape and goldens), `tests/test_cp32_street_edit.gd`,
  `tests/test_cp45_presets.gd`, `CommunityPlannerSession.gd`, commit/editing modules.

---

## 8. Representative reproduction commands

```
bash scripts/test.sh cp55_repro      # BUG 1 green; S2/S3 per §5
bash scripts/test.sh cp45_presets    # 830/1: courts block_23f3465c outside 2
bash scripts/test.sh cp53_perf       # 117/12: shape + hashes + mixed pinned identity
bash scripts/test.sh cp14_lot_tiling # 130/0  (island/zone discriminator)
bash scripts/test.sh cp32            # 212/0  (street-edit owner)
```

The 2 400-case fuzz was **not** run by me in this pass (QA isolates scenarios). Given the
block-count collapse in §3, a clean fuzz run should wait for the union/oracle patch;
running it now would only measure the same hole-as-block defect at scale.
