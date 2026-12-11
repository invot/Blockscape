## CP5.5 follow-up — one exact fixture per bug, independently runnable (lane QA)

Tests only. No production file was edited and no git operation was run. The 2,400-case
suite is unchanged; this adds a second, **small** file next to it.

- Files created: `tests/test_cp55_repro.gd` (+ `.uid`) — the follow-up asked for a QA-only
  independently runnable fixture, so it lives in its own file rather than inside the
  5-minute suite. Throwaway helper used to print the exact edges was deleted
  (`tests/fixtures/community/` is empty again).
- Files edited: **none**. `tests/test_cp55_invariants.gd` is byte-identical to the CP5.5
  run: 2,400 cases, 343 assertions, the same 7 failures, every positive test still passing.
- Commands: see the table; no full `scripts/test.sh` (you run the wave gate).
- Visual: NOT APPLICABLE (headless).
- Contract requests: none.
- Verdict: **FAIL** — every short repro still fails.

### The fixture file

`bash scripts/test.sh cp55_repro` runs four tests in a few seconds:

| Test | Fixture | Assertion |
|---|---|---|
| `test_bug_one_two_blocks_overlap_on_a_curved_boundary` | fuzz case 0, seven edges with the clamped bulges hardcoded | no two blocks overlap, no two lots overlap, the alley split nests nothing |
| `test_bug_two_gate_four_refuses_a_sub_percent_coverage_gap` | fuzz case 3, six straight edges | every block of the mixed fixture is fully covered |
| `test_scenario_two_alley_plan_is_refused_and_names_its_parts` | 140 × 100 m, grid, `rear_alleys`, greenway | the plan raises no blocking issue |
| `test_bug_three_lots_with_no_street_or_alley_access` | fuzz cases 113 and 163 | every lot has street or alley access |

Every boundary is exact geometry with `bulge_h` already clamped (`0.000 / 1.805 / 1.324 /
0.000 / 3.029 / 0.000 / 0.000` for case 0), so nothing depends on the RNG, on another test
or on the runtime. Each test prints the offending keys before it asserts.

### Which short repro still fails, and its exact evidence

**Bug 1 — overlap.** Case 0, `curving`, no alleys:
`block_7d8a17b9 x block_f0d8e74e = 216.24 m²` and **17 overlapping lot pairs**, the largest
`block_7d8a17b9/lot_1 x block_f0d8e74e/lot_0 = 50.26 m²` and
`block_7d8a17b9/lot_0 x block_f0d8e74e/lot_2 = 52.92 m²`. The alley split of the same
boundary nests one block in another. Owner: CP2.2 `BlockExtractor`.

**Bug 2 — Gate 4.** Case 3, `mixed`, alleys: `block_425b572f` area 1,152.4 m², 19 lots
covering 1,153.1 m² — the lots **over-cover by 0.7 m² (0.06 %)** and the block is still
flagged. The gate's own message is the precise shape of it: *"lots overlapping by 3.5 m²"*
and *"lots outside its buildable area"*. So Bug 2 is the same root as Bug 1 (lots leaving
their block) plus a gate that has no tolerance. Owner: CP2.2 `LotTiler`, enforcer CP1.4.

**Scenario 2 — the exact alley failure, with named parts.** The generated 140 × 100 m alley
plan raises **two** blocking issues:

1. `coverage_incomplete`: *"Block 'block_2ba21e98' has lots overlapping by 3.5 m²."*
   Block area 309.02 m² (`alley = true`), 10 lots:
   `block_2ba21e98/lot_0 … lot_6`, `block_2ba21e98/commons_7 … commons_9`;
   bounding streets `g:bulb:5`, `g:bulb:7`, `g:bulb:trunk:0` (all `collector`).
2. `coverage_incomplete`: *"Block 'block_a4a86021' has 111.2 m² of lots outside its
   buildable area."* Block area 13,845.49 m² (`alley = true`), 34 lots
   `block_a4a86021/lot_0 … lot_32`, `commons_33`; the block is bounded by the community
   boundary itself (no street within 1.5 m of its outline), i.e. the spill is the perimeter
   row hanging over the boundary.

**Bug 3 — access, now pinned to a tie-break.** Both cases are the same lot shape:
- case 113: `block_4142765b/lot_4`
- case 163: `block_91664718/lot_4`

`corner = true`, with two frontage stretches of **exactly equal length** (15.2 m):
`{edge_key "", kind "boundary"}` listed first and `{edge_key "g:link:1", kind "street"}`
second. `LotTiler` keeps the first span unless the next is strictly longer (`span_len >
best_span`), so the boundary wins the tie and `frontage_edge` stays `""` — the lot loses
`g:link:1` even though it fronts that street. A minimal fix is a tie-break that prefers a
street over the boundary. Owner: CP2.2 `LotTiler` (frontage selection).

### No positive case was weakened

- `scripts/test.sh cp55_invariants`: **343 assertions, 7 failures** — the same failure set
  as the CP5.5 run (coverage, overlap, access, the two repro tests, scenario 2). Everything
  that passed still passes: determinism 0/2,400, junctions ≥ 45° 0/2,400, garage 0/2,400,
  quote == charge 20/20, save/reload/regenerate 20/20, two-save round trip, undo/redo chain
  and the redo refusal, old saves, scenarios 1 and 3.
- The new file only **adds** assertions; it shares no state with the suite and changes no
  threshold. Both files use the same invariants and the same 0.01 m² overlap epsilon.

### Commands

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 500 scripts, 0 parse failures` |
| `bash scripts/test.sh cp55_repro` | **1** | `tests: 7 assertions, 7 failures` (the four repros above) |
| `bash scripts/test.sh cp55_invariants` | **1** | `tests: 343 assertions, 7 failures`, `cp55 fuzz: 2400 cases` |
| `bash scripts/test.sh` | **NOT RUN** | you run the full wave gate |
| windowed check | **NOT APPLICABLE** | headless task |

The checkout kept moving while these ran (`LotTiler.gd`, `BlockExtractor.gd`,
`PlanEvaluator.gd` are being edited by CP5.2/CP5.3); the short repros are exact geometry and
reproduced identically in every run, which is exactly why they exist.

### Remaining work

1. CP2.2: fix the overlapping block pieces (Bug 1) and the equal-length frontage tie-break
   (Bug 3); the perimeter spill in `block_a4a86021` goes with them.
2. CP1.4: give Gate 4 a tolerance (or report overlap/outside separately from a gap) so a
   0.7 m² artefact does not block a commit.
3. Integrator: after those land, `cp55_repro` should drop to zero failures first (seconds),
   then the 2,400-case suite.
