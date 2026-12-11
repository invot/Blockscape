# CP1.1 — Community plan data model and save format: report

- **Outcome:** PASS. Targeted suite and architecture gate are green; the whole-project parse/suite
  gates currently fail only on three other Wave 1 lanes' files (details below, retried once).
- **Checkout:** `main`, shared with other Wave 1 agents. No branch, worktree, commit, tag or stash.
  Uncommitted edits outside `data/community/**` and `tests/test_cp11_plan_data.gd` were left untouched.
- **Note:** HEAD moved during the run (`e7ae5e0 "finish builder"`): it now contains
  `data/community/CommunityEdge.gd`, `EntryNode.gd` and `PlanParams.gd` as first written. The
  working copy of `EntryNode.gd` differs from HEAD by one line (enum clamp). This agent performed
  no git mutation.

## Files created (all inside the grant)

- `data/community/CommunityEdge.gd` — edge handle: `start`, `end`, `curve_t` ∈ [0.15, 0.85],
  `bulge_h`; `sanitise()` (0.25 m straight-snap, non-finite reset), `get_length()`,
  `to_dict()`/`from_dict()`, `duplicate_own()`.
- `data/community/EntryNode.gd` — `id`, `edge_index`, `t_along_edge` ∈ [0, 1], `mode` {ROAD, BIKE,
  WALK}, `external_kind` {&"", &"node", &"segment", &"community"}, `external_id`; `sanitise()`,
  `is_linked()`, dict round-trip, `duplicate_own()`.
- `data/community/PlanParams.gd` — all 15 DESIGN §6.1 keys with defaults and `param_ranges()`
  (`[min,max]` numeric, allowed values for enums, `[]` unconstrained); `sanitise()`,
  `to_dict()`/`from_dict()`, `param_keys()`, `default_dict()`, `duplicate_own()`,
  `copy_plain()` (shared recursive plain-data copy). `grid_angle_deg` uses
  `AUTO_GRID_ANGLE = -1.0` for DESIGN's "auto".
- `data/community/CustomZonePlan.gd` — `key`, `category` {RESIDENTIAL, COMMERCIAL, PARK, CIVIC},
  `edges`, `params`; `default_params(category)`, `param_ranges(category)` (SPEC §5 in metric, feet
  named on every line), `zone_value(category)` read from a constant table matching
  `ZoneParcel.Zone` by name (RES 0, COM 1, CIVIC 2, PARK 4), `sanitise()`, dict round-trip,
  `duplicate_own()`.
- `data/community/CommunityCosts.gd` — `BASE_LOT_SURVEY_CENTS 12_500`, `JUNCTION_CENTS 45_000`,
  `TRENCH_CENTS_PER_M 1_800`, `EARTHWORK_CENTS_PER_M3 450`, `PATH_CENTS_PER_M 1_216`, with the
  calibration reasoning in the header against `RoadProfile.recompute_cost()` (`street` profile =
  4 072 c/m; a 120-lot / 1 km plan quotes ≈ 10.6 M c, ~2.6× the raw street cost).
- `data/community/CommunityKeys.gd` — `generated(prefix, parts)` (`g:grid:r3:c2`),
  `manual(index)` (`m:17`), `next_manual_key(plan)` (increments the plan counter),
  `is_generated()`/`is_manual()`.
- `data/community/CommunityPlan.gd` — `id`, `name`, `edges`, `entries`, `params`, `zones`,
  `overrides: Array[Dictionary]`, `manual_counter`, `is_committed`, `is_draft`,
  `key_to_segment_ids` / `key_to_node_ids` / `key_to_parcel_ids`; `to_snapshot()`,
  `from_snapshot()`, `to_save_dict()` (`version: 1`), `from_save_dict()`, `duplicate_plan()`,
  `is_closed()`, `sanitise()`, `static last_warnings`.
- `data/community/PlanRecords.gd` — `validate(record) -> String` table for all 23 §6.6 kinds
  (5 streets, 7 stations, 3 gaps/alleys, 2 lots, 6 plan-level), `kinds()`, `is_known()`.
