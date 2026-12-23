## BM5.2: Terrain, reversible ground shaping and soft edges: report

**Result.** Dirt paths are dug 4.5 cm and gravel lies 1.2 cm proud, both derived from lane R's ribbons and never written into the heightmap. Built paths stay on the unmodified grade. Bound to BM5.1's real `PathRibbons`.

- **Files created:** `systems/terrain/build_mode/bm5_2_t/PathRelief.gd`, `ReliefMesh.gd`; `tests/test_bm5_2_t.gd` (with their `.uid`); `wave-5/BM5.2.{interface,progress,report}.md`; `wave-5/BM5.2.evidence/` (pictures, `probe/`).
- **Files edited, lane T:** `systems/terrain/TerrainCanvas.gd`, `TerrainMeshBuilder.gd`, `TerrainService.gd`, `LandscapePlants.gd`, `shaders/terrain_surface.gdshader`.
- **Files edited, granted:** `systems/terrain/build_mode/bm4_1_t/{GroundCover,ProtectionMap}.gd`, `systems/sim/tier_b/CrowdRenderer.gd`, `systems/zoning/LotGardens.gd` (empty-lot trees only). `ProtectionMap.edge_distance` and `TerrainMeshBuilder.add_facing` lost their underscore (architecture test).
- **Older tests changed:** none.
- **Contract requests:** none new. Provides CR-095, uses CR-096.

### Acceptance
| Asked | Seen |
|---|---|
| Heights at centre, edge, outside, flat and slope | tests: centre -0.045 (dirt), +0.012 (gravel), 0 outside |
| Same path replaced ten times | test, and in the game with RoadCommand: every sampled height identical |
| One of two crossings removed | test: the other keeps its heights |
| Undo | in the game: 17 paths undone, all heights as before; redo brings them back |
| No seams | test over chunk borders and fine/coarse quads; none seen in the pictures |
| Saved terrain | names no paths; loaded again, the same ground |

### Commands
| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 |
| `scripts/test.sh bm5_2_t` | 0 (214) |
| `scripts/test.sh architecture` | 0 (1082) |
| `scripts/test.sh bm4_1_t` / `bm5_5_c` / `road_scale` / `sim_tier_b` | 0 / 0 / 0 / 0 |
| `scripts/test.sh bm5_1_r` / `sandbox` | 0 (1378) / 0 (287) |
| `scripts/test.sh bm5` (all Wave 5 suites; before the follow-up) | 0 (3386) |
| `scripts/test.sh`, 1st (some of my code still changed while it ran) | **1**: 81546 assertions, 2 failures, both in BM5.1's suite, see below |
| `scripts/test.sh`, 2nd (before the follow-up) | **1**: 82241 assertions, the same 2 failures |

**Full suite: pending at the gate.** Both of my runs had the same 2 failures in `test_bm5_1_r.gd` when `test_bm1_1_c.gd` ran first. BM5.1 traced them to its test (unset shader parameters) and fixed that; I have not run the full suite since, nor since the follow-up below.
The only `SCRIPT ERROR` in the full logs is the known "Static variable does not exist anymore" at exit.

### Visual check: windowed, scripted, pictures looked at
`probe/real.gd` (17 paths of all seven surfaces, RoadCommand on the shared stack), `joins.gd`, `looks.gd` (fixture ribbons): flat, 20 % slope, bumps; eye, builder and district distance. No z-fighting, floating, gaps or dark rectangles seen in them. Plants on paving, untouched and under painted woodland and flowers: 0 on hard surfaces; dirt 15 and gravel 2 are the kept fringe. Two faults found this way and fixed: grass through stepping stones and through the rim of a slab. `BM4.5 looks.gd heads`: 0 plants on every junction and turning circle.

### Times (this machine)
- A stroke: about 1.6 ms of mine in the commit. Chunk with paths: about 53 ms on a worker, under 2 ms on the main thread.
- Eye level, seven paths in view: 2.09 ms a frame against 2.18 and 2.15 ms without.
- `get_surface_height_at`: 5 us on paths, 3.5 us elsewhere.
- Crowd tick, 1 200 walkers, `probe/crowd.gd`, p50, committed version and this one in turns, measured again after the second follow-up: lawn with paths, moving 2.05 -> **1.98 ms**, standing 1.80 -> 1.40; streets, moving 2.07 -> **2.02 ms** (p95 2.10 -> 2.22, one tick of 4.38), standing 1.80 -> 1.41. `render_now` moving 1.03 -> 1.00 ms, standing under 0.01.

