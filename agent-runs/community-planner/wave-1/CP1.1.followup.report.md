# CP1.1 — Follow-up round: report

- **Outcome:** PASS. Targeted suite green after the change; no other lane touched.
- **Scope:** CP1.1 only — saved-plan fixture hardening (report item #7) plus a signature audit of
  the #4–#6 handoff recommendations. No git mutation; no sibling file edited.

## Change made (inside the grant)

`tests/test_cp11_plan_data.gd`:

- `_square_plan()` now seeds **all three** committed maps with **two plan keys each and two or
  three ids per key** (segments 3+2, nodes 2+2, parcels 3+2), so a save that flattens, dedupes or
  swaps an id array cannot pass by accident. `manual_counter` stays 4.
- New test `test_second_save_round_trip_keeps_every_id_and_counter`:
  save → load → **save → load**, then asserts the second save equals the first, each map keeps
  every key and every id in order, the counter is unchanged, and
  `CommunityKeys.next_manual_key()` returns `m:5` (continues from the loaded counter, not from
  zero). `CommunityPlan.last_warnings` is asserted empty on both loads.
- `test_snapshot_round_trip_is_exact` now compares the restored segment ids against the fixture
  itself instead of a hardcoded two-id list.

## Evidence

| Command | Result |
|---|---|
| `bash scripts/test.sh cp11_plan_data` | `340 assertions, 0 failures`, exit 0 (was 316) |
| `bash scripts/test.sh architecture` | NOT RUN this round — data/CHANGES only in `tests/`; the previous round's 690/0 still stands |
| `bash scripts/check.sh`, `bash scripts/test.sh` | NOT RUN this round (targeted-only round); sibling failures listed below are unchanged and owned by their lanes |
| Windowed | NOT APPLICABLE (headless data/format task) |

## Handoff audit (#4–#6) — exact existing signatures

Verified in the tree at this revision. "Mine" = shipped by CP1.1; "exists" = present in another
lane's file; "DESIGN" = contract text only, no file yet.

**#4 CP2.1 (session, tool, registry)**

- Mine, exact: `PlanRecords.validate(record: Dictionary) -> String`; `PlanRecords.kinds() ->
  Array[StringName]`; `CommunityPlan.to_save_dict() -> Dictionary` (`version: 1`);
  `CommunityPlan.from_save_dict(d: Dictionary) -> CommunityPlan`;
  `CommunityKeys.next_manual_key(plan: Variant) -> StringName`.
- Exists, exact: `SaveService.register_provider(id: StringName, node: Node)` (`core/SaveService.gd:70`).
- Exists, exact: the HUD host binds a session only when it has `get_planner_snapshot` and
  `request_planner_action` and the `planner_state_changed` signal
  (`ui/community/community_planner_hud_host.gd:28-29`).
- DESIGN §11 only (no file yet): `ctx.apply_edit(record: Dictionary, label: String) -> bool`,
  `ctx.preview_edit(record: Dictionary) -> void`, provider id `&"communities"`,
  `CommunityRegistry.get_communities/get_community/community_at/add/remove/replace`.
- **Recommendation:** call `PlanRecords.validate()` as the first statement of `apply_edit()` and
  refuse with its reason; persist with `to_save_dict()`/`from_save_dict()` unchanged (my dict is
  already plain and versioned); allocate manual keys only via `next_manual_key(plan)` so the
  counter survives the save. The HUD reads `snapshot["params"]` (Dictionary) and
  `snapshot["param_specs"]` (`Array` of ToolOption-shaped dicts `{id, label, kind, value,
  min_value, max_value, step, options, unit}`, kinds `toggle|slider|select|stepper|button` —
  `ui/community/planner_param_row.gd:4-15`). `PlanParams.param_ranges()` is **not** that shape;
  the session must convert it, keyed by `PlanParams.param_keys()`.

**#5 CP2.2 (preview pipeline)**

- Mine, exact: `CommunityPlan.to_snapshot() -> Dictionary` (no Object/Resource, no `version` key —
  a save dict is distinguishable by `version`).
- Exists, exact: `TerrainService.sample_height_grid(rect: Rect2, step: float) ->
  PackedFloat32Array` (`systems/terrain/TerrainService.gd:129`).
- DESIGN §10 only (no file yet): `PreviewPipeline.submit(snapshot: Dictionary) -> int`,
  `evaluate_now(snapshot) -> Dictionary`, `get_latest() -> Dictionary`,
  `signal result_ready(revision: int, result: Dictionary)`;
  `PlanEvaluator.evaluate(snapshot, previous := {}) -> Dictionary`.
- **Recommendation:** add `profile_table`, `terrain_grid` and `world` as sibling keys of my
  snapshot dict (do not nest it under a new key); sample the terrain grid on the main thread and
  pass heights as plain data, so the whole dict stays worker-safe.

**#6 CP2.5 (zones)**

- Mine, exact: `CustomZonePlan.default_params(category_value: int) -> Dictionary`,
  `CustomZonePlan.param_ranges(category_value: int) -> Dictionary`,
  `CustomZonePlan.zone_value(category_value: int) -> int`,
  `CustomZonePlan.category_name(category_value: int) -> String`.
- DESIGN §10 / CP2.5 prompt only (no file yet): `ZoneCarver.carve(blocks, zones)`,
  `ZoneLayouts.layout(zone, street_graph)`.
- **Recommendation:** zone setbacks are the scalar keys `setback_front_m`, `setback_side_m`,
  `setback_rear_m`; build the §6.5 `setbacks_m = Vector3(front, side, rear)` yourself. Do not pass
  a zone's params dict where `PlanParams` is expected — the key sets differ per category.
  Residential zone `pattern` uses the same values as `PlanParams.PATTERNS`, so reuse that constant
  for validation; enum values in zone params are `StringName`.

## Sibling failures (unchanged, not touched)

Not re-run this round by instruction; they remain owned by their lanes and still block the
whole-project gates: CP1.4 `systems/community/generation/LotTiler.gd` parse errors (5 inference
errors, missing `FrontageLoop.cyclic_delta_dummy()`), CP1.2 `tests/test_cp12_arc_edges.gd`
(duplicate `turn` at line 138; two failing arc assertions), CP1.5
`ui/community/community_planner_hud.gd` (`Tokens.TEXT_MUTED` at lines 521/1106).

## Remaining work

1. CP2.1 to consume this API as recommended (validate → apply → one history entry).
2. CP2.2 to extend the snapshot with its three context keys and keep it plain.
3. CP2.5 to read zone defaults/ranges/values instead of re-typing SPEC §5.
4. CP1.2/CP1.4/CP1.5 to clear their own gate failures; then the integrator runs the full suite and
   the windowed planner check (CP2.1/CP2.2).
