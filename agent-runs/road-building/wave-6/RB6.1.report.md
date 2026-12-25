# RB6.1 C — Reversible junction upgrades

- `RoadJunctionEdit` plans candidate arms, movement/crossing IDs, presets (auto, priority, signal, roundabout), stop line, ring radius, phase conflicts and protected/occupied site checks. `JunctionEditCommand` commits one reversible transaction with exact cents (undo refunds and restores the full graph). `RoadNode.junction` persists only when non-empty; legacy automatic junctions load with an empty record. Manual turns survive arm resize via `remap_for_topology()`.
- `ToolService` owns the junction session; `HUDRoot` mounts `JunctionOverlay`.
- Checks: `tests/test_rb6_1_c.gd` 43/0; RB6 board exit 0, 5 PNGs + `windowed.txt` in `RB6.1.evidence/`.
- NOT RUN: physical signal poles/vehicle queues (see Wave 7 scope); live 3D junction mesh rebuild for ring geometry (record only).
