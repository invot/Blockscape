# BM5.2 interface: ground under paths (settled, 2nd version: follows BM5.5's names)

**Principle.** The heightmap always holds the original grade. The dip, the gravel bed and the walked height are worked out from lane R's ribbons each time, so replacing, removing or undoing a path cannot add up or leave a trace. Nothing here is saved or charged.

Ids, offsets, cross profile, edges and crossing order come from `PathSurfaces`; row keys from BM5.5 section 7; plant fringe and looks from BM5.3's `path_finishes.gd`. T has no table of its own.

## 1. Heights (CR-095)
```gdscript
# TerrainService; 0.0 without a canvas
get_height_at(x, z) -> float           # stored grade, unchanged
get_drawn_height_at(x, z) -> float     # the triangle on screen, dips included
get_surface_height_at(x, z) -> float   # where feet stand: street or sidewalk, else the top path, else the ground
get_cover_revision() -> int            # rises with every change of painted cover
# TerrainCanvas
get_grade_at(x, z) -> float            # the triangle WITHOUT paths: every offset counts from here
var relief: PathRelief                 # offset_at(point) -> float, revision, signal changed(areas)
```
**R: put built surfaces at `get_grade_at(x, z) + offset`.** `get_height_at` differs by up to 22 mm. Sides should reach at least 0.08 m below grade.

## 2. What T does with a row
| Row | Ground | Walking height |
|---|---|---|
| dirt, gravel | `offsets` x `cross_weight()`, in cells of about 0.2 m; T also paints it | the same |
| stepping, flagstone, brick, concrete | at grade; a dirt dip that crosses comes back up to grade over 0.1 m before the slab | grade + `offsets` |
| `level_y` present | untouched, a crossing dip goes on below | `level_y` |
| `bridge` | untouched | `level_y` |

- Crossings: paths are laid in the order of `covers()`. The top path's own value counts wherever its `cross_weight` is 1. In the soft shoulder of dirt and gravel T blends into the path below instead of switching, so there is no step.
- The dip fades to zero over 0.4 m before streets, junctions, old raised walks and buildings.
- Dirt draws both edges (`soft`, `clean`), gravel only `soft`.
- Loose paths end round, built ones square.

## 3. Planting
T sends `GroundCover.set_paths(&"path:<path_id>", ...)` itself. Surfaced paths no longer clear like a street (`ProtectionMap` kind `&"path"`); they still lock the terrain brush. Lot and garden paths that are not ribbons go on using `set_paths` with their own owner names.

## 4. After a path edit
`surfaces_changed(area)`: the three height calls answer the new state in the same call. Chunks with paths are built on worker threads and appear one to three frames later, plants shortly after. `TerrainCanvas.has_dirty_chunks()` says whether something is still under way. `terrain_edited` is not emitted.
- Planting: stepping, flagstone, brick, concrete and boardwalk are cleared whole up to the rim (plus half a planting cell, 0.125 m), whatever `wear` says: planting cannot tell a stone from the gap beside it. Dirt and gravel keep `cover` from `Finishes.finish()`.
- For crowds only: `TerrainService.get_canvas().relief.crowd_height_at(point, near)`; exact with `near`, else remembered in 0.5 m cells. A street laid in the same frame may be missed until the next. Everybody else: `get_surface_height_at`.
