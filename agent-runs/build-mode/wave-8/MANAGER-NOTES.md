# Wave 8: manager's notes

Read "For Wave 8" in `wave-7/WAVE-HANDOFF.md` first; its rules and grants hold, with the limits below. Contract is v14.

- **The user's own uncommitted work: do not edit, stage or revert** the files listed in `wave-7/MANAGER-NOTES.md`, nor `docs/road-building/`. `RoadTraffic.gd` is not granted to anyone.
- Scratch `APPDATA` for EVERY run, `check.sh` included. Leave files parsing after every step; try risky edits in a scratch copy first. Keep `wave-8/<id>.progress.md` current enough to continue from it alone.
- Never switch a feature off in the shared tree to prove a test fails; do that in a scratch copy.

**BM8.5 (C)** publishes `BM8.5.interface.md` first: host references for trellises, climbers and garden brushes on top of `AttachmentRules`, persistence, migration, cost, what happens when a host is moved, changed or removed (reported and kept, never silently deleted).

**BM8.1 (B)** does D8 first: the lawn behind a cut's stone edge must match the lot's lawn (`wave-7/BM7.4.evidence/D8_bank_colour.jpg`), compared by pixel colour at 2, 5 and 8 % slope, beside plain lawn and lots with gardens. Then its hint: do not offer "Raise the floor" where the door forbids it. Grant: `bm7_1_b/`, `BuildingMaterials.gd`. Then its prompt; publish surfaces for BM8.2 and BM8.4 early. If time allows D9: a saved design with a porch must not open past the lot line, or Center must fix it (`BlockLotSite.gd`, `BlockSession.gd`).

**BM8.3 (A)** publishes species names, slots, sizes and triangle counts early. Downloads only within rule 13, logged and credited. Mipmaps on. If time allows: fewer triangles for clover and lupine.

**BM8.2 (T)** growth and brushes hold 60 FPS with 300 gardens; no work per frame for plants that do not change. Plants stay off doors, windows, steps, floors and paths.

**BM8.4 (H)** (also granted: `ui/build_mode/bm7_3_h/`; the 150 % drop-down and "Show" for links if time allows): no label repeated across menu levels, no level with a single child, controls must not push the chosen tab's content down. Judge your own pictures at 100 % and 150 %.

**D7 is decided:** moving a house stays free, longer posts included.

**Everyone:** check in a window with real mouse and key events. Never write a player's own choice over with an automatic one. Older saves and blueprints open unchanged.

**Added after BM8.5's first part:** `AttachmentRules.gd`, `BuildingCosts.gd`, `FenceField.gd` and `FenceSupports.gd` are granted to BM8.5 (read and accepted by the manager). Grants come from the previous handoff or the manager: anyone who needs another path asks first.
