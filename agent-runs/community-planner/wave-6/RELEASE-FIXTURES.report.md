## Wave 6 release-fixture review (lane QA, tests only)

Scope: choose the **release fixtures** for DESIGN §13 scenario 2 and scenario 3, on the
current tree, without touching production, existing tests or tolerances. Wave 6
implementation stays with CP6.1. Everything below was measured with standalone probes
(`agent-runs/community-planner/wave-6/RELEASE-FIXTURES.*.gd`); no file under `systems/`,
`data/`, `ui/`, `tests/` or `project.godot` was edited by this review.

- Verdict: **fixtures found; S2 and S3 acceptance still RED for production reasons.**
  S2 has a normal-player two-alley layout that keeps the land invariant clean, but 11 of
  its 17 alley lots still report `garage = front`. S3 has a real park + commercial zone
  fixture whose zones carve and whose layouts produce park trails and a parking court,
  but the evaluator does not surface the park trails and the reload key maps differ.
- The original S2 repro is **preserved unchanged** (`tests/test_cp55_repro.gd`,
  `test_scenario_two_rear_alley_commit`); it still drives the real settlement kernel and
  is still red on the alley claims (3 assertions). No assertion was loosened.

### Tree measured

`LotTiler.gd 15d3a54e`, `BlockExtractor.gd 7622a983`, `PlanEvaluator.gd 0f6cb1ec`,
`AlleyCarver.gd fe9ea4c6` (md5). 51 files under `systems/community/` are modified by
parallel lanes on this checkout, so these numbers describe **this** snapshot, not a
released baseline. Every probe was re-run after the last edit; the verify numbers below
are identical on seeds 1, 9 and 42, so they are not one seed's luck.

### Proposed scenario 2 fixture (S2-R2): two blocks, two rear alleys

```
boundary : 180 x 120 m rectangle, corners (-90,-60) (90,-60) (90,60) (-90,60)
entries  : edge 0 (bottom) t = 0.2, 0.5, 0.8  ROAD
           edge 2 (top)    t = 0.2, 0.5, 0.8  ROAD
params   : pattern grid, seed 9, rear_alleys true, greenway true, all other defaults
```

Measured (`RELEASE-FIXTURES.verify.gd`, seeds 1 / 9 / 42 identical):

| Claim | Value |
|---|---|
| blocks | 9 |
| lots | 101 |
| alley edges | **2** — `a:block_20e0e4c3`, `a:block_79e5eeda` |
| lots whose access is an alley | 17 |
| those reporting `garage = rear_alley` | 6 |
| those reporting `garage = front` (**red**) | **11** |
| block land: coverage bad / overlaps / outside | 0 / 0 / 0.00 m² |
| blocks that refused an alley (advisory) | 5 — `split_not_clean` 2, `no_opposing_frontages` 2, `alley_too_shallow` 1 |

**Why it satisfies DESIGN §13 scenario 2.** The player draws one 180 × 120 area, drops
three road entries on each long edge and turns rear alleys on. Two blocks — the interior
strips that have a street on **both** long sides — accept a rear alley: each alley edge is
in the street graph, split its block into `alley_a` / `alley_b` halves, and 17 lots take
their access from that alley (`access_edge` starts `a:`). Those are the only blocks for
which "turn on rear alleys for two blocks" produces an alley, which is exactly the
scenario's claim; the five advisory refusals are the perimeter strips, which the scenario
does not ask to alley. `greenway = true` supplies the "6 m green gap"; merging two lots
and splitting one are CP3.4 override records and stay out of the kernel fixture. The land
invariant is clean on this fixture (no coverage gap, no overlap, nothing outside a
buildable area), so it is the right fixture to carry the scenario's garage acceptance.

**Remaining red is production, not the fixture:** 11 of 17 alley-access lots report
`garage = front` instead of `rear_alley` (`LotTiler` garage assignment; owner CP1.4 /
CP2.2, handoff CP6.1). The fixture is deterministic and land-clean, so it can be adopted
as-is and the acceptance kept strict (`every lot whose access starts a:` →
`garage = rear_alley`).

### Proposed scenario 3 fixture (S3-Z): park + commercial zone

```
boundary : 160 x 120 m rectangle, corners (-80,-60) (80,-60) (80,60) (-80,60)
entries  : edge 0 t=0.5 ROAD, edge 1 t=0.5 BIKE, edge 2 t=0.5 WALK
params   : pattern mixed, seed 13, rear_alleys false, greenway true
zones    : zone_park  category PARK        rectangle x -58..-12, y -36..8   (46 x 44 m)
           zone_shops category COMMERCIAL  rectangle x  -4..54,  y -38..22  (58 x 60 m)
           both with CustomZonePlan.default_params(category)
```

Measured (`RELEASE-FIXTURES.verify.gd`):

| Claim | Value |
|---|---|
| blocks / lots / entries | 1 / 73 / 3 |
| zones resolved and carved | `zone_park:park:2024 m²`, `zone_shops:commercial:3480 m²` |
| block land after the carve: coverage bad / overlaps / outside | 0 / 0 / 0.00 m² |
| park layout | 3 trails + 2 amenity pads |
| commercial layout | 3 pads + **1 parking court, 52 stalls** |
| greenway paths in the evaluation | 2 (`g:path:greenway:1:0`, `g:path:greenway:1:2`) |
| Gate 3 (same rectangle and entries) | 51.7° min junction — holds (≥ 45°) |

