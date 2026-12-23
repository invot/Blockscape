# BM3.5 interface: one property, one Apply (CR-094)

Status: settled. Consumers: BM3.1 (implements sections 1 to 3), BM3.4 (fit), BM3.2 (section 4), BM3.3 (reads the quote).
Roles, fit and reasons are BM3.4's: see `BM3.4.interface.md`. This file covers identity, the transaction and saves.

## 1. Data
`BuildingInstance.primary_id: StringName = &""` (BM3.1 adds it). Empty = primary. Set = accessory of that building.
- `to_dict()` writes the key only when set, so old and single-building saves stay byte-identical. `from_dict()` reads a missing key as empty.
- Both stand on the same lot: `parcel_id` is equal. No accessory of an accessory.
- Each part keeps its own blueprint, id, revision and `parcel_id`, and is protected on the lot like any hand-placed building.

Additions to `BuildingRegistry` (service `&"buildings"`):
```gdscript
func get_primary(id: StringName) -> BuildingInstance            # itself for a primary, null when gone
func get_accessories(id: StringName) -> Array[BuildingInstance]  # of that primary, in stable order
func get_property(id: StringName) -> Array[BuildingInstance]     # primary first; accepts any member's id
```
`accepts_instance` checks ownership only (`PropertyLotRules.check_ownership`), never fit. `load_state` and `district_load_problem` must accept rows in any order: a primary restored by undo can sit after its garage. Insert primaries first, keep the saved order.

## 2. The transaction: `PropertyTransaction` (core/build_mode/bm3_5_c/)
```gdscript
PropertyTransaction.create(label: String, approved: Dictionary, requote: Callable, stages: Array[Callable]) -> PropertyTransaction
# approved: {charge_cents: int, revision: int} as shown to the player. {} = free.
# requote:  func() -> Dictionary {charge_cents, revision, can_apply, reason}. Callable() = nothing to check.
# stages:   func(parts: Array[EditorCommand]) -> EditorCommand, primary first.
```
Commit it with `CommandStack.commit()`. It is one undo entry. Do not open a group for it.

`execute()`: requote once against the untouched city; refuse if it cannot apply, or if the price or revision changed; check funds; then stage and run the parts one by one. A stage runs only after the earlier parts landed, so a new garage reads its house: `parts[0].get_building_id()`.
Only when all parts stand is the approved price taken, **once**; then lots and buildings are announced.
Any failure reverses the parts newest first and puts back lot, registry and building revisions and the id counters. No ledger entry, no building or lot signal, no history entry. The same command may be tried again.
`undo()` reverses the parts and refunds the recorded price once. `redo()` runs the same part objects again and never reprices.
Grading: each part grades its own pad and holds its own token. The price is the requote's, all measured on untouched ground, so the garage's price does not depend on the house's pad.

### What a part must do: `var property_part := false`
The transaction sets it to true before the first `execute()`. A part with a nonzero `cost_cents` and no such variable is refused. When true, the part:
| Skips (the transaction did it) | Keeps |
|---|---|
| fit, warnings, price and stale checks; funds; `deduct` and `credit`; `EventBus.building_*` | registry, lot, grading and site plan steps; its own exact rollback; its redo guard |

It offers `publish_applied()` and `publish_reverted()`, which emit the `building_*` signals it skipped. The transaction calls them last.
Needed in `ApplyLotEditCommand` and `DemolishBuildingCommand` (`detach` instead of `remove`).

### Found while designing: redo of two edits on one lot fails today
New house, change it, undo twice, redo twice: the second redo is refused ("The city changed"). The guard compares revision counters, and every undo and redo bumps them. It would also stop every property redo. **BM3.1:** compare content instead: the lot digest as now, and for the building its blueprint signature, transform and `primary_id`. `test_bc51_transactions.gd` pins the old rule with a bare `touch(LOT_ID)`; make that a real change of the lot.

## 3. Building a property command (BM3.1, `build_mode/bm3_1_b/BuildingProperty.gd`)
```gdscript
static func quote(request: Dictionary) -> Dictionary        # same keys as LiveLotQuote.compute(), sums over all parts
static func command(request: Dictionary) -> EditorCommand   # plain ApplyLotEditCommand for one part, else a PropertyTransaction
static func demolish(registry: BuildingRegistry, instance: BuildingInstance) -> EditorCommand
```
`request` is today's lot request, or `{"parts": [request, ...]}` with the primary first. New part keys: `primary_id`, `label`, `remove: true`.
`quote` calls `evaluate_property` once with every building the lot will hold after Apply.

## 4. Identity rules
| Action | Rule |
|---|---|
| Edit | Ids never change. Changing one part touches only that part. |
| Add a garage | New id, `primary_id` = the house. Removing it from the draft demolishes that part. |
| Demolish a primary | The whole property, one undo. Accessories first, then the primary; undo restores the primary first. |
| Demolish an accessory | That building only. |
| Relocate a primary | The whole property moves rigidly, ids kept, primary first. Its own parts never count as "in the way" and are never replaced. |
| Relocate an accessory | Within its own lot only. |
| Copy a property | New id for every part; `primary_id` points to the **new** primary, never the old. |
| Copy an accessory | Same lot: new id, same `primary_id`. To an empty lot: an ordinary building, `primary_id` empty. |
| Open Edit on a lot | Opens the primary, never `building_ids[0]`. |
| Save as a design | One blueprint per part; ids and `primary_id` never go into a design file. |

`DemolishBuildingCommand._clear_regrowth` must not remove the property's own parts.
A bulldoze drag or marquee can name a garage its house has just taken along: ignore a building that is already gone. A refused command inside a group would roll back the whole gesture.

## 5. Save
No new section and no version change. Old saves load unchanged. An older build refuses a district with an accessory and leaves the file alone (CR-094).
