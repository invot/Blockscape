## CP2.3 follow-up — alley proof through the normal entry, draft-lift parity, CP4.1 handoff

Lane **R** · Wave 2 follow-up · `main` · no git operations run. No production code changed in
this follow-up; it adds proof and closes the three stale counts the integrator granted.

### Files touched

| File | Change |
|---|---|
| `tests/test_p61_geometry.gd` | granted: built-ins `6 -> 7` with the reason in the assertion text; the per-profile loop still covers every profile |
| `tests/test_hud_binding.gd` | granted: road thumbnails `12 -> 13` with the reason in the assertion text |
| `tests/test_cp23_road_batch.gd` | 2 new tests (now 224 assertions): normal picker entry → built alley → single asphalt surface; 3D draft lift and sample parity with `sample_draft_2d` |
| `agent-runs/community-planner/wave-2/cp23_alley.png` | real windowed frame (Vulkan, RX 9060 XT), 1600 × 900 |

No other profile/picker coverage was removed or weakened: both edited files assert one more item
than before, and neither drops a case.

### Alley through the normal entry (not a shortcut)

`test_picker_entry_builds_a_marking_free_alley` drives the real path, not the profile object:

1. instantiate `RoadRoot.tscn` in the tree;
2. `pick_variant(&"alley")` — the same call `EventBus.action_requested("road_pick:alley")`
   (Build > Roads) makes;
3. the armed `RoadTool` receives press → motion → release at `(80, 80) → (110, 80)`;
4. assert exactly one segment exists, `profile.profile_id == &"alley"`,
   `kind == RoadProfile.Kind.ALLEY`, sidewalk width `0.0`, `get_marking_bands()` empty, total width
   `5.6 m`;
5. assert `RoadMeshBuilder.build()` yields **one** surface named `asphalt` — no sidewalk ribbon and
   no markings geometry, so there is nothing to paint.

The same segment built by the same gesture in a real window:

```
Vulkan 1.4.359 - Forward+ - Using Device #0: AMD - AMD Radeon RX 9060 XT
[cp23 shot] picked=true segments=1 profile=alley width=5.60 surfaces=1
[cp23 shot] saved=.../cp23_alley.png error=0 size=(1600, 900)
exit 0
```

The frame shows one 5.6 m asphalt slab with dead-end caps: no kerb, no sidewalk ribbon, no edge
lines, no centre line, no dashes. That is the prompt's "a drawn alley renders with no sidewalks or
markings", observed, not inferred.

Probe method (recorded because it failed once): the throwaway `SceneTree` script lived in the OS
temp dir, never in the repo. The first attempt built the world in `_initialize()` and every road
script failed to compile (`Identifier not found: EventBus/GridManager` — `-s` scripts compile before
autoloads are registered) and produced a roadless frame. The working version defers the build to the
second `_process` frame and uses untyped handles, which is the same shape the headless harness uses.

Honest limit: the probe supplies its own camera and light and does not mount `Main`/HUD chrome, so it
proves geometry, material and the picker entry, not the flyout's pixel layout. The flyout catalogue is
covered headlessly (`test_hud_binding`: 13 thumbnails including the alley).

### Draft-lift / sampling parity contract (tested)

`test_draft_lift_and_sampling_match_sample_draft_2d` pins the 3D half of the formula CP4.1 will
build on:

- a raised curve `(10, 2.5, 10) → (70, 4.0, 10)`, bulge 8 m: the `plan_placement` draft has exactly
  the `sample_draft_2d` sample count (`maxi(4, ceil(60/2)) + 1 = 31`), every x/z within `0.0001` of
  the 2D sample, and every y within `0.0001` of the straight start→end lerp;
- a raised straight: two points, y `1.0` and `3.0` exactly.

Together with the existing legacy-formula and `RoadDraftMath` parity tests, this fixes the contract:
**x/z come from the 2D cubic, y is the straight grade between the two node elevations, sampled at
2 m with at least 4 steps.**

### CP4.1 handoff — height

- Edge rows accept `a_pos`/`b_pos` as `Vector2` **or** `Vector3`. A `Vector3` y is kept: the node is
  created at that elevation and the segment's control points interpolate y linearly between the
  nodes. `plan()`/`apply()` never call `TerrainService`.
- At a T/crossing the new branch node takes the **host's** elevation at the split point
  (`RoadNetwork._host_height`), not the row's y, and the batch records that node for later edges in
  the same batch.
- Terrain drape is a **render-time** concern (`RoadMeshBuilder` ground sampler). A commit that must
  follow terrain has to pass node elevations in the rows (or a sampler that CP4.1 owns); the graph
  itself stays a polyline of node positions.
- `key_to_node_ids` maps each edge key to the `[a, b]` nodes that actually exist after splits, so a
  commit can store the elevation it landed on rather than recomputing it.

### CP4.1 handoff — quote

- `plan()` returns `charge_cents` = the sum of `plan_placement` charges, one per **new** edge, each
  rounded to integer cents by `RoadProfile.get_cost_cents(length)` on the edge's full draft. Because
  rounding happens per edge, `charge_cents` is authoritative; do **not** recompute it from the summed
  length (they can differ by a cent per edge).
- Splitting a host road is free — only the new centreline is charged, exactly like a single
  `RoadPlacement`. Rows with `source == &"existing"` (or a non-empty `existing_segment_id`) cost `0`
  and are quoted at `0`.
- `apply()` moves no money and pushes no command. The commit command must capture
  `EconomyManager.can_afford(plan.charge_cents)`, deduct `plan.charge_cents` in `execute()`, refund
  the same value in `undo()`, and treat `apply()`'s `key_to_segment_ids` / `key_to_node_ids` as the
  committed key→id map (DESIGN §6.3). A failed `apply()` returns empty states and has already
  restored the graph; nothing is charged.
- Ids: `plan()` restores `Ids.snapshot()` and consumes none. `apply()` advances the counters
  permanently, including across a rollback — restored old ids are never reused, which is the
  save/load-safe behaviour.

### Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `scripts/check.sh res://tests/test_cp23_road_batch.gd` | 0 | parses |
| `scripts/check.sh res://tests/test_p61_geometry.gd` | 0 | parses |
| `scripts/check.sh res://tests/test_hud_binding.gd` | 0 | parses |
| `scripts/test.sh cp23_road_batch` | **0** | `224 assertions, 0 failures` |
| `scripts/test.sh p61_geometry` | **0** | `209 assertions, 0 failures` |
| `scripts/test.sh hud_binding` | **0** | `617 assertions, 0 failures` |
| `scripts/test.sh` (whole) | **0** | `43377 assertions, 0 failures` |
| windowed probe (`--path . -s <temp>`), Vulkan | **0** | frame saved, `profile=alley width=5.60 surfaces=1` |

The whole suite is green: the three stale counts from `CP2.3.report.md` are closed and no new failure
appeared.

### Contract requests

None. No production signature or shared file changed in this follow-up.

### Remaining work, prioritised

- **P1 — CP4.1:** pass node elevations (`Vector3` rows) when the commit must match terrain; the
  planner will not read the terrain service (see the height handoff).
- **P2:** a manual polyline bend cannot be committed through this API yet: rows accept `points`, but
  the built centreline is always `sample_draft_2d`. CP3.x needs a polyline entry point, or bends
  must move `a`/`b`/`bulge`.
- **P2:** the windowed proof is a synthetic camera; an integrator run of `Main` with the Build > Roads
  flyout would also cover the HUD chrome and camera framing.
