# Wave 4 handoff (BM4.5)

Baseline: tag `build-mode-wave-4-start`; the manager's opening gates passed. Earlier decisions stand.

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM4.5 | [BM4.5.interface.md](BM4.5.interface.md): wind, mesh weights, quality, reduced motion (settled) | all |
| BM4.1 | `BM4.1.interface.md`: ground cover, temporary clearance, path mask | BM4.3, BM4.4 |
| BM4.2 | `BM4.2.interface.md`: meshes, triangles, weights, materials | BM4.1, BM4.3 |

Until a provider has published, work with fixtures. Do not wait.

## Decisions
1. One wind for everything, in `EnvironmentService`. No plant shader uses `TIME`.
2. Mesh weights are in `CUSTOM0`, in metres, as BM4.2 published them.
3. Quality thins what is drawn by a fixed rank. It never changes what is planted or saved.
4. BM4.2 binds the materials its helper creates, once, when it creates them. BM4.1 binds the terrain material, BM4.3 the studio lawn. Nobody binds another task's material.
5. The planting pattern comes from position and district seed only. Clearances hide plants and never reseed them, so undo and cancel bring back the same plants.
6. While the builder stands on a real lot, the district draws the plants and the builder only sends clearances. The builder draws its own plants only on the free stage.
7. `GroundCover.set_quality` follows `EnvironmentService`; BM4.4 calls only the service.
8. BM4.3's two requests (lifted buildings, `LotGardens` respecting clearances) are accepted; BM4.1 adds them.
9. New needs for a core signature go into your interface file and report. I enter them in the log.

## Extra paths (this wave only)
| Task | Added path | Limit |
|---|---|---|
| BM4.1 | `systems/zoning/LotGardens.gd`, `scenes/world/GardenKit.gd` | |
| BM4.2 | `assets/models/quaternius/nature/` | `NatureMesh.mesh()` keeps its signature and species names; BM4.1 and the gardens use it |
| BM4.4 | `ui/flyout/`, `ui/chrome/flyout_drawer.gd`, the inspector card in `ui/`, `ui/block_builder/`, `ui/build_mode/bm3_3_h/` | the three rows of the Wave 3 table |
| all | older tests of your own files | only where this wave changes what they assert; list them in your report |

The user's road files stay untouched (rule 23).

## Gate status
**FAIL**, 2026-12-23, on two small items. Everything else passed. Details: [BM4.5.report.md](BM4.5.report.md).

| Must be fixed | Steps | Owner, file |
|---|---|---|
| Grass and flowers grow through the asphalt of a turning circle, about 770 plants on each. Painted woodland also puts 17 to 22 plants there; that part is older than this wave | Draw a 240 x 100 m community, look at the end of a dead-end street (`BM4.5.evidence/defect_grass_on_turning_circle.jpg`; `probe/looks.gd heads` counts them) | BM4.1, `systems/terrain/build_mode/bm4_1_t/ProtectionMap.gd` `_collect()`: it knows street lines only. Add a disc for each node with `turnaround_m`; `RoadIntersectionBuilder.turnaround_curb()` gives the asphalt radius, the sidewalk lies outside it |
| `test_nature_settings_change_what_is_drawn_and_nothing_else` expects High as the default | `scripts/test.sh bm4_4_h` | BM4.4, `tests/test_bm4_4_h.gd:145`: compare with `EnvironmentService.DEFAULT_QUALITY` (index 1). The gate changed the default, not BM4.4 |

After both: `scripts/check.sh`, one full `scripts/test.sh`, `looks.gd heads`.

## For Wave 5
Contract is v11 (CR-098 done): keys `&"environment"` and `&"ground_cover"`.

Rules to keep:
- Plant detail starts at **medium**. High is slower than Wave 0 in the 300-building district.
- New paving must reach the planting: roads through `ProtectionMap`, garden paths through `GroundCover.set_paths`, temporary shapes through `set_clearance`. Wave 5 adds corners, bays and driveways, so check each new shape with `looks.gd heads`.
- Bind new plant materials once with `EnvironmentService.bind()`. No `TIME` in plant shaders.
- `RoadService.get_network()` returns null for a freed network.

| Open item | Owner | Path to grant |
|---|---|---|
| **The minimap causes the long frames in the 300-building district.** One `refresh_world()` takes 45 ms, up to 12 times a second while the camera moves, plus 7 ms to draw. Without it no frame is over 30 ms (with it 144 of 300). Older than this wave | manager to assign; BM11.2 retests | `ui/minimap/mini_map_view.gd`, `mini_map_snapshot.gd` |
| `BuildingStudio`: paler grass, live-lot mode not wired | next B task | none |
| Paving to a moved door appears only on Apply; a garden tree can change kind after Apply | next B task with BM4.1's successor | `systems/zoning/LotGardens.gd` |
| `!is_inside_tree()` printed 14 times from `BlockBuilder._mark_hidden/_facing` | next B task | none |
| Planner tips ignore the Reduce motion switch | next H task | `ui/community/planner_tips.gd` |
| At 150 % the drag readout can lie over the status panel | next H task | `ui/build_mode/bm3_3_h/` |
| A tree on an empty lot may reach over the neighbour's wall | next T task | `systems/zoning/LotGardens.gd` |
| A gust is hard to see from district height (2.5 of 255 brightness steps) | user to judge | `wind.gdshaderinc` |
| Clover and lupine are over the wished triangle count | next A task | `assets/build-mode/vegetation/` |

**The user's own files, not part of the wave** (rule 23; do not edit, stage or revert): `data/RoadProfile.gd`, `systems/roads/RoadMeshBuilder.gd`, `RoadRoot.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`. **`systems/roads/RoadService.gd` is the wave's**: only `get_network()` changed.

Open items of the Wave 3 handoff that no Wave 4 task had stay open there.
