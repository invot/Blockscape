# BM7.1 progress (lane B)
Scratch: <scratchpad>/bm7-1/, APPDATA <scratchpad>/appdata-bm7-1*
Extra grants: BM7.4.interface.md section 8 (BuildingPlacer, PlaceBuildingCommand, RelocateBuildingCommand, BuildingRoot, BuildingMaterials, bm1_2_b..bm6_1_b).
- [x] interface published
- [ ] Platforms.gd  - [ ] PlatformLayout.gd  - [ ] PlatformMesher.gd  - [ ] BlockPlan hook (keys, ids, doors, compile cents)
- [ ] PlatformEdits + BlockSession  - [ ] PlatformHandles + BlockBuilder  - [ ] PlatformSite (ground, lot)
- [ ] doors/links (wall_at, entrances)  - [ ] tests  - [ ] windowed probe  - [ ] report, done

## State (17:55)
- [x] `bm7_1_b/` Platforms, PlatformLayout, PlatformMesher, PlatformSite, PlatformEdits; BlockPlan hook; mesh; `bx_` materials; session actions + snapshot (told the manager, BM7.3 resumes); path ends at a porch mean its door
- [x] BlockBuilder: tool, handles, picking, preview (`PlatformHandles.gd`)
- [x] lot fit in LiveLotQuote/BuildingPlacer, `PlatformSite.settled` in Place/Relocate/ApplyLotEdit/LinkWorld.moved; trial ground (`_ground_trial`)
- [x] acceptance tests in tests/test_bm7_1_b.gd, green; architecture green (private access removed)
- [ ] windowed probe `BM7.1.evidence/probe/walk.gd` (run.sh; pictures in scratch `bm7-1/out`), looked at, faults fixed
- [x] full suite 1 of 2: exit 0, 104571 assertions, 0 failures
- [ ] link probes (links.gd, life.gd 100, preview.gd 1200), probe/looks.gd (all presets + drag speed), report, .done
Garden walk stays as it is: the city lays it in `systems/zoning/LotGardens.gd` (other lane). Helpers: scratchpad `bm7-1/env.sh` (chk, tst, free, win).
## State (20:40)
- [x] faults fixed after looking: ground lost after undo/first platform, drag steps, reason past the lot line while dragging, standing boards in slot choices (BM7.3's two findings), plants under a porch in the builder (`build_on_ground`), own hood under a balcony (`BlockPlan.hung_over`)
- [x] walk.gd b and c, looks.gd, links.gd 3 40, life.gd 100, preview.gd 1200: no faults
- [x] evidence, final gates (full suite 2 of 2: exit 0, 104608, 0), report, .done
## Repair round 1 (after BM7.4's FAIL)
- [x] ways for BM6.2b: `PlatformSite.ways()` (`PlatformWays.gd`), told ada503f71b90d8f9f
- [x] D1: `PlatformGrade.gd` = cut + limits + record of the old heights (`blocks["attachment_cut"]`), retaining edge; then PlatformSite.graded, LiveLotQuote, BuildingPlacer, ApplyLotEdit/Place/Relocate commands, bulldoze (BuildingProperty), BlockSession preview (`PlatformEarth.gd`: only chunk meshes, never the heightmap)
- [x] D5 hatch box, D6 post bands, tests, probes, gates, report + interface + .done
- D1 done in session, quote, commands, preview (PlatformEarth), tests; burial 0.02/0.05/-0.03: 0 % where allowed, refused only where the porch touches the street. Next: D5 (`Platforms._on_roof`), D6 (posts), then exercise/cases/price/links/life, gates, report.
- D5 (stair head beside the rooftop deck, style's roof boxes make room) and D6 (upright boards on newels, balusters, posts) done with tests. Bank drawn as lawn with stone edge. Probes good: burial, exercise, cases. Left: price, opening, links, life, drag speed, gates, report.
- price/opening/links/life pass; drag on a slope tuned (handler ~22 ms flat, ~30 ms on 5 to 12 %, round 1 was 17.8 flat in the stage). Left: gates (check, bm7_1_b, bm7_4_c, architecture + neighbours), final burial rerun, report, interface, .done, hand back.
