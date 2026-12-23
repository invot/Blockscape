# Wave 6: manager's notes

Read "For Wave 6" in `wave-5/WAVE-HANDOFF.md` first. Its table names the open items, owners and files; the grants there are given, with the limits below.

- **The user's own uncommitted work. Do not edit, stage or revert:** `systems/roads/RoadMeshBuilder.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`, `tests/test_vehicle_models.gd`, `ui/chrome/toast_card.gd`, `tests/test_ux13_notices.gd`, and the user's lines in `data/RoadProfile.gd` and `systems/roads/RoadRoot.gd`. The user may be editing now: check a file's time stamp before writing it. If a fix needs one of these files, say so instead of making it.
- Use a scratch `APPDATA` for EVERY run, `check.sh` included. The user's real saves live in the default one.
- Weekly usage is nearly spent, so a pause of days can come at any moment. Leave files parsing after every step, and keep `wave-6/<id>.progress.md` current enough to continue from it alone.

**BM6.5 (C)** publishes `BM6.5.interface.md` first: stable source IDs, prior value and manual override, who stages what, one charge and one undo step for path + building + fence, refusal and rollback in reverse order, no reentrant commit. Reuse the existing group API if it is enough. Contract is v12.

**BM6.2 (R)** publishes `BM6.2.interface.md` early: contacts with path ID, end point, width, tangent, height and crossing interval, also for the path being drawn. Then, in this order of importance:
1. Garden paths join the walking network, so people walk from the door to the street on them. Grant: `systems/mobility/SidewalkGraph.gd`.
2. A community drawn over existing paths must get a sound layout. Grant: `systems/community/WorldSnapshot.gd`.
3. A path only from sidewalk to sidewalk is refused while drawing. A sidewalk about 1.5 m above a lot gets steps or a refusal with the reason, never a wall-steep ramp. Grant: `systems/roads/build_mode/bm5_1_r/`.
4. A street or lot laid over a path takes the ground's own height. Grant: `systems/terrain/SiteGrading.gd`, `existing_roads()` only.
5. The smaller path items in the handoff table (short door path text, dirt and gravel at a raised sidewalk in `PathRelief.gd`, paving on a dug cliff), and the uphill turning circle in `RoadIntersectionBuilder.gd`. Report what you leave.

**BM6.1 (B):** also granted `BlockLotSite` and `BlockSession`: design decor (`plan.decor`) must not stand on paving (`ProtectionMap.is_paved(point, reach)`); saved designs keep theirs and are not rewritten. Also in your lane if time allows: paving to a moved door shows before Apply, `!is_inside_tree()` messages from `BlockBuilder`, a move without `from_parcel_id` (`RelocateBuildingCommand.gd`). A path stopping at a wall offers a door; it never adds one over a locked or hand-made part.

**BM6.3 (I):** also granted `systems/interaction/ToolOptionsBar.gd` (at 150 % the refusal on the collapsed Options button is cut off) and the wording and repetition of the notice "Your design is kept as a draft" where it is sent, not `toast_card.gd`. "This costs 158 and you have 158" must show enough digits; the text in `RoadCommand` belongs to BM6.2, so send it to them. Also: bulldozing picks what is under the pointer, the wall as well as the ground, and a bulldoze drag is rolled back when the window loses focus (`DemolishTool.gd`).

**BM6.4 (H):** build on fixtures until BM6.1 publishes. Straightforward changes apply at once; only real conflicts ask. No label repeated across menu levels. Judge your own pictures at 100 % and 150 %.

**Known limits, not to fix here:** groups that contain a building cannot be copied as a group; walkers nearest the camera are not drawn from high up (BM11.5); adding a path among 200 takes up to 127 ms (BM11.2).

**Everyone:** check in a window, not only headless. Never write a player's own choice over with an automatic one. Older saves open unchanged. Scenes that hold 60 FPS keep it.
