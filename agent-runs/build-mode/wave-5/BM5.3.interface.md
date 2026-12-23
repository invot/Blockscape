# BM5.3 interface: path finishes (materials, scale, masks, PathKit)

Status: **implemented** (second version; follows BM5.5 section 0 and BM5.1 section 4). Ids, offsets, cross profile, rank and price are `PathSurfaces`; I hold no copy.

## 1. Looks
`const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")`
- `finish(id)`: `material, tile_m, ragged, inner, out, thickness, cover{extra,feather,wear}` plus `label, offset, core, fringe` read from `PathSurfaces` (`core`/`fringe` describe exactly `cross_weight()`, so T's `read_row()` is right as it is). Unknown id draws as gravel.
- `grade_weight(id, lateral, half)` = `PathSurfaces.cross_weight`. `reach(id, half)`, `coverage(id, lateral, half, district_xz)`, `edge_noise(xz)`.
- `material(name)`: `dirt gravel brick concrete bed stone paver wood pebble`. `texture(name)`.

## 2. Maps for T's ground (dirt, gravel)
`assets/build-mode/paths/textures/{dirt,gravel}_{albedo,normal}.png`, colour final (no tint), tiles: **dirt 2.0 m, gravel 1.5 m**. `edge_mask.png` (R lumps, G grain), 2.0 m in district XZ.
Edge rule the shader and `coverage()` share: `inside = half - |lateral| + (R - 0.5) * ragged`; `cover = smoothstep(-out, inner, inside)`; a grain is drawn where `cover >= G * 0.9 + 0.05`. dirt `ragged 0.30, inner 0.16, out 0.20`; gravel `0.36, 0.20, 0.14`. Worn middle: dirt x1.14 centre to x0.82 shoulders, 75 % lawn colour in the outermost grain (gravel x1.03 / x0.90, 20 %).

## 3. PathKit
`PathKit.build(id, points, half_widths, seed := 0, options := {}) -> Node3D`, children `Surface`, `Edge`, `Supports`, `Scatter`.
`points`: PackedVector2Array (district XZ) or PackedVector3Array. Always pass `height` (the grade, `get_grade_at`) with 2D points.
All of BM5.1's options are in: `offsets`, `level_y`, `covered`, `tuck_start`, `tuck_end`, `edge`, plus `height`, `lift`, `sunk` (false = ground not dug), `deck_height`, `scatter`.
Flags, stepping stones and pebbles are anchored to district position: use one constant `seed` (0) for every row, or a split moves them. Boards, kerb rows and posts follow the row's own length.

## 4. Edges I draw (for BM5.5 to keep or remove)
| Surface | Drawn |
|---|---|
| dirt | `soft`; `clean` only drops my stray pebbles (T draws the ground: keep `clean` only if T honours it) |
| gravel, stepping | `soft` |
| flagstone | `soft`, `clean` |
| brick | `border` (soldier course), `clean` |
| concrete | `clean`, `border` (kerb row) |
| boardwalk | `clean`, `border` (toe boards) |

## 5. Cost of building (headless, 100 m, 1.6 m wide)
dirt/gravel 220 ms, flagstone 300 ms, brick 350 ms, others under 110 ms. Cache a row's node by its `revision`; do not rebuild all rows on every change.
