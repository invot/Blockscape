## BC5.1 fix — transaction and curb seam repair after the BC5 review

- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`. No Git operation,
  no road file, no UI file and no nested agent was touched.
- Scope taken: BC5.1 files, its tests, the new Building-owned `CurbSitePlanAdapter.gd`, and the
  parcel transaction internals in `ParcelManager.gd` the task granted.
- Verdict: every D1/D2/D4–D10 item is repaired and pinned by a test that fails on the old code.
  D3 (the curb renderer) was assigned separately and is not in this change.

### 1. Repair table

| # | Review defect | Repair | Test that pins it |
|---|---|---|---|
| **D1** | No bridge to the CR-057 curb API; a plan without `apply()` was silently accepted | `CurbSitePlanAdapter` implements the four-method seam over `prepare_driveway_connection` / `apply_curb_plan` / `capture_curb_state` / `restore_curb_state`. `LiveLotQuote.site_plan_problem()` refuses any plan that lacks `is_stale`/`get_quote`/`apply`/`revert`, and `_apply_site_plan()` no longer returns true for a pricing-only object | `test_a_site_plan_without_apply_is_refused`, `test_the_curb_adapter_applies_and_restores_the_exact_state` |
| **D2** | No production price for a curb cut or driveway paving | Adapter `get_quote()` returns deterministic `SiteCost` integer lines: `curb_cuts` = `CURB_CUT_EACH`, `paving` = driveway area × `PAVING_PER_M2`, both through `SiteCost.quote()`. The composite charges them as one delta and refunds them exactly | `test_the_curb_adapter_prices_the_cut_and_the_paving`, `test_a_curb_plan_is_priced_and_undone_in_the_same_transaction` |
| **D4** | A failed boundary published a transient occupied/protected lot and bumped the revision 20→22 | New `ParcelManager.begin_batch()`/`end_batch(commit)` window: lot writes change data but publish and bump nothing. Commit emits one `parcel_changed` per changed lot after the final state; rollback emits none and bumps none. Per-lot revision counters make the guard precise | `test_a_failed_boundary_publishes_nothing_and_keeps_the_lot_revision` |
| **D5** | Late substeps returned false with no toast | Every failing substep now toasts with its own words before rollback: the site plan's `get_reason()`, "The terrain could not be graded.", "The building could not be placed.", "The lot could not take the building.", "The lot outline could not be changed." A refused curb plan also blocks in the quote with its own code and reason | `test_every_late_substep_failure_names_its_cause` |
| **D6** | `undo()` ignored a failed `site_plan.revert()` and still refunded | `undo()` reverts the curb **first**; a refusal leaves the building, the pad, the lot and the cents untouched, keeps the undo entry and toasts. `_rollback()` refunds only when the curb really came back | `test_an_undo_whose_curb_revert_fails_keeps_the_charge_and_the_history` |
| **D7** | Redo did not revalidate the road and failed silently | `_apply_redo()` checks `site_plan.is_stale()` before any mutation and says "The road changed since this curb plan was prepared." A stale curb on a fresh apply gets the same road message instead of the lot/building text | `test_a_road_change_refuses_apply_and_redo_with_a_road_message` |
| **D8** | The live-lot path ignored the 25 % slope rule | `LiveLotQuote` adds a blocking `steep` issue with the placer's own words, "Site too steep to build on.", before the issue stamp is computed | `test_a_steep_site_is_refused_like_the_ordinary_placer` |
| **D9** | One global parcel revision blocked a redo after an unrelated lot changed | Redo now guards only this transaction's own lots, by per-lot revision plus a state digest (ids, protection, lock, zone, outline) and the building revision | `test_a_touch_on_an_unrelated_lot_does_not_block_a_redo` |
| **D10** | A canvas was accepted as terrain, so grading was billed but never written | `LiveLotQuote.terrain_ready()` requires `apply_grading` and `undo_grading`; `_apply_grading()` is now a checked substep and fails the transaction when a billed pad cannot be written | `test_a_terrain_without_grading_capability_is_refused` |

Two more city-state defects were found by the independent audit of this repair and are fixed in
the same pass:

| Finding | Repair | Test |
|---|---|---|
| A committed replacement left the demolished shell's id in the lot's `building_ids` and `protected_building_ids` — a phantom that saves and that growth reads as occupied | `_apply_parcel()` releases every replaced id from its own lot after the new association lands; `_capture_parcel_states()` also snapshots a replaced shell's lot, so undo puts it back | `test_a_replacement_leaves_only_the_new_shell_on_the_lot` |
| `CurbSitePlanAdapter` kept the curb snapshot from `prepare()`, so a redo after another lot cut a driveway made the next undo delete that other driveway | `apply()` re-captures the curb set at every cut; `revert()` still restores it byte for byte | `test_a_second_driveway_survives_the_redo_and_undo_of_the_first` |

A refused live boundary re-stage now keeps its own reason for the toast instead of a generic line.

Not in this change: **D3** (render `build_segment_mesh()` and rebuild on both curb signals) is the
separately assigned renderer task. No road file was edited.

### 2. Files

| File | Diff | What changed |
|---|---|---|
| `systems/building_editor/CurbSitePlanAdapter.gd` | new, 252 lines | The four-method seam over CR-057, SiteCost lines, apply-time snapshot, checked revert, mesh announcement |
| `systems/zoning/ParcelManager.gd` | +104 / −5 | `begin_batch`/`end_batch`/`is_batching`, `_changed`, `get_parcel_revision`, per-lot counters; `touch`, `apply_boundary_polygon` and `_register` route through them |
| `systems/building_editor/ApplyLotEditCommand.gd` | 977 lines | Batch window, substep toasts with their own reasons, checked site revert in undo and rollback, road guard on redo, per-lot redo digest, checked grading, replaced-shell release |
| `systems/building_editor/LiveLotQuote.gd` | 645 lines | Terrain capability, site-plan capability and refusal, slope gate, per-lot issue stamp, `site_stale`/`site_code`/`site_reason`/`lot_revision` |
| `systems/building_editor/BuildingSitePrep.gd` | +18 / −2 | `site_costs()` carries `plan_ready`, `refusal`, `refusal_code` from the plan |
| `tests/test_bc51_transactions.gd` | 1,294 lines | 32 tests, 331 assertions (was 16/192) |

`systems/roads/**`, `ui/**`, `core/**`, `project.godot` and `docs/CONTRACT-REQUESTS.md` are
untouched.

### 3. Behaviour now

- **One quote, one charge.** A new lot with a driveway quotes construction + grading + curb cut +
  paving area. Apply charges it once; undo refunds the same integer; redo charges the saved
  amount, never a re-price.
- **Failure is invisible.** Money, terrain, registry, lot contents, protection, lock, curb plans
  and the issue stamp all return, no `parcel_changed` escapes, no revision moves and no history
  entry exists. The only visible trace is the toast that names the cause.
- **Undo is honest.** If the curb cannot be removed, the undo fails, keeps the entry and keeps the
  charge. If the lot outline cannot be restored, nothing else moves.
- **The road has one voice.** A plan that no longer fits the road refuses with "The road changed
  since this curb plan was prepared." on apply and on redo, before any mutation.
- **The lot is the guard.** Redo compares this transaction's own lots and building; another lot's
  edit, zone change or outline change elsewhere cannot block it.

### 4. Interface handoffs (BC6.1)

```gdscript
# Stage a driveway for a lot edit. The request is DrivewayCurbPlan.prepare()'s.
var site := CurbSitePlanAdapter.prepare(RoadService, {
    "segment_id": segment, "width_m": width, "side": side,
    "approach": approach, "point": point, "s": s_m,
    "driveway": driveway_polygon, "curb_plan_id": plan_id,
})
var request := { ..., "site_plan": site }   # ApplyLotEditCommand.prepare(request)
# Quote additions: site_stale, site_code, site_reason, lot_revision.
# A refusal: site.get_reason() / site.get_code() (blocking, ok=false).
# After commit: site.get_plan(), site.get_segment_id().
```

`ParcelManager` additions (all additive, no caller changed): `begin_batch()`, `end_batch(commit)`,
`is_batching()`, `get_parcel_revision(id)`.

`BuildingSitePrep.site_costs()` result additions: `plan_ready`, `refusal`, `refusal_code`.

### 5. Gates (real output, this tree)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 338 scripts, 0 parse failures` | **0** |
| `bash scripts/test.sh bc51_transactions` | `331 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh bc44_boundaries` | `387 assertions, 0 failures` | **0** |
| `bash scripts/test.sh building_math` | `403 assertions, 0 failures` | **0** |
| `bash scripts/test.sh bc52_curb` | `437 assertions, 0 failures` | **0** |
| `bash scripts/test.sh architecture` | `608 assertions, 0 failures` | **0** |
| `bash scripts/test.sh` | `tests: 36471 assertions, 0 failures` · `test.sh: OK` | **0** |

All gates are green on the final tree. During the pass the full suite was briefly red (three
failures in the untracked `tests/test_bc53_growth_policy.gd`, a parallel lane's file: a pool
variant check and two stock-tower envelope checks). That lane fixed its own tests; the final run
above is clean and no file outside this grant was edited.

### 6. Additive contract proposals

No frozen name, parameter or return type changed. The integrator may record these additions:

1. `ParcelManager.begin_batch() -> void`, `end_batch(commit: bool = true) -> void`,
   `is_batching() -> bool`, `get_parcel_revision(parcel_id: StringName) -> int`. A batch defers
   `parcel_changed` and the registry revision until one commit point; the mutation methods keep
   their signatures and behaviour outside a batch.
2. `CurbSitePlanAdapter` and the enlarged site-plan protocol: `is_stale`, `get_quote`, `apply`,
   `revert` are required; `is_ready`, `get_reason`, `get_code` are optional and carry the refusal.
3. Quote keys `site_stale`, `site_code`, `site_reason`, `lot_revision`; the quote's issue stamp
   now follows the lot's own revision.
4. `site_costs()` keys `plan_ready`, `refusal`, `refusal_code`.

`skills/01 §11` exceptions: none.

### 7. Known gaps

- The driveway paving is priced as the whole `driveway` polygon. Replacing an equal existing
  driveway would need a paving ledger no lane has; a later lane can pass a smaller polygon.
- The adapter's `is_stale()` compares the plan's `road_key` and its own geometry. An overlapping
  new curb is refused by `apply_curb_plan()` with its own code, then rolled back and toasted.
- A rollback whose curb cannot be reverted keeps the charge (money matches the work left in the
  city) and logs an error. The frame has no player-facing recovery for that state yet.
- D3: the renderer lane has since wired `RoadRoot` to `curb_plans_changed` + `curb_mesh_dirty`
  and to `RoadService.build_segment_mesh()`; that work is not part of this change. The adapter
  emits the mesh signal on revert, so an undo is visible to that renderer.
- No windowed run for this repair: the change is headless-only (no UI, no renderer), and the
  earlier BC5.1 windowed proof still stands for the same command path.
- A lot whose replaced shell lived on another lot now loses that shell from the other lot too;
  undo restores it because that lot is snapshotted. No test drives the cross-lot replacement yet.

### 8. Repro

```bash
cd /d/projects/Blockscape-creator
bash scripts/check.sh              # 338 scripts, 0 parse failures
export APPDATA='C:/Users/invot/AppData/Local/Temp/bc51-fix/appdata'   # isolated for the tests
bash scripts/test.sh bc51_transactions   # 331 assertions, 0 failures
bash scripts/test.sh bc44_boundaries     # 387
bash scripts/test.sh bc52_curb           # 437
bash scripts/test.sh architecture        # 608
bash scripts/test.sh                     # 36471 assertions, 0 failures
```
