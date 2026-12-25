# RB5.1 C — Lane session, parking approval and Wave 4 gap closure

- Live `InteractionController` plus/branch gesture uses `ToolService.road_lane_handles` and `RoadLaneInput`; Escape cancels. `HUDRoot` mounts `RoadLaneOverlay` below the road-plan modal; the overlay polls the live camera/selection and refreshes on `road_lane_changed_serial()`.
- Parking loss needs an explicit `approve_parking` decision; refusal, stale revision and insufficient funds write no rows and charge nothing.
- `RoadLaneEdit.plan` screens real `ParcelManager` lots (locked, community, occupied) and `BuildingRegistry` overlaps; opposite side stays editable.
- Checks: `tests/test_rb5_1_c.gd` 41/0; RB5 board exit 0 (`RB5 window failures []`), 5 PNGs + `windowed.txt` in `RB5.1.evidence/`.
- NOT RUN: manual 3D visual check (skipped by Jared); full `HUDRoot` scene mount is covered by parse/architecture and board overlay evidence, not a headless screenshot.
