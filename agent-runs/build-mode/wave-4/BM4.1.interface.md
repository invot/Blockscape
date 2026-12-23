# BM4.1 interface: ground cover, clearance, path mask (settled)

All positions are **district metres** (`Vector2(x, z)`). Plants are derived and never saved. A plant's identity depends only on the seed, its place and the painted ground, so hiding and showing again returns exactly the same plants.

## 1. Getting it
```gdscript
var cover: Object = ServiceLocator.get_service(&"ground_cover")   # the district's field; null = no plants, carry on
```
Class `GroundCover` (Node3D), `systems/terrain/build_mode/bm4_1_t/GroundCover.gd`. The district creates one below `LandscapePlants`. A builder view makes its own, which is not registered as the service:
```gdscript
var lawn := GroundCover.new()
lawn.configure_preview(Rect2(-40, -40, 80, 80), 0.0)   # area in district metres, flat ground height
builder_world.add_child(lawn)
lawn.transform = lot_transform.affine_inverse()        # real lot: same plants, same orientation. Free design: leave as is
```
A preview reads no roads, buildings or heightmap: it stands on flat ground at the given height. It does read the painted cover of the district when `use_district_paint = true` (set it before adding; default false). It follows the camera of its own viewport.

## 2. Temporary clearance (foundations, stairs, decks, a held drag)
```gdscript
cover.set_clearance(owner: StringName, shapes: Array) -> int   # replaces everything this owner set; returns tiles touched
cover.clear_clearance(owner: StringName) -> int                # the exact plants return
```
A shape is a `PackedVector2Array` (closed outline) or `{"polygon": PackedVector2Array, "margin": 0.04, "fringe": 0.30}`.
- Nothing grows inside the outline plus `margin`. Over the next `fringe` metres plants are fewer and shorter, so small plants stay along a wall.
- Sending the same shapes again costs nothing. Only tiles that meet the old or new shapes are redone, off the main thread; the picture follows one to three frames later. Call it from a drag as often as you like.
- Placed buildings (garages and sheds too), everything paved and garden paths are cleared by T itself. Do not send those. What a standing building lays outside its footprint (steps, porch) is B's: use the owner `&"building:<id>"` on the district service.

**Lifted buildings (B's request 1, accepted):** `set_lifted(owner: StringName, building_ids: Array[StringName]) -> int` and `clear_lifted(owner) -> int`. A lifted building clears nothing until every owner lets it go.
**Gardens (B's request 2, accepted):** `LotGardens` leaves out hedges, flowers, trees, fences and path stones that stand in a clearance shape and brings the same ones back. It reads `is_cleared(point: Vector2, reach: float) -> bool` and listens to `clearance_changed(areas: Array[Rect2])`.

## 3. Reversible path mask (R in Wave 5, LotGardens now)
```gdscript
cover.set_paths(owner: StringName, ribbons: Array[Dictionary]) -> int
cover.clear_paths(owner: StringName) -> int
# ribbon: {"points": PackedVector2Array, "half_width": 0.6, "feather": 0.35, "wear": 1.0}
```
`wear` below 1 leaves that share of plants standing (stepping stones, a faint trail). Overlaps take the strongest value, never a sum. It never touches heights, paint or the brush lock.

## 4. Lawns
```gdscript
cover.set_lawns(owner: StringName, outlines: Array[PackedVector2Array]) -> int   # mown: short grass, clover, daisies
cover.clear_lawns(owner: StringName) -> int
```
The district does this for every lot. A preview sends its lot outline.

## 5. State, quality, timing
| Member | Meaning |
|---|---|
| `set_level(row: Dictionary)` | a row of `EnvironmentService.LEVELS`: view distance and share of plants drawn. Never changes which plants exist. Follows BM4.5's `&"environment"` service by itself; call it only without that service |
| `set_seed(value: int)` | default `TerrainCanvas.LANDSCAPE_SEED` |
| `flush(eye: Variant = null)` | build everything in range of `eye` (default: the camera) now, on the calling thread (tests, photos) |
| `is_settled() -> bool` | nothing pending |
| `get_tile_plants(key: Vector2i) -> Dictionary` | species → `PackedFloat32Array` (16 per plant: 12 transform, 4 custom) |
| `get_stats() -> Dictionary` | tiles, plants, `rebuilt` counter |
| `visible = false` | also stops the work; use it on the district field while a builder hides the district |

`TILE = 16.0` metres.

## 6. Colour and shader
`res://systems/terrain/shaders/ground_tint.gdshaderinc` holds the district's lawn colour: `vec3 meadow_tint(vec3 district_position)` with uniforms `grass_color`, `dry_grass_color`, `lush_grass_color`. The terrain and the plants both use it, so roots melt into the ground. **B:** include it in `studio_grass.gdshader` and the preview lawn matches; `TerrainCanvas.biome_colors(biome: String) -> Dictionary` gives `{parameter: Color}` to set (empty for meadow: keep the include's defaults). Function names start with `ground_` and `meadow_`. For height use the district's: `p` is the world position including y.

## 7. Meshes
Ground cover up to knee height uses T's own small meshes (`CoverMeshes.gd`, 3 to 60 triangles). Painted trees, flowers and shrubs, the outskirts and the gardens use BM4.2's `plant_library.gd` with its near, middle and far levels.

## 8. Is this place paved? (lane B in Wave 5: design decor on sidewalks)
```gdscript
var map := TerrainService.get_canvas().protection      # ProtectionMap; get_canvas() may be null
map.update()                                            # only if a road may just have changed; about 3 ms with 300 buildings
map.is_paved(point: Vector2, reach := 0.0) -> bool      # asphalt or sidewalk within `reach` metres of a district position
# many points in one place: collect the road shapes once
var rows := map.paving_near(area: Rect2)                # -> Array[Dictionary]
ProtectionMap.on_paving(rows, point, reach) -> bool
```
Covers streets with parking bays and sidewalks, crossings, junctions, dead ends, turning circles and bridges. The shapes come from the road data and `RoadIntersectionBuilder.plan()`, the plan the road meshes are built from, so they follow every change of road scale. A lot line that touches the sidewalk does not count as paved.

## 9. Not provided
No brush for paths, no height offsets (Wave 5), no save data, no change to existing painted cover or `TerrainTool` options, except those listed in the report.
