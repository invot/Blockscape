# Wave 4: manager's notes

Read "For Wave 4" in `wave-3/WAVE-HANDOFF.md` first; its table is binding, grants included.

- **BM4.5 (C)** publishes `BM4.5.interface.md` first: the shared wind source, how T, A and B sample it, quality levels, reduced motion, and defaults when the service is missing. Also granted: `tests/test_p61_fuzz.gd`, one fix: the scenario truncation test must cut before the trailing line break, because it fails on a checkout with Windows line endings.
- **BM4.1 (T)** publishes `BM4.1.interface.md` early: the ground-cover interface, temporary clearance polygons and the reversible path mask. It also owns `systems/zoning/LotGardens.gd` and `scenes/world/GardenKit.gd` this wave. Built lots stay bare today because the mask covers the whole lot: mask the footprints instead, garages and sheds included. `TerrainProtection.build_mask` takes 2.2 s with 300 buildings and 36 streets: rebuild only what changed. Woodland at eye level draws 50 M triangles: lower it, never raise it.
- **BM4.2 (A)** publishes `BM4.2.interface.md` early: mesh paths, triangle counts, wind weights, material inputs. Use what the repo has first. Downloads only within rule 13, logged in `DOWNLOADS.md` before use and credited.
- **BM4.3 (B)** starts with the builder side and fixtures, then binds to BM4.1. An ordinary 6-floor drag must stay under 50 ms p95 (now 20 to 21 ms).
- **BM4.4 (H)** also takes its three rows of the handoff table (info card, drawer clipping at 150 %, readout and pending cost), with `ui/flyout/`, `ui/chrome/flyout_drawer.gd`, the inspector card's file in `ui/`, `ui/block_builder/` and `ui/build_mode/bm3_3_h/` granted. Do not repeat a label across menu levels.
- **Everyone:** looks matter here. Judge grass and plants in a window at street level, builder distance and district distance, by day and at dusk, standing still and moving: no popping, shimmer, floating or clipping through walls. Frame time in the Wave 0 scenes must not get worse; measure before and after. Saved terrain and painted cover must load unchanged.
- The user's own road files are off limits (rule 23), and they may work in this folder at the same time.
- A usage pause can stop you mid-edit. Leave files parsing between steps and keep `wave-4/<id>.progress.md` current.
