# Wave 5 handoff (BM5.5)

Baseline: tag `build-mode-wave-5-start`; the manager's opening gates passed. Earlier decisions stand. Contract v12.

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM5.5 | [BM5.5.interface.md](BM5.5.interface.md) (settled) and `core/build_mode/bm5_5_c/PathSurfaces.gd` | all |
| BM5.1 | `BM5.1.interface.md`: ribbons, revisions, tool options and action ids | BM5.2, BM5.4 |
| BM5.2 | `BM5.2.interface.md`: drawn and walking height | BM5.1 |
| BM5.3 | `BM5.3.interface.md`: materials, masks, stones, scale | BM5.1, BM5.2 |

Until a provider has published, work with fixtures in the shape of BM5.5 sections 7 and 8. Do not wait. Test against the real provider before you finish.

**The provider files do not agree with each other everywhere. BM5.5.interface.md section 0 settles it and names who adapts.**

## Decisions
1. One path id per drawn path; pieces share it across crossings.
2. The heightmap is never written by a path. Ground, ribbons and plants are derived from the graph.
3. T draws dirt and gravel, R the five built surfaces.
4. Private or public follows from where the path is drawn. A private path is no frontage and does not split a street.
5. Paths are never part of a building draft or design. Choosing one in Build puts the draft aside and builds on release.
6. One `RoadCommand` or `RemoveRoadCommand` per gesture. No other command, no group.
7. New needs for a core signature go into your interface file and report. I enter them in the log.

## Extra paths (this wave only)
As in [MANAGER-NOTES.md](MANAGER-NOTES.md), plus:

| Task | Added path | Limit |
|---|---|---|
| BM5.1 | `systems/roads/RoadClearance.gd` | private paths and lots (interface, section 4) |
| all | older tests of your own files | only where this wave changes what they assert; list them in your report |

`SidewalkGraph.gd` stays heights only. The user's road work: only BM5.1, hooks only, never next to a line of the user's.

## Fixture
Fixture revision 1: flat ground at 0 and a 10 % slope; path A along x, path B along z, crossing at the origin, 12 m each, 1.6 m wide; A brick, B dirt. Expected at the crossing: A's +0.04, not the sum. `tests/test_bm5_5_c.gd` uses it.

## Gate status
**PASS**, 2026-12-23, second round. The five faults of the first round (all BM5.1) are repaired and checked again with new random variations. Details and numbers: [BM5.5.report.md](BM5.5.report.md). The manager runs the full suite on the final tree and on the commit alone.

Probes run from the repo root in Git Bash: `bash agent-runs/build-mode/wave-5/BM5.5.evidence/probe/run.sh <scratch dir> <probe> [args]`. The useful ones: `again.gd across|wet|cuts|lump|walk <seed>`, `mix.gd <seed> <steps>`, `seven.gd`, `meet.gd`, `meet2.gd <part>`. The pictures `defect2_*` and `defect6_*` show the state before the repair.

## For Wave 6
Contract is v12 (CR-095, CR-096, CR-099 done): key `&"path_surfaces"`, `PathSurfaces`, drawn and walked height, optional path fields on `RoadProfile` and `RoadSegment`.

Rules to keep:
- Paths never write the heightmap. Ask `get_surface_height_at()` for feet, `get_drawn_height_at()` for things on the ground.
- Frontage and access ask `RoadNetwork.nearest_street()`, not `nearest_segment()`. `query_edges_in_rect()` holds public paths, not private ones.
- One `RoadCommand` or `RemoveRoadCommand` per gesture; no path in a building draft.
- What is rebuilt in part must equal a full build. `BM5.5.evidence/probe/mix.gd <seed> <steps>` compares both, with the whole history; run it after any change to roads, paths or community tint.
- Run windowed probes one at a time: two windows disturb each other's mouse.

