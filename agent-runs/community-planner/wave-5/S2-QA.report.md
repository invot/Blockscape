# S2-QA — scenario 2 release coverage (tests only)

Scope: install the scenario 2 release coverage in the two CP5.5 test files, keep the
original 140 × 100 m repro as a strict regression, and hand the exact current failure
back to the production owners. **No production file, tolerance or existing scenario 3
assertion was changed.** Wave 6 owns the zoned S3 release fixture in CP6.1; the S3 tests
here are the current quick repro plus the SAVE-REVIEW-corrected map checks.

Files touched:

- `tests/test_cp55_repro.gd` — scenario 2 regression rewritten to the refusal chain; new
  `test_s2r2_strict_garage_on_current_geometry`; `_rectangle_plan()` gained a seed
  parameter (default 1, so every existing call is unchanged).
- `tests/test_cp55_invariants.gd` — scenario 2 moved to S2-R2 (six entries) with
  connected-end, garage and committed-garage stability checks; `_commit()` now returns
  the commit command's refusal text (diagnostic only); new helpers only.
- `agent-runs/community-planner/wave-5/S2-QA.{report.md,done,repro.log,s2_only.log,`
  `s3_only.log,invariants.log}` and `S2-QA.run_one.gd` (QA evidence).

## 1. Exact fixtures

```
S2-R2 (release fixture, used by both new checks)
  boundary : 180 x 120 m, corners (-90,-60) (90,-60) (90,60) (-90,60)
  entries  : edge 0 t = 0.2, 0.5, 0.8  ROAD
             edge 2 t = 0.2, 0.5, 0.8  ROAD
  params   : pattern grid, seed 9, rear_alleys true, greenway true,
             perimeter_street false, every other PlanParams default

S2 diagnostic (the original repro, unchanged geometry)
  boundary : 140 x 100 m, corners (-70,-50) (70,-50) (70,50) (-70,50)
  entries  : edge 0 t = 0.5  ROAD
  params   : pattern grid, seed 9, rear_alleys true, greenway true
```

The 140 × 100 m fixture is still the exact original test geometry. It was **not**
replaced or re-pointed at S2-R2.

## 2. What each test now asserts

### `cp55_repro::test_scenario_two_rear_alley_commit` (140 × 100 m)

The regression is the whole chain after a legitimate refusal, not an invented alley:

1. evaluation leaves its inputs untouched;
2. the carve refusal is explicit (`alley_refused`) and its code is one of the shipped
   `AlleyCarver` codes (`S2_REFUSAL_CODES`);
3. the refusal leaves **no** block claiming an alley and **no** `alley` edge;
4. no lot has an `a:` access edge and no lot reports `garage = rear_alley`;
5. the plan **commits cleanly** (prepare and commit both `ok`, treasury charged);
6. every committed parcel's garage equals the garage its own lot evaluated with, and no
   committed parcel reports `rear_alley`.

The old assertions "rear alleys carve at least one alley block" / "a committed lot
reports rear_alley" were removed from this fixture because they contradicted its real
behaviour; they were replaced by the stricter no-invention checks above, not loosened.

### `cp55_repro::test_s2r2_strict_garage_on_current_geometry` (S2-R2)

- ≥ 2 distinct `alley` street-graph edges;
- every `a:` access key names one of those real alley edges (no nonexistent garage);
- every unpinned lot whose access is an alley reports `garage = rear_alley`.
- Every offending lot is printed in full for the production owner.

### `cp55_invariants::test_release_scenario_two_alleys_and_garages` (S2-R2)

- ≥ 2 distinct alley edges (`S2_ALLEY_EDGE_MIN`);
- both ends of every alley edge lie within `ALLEY_END_TOL_M` (4.0 m, the
  `AlleyCarver.ENDPOINT_TOLERANCE_M`) of a street or another alley edge — walk/bike
  edges do not count, so a lane ending short of the network fails;
- at least one unpinned lot takes its access from an alley;
- `_garage_failures()` is empty: every unpinned alley-access lot is `rear_alley`, and no
  street lot is `rear_alley`;
- the plan commits; every committed parcel's garage equals its evaluated lot's garage,
  at least one committed parcel is `rear_alley`;
- the stored plan regenerates **exactly the same garage map** (key for key).

### S3

Unchanged. `cp55_repro` scenario 3 still compares the commit's canonical payload
(`to_snapshot()["key_to_segment_ids"]` / `["key_to_parcel_ids"]`) exactly as SAVE-REVIEW
specified, and it passes. The zoned release fixture is CP6.1's job.

## 3. Results on the current tree

Measured tree (`md5sum`): `LotTiler 6016268f`, `AlleyCarver 8517bcae`,
`BlockExtractor 1ca5aeee`, `PlanEvaluator 0f6cb1ec`. This is **not** the 10:41 snapshot
quoted in `RELEASE-FIXTURES.report.md`; the numbers below supersede those for the tests.

| Command | Exit | Result |
|---|---|---|
| `bash scripts/test.sh cp55_repro` | 1 | **143 assertions, 2 failures** |
| `… S2-QA.run_one.gd -- test_release_scenario_two_alleys_and_garages` | 1 | **5 assertions, 3 failures** |
| `… S2-QA.run_one.gd -- test_release_scenario_three_zones_paths_and_reload` | 0 | **18 assertions, 0 failures** |
| `bash scripts/test.sh cp55_invariants` (full file) | not completed | log reached 100/300 fuzz boundaries after 127.8 s; the changed scenario test was run standalone instead (limitation, see §6) |

