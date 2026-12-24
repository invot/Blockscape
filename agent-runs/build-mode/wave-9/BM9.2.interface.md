# BM9.2 interface (lane A): decoration items and collections

Published before implementation; ids, slot names, frames and signatures below are final.
Sizes are targets; the "Measured" table at the end (added later) is exact. Triangle ceilings:
600 near, 150 far. No class_name; preload. Plain asset: no core, system or UI imports.
Meshes are built in code on first use and cached; never edit a returned mesh or material.
No textures, no downloads.

```gdscript
const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
```

## Frames (metres, scale 1). +x right seen from the front, +y up, +z out of the wall / front
| mount | origin |
|---|---|
| `ground` | centre of the footprint, on the floor. Mesh is symmetric about x; z -d/2..d/2 |
| `wall` | point on the wall plane at the item's centre. Nothing behind z = 0 |
| `sill` | wall plane, middle of the window's bottom edge; the box hangs below |
| `shutter` | wall plane, bottom corner of the window edge; leaf runs x 0..w, y 0..h. Right side: as is; left side: rotate 180 deg is WRONG, use position x - w (the leaf is symmetric) |
| `overhead` | wall plane, middle of the underside's height; projects +z |
| `roof` | centre of the footprint, on the roof deck |

## Items (ids are safe to store). size = width x height x depth
| id | family | mount | size m | tint slots | stretch |
|---|---|---|---|---|---|
| pot_round | pot | ground | 0.42 x 0.60 x 0.42 | pot, bloom | - |
| pot_tall | pot | ground | 0.40 x 1.05 x 0.40 | pot, bloom | - |
| pot_cluster | pot | ground | 0.85 x 0.60 x 0.45 | pot, bloom | - |
| planter_box | planter | ground | 1.00 x 0.65 x 0.35 | paint, bloom | x 0.6..2 |
| planter_trough | planter | ground | 1.40 x 0.80 x 0.45 | metal, bloom | x 0.7..2 |
| window_box | planter | sill | 1.00 x 0.40 x 0.24 | paint, bloom | x 0.5..2.2 |
| hanging_basket | planter | wall | 0.42 x 0.70 x 0.50 | metal, bloom | - |
| shutter_louvre | shutter | shutter | 0.45 x 1.20 x 0.05 | paint | x 0.7..1.4, y 0.5..2 |
| shutter_board | shutter | shutter | 0.45 x 1.20 x 0.05 | paint, metal | x 0.7..1.4, y 0.5..2 |
| light_lantern | light | wall | 0.22 x 0.42 x 0.26 | metal | - |
| light_globe | light | wall | 0.22 x 0.34 x 0.28 | metal | - |
| light_gooseneck | light | wall | 0.34 x 0.36 x 0.58 | metal, accent | - |
| light_bollard | light | ground | 0.18 x 0.85 x 0.18 | metal | - |
| mailbox_post | mailbox | ground | 0.28 x 1.22 x 0.46 | paint, accent | - |
| mailbox_wall | mailbox | wall | 0.38 x 0.44 x 0.14 | paint, metal | - |
| mailbox_bank | mailbox | wall | 1.00 x 0.70 x 0.16 | metal, paint | x 0.7..1.5 |
| house_number | number | wall | 0.34 x 0.20 x 0.03 (grows with digits) | paint, accent | - |
| bench | seating | ground | 1.40 x 0.86 x 0.55 | paint, metal | x 0.8..1.4 |
| chair_bistro | seating | ground | 0.44 x 0.88 x 0.48 | metal, accent | - |
| chair_slat | seating | ground | 0.46 x 0.86 x 0.50 | paint, metal | - |
| table_round | table | ground | 0.70 x 0.75 x 0.70 | accent, metal | - |
| table_square | table | ground | 0.70 x 0.75 x 0.70 | paint, metal | - |
| parasol | table | ground | 1.90 x 2.40 x 1.90 | fabric, metal | - |
| menu_aframe | menu | ground | 0.60 x 0.95 x 0.55 | paint | - |
| menu_wall | menu | wall | 0.55 x 0.75 x 0.05 | paint | - |
| display_stand | display | ground | 1.20 x 0.95 x 0.70 | paint, accent | x 0.7..1.6 |
| display_rack | display | ground | 0.90 x 1.40 x 0.45 | metal, accent | - |
| sign_fascia | sign | wall | 2.40 x 0.45 x 0.08 | paint, accent | x 0.6..2.5 |
| sign_blade | sign | wall | 0.08 x 0.55 x 0.75 | paint, accent | - |
| sign_plaque | sign | wall | 0.60 x 0.40 x 0.03 | metal, paint | - |
| canopy_glass | canopy | overhead | 2.40 x 0.50 x 1.10 | metal | x 0.7..2 |
| canopy_slab | canopy | overhead | 2.40 x 0.30 x 1.20 | paint, accent | x 0.7..2.5 |
| vent_wall | vent | wall | 0.50 x 0.40 x 0.10 | metal | - |
| vent_roof | vent | roof | 0.60 x 0.55 x 0.60 | metal | - |
| ac_unit | vent | wall | 0.85 x 0.62 x 0.34 | paint | - |
| meter_box | service | wall | 0.45 x 0.65 x 0.18 | metal, accent | - |
| downpipe | service | wall | 0.16 x 3.00 x 0.14 (origin at the bottom) | metal | y 0.4..5 |
| bins | service | ground | 1.30 x 1.10 x 0.70 | paint, accent | - |
| pallet_stack | service | ground | 1.20 x 0.75 x 0.80 | paint | - |
| drum | service | ground | 0.60 x 0.90 x 0.60 | paint | - |

