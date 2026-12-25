# RB4.1 C report — Make lane edits atomic

Revision: Wave 4 on `codex/road-building`, baseline `road-building-wave-4-start` (`a120c92c...`). Status: PASS for the implemented and checked scope; gaps listed below.

Files: `core/ToolService.gd` (lane session), `systems/roads/LaneEditCommand.gd` (with R), `docs/CONTRACT-REQUESTS.md` CR-202, `skills/01-architecture-contracts.md` §15 v15, `tests/test_rb4_1_c.gd`, `tests/acceptance/road_building/rb4/{board.gd,board.tscn}`, report and evidence.

Checks (Git Bash, isolated scratch APPDATA):
- `bash scripts/check.sh`: 728 scripts, 0 parse failures, exit 0.
- `bash scripts/test.sh rb4_1_c`: 72 assertions, 0 failures, exit 0.
- `bash scripts/test.sh rb4_2_r` 238/0; `rb4_3_v` 41/0; `rb4_4_i` 73/0; `rb4_5_h` 54/0.
- `bash scripts/test.sh road_math` 1043/0; `save` 170/0; `interaction` 334/0; `hud_binding` 708/0.
- `bash scripts/test.sh architecture` 1107/0; `contract` 718/0.
- Windowed board: exit 0, `RB4 window failures []`; 13 PNGs + `windowed.txt` in `RB4.1.evidence/`. Screenshots 03/04 reviewed: labels, cost, side, split marker and ghost strip visible; Continue beside teal vs Merge amber; the 2D harness does not show 3D district pavement.
- `bash scripts/test.sh` (full suite): 94,332 assertions, 0 failures, exit 0 (`build/rb4-full.log`, copy in `RB4.1.evidence/full-suite.txt`).

Covered: one lane edit is one `LaneEditCommand` (one history entry, one `road_network_changed` per direction, exact cents deducted/refunded/charged again); Continue beside default and Merge explicit; two distinct lane IDs for Continue beside and one target successor for Merge; stale revision after a graph change refuses with no rows/funds/history; explicit blocked (`protected`) footprint refuses; changed funds refuse; cancel and a removed target participant leave no partial rows; split remaps intervals; save/load repeated three times preserves rows; unrelated segment geometry/IDs unchanged; flip side keeps split and cost is one gesture.

NOT RUN / gaps: live mouse gesture cancel in the real game; automatic occupied-site/parking/parcel blocking (deferred to Wave 5; only explicit `protected` is tested); real 3D playback of the windowed exercise; overlay is not mounted in `HUDRoot`.
