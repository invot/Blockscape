# BM8.5 interface: climbing plants, hosts and saving (CR-103)

Status: **settled**, revision 2 (`u` direction, `facing_deg`, `BuildingRegistry.gd`). Contract becomes v15 at the gate. Code: `core/build_mode/bm8_5_c/ClimberRules.gd` (parses now; pure functions, usable from every lane).
Agreed as published: the surface rows of BM8.1 section 2, `ClimberGrowth.grow` of BM8.2, the kit of BM8.3. What follows joins them.

## 1. Who stores what
| Thing | Stored in | Undo |
|---|---|---|
| Trellis | an attachment row (CR-102), type `trellis`; BM8.1's plan stands as it is | builder step, Apply |
| Plant on a wall, trellis, porch or pergola post | `BuildingBlueprint.blocks["climbers"]`, in the building's plan | builder step, Apply |
| Plant on a player's fence or garden wall | my `ClimberStore`, service and save section `climbers`, version 1 | one command per gesture |
| Flower patches, mixed planting (brush) | the terrain's cover map, as today | `TerrainCommand` |

A plant is the player's wish. Stems, leaves, meshes, wind, status and world positions are never saved: they follow from row + surface. Move, demolish, undo, copy and My designs therefore need nothing extra.

## 2. Row (both stores)
`{id, species: String, host, seed: int, gen: 1, look: {}, cuts: []}`
- `id`: in a building an int from the **same counter as parts and attachments**; B adds `ClimberRules.ids(rows)` to `BlockPlan._part_ids()` and always writes `next_id` while there are rows. On a fence `climber_<n>`.
- `look` holds only what the player set: `coverage height_m spread_m maturity density direction bloom` (ranges and defaults in `ClimberRules.SETTINGS`; `direction` -1 start, 0 up, 1 end; 0 metres = as far as it gets; `bloom` = a colour id of BM8.3, "" = its own).
- `cuts`: `{x, y, r}`, metres **from the root**, as BM8.2 has it.
- `seed` never changes by itself: not on move, resize, copy, another species or reload. `gen`: T keeps rules 1 as they are; a change that would move leaves of saved plants gets a new number.

| host `kind` | Keys | surface `key` |
|---|---|---|
| `wall` | `sid face from at_m` | `wall:<sid>:<face>` |
| `attachment` | `sid from at_m`, for a post also `n` | `trellis:<sid>`, `post:<sid>:<n>` |
| `fence` | `fence side(1/-1) from at_m x_m z_m facing_deg`; make it with `host_on` | `fence:<id>:<side>` |

A `cover` carries growth that comes over from another surface, never a root. The root stands at the `foot` of its surface.

## 3. Calls (`ClimberRules`)
```gdscript
make(id, species, host, seed, look = {}) ; is_usable(row) ; find / with_row / without(rows, id) ; ids(rows)
with_values(row, {species|look keys}) -> row ; value_of(row, key)
host_on(surface, u) -> host ; key_of(host) ; at_uv(surface, uv, off = 0) ; frame_at(surface, uv) ; is_clear(surface, uv) ; panels_of(surface)
hit(surfaces, ray_origin, ray_dir, limit) -> {key, surface, uv, distance}        # planting and pruning
locate(row, surfaces) -> {status: ok|moved|lost, key, surface, root_m, reason}
plant_of(row, spot) -> the `plant` of ClimberGrowth.grow()
pruned(row, uv - root_m, r) ; regrown(row, uv - root_m, r) ; unpruned(row)
hosted_by(rows, {sid: _}) ; copied(rows, {old: new}, first_id) ; mirrored(row)
lost_issue(row, label, reason) ; price_of(blocks)
```
A bent or folded support adds `panels: [{rect: Rect2(u, v), frame: Transform3D}]` to BM8.1's row (frame at u, v = 0; z = out; on a sloping fence x is skewed, so orthonormalize it before placing leaves). Fences have one per bay.
As in BM8.1 revision 2, `u` runs left to right seen from in front and `along x up = out`, on fences too. `from` and `at_m` of a plant are measured along that `u`: make hosts with `host_on`, read them with `locate`. T: a trellis that goes on to a cover (`next`) is unrolled the same way, so `cuts` there keep working.

## 4. Behaviour
| Case | Result |
|---|---|
| Host moved, building moved or turned | same plant; only the frames move |
| Wall or trellis resized | the root follows its end (`from`, `at_m`), cuts follow the root; what no longer fits is not drawn and comes back |
| Door, window, step moved | `clear` is asked again; the plant goes round. A root in the way steps aside up to 2 m: `moved`, never written back |
| Host or its trellis removed, or no free ground | `lost`: not drawn, free, kept, advisory `climber_lost` with Move and Remove; undo brings the same plant back |
| Post gone after a resize | the nearest post of the same porch, `moved` |
| Another fence drawn where the old one stood (root within 0.35 m, same direction) | it takes the plant, `moved`, never written back |
| Host provider missing or a load is running | `pending`: not drawn, not reported. Settled once, when the load ends; nothing polls |
| Row or species unknown to this build | kept, not drawn |

