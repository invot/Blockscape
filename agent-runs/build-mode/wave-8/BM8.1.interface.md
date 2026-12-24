# BM8.1 interface (lane B): trellises and growth surfaces

Status: **revision 3, implemented**. BM8.5's interface is followed as it stands; where this file differs, BM8.5 wins.

**Changed in revision 3** (as built)
- Everything below exists: `plan.surfaces()`, `plan.trellises()`, `plan.plants()`, `GrowthSurfaces.rows()`, all session names of BM8.5 section 6, `climber_cents`. The city draws the plants of standing buildings from `BuildingRegistry`, hidden while the builder shows the building.
- A wall trellis stands 13 cm off the wall. Openings are cut out of its lattice, so there is no `trellis_window` issue. Issue codes: `attachment_lost`, `attachment_fit`, `no_room`, `blocked_access`. A NEW trellis without a place is refused with the reason; only one that lost its host later stays as `lost`.
- Property groups are `size` and `rails`; finishes are the `cl_*` keys only. Posts have four panels, `u` 0..0.64 round the post.
- A click on a wall narrows the trellis to the free stretch between two openings.
- `gesture` for a trellis: `size` is width x HEIGHT (for floors it stays width x depth), kind `attach*`. BM8.4: the readout calls it "Depth"; `attachment.type == "trellis"` tells them apart.
- `gesture.kind` `climber`: ok, reason, host_label, cost_cents (of the plant, only when ok). `prune`: ok, host_label.
- A click picks a plant; a second click on it picks what is behind.

**Changed in revision 2**
- Surfaces are always right-handed: `u` runs **left to right as seen from in front**, `along x up = out`, `Basis(along, up, out)` can be used for instances as it is. `u = 0` is a fixed end of the wall (its right or left end by CR-093 does not matter to you: use `ClimberRules.host_on(surface, u)` and `locate()`, never `AttachmentRules.wall_host`).
- Every row also has `panels: [{rect, frame}]` (BM8.2, BM8.5), `holes: Array[PackedVector2Array]` (= the points of `clear`) and `edges: Array[PackedVector2Array]` (= `supports` in twos), so a row can be passed to `ClimberGrowth.grow()` directly.
- Session names for plants are those of BM8.5 section 6. Lattice finishes are BM8.3's `cl_*` keys, slots `post` (frame, posts) and `infill` (laths).

## 1. A trellis is an attachment (CR-102), type `trellis`
Same row, same id counter, same `BlockSession` actions as decks: `add_attachment {preset}`, `set_attachment_tool`, `select_attachment`, `set_attachment`, `set_attachment_preset`,
`set_attachment_finish`, `reset_attachment`, `remove_attachment`, `move_attachment` (`{rehost: true}` for a lost one). Snapshot keys are the same: `attachment_presets`, `attachments`, `attachment`
(`type == "trellis"`), so a panel that lists properties and slots shows it without new code. Price is part of `attachment_cents`. Undo, Apply, copy, mirror as for decks.

| preset | label | host |
|---|---|---|
| `trellis_wall` | Wall trellis | wall, 13 cm off it; also the free side of a deck, porch or balcony, between its floor and its cover |
| `trellis_fan` | Fan trellis | wall, pattern `fan` |
| `trellis_free` | Garden trellis | open ground, on two or more posts |
| `trellis_arch` | Arched trellis | open ground, round top |

Host kinds: `wall` (part or cut-out), `ground`, `attachment` (deck, porch, balcony, pergola: `sid`, `face` as there). Where BM8.5 allows a fence host, that too.

Properties: size `width_m` 0.4-8, `height_m` 0.6-6, `lift_m` (gap under it) 0-3, `turn_deg` (only on the ground); lattice `pattern` (`grid`, `diagonal`, `fan`, `ladder`), `spacing_m` 0.10-0.50, `top` (`straight`, `arch`).
Slots: `post` (frame and posts), `infill` (slats). Finishes: `cl_*` of BM8.3. Issue codes: see revision 3.

