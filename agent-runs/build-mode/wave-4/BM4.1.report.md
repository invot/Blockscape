## BM4.1 (T, terrain): ground cover and vegetation batches: report

Revision: `eba0a55` plus the uncommitted Wave 4 working tree. Nothing committed.

### Result
Ordinary lawns and painted ground carry tiled plants (grass, tufts, clover, daisies, wildflowers, ferns, weeds, seed heads, shrubs, stones). Buildings, sheds, roads and garden paths clear only their own ground, and the exact plants return. Painted trees, outskirts and gardens use BM4.2's meshes with three levels and move in BM4.5's wind.

**One requirement is not met:** frame time close to open grass is higher than before (table below).

### Repair round 1: plants and garden pieces on paving
- **Cause:** `ProtectionMap._collect()` knew only the lines of streets, and `LotGardens` only the distance to the nearest street. Junction slabs and turning circles were missing in both.
- **Fix:** every road node that gets a slab is now a source of its own. Its shape is `RoadIntersectionBuilder.plan()` plus its sidewalk, so no dimension is copied. It is worked out again only when the node or one of its streets changes. The plant, brush and water masks, `GroundCover` and `LotGardens` all use it. No road file was edited.
- **Side effect:** the terrain brush and water tools now also leave turning circles and junction corners alone.
- **Count in the window** (BM4.5's `looks.gd heads`): 0 ground plants and 0 painted plants on all 8 nodes, untouched and with woodland painted over the streets. Before: about 770 and 17 to 22 per turning circle. `probe/circles.gd`: 0 of 2,835 garden pieces on paving. Picture: `turning_circle.jpg`.
- **Tests:** every level triangle of the real road meshes is in all three masks; a turning circle that comes, grows and goes equals a fresh mask and returns every byte and plant; a wider profile, a removed road, a junction on a bridge, gardens beside a circle.
- **Not mine:** the round tree, bush, flower beds, lamp and bench in the picture are design decor (`plan.decor`, drawn by `BlockMeshBuilder._decor()`, unchanged since before the wave). The coordinator moved it to Wave 5, lane B. `ProtectionMap.is_paved(point, reach)` is ready for it.
- **Commands after the repair:** check.sh 0; `bm4_1_t` 0 (333 assertions); `landscape` 0 (337); `architecture` 0 (1045); `terrain` 0 (216); `sandbox` 0 (287); `test_b` 0 (22,067). No SCRIPT ERROR. The full suite was NOT rerun after the repair.

### Files
- Created: `systems/terrain/build_mode/bm4_1_t/` (`GroundCover.gd`, `CoverPlanter.gd`, `CoverMeshes.gd`, `ProtectionMap.gd`), `systems/terrain/shaders/ground_cover.gdshader`, `ground_tint.gdshaderinc`, `tests/test_bm4_1_t.gd`, `BM4.1.interface.md`, `BM4.1.evidence/`.
- Edited: `systems/terrain/LandscapePlants.gd`, `TerrainCanvas.gd`, `TerrainProtection.gd`, `TerrainTool.gd`, `shaders/terrain_surface.gdshader`, `systems/zoning/LotGardens.gd`.
- Older test changed: `tests/test_landscape.gd`, one line. It called `_roads_changed()` to dirty tiles; that is now `_construction_changed(areas)`.
- `GardenKit.gd`, `TerrainBrush.gd` and `TerrainConfig.gd` were granted but needed no change.

### Commands
| Command | Exit | Result |
|---|---:|---|
| `bash scripts/check.sh` | 0 | 664 scripts, 0 parse failures |
| `bash scripts/test.sh bm4_1_t` | 0 | 333 assertions, 0 failures, no SCRIPT ERROR |
| `bash scripts/test.sh architecture` | 0 | 1045 assertions |
| `bash scripts/test.sh landscape` | 0 | 337 assertions |
| `bash scripts/test.sh sandbox` | 0 | 287 assertions |
| `bash scripts/test.sh` (before the repair) | 0 | tests: 77804 assertions, 0 failures; only the known "Static variable" message at exit |
| `godot --path . -- --dev` | 124 | stopped by my 30 s limit; no SCRIPT or SHADER ERROR; not played by hand |

### Acceptance
| Asked | Evidence |
|---|---|
| Two seeds, identical regenerated tile | test: same seed gives equal buffers, another seed differs, back again is equal |
| Brush across tiles | test: a plaza stroke on a tile border redoes 2 to 6 tiles; undo restores every plant |
| Slope beside water | test: no plants on a 45 degree bank or under water; `painted_water.jpg` shows a lake |
| Construction and undo | test: a house redoes 1 to 4 tiles, a two-tile clearance exactly 2; afterwards all buffers are equal. In the window no pixel differs by more than 24 of 255 from the picture before (same as the control). BM4.3's builder probe also passes for cancel, apply, undo and redo |
| Popping | moving camera, still air: the largest frame change stays within 24 % of the median on lawns and in the wood with cover, high and low quality |
| Grid repetition | test: two neighbouring tiles share almost no positions; none seen in `lawn.jpg` |
| Day, dusk, low, high | `lawn.jpg`, `dusk_low.jpg`. The game has no time of day, so the probe lowered and tinted the sun |

### Coordinator's findings
- `test_bm4_1_t.gd` freed network: fixed; `bash scripts/test.sh test_b` exits 0 without SCRIPT ERROR. Cause outside my lane: `RoadService.get_network()` tests `_network != null` first, which is false for a freed object, so it returns that object.
- `TerrainTool`: sculpt strength and planting density are now two values, each starting at 0.5. The option id is still `strength`, so the tool bar needs no change.
- Garden trees: crowns stay 0.3 m clear of walls and walks, and no tree stands between a front and its street; shrubs and flowers go there. Lots without a building skip these rules (`house_fronts.jpg`).

### Cost, HEAD against now (1600x900, high quality, p50 ms, same machine and evening)
| Scene | HEAD | Now |
|---|---:|---:|
| Painted woodland, eye level | 14.6 | 7.0 |
| Painted woodland, district | 4.9 | 3.1 |
| Bare or flower meadow, district | 2.1 | 2.1 |
| **Bare grass, eye level** | 1.6 | **3.5** |
| **Flower meadow, eye level** | 2.7 | **4.0** |
| **Cottage close / district / builder orbit** | 2.9 / 3.0 / 3.0 | **5.0 / 3.6 / 3.9** |
| **Street close / district / builder orbit** | 3.9 / 3.3 / 3.0 | **4.4 / 3.8 / 3.6** |

- The scene rows contain every Wave 4 task and the user's road edits. Ground cover alone, switched on and off in one run on bare grass: +2.1 ms at eye level and +0.7 at builder height on high, +0.6 and +0.3 on medium.
- Woodland triangles at eye level: 49.9 M before, 9.1 M now. Worst replant frame: 262 to 268 ms before, 23 ms now.
- Masks with 300 buildings and 36 streets: 168 ms for the first build (2.2 s in the manager notes), 4 ms per added building, junctions included.
- Replanting 300 gardens: worst frame 6 ms (8 to 42 before).
- Clearance during a drag: 0.03 ms per step on the main thread; one tile takes about 11 ms on a worker.

### Interface example
`cover.set_clearance(&"builder:1", [outline])`, then `cover.clear_clearance(&"builder:1")`. All calls are in `BM4.1.interface.md`.

### Contract requests
For BM4.5: register the service key `&"ground_cover"` (`GroundCover`). Suggested: validate with `is_instance_valid` first in `RoadService.get_network()`.

### Open risks
- The 300 building district has 77 to 94 of 200 frames over 30 ms with all my parts off, and HEAD has the same spikes. Cause not found.
- A fast pan (300 m in 300 frames) takes 7.2 ms p50 on high; an earlier build measured 3.8. Not explained, may be load from other runs.
- When a building changes size, trees on that lot may move to other places, because the garden is laid out again (as before this wave). Undo restores them exactly.
- A tree on an empty lot may still reach over a neighbour's wall: empty lots were to stay as they are.
- In Community mode lots have an olive tint from the overlays; it was there in Wave 0.

### NOT RUN
- The full suite after repair round 1.
- Playing the game by hand, and a real saved game: painted cover data and format are untouched and `test_landscape` covers persistence, but no user save was opened.
- Pixel shimmer as a separate measurement; only frame-to-frame change was measured.
- Highlands and prairie biomes in a window.
