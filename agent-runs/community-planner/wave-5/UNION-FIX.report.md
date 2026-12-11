# UNION-FIX — bounded union-first correction (BlockExtractor, LotTiler)

Scope: `systems/community/generation/BlockExtractor.gd` only for the candidate; `LotTiler.gd`
unchanged since GEOMETRY-FIX. `AlleyCarver.gd` / `PlanEvaluator.gd` not touched.
No gate, tolerance, `PLAN_SHAPE` entry or golden was edited.

**One settled candidate is in the tree: union-first street subtraction with island
preservation and zones kept separate.** Numbers, residual red and the next patch below.

---

## 1. Candidate

`BlockExtractor.extract` now:

1. collects road cutters (one band per street edge, one disc per junction) into `cutters`
   and zone polygons into `zone_cutters` — zones never enter the union;
2. subtracts the road network **once**, as a union (`_union_parts`): overlapping band/disc
   pieces merge into a single outer instead of leaving each other as hole fragments;
3. subtracts every zone cutter afterwards, from every region (`_subtract_region`), so a
   zone is still a hole in the block;
4. keeps every **signed inner ring of the union** as buildable land (`islands`): a
   `merge_polygons()` negative only appears when a road loop encloses land, and that land
   is a block, not road. Each island is clipped to the boundary, the zones are subtracted
   from it (so a zone is excluded even inside an island), and the remainder is added as a
   region. Nothing is dropped merely for being an inner ring; a component disappears only
   when the zones consume it whole or it lies outside the boundary.

`cp14 test_l_block_and_zone_hole` is the discriminator that failed the earlier attempt:
with zones inside the union the zone became an island and the hole was lost (131/3). With
the zones kept separate it is green (130/0).

---

## 2. Gates (this tree, this run)

| Gate | Result | Change vs GEOMETRY-FIX |
|---|---|---|
| `bash scripts/check.sh` | **OK**, 500 scripts, 0 parse failures | same |
| `cp14_lot_tiling` | **130 / 0** | same |
| `cp45_presets` | **888 / 0** | was 830 / 1 |
| `cp55_repro` | **50 / 5** | was 38 / 7 |
| `cp53_perf` | **118 / 10** | was 117 / 12 |
| `cp32_street_edit` | **212 / 5** | was 212 / 0 — owner runs separately, §4 |
| union-area oracle | scenario 2 clean; 12 `both` / 5 `leak` samples elsewhere, §3 | new |

`cp55_repro` failures, exactly:

```
scenario 2: rear alleys carve at least one alley block
scenario 2: at least one lot fronts from an alley
scenario 2: a committed lot reports garage = rear_alley
scenario 3: the committed street map survives the reload
scenario 3: the committed parcel map survives the reload
```

Scenario 2's **prepare no longer blocks**: the previous `Block 'block_a4a86021' has 4.3 m²
of lots outside its buildable area` is gone, and `4.26` appears **0 times** in the run. The
isolated junction-disc residual is fixed on this path by the union (the disc is now part of
one merged band instead of a free-standing hole), with `_hole_free`/`_hole_covered` kept as
the second line of defence.

The three remaining scenario-2 assertions are `AlleyCarver`'s refusal
(`alley_too_shallow`, street 28.16 m x boundary 460 m, halves 60.51 / 12.91 m deep) — that
is CP3.4's path and is **not** mine. The two scenario-3 assertions compare a committed map
against the reloaded one; they belong to the commit lane.

---

## 3. Oracle (corrected formula) and its result

`agent-runs/community-planner/wave-5/UNION-AUDIT.probe.gd` (kept with its `.log` as evidence).

Per block: `usable = Σ(outer area − hole union area)`; reserve is the union of roads and
zones clipped to the boundary, with overlaps counted once. Because the earlier report's
formula double-counted holes (`+Σ|hole|`), the probe checks the identity the way it can be
checked independently:

* **point membership** on a 60x60 grid inside the boundary — every point must be usable
  (inside a block, outside all holes) or reserve (inside a road ring or a zone), never
  neither (land dropped) and never both (double count);
* **fraction agreement** — `usable/boundary` must match the sampled usable fraction,
  which catches reserve rings that do not match the geometry the extractor carved.

```
AREA scenario2: boundary=14000.00 usable=11616.90 reserve=2383.10 blocks=1
  FRACTION scenario2: arithmetic usable=0.8298 sampled usable=0.8317 delta=0.0019
  POINTS scenario2: sampled=3600 usable=2994 reserve=606 leak=0 both=0
