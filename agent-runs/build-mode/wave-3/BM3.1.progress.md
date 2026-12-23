# BM3.1 progress
Extra grant from the manager: `systems/building_editor/build_mode/bm2_2_b/` (overhang + cut-outs; default unchanged; list files in the report).
Design: a cut-out is data on its part, `mass["cuts"] = [{id,x,z,w,d,base,floors,roof}]` relative to the part, taken out of the cells in `BlockPlan.rebuild_cells()`. No CSG, no splitting. Cut ids share the part id sequence; an `overrides` row with a cut's id sits on a wall of that cut.
Order: 1 cuts in plan, 2 session actions, 3 handles in BlockBuilder, 4 district re-bake, 5 detached structures, 6 fuzz + windowed run + report.

## State (resume here)
- Done: cut-outs, part edits, handles, session actions (interface 1 to 4), overhang; `primary_id`, registry, `BuildingProperty`, both commands as property parts, redo guard by content (interface 5a, published). `bm3_`, `bc5`, `building_` green with the direct runner.
- Done: detached buildings in session, view, drafts, BuildingRoot (interface 5b); `check.sh` 0, `bm3_1_b` 622/0, `block_` `bm1_` `bm3_` `building_` `bc5` green.
- Done: district re-bake of only the changed design (`runtime_bake_district.gd`, `runtime_bake_cache.gd`). BM0.1 probe before/after, same machine: commit at 40 buildings 507/80 ms, at 64 792/83 ms; opening Build at 300 4630/235 ms. `bc54` 202/0, `bc7` 117/0, `bm3_1_b` 641/0, `architecture` 1022/0. BM3.2 reports (private access, blueprint leak) fixed.
- Done: `BlockSink.gd` appends whole faces and boxes (bit-identical output, `bm2_` 6476/0 untouched); set_cut/set_area keep a back or right wall edge (BM3.3). 6-floor drag had risen to 51 to 63 ms p95 with the price in it.
- Done: drag 31 to 36 ms p95 at 6 floors, both fuzz runs clean, windowed scenario make/reload/roofs all pass, focused gates and `architecture` exit 0, report written.
- Done: full suite exit 0, 75611/0. Finished.
- Done: repair round 1 (Shift drag, twin, slide to a wall, wall dot clear of a wing). Gate probe `shapes` clean, focused gates and both fuzz runs exit 0. Full suite left to the gate.
- A test run exits 0 on SCRIPT ERROR: always grep the log.
