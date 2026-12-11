## CP5.1 follow-up — map normalisation, occupied parcel ids, windowed scenario 4

Lane **P** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
Grant honoured: `data/community/CommunityPlan.gd` map normalisation, the windowed harness under
wave-5 evidence, and the occupied-parcel-id rule. No git operation that changes the checkout was
run. The HUD overview hook stays CP5.4/release and was not touched.

### Files

| File | State | Change |
|---|---|---|
| `data/community/CommunityPlan.gd` | edited (granted) | `_plain_key_map()` / `_copy_key_map()` accept a historical scalar `StringName`/`String` id and read/write it as the canonical one-element array; canonical arrays are stored unchanged |
| `systems/community/commit/CommunityReviseCommand.gd` | edited | attribute-only lot changes are written **onto the existing parcel** (`_apply_attribute_rows`) instead of remove + re-register; the parcel id, its registration index and its building link survive; undo/redo write the stored before/after attribute values |
| `systems/community/commit/CommunityTransaction.gd` | edited | `gate_world()` drops the plan's **own** community polygon (and row) for a committed plan; without it every revision failed Gate 1 with "The area overlaps another community" |
| `systems/community/commit/PlanDiff.gd` | edited | added lots that the commit would skip (`parcel_row() == {}`) are not counted/built; removed lot rows carry their old outline; `_guard_lost_buildings()` names a building whose footprint no next lot contains (protection survives a generator re-key) |
| `tests/test_cp51_revise.gd` | edited | +3 tests: scalar map normalisation, adding a lot (charge/undo/redo), occupied parcel id on an attribute revision |
| `agent-runs/community-planner/wave-5/CP5.1.probe.gd` (+ `.uid`) | new | windowed scenario-4 harness (real `Main`, session, registry, roads, parcels, treasury, `CommandStack`) |
| `CP5.1.probe.log`, `CP5.1.committed.png`, `CP5.1.revised.png`, `CP5.1.undone.png`, `CP5.1.blocked.png` | new | harness log and four 1600×900 screenshots |

### 1. Historical scalar maps (the P1 request)

Saves written before CP5.1 stored one id per plan key, `key_to_parcel_ids: {"block_0/lot_0":
"parcel_3"}` (and the segment/node equivalents as `StringName`/`String`). `_plain_key_map()` only
looked at array values, so those ids were written back as `[]` and the next load lost them.

Now both the writer and the reader accept a scalar and produce the canonical list: a scalar becomes
`["parcel_3"]`, an existing array is copied id-for-id. No version bump is needed: old saves load
with their ids, and their next save is canonical.

`test_historical_scalar_key_maps_normalise_on_load_and_save` proves, for parcel, segment and node
maps: scalar in memory → array in the save → array with the same id on load → `hash_of(save)` is
byte-identical across `save → load → save`; and a canonical two-id array keeps both ids and its
byte hash.

### 2. Occupied parcel id on allowed attribute edits

A lot whose frontage street moved was previously rebuilt: the old parcel was removed and a new one
registered under a fresh id resolved from the same polygon. That orphaned `parcel.building_ids`
(the building's link) and changed the parcel id downstream code may key on.

`CommunityReviseCommand` now splits attribute-only rows (`lots.attributes`) from shape rows
(`lots.reshaped`): an attribute row is validated against the live parcel's outline (tolerance
0.05 m) and stored as `{zone, lot_key, garage, pinned, setbacks_m, frontage_dir, access_dir,
provenance}` before/after pair. On success, undo and redo the values are written straight onto the
same `ZoneParcel` and announced once through `ParcelManager.touch()`. Nothing is removed or
registered, so the id, the index, the building link and the plan's key→parcel map entry are
unchanged. Shape rows still re-register under the **existing** id (unchanged from CP5.1).

`test_occupied_parcel_keeps_its_id_on_an_attribute_revision`: commits the fixture, links
`bld_1` to the lot, revises with an attribute-only change (zone 0 → 1, street moved, same outline),
then asserts one parcel with the same id, the building link intact, the plan still mapping the key
to that id, and undo/redo restoring the old/new attribute on the same id.

### 3. Windowed scenario 4 — harness and result

```
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  -s res://agent-runs/community-planner/wave-5/CP5.1.probe.gd
```

**`CP51P: RESULT PASS` — 47 ok, 0 FAIL, exit 0.** Log: `CP5.1.probe.log`.