### Follow-up asked by the coordinator
- **Crowd tick** back under the committed version (times above). Heights are asked again quickly only within 15 m and only beside a path, street or building; walkers farther away share remembered heights in 0.5 m cells; whoever stops gets one exact height; the loop itself is leaner. BM5.1 made `StreetHeights` faster for it. `probe/query.gd`: near answers equal the exact ones at 512 000 places; far ones are more than 3 cm off at 306 of 64 000 (next to kerbs).
- **Trees on empty lots** (`LotGardens.gd`): a crown that would reach a neighbour's wall gives way to a shrub; no other piece moves, and all return when the house goes. Shown by the test in `bm5_2_t`. In the window (25 houses, 76 trees on empty lots) no crown reached a wall before or after, so that run only shows that nothing else changed and that undo is exact.
- **Pre-wave save** made with the files of tag `build-mode-wave-5-start` (community, house, painted wood, old footpath), opened here: terrain, buildings and lots equal key for key, 881 painted plants, 2823 garden pieces and 7 roads in place, heights equal. The old footpath looks the same but for BM5.3's mipmaps.
- **One walker** over all seven surfaces and up the kerb from dirt and from gravel (`walker_*.jpg`): feet on the surface everywhere; off by more than 2 cm for 8 of 505 ticks (0.05 s each), at most 0.22 m at the edge of the boardwalk, none at the kerbs.

### Second follow-up: walkers who stand still slid with the camera
- **Cause:** places were stored relative to the camera, its position moved every tick, and only those who move were rewritten. Now the places are world positions and the meshes stay at the origin (`CrowdRenderer.gd`).
- **Paused:** no tick comes, so walkers vanished once the camera left the old ranges (22 of 60 at 110 m). While paused the crowd is now chosen again for every 4 m the camera moves, and nobody takes a step.
- **Test** `test_the_camera_never_carries_a_walker_along`: camera moves while one stands and one walks, through all three details and back, and paused; the simulation's table stays the same.
- **Window** (`probe/slide.gd`, 60 standing walkers on yellow discs, committed left, this right: `slide_eye.jpg`, `slide_far.jpg`): eye level, 70 m, 150 m and back, 90 m up, and paused. Off their places by up to 10.57 m running before, 0.00 m now. Twelve who walk under a camera that flies and climbs (`slide_walk.jpg`): 0.022 m a frame at most, 0.000 m off their line, while the standing ones keep their discs (before: carried along, some into the air).
- `check.sh`, `bm5_2_t`, `sim_tier_b`, `architecture` run after this change; the other rows above are from before it.

### Known gaps
- Dirt and gravel meet a raised sidewalk with its full 0.24 m side, as the lawn does (R's `offsets` run to 0 there).
- NOT RUN: private paths and footprint cuts in a window (a path through a house was refused by the planner).
- **Found, not fixed, older than this wave:** from high up, the walkers nearest to the camera are not drawn (camera at 90 m: 11 of 60 missing, top row of `slide_far.jpg`, committed version too). Detail is chosen by ground distance (60 m), but the engine hides a detail mesh by its distance through the air (92 m). A fix changes the ranges that `test_sim_tier_b` and `skills/06` fix, so it needs a decision.
- `PathMeshes` stuck slot ("Invalid Task ID"): reported to BM5.1, fixed there, not seen in two reruns.

### Interface
```gdscript
TerrainService.get_height_at(x, z)          # the stored grade, never a path
TerrainService.get_drawn_height_at(x, z)    # the ground as drawn, dips included
TerrainService.get_surface_height_at(x, z)  # where feet stand: path, street or ground
TerrainService.get_cover_revision()
```
Details: `BM5.2.interface.md`. Revision: working tree on `a0b3866`, nothing committed.
