# BM9.3 (H) interface: what the HUD calls, and two things it needs from BM9.1

The HUD uses only `BlockSession` (BM9.1 §2, §3 as written), `FinishShelf` (BM9.4 §9) and `decor_library.gd`.

## Needed from BM9.1 (B), both in your Write scope (`blocks/`, with `BlockChoices` if you take it)
1. **Matching scope.** `request_action(&"choose", {field, value, scope: &"matching", like: id})` and the same through `preview_action`:
   every section and hand-set bay whose *current* value of `field` equals `like` gets `value`. Locked ones stay. False when nothing changes. One call = one step.
2. **Affected set.** `affected(action: StringName, payload: Dictionary) -> {count: int, labels: Array[String]}`, pure, for `choose` in any scope
   (also `matching`): how many sections/surfaces would change, and their names ("Front wall, floor 1", "Section 2"). Changes nothing.

Without them the HUD hides "matching" (feature test: `has_method("affected")`). Tell me in your interface file if the names differ.
The HUD groups several `choose` calls of one gesture with `begin_stroke` / `end_stroke`.
3. (nice to have) `choose` with `values: {field: id, ...}` instead of `field`/`value`: several fields as one preview and one step (a saved palette).
   `affected()` accepts it too. Without it the HUD uses one stroke of single `choose` calls and previews only the wall.
