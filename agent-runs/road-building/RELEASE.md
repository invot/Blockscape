# Road-building release report

## Scope and tested revision

- Branch `codex/road-building`, Wave 8 end `3a3d3e906b0fea7acc20e0d79ec5c401f1ba316f` (tag `road-building-wave-8-end`), Wave 9 tests commit `36505ba`, Wave 9 end tag `road-building-wave-9-end` on the final commit.
- Merged into `main` at `5aaded5`; road look restored in `add8d96`; build mode Wave 11 in `c7296b8`.
- Release closure on `main` at code commit `5ce406a5790807b61b835684a2bdfd5a6f2d0de9` (runtime fix `ca8421e` plus release probes). The clean export was built from a clean copy of this commit. Later commits add evidence and docs only.
- Waves 3-8 delivered curved lanes, branch and merge lanes, parking conversion, intersection upgrades, traffic trials, automatic entrances and community protection, Road Workshop, three traffic challenges and versioned records.
- Accepted budgets: Market Street Turn 40,000,000 cents (cap 7.0 s live delay); Mill Gate 40,000,000 cents (cap 6.5 s); Two Schools, One Hill 40,000,000 cents (cap 9.0 s); Road Workshop 60,000,000 cents (free practice). Balance traces in `wave-8/RB8.3.report.md`.
- Evidence folders: `release/evidence/` (probe logs, captures, check logs, export logs), `release/probe/` (windowed probes), `wave-9/RB9.1.evidence/` (RB9 board captures).

## Release matrix

| Area | Result | Evidence |
|---|---|---|
| Parse and scripts | PASS: 895 scripts, 0 parse failures at `5ce406a` | `release/evidence/checks/check.log` |
| Focused lane tests | PASS: rb9_1_c 78/0, rb9_2_r 20/0, rb9_3_v 27/0, rb9_4_i 26/0, rb9_5_h 32/0; release closure reruns: rb filter 10,487/0, road filter 1,370/0, bm11_2_b 344/0 | `release/evidence/checks/rb.log`, `road.log` |
| Scenario regression | PASS: scenarios 314/0, ux33_scenario_brief 93/0, playability_fixes 132/0, save 170/0 | wave 9 focused runs |
| Architecture and contract | PASS: architecture 1,304/0, contract 763/0 at `5ce406a` | `release/evidence/checks/architecture.log`, `contract.log` |
| Full suite | PASS: 138,864 assertions, 0 failures, exit 0 at `5ce406a` | `release/evidence/checks/full-suite.log` |
| Clean export build and run | PASS: clean HEAD copy of `5ce406a`: parse 895/0, export 362 MB with 0 warnings, headless smoke exit 0; exported game in a real 1280x720 window exit 0 with an empty error log. SHA-256: exe `d3b7e2bd17c5ec0942539b9bec5b1103d49303c4008529953659c07d91f13f69`, pck `9229d78dde0f1350cb3b76ec96a3304814ea69a245321187f1c631aa08bffcf2` | `release/evidence/export/{build.log,run_windowed.log,sha256.txt,commit.txt}` |
| Title-screen pointer click-through | PASS: 30 checks pass, 0 fail, exit 0, clean log after the shadow-mesh guard | `release/evidence/title/` |
| Live full-world save/load in a window | PASS: 27/0, exit 0. Sandbox from the title with Unlimited funds turned off by pointer; 24-house district; street drawn and applied by pointer for the quoted 298,800 cents; 66 people walk before the save; Save as new, 8 s of live play, Load; world state, road network, houses, the new 12-segment street and walkers come back (63 of 66 moving after) | `release/evidence/save/` |
| Pointer and keyboard replay at two window sizes | PASS: 29/0 at 1280x720 and 29/0 at 1920x1080, exit 0 | `release/evidence/input/` |
| Larger text and reduced motion | PASS: 36/0 at each size with 150 % interface scale, exit 0 | `release/evidence/access/` |
| Memory and draw-call profiling | PASS with advisory warnings (numbers below) | `release/evidence/profile/` |
| Windowed release board | PASS: clean-tree run exit 0, `RB9 window failures []`, 4 captures byte-identical to the merge-run captures, reviewed | `wave-9/RB9.1.evidence/`, `release/evidence/rb9_board/board.log` |
| Visual review | PASS with notes (below) | `wave-9/RB9.1.evidence/`, `release/evidence/*/*.jpg` |
| Scale | PASS: 400 segments 3,202 draws, 1.63M primitives, 339.2 MB static, 2.81 ms p50 frame; LaneGraph rebuild median 4.76 ms; TrafficSim step median 1.727 ms | `release/evidence/profile/profile_profile_roads.log` |
| Traffic accuracy | PASS with gaps: conservation, repeat scores, reroute, unserved report, trial exit | `wave-9/RB9.3.report.md` |
| Input actions | PASS with gaps: Continue beside default, explicit merge, ring upgrade, exact undo | `wave-9/RB9.4.report.md` |
| First-use UI | PASS with gaps: wording, hint toggle, win actions, free build | `wave-9/RB9.5.report.md` |

