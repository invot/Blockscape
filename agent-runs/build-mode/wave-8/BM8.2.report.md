## BM8.2 — Terrain: climbing growth and garden brushes
Revision 1, on main (uncommitted). Interface: `BM8.2.interface.md` revision 2.

- **Files created:** `systems/terrain/build_mode/bm8_2_t/` ClimberSurface, ClimberGrowth, ClimberMesher, ClimberView, ClimberTool (`.gd`, `.uid`); `tests/test_bm8_2_t.gd`; `BM8.2.interface/progress/report.md`, `BM8.2.evidence/`.
- **Files edited:** `LandscapePlants.gd` (mounts ClimberView, BM8.5's ClimberStore and ClimberTool; garden beds), `TerrainBrush.gd`, `TerrainTool.gd`, `shaders/terrain_surface.gdshader` (one condition: beds keep their colour from afar), `build_mode/bm4_1_t/GroundCover.gd` (`stands_on()`, `garden_paths_changed`) and `CoverPlanter.gd` (flowers in beds). `TerrainCommand.gd` needed no change. No file of another lane, no file of the user.
- **Contract requests:** none.

### What it does
- **Growth:** a tree of cheapest ways from the root over a jittered net, worked out in the flat metres of the support, so a host that moves carries the same plant. Same seed, same plant. Openings, cuts and support edges are left out; a trellis continues over its pergola. Maturity, density, coverage, height, spread and direction are immediate and independent of the clock.
- **Drawing:** growth on worker threads, three distance ranges, no `_process` while nothing changes.
- **District:** tool `climber` for fences (plant, change, prune, regrow, remove). `lost_plants()`, `remove_lost()` (one undo step) for plants whose fence is gone, as the coordinator asked.
- **Garden brush:** "Mixed planting" (was "Wildflowers", old name still works). Click = 3 m patch, each stroke denser up to the chosen density, one undo per stroke, works in built lots, leaves out house, porch, streets and paths. Option Stroke: Plant / Remove, which removes only beds.

### Tests and commands (each with its own scratch APPDATA)
| Command | Result |
|---|---|
| `scripts/check.sh` | exit 0, 766 scripts, 0 parse failures |
| `scripts/test.sh bm8_2_t` | exit 0, 133 assertions |
| `scripts/test.sh architecture` | exit 0, 1202 assertions |
| filters bm4_1_t, landscape, bm5_2_t, terrain, playability_fixes, bm8_4_h | exit 0 each (again without failures in the full run, after the last edit) |
| `scripts/test.sh` (full) | **exit 1, one failure, not from this task:** `test_bm7_3_h.gd` "the fifteen presets: got 19, want 15". BM8.1 added four trellis presets (BM8.1/BM8.4 to settle; not edited). Everything else 0 failures, including all filters below. One SCRIPT ERROR line, the known harmless one at exit |
| `godot -- --dev` | started, no script or shader error in 45 s, closed by my timeout |

### Window checks (real window, synthetic mouse and keys, on the shader file with BM8.3's fix)
- `probe/porch.gd`, 24 checks, 0 faults: clematis on a porch trellis, ivy on a wall, window moved to another bay, porch 2.0 to 3.4 m deep, pruned by a drag, lattice wider and diagonal, undo twice, redo, Apply, save and load. No cluster or stem in an opening at any step; the cut stays on the wider lattice; the leaves after Apply and after the reload are identical.
  Mouse: trellis, both plants, pruning, Apply. By session action, not by mouse: porch depth, window, lattice values (BM8.1's grips).
- `probe/garden.gd`, 15 checks, 0 faults: patches and beds round a house (0 of 295 plants on house, porch or path), 7 undos and redos, 5 species planted on a fence by click, pruning, fence removed and undone, reload.
- Paths: that beds stop at a path is checked in `test_bm8_2_t.gd`; the window scene had no path of its own in the garden.

### Speed (300 houses, each with a bed and a climber on a 6 m fence; `probe/speed.gd`, three runs, other agents were working on the same PC)
- Climbers or beds hidden: no difference beyond the noise, before and after. Idle: the view does not process.
- Close view p50 5 ms before, 7 to 10 ms with 300 fences, beds and climbers; p95 13 to 24 ms, and 12 to 22 ms before.
- **District view is below 60 FPS, and was before my part:** p50 18 to 23 ms without, 21 to 30 ms with. The extra 1,600 draws are the 300 fences (hiding them brings the count back; lane of BM6.3).
- Brush drag: 0.1 to 0.9 ms in the handler; the frame p50 is that of the same view at rest (15 to 20 ms, already above 16.7), p95 20 to 32 ms. Single frame of up to 55 ms in the second after release.
- 300 climbers at once: planted in 3 to 5 s, grown and drawn within 7 to 10 s in the background.

### Found on the way
- Climbers glowed white in the district (NaN in `climber.gdshader`). Reported, fixed by BM8.3; I did not edit that file. Same view: 6182 white samples before, 18 with the clamp.
- `test_bm4_1_t` failed because of me: the new Stroke option pushed Density out of third place. Behaviour fixed, test untouched. For a while `TerrainTool.gd` and `TerrainBrush.gd` did not fit together in the shared tree, which broke a run of BM8.3.
- First pictures showed climbers far too thin on fences; foliage doubled. The generation 1 numbers pinned in my own test were set again for that. Nothing had been released with the old ones.

### Known gaps
- On a 1 m fence, plants seen from the usual height are modest at default coverage (60 %).
- Not run: a check at other UI scales (H's lane), and a district holding 300 *buildings* with climbers; the 300 measured stand on fences.
- `LandscapePlants` still plants a whole tile again after a stroke; only touched tiles are done.
