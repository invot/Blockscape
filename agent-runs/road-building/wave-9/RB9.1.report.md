# RB9.1 C report - complete release gate

- Start tag road-building-wave-9-start at 3a3d3e906b0fea7acc20e0d79ec5c401f1ba316f (Wave 8 end).
- Scope: release matrix, catalog compatibility, six passing challenge traces through the real ScenarioService, save/load/retry/free build, final windowed board.
- Focused tests: `bash scripts/test.sh rb9_1_c` 78/0; `rb8_1_c` 10/0; `rb8_2_cs` 64/0; `rb8_3_v` 46/0; `scenarios` 314/0; `ux33_scenario_brief` 93/0; `playability_fixes` 132/0; `save` 170/0.
- `bash scripts/check.sh`: 762 scripts, 0 parse failures. `bash scripts/test.sh architecture`: 1117/0. `bash scripts/test.sh contract`: 733/0 after CR-207.
- Full suite: see WAVE-GATE.md / build/w9-full.exit.
- Windowed board `tests/acceptance/road_building/rb9/board.tscn`: exit 0, `RB9 window failures []`, captures 01-release-picker, 02-challenge-hint, 03-win-actions, 04-free-build and windowed.txt in RB9.1.evidence. Screenshots reviewed: picker lists Road workshop and three Traffic challenge rows plus Quiet Residential Haven; win card shows Retry, Edit again, Keep in free build and Continue; free build panel shows Sandbox with No goals and the Road Workshop / Scenarios entries.
- Gaps at this gate (closed after the gate, see Release closure on main): live mid-play save in the full world and clean export were not run. Real title-screen pointer click-through was not run. Known scope gaps are listed in RELEASE.md.

## Release closure on main

- Code commit `5ce406a` on `main`; full matrix, numbers and evidence in `agent-runs/road-building/RELEASE.md`.
- Now done: live windowed full-world save/load with a street drawn by pointer before the save and 66 people walking before and after (`release/evidence/save/`); clean export built from a clean HEAD copy and launched headless and windowed (`release/evidence/export/`); title-screen pointer click-through with scroll to Road Workshop (`release/evidence/title/`); pointer and keyboard replay at 1280x720 and 1920x1080 (`release/evidence/input/`); 150 % text and reduced motion (`release/evidence/access/`); 400-segment and 24-house profiles (`release/evidence/profile/`); fresh windowed RB9 board run in the clean copy, exit 0, `RB9 window failures []`, captures reviewed.
- Checks at `5ce406a`: 895 scripts, 0 parse failures; architecture 1304/0; contract 763/0; rb filter 10487/0; road filter 1370/0; full suite in `release/evidence/checks/full-suite.log`.
- Still open: real user testing (only Jared can do it); RB9 flat-board modal contrast on the real HUD theme; title scenario list at 1280x720 needs scrolling to reach Road Workshop.
