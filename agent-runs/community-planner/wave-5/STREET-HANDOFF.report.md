# STREET-HANDOFF — CP3.2 street owner: the cp32 union-first delta

Scope: read-only diagnosis on the geometry lane's settled union candidate. **No edit was made
to `StreetEditModule.gd`, `test_cp32_street_edit.gd`, `BlockExtractor.gd`, `LotTiler.gd`,
`CommunityPlannerSession.gd` or any other production file.** No git writes. One probe added
under `agent-runs/community-planner/wave-5/` (`CP32-DELTA.probe.gd`).

**Verdict: not a street override bug, and not lost access geometry either.** The six failing
cp32 assertions split into two unrelated causes, neither of them the "block-keyed node override
lands on a different node" mechanism proposed in UNION-FIX §4 / UNION-REVIEW §6 R4:

| Failing assertion(s) | Cause | Lane |
|---|---|---|
| committed node x, committed node y, live preview x, live preview y | **CP5.2 magnetism** (`StreetEditModule.move_to`/`release_at` → `snapped_drag_point`): the aim point is pulled 0.3577 m onto a `parallel` guide *before* `AngleGuard.project` runs. With Shift held the same gesture commits at `AngleGuard.project()` to 0.000000 m. | street / test expectation |
| "coverage is intact" and "coverage is not lost by the spur removal" | **block count**, not coverage: the baseline 10.38 m² `remnant_72b7be26` (1 lot) merges into its neighbour after the edit, so two blocks remain instead of three. Every surviving block is `ok=true`, `outside=0`, `overlaps=0`, and total block area **rises**. Reproduced with the pointer entirely out of the loop. | generation (union candidate) |

## 1. Reproduction

`agent-runs/community-planner/wave-5/CP32-DELTA.probe.gd` replays the exact fixture and gesture
from `test_node_drag_through_the_session_is_one_history_entry_and_lots_follow`
(150 x 150 plan, `n:grid:r1:r0:a`, 10 m drag along the bisector) and adds independent sessions
that apply the same `move_node` override at each candidate position with no pointer at all.

```
PROBE key=n:grid:r1:r0:a origin=(41.1, 81.0) target=(49.90334, 76.25646)
PROBE raw_expected=(49.90334, 76.25646) clamped=false
PROBE magnetic=(49.56943, 76.12826) snapped=true offset=0.3577 guides=["parallel"]
PROBE shift_suspended=(49.90334, 76.25646) distance_from_target=0.000000
PROBE committed=(49.56943, 76.12826) delta_raw=0.3577 delta_snap=0.0000
PROBE overrides=[{ "kind": &"move_node", "key": &"n:grid:r1:r0:a", "pos": (49.56943, 76.12826) }]
PROBE F shift_committed=(49.90334, 76.25646) delta_raw=0.000000 delta_magnetic=0.3577
```

`0.3577 m` decomposes exactly into the reported `0.334 / 0.128 m` (`dx = 0.3339`, `dy = 0.1282`).
`raw_expected == target` here, i.e. `AngleGuard` did **not** clamp this drag; the whole delta is
magnetic.

Run: `"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/CP32-DELTA.probe.gd`
(The script must `await process_frame` before `load()`ing the test file, because autoload
identifiers such as `EventBus` only compile after the first frame; typing the probe's session
variables as `CommunityPlannerSession` also fails at `-s` compile time for the same reason.)

## 2. Why it is not the override-scoping hypothesis

* The override key is the same node key the test picked, and that key exists before and after:
  `node_key_existed_before=true degree_before=2 degree_after=2`.
* The committed position is exactly `AngleGuard.project(magnetic aim)` — `delta_snap=0.0000`.
  A key re-scoping would land on a *different node*, not on a 0.3577 m offset of this one.
* With Shift held the gesture commits at `AngleGuard.project(raw aim)` to 0.000000 m (phase F),
  which is the same code path with one boolean changed.
* `StreetOverrides` resolves `move_node` by node key from the street graph; block keys never
  enter that path. Tags `n:grid:*` are generator-stable here.

## 3. Coverage: block count merged, area conserved

```
baseline  block_6b13acbb area=12320.51 lots=41 ok=true ratio=0.00000 outside=0 overlaps=0
baseline  block_e657294e area= 5620.64 lots=36 ok=true ratio=0.00012 outside=0 overlaps=0
baseline  remnant_72b7be26 area=   10.38 lots= 1 ok=true ratio=0.00000 outside=0 overlaps=0
          -> blocks=3 area_total=17951.53 coverage_ok=3

A gesture (magnetic)  blocks=2 area_total=18155.25 coverage_ok=2   (both ok, outside=0)
B AngleGuard (no pointer, raw pos) blocks=2 area_total=18160.64 coverage_ok=2
C magnetic position (no pointer)  blocks=2 area_total=18155.25 coverage_ok=2

E spur delete  g:collector:c-entry_south:2
  after: block_5578126a area=18251.65 lots=86 ok=true, remnant_72b7be26 unchanged
         -> blocks=2 area_total=18262.03 coverage_ok=2
```

* B and C take the pointer, the module and magnetism out of the loop and still give 2 blocks,
  so the count change is not street-edit's.
* No coverage is lost: each surviving block satisfies `LotTiler.check_coverage` (`outside=0`,
  `overlaps=0`, area ratio ≤ 0.00012), and the block area total *increases* by ~200 m² because
  the moved street band leaves a larger buildable region. The failing assertion compares a
  **count** (3 blocks) with the new partition (2 blocks): the 10.38 m² remnant merges in.
* Both cp32 coverage assertions are therefore stale with respect to the union candidate's block
  partition (the same class as UNION-REVIEW R4's "block keys move with the edge set"), and they
  belong to the generation lane to settle, not to street-edit.

## 4. What I did not do

* Did **not** edit `StreetEditModule.gd`: no production override bug exists. Magnetism pulling a
  node drag onto a `parallel` guide is CP5.2's intended behaviour (single 1.5 m reach, Shift
  suspends), and this drag was inside that reach.
* Did **not** edit `tests/test_cp32_street_edit.gd`: the two groups of assertions need an owner
  decision, not a silent weakening. Recommended (not applied):
  * x/y assertions: assert against `AngleGuard.project(origin, neighbours, magnetic_aim)` — the
    module's documented pipeline — or run the gesture with Shift held to keep asserting raw
    geometry. Either keeps the assertion strict; both are CP3.2 test-owner choices.
  * coverage assertions: assert per-existing-block `check_coverage().ok` and area conservation
    (or `>=` on covered *area*), instead of equality/`>=` on the number of blocks, which the
    extractor's partition legitimately changes.
* Did **not** touch `BlockExtractor.gd` / `LotTiler.gd`; the remnant-merge behaviour is the
  geometry owner's candidate and is only reported here.
* Did **not** run the full suite (`scripts/test.sh` with no filter) — integrator's gate.

## 5. Gates in this tree

| Command | Result |
|---|---|
| `bash scripts/test.sh cp32` | **212 / 6, exit 1** — the six assertions tabulated above |
| `bash scripts/check.sh res://agent-runs/community-planner/wave-5/CP32-DELTA.probe.gd` | **OK**, 1 script, 0 parse failures |
| `CP32-DELTA.probe.gd` | ran all phases A/B/C/E/F, no script errors |
| `git status` | production files unchanged by me; only the probe and this report/done added |

Notes for the geometry owner: after the node move the evaluation carries 18 `block_too_deep`
advisories (advisory severity, both block positions, with and without the pointer). They are
reported, not asserted, and are not a cp32 failure.

## 6. Contract requests

**None.** No signature changed and no test/gate edited.
