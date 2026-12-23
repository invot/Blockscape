# BM4.2 interface: plant meshes and wind weights

Status: settled and built. Seen in a window at 15, 60 and 180 m, by day and at dusk.

## Library
`const Plants := preload("res://assets/build-mode/vegetation/plant_library.gd")` (static, no services, headless safe)

| Call | Result |
|---|---|
| `Plants.ids(group := &"") -> Array[StringName]` | stable order; groups `lawn`, `meadow`, `garden`, `shrub`, `tree` |
| `Plants.variants(id) -> int`, `Plants.lods(id) -> int` | variants 1 to 4; lod 0 near, 1 middle, 2 far (trees only) |
| `Plants.mesh(id, variant := 0, lod := 0) -> ArrayMesh` | shared and cached, material included; `null` for an unknown id. Variant and lod are clamped |
| `Plants.path(id, variant, lod) -> String` | `res://assets/build-mode/vegetation/meshes/<id>_<a..d>_lod<n>.res` |
| `Plants.info(id) -> Dictionary` | `label`, `group`, `variants`, `lods`, `ends` (metres where each lod stops), `shadow` (last lod that should cast one, -1 none), `spacing` (metres) |

Meshes are in real metres, +Y up, origin at the root on the ground (some reach up to 0.3 m below it for slopes). Use an even scale of 0.8 to 1.25 plus yaw. No per-instance colour or custom data is needed: tint varies by world position.

Ids
- lawn: `lawn` (1 x 1 m patch of short grass, for carpets), `tuft`, `clover`, `lawn_daisy`, `weed`
- meadow: `grass`, `meadow`, `wildflower`, `daisy`, `lupine`, `fern`
- garden: `ornamental`
- shrub: `hedge`, `rose`, `shrub`
- tree: `oak`, `maple`, `copper`, `blossom`, `fir`, `pine`, `apple`, `plum`

## Existing plants
`NatureMesh.mesh(species)` keeps its signature and names and now returns the library's near mesh, **already in metres**. `NatureMesh.SCALE` holds only the rocks, so `SCALE.get(species, 1.0)` gives the same plant sizes as before with no change at the call site. Sizes, tints and outlines are unchanged; an oak has 2,621 triangles instead of 6,265. `foliage.gdshader` is gone: `leaf.gdshader` replaces it.

## Wind weights (every mesh, every surface)
`CUSTOM0`, format `ARRAY_CUSTOM_RGBA_HALF`:
- `x` stem: metres the whole plant leans here at wind strength 1. Exactly 0 at and below the root
- `y` branch: metres of slower limb sway. 0 on trunks and grass
- `z` leaf: metres of fast flutter. 0 on wood and stems
- `w` phase 0 to 1, constant along a stem, blade or limb

Weights depend on position only, so leaves never leave their branch.

## Triangles
| Id | Variants | Near | Middle | Far |
|---|---:|---:|---:|---:|
| `lawn` | 3 | 58 | 19 |  |
| `tuft` | 4 | 36 to 57 | 5 |  |
| `clover` | 2 | 60 to 76 | 36 |  |
| `lawn_daisy` | 2 | 112 | 45 |  |
| `weed` | 3 | 122 to 165 | 62 to 67 |  |
| `grass` | 1 | 155 | 33 |  |
| `meadow` | 3 | 88 | 26 |  |
| `wildflower` | 4 | 141 to 189 | 39 |  |
| `daisy` | 1 | 207 | 207 |  |
| `lupine` | 1 | 842 | 272 |  |
| `fern` | 2 | 192 | 96 to 192 |  |
| `ornamental` | 3 | 132 to 287 | 13 to 79 |  |
| `hedge` | 1 | 630 | 180 |  |
| `rose` | 1 | 1001 | 313 |  |
| `shrub` | 3 | 496 | 144 |  |
| `oak` | 1 | 2621 | 502 | 170 |
| `maple` | 1 | 2280 | 479 | 170 |
| `copper` | 1 | 2291 | 464 | 170 |
| `blossom` | 1 | 2240 | 480 | 170 |
| `fir` | 1 | 1488 | 451 | 50 |
| `pine` | 1 | 2290 | 584 | 50 |
| `apple` | 1 | 2448 | 544 | 170 |
| `plum` | 1 | 2383 | 552 | 170 |

Ground plants marked `lawn` in the catalogue, and `meadow`, `wildflower`, `ornamental`, are one opaque surface with `COLOR.rgb` in sRGB and `COLOR.a` = 1 on green parts, 0 on petals and seed heads. `grass` and `fern` are one cutout surface. `hedge` and `shrub` have one, other plants two, trees two (fruit trees three), far trees one. Crowns keep the same box at every level.

## Material inputs
Shared `.tres` files in `res://assets/build-mode/vegetation/materials/`. Never edit one per plant. The library binds them to `EnvironmentService` when a mesh is first asked for: do not bind them again. If you replace a material by your own shader, bind yours and keep `wind_beat`: 3 small plants, 2 shrubs and tall flowers, 1 trees.

| Shader | Inputs |
|---|---|
| `plant.gdshader` | `variation_mask`, `tint_amount` (0 to 1), `wrap`, `glow`; colour from `COLOR` |
| `leaf.gdshader` | `leaves` (cutout), `painted` (0 silhouette, 1 texture colour); tint from `COLOR` |
| `bark.gdshader` | `leaves` (bark colour), `relief` (normal map) |

`res://assets/build-mode/vegetation/textures/variation_mask.png` (256 px, tileable, sample `world.xz / 48`): R broad tint, G dryness, B clump density.

## Example
```gdscript
var data := MultiMesh.new()
data.transform_format = MultiMesh.TRANSFORM_3D
data.mesh = Plants.mesh(&"meadow", hash(cell) % Plants.variants(&"meadow"), 0)   # level 1 beyond info.ends[0]
```
Far trees need no shadow (`info.shadow`).
