## CP4.1 review-fix — no ids before validation, one atomic publication, CP4.2/4.4/4.5 handoffs

Lane **P** · Wave 4 · `main` at `D:/projects/Blockscape`. No git mutation was run (read-only
`git status`). Writes: `systems/community/commit/CommunityTransaction.gd`,
`CommunityCommitCommand.gd`, `systems/community/CommunityPlannerSession.gd`,
`tests/test_cp41_commit.gd`, plus the delegated narrow additive staging APIs in
`systems/zoning/ParcelManager.gd` and `systems/roads/RoadBatchPlanner.gd`. `core/`, the HUD and
`RoadNetwork` are untouched.

### 1. Staging allocates nothing

`CommunityTransaction.prepare()` no longer calls `Ids.next()` and no longer stamps `plan.id`. It
returns **id-free parcel rows** (`{polygon, zone, lot_key, garage, pinned, setbacks_m,
frontage_dir, access_dir}`) instead of `ZoneParcel`s. `apply()` — the accepted execution — allocates
the community id (only when the plan has none) and one `Ids.next(&"parcel")` per row, after the
service checks and before the first write. A refused or cancelled confirm, a re-quote after a
stale revision, and a gate refusal therefore move neither the counters nor the draft.

If a later write fails, `_restore_ids()` puts the counter table back from the snapshot taken at the
top of `apply()` and clears a draft id it assigned. Since nothing else allocates inside that
window, rewinding cannot take an id from anyone.

### 2. One atomic publication, ordered so the first observer sees everything

| Step | Before this fix | Now |
|---|---|---|
| roads | `apply()` emitted `road_network_changed` before lots/registry/money | `apply_deferred()` writes silently, emissions off |
| parcels | `register_batch()` emitted `parcel_added`/`parcel_changed` per lot | `register_batch_deferred()` stages rows+revisions, no signal |
| registry | no signals (unchanged) | unchanged |
| treasury | `deduct()` emitted `transaction_posted` + `funds_changed` mid-commit | last **write**, so its signal is the first publication |
| publication | interleaved | `announce_batch(ids)` then `publish()` after the charge |

The first listener to run (`funds_changed`) already sees both streets, every node, the lot, the
registry row and the final balance. `redo()` uses `reapply_deferred()`/`register_batch_deferred()`
with the same order, so a redo is atomic too.

Rollback is now signal-free: roads `revert()` runs with emissions still suppressed, lots are taken
back with `remove_batch_deferred()`, and `cancel_publish()` drops the owed notification. A listener
therefore never sees an add it must later un-see.

Additive signatures (delegated, no existing signature changed):

```gdscript
# systems/roads/RoadBatchPlanner.gd
func apply_deferred(edges: Array[Dictionary]) -> Dictionary
func reapply_deferred(after_state: Dictionary) -> bool
func publish() -> void
func cancel_publish() -> void

# systems/zoning/ParcelManager.gd
func register_batch_deferred(parcels: Array[ZoneParcel]) -> bool
func announce_batch(ids: Array[StringName]) -> void
func remove_batch_deferred(ids: Array[StringName]) -> Array[ZoneParcel]
```

`register_batch()`/`remove_batch()`/`apply()`/`reapply()` keep their exact old behaviour and
signature (`register_batch` still announces every row, `apply` still emits one coalesced
`road_network_changed`); only the `*_deferred` variants stay quiet. That is asserted directly.

The transaction falls back to the old announcing calls when a service has no deferred API, so an
older fake or an out-of-tree service still commits, just without the ordering guarantee.

### 3. Failure injections (explicit)

All in `tests/test_cp41_commit.gd`, against real services:

1. **Failure after the roads are built** (`RefusingParcels`, now deferred-capable, so the failure
   lands inside a silent attempt): road graph `var_to_str(_net.capture_state())` byte-identical,
   `Ids.snapshot()` identical, `plan.id == &""`, **0** `parcel_changed`, **0**
   `road_network_changed`, **0** `funds_changed`, registry 0, treasury `START_BALANCE`,
   `CommandStack.get_undo_count() == 0`.
2. **Cancelled / rejected quote**: opening the confirm, re-opening it, a mismatched
   `quote_revision` and a gate refusal each leave `Ids.snapshot()` unchanged, `plan.id` empty, the
   registry empty and the treasury untouched.
