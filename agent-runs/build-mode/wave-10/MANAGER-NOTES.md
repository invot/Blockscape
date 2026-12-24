# Wave 10: manager's notes

Read "For Wave 10" and the open items in `wave-9/WAVE-HANDOFF.md` first; its rules hold, and its grants only where named here. Contract is v16.

- **The user's own uncommitted work: do not edit, stage or revert** the files listed at the end of that handoff, nor `docs/road-building/`.
- Scratch `APPDATA` for EVERY run, `check.sh` included. The shared tree always parses: risky edits and "fails without the fix" proofs go in a scratch copy. Keep `wave-10/<id>.progress.md` current enough to continue from it alone.
- A path outside your Write scope and these notes: ask the manager first. Stop only processes you started; another project uses the same Godot on this machine, so repeat timings (median of 3).
- Do not weaken a check that found your defect: if you think it measures wrongly, say so and let BM10.5 decide.

**BM10.5 (C)** publishes `BM10.5.interface.md` first: the service for view-only lighting presets and bookmarks, the event list for motion and sound (accepted, cancelled, undone, material, place, strength), who owns audio, reduced motion, snapshot and restore. No preview may move the clock, money, schedules or a save. Name the world files (sun, sky, camera, audio) you need or want to grant to a sibling, and ask me.

**BM10.1 (B)** first, small: D6, `bm9_1_b/DetailCatalog.gd:61` gives a script error for a design with a missing item; and D5, roses still touch 10 of 412 automatic items (up to 0.36 m). Grant: `bm9_1_b/`, `bm7_1_b/`, `bm8_1_b/`. Motion is display only: picking, prices, saves and undo use the final state at once. Porch drags already miss 60 FPS (23 to 30 ms): motion must not add to a drag frame.

**BM10.2 (T)**: wind gusts look faint from high up. The user has not decided whether that is wanted: tune within your prompt, keep a natural look, and write down before and after so it can be changed back. Also granted: `bm8_2_t/` and the wind part of `assets/build-mode/climbers/climber.gdshader`. No CPU work per frame per plant. No pow(), sqrt() or normalize() on values that can be zero or negative.

**BM10.3 (A)**: downloads only CC0 from Kenney, Quaternius, Poly Haven or ambientCG, within the 200 MB for the whole run, each logged in `DOWNLOADS.md` and in `assets/CREDITS.md`; no other site. Otherwise synthesize. You cannot hear: say plainly that nobody listened, and check by measuring (peak, loudness, clipping, loop seams, length, spectrum). Tests and probes run without audible output.

**BM10.4 (H)** (also granted: `ui/flyout/`, `ui/build_mode/`, for the leftovers "Show" for links in the builder and the two-tile plant drawer at 150 %, if time allows): no label repeated across menu levels, no level with a single child, no cut-off text, controls never push the chosen tab's content down. Test at 1280x720, 100 % and 150 %, with real mouse and keys. Say where captured pictures are saved; never overwrite one.

**Everyone:** older saves and blueprints open unchanged at the same price. Scenes that hold 60 FPS keep it.

**Granted later:** BM10.2 `vertex()` of `assets/build-mode/vegetation/plant.gdshader`, `leaf.gdshader`, `bark.gdshader`.
BM10.5 `ui/settings/audio_hooks.gd`; from Wave 0 `scenes/Main.gd`, `scenes/world/WorldDressing.gd`, `sky_clouds.gdshader`, and `outer_ground.gdshader` for the Waterfront trench.
BM10.1 `systems/zoning/LotGardens.gd`, only `get_plants()` and `ROOM`.
BM10.3 `assets/audio/CREDITS.md`.
