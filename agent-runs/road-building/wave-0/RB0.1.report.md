# RB0.1 · Capture the baseline and contracts

The starting point is cae99c19f2152836b1b00a293e9f11604f80d8bd. The [baseline](../BASELINE.md) describes the contracts and grants. New files include the district fixture, smoke scene and driver under tests/acceptance/road_building/rb0, tests/test_rb0_1_c.gd, UID sidecars, initial planning pack and the coordination records here. No production implementation or frozen signature changed.

The clean checkout passed scripts/check.sh (686 scripts) and scripts/test.sh (84,972 assertions). On the combined tree scripts/test.sh rb0_1_c passed 39 assertions. All three exited 0. Two uncached reads restored the same IDs, route and integer budget. Cancelling the armed tool preserved the graph. One undo restored the charged amount and prior streets.

The 400-strip grid on the combined focused run took 682,921 µs for mesh generation alone. The directed graph took 4,364 µs and twenty requests took 5,977 µs. The isolated strip workload alone exceeds the 250 ms advisory for the full district. It excludes junctions, terrain drape and uploads. Repeat the same fixture when evaluating incremental mesh rebuilds.

Windowed Godot with --path . res://tests/acceptance/road_building/rb0/district_smoke.tscn -- --dev exited 0. Inspected the [skew junction](RB0.1.evidence/junction.jpg), [street beside walk](RB0.1.evidence/parking.jpg) and [undo](RB0.1.evidence/undo.jpg). Visible cars predate measured trips. The six plain site pads are a separately instantiated SitePreview mesh, removed separately before undo. Only the street went through the command stack. The scene reloaded the save after undo. This was a scripted windowed check.

Local Bionic was used first. Its benchmark attempt returned no answer. Integration used the available agent contexts for the specified multi-file task. No effort reduction requested. See WAVE-GATE.md for consolidated checks.

Integrated checks passed. See [combined gate](WAVE-GATE.md).
