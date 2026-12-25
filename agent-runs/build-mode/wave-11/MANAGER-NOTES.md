# Wave 11: manager's notes (last wave)

Read "For Wave 11" in `wave-10/WAVE-HANDOFF.md` first: its rules hold, and its table is the list of open items. The grants are the ones named here, nothing more. Contract is v17.

- **The user's own uncommitted work: do not edit, stage or revert** the files listed at the end of that handoff, nor `docs/road-building/`.
- Scratch `APPDATA` for EVERY run, `check.sh` included. The shared tree always parses: risky edits and "fails without the fix" proofs go in a scratch copy. Keep `wave-11/<id>.progress.md` current enough to continue from it alone.
- A path outside your Write scope and these notes: ask first. Stop only processes you started. Another project uses the same Godot on this machine.
- **Timing with five agents at work:** time only in one window, `mkdir wave-11/TIMING.lock` before and `rmdir` after (at most 5 minutes; wait if it exists; remove only your own). Median of 3, against an export of `build-mode-wave-10-end`, both in turn.
- **No picture gets worse for speed** without saying so with a picture pair. Fix majors first; minors only if they are safe now. What you leave open, list with the reason. This is the last wave: rather a small safe change than a rebuild that cannot be tested.
- Do not weaken a check that found your defect; if you think it measures wrongly, let BM11.1 decide.

**BM11.1 (C)**: publish `BM11.1.interface.md` first: the release matrix with targets, the scenes and the scripts to measure them, and Wave 0 numbers. Then, before the gate: loading 300 houses (12 to 14 s, major): profile, then the safe gains in `core/SaveService.gd`; if it lies in a provider, tell its owner here or me. Also granted: `scenes/Main.gd` (lot overlay in night looks), `assets/audio/build-mode/build_audio.gd` (painted boards sound like boards), `CONTROLS.md` and `skills/11` (F9, F12, view keys). The user's refused `autosave.res`: only study a COPY and say whether it can be recovered and how; change nothing.

**BM11.2 (B)**: held drags (major) first: rebuild only what the drag changes; then `surfaces()`, the 108 ms step, the readout that says "Fits this lot." during a drag, dust in the builder's stage, the raise handle under the top bar. Also granted: `bm2_2_b/`, `bm3_1_b/`, `bm6_1_b/`, `bm7_1_b/`, `bm8_1_b/`, `bm9_1_b/`, `bm10_1_b/`. Prices, ids, saves and final geometry stay identical: compare the 427 designs.

**BM11.3 (T)**: the district view (major): fences drawn in batches per chunk (`systems/interaction/build_mode/bm6_3_i/` granted; picking, gates, erasing and climbers on fences keep working), then the frame after a brush stroke, leaves too bright at night (`leaf.gdshader`, `climber.gdshader`), triangles of woodland near by. Also granted: `bm4_1_t/`, `bm8_2_t/`, `bm10_2_t/`, `assets/build-mode/vegetation/`.

**BM11.4 (Z)**: your prompt first. Then the turning circle above the asphalt on slopes (major): `systems/roads/RoadIntersectionBuilder.gd` granted, only for this; it must work with AND without the user's uncommitted road files (test on an export too), and roads on flat ground stay the same to the bit. Then a deck added over a standing fence or path (`FencePlatforms.gd`, `bm5_1_r/PathPlan.gd`; tell BM11.3 before touching a fence file).

**BM11.5 (V)**: your prompt first. Then people walking through a rail when their only door has no way down (`bm6_2_r/PathPorches.gd`, `CrowdProjection.gd`), and the crowd tick after an edit (`CrowdRenderer.gd`). The walkers' drawing distances stay: the user decides.

**Left for the user, do not change:** gust strength, lit windows at night, cars and crossings, walkers' distances, a fence across the automatic entrance path.

**Granted later:** BM11.4 `systems/roads/build_mode/bm5_1_r/PathRibbons.gd` (decks over paths).
BM11.1 `ui/HUDRoot.gd` (one drawer rebuild per frame).
BM11.2 `systems/building_editor/features/runtime/runtime_bake_district.gd` (merged shadow mesh).
TIMING.lock: write your task id into `TIMING.lock/owner`; heavy test runs also wait while someone else holds it.
BM11.7 `systems/community/CommunityPlannerSession.gd`, `systems/community/CommunityRoot.gd`.
BM11.6 `RoadRefresh.gd` (stroke), `tests/test_road_math.gd` (2 lines), `ui/flyout/flyout_content.gd` (2 texts). TIMING.lock is only for measurements, a few minutes each; pictures and live runs do not take it.
BM11.7 `systems/roads/RoadClearance.gd` (optional `without`).
BM11.7 `systems/interaction/props/PropMeshBuilder.gd` (one line, bench).
BM11.6 part 2 (after the road pack merge) `RoadDraft.gd`, `RoadDraftCommand.gd`, `RoadCurve.gd`.
BM11.8 (after the user's decision on the road look) road_surface.gdshader, RoadMeshBuilder.gd, RoadRoot.gd, RoadIntersectionBuilder.gd, RoadTraffic.gd, VehicleModels.gd, vehicle_contact.gdshader, RoadProfile.gd marking functions.
BM11.6 `ui/road_building/road_plan_hud.gd` (hint lines).
BM11.6 `ui/road_building/**` (camera fault), `ui/HUDRoot.gd` (bind line).
BM11.8 `systems/terrain/build_mode/bm5_2_t/PathRelief.gd` (bed_vertex, cache).
BM11.8 `systems/roads/RoadService.gd` build_segment_mesh (driveway aprons).
BM11.1 `ui/road_building/**` (focus colour, one text).
