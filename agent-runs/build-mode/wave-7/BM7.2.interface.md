# BM7.2 interface (lane A): exterior finishes and kit

Published 2026-12-23 before implementation; names and signatures below are final.
No class_name; preload. Plain assets: no core, system or UI imports.

```gdscript
const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const Kit := preload("res://assets/build-mode/exteriors/exterior_kit.gd")
```

## Material keys (safe to store, use as sink material ids)
A key is `id[:turn][:rrggbb]`, e.g. `bx_board_cedar`, `bx_board_painted:turn:3f6ea5`.
- `rrggbb` = player tint of the tintable region. Without it the finish's own colour.
- `turn` = grain/courses rotated 90 deg. Without it boards run along local X on floors and lie
  horizontal on walls; with it they run along Z on floors and stand vertical on posts and skirts.
- `bx_` ids never collide with palette or `bm_` ids.

| id | label | tintable region | tile size m (along, across) |
|---|---|---|---|
| bx_board_cedar, bx_board_oak, bx_board_weathered | Cedar, Oak, Weathered boards | stain over boards, gaps stay dark | 1.8 x 0.56 (4 boards of 14 cm) |
| bx_board_painted | Painted boards | paint | 1.8 x 0.56 |
| bx_composite | Composite | colour | 1.8 x 0.56 |
| bx_deck_concrete | Concrete | colour | 2 x 2 |
| bx_deck_stone | Stone pavers | stone, joints stay | 2 x 2 |
| bx_brick | Brick | brick, mortar stays | 1 x 1 |
| bx_metal_painted | Painted metal | paint | flat |
| bx_metal_steel | Steel | colour | flat |
| bx_iron | Wrought iron | colour | flat |
| bx_glass, bx_glass_frosted | Clear, Frosted glass | glass colour, stays see-through | flat |
| bx_lattice | Lattice | laths (holes are cut out, two-sided) | 0.6 x 0.6 |
| bx_cover_shingle, bx_cover_tile | Shingle, Tile cover | covering | 1.67 x 1.67 |
| bx_cover_metal | Metal cover | covering | 1.67 x 1.67 |
| bx_cover_fabric | Canvas | cloth | 0.5 x 0.5 |
| bx_cover_stripe | Striped canvas | coloured stripes, cream stripes stay | 0.8 x 0.8 |

Scale is metres in mesh (object) space, so meshes need no UVs and short and long spans match.

## Finishes API (static)
```gdscript
Finishes.material(key: StringName) -> Material        # cached; never null
Finishes.materials_for(keys: Array) -> Dictionary     # {key: Material} for sink.commit(); non-bx_ ids skipped
Finishes.is_key(key) -> bool                          # key names a bx_ finish
Finishes.key(id, turn := false, tint: Variant = null) -> StringName
Finishes.parse(key) -> Dictionary                     # {id, turn: bool, tint: Color or null}
Finishes.label(key) -> String
Finishes.swatch(key) -> Color
Finishes.fallback_id(key) -> StringName               # BuildingMaterials palette id
Finishes.COMPONENTS                                   # Array[StringName]:
  # floor underside trim post bracket skirt infill rail stair roof
Finishes.component_label(component) -> String
Finishes.choices(component) -> Array[StringName]      # ids offered for it, first is the default
Finishes.default_key(component) -> StringName         # includes :turn where the part needs it
Finishes.turns(component) -> bool                     # true for post, skirt: add :turn to boards
```
A missing `.tres` gives a flat colour of the finish; an unknown `bx_` id gives plain cedar-coloured.

**B:** `BuildingMaterials.surface()/get_material()` do not know `bx_` keys (your file). Either add
`if Finishes.is_key(id): return Finishes.material(id)` there, or pass
`Finishes.materials_for(keys_you_used)` merged into the `commit()` dictionary.

## Kit geometry (static, into any sink with `add_quad(a, b, c, d, normal, material)`)
Use `DetailSurfaceSet` (correct winding). `frame`: origin at the start of the run on the floor,
+x along the run, +y up, +z outward. All boxes are closed (visible from both sides).
```gdscript
Kit.INFILLS  # [&"balusters", &"cable", &"glass", &"iron", &"lattice", &"boards", &"brick"]
Kit.SKIRTS   # [&"lattice", &"boards", &"brick"]
Kit.POSTS    # [&"square", &"chamfer", &"round", &"iron"]
Kit.BRACKETS # [&"knee", &"curve", &"scroll"]
Kit.label(style) -> String
Kit.default_key(style) -> StringName                  # sensible material for that style
Kit.materials(style) -> Array[StringName]             # ids that suit it
Kit.infill(sink, frame, length_m, height_m, style, key)   # between floor and rail; no rail, no posts
Kit.skirt(sink, frame, length_m, height_m, style, key)    # hangs from y = 0 down to -height_m
Kit.post(sink, frame, height_m, style, key, size_m := 0.12)    # centred on the origin
Kit.bracket(sink, frame, reach_m, style, key)             # under a beam: origin at post face, top; reaches +x
Kit.rail(sink, frame, length_m, key, size := Vector2(0.09, 0.05))  # cap rail, top at y = 0
```
Covers are not kit meshes: give your roof or awning slab the `bx_cover_*` or `bx_glass` key
(a slab with both faces, so fabric and glass show from below).

## H (swatches and lists)
`choices(component)`, `label`, `swatch`, `key(id, turn, tint)`, `component_label`, plus
`Kit.label` for infill, skirt, post and bracket styles.

## Contract requests
None.

Changed after publishing: `DetailSurfaceSet` has no `material_ids()`; track the keys you emit.
