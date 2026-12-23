## BM4.4 — HUD: nature controls, reduced motion, three Wave 3 rows: report

Base: tag `build-mode-wave-4-start` (eba0a55) plus sibling files in flight. Nothing committed.

- **Created:** `ui/flyout/fit_card.gd`, `ui/build_mode/bm4_4_h/nature_settings.gd`, `tests/test_bm4_4_h.gd`, `BM4.4.evidence/`, `BM4.4.progress.md` (and their `.uid` files)
- **Edited:** `ui/HUDRoot.gd`, `ui/inspector/inspector_card.gd`, `ui/block_builder/block_builder_hud.gd`, `ui/build_mode/bm3_3_h/gesture_readout.gd`, `ui/chrome/flyout_drawer.gd`, `ui/flyout/flyout_content.gd`
- **Older tests changed:** none (no net change).

### What changed
- **Info card:** hidden while Shift is held or a group is selected; comes back with the same target.
- **Price:** the top bar follows a held drag. On a lot it reads "about": last quote plus the drag's shell change, so grading is not recomputed until release.
- **Readout:** sits on the side of the pointer away from the middle of the view.
- **Narrow drawer (150 %):** a card wider than the band puts its control under its title (description in the tooltip); the three Game buttons become rows of two; sheet rows shorten with an ellipsis.
- **Plant detail (Low, Medium, High)** and **Reduce motion**, both under Settings > Graphics, call `EnvironmentService` only. Reduce motion is not under Accessibility: a third card there does not fit the two-card band that `test_ux22` requires.
- **Brush:** no new control. Mixture (mode), radius and density already come from `TerrainTool` and show in the tool options bar behind "Options". No service supports species variation or grass length, so neither is shown.

### Interface used
`EnvironmentService.get_quality/set_quality/is_reduced_motion/set_reduced_motion` under `&"environment"`; `GroundCover.get_stats/get_tile_plants/flush` under `&"ground_cover"` (probe only). Without the environment service the cards show the default level (`EnvironmentService.DEFAULT_QUALITY`) and off, and do nothing.

### Commands
| Command | Result |
|---|---|
| `scripts/check.sh` | 0; 663 scripts |
| `scripts/test.sh bm4_4_h` | 0; 32 assertions |
| `scripts/test.sh architecture` | 0; 1045 assertions |
| `scripts/test.sh` | first run 0; 77481 assertions. Second run, after removing two lines from `block_builder_hud.gd`: **1; 1 failure of 77740** |
| `scripts/test.sh building_math`, `bm4_4_h` after it | 0 each; 428 and 32 assertions |

The first full log's only `SCRIPT ERROR` is the known "Static variable" one at exit. The second log has one more, in BM4.1's test: `test_bm4_1_t.gd:49` (`_end`, from `test_masks_cover_the_same_ground_as_before`) passes a freed object to `RoadService.set_network`.

The second run's failure is `test_building_math.gd: test_placer_reports_overlap_and_prices_the_replacement :: replacement is allowed`. It passes alone, and nothing this task edits is on its path. Sibling files (`LandscapePlants.gd`, `test_bm4_1_t.gd`) changed at 04:25, about when that run started, so the integrator's full run should confirm it.

### Seen in a window, 1280x720, 100 % and 150 % (`BM4.4.evidence/`)
- Settings cards and sheet rows fit the band in Game, Graphics, Sound, Difficulty, Camera and Accessibility.
- Low drew 3,561 ground plants against 43,096 at High; after returning to High one tile's plants were identical.
- A click set and cleared Reduce motion; the clock speed did not change. The quality list opens with a press; the choice itself was set by script.
- Woodland: radius and density controls visible and on screen; radius kept after switching to Raise and back.
- Shift hid the lot card and it returned. A held resize moved the price and the readout; Esc restored the price.

### NOT RUN
- Gust on grass and trees while paused, cottage orbit, extension and undo, day and dusk: the integrator's combined gate. I did not judge how plants look or move.
- A real Shift-drag group in the window (covered by a test with a stand-in service).
- Music and Controls tabs in the drawer probe.
- A 1280x720 check only; no 1920x1080 or 2560x1440.

### For other owners
- **T (`tests/test_bm4_1_t.gd`):** the `SCRIPT ERROR` above. Steps: `bash scripts/test.sh`, search the log for `set_network`. A run can report it and still count no failure.
- **T (`TerrainTool`):** sculpt strength and planting density are one value. Steps: Terrain mode, Woodland, set Density 0.40, pick Raise: Strength reads 0.40. Radius is kept per mode; density should be too.
- **Lane H, not this task:** `ui/community/planner_tips.gd` reads its own project setting and ignores the new Reduce motion switch.
- **At 150 %:** during a drag low on screen the readout can lie over the status panel. It leaves the lot clear.

### Gate repair
The gate set the default plant detail to Medium. `test_bm4_4_h` now compares with `EnvironmentService.DEFAULT_QUALITY`; no UI text, fallback or other BM4.4 test names High as the default. After it: `check.sh` 0, `bm4_4_h` 0 (32), `architecture` 0 (1045); full suite not rerun. The Low against High plant counts above were set explicitly and still describe those two levels.

### Contract requests
None.