Wall and shutter items: y of the origin is the middle of the item's height, except `shutter` and
`downpipe` (bottom) and `hanging_basket` (the hook, everything hangs below). `info.box` says exactly.

## Tint slots
Slot names: `paint`, `metal`, `accent`, `pot`, `bloom`, `fabric`. A collection has one colour for
every name, so a set matches. Colours are `Color` values; store them as the player's choice.

## API (static)
```gdscript
Decor.ids(family := &"", collection := &"") -> Array[StringName]
Decor.has(id) -> bool
Decor.info(id) -> Dictionary
  # copy, {} if unknown: {id, label, family, mount, size: Vector3, box: AABB (local, scale 1),
  #  footprint: Rect2 (x, z), slots: [{id, label, color}], scale_x: Vector2, scale_y: Vector2,
  #  walk_clear: float (free floor wanted in front, m), collections: [ids], ends: [25, 80]}
Decor.box(id, scale := Vector3.ONE, text := "") -> AABB      # for placement and overlap tests
Decor.mesh(id, level := 0, text := "") -> ArrayMesh          # one surface; null if unknown
Decor.material(id, colours := {}) -> ShaderMaterial          # {slot_id: Color}; unknown keys ignored
  # cached per colour set: one MultiMesh per (id, level, text, material); use as material_override
Decor.level_for(distance_m) -> int                           # 0, 1, or -1 = hide
```
`text` is only for `house_number` ("12", "7b"; digits, A, B, C, -; at most 4 characters).
Scale only along the axes of `stretch`; outside the range is your choice to clamp.

## Batches, prices, versions (revision 2, in the code now; answers BM9.1 section 4)
```gdscript
Decor.instanced_material() -> ShaderMaterial   # one for every item and level, same shader as material()
Decor.tints(id, colours := {}) -> Array[Color]  # always 2; [0] = info.slots[0], [1] = info.slots[1] or white
# MultiMesh: use_colors = true AND use_custom_data = true, set both on every instance:
mm.set_instance_color(i, tints[0]) ; mm.set_instance_custom_data(i, tints[1])   # plain sRGB Colors
```
Same look as `material(id, colours)` in a MeshInstance3D. Meshes no longer carry `ARRAY_COLOR` (fixed
colours are in CUSTOM0), so the instance colour tints only the slot regions. No sRGB conversion by you.

`info(id)` also has `cents: int`, `gen: int` (1), `sets` (= `collections`, the family tags), `stands`
(`ground`, `wall`, `roof`; sill, shutter and overhead count as wall) and `tris` (level 0). Roles stay yours.
Origins differ from BM9.4 section 10 for `ground` and `roof` items: the origin is the footprint CENTRE
(as published above, B already builds on it); the back edge is at `z = info.box.position.z`.

## Collections and arrangements
`cottage` (homes), `apartment`, `shop`, `cafe`, `office`, `industrial`.
```gdscript
Decor.collections() -> Array[StringName]
Decor.collection(id) -> Dictionary    # {id, label, items: [ids], colours: {slot: Color}}
Decor.arrange(collection, facade) -> Array[Dictionary]
  # facade: {width: float, height: float, door: Rect2 (x from left, y from ground; size 0 = none),
  #          windows: Array[Rect2]}
  # row: {id, position: Vector3 (x from left, y from ground, z out of the wall), scale: Vector3,
  #       text: String, slot: StringName (stable name such as "pot_left", for stable detail ids)}
Decor.keep_clear(facade) -> AABB      # the walk to the door; arrange() never enters it
```
`arrange` is a deterministic example set (small facade: fewer items). B may place items any other
way. Placement example:
```gdscript
var mi := MeshInstance3D.new()
mi.mesh = Decor.mesh(&"pot_round")
mi.material_override = Decor.material(&"pot_round", Decor.collection(&"cottage").colours)
mi.position = facade_origin + Vector3(1.2, 0.0, 0.3)
```

