## CP2.4 review fix — batch notifications observe the finished batch

- Lane: Z · review fix on CP2.4 · shared checkout `D:/projects/Blockscape` on `main`.
- No git mutations. Writes only in `data`/`systems/zoning`'s grant files, the lane's test file and
  `agent-runs/community-planner/wave-2/`.
- No change to overlay styling, `community_parcels()` (still a linear scan), the save format, or any
  public signature.

### 1. Defect

`register_batch()` called `_register()` per row, and `_register()` published immediately:

```
stage one row -> _revision += 1 -> parcel_added.emit(id) -> EventBus.parcel_changed.emit(id)
```

So the first listener ran while only the first lot existed. A subscriber (the overlay, a HUD card,
a commit command, or any future consumer) that read `get_count()`, `get_revision()`,
`get_parcel(last_id)` or queried `parcel_at()` saw a partial registry, and one that mutated the
registry mid-loop acted on half a batch.

### 2. Fix

The per-row work is split into the two halves every insert path already needed, and the batch uses
them in separate phases:

```gdscript
# systems/zoning/ParcelManager.gd  (private)
func _register(index: int, parcel: ZoneParcel) -> bool   # stage -> announce, unchanged order
func _stage_parcel(index: int, parcel: ZoneParcel) -> bool
func _unstage_parcel(id: StringName) -> void
func _announce_registered(id: StringName) -> void        # revision + parcel_added + bus signal
```

`register_batch()` now runs three phases:

1. **Validate** all parcels (unchanged: non-null, non-empty id, unique against registry and batch,
   simple outline, area floor).
2. **Stage** every row (`assign_polygon` + `_stage_parcel`) and then every revision
   (`_revision += 1` and `_parcel_revisions[id] += 1` per lot, the same totals as before). The
   index is flagged dirty once. Nothing is published in this phase. The unreachable post-validation
   failure path now rolls staged rows back with `_unstage_parcel()` — no revision had been bumped
   yet, so a rollback is still a true no-op.
3. **Announce** in argument order: `parcel_added(id)` then `EventBus.parcel_changed(id)` per lot —
   the same two signals in the same order each single-parcel caller has always seen. The id list is
   copied before emitting, so a listener that mutates the registry cannot break the loop.

**Not `begin_batch()`/`end_batch()`:** that window only defers `_changed()`, and `_register()` never
routed through it — it emits `parcel_added` and `EventBus.parcel_changed` directly and bumps the
revision itself. Opening a window would have deferred neither, and *would* have deferred revision
bumps for every other caller, changing established single-parcel behaviour. Sharing the staging
halves instead keeps `add_parcel()`, `insert_parcel_at()`, `load_state()` and undo restores
bit-identical, which is what the regression asserts.

`remove_batch()` needed no change: it already erases every row (and records every original index)
before emitting `parcel_removed`, so its first listener already sees the fully removed registry and
a matching index.

### 3. What a listener sees now

At the **first** signal of a 50-lot batch registered after 5 existing lots:

| Observation | Value |
|---|---|
| `get_count()` | 55 (5 old + all 50 new) |
| `get_revision()` | previous + 50 (whole batch staged) |
| `get_parcel(last_batch_id)` / `get_parcel_index(last)` | present / 54 (argument order after the old rows) |
| `parcel_at(centre)` for every batch lot | 50 / 50 hits (index rebuilt once, complete) |
| `parcel_at` on a pre-existing lot | still resolves |
| signal order | `added:lot_00, changed:lot_00, added:lot_01, changed:lot_01, …` |

A listener that mutates during the announcements still removes/adds only complete rows; the
remaining announcements still name the staged ids. No reentrancy guard was added — the manager has
never had one, and this fix removes the partial-state window rather than changing that policy.

### 4. Tests added (in `tests/test_cp24_parcel_batch.gd`)

- `test_the_first_batch_callback_sees_the_complete_batch` — fills two dictionaries from the first
  `parcel_added` callback and the first `EventBus.parcel_changed` callback. Each snapshot records
  count, revision, the number of `parcel_at()` hits across all 50 lots, the last lot's presence and
  argument-order slot, and a pre-existing lot. 5 pre-existing lots make the index assertion prove
  both "batch complete" and "old rows kept".
- `test_batch_and_single_signals_keep_the_old_order` — pins the interleaved `added → changed` order
  for a batch in argument order, then proves `add_parcel()` still emits exactly
  `added → changed` with one revision bump, and that `insert_parcel_at()` (the undo restore path)
  emits the same pair and restores the recorded slot.

Counterfactual: with the old per-row publish, the first callback would have read
`get_count() == 6` (5 old + the announcing lot), revision `+1`, and 1/50 index hits, so the new
test fails on the old code rather than passing vacuously.

### 5. Commands and real results

| Command | Result |
|---|---|
| `bash scripts/check.sh` | **exit 0** — `check: 430 scripts, 0 parse failures` |
| `bash scripts/test.sh cp24_parcel_batch` | **exit 0** — `166 assertions, 0 failures` (was 146; +20 from the two regressions) |
| `bash scripts/test.sh test_zoning` | **exit 0** — `312 assertions, 0 failures` |
| `bash scripts/test.sh bc44_boundaries` | **exit 0** — `387 assertions, 0 failures` |
| `bash scripts/test.sh bc53_growth_policy` | **exit 0** — `280 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **exit 0** — `759 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | **exit 1** — `43,446 assertions, 7 failures`, all in `test_bc61_workflows :: test_templates_open_variants_layouts_save_and_place_exactly` (template / variant / colorway identity and the elevation duplicate — lane B's live-lot template work). `test_cp24_parcel_batch`, `test_zoning`, `test_cp21_session`, `test_p61_geometry`, `test_hud_binding`, `test_save` and `test_p61_migration` all pass. |

### 6. Known gaps

- The full gate is still red on lane B's template workflow (external, §5). Nothing in zoning,
  parcels or the save path fails.
- No reentrancy guard during announcements (see §3); a listener can still mutate the registry,
  it just cannot observe or act on a half-applied batch.
- `register_batch()` still returns only a boolean; CP4.1's reason-code gap from
  `CP2.4.followup.report.md` §4 remains open by design.
- The probes/screenshots from the follow-up are unchanged and were not re-run; this fix changes
  notification timing only, not geometry, styling or inspector rows.
