## CP1.3 follow-up — park-zone greenway routing: report

Lane **P** · Wave 1 follow-up · branch `main` · no git operations run.

Scope: the P2 item from `CP1.3.report.md` — "park preference is applied to waypoints, not to the
A* cost field". Terrain weighting is **deferred** (CP2.2 owns the terrain snapshot); Gate 3 stays in
CP4.1.

### Files edited (all inside the CP1.3 grant)

| File | Change |
|---|---|
| `systems/community/generation/StreetSynth.gd` | park cost field, opt-in `route(..., prefer_parks)`, admissible heuristic, park-aware simplification, `park_polygons()`, `resolve_params()` fix |
| `systems/community/generation/PathSynth.gd` | the greenway routes on the park field; the waypoint heuristic (`_park_centroids` / `_on_the_way`) is deleted |
| `tests/test_cp13_street_synth.gd` | 2 new tests (park pull, defaults unchanged) + the RoadDraftMath sample-count assertion |

### How it works

1. `params.zone_polygons` rows `{category|kind: "park", polygon}` are normalised to CCW polygons by
   `StreetSynth.park_polygons(params)` and stored as `ctx["park_polygons"]`. Any other category is
   ignored; a missing key is an empty list.
2. `_ensure_grid()` builds two cost fields on the one 5 m grid: `cost` (as before) and `park_cost`,
   where a park cell costs `PARK_COST_FACTOR` (0.45) flat. Outside a park the two arrays are
   identical, so a plan with no zones has a numerically identical field.
3. `StreetSynth.route(ctx, from, to, prefer_parks := false)` — only `PathSynth`'s greenway passes
   `true`; collectors, patterns and spurs keep the plain field, so their output is unchanged.
4. Two things had to become cost-aware for the preference to survive, and both only switch on when
   a park-preferring route has parks:
   - **the heuristic** is scaled by the minimum cell cost (`PARK_COST_FACTOR`). Unscaled, the
     Euclidean heuristic overestimates once park cells are cheaper, so A* is inadmissible and stops
     at the straight line — the first attempt at this feature returned the plain route for exactly
     that reason.
   - **the line-of-sight straightener** no longer collapses a stretch the path spent in a park: a
     shortcut is refused when the replaced sub-path touches a park and the shortcut does not stay
     inside that same park.
5. Spur placement, spur spacing and the one-entry path are untouched.

### Bug found and fixed on the way

`resolve_params()` coerced every unknown key with `float(value)`. Passing `zone_polygons` (an Array)
raised a cast error, which aborted `generate()` and returned an empty graph — any caller adding a
new param would have hit it (CP2.2 passes `zone_polygons` and a terrain snapshot). Unknown keys are
now carried through untouched; the known keys keep their explicit coercions.

### Measured outcome

Fixture: 300 × 200 m rectangle, bike entries at `(75, 0)` and `(225, 200)`, a 100 × 55 m park
parallelogram parallel to the b1 → b2 corridor and 20 m to one side of it.

| Plan | bike length inside the park |
|---|---|
| no `zone_polygons` | **0.0 m** |
| one park zone | **118.6 m** |

Both plans pass every existing invariant (connected from the entries, junctions ≥ 45°, 30 m
intersection spacing, samples inside the boundary, ≤ 2 m curve sampling). Two runs with the same
zone are byte-identical through `var_to_str`.

### Deterministic defaults, unchanged

- No `zone_polygons` key, `zone_polygons: []`, and a `commercial` zone polygon all produce
  byte-identical output to each other (`test_park_zones_absent_leave_the_plan_unchanged`), and to
  the pre-follow-up plan: with no parks the heuristic scale is 1.0 and `_simplify` never enters the
  park branch, so the explored nodes and the resulting path are the same as before.
- `StreetSynth.park_polygons({})` and `park_polygons({"zone_polygons": []})` are empty.

### RoadDraftMath parity — handoff and outcomes

Parity with the road lane is still **CP2.3's** job (it adds `RoadNetwork.sample_draft_2d` and the
random-input comparison). What this task can state is on the generation side, and it is now asserted
rather than assumed:

- **Handoff:** `RoadDraftMath.sample_draft_2d(a, b, is_curve, bulge)` is the 2D copy of
  `RoadNetwork._build_draft`; public constants `MAX_CURVE_BULGE_RATIO := 0.6`,
  `DRAFT_SAMPLE_M := 2.0`, `MIN_DRAFT_STEPS := 4`. CP2.3 compares the two functions over ~20 random
  inputs; a mismatch is a `RoadDraftMath` bug (this file has no state) and the fix belongs here.
- **Sample-count parity is now tested for every generated edge:** a straight edge must be exactly
  two points and a curved edge exactly `maxi(4, ceil(chord / 2)) + 1` — the `_build_draft` formula,
  chord not arc. Any drift in either implementation changes the count.
- **Bulge parity is tested for every edge:** `|bulge| <= 0.6 * chord`, the road lane's clamp.
- **Existing roads** are not re-sampled by the draft formula: they keep their supplied polyline
  (sampled at 2 m) or, after a mid-span split, the road lane's two-point straight form. Documented
  as a known fidelity limit in the CP1.3 report.

### Commands run (real exit codes)

| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh res://systems/community/generation/StreetSynth.gd` | 0 | parses |
| `bash scripts/check.sh res://systems/community/generation/PathSynth.gd` | 0 | parses |
| `bash scripts/check.sh res://tests/test_cp13_street_synth.gd` | 0 | parses |
| `bash scripts/test.sh cp13_street_synth` | 0 | `tests: 2248 assertions, 0 failures`, `PERF cp13_400_grid: 24.1 ms` |
| `bash scripts/test.sh` | 0 | `tests: 42405 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `tests: 714 assertions, 0 failures` |
| `bash scripts/check.sh` | 0 | `check: 404 scripts, 0 parse failures` (CP1.5's probe file now parses; the red gate from the first CP1.3 run is cleared) |
| windowed | NOT APPLICABLE | headless generation only |

The 400 × 400 grid plan stays at 24 ms against the 150 ms advisory budget; the extra cost field is
built once per context and only read by the greenway.

### Contract requests

None. No frozen signature changed: `route()` gained a defaulted parameter, `PathSynth.build()`'s
signature is untouched, and `params.zone_polygons` is read exactly as DESIGN §6.2 describes
(`params.zone_polygons when present`).

### Remaining work, prioritised

- **P1** CP2.3: run the `RoadDraftMath` ↔ `RoadNetwork.sample_draft_2d` parity test.
- **P2** Terrain weighting on the same cost field, once CP2.2 supplies the terrain snapshot
  (`ctx["terrain_grid"]`); the field is already a per-cell float array, so it is an additional
  multiplier, not a rework. Deliberately not done here.
- **P2** CP4.1 Gate 3 keeps the angle/radius verification; this task did not add a gate.
- **P3** Park attraction currently applies to the greenway only. A per-route "attract" weight would
  let a civic drop-off loop or a park trail reuse the field.