## For H
Browser rows: `ids("", collection)` with `info.label`; families are the groups
(pot, planter, shutter, light, mailbox, number, seating, table, menu, display, sign, canopy, vent,
service). Swatch colours: `info.slots[i].color`. Preview: the mesh with its material.

## Missing asset
`mesh()` returns null and `info()` returns {} for an unknown id: keep the stored row, draw nothing.

## Contract requests
None.

## Measured (implemented 2026-12-24; level 0 / level 1 triangles)
| id | size m | tris near / far | cents |
|---|---|---|---|
| pot_round | 0.42 x 0.60 x 0.42 | 327 / 48 | 3500 |
| pot_tall | 0.40 x 1.05 x 0.40 | 319 / 96 | 5500 |
| pot_cluster | 0.85 x 0.60 x 0.45 | 569 / 136 | 8000 |
| planter_box | 1.00 x 0.65 x 0.35 | 495 / 108 | 7500 |
| planter_trough | 1.40 x 0.80 x 0.45 | 584 / 132 | 16000 |
| window_box | 1.00 x 0.40 x 0.24 | 528 / 132 | 6000 |
| hanging_basket | 0.42 x 0.70 x 0.50 | 340 / 81 | 4500 |
| shutter_louvre | 0.45 x 1.20 x 0.05 | 204 / 72 | 9000 |
| shutter_board | 0.45 x 1.20 x 0.05 | 84 / 84 | 8000 |
| light_lantern | 0.22 x 0.42 x 0.26 | 152 / 64 | 8500 |
| light_globe | 0.22 x 0.34 x 0.28 | 160 / 64 | 7000 |
| light_gooseneck | 0.34 x 0.36 x 0.58 | 120 / 96 | 9500 |
| light_bollard | 0.18 x 0.85 x 0.18 | 132 / 88 | 12000 |
| mailbox_post | 0.28 x 1.22 x 0.46 | 120 / 104 | 9000 |
| mailbox_wall | 0.38 x 0.44 x 0.14 | 48 / 48 | 6500 |
| mailbox_bank | 1.00 x 0.70 x 0.16 | 300 / 60 | 30000 |
| house_number | 0.34 x 0.20 x 0.03 | 96 / 96 | 2500 |
| bench | 1.40 x 0.86 x 0.55 | 180 / 72 | 18000 |
| chair_bistro | 0.44 x 0.88 x 0.48 | 216 / 92 | 7000 |
| chair_slat | 0.46 x 0.86 x 0.50 | 144 / 144 | 6500 |
| table_round | 0.70 x 0.75 x 0.70 | 116 / 64 | 11000 |
| table_square | 0.70 x 0.75 x 0.70 | 120 / 120 | 12000 |
| parasol | 1.90 x 2.40 x 1.90 | 124 / 76 | 14000 |
| menu_aframe | 0.60 x 0.95 x 0.55 | 432 / 120 | 6000 |
| menu_wall | 0.55 x 0.75 x 0.05 | 216 / 60 | 5000 |
| display_stand | 1.20 x 0.95 x 0.70 | 432 / 108 | 20000 |
| display_rack | 0.90 x 1.40 x 0.45 | 228 / 120 | 16000 |
| sign_fascia | 2.40 x 0.45 x 0.08 | 96 / 96 | 25000 |
| sign_blade | 0.08 x 0.55 x 0.75 | 188 / 124 | 15000 |
| sign_plaque | 0.60 x 0.40 x 0.03 | 96 / 96 | 7000 |
| canopy_glass | 2.40 x 0.50 x 1.10 | 180 / 60 | 90000 |
| canopy_slab | 2.40 x 0.30 x 1.20 | 96 / 96 | 120000 |
| vent_wall | 0.50 x 0.40 x 0.10 | 144 / 108 | 6000 |
| vent_roof | 0.60 x 0.55 x 0.60 | 148 / 88 | 14000 |
| ac_unit | 0.85 x 0.62 x 0.34 | 204 / 72 | 45000 |
| meter_box | 0.45 x 0.65 x 0.18 | 96 / 72 | 8000 |
| downpipe | 0.16 x 3.00 x 0.14 | 88 / 80 | 4000 |
| bins | 1.30 x 1.10 x 0.70 | 224 / 72 | 9000 |
| pallet_stack | 1.20 x 0.75 x 0.80 | 420 / 60 | 3000 |
| drum | 0.60 x 0.90 x 0.60 | 224 / 112 | 4000 |

Added after first publication: ground items taller than a sill stand out from the wall in `arrange`.