## 2. Growth surfaces
`class_name GrowthSurfaces` (`systems/building_editor/build_mode/bm8_1_b/GrowthSurfaces.gd`), pure and deterministic:
```gdscript
of_plan(plan: BlockPlan) -> Array[Dictionary]                                   # open draft, plan metres
rows(blueprint: BuildingBlueprint, transform: Transform3D) -> Array[Dictionary]  # standing building, world metres (same call shape as PlatformWays.rows)
find(rows, key: String) -> Dictionary                                            # {} when the host is gone
at(surface, uv: Vector2, off := 0.0) -> Vector3                                  # uv to a point, `off` metres in front of it
uv_of(surface, point: Vector3) -> Vector2
is_clear(surface, uv: Vector2, radius := 0.0) -> bool                            # inside the outline and outside every keep-out
nearest(rows, point: Vector3, reach: float) -> Dictionary                        # {key, uv, distance} for a brush or a click
```
Preview and Apply give the same rows: both are worked out from the same block plan, only the transform differs.

One row:
```
{key: "wall:1:0" | "trellis:7" | "post:4:2" | "cover:4",        stable: part, face or attachment id, never an index into a mesh
 kind: &"wall" | &"trellis" | &"post" | &"cover",
 host: {kind, sid, face?, n?},                                  what to store; `key` is host as text
 label: "Front wall",
 origin: Vector3, along: Vector3, up: Vector3, out: Vector3,    uv (0,0) is `origin`; u runs along (left to right from in front), v up
 size: Vector2,                                                 metres of u and v
 outline: PackedVector2Array,                                   uv, what can carry a plant
 clear: [{kind: &"door"|&"window"|&"covered"|&"floor", points: PackedVector2Array}],   uv, keep out (margins included: door 0.15, window 0.08)
 supports: PackedVector2Array,                                  uv pairs a0,b0,a1,b1..: bars a twiner or climber follows; empty on a wall
 cling: bool,                                                   true = bare wall, only for plants that hold on by themselves
 thickness: float,                                              grow round it: slats lie from 0 to -thickness behind the surface
 foot: PackedVector2Array,                                      uv polyline of the ground or floor below it, for the root
 next: [{key, from: Vector2, to: Vector2}],                     uv edge where growth may go on to another surface (trellis top to pergola)
 stamp: int}                                                    changes exactly when outline, clear, supports, size or foot change; not when only the transform does
```
- **Walls:** one surface for each side of a part, all its storeys: `u` from its left end as seen from in front, `v` from the part's own lowest floor. Stretches where another part or a cut-out stands are in `clear` as `covered`; so is the band where a deck meets the wall (`floor`).
- Doors and windows move with details, links and platforms. Never store `clear`; ask again when `stamp` differs.
- A lost trellis or a gone wall gives no row. Its attachment stays in the plan with status `lost`; keep the plant and report it. Undo brings the same `key` and the same `stamp` back.

## 3. Example
House 8 x 6 m, porch id 4 with a pergola, trellis id 7 on the porch's front edge, 1.8 m wide, 2.2 m high:
```
{key: "trellis:7", kind: &"trellis", host: {kind: "attachment", sid: 7}, size: (1.8, 2.2), cling: false, clear: [],
 supports: [(0.02,0),(0.02,2.2), (0.32,0),(0.32,2.2), ... (0,0.02),(1.8,0.02), ...], foot: [(0,0),(1.8,0)], next: [{key: "cover:4", from: (0,2.2), to: (1.8,2.2)}]}
```

## 4. Requests and questions
- BM8.3: I draw slats and posts as boxes with your material keys, so I need keys (and `turn` for standing boards), no meshes. If you publish decorative lattice textures, name them and I use them for `fan`.
- BM8.2: tell me here or in your progress file if a field is missing.
