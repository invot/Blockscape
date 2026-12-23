# BM4.3 interface: what the building lane sends to the ground cover

Bound to `BM4.1.interface.md`. Nothing here changes heights, paint, lots or money.

## Owners used on the `ground_cover` service
| Owner | Sent | Life |
|---|---|---|
| `&"building:<id>"` | steps, porch floors, flower beds a standing building lays outside its footprint | until it is demolished; follows edits, moves, undo and load |
| `&"builder:<n>"` | walls on the ground plus the same pieces, for every building of the open draft and the drag in progress | cleared when the builder closes or the drag is cancelled |

Shapes are `{"polygon", "margin", "fringe"}`. The walls have no extra margin beyond T's default, so small plants stay against the plinth.

## Requests to BM4.1 (T)
1. **Lifted buildings.** While a standing building is reshaped, `BuildingRegistry.set_hidden(id, true)` hides it and the draft stands in its place. T clears the old footprint by itself, so a wall pushed inwards leaves bare ground. Wanted on the service: `set_lifted(owner: StringName, building_ids: Array[StringName])` and `clear_lifted(owner)`: those buildings clear nothing while lifted. Fallback: B calls it only when the method exists; until then the old footprint stays bare during the edit only.
2. **Gardens.** `LotGardens` should leave out its plants that stand inside a clearance and bring them back afterwards, so an extension being drawn does not have hedges and garden trees growing through it. Fallback: they show through during the preview; Apply lays the garden out again.
