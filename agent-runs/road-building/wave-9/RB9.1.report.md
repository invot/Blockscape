# RB9.1 C report - complete release gate

- Start tag road-building-wave-9-start at 3a3d3e906b0fea7acc20e0d79ec5c401f1ba316f (Wave 8 end).
- Scope: release matrix, catalog compatibility, six passing challenge traces through the real ScenarioService, save/load/retry/free build, final windowed board.
- Focused tests: `bash scripts/test.sh rb9_1_c` 78/0; `rb8_1_c` 10/0; `rb8_2_cs` 64/0; `rb8_3_v` 46/0; `scenarios` 314/0; `ux33_scenario_brief` 93/0; `playability_fixes` 132/0; `save` 170/0.
- `bash scripts/check.sh`: 762 scripts, 0 parse failures. `bash scripts/test.sh architecture`: 1117/0. `bash scripts/test.sh contract`: 733/0 after CR-207.
- Full suite: see WAVE-GATE.md / build/w9-full.exit.
- Windowed board `tests/acceptance/road_building/rb9/board.tscn`: exit 0, `RB9 window failures []`, captures 01-release-picker, 02-challenge-hint, 03-win-actions, 04-free-build and windowed.txt in RB9.1.evidence. Screenshots reviewed: picker lists Road workshop and three Traffic challenge rows plus Quiet Residential Haven; win card shows Retry, Edit again, Keep in free build and Continue; free build panel shows Sandbox with No goals and the Road Workshop / Scenarios entries.
- Gaps: live mid-play save in the full world and clean export were not run. Real title-screen pointer click-through was not run. Known scope gaps are listed in RELEASE.md.
