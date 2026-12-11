# CP55-LAND-MATRIX — read-only land-geometry diagnostic (wave-5)

Lane: QA / community planner. **Tests only: no test file and no production file was changed.**
Runner: `agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd`
Log: `CP55-LAND-MATRIX.log` · Fixtures: `CP55-LAND-MATRIX.fixtures`

## What it is

A diagnostic that reuses `tests/test_cp55_invariants.gd` **itself** — its `_case_plan()`
fixture builder, its `_snapshot()`, and the shipped oracles `_land_failures()` /
`_overlap_failures()` — so it cannot drift from the suite it diagnoses. It differs from the
full invariant test only in what it asks for:

| | full suite (`test_three_hundred_seeded_boundaries_hold_every_invariant`) | this runner |
|---|---|---|
| evaluations per case | 2 (determinism) | **1** |
| checks | crossing, coverage, overlaps, outside, untyped, junction, access, garage, determinism | **coverage, overlaps, outside, untyped** |
| printing | first 8 failures per invariant | **every failure**, then one `FIXTURE` line per distinct `(seed, pattern, alleys)` |
| replay | re-run 2,400 cases | `case=<n> pattern=<p> alleys=<0\|1>` |

Deliberately **not** duplicated here: block crossing, junctions (≥ 45°), street/alley access,
`garage = rear_alley`, determinism, and every commit/save/undo test. Those stay in the suite.

## Fixture / source fingerprint (taken by the runner before the run)

```
FP res://tests/test_cp55_invariants.gd                       md5=75b6e47825f4ae359c93a11554ff012c
FP res://systems/community/pipeline/PlanEvaluator.gd         md5=0f6cb1ec6ede3854872a20609eff9d0d
FP res://systems/community/generation/StreetSynth.gd         md5=a79e76cc69e01854a593a5f30109e121
FP res://systems/community/generation/BlockExtractor.gd      md5=0ae624574e940e06df050d7a113e540d
FP res://systems/community/generation/LotTiler.gd            md5=655dba7fe53887053bad52989d31b0aa
FP res://systems/community/generation/AlleyCarver.gd         md5=5f8c8189e32bb94acdc7270a5b3c8f91
FP res://systems/community/geometry/ArcEdgeMath.gd           md5=cecb382ecb9e433309bd20bda9925141
FP res://core/Geom2D.gd                                      md5=c844efcb45ffaab5f8bdc5d3f8ac1048
```

`LotTiler.gd` is `655dba7f…` here; wave-5's earlier S2 records pin `16909de8…`, so a parallel
lane has touched the tiler since. The counts below belong to **this** tree, and the runner
prints the same fingerprint at the top of every run and every replay.

Case identity is stable and derived: `rng_seed = FUZZ_SEED + index * 7919` (`FUZZ_SEED =
0x5A55EED`), and `plan.params.seed = index`. A fixture line carries `index`, `seed`,
`rng_seed`, `pattern` and `alleys` so it can be replayed without reading this report.

## Command and result

```
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd
```

```
SUMMARY coverage=38 overlaps=64 outside=2 untyped=8 cases=2400 fixtures=42 elapsed_ms=193721
exit=1
```

**These are exactly the 38 / 64 / 2 / 8 the canary reported**, over the same 2,400 cases
(300 boundaries × 4 patterns × alleys on/off). 193.7 s, one evaluation per case.

## The 21 base cases (and why there are 42 fixtures)

Every failure is **identical with `rear_alleys` on and off** — same block keys, same areas —
so each base case shows up twice (alleys=0/1): 42 fixtures = 21 base cases × 2. Alleys are
carved after the land items are produced, so they cannot be the cause of any of these.

| case | pattern | checks |
|---|---|---|
| 1 | courts | overlaps |
| 3 | courts | overlaps |
| 19 | mixed | coverage, overlaps |
| 61 | curving | coverage, overlaps |
| 61 | mixed | coverage, overlaps |
| 68 | curving | coverage, overlaps |
| 90 | mixed | coverage, overlaps |
| 94 | grid | coverage, overlaps |
| 95 | mixed | coverage, overlaps |
| 112 | courts, curving, grid, mixed | coverage, untyped |
| 119 | grid | coverage, overlaps |
| 129 | grid | coverage, outside |
| 149 | grid | coverage, overlaps |
| 151 | courts | coverage, overlaps |
| 182 | curving | coverage, overlaps |
| 198 | grid | coverage, overlaps |
| 201 | grid | coverage, overlaps |
| 226 | mixed | coverage, overlaps |

Case 112 fails in **all four patterns** with the same block key (`remnant_da1e4f05`), and case
129 fails with `block_92d47950` regardless of pattern: those two are boundary-driven (zone
carve of the plan outline), not street-pattern-driven. Everything else is pattern-specific.

## Failure shape (what the geometry owner is looking at)

* **coverage — 38**: always `block <key> off by <ratio>`, ratio 0.0000 – 0.0162 (≤ 1.6 % of
  the block area). Every one of them co-occurs with an `overlaps` line except the two
  `outside`/`untyped` cases, i.e. the area is off *because* two items overlap.
* **overlaps — 64**: 30 block-internal pair reports (`block X items A x B by N m2`) plus 34
  raw lot-polygon pairs (`X/A overlaps X/B by N m2`), 0.0343 – 1.0747 m². The two oracles
  name 4 pairs that only the polygon sweep sees; the log carries both lines verbatim, so a
  fix must satisfy both. The recurring actor is a `commons_*` item: `lot_N` × `commons_M` or
  `commons_N` × `commons_M`.
* **outside — 2**: `case 129 grid`, `block_92d47950/lot_0 (outside_block) by 0.52 m2`.
* **untyped — 8**: `case 112`, `block remnant_da1e4f05 uncovered 0.59 m2` in all four
  patterns × alleys. A remnant item keeps area that no typed item covers.

Failure messages are the shipped oracle's own strings, not a re-derivation.

## Replay (fast path for the geometry owner)

```
# one fixture, ~0.2 s
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/CP55-LAND-MATRIX.run.gd \
    -- case=19 pattern=mixed alleys=0
```

Verified: that replay prints the same 3 lines as the full run (1 coverage + 2 overlaps on
`block_de4aecf5`) and exits 1. `CP55-LAND-MATRIX.fixtures` holds the 42 `case=… pattern=…
alleys=… checks=… failures=…` lines with the fingerprint above them; iterate it in a loop to
re-check every known case without paying for 2,400 cases.

Exit codes: `0` no land-geometry failure, `1` failures (a finding, not a crash), `2` bad
arguments or the suite no longer exposing `PATTERNS` / `FUZZ_BOUNDARIES`.

## Notes and limitations

1. **`blockscape-wave5-invariants-canary.log` is not in this checkout** (no `*canary*` file
   anywhere in the project). The numbers were reproduced from the seed constants in the test
   file instead, and they match the reported totals exactly, so the fixture set is the same.
2. Only the four land checks ran. A block crossing or a sub-45° junction would not appear
   here; the full suite remains the place those are asserted.
3. `-s` runs of the community planner scripts print
   `SCRIPT ERROR: Compile Error: Identifier not found: EventBus … GapAlleyModule.gd:900`
   from a parallel lane's in-flight file. It does not stop the evaluation (the run completed
   and produced every number above), but any lane editing that file should know it is not
   compiled clean in this tree.
4. Nothing here weakens or edits the suite: `test_cp55_invariants.gd` is byte-identical to
   the md5 recorded above, and no production file was written.
