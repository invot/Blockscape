# BM9.4 interface: small details, their states and saving (CR-104)

Status: **settled**, revision 4 (origins in section 10; role `planter`; optional row key `text`; as built: `mirrored(row, sideways)` also turns the face; `offered()`, `on_wall()`, `alike` in `pick`; choosing something for a locked detail directly keeps the lock). Contract becomes v16 at the gate. Code follows at once: `core/build_mode/bm9_4_c/DetailRules.gd` (pure functions) and `FinishShelf.gd` (the player's palettes). The signatures below are fixed; build on them now.

"Detail" here = a small item on or beside a building: pot, planter, lamp, window box, shutter, mailbox, number, chair, table, menu board, sign, canopy, vent. Windows, doors and wall finishes stay what they are (`overrides`, CR-093).

## 1. What is saved (keys in `BuildingBlueprint.blocks`, each only when needed)
| Key | Content |
|---|---|
| `detail_rules` | `{gen: 1, density: 0..1, set: "", roll: 0}`. **Absent = this building has no generated details**: every older save, draft and My design looks and costs as before |
| `details` | the player's rows (section 3). Never an automatic detail |
| `detail_cents` | price of the rows, written by B's `compile()` |

- Automatic details are never saved. They follow from plan + rules + seed, each time the same.
- Loading, resizing, undo, Apply, thumbnails and Shuffle never add `detail_rules`. Only the player does (Details on, a density, a set). `new_building()` starts with `DetailRules.rules()`. So does a stock template opened in the builder; the stock files and city-grown buildings stay without.
- While `detail_rules` is there, B's older hard-drawn lamps, planters, flower boxes and shutters are not drawn on that building: the slots draw them, so each can be picked and removed. `lights` off = no automatic light. Without the key: as today.

## 2. A slot: where an automatic detail may be
`{role, on, sid, face, storey, from, at_m, n}`, from `DetailRules.slot(role, on, sid, face, storey, length_m, along_m, n)`.
| `on` | Follows | Found again by |
|---|---|---|
| `door` | the building's entrance, wherever it goes | role and `n` |
| `bay` | a window, shopfront or other bay | part, face, storey, role, `n`, and the nearest within 1.2 m of its own end of the wall |
| `part` | the part as a whole (vents, mailbox, number) | part, role, `n` |

`n`: -1 left, 0 middle or only one, 1 right, seen from in front; more than that: 2, 3...
**Slots do not depend on the seed or the density.** B lists every slot the shape allows; density, seed and set only decide whether it is filled and with what. That is why nothing removed can come back by shuffling.
Roles (names only, nothing checks them): `door_light door_side planter window_box shutter wall_light number mailbox seat table menu_board sign canopy display vent service`. An unknown role in a save is kept and not drawn.
`planter` is `on: "bay"`: on the ground in front of a wall bay, storey 0, one per bay unless `n` tells several apart. It follows its bay, never the entrance (`door_side` does that), and gives way to doors and paths.

## 3. A row
`{id: int, state, item: String, slot: {} , host: {}, turn_deg, finishes: {slot: finish id or "#rrggbb"}, cents: int}`, and `text` where the item shows one. `id` comes from the **same counter as parts, attachments and plants**: B adds `DetailRules.ids(rows)` to `_part_ids()` and writes `next_id` while there are rows. Unknown keys and damaged rows are kept.

| State | Row | Shuffle, density, set | Resize | Match / Apply to all | Price |
|---|---|---|---|---|---|
| **automatic** | none | may change it | follows its slot | may change it | free |
| `custom` | `slot` | stays | follows its slot | may change it | free |
| `locked` | `slot` | stays | follows its slot | never | free |
| `off` (suppressed) | `slot` | stays away | stays away | never | free |
| `detached` | `host` and `slot` | stays; its slot stays empty | follows its `host` | never | free: it is the same item |
| `placed` (added or copied) | `host` only | stays | follows its `host` | never | `cents` |

- Exactly one row for each slot. A row whose slot is gone (wall too short, door moved away) is **dormant**: kept, not drawn, back when the slot is back.
- **Replace, finish, turn** an automatic detail = `custom`. **Move** it = `detached`, in the same step. **Copy** anything = `placed`, new id, no slot. No action needs the player to detach first.
- **Delete**: automatic, custom, detached: the row becomes `off`. Placed: the row goes. A locked one has to be unlocked first; say so.
- **Restore automatic**: drops `custom` and `off`; `locked` only when that very detail is chosen; `detached` goes back into its slot (say that it loses its place). Never touches `placed`.
- Unlock: back to what it was (`was: "auto"` marks a frozen automatic one, whose row then goes).

`host` of `detached` and `placed`, as in CR-102, plus how far off:
`{kind: "wall", sid, face, storey, from, at_m, off_m, up_m}`, `{kind: "attachment", sid, face, from, at_m, off_m, up_m}` (`off_m` > 0 = out from the wall, < 0 = in from the platform's edge), `{kind: "roof", ..., across_m}`, `{kind: "ground", x_m, z_m}`. Within 3 m of a wall use the wall, so that the pot by the door goes along when the wall moves. `turn_deg` counts from the host's outward side.

A gone host, or no free place within 1 m, gives `lost`: kept, not drawn, free, issue `detail_lost` (advisory) with Move and Remove. Stepping aside gives `moved` and is never written back.
Removing a part drops its `custom`, `locked` and `off` rows; `detached` and `placed` ones become `lost`, as decks do.

## 4. Same result every time
- `DetailRules.fills(rules, seed, slot, share)`: `share` is the part of all such slots filled at density 1. More density only adds.
- `DetailRules.pick(items, rules, seed, slot)`: independent of the order of `items`; a new or missing item changes only the slots it wins. **Never** index a list with `roll % size`.
- `seed` = the part's look seed (as for windows), so Shuffle, lock and the part's own `roll` work as they do. `detail_rules.roll` is counted up by a shuffle of the details alone.
- A catalogue row has `gen` (1 now). Items added in a later version get a higher one and are only offered to buildings with those rules: old buildings do not change.
- **B: no `randi()`, no dictionary order, no instance id.**

## 5. Missing asset
A row whose `item` or finish this build does not know is **kept as it is, with its price**, status `missing`, not drawn, label "Item not available". The player can replace or remove it. It never blocks Apply, and its slot stays taken. An unknown finish draws the item's own colour. For automatic slots a missing item is simply not offered.

## 6. Price
Everything the generator placed is free, whatever the player makes of it. Added and copied items cost the catalogue price at that moment, stored in `cents`, so a later price or a missing asset changes no building. `lost` ones are free. No running cost; no refund, `max(0, new - old)` as ever. B: `blocks["detail_cents"] = DetailRules.cents(rows, lost_ids)`. I add it to the building's price.

## 7. Calls (`DetailRules`)
```gdscript
rules(density = 0.5, item_set = "") ; rules_of(blocks) -> {} or rules ; with_rules(rules, {density|set|roll})
slot(...) ; slot_key(slot) -> String          # name of an automatic detail for picking and the HUD
make(id, item, slot, state, finishes = {}, turn_deg = 0.0) ; place(id, item, host, cents, finishes = {}, turn_deg = 0.0)
is_usable(row) ; find / with_row / without(rows, id) ; ids(rows)
match_slots(rows, slots: [{slot, length_m}]) -> {taken: {slot index: id}, dormant: [id]}
fills(rules, seed, slot, share) -> bool ; pick(items, rules, seed, slot, alike = false) -> Dictionary   # alike: the same item at every such slot of the part
offered(items, rules, role, family = "") -> Array    # by gen, role, chosen set, family tags; call it before pick
on_wall(host, off_m, up_m = 0.0) -> host             # adds the distances to an AttachmentRules host
customized(row, {item|finishes|turn_deg|text|cents}) ; locked(row) ; unlocked(row) -> row or {} ; detached(row, host) ; suppressed(row)
copy_of(row, id, host, cents) ; removed(rows, id) ; restored(rows, id)
copied(rows, {old sid: new sid}, first_id, cents_of: Callable) ; mirrored(row, sideways) ; part_removed(rows, sids) ; shifted(rows, by)
may_match(row) -> bool ; cents(rows, lost = []) ; price_of(blocks) ; lost_issue(row, label, reason)
```
All return new data and change nothing they are given.

## 8. Templates and copies
A design placed on a lot is its own copy at once (rows, ids, prices). Saving over a My design, or deleting it, changes no standing building and charges nothing. Copying a part copies its rows with new ids; what was detached from the entrance becomes `placed` in the copy and costs.
A **palette** is a list of values, not a link: using it writes ordinary choices, and changing or deleting it later changes no building.

## 9. `FinishShelf` (for H): the player's own, never part of a save
`user://build_shelf.cfg`: `recent(kind)`, `note_recent(kind, id)` (12), `favourites(kind)`, `set_favourite(kind, id, on)`, `palettes() -> [{id, name, slots: {field: finish id}}]`, `save_palette(name, slots) -> id`, `rename_palette`, `remove_palette`. `kind`: `finish` or `item`. Ids unknown to this build are kept and left out with `known(list, has: Callable)`. Tests set `path`.

## 10. Who does what
**A (BM9.2)** publishes a library with, per item: `id, label, gen, roles: [], sets: [] (family tags), uses: [], stands: "ground"/"wall"/"roof", size: Vector3, footprint: Vector2, slots: [{id, label, finishes}], cents, tris`. Origin: the centre of the footprint for `ground` and `roof` items, on the floor or roof; the mounting face for wall items, as in the table of BM9.2; +Z = out. Every item has a far variant; under 0.4 m may vanish at a distance.
**B (BM9.1)** lists slots, solves places and collisions, draws, prices, and publishes the session actions for H with these states and words. An automatic detail is named by `slot_key()`, one with a row by its `id`; the selection survives the change from one to the other. Preview returns the affected set before a broad change.
**H (BM9.3)** uses only `BlockSession` and `FinishShelf`.
**Drawing cost:** one batch per item and finish for each building, not a node per item. At most 60 automatic details and 200 rows a building. Aim: 100 furnished houses add at most 1 ms and no more than 3 draws a house at district distance; I measure at the gate.

Words for the player: Automatic, Your choice, Locked, Detached, Removed, Added.
Questions: in your progress file under "For BM9.4".

## 11. Climbers (G2)
New plants start at 80 % coverage and density: rows with `gen` 2. Rows with `gen` 1 keep reading 60 %, so saved plants look the same. No price changes.