3. **First observer**: a listener records the world on its first signal — `funds_changed` arrives
   before `parcel_changed` and `road_network_changed`, and at that moment segments 2, nodes 3,
   parcels 1, registry 1, balance `START - QUOTE`.
4. **Stale quote** (unchanged test) and **insufficient funds** (unchanged test) still refuse with
   the world untouched.

### 4. CP4.2 / CP4.4 / CP4.5 handoffs

- **Adopted existing roads (CP4.2).** `_road_edges()` no longer drops `source == &"existing"` rows:
  they ride in the batch marked `existing`, and `RoadBatchPlanner` neither rebuilds nor charges
  them. A committed plan's `key_to_segment_ids["g:ext"]` names the adopted segment (from
  `existing_segment_id`), and the treasury is charged only the evaluator's quote. Test:
  `test_adopted_roads_are_mapped_not_rebuilt_or_charged` seeds a real segment, commits a plan with
  one adopted edge, and asserts 3 segments after (2 new + 1 adopted), byte-identical adopted
  control points, and exactly `QUOTE_CENTS` charged.
- **`keep_draft` (CP4.4).** An accepted keep now stores the draft and closes through the ordinary
  path (`request_close()`), so the session is inactive; a refused keep (nothing to save, no
  registry) returns `false` and leaves the planner open for more editing. The HUD was not touched.
- **Presets (CP4.5, CR-CP4.5-a).** `_apply_preset` now calls the delivered seam
  `PresetLibrary.apply_to_plan(plan, id)` whenever the open plan has three or more edges, instead
  of `plan_snapshot()` + `load_plan()`: only the preset's parameters and its missing zones are
  written, so the boundary, entries, authored zones, `overrides` (pins), `manual_counter` and the
  `key_to_*` maps survive. The previous snapshot is pushed to history first, so the whole preset is
  exactly one Ctrl+Z, and one `session.undo()` restores it. A session with no drawn plan (or fewer
  than three edges) still loads `plan_snapshot()` as the canonical start. Regression:
  `test_preset_merge_keeps_zones_and_pins_through_undo` (loads `town_centre`, adds a pin record,
  applies `garden_suburb` through the session intent, then asserts the pinned record and authored
  zones survive and that one undo restores the town zone set).

### 5. Checks run (exact exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/test.sh cp41_commit` | **0** | 216 assertions, 0 failures |
| `bash scripts/test.sh cp21_session` | **0** | 229 assertions, 0 failures |
| `bash scripts/test.sh architecture` | **0** | 813 assertions, 0 failures |
| `bash scripts/test.sh cp44` | **0** | 145 assertions, 0 failures |
| `bash scripts/test.sh cp45` | **0** | 916 assertions, 0 failures |
| `bash scripts/test.sh zoning` | **0** | 312 assertions, 0 failures |
| `bash scripts/test.sh cp23` | **0** | 260 assertions, 0 failures |
| `bash scripts/test.sh cp24` | **0** | 166 assertions, 0 failures |
| windowed probe, 1600×900 | **0** | `RESULT PASS`, 40 ok / 0 FAIL |

The windowed probe is the same real-Main scenario as before, re-run against this code:
`agent-runs/community-planner/wave-4/CP4.1.reviewfix.probe.log`, same quote `7 055 803 c`,
`20 000 000 → 12 944 197`, 34 segments / 54 nodes / 61 parcels, undo to the cent, redo with
identical segment, node and parcel ids, plus the fresh screenshots `CP4.1.commit-confirm.png` and
`CP4.1.committed.png`.

### 6. Still open (prioritised)

1. **P1 — `community_planner_hud.gd:2044` `_is_falsey`** still throws `Dictionary == bool` once per
   issue row (31 runtime errors in the new probe log). Commit works; the review card's row layout
   aborts where it calls it. CP4.4 grant.
2. **P1 — preset radii vs Gate 3.** Shipped presets still quote 60 m avenue arcs against a 7–9 m
   authored curve; unchanged by this fix.
3. **P2 — announced-but-failed redo.** If a redo fails *after* `deduct()` (not reachable with a
   valid quote and a stable registry), the refund signal would be the observer of a rollback. The
   pre-checks make it unreachable; a transactional treasury API would close it for good.
4. **P3 — `to_dict()` parcel ids** are empty until `execute()` has run; a command serialised before
   execution names no lots. Documented in the command.

### Contract requests

None. Every new name is additive in a delegated file; no frozen signature changed, `core/` is
untouched, and the only behavioural changes are the three handoffs above.