Real services throughout: `scenes/Main.tscn`, `GameState` mode, `CommunityRoot`, the live
`&"community_planner"` session, `CommunityRegistry`, `RoadService`, `ParcelManager`,
`EconomyManager`, `CommandStack`. The building's name/footprint view is a probe stub (the scene has
no building registry entry for it); the parcel link is the real `assign_building()`.

| Step | Observable |
|---|---|
| commit | 160 × 120 grid plan through the session: quote `7 055 803`, toast `Community built: 61 lots`, treasury charged exactly |
| edit | `EventBus.action_requested("edit_community:<id>")` opens the planner, `is_revision() == true`, revision base present |
| revise | split every lot (frontage 20 → 10 m): charge `3 601 942` against a full quote of `4 012 583`, lots `61 → 155`, one registry entry, same community id |
| undo | road graph byte-identical (segment/node ids included), the same 61 parcel ids, treasury exactly restored, registry back to the original plan |
| blocked reshape | clean built-lot fixture (same shape as `tests/test_cp51_revise.gd`, placed at (95, 95), well away from the generated community): one lot, `bld_probe_1` linked and named `Cedar House`, revision reshapes that lot → `_prepare_revision` counts `{lots_reshaped: 1, charge: 0}`, issues `[lot_holds_building, coverage_incomplete]` |
| refusal | `Lot 'block_0/lot_0' holds Cedar House; move or demolish it before reshaping the lot.` — no confirm published |
| no world change | registry, parcel id set, road fingerprint and treasury compared with a snapshot taken **immediately before** the refusal: all identical; the building link survived |

Screenshots: `CP5.1.committed.png` (built plan), `CP5.1.revised.png` (split lots), `CP5.1.undone.png`
(first plan restored), `CP5.1.blocked.png` (refusal on screen).

### 4. Deferred to CP5.3 (generator geometry, not a CP5.1 rule)

The first attempted blocked-reshape fixture changed the generated plan's lot size `20 → 22 m`.
The generator then emitted **two blocks stacked on top of each other**: `BlockExtractor` reported
`The lots do not cover block 'block_454a7453' (588.6% off)`, `lots_added: 50`, `lots_removed: 58`,
no reshape, and every block key changed (`block_03c58f51/...` at commit vs `block_7a51ba56/...` on
re-evaluation). That is a duplicate-block/coverage defect in regeneration, and it also means the
committed map's block keys do not survive a world-aware re-evaluation. It is not a built-lot rule
failure, so the acceptance harness uses the tested fixture above and the case is recorded for
**CP5.3** (incremental regeneration) with the numbers in this section.

CP5.1 protection was hardened so a re-key cannot silently drop a house: a removed lot row keeps its
old outline, and `_guard_lost_buildings()` blocks when a building footprint is inside an old lot but
no next lot (the Focus fix points at the old lot key). The headless reshape test still exercises
the key-stable path, where the issue names the building from the plan's parcel map.

### Commands run (exact exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 497 scripts, 0 parse failures` |
| `bash scripts/test.sh cp51_revise` | **0** | `170 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `859 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh cp41_commit` | **0** | `216 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` · `test.sh: OK` |
| windowed probe (above) | **0** | `CP51P: RESULT PASS` (47 ok, 0 FAIL) |

Targeted only; the integrator owns the full-suite gate.

### Remaining work, prioritised

1. **P1 — CP5.3:** the `20 → 22 m` regeneration duplicate block (588.6 % coverage on one block,
   `block_454a7453`; keys re-hashed) and the block-key instability it exposes for committed maps.
   The guard now refuses safely, but the generator should not produce overlapping blocks.
2. **P2 — lane H / CP5.4:** the overview hook (community rows with Resume/Edit/Delete, and swapping
   a community lot's card for `CommunityInspectTarget`) is unchanged and remains the release item.
3. **P2 — attribute edits on unbuilt lots** also go through the in-place path now (same code path,
   no extra risk); the delete announcement question from the CP5.1 report is still open.
4. **P3 —** `PlanDiff.signature()` still uses plan keys only. With the geometry guards a re-keyed
   revision is now refused instead of silently losing a building, so no change is required.

### Contract requests

None. `CommunityPlan`'s map helpers kept their names and return shapes (a scalar input now yields
the documented array); the session, diff and command APIs are unchanged and additive. The HUD
handoff stays outside this task.
