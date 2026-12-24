# BM9.1 interface (lane B): generated, locked and detached details

Status: **revision 4**, landed and tested on `BlockSession` (not only planned). States, rows, words and prices are BM9.4's (revision 3).
The HUD (BM9.3) uses only `BlockSession`: `request_action`, `preview_action`, `clear_preview`, `affected`, `get_snapshot`. Items: BM9.2's library.

**Changed from revision 2:** `affected()` returns a dictionary; `choose` takes `scope: matching` and `values`; `can.replace` is always there; extra roles; switching off = density 0; `issues` in rows.

## 1. Actions (true = one undo step; false = nothing changed, the reason through `message_posted`)
`id` is optional everywhere: default is the selected detail. It takes a slot key (text, while automatic) or a number (once it has a row).
| action | payload |
|---|---|
| `select_detail` | `{value: id}`; `0` or `""` = none. No undo step |
| `set_detail_rules` | `{key: "density"/"set", value}` or `{values}`; `{on: bool}`. Off = density 0, the rules stay. Works on old buildings. Slider: `begin_stroke`/`end_stroke` |
| `shuffle_details` | `{}` rolls only the details (`shuffle` rolls them with the rest) |
| `set_detail` | `{key, value}` or `{values}`; keys `item`, `turn_deg`, `text`, `finish:<slot>` (`""` = automatic) = customize; keys `along_m`, `up_m`, `off_m` = move |
| `set_details` | `{ids: [..], values}`: the same for many, one step; locked and removed ones are left alone |
| `lock_detail` / `unlock_detail` / `detach_detail` | `{}` |
| `duplicate_detail` | `{}`; beside it, the copy is selected (`duplicate_mass` does it too while a detail is selected) |
| `remove_detail` | `{}`; `remove_mass` (Delete) does it too while a detail is selected |
| `restore_detail` | `{}`, or `{scope: "building"}` = every `custom` and `off` |
| `move_detail` | `{along, up, off}` metres (along + = right as seen from in front), or `{rehost: true}` for a lost one |
| `rotate_detail` | `{by_deg}`, default 45 |
| `set_detail_tool` | `{item}`: tool `&"detail"`, a click places it. A refused place says why. Esc leaves |
| `add_detail` | `{item, finishes?}` without pointing: on the selected wall bay, else beside the front door |

`preview_action` takes `set_detail_rules`, `set_detail`, `set_details`, `add_detail`, `restore_detail` and, as before, `choose`.

### For BM9.3: `choose`
- `{field, value, scope: &"matching", like: id}`: every section and hand-set bay that shows `like` now gets `value`; locked ones stay; false when nothing changes; one step.
- `{values: {field: id, ..}, scope}`: several fields, one preview, one step. False only when none of them changed anything.
- `affected(action, payload) -> {count: int, labels: Array[String], ids: Array}`: pure. For `choose` in every scope and with `values` (`ids` is empty) and for every detail action
  (`ids` = the details that would change). Labels: "Section 2", "Front wall, floor 1", "Planter box, front wall, floor 1". `count` 0 = the action would be refused or do nothing.

## 2. Snapshot
- `detail_rules`: `{on, density, set ("" = automatic), automatic: set id in use then, sets: [{id, label}], counts: {auto, custom, locked, off, detached, placed}}`
- `details`: `[{id, item, label, family, state, status, host_label, selected, reason, issues}]`; `state` "auto" or BM9.4's; `off` ones are in it, so that a list can offer Restore.
  `status`: `ok`, `moved` (stepped aside), `dormant` (its window or door is not there now, comes back with it), `lost` (own place gone: offer `move_detail {rehost}`; `issues` has BM9.4's issue), `missing` (item no longer exists: offer another item)
- `detail`: `{}` or the selected one: the same keys, and
```
{cost_cents,
 can: {lock, unlock, detach, duplicate, restore, remove, move, rotate, replace},   "" = offered, else why not
 items: [{id, label, family, cents}],     what fits this place, for choosing without rolling
 properties: [{id, label, kind: slider|text, unit, min, max, step, value, default}],   ids: along_m, off_m, up_m, turn_deg, text
 slots: [{id, label, value: finish, color: Color, chosen: bool}],
 matching: [ids of the same item in this building]}
```
- `detail_items`: `[{id, label, family, stands, cents, sets}]`, everything that can be placed; `detail_tool`: item armed last. `tool == &"detail"` while placing.

A click in the view (tool `select`) picks a detail before the wall behind it, a second click takes what is behind. A drag moves it. Gestures: `detail` while placing, `detail_move` while dragging, with `{held, ok, reason, at, host_label, cost_cents (placing only)}`. R turns, Delete removes, Esc leaves.

## 3. Rules others rely on
- Nothing stands in a doorway, on steps, ramps or the way to them, in another part or in a trellis. An automatic detail without room is left out; the player's own steps aside up to 1 m (`moved`, on a deck or roof only inwards), else it is `lost`.
- Plants grow round the player's details (`clear` of kind `detail`). Generated ones give way: none over a root, on a trellis or in leaves.
- `BlockPlan.details() -> [{id, item, state, status, slot, row, parts: [Transform3D], finishes, colours, text, box, ..}]`, plan metres, pure, cached with the plan.
- Shutters are one detail with two leaves. They cannot be detached (`can.detach` says why).
- Extra keys in rows: `opening` (the window that a kept window box or shutter holds through Shuffle), `size` `[x, y]` (stretch of a detached or copied one).
- Extra roles besides BM9.4's list: `chair`, `pot` (balcony), `yard`, `roof_vent`. `number`, `mailbox`, `menu_board` are `on: "door"`; `vent`, `service` `on: "part"`.
- Drawing: batches for each item and map chunk across buildings.

## 4. Where it stands (revision 4)
- A saved plan knows nothing of its place. `BlockPlan.look_round(Surroundings)` tells it; then `details()` keeps generated items inside the lot and off paths, streets and garden plants. Never saved; copied by `duplicate_plan()`.
- What really stands at a building in the city: service `building_details`, `get_details(building_id)`, the same entries as `details()`, in plan metres. `BlockPlan.from_dict(..).details()` is the design on open land.
- `BlockPlan.own_details()`: only the player's, without working out the rest.
- The player's items are never moved for a lot line or a path. `entry["problem"]` = `{code, reason, remedy}` or `{}`, codes `detail_past_lot`, `detail_on_path`; the HUD row has it in `reason` and `issues`.
- `PlatformSite.lot_issues()` also returns `detail_past_lot` (blocking, `detail` = its number), so quotes, placing and relocating refuse it.
- Row key `spot`: which place of its slot a customised or locked item held.
- Service `lot_gardens`: `get_plants(area) -> PackedVector3Array` (x, z, radius), signal `garden_changed(areas: Array[Rect2])`.
