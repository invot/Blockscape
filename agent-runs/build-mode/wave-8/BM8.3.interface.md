# BM8.3 interface (lane A): climbing species and lattice finishes

Published before implementation; names, slots, frames and signatures below are final.
Sizes are targets; triangle counts are ceilings until the "Measured" table is added.
No class_name; preload. Plain assets: no core, system or UI imports. Meshes are built in
memory on first use and cached; never edit a returned mesh or material.

```gdscript
const Climbers := preload("res://assets/build-mode/climbers/climber_library.gd")
const Lattice := preload("res://assets/build-mode/climbers/lattice_finishes.gd")
```

## Species ids (safe to store)
`ivy` (English ivy), `clematis`, `rose` (climbing rose), `wisteria`, `honeysuckle`, `grape` (grapevine).

## Parts, stages, variants, levels
| part | what | stages | variants | levels |
|---|---|---|---|---|
| `stem` | 1 m piece of woody stem | 1 | 2 | 2 |
| `leaf` | leaf cluster | 3 (0 young, 1 growing, 2 mature) | 2 | 2 |
| `flower` | flower cluster (ivy has none: variants 0, mesh null) | 2 (0 bud, 1 open) | 2 | 2 |
| `hang` | light hanging section (strand, raceme, grape bunch) | 1 | 2 | 2 |

Out-of-range stage/variant/level is clamped. Level 0 to `info.ends[0]` (25 m), level 1 to `info.ends[1]` (140 m).

## Placement frames (metres, unit scale)
- `stem`: from (0,0,0) to (0,1,0). Scale y by the piece length, x and z together by the thickness
  (1 = young, up to about 2.5 at an old base). Lies on its axis: keep the axis `info.stem_radius`
  off the support. Ends join: chain pieces end to end. Never moves in the wind.
- `leaf`, `flower`: origin = where it leaves the stem. +z = out of the support, +y = **world up**
  projected on the support (not the stem direction), with a random roll of up to 35 deg at most.
  On a flat top (pergola) +z = up, +y = any level direction. Nothing reaches behind z = -0.02.
- `hang`: origin at the top; hangs down -y. Keep +y = world up exactly, +z = out of the support.
Instance scale 0.7 to 1.3 is fine; wind scales with it. Everything moves only away from its origin.

## API (static)
```gdscript
Climbers.ids() -> Array[StringName]
Climbers.has(id) -> bool
Climbers.info(id) -> Dictionary        # copy, {} if unknown; keys below
Climbers.variants(id, part) -> int     # 0 = the species has no such part
Climbers.stages(id, part) -> int
Climbers.mesh(id, part, stage := 2, variant := 0, level := 0) -> ArrayMesh   # null if none
Climbers.material(id, season := &"summer", colour := &"") -> ShaderMaterial  # one for all parts; use as material_override
Climbers.colours(id) -> Array          # [{id, label, color}], first is the default; [] for ivy
Climbers.shows(id, part, season) -> bool   # false: T draws none (bare winter vine, out of bloom)
Climbers.stage_of(part, maturity) -> int   # maturity 0..1 to a stage
Climbers.size(id, part) -> Vector3     # width, height, depth of the mature mesh
Climbers.SEASONS                       # spring summer autumn winter
```
`info(id)`: label, habit (`cling`, `twine`, `tie`, `tendril`), needs_support (false only for ivy:
it clings to bare masonry), max_height_m, max_spread_m, vigour (growth rate, 1 = average),
spacing_m (between leaf clusters along a stem), flower_share (of clusters that carry a flower),
hang_share, stem_radius, ends, evergreen, bloom_seasons.

| id | habit | height x spread m | vigour | spacing m | flowers | hang | cluster w x h m |
|---|---|---|---|---|---|---|---|
| ivy | cling | 9 x 4 | 1.0 | 0.14 | 0 | 0.08 | 0.26 x 0.28 |
| clematis | twine | 4 x 2 | 1.0 | 0.18 | 0.45 | 0.05 | 0.30 x 0.28 |
| rose | tie | 5 x 3 | 0.8 | 0.18 | 0.40 | 0.06 | 0.30 x 0.30 |
| wisteria | twine | 9 x 8 | 1.3 | 0.24 | 0.10 | 0.30 | 0.42 x 0.36 |
| honeysuckle | twine | 5 x 3 | 1.2 | 0.16 | 0.35 | 0.08 | 0.28 x 0.28 |
| grape | tendril | 6 x 5 | 1.1 | 0.24 | 0 | 0.18 | 0.38 x 0.36 |

Grape has no `flower` part (variants 0): its fruit is the `hang` part, coloured by the colour choice.
Wisteria's blooms are mostly `hang` (racemes), so `flower_share` is small.

## Triangle ceilings per instance (level 0 / level 1)
stem 40 / 12, leaf 170 / 48, flower 170 / 48, hang 300 / 90.

## Lattice finishes (for B's trellis laths and H's swatches)
Keys `id[:rrggbb]`, ids never collide with `bm_`, `bx_` or palette ids:
`cl_timber_cedar`, `cl_timber_oak`, `cl_timber_weathered`, `cl_paint_white`, `cl_paint_sage`,
`cl_paint_blue`, `cl_paint_charcoal`, `cl_metal_black`, `cl_metal_zinc`, `cl_metal_verdigris`.
```gdscript
Lattice.FAMILIES                            # timber, paint, metal
Lattice.ids(family := &"") -> Array[StringName]
Lattice.family(key) -> StringName
Lattice.is_key(key) -> bool
Lattice.key(id, tint: Variant = null) -> StringName
Lattice.label(key) -> String
Lattice.swatch(key) -> Color
Lattice.fallback_id(key) -> StringName      # BuildingMaterials palette id
Lattice.material(key) -> Material           # cached, never null
Lattice.materials_for(keys: Array) -> Dictionary   # for sink.commit(); other ids skipped
```
Mapped from object space: plain `add_quad` geometry, no UVs needed.
**B:** as with `bx_` keys, `BuildingMaterials` needs `if Lattice.is_key(id): return Lattice.material(id)`,
or merge `materials_for()` into the `commit()` dictionary.

## Measured (implemented 2026-12-24; real code in `assets/build-mode/climbers/`)
Triangles, level 0 / level 1, largest variant; leaf by stage 0, 1, 2; flower by stage 0, 1.
| id | stem | leaf | flower | hang | hang w x h m |
|---|---|---|---|---|---|
| ivy | 30/6 | 65/15, 117/27, 169/39 | - | 125/25 | 0.15 x 0.63 |
| clematis | 30/6 | 75/21, 125/35, 150/42 | 36/30, 63/57 | 173/47 | 0.12 x 0.62 |
| rose | 33/6 | 84/16, 126/24, 168/32 | 36/30, 111/69 | 173/47 | 0.10 x 0.62 |
| wisteria | 36/12 | 56/16, 112/32, 168/48 | 36/30, 63/39 | 126/50 | 0.16 x 0.53 |
| honeysuckle | 30/6 | 51/15, 85/25, 119/35 | 36/30, 93/51 | 85/25 | 0.10 x 0.63 |
| grape | 30/6 | 44/10, 74/20, 89/25 | - | 217/67 | 0.17 x 0.31 |

Changed since first publication: the flower ceiling at level 1 is 69 (rose), not 48; honeysuckle's
default bloom colour is `coral` (ids: coral, cream, rose). Everything else as published.

**For B (your question):** no decorative lattice textures; build `fan` from slats. Use the `cl_` keys
below beside the `bx_` ones. `cl_` materials are object-space triplanar, so standing laths need no `:turn`.

## Contract requests
None.