## 5. Price
`ROOT_CENTS` = $45 for each plant that grows (not `lost`), species alike. Growing, pruning, colour, species, moving: free. B's `compile()` writes `blocks["climber_cents"]`; I add it in `BuildingCosts.feature_cost()`. New rows only: `max(0, new - old)` as ever; undo refunds what was paid. No running cost.

## 6. Work split
**B (BM8.1)** reads and writes `blocks["climbers"]` in `BlockPlan`, carries it through copy (`copied` with the names of parts **and** attachments: `AttachmentRules.renamed(rows, sids, first_id)` gives the latter), mirror (`mirrored`) and the draft; surfaces; the session below; picks with `hit()`. Draws through T's service, also for standing buildings (`BuildingRegistry.gd`, `BuildingRoot.gd` granted; the display node is made in `BuildingRegistry._create_display()`): whenever the building's mesh is built, `dress(its node, rows, surfaces)`; the node's transform does the rest.
**T (BM8.2)** registers `&"climber_view"`:
```gdscript
dress(parent: Node3D, rows: Array, surfaces: Array, options := {}) -> void   # draws under parent in the space of the surfaces, replaces what was there; [] clears; {"quick": true} while dragging
```
A plant whose row and surface `stamp` did not change is not grown again. T also makes `ClimberStore` (child of `LandscapePlants`), draws its plants on `plants_changed`, and offers tool `&"climber"` in the district: `climber_pick:<species>` plants on the fence under the pointer, options `mode` plant, prune, regrow, remove. A click on a building there opens the builder (`edit_shell`).
**H (BM8.4)** uses only `BlockSession` in the builder, and the ids above in the district drawer.

### Session names (B builds, H uses)
| Action | Payload |
|---|---|
| `set_climber_tool` | `{species}`: tool `&"climber"`; hover shows root, support and openings, click plants |
| `set_prune_tool` | `{mode: "cut"/"grow", radius_m}`: tool `&"prune"`, a drag is one step |
| `select_climber` | `{value: id}`, 0 = none |
| `add_climber` | `{species}` on the selected trellis or wall |
| `set_climber` | `{key, value}` or `{values}`, optional `id`; keys = `species` and those of `look` |
| `move_climber` | `{along}` or `{rehost: true}` for a lost one |
| `unprune_climber`, `remove_climber` | optional `id` |

`preview_action` takes `add_climber` and `set_climber`. Snapshot: `climber_species: [{id, label, needs_support, colours: [{id, label, color}]}]`, `climber_tool`, `prune: {mode, radius_m}`, `climbers: [{id, species, label, host_label, selected, status, issues}]`,
`climber: {}` or `{id, species, label, host_label, status, cost_cents, pruned: int, properties: [as for attachments], issues}`. Live drag: `gesture.kind == &"climber"` with `ok, reason, cost_cents, host_label`. An invalid spot keeps the last good preview; `ok: false` and `reason` say why.
A species with `needs_support` is refused on a surface with `cling` (bare wall): "Clematis needs a trellis to climb."

## 7. `ClimberStore` (for T)
`signal plants_changed(ids)`, `get_revision()`, `get_plants(area)`, `get_plant(id)`, `spot_of(id)` (as `locate`, plus `pending`), `surfaces_of(id)`, `surfaces_near(area)`, `lost()`.
Each returns a command to commit, or null: `plant(species, host, look)`, `change(row, label)`, `remove(id)`. Fence surfaces come from `FenceField.get_climb_surfaces()` (I add it).

## 8. Extra paths
B: `BuildingRoot.gd`, `BuildingRegistry.gd`, `BuildingMaterials.gd`, `BlockLotSite.gd`, `LiveLotQuote.gd`, `bm1_2_b` to `bm7_1_b`. T: `systems/terrain/build_mode/bm4_1_t`, `bm5_2_t`, `TerrainRoot.gd` for mounting. H: as in the manager's notes.
C: `data/BuildingCosts.gd` (one line), `core/build_mode/bm7_4_c/AttachmentRules.gd` (`renamed`), `systems/interaction/build_mode/bm6_3_i/` (fence surfaces).

## 9. Fixture (revision 1)
House: part 1, 8 x 6 m, floors 3 m. Trellis id 2 on the front, 1.8 m wide, 2.2 m high.
`make(3, "rose", attachment_host(2, 1.8, 0.9), 7)` and `make(4, "ivy", wall_host(1, 1, 6.0, 1.5), 11, {"coverage": 0.8})`.

Questions: in your interface or progress file under "For BM8.5".
