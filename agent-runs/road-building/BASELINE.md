# Road building baseline

The reference is build-mode-wave-5-end, cae99c19f2152836b1b00a293e9f11604f80d8bd. Godot 4.8.beta3.official.c51ff06e8 via scripts/godot.sh. Architecture v12. SaveGame format 2 with version 1 roads, curb state and economy. Legacy rows may lack path keys. Undo history is intentionally transient.

The accepted [path handoff](../build-mode/wave-5/WAVE-HANDOFF.md) assigns ribbon contacts to R, visible and walked heights to T and shared path material semantics to PathSurfaces. The [community fixtures](../community-planner/wave-6/RELEASE-FIXTURES.report.md) describe older failures. Use test_cp55_repro and test_cp61_release on this revision as executable evidence. Protect adopted edges and preserve planner batch identity and costs. Main also contains pending build-mode Wave 6 and personal changes to rendering, traffic, road scale and tests. They remain in that checkout. Before integrating there, reconcile these surfaces and repeat regression and performance checks on the combined tree.

## Grants for future contract review

These are proposals for the owning wave. C records and reviews each additive contract before consumers use it. No frozen API changes in this baseline.

| Data | Owner | Callers and invariants |
|---|---|---|
| Draft revisions, intent and history | R proposes, C commits | RoadTool, InteractionController, HUD and BuildDraftStore use draft IDs only. Recheck graph, terrain, registry and funds on Apply. |
| Curve handles, arc stations and remaps | R | RoadNetwork, RoadBatchPlanner, RoadMeshBuilder, preview, length quotes, crossing checks, zoning, driveways, path joins and community adoption share one sampler. Absent intent retains existing samples. |
| Directed intervals, split and arrival | R, V routing | RoadProfile, RoadSegment, LaneGraph, StreetCircuit, SidewalkGraph, movement preview and road save provider preserve direction and ID. Continue beside adds a real lane. Only explicit Merge creates a shared successor. |
| Surface recipes and contact | A supplies, R/B render, T samples | RoadRoot, intersection masks, PathRibbons, SitePreview, building placement, vehicles, walking and picking use one patch and consistent height. Test clean imports and export. |
| Movement controls and phases | R and V | Junction builder, road inspector, signal editor, traffic run and route graph agree on approach IDs and legal successors. Default controls on old saves. |
| Traffic snapshot and results | V | MobilityRoot, overlays, R vehicles, H comparisons and scenario scoring require identical demand, graph and draft revisions. Keep measured traffic separate from decoration. |
| Scenario persistence | C/S and C | ScenarioLibrary, title menu, GameState, objectives, SaveService and workshop restore retain original scenarios. Version the score with its goal, schedule and draft. |
| Rollback | C with R, Z, T, B, P and V | CommandStack, EconomyManager, RoadService, curb plans, grading, parcel frontage, building entrances, adopted roads and graph caches. Stage without mutation, commit once, compensate reverse order, restore IDs and cents, publish once. |

## Fixtures and measurements

See [district.gd](../../tests/acceptance/road_building/rb0/district.gd) and [the baseline test](../../tests/test_rb0_1_c.gd). The five-segment district covers flat streets, a sloped skew arm, a raised deck and a separate walk. The occupied lot carries a protected cottage. A scratch save is reopened twice. The visual smoke places a street parallel to the walk and draws six site stalls. It verifies the undo, then loads the same save again.
