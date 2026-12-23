Interface draft 1 published. Design: plan key 'links' (layer below overrides); helpers BuildingLinks.gd, WindowSets.gd in bm6_1_b. No code yet.
Interface draft 2: BM6.5's shapes adopted (blocks["links"] rows, service &"building_links", LinkRules). Draft 1 void.
Written: BuildingLinks.gd (rules). Next: BlockPlan hooks (links, link_at, without_links, leads_outside, outer_face, outer_columns, sets), WindowSets.gd, RoofDormers.gd, mesher, Choices, session, BuildingLinkService, tests.
Mesher, WindowSets, RoofDormers, OpeningMesher written and parse. BuildingRoot granted for registering &building_links. Next: BlockChoices fields, BlockSession, BuildingLinkService, tests.
Session plan: BlockSession.blueprint() strips links, site_blueprint() keeps them (used by BlockLotSite/structures); helper bm6_1_b/SessionLinks.gd; service queries whole building area, sources not in change.paths are offers only (leave).
Session, service, choices, BuildingRoot registration written. Next: parse, tests/test_bm6_1_b.gd, older filters, windowed run.
check 0; bm6_1_b 205/0; block_ bm1_ bm2_ bm3_ green. Next: bm4_/building_/bc/bm6/architecture filters, probe with screenshots (BM6.1.evidence), interface update, full suite, report, done.
shapes.gd probe OK (doors, sets, garden doors, dormers, steps, ramp look right). Now walk.gd: integrated windowed run.
walk.gd windowed run: all CHECK pass (path+fence+door, wider, lock, move, 4x undo, join 3, lower, apply, undo). Left: garden view shot, small extras, interface, full suite, report.
Interface settled. Running full suite (1 of 2) -> scratch full.log. Then report + done.
Report drafted; placeholders @ARCH@ @FULL@ @REQ@ wait for the full suite (scratch full.log, r3.txt).
Finished: report and done written.
REPAIR ROUND 1 started: relocate leaves door, drag p95, civic pilasters.
Plan: LinkWorld.moved(blueprint, at) used by ApplyLotEditCommand KIND_RELOCATE and RelocateBuildingCommand after the move; then profile builder drag.
Defect 3 fixed (LinkWorld.moved/rebuild, ApplyLotEdit+RelocateBuilding), test added, 233/0. Next: prove test fails w/o fix, saves.gd relocate, then drag p95, then civic pilasters.
print_of error: BM6.4's run began 16:26:55.1, my edit of BuildingLinks+SessionLinks 16:26:57.7 (boot): mixed versions, not a null. Checking damaged rows too. Drag p95: spikes +7 ms are inside BlockMeshBuilder.build_on_ground, random, same input (probe bm6-1/drag.gd + drag.sh).
Spike is only in BlockSink.commit (GPU upload 1 -> 8 ms), script parts constant. Testing: memory block thrash vs staging stall.
Cause of p95: GPU memory block freed/allocated again with each preview mesh (ballast makes it vanish in new tree, appear in Wave 5 tree). Fix: BlockBuilder keeps the last few preview meshes.
Ring of 8 meshes + civic pilaster + damaged-row guard written; tests and timing next.
Tests for all three + damaged rows green; each fails without its fix. Next: saves.gd relocate, civic picture, timings cottage/6-floor vs Wave 5, check/architecture, report.
Timing vs Wave 5: suburban equal, cottage/apartment about +0-2 ms, repeating with swapped order.
REPAIR ROUND 1 done.
