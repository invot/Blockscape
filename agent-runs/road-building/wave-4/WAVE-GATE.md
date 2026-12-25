# Road building Wave 4 gate — PASS for implemented scope (gaps recorded)

Baseline `a120c92c5f5802d85969f97d2bd55ef6e816c28a` = `road-building-wave-3-end` = `road-building-wave-4-start`. Additive contract v15 (`skills/01-architecture-contracts.md` §15, `docs/CONTRACT-REQUESTS.md` CR-202). No frozen signature changed. Git Bash with isolated scratch APPDATA; Godot via `scripts/godot.sh`; all commands exit 0.

| Check | Result |
|---|---|
| `bash scripts/check.sh` | 728 scripts, 0 parse failures |
| `bash scripts/test.sh` | 94,332 assertions, 0 failures (`build/rb4-full.log`) |
| `bash scripts/test.sh rb4_1_c` | 72 assertions, 0 failures |
| `bash scripts/test.sh rb4_2_r` | 238 assertions, 0 failures |
| `bash scripts/test.sh rb4_3_v` | 41 assertions, 0 failures |
| `bash scripts/test.sh rb4_4_i` | 73 assertions, 0 failures |
| `bash scripts/test.sh rb4_5_h` | 54 assertions, 0 failures |
| `bash scripts/test.sh road_math` | 1043 assertions, 0 failures |
| `bash scripts/test.sh save` | 170 assertions, 0 failures |
| `bash scripts/test.sh interaction` | 334 assertions, 0 failures |
| `bash scripts/test.sh hud_binding` | 708 assertions, 0 failures |
| `bash scripts/test.sh architecture` | 1107 assertions, 0 failures (rerun after final overlay edit) |
| `bash scripts/test.sh contract` | 718 assertions, 0 failures (rerun after final overlay edit) |
| Windowed board `tests/acceptance/road_building/rb4/board.tscn -- --dev` | exit 0, `RB4 window failures []`, 13 PNGs + `windowed.txt` |

Integrated result: `RoadProfile.one_way` and `RoadSegment.lane_edits` additive data; `RoadLaneEdit` 120 m fixture (entry 20–37 m, branch 62 m, taper 17 m) with Continue beside two lane IDs and Merge one successor; insufficient room (end 75 m) rejects `Needs 9 m more before the road end to merge.` without moving split 62, side or mode; `LaneEditCommand`/`ToolService` lane session is one history item, one event per direction, exact cents, stale/blocked/funds/failed-participant/cancel/split/reload tested; `LaneGraph` one-way routing, reachability, wrong-way refusal and short-pocket capacity tested; `RoadLaneInput` 32 px handles, stable ties, curved-host displacement, 24/12 px hysteresis, mode lock, arrival choice, flip, zoom capture and focus loss tested; `RoadLaneOverlay` labels/Continue vs Merge/Flip/blocked text warning/displaced bays/high scale/small window/focus/click-only accept tested. Windowed screenshots 03 and 04 reviewed (labels, cost, side, split marker, ghost strip, Continue teal vs Merge amber).

NOT RUN / recorded gaps (do not overclaim): input and overlay are not wired into live `InteractionController`/`HUDRoot`; windowed board is a 2D preview harness, not the 3D district camera; SVG side transitions/throat paint and 3D mesh geometry are not rendered; automatic occupied-site/parking/parcel blocking is deferred to Wave 5 (only explicit `protected` blocks); `TrafficSim` does not consume lane links yet; unequal-width, parking-conversion, grade-separated and tight-bend fixtures are not covered; SidewalkGraph contiguity around a new curb is not asserted. These remaining items must be closed before claiming the full RB4 prompt acceptance or merging to `main`.