| Open item | Owner | Path to grant |
|---|---|---|
| Design decor (`plan.decor`) can stand on paving | BM6.1 (lane B); use `ProtectionMap.is_paved()` | `BlockLotSite`, `BlockSession` |
| Garden paths are not joined to the walking network, so nobody walks from the door to the street on them | BM6.2 | `systems/mobility/SidewalkGraph.gd` |
| **A street or lot laid later over a path keeps the ground at the path's height.** New paths on slopes up to 6 %: the street is 4 to 8 cm off, not noticeable; at 10 % up to 0.34 m. An old Footpath from the Roads menu: 0.25 to 1 m, with steps of asphalt and a wall. Older than this wave, Wave 4 looks the same (`round2_open_points.jpg`, `again.gd lump`) | BM6.2 | `systems/terrain/SiteGrading.gd` `existing_roads()`: leave paths out |
| **A path drawn only from sidewalk to sidewalk** shows a blue band and "0", then makes an invisible path, one undo step, and cuts the street in two. New in this wave. No money is lost, one undo removes it. Better: refuse while drawing, "Draw the path beside the street, not on it.", as for garden paths | BM6.2 | `systems/roads/build_mode/bm5_1_r/PathPlan.gd` |
| **The turning circle at the uphill end of a street on a slope is level and stands above the asphalt**, with a green gap from 3 % on. The same in Wave 4 and without any path (`older_turning_circle_on_slope.jpg`, `deadend.gd`) | next R task | `systems/roads/RoadIntersectionBuilder.gd` |
| A move without `from_parcel_id` leaves the house listed on both lots. The player's tool always sends it, so no player meets this; new callers can | next B task | `systems/building_editor/RelocateBuildingCommand.gd` |
| Sidewalk about 1.5 m above a levelled lot: the garden path becomes a wall-steep ramp. No gap, but not walkable; steps or a refusal would be right (`low_cliff_and_steep_ramp.jpg`) | BM6.2 | `systems/roads/build_mode/bm5_1_r/` |
| **A community drawn over paths or old footpaths comes out wrecked:** streets on top of each other, sidewalks across the asphalt, 12 lots instead of 18 (`meet2.gd bare`, `meet2.gd bare concrete`, `defect5_community_over_paths.jpg`). Older than this wave | BM6.2 (manager's decision) | `systems/community/WorldSnapshot.gd` |
| Paving on a cliff dug by River or Lake tears | BM6.2 | `systems/roads/build_mode/bm5_1_r/` |
| With 200 paths the release of one more takes 70 ms on average, 127 ms at worst (BM5.1 after the repair) | next R task; BM11.2 retests | `PathRibbons`, `RoadRefresh` |
| Dirt and gravel meet a raised sidewalk with a full 0.24 m side | BM6.2 | `PathRelief.gd` |
| A thin line where two concrete paths cross; a bend tighter than the half width folds inside | next A or R task | `assets/build-mode/paths/` |
| Building one long brick path takes up to 350 ms per 100 m (on a worker) | BM11.2 | `assets/build-mode/paths/` |
| At 150 % the refusal on the collapsed Options button is cut off | BM6.3 | `systems/interaction/ToolOptionsBar.gd` |
| "Your design is kept as a draft" piles up when several paths are chosen from the builder; one cent short reads "this costs 158 and you have 158" | BM6.3 | notice code in `ui/`, `RoadCommand` and `PathTool` texts |
| From high up the nearest walkers are not drawn (60 m on the ground against 92 m through the air) | BM11.5, needs a decision | `skills/06`, `test_sim_tier_b` |
| Loading a district of 200 houses takes 10 to 13 s, with and without this wave (one reading per load, large test designs) | BM11.2 | `core/SaveService.gd` providers |
| A door 0.2 m from the sidewalk: the garden path is refused with "Paths need to be at least 1 m long. Drag farther." No path is needed there, but the sentence misleads | BM6.2 | `systems/roads/build_mode/bm5_1_r/` |
| `BuildingStudio`: paler grass, live-lot mode not wired | next B task | none |
| Paving to a moved door appears only on Apply; `!is_inside_tree()` messages from `BlockBuilder` | next B task | none |
| A gust is hard to see from district height | user to judge | `wind.gdshaderinc` |

**The user's own files, not part of the wave** (do not edit, stage or revert): the list in [MANAGER-NOTES.md](MANAGER-NOTES.md). All 124 lines of `road-work.patch` are still in the tree. Also the user's, from today: cars 10 % larger (`VehicleModels.gd`, `RoadTraffic.gd`, `tests/test_vehicle_models.gd`), the notice card (`ui/chrome/toast_card.gd`, `tests/test_ux13_notices.gd`) and `shots/`. Every added line of both backup patches (130 and 109) is in the tree. Leave them out of the wave's commit; the recipe is at the end of TRACKER.