`cp55_repro` failures (both in the new S2-R2 test):

```
FAIL  test_s2r2_strict_garage_on_current_geometry :: S2-R2: two distinct alley edges carve (got 0)
FAIL  test_s2r2_strict_garage_on_current_geometry :: S2-R2: at least one lot takes its access from an alley
```

The whole 140 × 100 m regression passes on this tree:

```
scenario 2: alley_blocks=0 alley_edges=[] refusals=["endpoint_off_frontage"] blocks=1 lots=49
stage=prepare ok=true counts={lots:16, roads:10, street_m:172.30}
stage=commit  ok=true refusal=''
scenario 2: committed lots=16 rear_alley=0
```

`cp55_invariants` S2-R2 standalone:

```
scenario 2 S2-R2: blocks=9 lots=100 alley_edges=[] alley_lots=0
scenario 2 refusal: The avenue curve is 17 m; its minimum radius is 60 m.
```

## 4. Exact failure for the production owner

### 4a. Current tree — the carve produces no alley at all

S2-R2 evaluates to **9 blocks / 100 lots / 0 alley edges / 0 alley-access lots**, so
there is no garage to label: the failure is upstream of `LotTiler`.

The frontage loop stored on each evaluator block is tagged entirely `gap`, while a
direct `BlockExtractor.extract()` on the same boundary, street graph and params tags the
same block `[street 0.1 m, boundary 33.9 m, street 28.8 m, street 20.8 m, street
18.1 m, street 48.8 m]`. `AlleyCarver._opposing_pair()` therefore finds no eligible
pair and every block is refused. This is a production block-graph/frontage-tagging
regression (owner: `PlanEvaluator`/`BlockExtractor` lane responsible for the current
`6016268f`/`1ca5aeee` change; integrator should route it).

### 4b. S2-R2 commit is additionally refused by a street validator

```
The avenue curve is 17 m; its minimum radius is 60 m.
```

This blocks the "commits and keeps real committed garages" half of the invariant
independently of the alley carve. Owner: the street-synthesis / validation gate that
emits this message (CP2.3 street generation / wave-6 integrator), not QA.

### 4c. The garage failure itself (last snapshot that carved alleys)

`RELEASE-FIXTURES.verify.log` (seeds 1, 9 and 42 identical) had 17 alley-access lots;
**11 reported `garage = front`**. These are the exact lot keys to fix:

```
block_20e0e4c3/alley_a/lot_0   garage=front
block_20e0e4c3/alley_a/lot_1   garage=front
block_20e0e4c3/alley_a/lot_5   garage=front
block_20e0e4c3/alley_b/lot_1   garage=front
block_20e0e4c3/alley_b/lot_2   garage=front
block_20e0e4c3/alley_b/lot_3   garage=front
block_79e5eeda/alley_a/lot_2   garage=front
block_79e5eeda/alley_a/lot_3   garage=front
block_79e5eeda/alley_b/lot_0   garage=front
block_79e5eeda/alley_b/lot_1   garage=front
block_79e5eeda/alley_b/lot_3   garage=front
```

Owner: CP1.4 / CP2.2 `LotTiler` garage assignment → handoff CP6.1. The strict test that
will hold the fix is `cp55_repro::test_s2r2_strict_garage_on_current_geometry`; it will
print exactly this list again once alleys carve.

## 5. Why the fixtures satisfy DESIGN §13

- **Scenario 2** asks to "turn on rear alleys for two blocks". S2-R2 gives a 180 × 120 m
  grid with a street on both long sides of the interior strips: two distinct alley edges
  split two blocks and 17 lots take their access from them on the snapshot that carved.
  The six entries are a normal player gesture (three road entries per long edge), not a
  hand-written street; the end rule is enforced by the test (4 m to a street/alley at
  both ends). The 140 × 100 m diagnostic is kept because its single-entry block is the
  opposite case: it commits but legally refuses the alley, and that refusal chain is the
  coverage regression.
- **Scenario 3** is not re-specified here. The current quick repro passes its entries,
  Gate 3 (51.7°), quote and corrected reload-map checks. Adding park/commercial zones is
  CP6.1's zoned release fixture work.

## 6. Limitations

- The full `cp55_invariants` file (2,400 fuzz evaluations) was cut off at 100/300 after
  127.8 s on this loaded checkout; its changed scenario test was verified standalone.
  The standalone run uses the same `TestCase` instance and the same one-frame startup
  as `tests/run_tests.gd`.
- The connected-end assertion never saw an alley edge on this snapshot, so it did not
  exercise a positive case here; it is written against real geometry and will bind as
  soon as the carve returns edges.
- No browser/UI check: this is headless kernel coverage.
- The tree is a moving target (parallel lanes changed `LotTiler`, `AlleyCarver`,
  `BlockExtractor` during this review). The md5s in §3 identify exactly what was
  measured.

## 7. Commands

```
bash scripts/test.sh cp55_repro
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/S2-QA.run_one.gd \
    -- test_release_scenario_two_alleys_and_garages
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/S2-QA.run_one.gd \
    -- test_release_scenario_three_zones_paths_and_reload
bash scripts/test.sh cp55_invariants   # not completed (see §6)
```
