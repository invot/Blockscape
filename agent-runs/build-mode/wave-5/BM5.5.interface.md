# BM5.5 interface: path identity, heights, ownership, one step (CR-099, CR-095, CR-096)

Status: **settled**. Consumers: BM5.1 (R), BM5.2 (T), BM5.3 (A), BM5.4 (H).
Code for all lanes: `core/build_mode/bm5_5_c/PathSurfaces.gd` (class `PathSurfaces`, constants and static functions, already in the tree). It holds ids, labels, offsets, feather, rank, edges, default width and price of the seven surfaces. Read them there; do not copy numbers into your lane. Want another number? Put it with your measurement in your report and I change it.

## 0. How the interfaces of BM5.2 and BM5.3 fit (2nd version, 06:55; read this if you read the first)
| Point | Decision | Who adapts |
|---|---|---|
| Surface ids | `dirt gravel stepping flagstone brick concrete boardwalk`. `PathSurfaces` now says `stepping`, gravel +0.012 and boardwalk +0.22, as BM5.3 proposed | BM5.1 where it writes the id out; the constant `PathSurfaces.STEPPING_STONES` is unchanged |
| One table | `PathSurfaces` owns offset, cross profile, rank, label, price, width. `path_finishes.gd` owns looks: material, mask, thickness, cover, reach. Its `offset` and `grade_weight()` must **read** `PathSurfaces` (`row(id)["offset_m"]`, `cross_weight()`), not hold a second copy. Better curve or number: tell me | BM5.3 |
| Row keys | those of section 7: `path_id`, `offsets`, `level_y` for BM5.2's `id`, `offset_m`, `heights`. No `mesh` key: T always draws dirt and gravel, nobody else does | BM5.2, in `PathRelief.read_row()` |
| Drawn ground | BM5.2's meaning holds: `get_drawn_height_at` is the triangle on screen, **dips included**. The ground without paths is `TerrainCanvas.get_grade_at(x, z)`; every offset counts from there | BM5.1 |
| Crossings | `PathSurfaces.covers()` in R and T, also between two paths of the same kind (not "deepest or highest"). A legacy path (`&""`) is a raised slab and covers all seven. R may cut the covered mesh or leave it underneath, as long as it cannot be seen | BM5.1, BM5.2 |
| Streets | accepted, optional: `surface_height_at(point: Vector2) -> float` on `&"path_surfaces"`, top of street, sidewalk or junction, `NAN` elsewhere | BM5.1 |
| Loose stones | section 9 holds. `PathKit` places them along the piece from a seed, so a new crossing would move them; place by world position | BM5.3 |
| Edges | `row()["edges"]` lists what may be offered. BM5.3 and BM5.1: say which of them you draw; I remove the others | BM5.1, BM5.3 |

## 1. Identity
| Name | What it is |
|---|---|
| **path id** `RoadSegment.path_id: StringName` | The one identity of a drawn path, `Ids.next(&"path")`. A split at a crossing gives both halves the same path id. Everything outside the graph (ground, planting, menu, Wave 6) refers to a path by this id |
| piece `RoadSegment.id` | One graph piece between two nodes. A crossing replaces it with two new ids. Never keep it outside the graph |

- Legacy path without a stored path id: its path id is its segment id, assigned on load and saved from then on.
- Read ids with `Ids.observe()` in `apply_state` (R): `SaveService` only sweeps `id`.
- **Replace surface** changes every piece of the path id. **Erase** takes one piece. **Points and widths** are edited on one piece.

## 2. Stored data (R)
Optional keys, written only when they differ from the default. No new save section, no new save version.

| Where | Key | Default when missing |
|---|---|---|
| `RoadProfile` | `surface: StringName`, `edge: StringName` | `&""`: old look, old height, old price |
| `RoadSegment` | `path` (path id) | segment id |
| `RoadSegment` | `lot` (`lot_id: StringName`, section 4) | `&""`: public |
| `RoadSegment` | `widths: PackedFloat32Array`, full width in metres per control point | empty: profile width |

An unknown surface id is kept and drawn as a legacy path. A segment with no profile at all must load, stay in the graph and not crash anything. Nothing derived is stored: no ribbon, offset, stone, pebble, clearance or plant.

## 3. Heights
| Name | Call | Meaning |
|---|---|---|
| **Stored grade** | `TerrainService.get_height_at(x, z)` | The player's ground. **No path ever writes it.** The y of a path's control points is only a record; take the ground from the terrain |
| **Grade** | `TerrainService.get_canvas().get_grade_at(x, z)` (T; without a canvas use `get_height_at`) | The terrain triangle **without** any path. Up to 22 mm from the stored grade. All offsets count from here |
| Drawn ground | `TerrainService.get_drawn_height_at(x, z)` (T) | The triangle on screen, dips included |
| **Walking height** | `TerrainService.get_surface_height_at(x, z)` (T) | Where feet stand: grade plus the winning path's offset there. Equal to drawn ground off the paths. Walkers, stairs and props use this one |
| **Rendering offset** | nobody | A lift against flicker, a stone's bulge, a skirt. At most 5 mm, private to the renderer, never added to a walking height or a ribbon |

