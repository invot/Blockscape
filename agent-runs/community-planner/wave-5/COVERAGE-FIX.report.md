# COVERAGE-FIX — the 200 m² cutoff, remnant typing, and mixed Gate 4

Scope: `BlockExtractor.gd` and `LotTiler.gd` only. `AlleyCarver.gd`, `PlanEvaluator.gd`,
`StreetEditModule.gd`, `CommunityPlannerSession.gd` untouched. **No commit, no gate,
tolerance, `PLAN_SHAPE` entry or golden changed.**

---

## 1. Isolating the grid_150 leak: it is the 200 m² cutoff, not lost pieces

`BlockExtractor.extract` dropped every region with `absf(signed_area) < min_area`
(`MIN_BLOCK_AREA_M2 = 200.0`). Re-running the same boundary/graph twice
(`COVERAGE-DIAG.probe.gd`, 80 x 80 sample grid):

```
CUTOFF grid_150 cutoff_200: blocks=2 lots=117 leak_points=4
  leak at (57.19, 70.31)
  leak at (57.19, 72.19)
  leak at (59.06, 70.31)
  leak at (59.06, 72.19)
CUTOFF grid_150 cutoff_0:   blocks=3 lots=117 leak_points=0
```

With `min_block_area_m2 = 0` the leaks disappear and the block count rises by one: the
four samples are a single **17.84 m² piece** at (59.04, 72.34). So the leak is the
intentional cutoff, not a lost valid piece — but dropping it still violated DESIGN §6.4
("each remaining polygon is a block"), and it was the whole of the grid leak.

## 2. Fix: sub-threshold pieces leave as typed commons remnants

* `BlockExtractor.extract` keeps the cutoff for block identity, keys, overrides and lot
  logic (existing callers unchanged), but a sub-threshold region is no longer skipped: it
  is appended as a block with `"remnant": true`, a stable `remnant_<hash>` key derived from
  centroid + area, and its holes.
* `LotTiler.tile` short-circuits a remnant block to **one `commons` item** (`_remnant_items`):
  no frontage, no access, no lots, `kind = "commons"`. The land is typed and Gate 4 can see
  it, and it cannot be sold as a lot.

Result on the same fixture, cutoff **active** (the production path):

```
CUTOFF grid_150 cutoff_200: blocks=3 leak_points=0
EXACT grid_150 cut200: boundary=22500.00 usable=18194.78 residual=4305.22
                       sum=22500.00 unused_by_cutters=0.00
```

The exact clipped audit now closes: `usable + residual == boundary` and **no residual land
lies outside the actual cutters** (bands + junction discs + zones, overlaps counted once
inside each block by merging its holes and clipping them to their outer). The earlier
`usable + residual = boundary + 17.84` was the audit keeping only positive clip parts —
`clip_polygons()` hands an interior block back as `[subject, -block]`, so a negative part is
a removed block, not land; the probe now sums signs and never re-clips a negative.

## 3. mixed_400 Gate 4 — exact numbers for the three blocks

```
GATE4 mixed_400 block_19d8977d: err=0.07282 outside=0.00 overlaps=0.00 untyped=0.00   holes=0 items=9
GATE4 mixed_400 block_31149304: err=0.14396 outside=0.00 overlaps=0.00 untyped=192.03 holes=0 items=14
GATE4 mixed_400 block_94a3b180: err=0.04788 outside=0.00 overlaps=0.00 untyped=159.88 holes=0 items=14
GATE4 mixed_400: failing blocks=3 of 27
GATE4 courts:    failing blocks=0 of 4
```

Facts that follow from the numbers, no pinned failure added:

* all three have **no outside land, no overlap, and no holes**: the zone holes are not the
  cause (mixed has two zones; none of these blocks carries one);
* two of them report **untyped** remainders of 192.03 m² and 159.88 m² — deep cores
  (120 m block length against a 20 m lot depth) that `LotTiler` does not type;
* `block_19d8977d` has err 7.28 % and **untyped 0**, so its remainder is not reported as
  untyped: the leftover is either never emitted or emitted inside another item. That is the
  remaining shape of the defect: `_emit_leftover` reports untyped land only when a piece
  survives the merge/absorb path; a piece that is absorbed into a neighbour can leave the
  block short with no untyped row.
* courts is clean (0 of 4). Its two extra blocks are the typed remnants from §2.

## 4. Gates

| Gate | Result | note |
|---|---|---|
| `check.sh` | **OK**, 500 scripts, 0 parse failures | |
| `cp14_lot_tiling` | **130 / 0** | |
| `cp45_presets` | **898 / 0** | up from 880: remnant commons are typed |
| `cp55_repro` | **135 / 3** | scenario 2 only, see §5 |
| `cp32_street_edit` | **212 / 6** | +1 vs last run, owner runs separately |
| `cp53_perf` | **118 / 12** | shape/hashes red, untouched |
| `COVERAGE-DIAG.probe.gd` | **PASS** | |
| `UNION-REVIEW.probe.gd` | **PASS** | unchanged |

cp53 exact reds: shape grid 48 lots / 3 blocks, mixed 535 / 27, courts 30 / 4; three hashes;
Gate 4 mixed (three blocks, new keys vs the pinned `b15f463f`); and a new
`grid_150: every re-tiled block touches a moved edge: got 1, want 0` — a block whose items
changed without touching the moved edge, which needs the perf lane's eye before shape is
accepted.

cp32's sixth failure is `coverage is intact: the same blocks still cover edge to edge:
got 2, want 3` — the fixture gains a remnant block, so its edge-to-edge count moves by one.
Reported, not worked around: that test belongs to the street-edit owner.

## 5. Corrections to the earlier handoff conclusions

* **Scenario 3 reload (UNION-REVIEW §5 was wrong).** I reported that the two "committed
  street/parcel map survives the reload" failures were kernel content, i.e. that the maps
  really differed. **SAVE-REVIEW edited the equality check while I was running and proved
  the IDs are intact**: the failure was the test's comparison (a key-type/representation
  mismatch), not geometry and not the save. UNION-REVIEW's "kernel content" conclusion is
  withdrawn; the serialisation is fine.
* **Scenario 2 standing diagnosis withdrawn.** ALLEY-FIX removed the street x boundary
  pairing from `AlleyCarver`, so the `alley_too_shallow` reason recorded in GEOMETRY-FIX
  (street 28.16 m x boundary 460 m, halves 60.51 / 12.91 m) is **stale** and must not be
  used. What the current tree shows is only this: scenario 2 evaluates to
  `blocks=1 lots=49 alley_blocks=0`, block `block_5fa3faa2` (11616.9 m², `alley=false`),
  no blocking issues, no alley edges, and the committed plan has 16 lots with no
  `rear_alley` garage. The refusal itself is CP3.4's to re-diagnose against the post-ALLEY-FIX
  carve.

## 6. Recommended next patch (not applied)

1. `_emit_leftover`: after the absorb pass, any remaining buildable area must be emitted as
   commons **even when the absorb succeeded partially** — that is `block_19d8977d`'s
   err-with-no-untyped. Assert in the probe that for every block
   `buildable == Σ items + untyped` (0.01 m²).
2. Only then re-run the shape/hash decision for cp53 (mixed 3 blocks, courts 4, grid 3).
3. cp32's edge-to-edge count belongs to the street-edit owner; it moves with the block list
   by construction, not by a coverage loss (its `err` is 0.0008).