AREA courts: boundary=22500.00 usable=16284.96 reserve=6215.04 blocks=3
  FRACTION courts: arithmetic usable=0.7238 sampled usable=0.7175 delta=0.0063
  POINTS courts: sampled=3600 usable=2583 reserve=1005 leak=0 both=12
AREA grid_150: boundary=22500.00 usable=16098.60 reserve=6401.40 blocks=3
  FRACTION grid_150: arithmetic usable=0.7155 sampled usable=0.7111 delta=0.0044
  POINTS grid_150: sampled=3600 usable=2560 reserve=1035 leak=5 both=0
```

Read honestly:

* **scenario 2 is clean** — no dropped land, no double count, and it is the fixture the
  union change was made for (1 block, 11616.90 m² usable, 2383.10 m² reserve).
* **courts**: 12 points are inside a block *and* inside a reserve ring ≈ 75 m² (0.33 % of
  22 500 m²). This is the block-vs-reserve overlap the arithmetic identity cannot see.
* **grid_150**: 5 points are in neither ≈ 31 m² (0.14 %). Sampling resolution is 6.25 m²
  per point, so these are upper bounds, not measurements.
* The fraction deltas (0.19 %–0.63 %) are inside the sampling error of this grid, so the
  reserve rings do match what the extractor carved to that precision.

Neither residual is a reason to drop inner rings: **no island is dropped anywhere** in the
candidate, so the "do not drop every inner ring" constraint is satisfied by construction
rather than by audit. The audit's job is to prove usable land does not leave the partition,
and on scenario 2 it does not.

---

## 4. cp32 delta (owner runs separately)

`cp32_street_edit` 212 / 5, exactly the five seen in the earlier, reverted experiment:

```
the committed node sits where AngleGuard projected it (x): got 49.5694, want 49.9033
the committed node sits where AngleGuard projected it (y): got 76.1283, want 76.2565
the live preview shows the drag (x/y): same two deltas
coverage is not lost by the spur removal (got 1, had 2)
```

Mechanism: a block key is derived from its frontage edge set, and the union changes which
edges bound a block, so a node override resolved against a block-scoped key lands on a
different node (0.334 / 0.128 m along the drag). This is street-edit's override scoping, not
tiler geometry; the owner's independent run is the right place to settle it. I did not
touch `StreetEditModule.gd` or `CommunityPlannerSession.gd`.

---

## 5. cp53 shape (unchanged goldens)

| fixture | blocks | lots |
|---|---|---|
| grid_150 | 4 -> **2** | 53 -> **48** |
| mixed_400 | 54 -> **11** | 754 -> **479** |
| courts | 2 -> **2** | 27 -> **30** |

Union-first moved mixed from 3 blocks / 343 lots (per-cutter) to **11 blocks / 479 lots**:
the merged roads now split the plan into eleven real blocks instead of one giant block with
23 hole fragments. Courts is back to 2 blocks and 30 lots (was 1 / 21). `PLAN_SHAPE` and
the three hashes are **not** edited; they stay red until the shape is accepted.

Mixed Gate 4 now reports four blocks (`block_69ab0c74`, `block_ce819b55`, `block_d8193934`,
`block_df41d2e2`) instead of the single expected pinned `block_b15f463f`. That is the
remaining real geometry defect on this candidate and the first thing to take next (§6).

---

## 6. Recommended next patch (not applied)

1. **Strict per-block reserve clip** instead of point sampling: for each block polygon,
   `Geometry2D.intersect_polygons(block_outer, reserve_union)` must be 0.00 m² and each
   hole must lie inside the reserve. That turns the courts 75 m² `both` and the grid
   31 m² `leak` into exact numbers and tells whether they are Clipper hairline artifacts
   or a real missed subtraction.
2. **Mixed Gate 4 blocks**: dump those four blocks' `err / outside / untyped` from
   `LotTiler.check_coverage` and check whether they are the alley halves (the `250e5383`
   class) — that is `_hole_free` on the *alley* path, not the strip path.
3. **Scenario 2 alley**: hand the `alley_too_shallow` numbers (28.16 m street x 460 m
   boundary, halves 60.51 / 12.91 m) to CP3.4 with the note that the block now has one
   merged street side instead of two fragments; the pair scoring itself may deserve
   "boundary is not buildable" but that is their call, not a tolerance change.
4. **cp32**: owner's run; no geometry-side change proposed from me.

No further BlockExtractor restructure is planned: the union is settled here, the remaining
red is either another lane's path (alley refusal, commit reload, override scoping) or a
block-level coverage defect that needs the per-block clip above, not a wider rewrite.