**Why it satisfies DESIGN §13 scenario 3.** Unlike the current quick repro, the plan
actually carries two `CustomZonePlan`s: a park and a commercial zone, both interior to
the one block (the carver accepts them and cuts them out as holes, and the block land
stays fully accounted for). The shipped layouts produce what the scenario names: park
trails and amenity pads from `ParkZoneLayout`, building pads plus a 52-stall parking court
from `CommercialZoneLayout`, and the road/bike/walk entries produce the greenway paths.
The Gate 3 measurement on this rectangle/entry set is the wave-5 number (51.7°), which
is above the 45° floor.

**Remaining reds are production:**

1. **Park trails are dropped by the evaluator.** `PlanEvaluator._carve_zones()` reads a
   path's `points` (then `polygon`), while `ParkZoneLayout` emits `polyline`, so the park's
   3 trails never enter `result["paths"]` (only the 2 greenway paths do). Owner CP2.5
   (`PlanEvaluator` / `ParkZoneLayout`); DESIGN §13 names "park trails" explicitly.
2. **Reload key maps differ.** On the zone-free quick repro the commit now succeeds
   (`stage=commit ok=true`) and the quote round-trips (3 815 458 == 3 815 458), but
   `key_to_segment_ids` and `key_to_parcel_ids` do not match after save → wipe → load
   (2 assertions), owner wave-6 commit/registry path.
3. **Zone-bearing commit is not yet verified.** A `-s` probe has no autoloads, so
   `CommunityTransaction.prepare()` cannot run there; the zone fixture was measured at
   evaluation + layout level only. CP6.1's TestCase must commit it and keep Gate 4 strict.

### Original S2 repro: preserved as regression, still red

`tests/test_cp55_repro.gd` was not edited. Re-running it on this tree:

```
scenario 2 blocking issues: 0
stage=prepare ok=true counts={lots: 16, roads: 10, street_m: 172.30}
stage=commit  ok=true refusal=''
scenario 2: alley_blocks=0 blocks=1 lots=49
scenario 2: committed lots=16 rear_alley=0
tests: 50 assertions, 5 failures
```

So the original 140 × 100 one-entry repro now **settles** through
`CommunityTransaction.prepare` → `CommunityCommitCommand` → `CommandStack` (16 parcels,
treasury charged) instead of being refused, but it produces no alley at all
(`AlleyCarver` refuses the single block with `no_opposing_frontages`). Its three alley
assertions therefore stay red, unmodified — that is the regression it is meant to hold
until CP6.1 fixes the carve. The other two failures are the S3 reload map assertions
described above.

### Commands run

| Command | Exit | Result |
|---|---|---|
| `"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-6/RELEASE-FIXTURES.matrix.gd` | 0 | 44 candidate layouts measured over four passes; found the two-alley shape (`RELEASE-FIXTURES.matrix.log`) |
| `… RELEASE-FIXTURES.verify.gd` | 0 | S2 fixture on seeds 1/9/42 + S3 zone fixture (`RELEASE-FIXTURES.verify.log`) |
| `… RELEASE-FIXTURES.drill.gd` | 0 | per-block carve reasons and zone module availability (`RELEASE-FIXTURES.drill.log`) |
| `bash scripts/test.sh cp55_repro` | **1** | `50 assertions, 5 failures` — 3 preserved S2 alley reds, 2 S3 reload reds (`RELEASE-FIXTURES.cp55_repro.log`) |
| `bash scripts/check.sh` (project-wide) | **1** | `parse errors in the project` — this checkout has 51 modified production files from parallel lanes; reported, not attributed to this review (all four probes executed, so they parse) |
| `bash scripts/test.sh` (full suite) | NOT RUN | wave gate; not this review's job |

### Blocker classification

| # | Blocker | Kind | Owner |
|---|---|---|---|
| 1 | 11 / 17 alley lots report `garage = front` | **production** (`LotTiler`) | CP1.4 / CP2.2 → CP6.1 |
| 2 | park trails never reach `result["paths"]` (`polyline` vs `points`) | **production** (`PlanEvaluator._carve_zones`) | CP2.5 |
| 3 | reload changes `key_to_segment_ids` / `key_to_parcel_ids` | **production** (commit/registry) | wave-6 integrator / CP6.1 |
| 4 | original 140 × 100 block refuses the alley (`no_opposing_frontages`), so 0 rear lots | **production** (`AlleyCarver`) | CP2.2 → CP6.1 |
| 5 | 5 of 9 blocks refuse the alley on S2-R2 | production robustness, not blocking the fixture | CP2.2 `AlleyCarver` |
| 6 | zone fixture uncommitted (needs autoloads) | not a defect — test scaffolding | CP6.1 |
| 7 | none of the above needs a fixture change or a looser tolerance | — | — |

### What CP6.1 should do with this

1. Adopt **S2-R2** as the scenario 2 release fixture (180 × 120, six road entries, grid,
   seed 9, rear alleys, greenway) and assert: ≥ 2 distinct `a:` alley edges, every lot
   whose access starts `a:` reports `garage = rear_alley`, the plan commits and the
   committed parcels keep that garage.
2. Adopt **S3-Z** as the scenario 3 release fixture (park + commercial zone, exact
   rectangles above) and assert: both zones resolve and carve, the commercial layout has
   a parking court, the park layout has trails, the entries resolve, Gate 3 holds, and the
   save/reload maps and quote match — keeping Gate 4 at its current strictness.
3. Keep `tests/test_cp55_repro.gd` untouched as the S2 regression through the settlement
   kernel; do not re-point it at the new fixture.
