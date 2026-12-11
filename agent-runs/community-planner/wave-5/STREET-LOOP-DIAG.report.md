# STREET-LOOP-DIAG — enclosed road loops: diagnosis and the bounded fix

Production change: **`systems/community/generation/BlockExtractor.gd` only** (LotTiler source
untouched in this step). New regression: `tests/test_be_street_loops.gd` (31 assertions).
No golden or gate edited.

## 1. Diagnosis (read-only probe, before the fix)

`STREET-LOOP-DIAG.probe.gd`, 200 x 200 boundary (40000 m²), half width 6 m, `rear_alleys: true`:

| case | street | blocks | biggest | holes | whole-boundary block |
|---|---|---|---|---|---|
| A | straight street across the plan (control) | 2 | 18800 | 0 | no |
| B | closed square loop, 4 edges | 1 | 40000 | 1 | **yes** |
| C | closed circular loop, 12 edges | 1 | 40000 | 1 | **yes** |
| D | one self-loop edge (`a == b`) | 1 | 40000 | 1 | **yes** |
| E | two separate square loops | 1 | 40000 | 2 | **yes** |

Every per-edge band was CCW and simple (circles included), so winding was never the problem.
The traced union:

```
TRACE outers=1 islands=1
  outer n=12 signed=880.00 simple=true ccw=true
  clip(boundary, outer) -> 2 pieces [40000.0, -880.0]
  island n=4 signed=64.00
```

`[+boundary, -road]` is correct for an interior annulus. The defect was the next step: the
enclosed island was restored, then subtracted by every region's **raw outer ring**, which for the
shell is the whole boundary — so the 64 m² island (which lies inside the road hole, not inside
emitted land) was deleted. That is S2-PLAYABLE's whole-boundary block with no cutters.

## 2. The bounded fix

In `BlockExtractor.extract()`, the island pass no longer subtracts `region["outer"]` as if it were
solid. Emitted land is the region's **usable** geometry — outer minus its holes:

* `_subtract_region(piece, outer)` still removes what is outside the shell;
* pieces that fall **inside a hole of that region** are restored as land, and keep their own
  holes (a zone reserved out of the loop's interior stays reserved — without this, a 40 x 40 m
  zone inside a 108 x 108 m interior came back as buildable land).

Order is unchanged, so the island is still cut by roads and zones before it meets the emitted
land: shell and island both survive later streets and zones.

## 3. After the fix (same probe)

| case | blocks | what they are |
|---|---|---|
| A control | 2 x 18800 | unchanged |
| B small square loop | shell 40000 (road hole) + **64 m² remnant** | interior restored |
| C circular loop | shell + **2486.31 m² block, frontage 178.8 m** | interior restored as frontage land |
| D self-loop | shell + **119.29 + 4.58 m² remnants** | restored |
| E two loops | shell + **64 + 64 m² remnants** | both interiors restored |
| F large loop (120 x 120 m) | shell + **11664 m² block, frontage 432.0 m** | distinct frontage block |
| G large loop crossed by a later street | **4 blocks**, 0 holes (10896.38 x2, 5184.00 x2) | shell and interior both split |
| H loop clipped by a concave boundary | 2 blocks (23176.57 + 784.00), 0 holes | clipped case restored |

## 4. Regression (`tests/test_be_street_loops.gd`, 31 assertions, all pass)

1. a large loop's enclosed interior is a **distinct frontage block** (108 x 108 m, frontage
   432 m, not a remnant) and the shell keeps exactly one road hole;
2. two loops restore both interiors (48 x 48 m each, each with frontage);
3. a later street crossing the loop splits shell and interior into four blocks, none with a hole,
   all with frontage, and the four blocks plus the two road bands equal the whole plan;
4. a loop clipped by a concave (reflex) boundary restores what it encloses (2 blocks, plan area
   accounted);
5. a zone inside the loop is still reserved: the interior keeps its footprint and carries the
   zone as a hole of the zone's own area.

## 5. Gates after both changes

| Gate | Result |
|---|---|
| `check.sh` | OK |
| `be_street_loops` | **31 / 0** |
| `cp14_lot_tiling` | 154 / 0 (with the alley-garage regression) |
| `cp45_presets` | 895 / 0 |
| `cp34_gaps_alleys` | 201 / 0 |
| `cp55_repro` | **266 / 0** |
| `COVERAGE-DIAG` mixed_400 | 0 failing of 27, overlaps 0.00, outside 0.00 |
| `COVERAGE-DIAG` courts | 0 failing of 4 |
| `cp53_perf` | 131 / 11 — goldens and `PLAN_SHAPE` still pinned to the pre-fix plan, deliberately not updated |
| warm perf | 16.2 s for the perf suite |
