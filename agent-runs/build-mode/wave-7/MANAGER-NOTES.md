# Wave 7: manager's notes

DRAFT until the Wave 6 gate passes; the manager then checks it against "For Wave 7" in `wave-6/WAVE-HANDOFF.md`. Read that part first.

- **The user's own uncommitted work. Do not edit, stage or revert:** `systems/roads/RoadMeshBuilder.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`, `tests/test_vehicle_models.gd`, `ui/chrome/toast_card.gd`, `tests/test_ux13_notices.gd`, and the user's lines in `data/RoadProfile.gd` and `systems/roads/RoadRoot.gd`. The user may be editing now: check a file's time stamp before writing it.
- Use a scratch `APPDATA` for EVERY run, `check.sh` included. The user's real saves live in the default one.
- Leave files parsing after every step, and keep `wave-7/<id>.progress.md` current enough to continue from it alone.

**BM7.4 (C)** publishes `BM7.4.interface.md` first: stable host references for attachments, migration of the existing detail records, placement bounds, running cost, rollback. An attachment whose anchor becomes invalid is reported, never silently deleted.

**BM7.2 (A)** publishes material slots early (`BM7.2.interface.md`): names, tintable regions, scale. Downloads only within rule 13, logged in `DOWNLOADS.md` and credited. Mipmaps on. Also granted: `assets/build-mode/paths/path_kit.gd`, because paving tears on a cliff dug with River or Lake (each piece takes one height at its middle); flat and gently sloping paths must look as they do now.

**BM7.1 (B)** reuses the existing deck, porch, balcony, stair, ramp, railing and column code. A porch or deck must work with Wave 6: a path meets its steps, an automatic door opens onto it, a locked door stays. Publish properties and handles for BM7.3 early.

**BM7.3 (H)**: Deck, Porch and Balcony are direct entries in Exterior. No label repeated across menu levels, no level with a single child. Judge your own pictures at 100 % and 150 %; controls must not push the chosen tab's own content down.

**Fifth slot, follow-up of BM6.2 (R):** the people the player sees use the paths. Grant: `systems/sim/tier_b/CrowdProjection.gd`, and `CrowdRenderer.gd` for drawing only.

**Everyone:** check in a window with real mouse and key events, not only commands. Never write a player's own choice over with an automatic one. Older saves and blueprints open unchanged. Scenes that hold 60 FPS keep it.
