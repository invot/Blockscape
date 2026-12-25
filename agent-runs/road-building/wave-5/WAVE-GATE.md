# Wave 5 gate (road building)

- Local checks: `check.sh` 737 scripts, 0 parse failures; rb5_1_c 41/0; rb5_2_r 34/0; rb5_3_z 13/0; rb5_4_b 12/0; rb5_5_p 12/0; rb4_5_h 54/0; rb4_2_r 238/0.
- Architecture: 1107/0. Contract: 718/0 (before CR-203 append; rerun required).
- Windowed board: `tests/acceptance/road_building/rb5/board.tscn` exit 0, `RB5 window failures []`, 5 PNGs in RB5.1.evidence.
- Full suite: 94,447 assertions, 0 failures, exit 0 (`build/w5-full.log`).
- Gaps closed from Wave 4: live controller/HUD overlay and input, automatic parking disclosure/approval, real parcel/locked/community/occupied/building screening, TrafficSim lane-link consumption, ownership/entrance conflicts.
- NOT RUN / gaps left: automatic driveway/entrance discovery, automatic community ownership lookup, interactive 3D branch drag refinement, driving-at-speed traffic visuals. Waves 6–9 and merge to `main` not started if handoff is present.
