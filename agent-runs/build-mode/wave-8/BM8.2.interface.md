# BM8.2 interface: climbing growth, its view service, garden brushes

Status: **settled, revision 2** (lost plants, brush names) (follows BM8.1 and BM8.5 revision 2 and BM8.3). Code: `systems/terrain/build_mode/bm8_2_t/`.
In the tree and parsing: `ClimberGrowth`, `ClimberSurface`, `ClimberMesher`, `ClimberView`, `ClimberStore` mounted. Following: tool `&"climber"`, garden brush.

## 1. For B and H: service `&"climber_view"` (`ClimberView`)
```gdscript
dress(parent: Node3D, rows: Array, surfaces: Array, options := {}) -> void
plant_at(parent, key: String, uv: Vector2, reach := 0.35, id = null) -> {id, at: Vector2} or {}
ClimberView.ensure() -> ClimberView   # the service, or one of its own in the title screen's builder, which has no district. B: call this
is_busy() -> bool        # a plant is still being grown (tests, screenshots)
```
- `dress` draws the rows under `parent` (child node `Climbers`), in the space of the surfaces, and replaces what an earlier `dress` drew there. `[]` clears it. Call it as often as you like: an unchanged plant costs a hash, a moved host only moves the node.
- A changed plant grows on a worker thread (10 to 40 ms) and the last picture stays until then, so dragging a slider or a trellis needs no `quick`. If `parent` is a new node each time, a plant whose row and support are the same appears in the same frame (cache). `{"now": true}` grows at once, for tests and baked pictures.
- **Pass all surfaces of the building**, not only the host: growth goes on over `next`, and lost hosts are found that way.
- Lost, unknown or unsupported (`needs_support` on `cling`) plants are not drawn.
- **Picking and pruning.** `var hit = ClimberRules.hit(surfaces, from, dir)`; `var on = view.plant_at(node, hit.key, hit.uv)` gives the plant under the pointer and `at`, metres from its root, for `ClimberRules.pruned(row, on.at, r)` and `regrown()`. It also works on a pergola the plant came over to. While a prune drag runs pass the plant's `id`: then `at` comes for every place on its supports, empty ones too, which Regrow needs.

## 2. What the settings do
| `look` | Effect |
|---|---|
| `coverage` | share of the reachable places it takes, nearest to the root first |
| `height_m`, `spread_m` | limit within the species' own maximum (`info.max_height_m`, `max_spread_m`); use those as the slider ends |
| `direction` | -1 all its width to the start, 0 both sides, 1 to the end |
| `maturity` | instant and independent of the game clock; a younger plant is a part of the older one, on the same stems. Flowers from 0.3 |
| `density` | leaves and flowers per metre; stems stay |
| `bloom` | colour id of BM8.3 |
Another species keeps seed, root and pruning. Openings stay clear: no leaf, flower or hanging end reaches into a `clear` outline. Nothing within 0.25 m of the root can be cut.

## 3. Growth as plain data (tests, C)
`ClimberSurface.lay_out(surface, all_surfaces) -> sheet`, `ClimberGrowth.grow(ClimberRules.plant_of(row, spot), sheet) -> {status, stems, leaves, blooms, tips, bounds, places}`; status `ok`, `no_host`, `no_support`, `blocked`.

## 4. For H: the district
- **Tool `&"climber"`** (fences and garden walls): `EventBus.action_requested` with `climber_pick:<species>` (also behind `prop_pick:`) picks a species and the Plant mode; `climber_change`, `climber_prune`, `climber_regrow`, `climber_remove` pick those modes. Options come through `get_option_specs()`: `mode`, `species`, `bloom`, `coverage`, `maturity`, `density`, `radius`.
- **Garden brush** = the existing `terrain_brush` tool and `brush:<mode>` actions, no new tile. The mode is now labelled **Mixed planting** everywhere, so the tile should send `brush:Mixed planting` (`tests/test_landscape.gd` checks that every label is in the catalog; the old name still works). A click makes a small patch, going over it again makes it denser up to the chosen Density; it works in the gardens of built lots and leaves out houses, platforms, streets and paths.
- **Garden-only erasing**: that mode has an option `stroke` with `Plant` / `Remove` in the ordinary options bar. Remove takes away mixed planting and nothing else: no trees, no sand, no ground, no climbers.
- Undo is one step for a stroke, no cost.

### Plants whose fence is gone for good
They stay in the save on purpose (undo, or a new fence there, brings them back) but have nothing to click on. On the same service `&"climber_view"`:
```gdscript
lost_plants() -> [{id: StringName, species, label, reason, at: Vector3}]   # `at`: where it last stood, for the camera; [] while a load runs
remove_lost(ids: Array = []) -> bool    # [] = all; one ClimberCommand on the CommandStack, free, undo brings them back
signal lost_changed                     # ask lost_plants() again
```
For H: with `lost_plants()` not empty, show one row in the climber options or the Garden drawer ("2 climbers lost their fence", Show, Remove). Nothing at all while it is empty.

## 5. Open
None. Questions: here under "For BM8.2" or in your progress file.