- `tests/test_cp11_plan_data.gd` — 18 tests, 316 assertions.
- Generated sidecars inside the grant: 9 × `.uid` (one per `.gd` above).

No `@tool`, no UUID, no `res://systems/` or `res://ui/` reference in `data/community/**`
(architecture gate confirms).

## Commands (observed, after edits)

| Command | Result |
|---|---|
| `bash scripts/test.sh cp11_plan_data` | `316 assertions, 0 failures`, exit 0 |
| `bash scripts/test.sh architecture` | `690 assertions, 0 failures`, exit 0 — no `data/` import violation |
| `bash scripts/check.sh` | exit 1 — 3 parse failures, none in this grant (see below). Retried once, same three |
| `bash scripts/check.sh res://<each of the 9 files>` | exit 0 for all 9 |
| `bash scripts/test.sh` | `39847 assertions, 2 failures`, exit 1 — both in `test_cp12_arc_edges.gd` (CP1.2); CP1.1's 316 assertions pass inside the same run |
| Windowed check | **NOT APPLICABLE** — headless data/format task, no scene, no rendering |

Shared-gate failures and their owners:

- `systems/community/generation/LotTiler.gd` (CP1.4) — 5 "cannot infer type" parse errors and
  `FrontageLoop.cyclic_delta_dummy()` not found.
- `tests/test_cp12_arc_edges.gd` (CP1.2) — duplicate `turn` variable at line 138 in the parse pass;
  in the runnable suite, `test_insert_vertex_preserves_shape` (0.2113 m > 0.05 m) and
  `test_delete_vertex_heals_straight` (healed edge ends at (0, 20), wants (20, 20)).
- `ui/community/community_planner_hud.gd` (CP1.5) — `Tokens.TEXT_MUTED` missing (lines 521, 1106),
  which also blocks `community_planner_hud_host.gd` and `test_cp15_hud.gd`.

## Interface handoffs (exact, for CP1.2-CP1.5, CP2.x and Wave 3)

```gdscript
# data/community/CommunityEdge.gd
func sanitise() -> void
func get_length() -> float
func to_dict() -> Dictionary
static func from_dict(d: Dictionary) -> CommunityEdge
func duplicate_own() -> CommunityEdge
const CURVE_T_MIN := 0.15; const CURVE_T_MAX := 0.85; const STRAIGHT_SNAP_M := 0.25

# data/community/EntryNode.gd
enum Mode { ROAD, BIKE, WALK }
func sanitise() -> void
func is_linked() -> bool
func to_dict() -> Dictionary
static func from_dict(d: Dictionary) -> EntryNode
func duplicate_own() -> EntryNode

# data/community/PlanParams.gd
const AUTO_GRID_ANGLE := -1.0
const PATTERNS: Array[StringName]; const GARAGES: Array[StringName]; const KEYS: Array[StringName]
func sanitise() -> void
func is_grid_angle_auto() -> bool
func to_dict() -> Dictionary
static func from_dict(d: Dictionary) -> PlanParams
static func default_dict() -> Dictionary
static func param_ranges() -> Dictionary
static func param_keys() -> Array[StringName]
func duplicate_own() -> PlanParams
static func copy_plain(value: Variant) -> Variant

# data/community/CustomZonePlan.gd
enum Category { RESIDENTIAL, COMMERCIAL, PARK, CIVIC }
const CATEGORY_NAMES: Array[String]
const ZONE_BY_CATEGORY: Dictionary            # Category -> ZoneParcel.Zone value
static func zone_value(category_value: int) -> int
static func category_name(category_value: int) -> String
static func default_params(category_value: int) -> Dictionary
static func param_ranges(category_value: int) -> Dictionary
func sanitise() -> void
func to_dict() -> Dictionary
static func from_dict(d: Dictionary) -> CustomZonePlan
func duplicate_own() -> CustomZonePlan

# data/community/CommunityCosts.gd  (all const int cents)
BASE_LOT_SURVEY_CENTS; JUNCTION_CENTS; TRENCH_CENTS_PER_M; EARTHWORK_CENTS_PER_M3; PATH_CENTS_PER_M

# data/community/CommunityKeys.gd
static func generated(prefix: StringName, parts: Array) -> StringName   # g:<prefix>:<part>...
static func manual(index: int) -> StringName                            # m:<n>
static func next_manual_key(plan: Variant) -> StringName
static func is_generated(key: StringName) -> bool
static func is_manual(key: StringName) -> bool

# data/community/CommunityPlan.gd
func to_snapshot() -> Dictionary
static func from_snapshot(d: Dictionary) -> CommunityPlan
func to_save_dict() -> Dictionary            # includes "version": 1
static func from_save_dict(d: Dictionary) -> CommunityPlan
func duplicate_plan() -> CommunityPlan
func is_closed() -> bool
func sanitise() -> void
static var last_warnings: Array[String]      # one entry per tolerated load problem, per call

# data/community/PlanRecords.gd
static func validate(record: Dictionary) -> String   # "" when valid
static func kinds() -> Array[StringName]
static func is_known(kind: StringName) -> bool
```

