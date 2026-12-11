# SAVE-REVIEW — scenario-3 map checks compare canonical payloads

Scope: apply the narrow QA-only fix to the two scenario-3 reload-map checks in
`tests/test_cp55_repro.gd`. No production file, save format or in-memory type was changed; QA's
other fixtures and assertions are untouched. No git writes.

**Result: `cp55_repro` now runs `135 assertions, 3 failures`, and the three remaining failures are
all scenario 2 (the known alley-depth geometry issue).** The two scenario-3 reload-map assertions
pass, including exact key/value arrays and id resolution against both reloaded providers.

## 1. What changed in the test

`tests/test_cp55_repro.gd`, scenario 3 only:

* The before/after values are now the **plan provider's canonical payload**
  (`to_snapshot().get("key_to_segment_ids")` / `"key_to_parcel_ids"`), not
  `var_to_str()` of the in-memory maps. Snapshots are already String-keyed plain data, so the
  comparison no longer depends on whether the live side is String-keyed and the reloaded side
  StringName-keyed.
* Checks, in order:
  1. `var_to_str(keys)` before vs after — keys survive **in order**.
  2. `var_to_str(map)` before vs after — exact key/value arrays and their order.
  3. `check_eq(map_after, map_before)` — dictionary equality, key for key.
  4. Same three for the parcel map.
* Ids are then resolved from the providers that actually reloaded:
  * every street id via `_net.get_segment(StringName(id)) != null` (the fresh `RoadNetwork`
    installed before `apply_save`);
  * every parcel id via `_parcels.get_parcel(StringName(id)) != null` (the `ParcelManager` cleared
    before the load).
* Added helper `_map_ids(map)` to flatten a canonical map's ids in map order for the loops.

No assertion was loosened: the canonical string comparison is stricter than `var_to_str()` on the
in-memory maps (it also normalises the key type), and the id-resolution checks are new.

## 2. Exact run

```
bash scripts/test.sh cp55_repro
```

Log: `save_review_cp55_repro.log` (0 `SCRIPT ERROR` lines).

```
tests: 135 assertions, 3 failures
FAIL  test_scenario_two_rear_alley_commit :: scenario 2: rear alleys carve at least one alley block
FAIL  test_scenario_two_rear_alley_commit :: scenario 2: at least one lot fronts from an alley
FAIL  test_scenario_two_rear_alley_commit :: scenario 2: a committed lot reports garage = rear_alley
```

`scenario 3: quote=3815458 requoted=3815458` still passes, as do the entries and the street/parcel
map assertions. The assertion count moved 50 → 135 because the two map checks now cover every key
and every id.

## 3. Remaining failures (unrelated, not touched)

All three are scenario 2's alley carve: the block has no alley block, no lot fronts an alley and no
committed lot reports `rear_alley`. This is the geometry issue in `GEOMETRY-FIX.report.md` §5
(block frontage stored as holes → `AlleyCarver` accepts street × boundary and refuses
`alley_too_shallow`). Fixture discovery belongs to QA; no geometry file was edited here.

## 4. Why no production change

`SAVE-HANDOFF.report.md` showed the two providers preserve everything: identical ids, identical
order, identical contents, `deep_equal=true`, and every id resolves after reload. Only
`var_to_str()` differed, because commit stores `String` keys and load restores `StringName` keys.
Changing the save format or normalising the in-memory types to satisfy a text comparison would be a
larger, riskier change for no behavioural gain; the test now compares the canonical payload the save
actually carries.
