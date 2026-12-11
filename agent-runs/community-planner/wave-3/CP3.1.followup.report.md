# CP3.1 follow-up — atomic edge+entry mutation, real zone records: report

- **Outcome:** PASS. All four gates green, including the full suite (`44,471 assertions, 0 failures`).
- **Grant:** CP3.1 plus the two handlers in `CommunityPlannerSession` / `PlanRecords` and the
  `tests/test_cp21_session.gd` fake-module isolation, exactly as instructed. No other session edits.
  Lane P, `main`, shared checkout, no git mutation of any kind (only read-only `git status`).
- **Follow-up to:** `agent-runs/community-planner/wave-3/CP3.1.report.md`.

## Files edited (all granted for this round)

| File | Change |
|---|---|
| `data/community/PlanRecords.gd` | additive validation: `set_edges` accepts optional `entries`; `set_zone` accepts optional `edges` (3+, chained rows, finite) and `params` (Dictionary); `set_entries` rows are validated; new `_check_edge_rows` / `_check_entry_rows` / `_has_field` / `_field` |
| `systems/community/CommunityPlannerSession.gd` | `_replace_edges(rows, entry_rows = null)` applies edges **and** re-anchored entries in one assignment; new `_apply_zone(record)` (create / replace by key, default params, refusal reasons) and `_remove_zone(key)`; `_zone_geometry_ok(edges)` (closed chain + simple 2 m sample); `_optional_field()` for String/StringName record keys |
| `systems/community/editing/AreaEditModule.gd` | the completed gesture sends **one** `set_edges` record carrying `entries`; the second `apply_edit` is gone |
| `systems/community/editing/ZoneShapeModule.gd` | Del removes the selected/hovered zone via one `remove_zone` record; post-close double-click guard; stale `_drag`-before-candidate bug fixed (zone drags now commit) |
| `tests/test_cp31_area_edit.gd` | FakeCtx applies `entries` from `set_edges`; bi-arc test now asserts one record; 4 new real-session integration tests |
| `tests/test_cp21_session.gd` | `session.clear_modules()` after `setup()` in `test_inactive_session_consumes_no_pointer_events`, so the fake module is the routing subject instead of whichever Wave 3 module loaded first — the only edit in that file |

## Contract extension (record detail for the integrator's CR entry — docs left untouched)

Additive only; no frozen signature, save key or payload was renamed or removed, and a record without
the new keys keeps its old meaning.

```gdscript
# PlanRecords._SPECS stays {kind, edges} for set_edges and {kind, key, category} for set_zone.
# Optional keys, validated additively:
set_edges {
    edges: Array[Dictionary],              # required, as before
    entries: Array[Dictionary] = [],       # NEW, optional: EntryNode.to_dict() rows
}                                          # {id, edge_index, t_along_edge, mode,
                                           #  external_kind, external_id}
set_zone {
    key: StringName, category: int,        # required, as before
    edges: Array[Dictionary] = [],         # NEW, optional: 3+ rows
                                           # {start, end, curve_t, bulge_h}
    params: Dictionary = {},               # NEW, optional: CustomZonePlan.params
}
```

Semantics handed to `CommunityPlannerSession`:

- `set_edges` + `entries`: one mutation, therefore **one history entry and one undo**. An empty
  `edges` array is still refused (`"set_edges needs at least one edge."`); an empty `entries` array
  is legal and clears the entries.
- `set_zone` with `edges`: creates the zone, or replaces the existing zone with that `key`
  (drag/reshape). `params` defaults to `CustomZonePlan.default_params(category)` for a new zone and
  is preserved when the key exists and the payload omits it.
- `set_zone` **without** `edges` (the pre-extension payload): updates an existing zone's category;
  for an unknown key it is refused with `"A new zone needs its boundary."`.
- Both zone records refuse on an open area (`"Close the area before drawing zones."`), a keyless
  zone, fewer than three edges, or a self-crossing / unclosed chain. Inside-the-boundary and overlap
  policy stay with `ZoneShapeModule`, which owns the live world snapshot.
- `remove_zone`: one record, refused with `"That zone no longer exists."` when the key is gone.

Reason string evidence is exercised by tests (empty-plan zone refusal contains `"area"`).

## Tests added / changed

`tests/test_cp31_area_edit.gd` — 92 → **123 assertions**, 14 → **18 tests**:

- `test_session_applies_edges_and_entry_reanchor_as_one_undo` — real session, bi-arc plan with one
  entry: insert → `edges.size() == 6`, entry world position preserved, `undo_depth() == 1`, one
  `undo()` restores the boundary and the original `t_along_edge == 0.8`.
- `test_session_applies_a_drawn_zone_and_undo_restores_it` — draw on the Zones step:
  `plan.zones.size() == 1`, key `zone_1`, category applied, 4 edges, default params non-empty,
  `undo_depth() == 1`, one undo empties the zones.
- `test_session_drags_and_removes_a_zone` — vertex drag reshapes the zone and is one history entry;
  undo restores the vertex; select + Del removes; undo restores the zone.
- `test_empty_initial_plan_draws_a_boundary_and_refuses_a_zone` — an empty plan draws its first
  boundary as one entry, and a `set_zone` on that empty plan is refused with a reason naming the area
  (the valid-empty-initial-geometry guard, module and session side).
- Changed: `test_insert_on_a_bi_arc_remaps_entries_by_world_position` now asserts **one** applied
  record carrying `entries` (previously two).

`tests/test_cp21_session.gd` — unchanged count (228), 0 failures.

## Commands run (real output)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh res://data/community/PlanRecords.gd` | **0** | `check: 1 script, 0 parse failures` |
| `… res://systems/community/CommunityPlannerSession.gd` / `AreaEditModule.gd` / `ZoneShapeModule.gd` / `test_cp31_area_edit.gd` / `test_cp21_session.gd` | **0** | one run each, `0 parse failures` |
| `bash scripts/test.sh cp31_area_edit` (first) | **1** | `123 assertions, 3 failures` — the zone-drag release read cleared gesture state; fixed |
| `bash scripts/test.sh cp31_area_edit` (final) | **0** | `test_cp31_area_edit.gd 123 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `test_cp21_session.gd 228 assertions, 0 failures` |
| `bash scripts/test.sh cp11_plan_data` | **0** | `test_cp11_plan_data.gd 383 assertions, 0 failures` (the `set_edges: []` and `set_zone` key+category records in its valid-record table still validate) |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 787 assertions, 0 failures` |
| `bash scripts/check.sh` | **0** | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh` | **0** | `tests: 44,471 assertions, 0 failures` |

The CP1.1 suite is the regression bar for the stricter validation: it still lists
`{"kind": &"set_edges", "edges": []}` and `{"kind": &"set_zone", "key": &"g:zone:1", "category": PARK}`
as *valid records*, and both stay valid — validation is shape-only, the session owns "an empty
boundary is not a destination" and "a new zone needs geometry".

## Behaviour notes

- A zone draw (`set_zone`) and a zone drag are now real plan mutations; `plan.zones` is part of
  `CommunityPlan.to_snapshot()`, so undo/redo and save/load already cover them.
- An entry re-anchor can never desynchronise from its boundary again: both halves ride one record.
  A caller that omits `entries` keeps the old behaviour (anchors untouched).
- One gesture = one `apply_edit`, therefore one `PlanHistory` entry; the module's release is the
  only writer.

## Known gaps / follow-ups

1. **Zone policy split is deliberate:** the session enforces structure (closed chain, simple), while
   `ZoneShapeModule` enforces inside-boundary and no-overlap. A caller bypassing the module could
   place a structural-but-outside zone; CP4.1's Gate 1 and the future commit path should re-validate
   zones against the boundary.
2. **Zone delete has no confirmation** and no pin/reset interaction; Del is immediate and undoable.
3. **HUD adoption:** the Zones step's category option and the `remove_zone` path need the CP3.5
   panels to surface them; nothing in the HUD consumes `get_hover()` guides yet.
   Windowed draw/curve/accept/undo check remains **NOT RUN** for the same reason as the main
   CP3.1 report (no input-injection harness in this grant; overlay is lane H).
   Integrator check unchanged: draw a five-point area with one curved edge, accept a road ghost,
   Ctrl+Z once and confirm area + entries + ghost return together.
4. **CP2.1 isolation fix is test-side only**; the session still activates the first module registered
   for a step. If a later prompt wants a module override at runtime, that is a session API decision
   (register order or an explicit `activate_module_for` call), not a test change.
