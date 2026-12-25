# Road-building release report

## Scope and tested revision

- Branch `codex/road-building`, Wave 8 end `3a3d3e906b0fea7acc20e0d79ec5c401f1ba316f` (tag `road-building-wave-8-end`), Wave 9 tests commit `36505ba`, Wave 9 end tag `road-building-wave-9-end` on the final commit.
- Waves 3-8 delivered curved lanes, branch and merge lanes, parking conversion, intersection upgrades, traffic trials, automatic entrances and community protection, Road Workshop, three traffic challenges and versioned records.
- Accepted budgets: Market Street Turn 40,000,000 cents (cap 7.0 s live delay); Mill Gate 40,000,000 cents (cap 6.5 s); Two Schools, One Hill 40,000,000 cents (cap 9.0 s); Road Workshop 60,000,000 cents (free practice). Balance traces in `wave-8/RB8.3.report.md`.

## Release matrix

| Area | Result | Evidence |
|---|---|---|
| Parse and scripts | PASS: 762 scripts, 0 parse failures | `scripts/check.sh` |
| Focused lane tests | PASS: rb8_1_c 10/0, rb8_2_cs 64/0, rb8_3_v 46/0, rb9_1_c 78/0, rb9_2_r 20/0, rb9_3_v 27/0, rb9_4_i 26/0, rb9_5_h 32/0 | focused runs |
| Scenario regression | PASS: scenarios 314/0, ux33_scenario_brief 93/0, playability_fixes 132/0, save 170/0 | focused runs |
| Architecture and contract | PASS: architecture 1117/0, contract 733/0 | CR-206 and CR-207 in `docs/CONTRACT-REQUESTS.md` |
| Full suite | PASS: see WAVE-GATE.md | `build/w9-full.log` |
| Windowed release board | PASS: RB9 window failures [], 4 captures | `wave-9/RB9.1.evidence/` |
| Geometry at scale | PASS with gaps: 400 segments, LaneGraph rebuild median 4.27 ms, p95 5.21 ms, 800 edges | `wave-9/RB9.2.report.md` |
| Traffic accuracy | PASS with gaps: conservation, repeat scores, reroute, unserved report, trial exit | `wave-9/RB9.3.report.md` |
| Input actions | PASS with gaps: Continue beside default, explicit merge, ring upgrade, exact undo | `wave-9/RB9.4.report.md` |
| First-use UI | PASS with gaps: wording, hint toggle, win actions, free build | `wave-9/RB9.5.report.md` |

## Known gaps and NOT RUN checks

- 3D car meshes, per-lane car-following and worker-thread trial runs are out of scope by Jared's instruction and are recorded gaps.
- Wave 8: live mid-play save/load was tested headlessly, not in the windowed board. Parking-only removal, resident fairness cap and per-edit budget charging are not separate balance traces. Title-screen pointer click-through was not run.
- Wave 9: clean export, live full-world save/load in the windowed run, memory/draw-call profiling, full surface overlay review, real pointer/keyboard replay across window sizes and displays, larger text, reduced motion, both target resolutions and real user testing were NOT RUN.
- Existing scenarios retain their six original files, ids, types and checks; all original catalog tests were updated only for the added four road entries.
