# BM8.1 progress
- DONE D8: cause = CommunityOverlay fill (tint) lies on levelled ground below the bank. Fix: bm7_1_b/BankLawn.gd + bank_lawn.gdshader + PlatformMesher.BANK_LIFT + BuildingMaterials. Probe: BM8.1.evidence/probe/bank.gd (run.sh <scratch> bank.gd 100 -0.08), bank vs lawn 1-5 levels apart.
- DONE hint: PlatformLayout.can_rise(), used in PlatformGrade.issues_of and ground_above. Needs a test.
- Interface rev 2 published. BM8.5 section 6 = my list (climbers in BlockPlan, session, BuildingRoot dress).
- DONE bm8_1_b/ (Trellises, WallMarks, TrellisLayout, TrellisMesher, GrowthSurfaces, PlantEdits), wired into BlockPlan (climbers, climber_cents, trellises(), surfaces(), plants()), PlatformEdits/Handles/Site/Mesher, VolumeEdits, BlockSession (all BM8.5 section 6 names), BlockBuilder (trellis, climber, prune tools), BuildingRegistry (standing plants). tests/test_bm8_1_b.gd green (583), bm7_1_b, bm7_4, bm8_2/4/5, architecture, bm3_1 green.
- DONE windowed probe trellis.gd 0 faults; D9 (PlatformSite.inside_lot, BlockLotSite.for_lot) with test; interface rev 3. Siblings can integrate.
- DONE gates, report. Open: tests/test_bm7_3_h.gd:305 (lane H) must expect 19 presets.
