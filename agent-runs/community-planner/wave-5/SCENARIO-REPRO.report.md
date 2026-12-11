## Wave 5 full-gate QA handoff — scenario 2 and 3 repros isolated (lane QA)

Tests only. No production file touched, no git operation, no new long suite: the scenarios now
have a fast path that runs in seconds, and `test_cp55_invariants.gd` keeps its own copies of
the same two tests unchanged (same fixture numbers, same gates, same assertions — the long
suite was **not** loosened or shortened).

- Files: `tests/test_cp55_repro.gd` (additions only: `_scenario_three_plan()`,
  `test_scenario_two_rear_alley_commit()`, `test_scenario_three_zoned_commit()`, the world
  boot/shutdown and commit helpers they need).
- Verdict: **FAIL** — neither scenario is fixed on the stable snapshot. Precise stage, keys
  and owner below.
- Command for the fast gate: `bash scripts/test.sh cp55_repro` (seconds).

### What the fast repros assert (identical to the suite)

| Scenario | Fixture | Assertions |
|---|---|---|
| S2 rear alleys | 140 × 100 m rectangle, `grid`, seed 9, `rear_alleys = true`, `greenway = true`, one road entry | ≥ 1 alley block; every alley-access lot reports `garage = rear_alley` and no street lot does; the plan **commits**; the committed plan registers lots; **a committed lot reports `garage = rear_alley`**; treasury paid the quote; inputs untouched by evaluation |
| S3 zones/paths | 160 × 120 m rectangle, `mixed`, seed 13, `greenway = true`, road + bike + walk entries | 3 entries resolve; Gate 3 (min junction ≥ 45°); the plan **commits**; quote charged; registry holds 3 entries and both key maps; save → wipe → load returns the same maps, the same 3 entries and the same quote; inputs untouched |

Every fixture is built from explicit numbers (no RNG), evaluated through the shipped
`PlanEvaluator` and committed through the real `CommunityTransaction` /
`CommunityCommitCommand` / `CommandStack` into real `CommunityRegistry` + `ParcelManager`, so
a green here means the shipped path works, not a stub.

### Precise failing stage, keys and context (stable snapshot)

Snapshot: `LotTiler.gd b296551e297ea0ddd6363fba0f0ea3d3`,
`BlockExtractor.gd 5dfc59069aed8e1874d530eea2e2685e`,
`PlanEvaluator.gd b95655fa86850e17d8085ddd5664e6b3` — hash identical before and after the run.

**S2 — refused at `prepare`, gate `parcels`, code `coverage_incomplete`.**
```
block block_a4a86021 alley=true area=13845.5 m2 lots=52 alley_edges=0
lot .../lot_0  kind=lot access=g:bulb:trunk:0 frontage=g:bulb:trunk:0 garage=front
scenario 2: lots fronting an alley edge=0
scenario 2: lot kinds={"commons": 49, "lot": 3}
stage=prepare ok=false reason='Block 'block_a4a86021' has 27.6 m² of lots outside its buildable area.'
```
Two independent defects, both owner **CP2.2**:
1. **No alley access is emitted at all.** With `rear_alleys = true` the plan produces one
   block flagged `alley = true` but with `alley_edges = 0`, and **zero** lots whose access or
   frontage starts `a:`. So `rear_alley` cannot exist and S2's acceptance ("garages open on
   the rear alley") is unmet even if the commit is allowed — owner CP2.2 `BlockExtractor`
   (alley block/edges) with `LotTiler` (lot access).
2. **The commit is refused** on 27.6 m² of lots outside `block_a4a86021`'s buildable area
   (52 lots: 3 `lot`, 49 `commons` — the demotion rule leaves only 3 sellable lots).
   Enforcer CP1.4 Gate 4, owner CP2.2 `LotTiler` (outside/holes).

**S3 — refused at `prepare`, gate `parcels`, code `coverage_incomplete`.**
```
scenario 3: min junction angle=51.7 deg          (Gate 3 passes)
stage=prepare ok=false counts={"lots": 23, "roads": 18, "street_m": 420.96}
blocking[0] code=coverage_incomplete gate=parcels target=block_5bae3956
           reason='Block 'block_5bae3956' has 31.7 m² of lots outside its buildable area.'
```
So the zoned commit fails for the same outside-land reason, not for entries, junctions or
zones. Owner CP2.2 `LotTiler`; enforcer CP1.4 Gate 4.

### Fixed / not fixed

- **Not fixed.** On the stable snapshot above both scenarios refuse at `prepare`, and S2 has
  no alley access to begin with.
- One transient observation, recorded for the CP2.2 owner: on an intermediate `LotTiler`
  (`d1a1d8a4094a0b315c07f6b5e9680a44`, mid-run) S2 **did commit** (`stage=commit ok=true`,
  3 parcels) and S3 was refused only on a 0.8 % coverage gap. The current tree replaced that
  with 27.6 / 31.7 m² outside-land refusals, so the blocker has moved from coverage to
  outside/holes, not disappeared.
- The older fast repro `test_scenario_two_alley_plan_is_refused_and_names_its_parts` still
  reports 1 blocking issue on the same block, so both fast paths agree.

### Tree instability during this handoff (worth knowing before the wave gate)

- `LotTiler.gd` changed hash **during** the full-suite run (`d1a1d8a4…` → `b296551e…`). That
  run's numbers (`440 assertions, 6 failures`: coverage 371, overlap 37, outside 7,
  untyped 522, S2 garage, S3 commit) therefore describe a mixed tree and must not be quoted
  as a stable baseline; block crossing measured 0 on the post-change half.
- The final `cp55_repro` run (38 assertions, 8 failures) is on the stable snapshot and is the
  evidence this report relies on.

### Commands

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: OK (project parse)` |
| `bash scripts/test.sh cp55_repro` | **1** | `38 assertions, 8 failures` — 2 new S2 reds, 1 new S3 red, the 5 pre-existing bug reds |
| `bash scripts/test.sh cp55_invariants` | **1** | `440 assertions, 6 failures` — mixed tree (see above) |
| `bash scripts/test.sh` | **NOT RUN** | you run the full wave gate |
| windowed check | **NOT APPLICABLE** | headless |

### Suggested next steps

1. **CP2.2 `BlockExtractor`**: make `rear_alleys = true` actually emit alley edges and lot
   access (`a:` keys) — `alley=true` with `alley_edges=0` is the contradiction to kill first;
   S2's garage claim is unprovable until then.
2. **CP2.2 `LotTiler`**: fix the outside-buildable-area leakage that Gate 4 refuses
   (`block_a4a86021` 27.6 m², `block_5bae3956` 31.7 m²). One root cause should clear both
   scenarios and R2 from the CP5.5 review.
3. **CP1.4**: once the tiler is clean, keep Gate 4 strict — both scenarios should then commit
   with no tolerance added.
4. **Integrator**: use `scripts/test.sh cp55_repro` as the seconds-long gate for S2/S3 while
   CP2.2 works, then re-run `cp55_invariants` once on a quiesced tree (the suite moved under
   this run, so its 440/6 is not a baseline).
