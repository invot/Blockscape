# ALLEY-GARAGE — the garage follows the resolved access

Production change: **`systems/community/generation/LotTiler.gd` only** (`_make_lot` plus one
helper). No gate, tolerance, golden, `PLAN_SHAPE` or test file edited. Evidence probe:
`ALLEY-GARAGE.probe.gd` / `.probe.log`.

## 1. What was wrong

`_make_lot()` set `rear_alley` only when the lot's **rear point** was within
`alley_access_tolerance_m` of an alley stretch. A lot whose **served edge** is an alley — a lot
fronting the alley directly, or one that only has the `frontage_stretches` fallback
`_has_legal_access()` accepts — kept the plan's default garage. That is the S2-PLAYABLE
reading: 24 lots with genuine alley access, 12 of them still on a `front` garage. DESIGN §6.4.8
keys the garage to the access, not to the allotment's rear geometry.

## 2. The fix

One assignment, after the access is resolved (rear-alley proximity first, then the frontage
span / fallback that `_has_legal_access()` accepts):

```gdscript
if not bool(station.get("garage_pinned", false)) \
        and _serves_from_alley(loop, access_edge, frontage_stretches):
    garage = &"rear_alley"
elif corner and garage == &"side_turn":
    garage = &"side_turn"
```

`rear_alley` is **forced** on an alley lot — DESIGN §6.1 — and `PlanParams.GARAGES` is
front/rear_alley/side_turn only, so `side_turn` does **not** survive an alley access; it stays
the garage of ordinary street corners (a lot whose access edge is a street).

`_serves_from_alley()` asks the loop's own stretches whether the **resolved** access edge is an
alley (and, when no edge was chosen, whether any serving frontage stretch is one). It runs after
access resolution, so every path that can make an alley the access is covered.

What is deliberately **not** rewritten:

* an explicit user pin — `set_lot_garage` arrives as `garage_pinned` and, at the `tile()` level,
  writes the lot's garage and `pinned = true` after tiling;
* `side_turn` on a street corner (no alley access) — the corner rule keeps its meaning.

## 3. Evidence (real evaluated plans, internal blocks)

```
grid 200x200 rear alleys:               lots=221  alley_access=9   rear_alley=9   front=0
mixed 400x400 rear alleys:              lots=1059 alley_access=44  rear_alley=44  front=0
grid 200x200 no rear alleys (control):  lots=209  alley_access=0   rear_alley=0   front=0
grid 200x200 side_turn garages:         lots=221  alley_access=9   rear_alley=9   other=0
pin case block_3e3afbeb/alley_a/lot_0:  garage=front pinned=true  (an explicit pin wins)
```

Before the fix those alley-access lots split by the rear-proximity test; the S2-PLAYABLE log
reported 12 of 24 on a front garage. After it, **every** alley-access lot carries `rear_alley`,
the no-alley control is untouched (0 alley lots, unchanged lot count), `side_turn` plans keep
their corner garage, and an explicit pin still wins.

## 4. Gates after the change

| Gate | Result |
|---|---|
| `check.sh` | OK |
| `cp14_lot_tiling` | **154 / 0** (includes the new side_turn + pin regression) |
| `cp45_presets` | 895 / 0 |
| `cp34_gaps_alleys` (QA's file, run only) | **201 / 0** |
| `cp55_repro` | **266 / 0** |
| `be_street_loops` | 31 / 0 |
| `cp53_perf` | 131 / 11 — goldens pinned to the pre-fix plan, deliberately not updated |

## 5. Remaining seeded canaries (direct seed builder, not a generic fixture)

`SEED-CANARY.probe.gd` rebuilds the cases from `FUZZ_SEED + index * 7919` with the same
`_random_boundary()` / `_edge_rows()` the fuzz suite uses (`perimeter_street = false`, arcs on
even indices). Both alley settings give the same rows:

| case | block | err | items | untyped | overlaps |
|---|---|---|---|---|---|
| 25 courts | `block_2ac50503` | 0.093 % | 25 | none (the 0.70 + 0.70 phantom rows are gone) | none |
| 35 courts | `block_59a579e9` | **0.049 %** | 26 | none | none (the 4.1153 m² lot_3 x lot_15 was a real overlap, now fixed) |
| 42 grid | `block_51f7b0bd` | 0.000 % | 28 | none (the 2.89 m² was a phantom) | none |

All three canaries are now clean; the two fixes behind them are in `SEED-CANARY.report.md`

## 6. One decision for the owner

cp53's goldens and `PLAN_SHAPE` have not been re-baselined (mixed_400's hash moved with the
garage and loop changes); that needs an owner decision.
