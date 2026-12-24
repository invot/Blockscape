# BM7.1 interface (lane B): decks, porches, balconies

Status: published before implementation, revision 1. Names and shapes below are what I build. Rows and hosts are BM7.4's
(`AttachmentRules`, CR-102), finishes BM7.2's. The HUD uses only `BlockSession`: `request_action`, `preview_action`, `get_snapshot`, `gesture`.

## 1. Tool and presets
`request_action(&"set_attachment_tool", {"preset": &"porch_covered"})` arms tool `&"attach"`: drag a footprint (beside a wall it snaps to it, round a
corner it wraps, away from the building it stands free), or click a wall, roof or the ground for the default size. After a drop the new one is
selected and the tool is `select` again (`repeat` keeps it armed). `set_tool` with `attach` arms the last preset. Esc or right-click leaves.

| type | presets (label) |
|---|---|
| `deck` | `deck_patio` Patio, `deck_raised` Raised deck, `deck_stepped` Stepped deck, `deck_upper` Upper deck, `deck_roof` Rooftop deck |
| `porch` | `porch_open` Open porch, `porch_covered` Covered porch, `porch_screened` Screened porch, `porch_wrap` Wraparound porch |
| `balcony` | `balcony_plain` Projecting, `balcony_recessed` Recessed, `balcony_corner` Corner, `balcony_wide` Continuous, `balcony_posts` Supported, `balcony_juliet` Juliet |

`preview_action(&"add_attachment", ..)`, `clear_preview()` work for hover cards.

## 2. Actions (each true action is one undo step; false = nothing changed, reason through `message_posted`)
| action | payload |
|---|---|
| `add_attachment` | `{preset}`: without a drag, on the selected wall (surface), else the best wall of the selected part |
| `select_attachment` | `{value: id}`, 0 = none. Selecting a part drops it and the other way round |
| `set_attachment` | `{key, value}` or `{values: {key: value}}`; optional `id` (default: selected). Keys of section 3. Inside `begin_stroke`/`end_stroke` a slider is one step |
| `set_attachment_preset` | `{value: preset}`: same type, keeps place and finishes |
| `set_attachment_finish` | `{slot, value: key}` or `{finishes: {slot: key}}`; `""` = back to automatic; optional `id` or `ids: [..]` (Apply to All Matching, Copy Finish) |
| `reset_attachment` | `{}` all finishes automatic, or `{what: "all"}` finishes and choices back to the preset |
| `remove_attachment` | `{id}` optional. Delete key does it too |
| `move_attachment` | `{along, out}` metres; `{rehost: true}` = put a lost one on the best wall ("Move") |

`preview_action` takes `set_attachment`, `set_attachment_preset`, `set_attachment_finish` as well.

## 3. Snapshot
- `attachment_presets`: `[{id, type, label, hint}]`
- `attachment_tool`: preset id armed last, `tool == &"attach"` while drawing
- `attachments`: `[{id, type, preset, label, selected, status: ok|moved|lost|blocked, issues}]`
- `attachment`: `{}` or the selected one:
```
{id, type, preset, label, status, cost_cents, area_m2, lift_m, rise_m (floor above ground),
 properties: [{id, label, group, kind: slider|stepper|toggle|select, unit, min, max, step, value, default, enabled, why,
               options: [{id, label}]}],
 slots: [{id, label, value (key drawn now), chosen: bool, default, used: bool, choices: [key]}],
 matching: [ids of the same type],
 issues: [{code, severity, reason, remedy, target}]}
```
`slots` ids are BM7.2's components (`floor underside trim post bracket skirt infill rail stair roof`) and only those the type has; `used` is false when nothing
of it is drawn now (no posts). `enabled: false` comes with the reason in `why`. Groups in order: `size`, `cover`, `posts`, `rails`, `access`.

Property ids. size: `width_m depth_m lift_m full_width wrap_start_m wrap_end_m levels`; cover: `cover` (none, roof, flat, pergola, awning) `column_height screen` (none, insect, privacy);
posts: `columns` (auto, corners, evenly, none) `column_spacing post_style brackets bracket_style skirt`; rails: `rail_sides` (outer_and_sides, outer, none) `rail_infill rail_height`;
access: `connection` (auto, stair, ramp, none) `connection_side` (auto, front, start, end) `connection_at connection_width door` (auto, none).
Everything but size is in `params` of the row.

