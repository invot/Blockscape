# BM2.1 interface: seeds, versions and saved choices (CR-093)

Status: settled. Rules are code in `core/build_mode/bm2_1_c/BuildDetail.gd` (class `BuildDetail`, static, no state). BM2.2 stores and applies them in `BlockPlan`.

## 1. Optional keys in `BuildingBlueprint.blocks`
`version` stays 1. A plan that never needed a key does not write it.

| Key | Type | Absent means | Write when |
|---|---|---|---|
| `gen` | int | 0: the Wave 1 rules | not 0 |
| `next_id` | int | highest part id + 1 | larger than that |
| `overrides` | Array of rows | none | not empty |
| `family` (plan and mass) | String, BM2.3 style id | the old `style` look | set |
| any other key (plan, mass, row) | any plain data | | always: keep it and write it back |

**Main test:** for every plan stored before this wave, `BlockPlan.from_dict(d).to_dict() == d`.

## 2. Generation rules (`gen`)
1. **0** is frozen: `face_hash` on cell indices, and none of the new architecture (foundation, sills, surrounds, drainage, lights). Old buildings, drafts and My designs keep their look and price.
2. **1** (`RULES_LATEST`) is what new plans get: `new_building()` and stock templates B chooses to upgrade. Automatic details use `roll()`.
3. **Loading, resizing, undo, thumbnails and Apply never change `gen`.** Only the player's Shuffle or choice of a style family raises it to the latest, in the same undo step.
4. A higher `gen` than this build knows is drawn as the latest and written back unchanged. Use `BuildDetail.rules_for(stored)`.
5. Any later change of what an existing roll draws needs `gen` 2. A new decision with its own `salt` needs it too if it shows on existing `gen` 1 buildings. Inside this wave `gen` 1 may still change.

## 3. Seed
- `seed` is chosen once, when a design is created. Shuffle is the only other writer. Copying, placing or saving keeps it.
- `BuildDetail.roll(seed, sid, face, storey, slot, salt) -> int`, with `slot = BuildDetail.slot_at(bay centre in metres from the start of the part's face)` and `storey` counted from the part's base. For a roof, `face` 4, `slot` from X; put a Z slot in `storey`.
- Generating is a pure function of the plan: no `randi()`, no `Ids.next()`, no time, no instance or design id, no dictionary order. The same holds for thumbnails, trials, snapshots and undo.

## 4. An `overrides` row
```gdscript
{"sid": 1, "face": 0, "storey": 1, "from": "end", "at_m": 1.25,
 "field": "detail", "value": "tall", "state": "custom"}
```
| Key | Values |
|---|---|
| `sid` | part id; 0 = whole building |
| `face` | 0 to 3 as `BlockPlan.DIRS`, 4 roof, -1 the whole part (then `storey` 0, `at_m` 0) |
| `storey` | from the part's own base, so it moves with the part |
| `from`, `at_m` | from `BuildDetail.anchor(length, centre)`. "start" is the lower X (faces 0, 2, 4) or lower Z (1, 3) |
| `across_m` | roof only: metres from the front edge |
| `field` | `"detail"` takes the ids in `BlockPlan.DETAILS`. B names the others in `BM2.2.interface.md` |
| `value` | plain data. Unknown ids are kept and drawn with a fallback |
| `state` | `"custom"`, `"locked"` or `"off"` (automatic detail removed; `value` ignored). Automatic = no row |

- **Finding the place:** `BuildDetail.bay_of(row, length, bays)`. -1, a storey that is gone, or a covered wall makes the row *dormant*: kept, not drawn, back when there is room again.
- **Two rows in one bay with the same field:** the one nearest the bay centre wins, then the later one. A new edit replaces the winning row.
- **Narrower beats wider:** place, then part, then building, then `family`, then automatic.
- **Shuffle** keeps every row. **Match selection / Apply to all** may replace `custom`, never `locked`. **Restore automatic** removes rows, `locked` only when the player selected that very detail.
- **Unusable rows** (`BuildDetail.is_usable` false) stay in the array untouched.

## 5. Part ids
`BuildDetail.next_part_id(stored, used)`. A deleted id is not given out again; keep `next_id` in memory after a removal. Removing a part removes its rows in the same step. A copy gets a new id and copies of the rows. Undo restores the whole plan, `next_id` included.

## 6. Old hand-set faces (`"dir:level:bay"`)
Readable for good, drawn below `overrides`, and **not converted on load**: that would change `to_dict()` and turn every stored draft stale. The first edit that changes a part's shape or details converts that part's faces to rows, against the grid from before the edit, in the same undo step, and empties its `faces`. No double writing: an older build then shows automatic windows there.

## 7. BM2.2 must test
- `WAVE1_PLAN` in `tests/test_bm2_1_c.gd` round-trips and draws as before;
- a locked window through resize from both ends, a neighbour added, a base change, 6 to 3 to 6 floors, undo, reload.
