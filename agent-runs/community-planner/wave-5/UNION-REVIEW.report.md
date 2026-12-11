# UNION-REVIEW — bounded corrections to the union-first extractor

Scope: `systems/community/generation/BlockExtractor.gd` only. `LotTiler.gd` unchanged since
GEOMETRY-FIX. `AlleyCarver.gd`, `PlanEvaluator.gd`, `StreetEditModule.gd`,
`CommunityPlannerSession.gd` untouched. **No gate, tolerance, `PLAN_SHAPE` entry or golden
changed.** One candidate, settled on the evidence below.

---

## 1. The three defects from the review, and the bounded fix

### 1.1 Stale islands restored land where a later road crosses them (courts `both=12`)
`_union_parts` merges incrementally and treats every outer it has already merged as
**filled**. A negative ring recorded inside outer A stays in the global `islands` list; when
a later road cutter is merged into A, the negative is no longer a hole of A, but the island
was already recorded — so re-adding it restored land under the later road.

Fix: an island is now a **candidate**, not final land. For every candidate the extractor
`Geometry2D.intersect_polygons(area_poly, island)` keeps **all** parts, then subtracts the
**full road cutter set** (`cutters`, not the merged outers) and then every zone cutter, so a
later road is reserved even inside an old hole, and a zone is excluded even inside an
island.

### 1.2 Only the largest island intersection survived
The old code kept `best`/`best_area` from the boundary clip. A concave boundary cuts one
island into several pieces; the others were dropped. Fix: every part with
`signed_area > 0.01` becomes a region.

### 1.3 `_inside_any` skipped a fragment on one point
De-duplication is no longer a point test: each fragment is subtracted **exactly** from the
land that already exists (`_subtract_region` against every region's outer), and only a
non-empty remainder is appended. `_inside_any` is deleted.

Zones keep their own path (subtracted after the union from blocks *and* from island
fragments), so `cp14 test_l_block_and_zone_hole` stays green: verified 130/0.

---

## 2. Proof: `UNION-REVIEW.probe.gd` (public extractor only)

Built with a synthetic street graph, so no plan generator is in the loop.

**A. Road loop + later crossing cutter.** 100 x 100 boundary; a closed road loop at
(20,20)-(80,80), half width 3; a straight road `(48,0)-(48,100)` that crosses the loop and
is merged into the loop outer *after* it. Enclosed land = (23,23)-(77,77).

```
CASE A_loop_then_crossing: blocks=4 interior_fragments=2 boundary=10000.00
  usable_sum=8047.14 union=8047.14 overlap=0.0000 worst=0.0000
  FRACTION A: arithmetic=0.8047 sampled=0.8244 points=6400 leak=0 both=0
```

The two interior fragments are 1188.00 m² (x 23-45) and 1404.00 m² (x 51-77) — the crossing
band is reserved, the land on both sides survives, and blocks cover **0.0000 m²** of road.

**B. Concave boundary with two island intersections.** U-shaped boundary 6520 m²; the loop
encloses (23,13)-(77,67) and the notch of the U cuts it in two.

```
CASE B_concave_two_fragments: blocks=3 interior_fragments=2 boundary=6520.00
  usable_sum=5335.14 union=5335.14 overlap=0.0000 worst=0.0000
  FRACTION B: arithmetic=0.8183 sampled=0.8471 points=4160 leak=0 both=0
  WARN B: usable fraction 0.8183 vs sampled 0.8471 (188.1 m2)
```

Both 378.00 m² fragments survive (previously only the largest would have). `leak=0` and
`both=0` are exact on the sampling grid: no point is neither usable nor reserve, none is
both. The 188.1 m² fraction warning is **reported, not asserted**, and is not resolved: the
two decisive checks above are exact Clipper areas, while the warning compares them with a
6.25 m²-per-sample fraction. It is listed as residual R3, not as a pass.

---

## 3. Real-fixture audit (`UNION-AUDIT.probe.gd`, sampling, 3600 points)

```
scenario2: usable=11616.90 reserve=2383.10 blocks=1  leak=0 both=0
courts   : usable=16223.55 reserve=6276.45 blocks=3  leak=0 both=0
grid_150 : usable=16098.60 reserve=6401.40 blocks=3  leak=5 both=0
```

* **courts `both` 12 -> 0**: the stale-island overlap is gone (was 12 points ≈ 75 m² inside
  both a block and a road ring; now none).
* **grid_150 `leak` 5** (≈ 31 m² at 6.25 m²/point, 0.14 % of 22 500 m²): still open, R2.
* usable fractions agree within 0.19-0.44 % on all three.

---

## 4. Gates

| Gate | Result | vs UNION-FIX |
|---|---|---|
| `check.sh` | **OK**, 500 scripts, 0 parse failures | same |
| `cp14_lot_tiling` | **130 / 0** | same |
| `cp45_presets` | **880 / 0** | same green |
| `cp55_repro` | **135 / 3** | was 50 / 5 |
| `cp32_street_edit` | **212 / 5** | same, owner runs separately |
| `cp53_perf` | **118 / 10** | same count, better shape |
| `UNION-REVIEW.probe.gd` | **PASS** (A and B decisive checks) | new |
| `UNION-AUDIT.probe.gd` | 1 failure (grid_150 leak 5) | courts fixed |

`cp55_repro` remaining, exactly:

```
scenario 2: rear alleys carve at least one alley block
scenario 2: at least one lot fronts from an alley
scenario 2: a committed lot reports garage = rear_alley
```

All three are `AlleyCarver`'s `alley_too_shallow` refusal (CP3.4's path). Scenario 2 no
longer blocks at prepare ("scenario 2 blocking issues: 0", coverage 0) and commits 16 lots.