## 4. Handles and gesture
Selected attachment: dots `side` (depth, width, wrap ends), `lift` (height of the floor), `access` (steps along the edge), `move`. `gesture` as before with
`kind` `&"attach"` (drawing), `&"attach_size"`, `&"attach_move"`, `&"attach_lift"`, `&"attach_access"`; `size` Vector2(width, depth), `lift_m`, `ok`, `reason`, `cost_cents`, `cost_delta_cents`.
Shift = 0.25 m steps, Esc and right-click take it back.

## 5. Behaviour others rely on
- A door that leads onto a platform keeps its row; the family's own porch, hood and steps in front of it are not drawn. The way down starts in front of that door, uses
  the `steps` or `ramp` of its link, and a path may end at the platform's edge or steps.
- `door: auto`: a platform without a door gets a garden door on an automatic bay, drawn only (never stored). A bay the player chose is left; then it is an issue `no_door`.
- Rails open at steps, stairs and between touching platforms of equal height. Posts end in the ground (`attachment_ground`).
- Issue codes: `attachment_lost`, `attachment_fit` (BM7.4), `support_required`, `impossible_span`, `no_door`, `door_step`, `no_way_down`, `blocked_access`, `needs_flat_roof`, `ground_above`, `no_room`.

## 6. Code (B)
`systems/building_editor/build_mode/bm7_1_b/`: `Platforms.gd` (rows, presets, properties), `PlatformLayout.gd` (solver on top of `DetailsSolver`), `PlatformMesher.gd`,
`PlatformEdits.gd` (session), `PlatformHandles.gd`, `PlatformSite.gd` (ground, lot).
For C: `PlatformSite.outlines(blueprint, xform) -> {id: world PackedVector2Array}`, `PlatformSite.settled(blueprint, xform) -> BuildingBlueprint` (ground sampled there), `PlatformSite.lot_issues(blueprint, xform, lot)`.

## 6. Revision 2 (additions; no name changed)
- Property `bracket_style` (knee, curve, scroll), group `posts`.
- `gesture` of a platform has no `floors`, `floors_delta` or `offset`; `delta` (width, depth against the standing size) only while one is resized.
- A `move` drag may carry a porch or balcony to another wall; pulling a side past a corner wraps it round.
- Remove, resize and preset change of a recessed balcony also fill in, reshape or cut its recess.
- Lot fit: `LiveLotQuote.compute()` and `BuildingPlacer.gate_footprint(..., {"stands_at": Transform3D})` report blocking `attachment_fit` and every blocking platform issue; `target` is the attachment id as a StringName, `attachment` the number.
- `LiveLotQuote.compute()` returns `settled_blueprint`: the design with posts and steps on the ground of that place. That is what is priced and what `ApplyLotEditCommand` builds.
- `BlockBuilder`: dragging with tool `attach` draws, a click takes the usual size.
- Slot `choices` for posts, balusters and upright boarding are `bx_board_...:turn` (standing boards).
- While a platform is drawn or dragged past the lot line, `gesture.reason` says how far.
- `BlockPlan.hung_over(cell, dir, from, to)`: a deck or balcony hangs over that stretch of wall; the house then leaves out its own hood or porch there.

## 7. Revision 3 (repair round 1)
- `PlatformSite.ways(blueprint, xform) -> [{id, level, floors, rails, doors, access, gaps}]` in world metres; `PlatformWays.floor_at(blueprint, xform, point)` = height one stands at, NAN beside it.
- `PlatformSite.graded(blueprint, xform, around) -> {blueprint, cents, issues}`: the design on its levelled ground. `settled()` keeps its name and result.
- `LiveLotQuote.compute()`: levelling is inside "Site grading"; `platform_cents` is that share. New blocking issue `ground_cut` (`target` = the attachment), also in the snapshot's `issues`.
- `blocks["attachment_cut"]` = `{resolution, rect, before, after}`: heights of the ground before and after. Only on standing buildings; library designs never have it. `attachment_ground.bank` = old lawn behind the stone edge. Treat both as opaque.
- `BlockPlan.grade` (never saved): the cut of an open draft, for the preview.
- Rooftop deck: `access.kind` stays `hatch`; it now has `house` (Rect2) and, when the stair head stands beside the deck, `beside`, `from`, `to` (the gap in the rail).
- `BuildingMaterials.LAWN` is not a finish to offer.
