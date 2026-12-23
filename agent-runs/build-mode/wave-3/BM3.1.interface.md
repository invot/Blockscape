# BM3.1 interface: what the builder publishes for Wave 3

Everything goes through `BlockSession` as before: read `get_snapshot()`, listen to `gesture_changed`, send `request_action()`.
New keys are additive; the Wave 1 and 2 keys do not change. Status: section 1 to 4 settled, section 5 (detached buildings) follows BM3.5 and BM3.4.

## 1. Snapshot, new keys
| Key | Value |
|---|---|
| `tool` | also `&"cut"` |
| `selection` | `Array[int]`, every part an action moves, copies, mirrors or removes. The first is `selected_id`. A grouped part brings its group |
| `grouped` | the selection is one group |
| `area` | `{x, z, w, d, height}` in metres of the selected part, or of the selected cut-out; `{}` without a selection |
| `cut` | the selected cut-out `{id, part, x, z, w, d, base, floors, roof}` in metres and storeys from the ground, or `{}` |
| `cuts` | number of cut-outs in the building |
| `overhang`, `overhang_min`, `overhang_max` | metres; `overhang` is `-1.0` when the part has no eaves to pull (level roof, round tower, old look) |
| `repeat` | the shape or cut tool stays armed after a drop |
| `cut_floors` | storeys a new cut takes, `0` = decide from where it starts |
| `place_as` | `&"extension"` or `&"accessory"`: what the shape tools make on the ground |
| `can` | `{action: reason}`; an empty reason means it can be done. Keys `group`, `ungroup`, `mirror`, `duplicate_mass`, `remove`, `add_accessory` |

## 2. Gesture, new keys (`session.gesture`, sent on every motion)
`kind` is one of `aim draw move resize raise pitch overhang cut` (the old ones keep their meaning; a corner drag is `resize`).
| Key | Value |
|---|---|
| `copy` | a move that leaves the original (Ctrl held) |
| `size`, `floors` | as before: the result, not the start |
| `delta` | `Vector2`, signed metres of width and depth against the start |
| `floors_delta` | signed storeys |
| `offset` | `Vector2`, how far a move has gone |
| `pitch`, `overhang` | the value reached, only in those two kinds |
| `cost_cents`, `cost_delta_cents` | shell price of the previewed design and its signed difference from the plan as it is |
| `guides` | `Array[Dictionary]` `{from: Vector2, to: Vector2}` in plan metres, the alignments the drag has caught |
A cancelled or finished gesture sends `{}`.

## 3. Actions
| Action | Payload | Does |
|---|---|---|
| `set_tool` | `value: &"cut"` | drag on a wall for a recess, on a roof for a courtyard or a setback |
| `set_area` | any of `w d x z` (metres), `floors` | exact size of the part or cut-out; width and depth keep the front left corner |
| `set_mass` | `key: "overhang"` or `"pitch"`, `value` | as the handles do; between `begin_stroke` and `end_stroke` it is one step |
| `set_cut` | any of `x z w d base floors roof` | the selected cut-out; `roof` is `terrace flat parapet` |
| `select_cut` | `value: id` (0 = none) | |
| `remove_mass` | | a selected cut-out is filled in again, otherwise the selection goes |
| `select_mass` | `value: id, add: bool` | `add` toggles it in the selection |
| `group`, `ungroup` | | |
| `mirror` | `axis: &"x" or &"z"`, `copy: bool` | flips the selection in place; with `copy` it makes a mirrored twin across the middle of the parts that are not selected, slid up to the wall it faces |
| `duplicate_mass` | `count: 1..8`, `dir: 0..3` | a row of aligned copies, touching each other |
| `move_by` | `x`, `z` metres | |
| `set_repeat` | `value: bool` | |
| `set_cut_floors` | `value: int` | |
| `set_place_as` | `value` | |
Each action is one undo step, or none when it is refused; a refusal sends `message_posted` with the reason.

## 4. Rules worth showing
- At least 1.0 m of building stays beside a cut-out, and a cut-out is at least 1.0 m each way.
- A cut-out belongs to its part: it moves, copies, mirrors and goes with it. An edge that lies on a wall follows that wall.
- A round tower cannot be cut.

## 5. Detached buildings
### 5a. `BuildingProperty` (published; `build_mode/bm3_1_b/BuildingProperty.gd`, global class)
```gdscript
BuildingProperty.quote(request) -> Dictionary          # LiveLotQuote keys, summed, plus parts
BuildingProperty.command(request) -> EditorCommand     # CommandStack.commit() it: one charge, one undo
BuildingProperty.demolish(registry, instance) -> EditorCommand   # main building: whole property; accessory: alone
BuildingProperty.copy_request(request, source) -> Dictionary     # request builds the new house; its garage follows
BuildingProperty.label_of(blueprint) -> String         # "garage", "shed", ... or "outbuilding"
```
- `request`: today's lot request, or `{"parts": [request, ...]}`, main building first. Extra part keys: `primary_id` (new accessory of a standing house), `label`, `remove: true`. A new part behind the first belongs to the first by itself. `registry`, `terrain`, `parcels`, `rules`, `roads`, `road_service`, `parcel_id`, `acknowledged`, `acknowledged_revision`, `expected_parcel_revision` may stand beside `parts`.
- A lone building goes through `LiveLotQuote` and `ApplyLotEditCommand` with the same numbers as before, so a caller can switch over without a special case.
- `quote["parts"]`: one row `{id, primary_id, label, remove, blueprint, transform, footprint, charge_cents, quote}` per building. `blueprint` is null for a move: use the standing one of `id`. Draw every row, not only `quote["transform"]` (that is the main building).
- Moving: ask for the main building only (`kind: relocate`, `transform`, `parcel_id`). Its accessories follow by themselves, in the quote and in the command.
- A garage asked onto another lot is refused: "The garage stays on its own lot. Move the main building to take it along."
- Issues carry `structure` (BM3.4). `is_noop` when nothing changes; unchanged parts are not touched, their revision stays.
- Used by `BuildingRoot` for `&"demolish"`. **BM3.2:** `_refresh` = `quote(request)`, `commit()` = `command(request)`; when copying a building use `copy_request()` first.

Registry: `get_primary(id)`, `get_accessories(id)`, `get_property(id)`; `BuildingInstance.primary_id`.
Also fixed: redo of two edits on one lot; undo of a move to another lot now puts `parcel_id` back too.

### 5b. In the builder (working)
Snapshot: `structures: Array[Dictionary]` `{key, name, active, role: &"primary" | &"accessory", ok, reason}` (main building first, always at least one row), `place_as` (`&"extension"` | `&"accessory"`), `can.add_accessory` (reason, empty = allowed; needs a lot).
Actions: `add_accessory {value: &"garage" | &"shed" | &"studio"}` (no value = garage), `select_structure {value: key}`, `remove_structure {value: key}`, `set_place_as {value}`.
- Adding and removing are one undo step each. Selecting is none. Everything else in the snapshot is about the active building.
- With `place_as = accessory` a shape tool on the ground makes a building of its own; on a roof it still stacks. Overlapping the house is refused with a reason.
- A click on another building of the lot selects it. A garage picked in the district opens the house's session with the garage active.
- `Build` and `Apply` run `BuildingProperty`: one price, one undo, unchanged buildings untouched.
- Drafts: `plan` is always the main building; `accessories` and `active` only exist when needed. Older drafts open as before.
- Fine-tuning a building of such a lot asks to apply or undo changes first.
- Closed courtyards go to BM3.4 as `holes`; a shed in one is accepted, a roofed-over yard is not (both tested).