Snapshot / save keys (identical shapes; save adds `version`): `id`, `name`, `edges`, `entries`,
`params`, `zones`, `overrides`, `manual_counter`, `is_committed`, `is_draft`,
`key_to_segment_ids`, `key_to_node_ids`, `key_to_parcel_ids`. All plain data; a recursive walker
finds no Object or Resource. Key maps are `String -> Array[String]` in the dict and
`StringName -> Array[StringName]` in memory.

## Contract requests

**None** — no frozen signature was touched. Two payload conventions are chosen here because
DESIGN §6.6 leaves them open; later lanes must match them or the integrator updates `PlanRecords`
at the gate:

1. The record discriminator is `kind`, so `add_gap`'s gap kind is the payload key **`gap_kind`**
   (values `green`, `walk`, `easement`).
2. `split_lot.parts` is an Array of cut positions `t ∈ (0, 1)`, at least one cut (not polygons).
3. `set_param.value` may be `null`, meaning "reset to the parameter's default".
4. `grid_angle_deg < 0` means auto (CP1.3 must test `< 0`, not "key absent").
5. Zone setbacks are scalar keys `setback_front_m`, `setback_side_m`, `setback_rear_m` (HUD
   sliders and range checks need scalars); the lot schema converts them to `Vector3` at tiling.

## Remaining work / follow-ups (prioritized)

1. **CP1.2** — fix its two failing assertions and the duplicate `turn` declaration; they are the
   only failures in the runnable suite.
2. **CP1.4** — fix five type-inference errors and the missing `FrontageLoop.cyclic_delta_dummy()`
   in `systems/community/generation/LotTiler.gd`; blocks `scripts/check.sh`.
3. **CP1.5** — replace `Tokens.TEXT_MUTED` with an existing token in
   `ui/community/community_planner_hud.gd`; blocks `scripts/check.sh` and `test_cp15_hud.gd`.
4. **CP2.1** — route `apply_edit()` through `PlanRecords.validate()`, persist committed and kept
   draft plans with `to_save_dict()`/`from_save_dict()` under the `&"communities"` provider, and
   allocate manual items only through `CommunityKeys.next_manual_key(plan)`.
5. **CP2.2** — before `WorkerThreadPool.submit()`, add `profile_table`, `terrain_grid` and `world`
   beside this snapshot's keys; the snapshot is already thread-safe plain data.
6. **CP2.5** — read `CustomZonePlan.default_params()` / `param_ranges()` instead of re-typing
   limits, and map a zone's `ZoneParcel.Zone` through `zone_value()`.
7. **Integrator** — the shared save story: confirm `&"communities"` (plans) never collides with
   `ParcelManager`'s optional `communities` key inside `&"parcels"` (CR-062), and that a
   save → load → save of a plan is byte-stable (CP1.1 covers the plan section only).
8. **Integrator** — `skills/08` §1 wants a windowed check for the wave; the planner windowed
   check belongs to CP2.1/CP2.2 and was not run here.