## Release closure details

### Fixes

- `ca8421e`: `RuntimeBakeDistrict._mount_asset` called `mesh.get_meta("shadow_mesh", null)` on group meshes with no meta values. That printed `ERROR: The object does not have any 'meta' values with the key 'shadow_mesh'.` when Road Workshop started. It now checks `has_meta` first. The clean-tree title log has no ERROR or SCRIPT ERROR lines.
- Probe-side corrections only (no game change): the title probe scrolls the scenario list with six real wheel steps to reach Road Workshop; the save probe turns off Unlimited funds by pointer, waits for the community toast to clear before clicking Apply, exits the road plan so the clock runs and advances the clock with `GameClock.advance(45.0)` to daytime before checking walkers; the input probe uses corrected Move-step item counts and picks compact-layout drop-down rows with press-and-release.

### Profiling numbers (clean copy of `5ce406a`, 1600x900 window)

- Empty sandbox: 536 draw calls, 429,823 primitives, 953 objects, 459.6 MB video (373.8 MB texture, 34.0 MB buffer), 282.9 MB static, peak 307.8 MB.
- 400-segment road network: 3,202 draw calls, 1,627,879 primitives, 4,830 objects, 485.4 MB video (373.8 MB texture, 59.7 MB buffer), 339.2 MB static, peak 339.4 MB. Overview frame p50 2.81 ms, p95 4.33 ms, max 5.78 ms (GPU p50 2.69 ms, p95 2.88 ms). LaneGraph rebuild median 4.76 ms, p95 5.56 ms, 802 edges. TrafficSim step median 1.727 ms, p95 1.937 ms over 60 steps. Advisory warning: mobility rebuild 19,260 us > 16,000 us budget at 401 segments.
- 24-house district: traffic counts local 42, through 371, parked 58; 1,578 draw calls, 2,300,301 primitives, 3,382 objects, 484.9 MB video (379.0 MB texture, 52.4 MB buffer), 329.3 MB static, peak 331.0 MB. Frame p50 3.69 ms, p95 4.65 ms at 1x (GPU p50 3.34 ms); p50 3.82 ms, p95 4.86 ms at 3x (GPU p50 3.25 ms).

### Visual review

- Merge-run windowed board captures and the fresh clean-tree RB9 board captures (`01-release-picker.png`, `02-challenge-hint.png`, `03-win-actions.png`, `04-free-build.png`) were reviewed. The picker lists Road Workshop, the three Traffic challenges and Quiet Residential Haven with Start buttons. The hint card shows Hide hint, concrete hint text and Start. The win card shows Retry, Edit again, Keep in free build, Continue and the goal row. Free build shows Sandbox / Road Workshop / Scenarios. Labels are readable. Card body text is dark on the flat dark backdrop, so contrast on the real HUD theme remains open.
- Probe captures reviewed: title menu, scenarios, scrolled list, brief and workshop (`title/`); save before and after (`save/`); road plan and built street at 1280x720 and 1920x1080 (`input/`); 150 % plan, leave prompt, Road Workshop brief and Reduce motion switch on (`access/`).
- Notes: at 150 % on 1280x720 the goal-complete toast overlaps a corner of the Start button on the Road Workshop brief (`access720_150_brief.jpg`); Start stays clickable at its centre. The title scenario list at 1280x720 puts Road Workshop below the fold; wheel scrolling reaches it and clicking starts the workshop.

## Known gaps and NOT RUN checks

- Real user testing (first-time player discovery study, feel of the tools, hardware variety): NOT RUN. Only Jared can do it; this stays open.
- 3D car meshes, per-lane car-following and worker-thread trial runs: out of scope by Jared's instruction.
- Full surface overlay review: open. The RB9 board uses a flat backdrop, so modal contrast on the real HUD theme is not certified there.
- A second physical display, focus loss and alternate key bindings: NOT RUN.
- Title scenario list needs a scroll at 1280x720 to reach Road Workshop (observed, not treated as a bug).
- Advisory items: mobility rebuild warning 19.3 ms > 16 ms at 401 segments; one clean-tree 400-segment profile run stopped early with exit 0 and a cut log, then passed on rerun; full-suite and probe logs show engine shutdown-only leak and static-teardown messages after `test.sh: OK` / `RESULT finished`.
- Decorated-house memory peak (~1.6 GB) and 300-house load times (~5.3 s / 11.9 s) remain as recorded in the build-mode Wave 11 release report; not retested here.
- Existing scenarios retain their six original files, ids, types and checks; all original catalog tests were updated only for the added four road entries.
