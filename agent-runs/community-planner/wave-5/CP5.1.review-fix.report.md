## CP5.1 review-fix — delete redo occupancy, deferred-removal publication, CP5.4 milestones

Lane **P** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
Independent review of the CP5.1 barriers. No git operation that changes the checkout was run.
Targeted checks only: the integrator owns the full-suite gate.

### Files

| File | State | Change |
|---|---|---|
| `systems/community/commit/DeleteCommunityCommand.gd` | edited | `redo()` re-checks the lot occupants **before any write**; `_redo()` keeps the specific refusal instead of overwriting it with `REFUSAL_WORLD`; the staged lot removals are published at the single publication point (`announce_removed_batch` then, if deferred, the road publish) |
| `systems/community/commit/CommunityReviseCommand.gd` | edited | execute and redo publish their staged removals too (`announce_removed_batch`) before `announce_batch` + road publish, so a reshape/removal is never silent |
| `systems/zoning/ParcelManager.gd` | edited (additive) | new `announce_removed_batch(ids)`: publishes removals staged by `remove_batch_deferred()`, skipping ids still registered and de-duplicating; emits the same `parcel_removed` + `EventBus.parcel_removed` as `remove_batch()` |
| `systems/community/CommunityPlannerSession.gd` | edited | additive snapshot fields `area_closed`, `entry_accepted`, `pattern_chosen`, tracked through authored actions, undo/redo and reopen |
| `tests/test_cp51_revise.gd` | edited | +4 tests, +51 assertions (delete redo refusal, delete notification coherence via the direct API, revision notification + adopted-id stability, milestone lifecycle) |

### 1. Delete redo refuses after a post-undo occupant (P1)

`redo()` used the stored parcel ids without asking whether anything had moved in. A player could
undo the deletion, place a house on the now-live lot, and redo: the house's parcel vanished under it.

`redo()` now runs the same `_occupied_lot()` check as the first delete, **before** `reapply_deferred`
or any lot/registry write. On a hit it sets `_refusal = REFUSAL_BUILDING % [building, lot]`, emits
the one toast and returns false. `_redo()` used to discard that text by calling `_refuse(REFUSAL_WORLD)`;
it now only supplies `REFUSAL_WORLD` when `redo()` left no reason of its own.

`test_delete_redo_refuses_when_a_building_appeared_after_undo`: commit → delete → undo → link
`bld_redo` to the restored lot, then call `command.redo()` directly. The refusal names `bld_redo` and
does not say "world changed"; the road fingerprint, every parcel polygon, `registry.save_state()` and
the treasury balance are byte-identical to the snapshot taken immediately before the call. The stack
`CommandStack.redo()` is refused the same way and the entry stays redoable. Releasing the building
lets the redo complete (registry 0, no parcels).

### 2. Deferred removals get a final publication (P1)

`remove_batch_deferred()` is silent by design (it exists for rollback). Delete's success path and
revise's execute/redo used it and then published only the roads, so `parcel_removed` was never
emitted: overlays, selection and the building link cache kept lots that no longer existed.

`ParcelManager.announce_removed_batch(ids)` publishes exactly those removals at the caller's single
publication point, with the same signals as `remove_batch()`, skipping ids that are still registered
and repeating an id only once. It is additive and lane Z's contract is unchanged; it is the seam the
CP5.1 report already flagged as required.

Both commands now publish in one place: staged lot removals → registered additions → road graph
publish. A listener sees either the whole change or, on a refusal/rollback, nothing.

`test_delete_announces_every_parcel_removal_and_restoration_once` drives the **direct API**
(`execute`/`undo`/`redo`, not the stack) with counters on `ParcelManager.parcel_removed` /
`parcel_added`: delete = 1 removal / 0 additions, undo = 1 addition / 0 removals, redo = 1 removal /
0 additions.

`test_revise_announces_changes_once_and_keeps_adopted_segment_ids`: adding a lot announces exactly one
addition; undo announces exactly one removal for that id; redo announces it again once under the same
parcel id; `_segment_ids()` is identical before the revision, after undo and after redo (the generated
and adopted segment ids are never re-hashed by the undo/redo round trip).

### 3. Revision / delete / undo / redo atomicity

The three commands now share one order on the success path and one rollback order on failure:

- success: registry/lots staged silently → registry committed → **publish** removals, additions,
  roads;
- refusal (occupant, missing lot, failed registry write): nothing published, and every earlier write
  is reverted with the silent paths before the refusal returns.

Delete's occupancy rule is the one place a refusal can now happen *after* undo, and it is checked
first, so no partial state is reachable. Road ids come from the stored `road_before` / `road_after`
captures, so the adopted/shared ids are preserved by construction; the new test proves the ids are
stable across revise + undo + redo.

### 4. CP5.4 milestone snapshot fields (P2, additive)

`get_planner_snapshot()` gains three keys, derived from the authored plan so undo and reopen report
the truth:

| Field | Source | Default |
|---|---|---|
| `area_closed` | `plan.is_closed()` | `false` on a fresh plan |
| `entry_accepted` | `plan.entries` non-empty | `false` |
| `pattern_chosen` | an explicit `pattern` pick (`select_pattern`/`set_param`) or a pattern-changing preset; a loaded plan counts as authored | `false` on a fresh plan |

`pattern_chosen` needs session state because a fresh plan already carries the default `grid` pattern.
A session-only flag is set by the authored action and recomputed on undo/redo as
`authored-before-session or pattern != "grid"`, so undoing a pick clears the milestone and redoing
restores it; `load_plan`/`open_revision` mark it authored, `_discard_plan` resets it. Existing keys and
shapes are untouched.

`test_snapshot_milestones_follow_authored_steps_undo_and_reopen`: a fresh session reports all three
false; `select_pattern("courts")` sets `pattern_chosen`; undo clears it and redo restores it; reopening
a closed plan with an authored `EntryNode` reports `area_closed`, `entry_accepted` and
`pattern_chosen` true.

### Checks (exact)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 499 scripts, 0 parse failures` |
| `bash scripts/test.sh cp51_revise` | **0** | `225 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `863 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh cp41_commit` | **0** | `216 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` · `test.sh: OK` |

Not run (deliberately): the full suite and the windowed probe — the integrator owns the full gate,
and this fix changes no geometry or layout path. The probe evidence for scenario 4 stands from
`CP5.1.followup.report.md`.

### Remaining work, prioritised

1. **P1 — CP5.3:** the `20 → 22 m` regeneration duplicate block (588.6 % coverage, re-hashed block
   keys) — unchanged, still the top item.
2. **P2 — lane H / CP5.4:** the overview hook; the new snapshot fields are ready for it.
3. **P3 —** `PlanDiff.signature()` still uses plan keys only; the geometry guards make a re-keyed
   revision refuse safely, so no change is required.

### Contract requests

None. `announce_removed_batch()` is a new additive `ParcelManager` method (no signature changed);
the session snapshot only gains keys; the command APIs are unchanged.