Walking offset at a point = `offsets[i]` interpolated along the line x `PathSurfaces.cross_weight(surface, lateral, half_width)`. One path counts per point, never a sum: `PathSurfaces.covers(a, path_a, b, path_b)` says which. R and T use the same call, so there is no dip under a slab at a crossing.
A street's asphalt and sidewalk win over every path. No dip under a building footprint.
Both answers must be right as soon as `CommandStack.commit()` or `undo()` returns. Meshes and plants may follow some frames later.

**Who draws:** T draws dirt and gravel as part of the ground (`drawn_by: terrain`), so nothing lies on top of it and no dark rectangle can appear. R draws the other five, legacy paths and all loose stones. A supplies materials, masks and stones to both.

## 4. Public and private
- `lot_id == &""`: public, like every path today. It may not cross a lot.
- `lot_id` set: **private to that lot.** `RoadCommand`'s plan decides it, not a switch in the menu: a stroke that touches exactly one lot and has an end inside it is private. It touches two lots, or cuts through one with both ends outside: refused, in a sentence that says so. Never through a building.
- A private path **is no frontage**: leave it out of `query_edges_in_rect()`, of the "other streets" in `RoadClearance`, and of `LotGardens`' search for the street. It stays in `nearest_segment()`, so it can be picked and erased.
- A private path ends in a node of its own at the outer edge of the sidewalk. It does not split the street, so driveways and street ids stay. Joining it to the walking network is BM6.2.
- The lot id is a label. If the lot goes, the path stays, still no frontage, and can be erased. Nothing cascades.

## 5. From a lot draft to a path
- A path is **never** part of a building draft, design or template. Designs stay reusable.
- Choosing a path in Build while a design is open: H sends the session `&"close"` (Wave 1 keeps the draft; reopening the lot restores it) and then the same path action as Terrain. If the close is refused, no tool is armed. Tell the player: the design is kept, the path is built and paid on release.
- A building applied over a private path is allowed. The path stays in the graph; R leaves out the ribbon under the footprint. Undo of the building shows it again.
- `LotGardens` lays its stone path only to a door no private path reaches (within 1.5 m).

## 6. One charge, one undo
- One released stroke = **one** `RoadCommand` = one charge = one undo entry. So are one replacement and one reshape. Erasing is one `RemoveRoadCommand`: free, no refund.
- Only these commands touch money. Price of a surfaced path: `PathSurfaces.cost_cents(surface, area_m2)`, area from the real widths. Replacing costs `max(0, new - old)`. The quote H shows is the plan's `charge_cents`, the same integer the command takes.
- Ground, ribbons and planting are **derived from the graph** and have no command, token or saved state. Rebuild = original ground + the paths that exist now, so ten replacements sink nothing.
- Order inside commit and undo: graph -> `road_network_changed` -> R's ribbons -> `surfaces_changed` -> T's ground and planting. Money last.
- Refused: decide before changing anything. If something fails later, restore the graph **and** `Ids.restore()` the snapshot taken before, and leave the balance alone. R: `RoadCommand` misses the id part today, and its redo charges without asking `can_afford`; please add both.
- Undo restores ids exactly, but does not hand an undone id out again. Redo gives the same ids.

## 7. Ribbons (R provides, CR-096)
```gdscript
# ServiceLocator key &"path_surfaces"; null = no paths. Registered by RoadRoot, unregistered on exit.
signal surfaces_changed(area: Rect2)                      # old and new place together; once per change
func get_ribbons(area: Rect2) -> Array[Dictionary]        # rows that may touch the area
func get_revision() -> int
```
One row per piece, plus one more when a building covers its middle:

| Key | Type | Meaning |
|---|---|---|
| `path_id`, `piece_id`, `lot_id` | StringName | sections 1 and 4 |
| `surface`, `edge` | StringName | `&""` = legacy |
| `points` | PackedVector2Array | centreline, at most 0.5 m apart |
| `half_widths` | PackedFloat32Array | walkable, per point, without scatter or feather |
| `offsets` | PackedFloat32Array | walking offset at the centre, per point, end ramps included |
| `level_y` | PackedFloat32Array | world height per point for surfaces flat from side to side (boardwalk, legacy); empty otherwise. When present it **replaces** grade + offset |
| `revision` | int | changes when anything in the row changes |

Until it is there, T works with rows of this shape as a fixture. R may add keys, not change these.

## 8. Ground (T provides, CR-095)
`get_drawn_height_at(x, z) -> float`, `get_surface_height_at(x, z) -> float`, `get_cover_revision() -> int` on `TerrainService`, `get_grade_at(x, z) -> float` on `TerrainCanvas`. Without a canvas the first two return 0, as `get_height_at` does. `terrain_edited` stays for real ground edits; a path must not fire it, or R would rebuild because of its own path.
T alone tells the planting: `GroundCover.set_paths(&"path:<path_id>", ...)` from the ribbons, `clear_paths` when a path is gone. Surfaced paths leave the hard `ProtectionMap` capsule to that, so fringe plants survive.

## 9. Loose stones (A, R)
Pebbles, tufts and outliers are decoration. Place them from a hash of their **world position** (not of a piece id or a distance along the piece), so a crossing, undo or reload does not move them. Not walkable, not in ribbons, not saved.

## 10. For H
Choices, order, labels, units, edges and default widths come from `PathSurfaces.IDS` and `row()`; show edges only when there is more than one. Width `WIDTH_MIN_M` to `WIDTH_MAX_M`. R's interface names the tool options and action ids. Reasons for a refusal come from the plan's `reason`.
