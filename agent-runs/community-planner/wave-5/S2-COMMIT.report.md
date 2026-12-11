# S2-COMMIT — the playable two-alley fixture, committed for real

Scope: adopt the exact connected fixture from `S2-PLAYABLE.report.md` §1 in the two CP5.5
scenario 2 tests, prove the real commit (prepare, charge, parcel garages, ids), and keep the
original 140 × 100 m refusal regression untouched. **Tests only: no production file, gate,
tolerance or scenario 3 assertion was changed.**

Files touched:

- `tests/test_cp55_repro.gd` — S2 rewritten to the playable fixture as
  `test_s2_playable_alley_commit`; the old `test_s2r2_strict_garage_on_current_geometry`
  (180 × 120, six entries) is gone; new fixture builder, Gate 3 end reader and `_map_ids`
  reuse only. The 140 × 100 m `test_scenario_two_rear_alley_commit` is unchanged.
- `tests/test_cp55_invariants.gd` — `test_release_scenario_two_alleys_and_garages` now builds
  the same fixture; added the Gate 3 angle assertion, the charge equality and the committed
  id resolution. Fuzz cases, scenario 1/3 and every other invariant are untouched.
- This report, `S2-COMMIT.done`, `S2-COMMIT.repro.log`, `S2-COMMIT.s2.log`.

## 1. The fixture, exactly as tested

```
boundary : 200 x 120 m rectangle, x -100..100, y -60..60
entries  : edge 0 (bottom) t = 0.5, mode ROAD            -> one real road entry
params   : pattern grid, seed 9, rear_alleys true, greenway false,
           perimeter_street false, every other PlanParams default
streets  : 25 add_edge records, class local / profile street, straight (bulge 0)
           node keys coordinate-derived m:node:<x*10>_<y*10>, so crossings share nodes
           - 12 horizontals at y = -36 and y = 36, split at x -100,-76,-4,0,4,76,100
           - 12 verticals at x -76,-4,4,76, split at y -60,-36,36,60
           - 1 connector, the real entry node (0,-60) -> shared node (0,-36)
deletes  : every generated `g:` edge of the entry-only base evaluation
```

Both cells (x -76..-4 and 4..76, y -36..36) front a street on all four sides, so each one
carries a legitimate rear alley. The builder is `_s2_playable_plan()` in both test files; it
evaluates the entry-only plan once to read the real entry node key and the `g:` keys, then
assigns the records to `plan.overrides` and returns the plan. Nothing here is hand-placed in
world space and nothing bypasses the session path.

## 2. Results on the measured tree

Tree (`md5sum`, stable before and after the runs):

```
LotTiler       16909de8f596867fab8c2e909df07970
AlleyCarver    5f8c8189e32bb94acdc7270a5b3c8f91
BlockExtractor 0ae624574e940e06df050d7a113e540d
PlanEvaluator  0f6cb1ec6ede3854872a20609eff9d0d
test_cp55_repro.gd       7978b9e99128e0f011e70417c1114a14
test_cp55_invariants.gd  75b6e47825f4ae359c93a11554ff012c
```

| Command | Exit | Result |
|---|---|---|
| `bash scripts/test.sh cp55_repro` | **0** | **266 assertions, 0 failures** |
| `… S2-QA.run_one.gd -- test_release_scenario_two_alleys_and_garages` | **0** | **126 assertions, 0 failures** |

Scenario 2 evaluation and commit:

```
S2 playable: blocks=14 lots=120 alley_edges=["a:block_c44e75e4", "a:block_e8c8c3ba"]
             angle=90.0 alley_lots=12 wrong_garage=0 ends=0 cover_bad=0
stage=prepare ok=true counts={lots: 84, roads: 27, street_m: 1024.0}
stage=commit  ok=true refusal=''
S2 playable: quote=7243288 balance=492756712
S2 playable: committed lots=84 rear_alley=24 wrong=0
```

The 140 × 100 m diagnostic, unchanged, still passes inside the same 266/0 run:

```
scenario 2: alley_blocks=0 alley_edges=[] refusals=["endpoint_off_frontage"] blocks=1 lots=49
stage=prepare ok=true counts={lots: 16, roads: 10, street_m: 172.30}
stage=commit  ok=true refusal=''
scenario 2: committed lots=16 rear_alley=0
```

