# Wave 4 handoff — Add a lane or peel it away

Baseline tag `road-building-wave-4-start` at `a120c92c5f5802d85969f97d2bd55ef6e816c28a` (= wave-3-end). Worktree `D:/projects/Blockscape-roads`, branch `codex/road-building`.

## Grants and order
- R (RB4.2): `data/RoadProfile.gd`, `data/RoadSegment.gd`, `systems/roads/RoadLaneEdit.gd`, `systems/roads/LaneEditCommand.gd`, `systems/roads/RoadNetwork.gd`, `tests/test_rb4_2_r.gd`.
- V (RB4.3): `systems/mobility/LaneGraph.gd`, `tests/test_rb4_3_v.gd`.
- I (RB4.4): `systems/interaction/RoadLaneInput.gd`, `tests/test_rb4_4_i.gd`.
- H (RB4.5): `ui/road_building/road_lane_overlay.gd`, `tests/test_rb4_5_h.gd`, `tests/acceptance/road_building/rb4/`.
- C (RB4.1): `core/ToolService.gd` lane session, `docs/CONTRACT-REQUESTS.md` CR-202, `skills/01-architecture-contracts.md` §15 v15, `tests/test_rb4_1_c.gd`, integration/report/gate.
- Order used: R model, C atomic session, V lane graph, I input model, H overlay, windowed board, reports.

## Public data and seams (CR-202, additive v15)
- `RoadProfile.one_way` (0 legacy two-way, +1 forward, -1 backward; written only when nonzero).
- `RoadSegment.lane_edits: Array[Dictionary]` (empty on legacy, saved only when non-empty, remapped across `split_segment`).
- `RoadLaneEdit.plan/validate_plan/apply_plan/remap_for_split`; `LaneEditCommand` one reversible district transaction.
- `ToolService.road_lane_active/snapshot/begin/update/intent/commit`.
- `LaneGraph` lane-strip reads and `find_lane_route` (aggregate edge queries unchanged).
- `RoadLaneInput` handles/hit/hysteresis/gesture helpers; `RoadLaneOverlay` reads only the snapshot and sends intents.

## Fixtures
120 m one-way forward street (3.4 m lane, zero sidewalk/parking for model tests); 20..96 m entry 17 m, split 62 m, taper 17 m; curved host fixture; 32 logical px hit projection; overlay 1280x720 plus 420x300 small window; windowed board `tests/acceptance/road_building/rb4/board.tscn`.

## Known gaps / do not overclaim
- `RoadLaneInput` and `RoadLaneOverlay` are not wired into the live `InteractionController`/`HUDRoot`; the windowed board is a 2D preview harness, not the 3D district camera.
- SVG side transitions/throat paint are not rendered into the 3D road mesh; only overlay preview geometry exists.
- Occupied-site/parking/parcel validation is deferred to Wave 5; Wave 4 only blocks an explicit `protected` flag.
- TrafficSim does not yet consume the new lane links; LaneGraph proves reachability/capacity only.

## Next waves (not started when this turn ended)
- Wave 5 (occupied lots/frontage), Waves 6–9 are NOT started. Final merge of `codex/road-building` into `main` is NOT done. Before Wave 5, close the Wave 4 gaps above (wire I/H into live controller/HUD, real 3D transition visuals, occupancy blocking, TrafficSim consumption).
- Wave 5 start tag can be created from the Wave 4 end commit.
