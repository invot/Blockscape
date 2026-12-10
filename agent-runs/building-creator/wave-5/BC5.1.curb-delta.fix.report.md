## BC5.1 curb-delta fix — undo removes only the owned curb plan

- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`. No Git operation,
  no road file and no nested agent. All Godot runs used the pinned engine through
  `scripts/godot.sh` and an isolated `APPDATA`.
- Scope: the Building adapter (`CurbSitePlanAdapter.gd`), the BC5.1 tests and the coordinator's
  repro path. The CR-057 facade was used as-is; `systems/roads/**` was not edited.

### 1. The regression

Coordinator repro `shots/bc5-coordinator-curb-delta/launcher.gd` (two non-overlapping 4 m cuts on
one street at s=20 and s=55, both applied, then `first.revert()`):

| Build | Output | Meaning |
|---|---|---|
| Before | `two_curbs=true other_before=true revert_success=true other_after=false` | the undo deleted the other lot's driveway |
| After | `two_curbs=true other_before=true revert_success=true other_after=true` | the undo removed only its own cut |

`launcher.gd` exits 0 on the fixed tree.

**Cause.** `revert()` restored a whole-curb-set snapshot. Any plan that appeared after the
snapshot was taken (another lot's driveway, a load, a save) was erased by the next undo or
rollback. Taking the snapshot later in `apply()` only narrowed the window; it did not make the
operation a delta.

### 2. The repair

`CurbSitePlanAdapter.revert()` now removes **only** the plan whose id this adapter owns:

1. If the adapter describes a pre-existing curb (see §2.1), revert is a no-op: the curb was
   already there before this transaction.
2. If the plan under our id is missing, the work is already gone: revert succeeds without a write.
3. If the plan under our id is present but its `geometry_key` differs from the one we cut, revert
   **refuses** (`curb_plan_changed`, "The curb plan changed since this driveway was built."). The
   other plan is kept, the command keeps the charge and the undo entry stays.
4. Otherwise `RoadService.remove_curb_plan(id)` removes one plan and emits its own
   `curb_plans_changed` + `curb_mesh_dirty`. Every unrelated plan is untouched.

`apply()` also refuses (`curb_plan_exists`) when another plan took our id since staging.

### 2.1 Pre-existing and equal driveways cost zero new work

`setup()` reads the active plan set before it accepts a refusal:

- A plan under the requested id that **matches** the request — a locator (point or arc distance)
  and a width must both agree, and every other key the request carries — and still validates on
  the live road is adopted: `is_pre_existing()` is true, `get_quote()` returns `0` with no lines,
  `apply()` writes nothing and `revert()` leaves it.
- An equal driveway under a **new** id (the road's `curb_overlap` refusal) adopts the matching
  active plan the same way, so an equal driveway revision charges zero new work.
- A plan under the requested id that does **not** match is refused with `curb_plan_exists`
  ("A different curb plan already uses this id.") before any write.

### 2.2 Redo and the old snapshot

The snapshot is gone. `apply()` is idempotent for the same plan id (`RoadService.apply_curb_plan()`
revalidates and rewrites the same row), so a redo re-applies the saved plan, charges the saved
amount and re-adds exactly one curb. An undo after that removes exactly that curb, whatever other
lots did in between. No save state is held in the adapter any more.

### 3. Files

| File | Change |
|---|---|
| `systems/building_editor/CurbSitePlanAdapter.gd` | rewritten revert/apply around `remove_curb_plan` + `get_curb_plan`; pre-existing adoption; same-id conflict refusal; snapshot state removed |
| `tests/test_bc51_curb_delta.gd` | new, 7 tests, 69 assertions on the **real** `RoadService`, including one whole `ApplyLotEditCommand` undo/redo |
| `tests/test_bc51_transactions.gd` | fake road service gained `get_curb_plan`/`has_curb_plan`/`remove_curb_plan`; the adapter test now asserts a delta removal (333 assertions) |

### 4. Proofs (real RoadService)

`tests/test_bc51_curb_delta.gd` builds a real `RoadNetwork` with the shipped `street` profile and
the real `RoadService`:

| Test | Proves |
|---|---|
| `test_reverting_one_cut_keeps_the_other_cut` | the exact coordinator case: 2 cuts, first reverts, `probe_other` survives |
| `test_a_pre_existing_curb_charges_zero_and_survives_revert` | same-id pre-existing curb: 0¢, no lines, apply no-op, revert keeps it |
| `test_a_same_id_conflict_is_refused` | a different cut under a used id: `curb_plan_exists`, nothing written |
| `test_a_changed_owned_plan_refuses_revert` | the plan under our id was replaced: revert refuses, the new cut survives |
| `test_an_equal_driveway_under_a_new_id_reuses_the_curb` | an equal driveway revision: adopted, 0¢, one cut remains |
| `test_a_curb_removed_by_someone_else_undoes_cleanly` | the plan is already gone: revert succeeds with no second removal |
| `test_a_moved_road_keeps_the_road_reason` | a stale own plan reports `stale_target`, not an id conflict |
| `test_a_command_undo_removes_only_its_own_driveway` | two lots build through `ApplyLotEditCommand`; undo removes only the last driveway and refunds only its charge; redo restores both at the saved price; the second undo repeats |

### 5. Gates

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 339 scripts, 0 parse failures` | **0** |
| `bash scripts/test.sh bc51_curb_delta` | `69 assertions, 0 failures` | **0** |
| `bash scripts/test.sh bc51_transactions` | `333 assertions, 0 failures` | **0** |
| `bash scripts/test.sh bc52_curb` | `443 assertions, 0 failures` | **0** |
| `bash scripts/test.sh architecture` | `608 assertions, 0 failures` | **0** |
| `bash scripts/test.sh` | `36586 assertions, 0 failures` | **0** |
| coordinator launcher | `PROBE ... other_after=true` | **0** |

All test runs used `APPDATA=C:/Users/invot/AppData/Local/Temp/bc51-fix/appdata`.

### 6. Contract

No frozen name changed. The seam now needs `remove_curb_plan()` and one of `get_curb_plan()` /
`get_curb_plans()` in addition to `prepare_driveway_connection` and `apply_curb_plan` — all existing
CR-057 surface. Proposed note for `docs/CONTRACT-REQUESTS.md` (integrator's call): the site-plan
protocol's `revert()` means "remove only this plan", never "restore a snapshot".

### 7. Limits

- `_matches()` needs a locator (point or arc distance) **and** a width, and every other key the
  request carries must agree. A staging call without both cannot prove "equal"; the road's own
  refusal is then shown unchanged, and no curb is adopted.
- The pre-existing check trusts the plan set when the service has no live network (test doubles).
- Headless only; no windowed check — the change is in the command seam, not the renderer.
