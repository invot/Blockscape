# Wave 8 gate

- Start: road-building-wave-8-start at 6a6b594c064bac70559e17865bd15ed45f186f84 (Wave 7 end).
- Implementation commits: 40b3902 (workshop, challenges, versioned records, hints, retry/free-build actions), cce811b (panel title stays readable with road action buttons).
- Parse: `bash scripts/check.sh` 756 scripts, 0 parse failures.
- Focused: rb8_1_c 10/0; rb8_2_cs 64/0; rb8_3_v 46/0; scenarios 314/0; ux33_scenario_brief 93/0; playability_fixes 132/0; save 170/0.
- Architecture 1117/0. Contract 730/0 after CR-206.
- Full suite: 94,963 assertions, 0 failures, exit 0 (`build/w8-full5.log`, `build/w8-full5.exit`) at cce811b code.
- Windowed board: exit 0, `RB8 window failures []`, captures 01-workshop-picker, 02-challenge-hint, 03-win-actions and windowed.txt in RB8.1.evidence. Screenshots reviewed: panel title became readable after the width fix; picker shows Road workshop and three Traffic challenge rows with Start buttons; win card shows Retry, Edit again, Keep in free build and Continue.
- Closed: automatic driveway/entrance discovery and community street lookup; Road Workshop plus Market Street Turn, Mill Gate and Two Schools, One Hill content; original six unchanged; versioned records/drafts and save guard; publish guard; retry and free-build continuation; menu entry, picker labels, optional hints; six audited passing traces (two strategies per challenge) with baseline failures and anti-cheat checks.
- Known gaps: 3D car meshes, per-lane car-following and worker-thread trial runs are out of scope by Jared's instruction. Live mid-play save/load was covered headlessly, not in the windowed board. Parking-only removal, resident fairness cap and per-edit budget charging are not separate balance traces. Title-screen click-through and real pointer click-through were not run.
