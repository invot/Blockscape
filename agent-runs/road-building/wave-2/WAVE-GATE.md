# Road building Wave 2 · PASS

Baseline b249050b8ef66f0b028868e2f2f8ef4e196c7d1f, road-building-wave-1-end and road-building-wave-2-start. Accepted revision identified by road-building-wave-2-end. All five lane reports passed (RB2.1 C, RB2.2 I, RB2.3 T, RB2.4 R, RB2.5 H). Reviewed core, road, terrain, interaction and HUD changes against CR-200 (additive contract v13, `skills/01-architecture-contracts.md` §15). No frozen signature changed. `docs/CONTRACT-REQUESTS.md` records CR-200 as resolved.

Godot 4.8.beta3.official.c51ff06e8 resolved by `scripts/godot.sh`. Git Bash with isolated scratch APPDATA under build/. All commands exited 0.

| Command | Result |
|---|---|
| `bash scripts/check.sh` | 711 scripts, 0 parse failures, exit 0 |
| `bash scripts/test.sh` | 93,300 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh rb2_1_c` | 50 assertions, 0 failures |
| `bash scripts/test.sh rb2_2_i` | 220 assertions, 0 failures |
| `bash scripts/test.sh rb2_3_t` | 44 assertions, 0 failures |
| `bash scripts/test.sh rb2_4_r` | 52 assertions, 0 failures |
| `bash scripts/test.sh rb2_5_h` | 210 assertions, 0 failures |
| `bash scripts/test.sh save` | 170 assertions, 0 failures |
| `bash scripts/test.sh terrain_math` | 190 assertions, 0 failures |
| `bash scripts/test.sh road_math` | 1043 assertions, 0 failures |
| `bash scripts/test.sh interaction` | 334 assertions, 0 failures |
| `bash scripts/test.sh hud_binding` | 704 assertions, 0 failures |
| `bash scripts/test.sh cp23_road_batch` | 262 assertions, 0 failures |
| `bash scripts/test.sh architecture` | 1093 assertions, 0 failures |
| `bash scripts/test.sh contract` | 712 assertions, 0 failures |
| Windowed `res://tests/acceptance/road_building/rb2/board.tscn -- --dev` | exit 0, `RB2 window failures []`, no engine errors, 10 quote readings |

Integration repairs before the gate: lane R resampled straight decks onto the graded ground and rested gentle slopes so `rb2_4_r` peak grade was > 0; `RoadPreview.show_draft()` skipped zero-length drag meshes to remove engine errors; `test_cp23_road_batch.gd::test_picker_entry_builds_a_marking_free_alley` now expects the Wave 2 staged draft and applies the plan before inspecting the built alley. All affected filters and the full gate were rerun afterwards.

Windowed exercise (RB2.1.evidence, lane copies in RB2.2.evidence): paused angled camera with active traffic overlay over a steep shoreline. Enter Roads, verify true orthographic north-up map and suspended overlay, draw two streets, check the total, reject insufficient funds, toggle grade, inspect in 3D keeping the draft, undo and redo one stroke, discard, repeat and Apply. Verified one charge, exact graph/terrain/money undo, and restoration of camera, paused time and overlays.

Kept: the Wave 1 surface recipes, the existing district saves and standalone tool activation. Limitations: windowed real-pointer feel (wheel/right-drag) remains a human check; asset redistribution terms still undocumented from Wave 1; baseline shutdown allocation warnings remain.
