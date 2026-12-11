# CP1.1 — Review-fix: snapshot purity and independent copies

- **Outcome:** PASS. Finding fixed in-lane; targeted suite green. No git mutation; no sibling file
  touched.

## Finding (confirmed)

`PlanParams.copy_plain()` recursed through Dictionary and Array but **passed every other value
through unchanged**. `CommunityPlan.to_snapshot()` reaches it from two places that accept caller
data:

- `_plain_overrides(overrides)` — override records and their arbitrary `meta` payloads;
- `CustomZonePlan.to_dict()` → `params` — custom-zone parameters.

So an Object/Resource, Callable, Signal or RID value, or an Object dictionary key, could appear in
a snapshot, violating `to_snapshot() -> Dictionary` "plain data only, no Object or Resource
anywhere, recursively" (DESIGN §12, contract §5b). `duplicate_plan()` and `from_snapshot()` shared
the same helper, so the same input also reached reload and duplicate paths.

## Fix (`data/community/PlanParams.gd`)

- New `PLAIN_TYPES` whitelist: `null`, bool, int, float, String/StringName, NodePath, Vector2/2i,
  Vector3/3i, Vector4/4i, Rect2/2i, Transform2D/3D, Plane, Quaternion, AABB, Basis, Projection,
  Color. Packed arrays stay supported (handled structurally, duplicated).
- `copy_plain()` is now a whitelist enforcer:
  - supported values are copied unchanged (vectors, packed polygons, plain keys — nothing is
    discarded);
  - a **value** outside the whitelist becomes `null`, so the containing record keeps its key and
    shape instead of silently losing fields;
  - a **dictionary key** outside the whitelist is dropped (an Object can never be a snapshot key);
  - nesting deeper than `MAX_PLAIN_DEPTH = 32` truncates to `null`, so a cyclic or absurdly deep
    payload terminates instead of overflowing the stack.
- Packed arrays are detected across the contiguous `TYPE_PACKED_BYTE_ARRAY … TYPE_PACKED_VECTOR4_ARRAY`
  range and duplicated, so a copy never aliases the source.
- New public predicates `is_plain_value(value)` and `is_packed_array(value)` document and expose
  the rule (CP2.2 can assert on it).
- **No schema change:** snapshot/save key sets, field names and supported metadata are unchanged.

## Tests (`tests/test_cp11_plan_data.gd`)

- `test_snapshot_enforces_plain_data_in_malformed_nested_input` — injects, into a zone's params and
  an override's `meta`: an Object value, a Callable, a Signal (`Node.tree_exited`), an RID, an
  Object dictionary key, and an Object/Callable nested two levels inside arrays/dictionaries. The
  recursive walker also inspects **keys**; it asserts no impure node anywhere. It additionally
  asserts the sanitised data keeps its shape and supported content: nested `Vector2`/`Vector3`,
  a vector inside an array, a `PackedVector2Array` polygon, a supported `Vector2` **key**, nested
  override metadata (`{"deep": true}`, `["kept"]`), and that each impure field is present with a
  `null` value. A `from_snapshot()` round-trip of this sanitised snapshot is asserted identical.
- `test_snapshot_and_duplicate_are_independent_copies` — mutates the snapshot's nested params,
  nested arrays and override metadata, then asserts the plan is untouched; mutates the plan after
  taking a snapshot and asserts the earlier snapshot is untouched; mutates `duplicate_plan()`'s
  nested params, arrays and override metadata and asserts the original is untouched.
- Existing purity test (`_first_object` walker) and all earlier tests keep passing.

The walker checks every leaf and key, so the previous pass-through would have reported a path for
each injected Object/Callable/Signal/RID; the `null`-value assertions pin the new behaviour.

## Evidence

| Command | Result |
|---|---|
| `bash scripts/test.sh cp11_plan_data` | `364 assertions, 0 failures`, exit 0 (was 363 with 1 failure after the walker initially mis-classified a packed array — fixed in the test; 340 before this round) |
| `bash scripts/test.sh architecture` / `bash scripts/check.sh` / `bash scripts/test.sh` | NOT RUN — targeted round by instruction; only `data/community/PlanParams.gd` and the CP1.1 test changed, architecture rule untouched |
| Windowed | NOT APPLICABLE (headless data task) |

## Callers checked

`copy_plain` is used only by `CommunityPlan` (`_plain_overrides`, `_plain copy`, `duplicate_plan`)
and `CustomZonePlan` (`to_dict`, `from_dict`, `duplicate_own`); no `systems/` or `ui/` file calls
it, so the stricter semantics change no sibling lane's behaviour. Malformed objects are planner
bugs; they are now neutralised rather than propagated.

## Sibling failures (unchanged, not touched)

CP1.4 `LotTiler.gd` parse errors, CP1.2 `test_cp12_arc_edges.gd` (duplicate `turn`, two failing arc
assertions), CP1.5 `ui/community/community_planner_hud.gd` (`Tokens.TEXT_MUTED`) still block the
whole-project gates and stay with their owners.

## Remaining work

1. CP2.1/CP2.2 to keep passing only plain data into this API (an impure field now silently becomes
   `null`; the debug HUD can assert with `PlanParams.is_plain_value`).
2. If a future override kind legitimately needs another Variant type, add it to `PLAIN_TYPES` with a
   comment naming the record kind — that is the one place the snapshot contract is defined.
