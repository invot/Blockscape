# SEED-CANARY — cases 25 / 35 / 42 are clean

Two narrow `LotTiler.gd` edits, both inside the existing strict tests. No tolerance, golden,
`PLAN_SHAPE` or schema change; the QA fuzz suite was not run (the settled seeded suite is the
owner's). Read-only reproduction:

```
GODOT="$(bash scripts/godot.sh)"; "$GODOT" --headless --path . \
  -s res://agent-runs/community-planner/wave-5/SEED-CANARY.probe.gd
```

The probe rebuilds each case from its index alone — `RandomNumberGenerator.seed =
FUZZ_SEED + index * 7919`, the shipped `_random_boundary()` / `_edge_rows()` with arcs on even
indices, `perimeter_street = false` — so no generic fixture stands in for a case. Both alley
settings are run; they agree.

## 1. Canary 25 and 42: the uncovered rows were phantoms

Independent membership test on the reported rows before the change:

```
case 25 courts  block_2ac50503  untyped 0.70 + 0.70 m²   samples 7/7 and 20/20 inside commons_24
case 42 grid    block_51f7b0bd  untyped 2.89 m²          samples 12/12 inside commons_25, err 0.000
```

Every sample point of the "uncovered" row lay inside an item, and case 42's area total was
exact — boolean twins of `commons` handed back by the leftover subtraction, not land.

Fix in `check_coverage()`: a leftover piece is reported only when no single item covers 99 % or
more of it (`_intersection_area(piece, [item])` against the piece's own area). Real slivers are
still reported; a twin of an item is not. The check stays independent of the allocator — it
measures the emitted polygons, not the tiler's bookkeeping.

## 2. Canary 35: a tiled lot sat inside another

```
before: block_59a579e9/lot_3 (3 vertices, 4.115 m²) x block_59a579e9/lot_15 (10 vertices, 11.138 m²)
        overlap 4.1153 m², err 0.00517
```

`lot_3` was a 4.115 m² triangle wholly inside `lot_15`. It came from **tiling**, not from the
leftover/commons path: `_emit_leftover()` entered with `lots=16` (all tiled), and `lot_15` was a
tiled lot demoted to `commons` by the access rule. The strip had been subtracted against the
placed rings, but Clipper returned a lobe that survived the nearly-coincident edges, and the old
guard only ran when the choice had been split.

Fix in `tile_with_stations()` (both the freeform and the station path): every candidate is
checked against the placed rings before it becomes an item; when it overlaps, the placed rings
are subtracted and only the clear remainder is kept (dropped when nothing is left). An item can
no longer overlap a placed one, whatever produced it.

## 3. After (same probe, same seeds)

| case | err before | err after | untyped | overlaps |
|---|---|---|---|---|
| 25 courts `block_2ac50503` | 0.093 % | **0.093 %** | 0.70 + 0.70 → **none** | none |
| 35 courts `block_59a579e9` | 0.517 % | **0.049 %** | none | 4.1153 → **none** |
| 42 grid `block_51f7b0bd` | 0.000 % | **0.000 %** | 2.89 → **none** | none |

Item counts are unchanged (25 / 26 / 28), `outside` is empty everywhere, and both alley settings
give identical rows.

## 4. Gates at the pause

| Gate | Result |
|---|---|
| `check.sh` | OK |
| `cp14_lot_tiling` | 154 / 0 (includes the alley-garage side_turn + pin regression) |
| `cp45_presets` | 895 / 0 |
| `cp34_gaps_alleys` | 201 / 0 (run only, QA owns the file) |
| `cp55_repro` | **266 / 0** — S2-COMMIT fixture green (84 parcels, 24 rear garages) |
| `be_street_loops` | 31 / 0 |
| `COVERAGE-DIAG` mixed_400 | 0 failing of 27, overlaps 0.00, outside 0.00 |
| `COVERAGE-DIAG` courts | 0 failing of 4 |
| `cp53_perf` | last run 131 / 11 — goldens and `PLAN_SHAPE` untouched, deliberately not re-baselined |

## 5. Where the edits stand

* `systems/community/generation/BlockExtractor.gd` — street-loop fix (island restored inside the
  road hole, own holes kept).
* `systems/community/generation/LotTiler.gd` — alley-garage rule, the two canary fixes above.
* `tests/test_be_street_loops.gd` — new (31 assertions); `tests/test_cp14_lot_tiling.gd` — one
  added regression (side_turn + pin).

No further production or test edit is being made while the seeded suite runs.