## 3. What is asserted (no skipped verdict)

### S2 playable (`cp55_repro::test_s2_playable_alley_commit`)

- evaluation leaves its inputs untouched;
- **Gate 2**: the ROAD entry produces an entry node, the plan prepares (`ok`, 84 lots, 27
  roads), and the commit runs on that same evaluation;
- **Gate 3**: `_min_junction_angle()` over the whole graph is 90.0° (floor 45°), and both ends
  of every alley edge land on a street/alley surface within `ENDPOINT_TOLERANCE_M` (4.0 m);
- **Gate 4**: `LotTiler.check_coverage()` is clean on every block (`cover_bad=0`, no overlaps,
  no outside land); the commit's own prepare gate runs too;
- **garages**: 2 distinct `a:` alley edges, every `a:` access names one of them, every unpinned
  alley-access lot is `rear_alley` (the repro guard counts the 12 non-alley-fronting access
  lots, all rear; the invariant counts all 24 access lots, all rear; 0 front in both);
- **commit proof**: `CommunityTransaction.prepare()` ok, `CommunityCommitCommand` executes,
  treasury equals `500,000,000 - 7,243,288`, 84 parcels registered, 24 committed `rear_alley`,
  every committed parcel's garage equals the garage its own lot evaluated with, and every id in
  `key_to_segment_ids` / `key_to_parcel_ids` resolves in the live road network / parcel manager.

### S2 invariant (`cp55_invariants::test_release_scenario_two_alleys_and_garages`)

Same fixture and gates, plus: ≥ 2 alley edges, both ends connected, `garage_failures` empty,
commit ok, committed parcels keep the evaluated garages with ≥ 1 `rear_alley`, the treasury
paid the quote, the stored plan regenerates the **same garage map** key for key, and the
committed street/parcel ids resolve from the reloaded providers.

### 140 × 100 m coverage regression (kept)

The original single-entry geometry, its explicit shipped refusal code
(`refusals=["endpoint_off_frontage"]`, one of `S2_REFUSAL_CODES`), no alley block/edge/lot,
no invented `rear_alley`, a clean prepare + commit, and every committed parcel keeping its
evaluated garage. It fails if the carve stops refusing, if a refusal code is not shipped, if
anything invents an alley, or if the commit verdict is not `ok`. Its geometry is unchanged, so
its diagnostic code needed no update; all refusal codes are printed on every run.

## 4. The Gate 3 end rule, corrected with evidence

The first end check measured each alley end to the nearest street **centreline** and failed all
four ends at 6.00 m — exactly the 6 m street half width. Measuring to the post-carve **block
frontage ring** then failed at 3.00 m with kind `gap`: the ring is trimmed by the alley's own
3 m half width at the mouth, so the ring near the end is the mouth, not the street.

The production rule is `AlleyCarver.validate_alley_line()` against the **pre-carve** block,
where the end sits on the street frontage. The post-evaluation oracle that matches it is the
band surface: `distance_to_centreline - half_width`, with walk/bike edges excluded and another
alley accepted. That measures 0.00 m on all four ends here and is what both test files use now.
The change is in the test oracle only; no production tolerance was touched.

## 5. Limitations

- The full `cp55_invariants` file (2,400 fuzz cases) was not run to completion on this
  checkout; its changed scenario test was run standalone through `S2-QA.run_one.gd`, the same
  `TestCase` instance and one-frame startup as `tests/run_tests.gd`.
- The tree is a moving target (parallel lanes changed `LotTiler` and `BlockExtractor` during
  this work). The md5s in §2 identify exactly what was measured; both suites were green again
  after the last change settled.
- Headless only: no windowed/HUD check. This covers the kernel, transaction and registry path,
  not the visual result.

## 6. Commands

```
bash scripts/test.sh cp55_repro
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/S2-QA.run_one.gd \
    -- test_release_scenario_two_alleys_and_garages
```

Logs: `S2-COMMIT.repro.log` (repro, full), `S2-COMMIT.s2.log` (standalone invariant).
