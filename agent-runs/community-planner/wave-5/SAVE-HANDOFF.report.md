# SAVE-HANDOFF — CP5.5 scenario-3 reload-map diagnostic

Owner: independent save diagnostic (read-only). No production or QA test was edited and nothing
was wired; the fix below is a recommendation for the save/community owners. No git writes.

**Verdict: neither reissued IDs nor missing IDs, and not dictionary order.** The two failing
assertions compare `var_to_str()` output, and the only difference is the **key Variant type**:
a live committed plan's maps are `String`-keyed (`{ "g:link:0": [...] }`), while a reloaded plan's
maps are `StringName`-keyed (`{ &"g:link:0": [...] }`). Godot prints the `&` prefix, so the strings
differ while the dictionaries are `==`-equal. The id arrays, their order and their contents are
identical, and every reloaded id resolves in the reloaded road network.

---

## 1. Reproduction (read-only)

```
bash scripts/test.sh cp55_repro
```

`tests: 50 assertions, 5 failures` (`save_handoff_cp55_repro.log`). Three failures are scenario 2
(geometry/alley, outside this diagnostic). The two in scope:

```
FAIL scenario 3: the committed street map survives the reload
FAIL scenario 3: the committed parcel map survives the reload
```

The failure text is decisive — every key is present, in the same order, with the same ids:

```
got  { &"g:link:0": Array[StringName]([&"seg_7"]), ... }
want {  "g:link:0": Array[StringName]([&"seg_7"]), ... }
```

`got`/`want` differ only in the `&` on the key. The assertion is
`check_eq(var_to_str(stored.key_to_segment_ids), segments_before)` in
`tests/test_cp55_repro.gd` (same shape for parcels).

## 2. Standalone probe (kept in this report dir)

```
godot --headless --path . res://agent-runs/community-planner/wave-5/save_map_probe.tscn
```

Log: `save_map_probe.log`. It drives the two providers' own entry points
(`CommunityRegistry.save_state()/load_state()`, `RoadNetwork.capture_state()/apply_state()`) with
maps in exactly the commit-time shape and prints types, order, equality and lookups:

```
PROBE key_to_segment_ids before_keys=String after_keys=StringName
PROBE key_to_segment_ids before_ids=StringName after_ids=StringName
PROBE key_to_segment_ids order_preserved=true
PROBE key_to_segment_ids semantic_equal=true var_to_str_equal=false deep_equal=true
PROBE key_to_segment_ids first_key=g:link:0 StringName_lookup=true String_lookup=true
PROBE key_to_parcel_ids before_keys=String after_keys=StringName
PROBE key_to_parcel_ids order_preserved=true semantic_equal=true var_to_str_equal=false deep_equal=true
PROBE roads segment_preserved=true node_preserved=true
PROBE roads captured_segment_id=seg_1
PROBE envelope created_at=1234 version=2 section=true provider_version=1
```

Readings:

* **Order** is preserved (`order_preserved=true`); `_plain_key_map()` and `_copy_key_map()` both
  iterate `source.keys()` in insertion order.
* **IDs** are identical and typed `StringName` on both sides. The probe's `deep_equal=true` is
  Godot's own `==`, which treats `"k"` and `&"k"` as equal keys; only `var_to_str()` shows the
  difference.
* **Lookups survive**: `after.has(&"g:link:0")` and `after.has("g:link:0")` are both true, so no
  consumer breaks because of the type.
* **Roads provider**: `RoadNetwork.apply_state()` restores `segment.id = id` from the saved state and
  calls `Ids.observe()` to bump counters; it never reissues. `seg_1` and `node_1` survive and the
  plan's mapped ids resolve.
* **Envelope**: `SaveGame.created_at` is written by `SaveService.collect_save()` and never read by
  `apply_save()`/`_check_provider_versions()`; the load path only reads `sections` and
  `provider_versions`. The timestamp plays no part in the failure.

## 3. Where the asymmetry comes from

| Step | Code | Key type |
|---|---|---|
| Commit stores maps | `CommunityTransaction._copy_map()` (`stored.key_to_segment_ids = _copy_map(road_state.get(...))`, also `stored.key_to_parcel_ids = _parcel_key_map(parcels)`) | `String` keys, array element type as produced (StringName here) |
| Save | `CommunityPlan.to_save_dict()` → `_plain_key_map()` | `String` keys, `String` ids (canonical plain data) |
| Load | `CommunityPlan.from_save_dict()` → `_read_key_map()` → `_copy_key_map()` | `StringName` keys, `Array[StringName]` ids |
| Undo / draft duplicate | `CommunityPlan.duplicate_plan()` → `_copy_key_map()` | `StringName` keys |

So the committed plan **in memory** is the odd one out: commit uses `String` keys, while duplicate,
undo and load all produce `StringName` keys. `CommunityReviseCommand._copy_map()` has the same
`String`-key shape.

## 4. Recommended fix (owner-only wiring)

**Preferred — normalise at the producer, not the test.** Make commit write the same shape that load
and `duplicate_plan()` already produce:

* `CommunityTransaction._copy_map()`: `out[StringName(str(key))] = ids` with
  `Array[StringName]` ids (reuse `CommunityPlan._copy_key_map()` semantics), so
  `stored.key_to_segment_ids` / `key_to_node_ids` / captured undo state are StringName-keyed.
* `CommunityReviseCommand._copy_map()`: same change (it feeds revisions and undo).
* `_parcel_key_map()` already stores `[String(parcel.id)]` arrays; leave the save-facing conversion
  to `_plain_key_map()`.

With that, a live committed plan and a reloaded plan compare identically under `var_to_str()` and no
consumer has to care which side of a save it is on.

**Alternative (QA-owned, narrower):** compare semantic maps instead of serialized text, e.g.
`var_to_str(stored.to_snapshot().get("key_to_segment_ids"))` on both sides (snapshots are already
`String`-keyed), or a helper that sorts and joins `key:id` pairs. That makes the assertion pass
without changing production, but leaves the two in-memory key types in the codebase.

Do **not** change `_plain_key_map()` to keep StringName keys: the save format is deliberately plain
String data (ADR-009/contract §5b), and changing it would break older saves.

## 5. Limitations

* The probe uses a synthetic 4-edge plan and two synthetic maps; it does not re-run the S3 commit
  itself. The real S3 log's `got`/`want` blocks already show the same key-type difference, and the
  probe reproduces the exact normalisation path.
* Scenario 2's three failures are the known alley-depth geometry issue (GEOMETRY-FIX §5) and are out
  of scope here.
* `SaveService` registration order was not exercised through `collect_save()` in the probe (the
  registry and road providers were driven directly); the envelope finding is from the probe plus
  `SaveService.apply_save()`'s code path, which reads only sections and versions.