cp53 shape now: grid 48 lots / 2 blocks, mixed **535 lots / 25 blocks** (was 479/11),
courts 30 lots / 2 blocks. `PLAN_SHAPE` and the three hashes remain untouched and red.

---

## 5. Kernel effect vs String/StringName rendering

Scenario 3's two reload assertions ("the committed street map / parcel map survives the
reload") were red in UNION-FIX and are **green now, with the same comparison code in
`tests/test_cp55_repro.gd`**. That settles the question: the earlier mismatch was **kernel
content** (block/lot keys and counts changed by the extractor between the committed plan and
the reloaded one), not a `String` vs `StringName` rendering difference in QA's printer. No
render bug was found, and no test was edited. Scenario 3 now also re-quotes identically
(`3815458` vs `3815458`).

---

## 6. Residuals (none of them accepted into a golden)

* **R1 — mixed_400 Gate 4**: exactly three blocks fail, as the test's own wording expects
  ("only the three pinned blocks fail Gate 4"), but with new keys (`block_19d8977d`,
  `block_31149304`, `block_94a3b180`) instead of `block_b15f463f`. Block keys derive from
  the block's frontage edge set, and the union changed the edge sets. Next step: dump those
  three blocks' `err / outside / untyped` and see whether they are alley halves
  (`_hole_free` on the alley path), then decide whether the pinned key list is stale.
* **R2 — grid_150 leak, 5 samples ≈ 31 m²**: no block and no reserve ring contains them.
  Needs an exact per-block reserve clip, not sampling.
* **R3 — case B fraction warning, 188.1 m²**: exact checks pass; the fraction cross-check
  disagrees. Not claimed as clean.
* **R4 — cp32, 5 assertions**: the block-keyed node override lands 0.334 / 0.128 m off
  `AngleGuard`; street-edit's own run owns it. No geometry change proposed from here.
* **R5 — scenario 2 alley**: `alley_too_shallow` (street 28.16 m x boundary 460 m, halves
  60.51 / 12.91 m). CP3.4.

## 7. Next patch (not applied)

1. Exact per-block reserve clip: for every block, `intersect_polygons(outer, reserve_union)`
   must be 0.00 m² and every hole must lie inside the reserve. This converts R2 and R3 into
   exact numbers and is the gate that should precede any shape acceptance.
2. Dump R1's three blocks with `LotTiler.check_coverage` and fix the one path that owns the
   gap (alley half vs strip).
3. Only after R1/R2 are green: accept shape, then hashes. No golden edit before that.
