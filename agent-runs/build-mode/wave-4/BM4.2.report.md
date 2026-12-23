## BM4.2 (A): botanical meshes and wind response

Base: tag `build-mode-wave-4-start` (eba0a55) plus the siblings' files in progress. Nothing committed, nothing downloaded.

**Built**
- 23 plants in 42 variants, 92 meshes, 11 shared materials: short grass, irregular tufts, clover, lawn daisies, weeds, broad and tall meadow grass, wildflowers, fern, ornamental grasses, shrubs, deciduous, evergreen and fruit trees. Near and middle meshes for all, far silhouettes for trees.
- Trees, shrubs, ferns and the two tall flowers come from the Quaternius pack already in the repository. The rest is drawn by script.
- Wind weights in `CUSTOM0`, in metres, read by BM4.5's `wind.gdshaderinc`. The library binds each material to the service once.
- `NatureMesh.mesh()` keeps its names and signature and returns the library's meshes, so today's planting gets the lighter trees and the wind.

**Files created:** `assets/build-mode/vegetation/` (library, 3 shaders, meshes, materials, mask), `assets/build_mode/bm4_2_a/` (`generate_vegetation.gd`, `pack_plants.gd`, `plant_writer.gd`, `render_plants.gd`), `tests/test_bm4_2_a.gd`, this task's wave-4 files.
**Files edited:** `assets/CREDITS.md` (two rows), `assets/models/quaternius/nature/nature_mesh.gd` (granted), `systems/zoning/zone_fill.gdshader` and `ZoneOverlayMesh.gd` (both granted, follow-ups; the second only for `near_fade`). **Removed:** `foliage.gdshader` and its `.uid` in the same folder; `leaf.gdshader` replaces it and nothing referred to it.

**Commands**
| Command | Exit |
|---|---:|
| `scripts/check.sh` | 0 |
| `scripts/test.sh bm4_2_a` | 0 (1218 assertions) |
| `scripts/test.sh architecture` | 0 (1045) |
| `scripts/test.sh zoning` (follow-up; check, bm4_2_a and architecture also run again, 0) | 0 (312) |
| `scripts/test.sh assets_credits` | 0 (27) |
| `scripts/test.sh landscape` | 0 (337) |
| `scripts/test.sh` (full, second and last allowed run) | **1** (77,740 assertions, 1 failure) |
| `scripts/test.sh test_b` (53 files, after BM4.1's fix) | 0 (21,970) |

**I have not seen a green full suite.** Neither failure came from this task's files:
- First run: `test_landscape.gd`, "removing construction revisits a hidden tile". BM4.1 had changed that behaviour and has since updated the test; it passes.
- Second run: `test_building_math.gd`, "replacement is allowed". The cleanup in `test_bm4_1_t.gd` aborted when other tests ran first. I reproduced it with `test_b`, told BM4.1, and the same range passes after its fix. The gate must run the full suite.

**Seen in a window** (scripted runs, pictures in `BM4.2.evidence/`)
- Oak, fir, red flower and rose beside the old meshes: same outline and colours. The petals' pink fringe is gone.
- Every species at near and middle level; trees with shadows at 15, 60 and 180 m; one dusk scene. The dusk and distance pictures use the viewer's plain stage, not the district.
- Beside the detailed cottage at grass height and builder distance, clock at 0x, with BM4.1's gardens already on library plants.
- One oak over 8 intervals of 15 frames: 0 changed pixels at the trunk foot, 8,413 in the crown. Leaves flutter at 7.5 rad/s, limbs and trunks sway at 1.15 (service constants, checked in the test).
- Painted woodland, same views as Wave 0, now with BM4.1's level switching and ground cover. The before figures are Wave 0's, not a fresh run:

| View | Triangles before, now | Frame p50 before, now |
|---|---|---|
| Eye level | 48.4 M, 9.3 M | 16.3 ms, 6.6 ms |
| District | 7.5 M, 2.3 M | 4.49 ms, 3.0 ms |

Eye level is the second reading. The first one in the same run was 15.1 ms p50, 27 ms at worst, and an earlier run also started slow (11.5 ms). I did not find out why; other game windows were running on this PC. C should measure again on a quiet machine. All readings: `woodland_timing.txt`.

**NOT RUN**
- Placing and undoing an extension: belongs to the combined check once BM4.1 and BM4.3 are done.
- A gust seen crossing a whole district.
- Real evening light: dusk here is a low, dim sun set by the script; the sky stayed blue. The zoning `CommunityTool` in a window (unit test only).

**Follow-up: zone fill close to the ground**
- `zone_fill.gdshader` has a fade by metres per screen pixel, taken from depth: gone below 0.025, complete above 0.1. No script runs per frame. Outlines use another material and are untouched.
- Vertex alpha separates hovered and selected lots (0.42) and row drafts (0.34, 0.48) from resting lots (0.16, community 0.09), but cannot show an active tool. `ZoneOverlayMesh.gd` therefore sets `near_fade`: 0 while `ParcelTool`, `CommunityTool` or `CommunityPlannerTool` is active, else 1. It looks at the active tool's class when `tool_activated` or `tool_deactivated` fires, so no id is written down twice. The change eases over 0.2 s, or happens at once with reduced motion.
- Other tools, placing a building included, let resting lots fade.
- Seen at eye level with the HUD's own tool actions (`tools.jpg`, `followup.txt`): Select clears the grass; the Lots tool brings the stripes back in about four frames; they stay after saving and loading with the tool active, on a direct switch to the planner and back, and with the overlay turned off and on; Esc drops the tool and the grass clears. The planner also draws its own pale wash over the lots, as before.
- Unit test in `test_bm4_2_a.gd` (1218 assertions now): all three tools, direct switch, cancel, overlay off and on, a late mount, reduced motion.
- Seen with the fade switched on by the probe (`zones.jpg`; left before, right after): grass is clear at eye level and near the camera at builder distance, stripes return further back, the district view looks the same. Selected and hovered lots stay striped at eye level and builder distance. Dusk looks the same way.
- Camera lowered from 160 m to 8 m in 60 steps: the fill's share of the picture falls from 3.6 to 0.05 without a jump (largest step 0.3, on a scale of 255).

**Follow-up: reduced motion and popping** (`followup.txt`, `motion.jpg`, `popping.jpg`)
- Reduced motion on eight of these plants: change between pictures 0.38 to 0.41 at full motion, 0.06 when reduced, and back again.
- Popping, wind held, 751 steps each. Overview at 60 m height: no visible switch; largest lone jump of a 64 px block 10 of 255. Eye level: the whole picture never jumps, but one block did by 93. In that pair a branch sweeps past the camera and I see no tree switch. Branches that close hide small switches from this measure, so eye level is not proven free of popping.

**Interface examples:** `BM4.2.interface.md`. **Contract requests:** none.

**Open points**
- Clover is 60 to 76 triangles near and `lupine` 842, over BM4.1's wished 60 and 200. Middle levels are 36 and 272. `daisy` and one fern keep their near mesh at the middle level: thinner ones lost leaves.
