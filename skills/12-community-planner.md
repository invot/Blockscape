# 12 — Community Planner

Owner lane: **P (Planner)**. Detail and algorithms: `docs/community-planner/DESIGN.md`; the original
spec is background only. The planner is one authored session: the player draws an area, deterministic
local maths fills it with streets and lots, the player adjusts anything, then commits once. No AI,
no network, no randomness without a visible seed.

## 1. Paths (skills/10 §1)

| Path | Owner |
|---|---|
| `data/community/**` | P (CP1.1) |
| `systems/community/geometry/**` | P |
| `systems/community/generation/**` | P |
| `systems/community/editing/**` | P |
| `systems/community/pipeline/**`, `systems/community/preview/**` | P |
| `systems/community/site/**` | P |
| `systems/community/commit/**` | P |
| `systems/community/*.gd`, `CommunityRoot.tscn` | P (CP2.1) |
| `ui/community/**` | **H** (CP1.5) |
| `systems/roads/**` additions | R (CP2.3) |
| `systems/zoning/**`, `data/ZoneParcel.gd` additions | Z (CP2.4, CP4.3) |

Anything else is read-only. A path you need but do not own is a contract request, not an edit.

## 2. Invariants agents keep breaking

1. **Plan polygons are CCW in `(x, z)`.** Use `Geom2D.signed_area()` / `Geom2D.to_ccw()`; never
   hand-roll a winding test (`skills/03` §2).
2. **Stable keys vs `Ids.next()` ids.** Generated items carry deterministic plan keys that survive
   regeneration (`block_3/lot_2`). Committed entities get an `Ids.next()` id once, at commit, and
   save it. Never derive either from a position or a loop index.
3. **Money is `int` cents.** No floats, no JSON round-trip. The quote and the commit use one function.
4. **One commit is one command.** The planner opens a `CommandStack` group or commits one
   `EditorCommand`; it never commits from inside `execute()`/`undo()` (`is_executing` refuses it).
   All cost lives in `execute()`.
5. **No scene or service access from a worker thread.** The generator is pure: polygons and
   dictionaries in, dictionaries out. `PreviewPipeline` runs it on `WorkerThreadPool` with a revision
   token; `ServiceLocator`, `EventBus` and nodes are main-thread only.
6. **Streets are fitted, lots are equal.** `FittedLayout` spaces the streets so whole rows of lots
   fit between them and the boundary; `LotFronts` gives every block corner to one side and cuts
   each street front into lots of equal area. Tune those two, not the tiler. They need a road
   entrance: without one `StreetSynth` uses the older pattern code.
   A dead end is a one-arm `bulb` node, and the block extractor reserves its turning circle.
   In a plan with a `land_use` the head stands back from the boundary and a hairline property
   line (`BlockExtractor._head_walls`) splits the land behind it on the street's axis. Lots there
   are plain rectangles measured from the straight kerb, with the head's bite out of the corner;
   only `courts` fans wedge lots round the head. Plans without a `land_use`, with
   `PlanParams.layout` 1 (built before this rule, kept so edits diff against what stands), or with
   `rear_alleys` or `perimeter_street`, keep the head at the boundary.
   Paths are added afterwards and never move a street; each keeps its own strip of land.
   An entrance near a road gets a `g:link:` street out to it.
7. **Coverage invariant.** Lots tile every frontage edge to edge (`LotTiler.check_coverage()`); a
   short remainder re-flows into neighbours instead of becoming a sliver.
8. **Junctions are 45° or more.** Generation is valid by construction, edits project to the angle
   envelope, Gate 3 verifies and blocks.
9. **Tolerate a missing seam.** `ServiceLocator.get_service()` returns `null` in early waves and in
   tests; degrade, never crash.
10. **The overlay drapes, it does not stretch.** `PlanOverlay` builds its layers through
   `TerrainDrape.callable()`: fills and lines follow the rendered terrain mesh (subdivided only
   where the ground bends, stitched without T-junctions, cached per polygon until the terrain
   revision changes), and the layer shader pulls them `DEPTH_PULL_M` along the view ray to cover
   the remaining tolerance. Never lift corner points alone onto uneven ground, and never turn
   the depth test off to "fix" a hidden fill: real hills and buildings must still occlude it.

- **A building faces its lot's own street.** `LotTiler` writes `front_dir` on every lot, the commit
  stores it as `ZoneParcel.frontage_dir`, and `LotAccessOrientation.front_local()` says which side the
  design's front door is on. Never pick the nearest road: a lot can back onto a closer one outside.

## 3. Reserved names (contract §9, §14)

| Name | Kind | Owner |
|---|---|---|
| `&"communities"` | `ServiceLocator` service and save provider id (`CommunityRegistry`) | P, CP2.1 |
| `&"community_planner"` | planner session | P, CP2.1 |
| `&"community_planner_hud"` | HUD host | H, CP1.5 |
| `&"road_batch"` | lane R batch planner, registered by `RoadRoot` | R, CP2.3 |
| `res://systems/community/CommunityRoot.tscn` | last `Main.LANE_ROOTS` entry | P, CP2.1 |
| `&"community_planner"` | `tool_id`, opened by `P` in Community mode | P, CP2.1 |

`P` is Community-only. `RoadTool` also reads `P`, but only through `RoadRoot`'s input gate, which
requires the road tool to be active **and** an authoring mode. Community is an authoring mode since
HUD v2, so the two are separated by the active tool: `CommunityRoot` leaves `P` to the road tool
when `ToolService.get_active_tool().tool_id == &"road"` and opens the planner otherwise
(PROPOSAL.md §8.1). Leaving an authoring mode still deactivates the tool, via
`InteractionController._on_ui_mode_changed()` in the normal path and the same mode gate in
`RoadRoot`'s no-controller fallback. The binding lives inside `CommunityRoot`, like `ParcelRoot`'s
`L`; `project.godot` does not change.

**Step gate (HUD v2, PROPOSAL.md §8.1).** Area is always enabled; Access opens once the boundary is
closed; every later step and Review open once it is closed **and** at least one entry is accepted.
The refusal for the entry case is exactly "Pick at least one entry point first.", and the
snapshot's per-step `enabled` flag reports the same rule. The Esc cascade steps backwards with the
gate bypassed (`_set_step(id, emit, force = true)`), so an undo that drops the last entry cannot
strand the player on Streets.

## 4. Seams

| Seam | Producer | Signature |
|---|---|---|
| Plan data | CP1.1 | `CommunityPlan.to_snapshot() -> Dictionary`, `CommunityPlan.from_snapshot(d) -> CommunityPlan` |
| Arc kernel | CP1.2 | `ArcEdgeMath.sample_edge(...)`, `clamp_bulge(...)`, `boundary_polygon(...)`, `snap_point(...)` |
| Streets | CP1.3 | `StreetSynth.generate(boundary, entries, params, existing) -> Dictionary` |
| Lots | CP1.4 | `BlockExtractor.extract(...)`, `LotTiler.tile(...)`, `LotTiler.check_coverage(...)` |
| Zones | CP2.5 | `ZoneCarver.carve(...)`, `ZoneLayouts.layout(...)` |
| Session | CP2.1 | `get_planner_snapshot()`, `request_planner_action(action, payload) -> bool`, `signal planner_state_changed`; HV0.1 adds `get_preset_catalog() -> Array[Dictionary]` (`{id, label, description, preview: PackedVector2Array}`, PresetLibrary order, PROPOSAL.md §8.1); Wave 3 adds `handle_key(event) -> bool`, `replace_overrides(rows, label)` and the snapshot keys `step_options`, `access_suggestions`, `context_actions` (v5, CR-069); v6 adds the snapshot keys `area_closed`, `entry_accepted`, `pattern_chosen`, `site` and the methods `get_site_metadata()`, `open_revision(source)`, `is_revision()`, `get_revision_base()`, `adopted_segment_ids(source)` (CR-071–CR-073) |
| Site metadata | CP4.2/CP5.1 | `get_site_metadata() -> Dictionary`; optional snapshot `site` (`boundary`, `neighbours`, `adoption`, `links`, `pairs`, `entries`, `ok`, `issues`); generator `params.adopted_edges`, `entries[].pair_id`. Absent when there is no neighbour/road/entry. `EntryNode.pair_id` persists the pairing (v7, CR-074; old saves load it empty) |
| Revision | CP5.1 | `open_revision(source) -> bool`, `is_revision() -> bool`, `get_revision_base() -> CommunityPlan`, `adopted_segment_ids(source) -> Array[StringName]`; `commit` routes to `CommunityReviseCommand` |
| HUD host | CP1.5 | `bind_session(session) -> bool`, `unbind_session()` |
| Editing | CP2.1 + Wave 3 | `PlanEditModule` (§5); session loads `EDIT_MODULE_PATHS`, skipping missing files |
| Preview | CP2.2 | `PreviewPipeline.submit/evaluate_now/get_latest/preview_drag`, `signal result_ready(revision, result)`; `PlanEvaluator.evaluate(snapshot, previous = {}, job = null)`, `PlanEvaluator.incremental_report(result)`. `job` is any RefCounted with `is_stale(revision) -> bool` (`PlanJob` shipped); `null` = no cancellation. `preview_drag()` may return `{}` when there is no base result, and its partial is never the accepted revision. A cancelled result carries `cancelled: true`; normal results omit it |
| Road batch | CP2.3 | `&"road_batch"`: `profile_table`, `sample_draft_2d`, `plan`, `apply`, `revert`, `reapply`; profile `&"alley"` |
| Parcel batch | CP2.4 | `ParcelManager.register_batch`, `remove_batch`, `community_parcels`; additive `ZoneParcel` fields |

Commit, revise and delete also keep the zoning community row (`{id: plan.id, name, polygon}`) in
`ParcelManager`'s optional `communities` section, so a saved district populates both providers.

Defaults (v6/v7): `area_closed` / `entry_accepted` / `pattern_chosen` are `false` when absent,
`site` is omitted rather than empty and the generator snapshot is byte-identical when there is
nothing to snap or adopt; `evaluate(snapshot, previous)` with no `job` is the v5 path, a cancelled
result carries `cancelled: true` while a normal one omits it, and `preview_drag()` returns `{}`
when it has no base result. The `remnant` flag on a block and the evaluator's stage cache are
private kernel seams, not part of this table.

Existing zoning communities stay in `ParcelManager` (`&"parcels"` save section, optional
`communities` key, CR-062). `CommunityRegistry` persists committed *plans* under the separate
`&"communities"` provider id and links to a zoning community through `ZoneParcel.community_id`.

## 5. `PlanEditModule`

```gdscript
func get_module_id() -> StringName
func get_step() -> StringName
func activate(ctx: Object) -> void
func deactivate() -> void
func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool
func get_hover() -> Dictionary          # {key, kind, handle, cursor_hint, guides}
func get_option_specs() -> Array[ToolOption]
func set_option(id: StringName, value: Variant) -> void
func cancel() -> void
# Wave 3 integration (v5, CR-069), each with a safe default in the base class:
func owns_option(id: StringName) -> bool
func get_option_value(id: StringName) -> Variant
func get_context_actions(key: StringName) -> Array[Dictionary]
func handle_context_action(action: StringName, key: StringName) -> bool
func handle_key(event: InputEvent) -> bool
```

Modules change the plan only through `ctx.apply_edit(record, label)` (one history entry per
gesture) and `ctx.preview_edit(record)` (live, no history). A module never touches `CommandStack`,
`RoadService` or `ParcelManager` directly.

**`set_param` is not only plan parameters.** The session first asks the active module whether it
owns the id (`owns_option`); the HUD's spellings ride along as aliases (`access_mode` →
`entry_mode`, `brush_width_m` → `brush_width`, `gap_width_m` → `gap_width`), and
`zone_<category>_<param>` is applied through `ZoneShapeModule.set_zone_param()` — a `set_zone`
record on the selected zone, or the next zone's default. `accept_suggestions` accepts every ghost
in one `set_entries` record. `context_action` is routed to the active module only, never to a fixed
one, so merge/split/pin/unpin/reset/garage stay with Lots, and delete with Streets/Gaps/Zones.

**Records (additive, v5):** `set_edges` carries optional `entries` (validated against the same
record's boundary, applied in the same mutation), and `set_zone` carries optional `edges`/`params`.
A pending record of those kinds reaches the evaluator as `snapshot["preview_edit"]` and
`PlanEvaluator.pending_snapshot()` applies it to a copy, so a live drag never touches the plan,
the revision or the history.

## 6. Tests

```bash
scripts/check.sh
scripts/test.sh cp01_baseline
scripts/test.sh community
scripts/test.sh architecture
scripts/test.sh
```

### Naming and discovery

Every planner test is a **flat** file `tests/test_cp<nn>_<topic>.gd` plus its generated `.uid`:
`test_cp01_baseline.gd`, `test_cp21_session.gd`, `test_cp61_release.gd`. `tests/run_tests.gd`
discovers only `tests/test_*.gd` at the top level and does not recurse, so a test under
`tests/community/` never runs — a green run there proves nothing. `test_cp*.gd` is lane P's prefix
only (`skills/10` §1); other lanes keep theirs, so parallel waves cannot collide on a filename.

Test the maths and the state machine, never pixels: winding via `Geom2D.signed_area`, cost to the
cent, save -> load -> save equality, coverage, 45° junctions, deterministic regeneration from the
same seed. Planner commits are checked with `CommandStack`: one entry, one refund.

## 7. Verify

```bash
scripts/check.sh && scripts/test.sh && scripts/test.sh architecture
```

Windowed: in Community mode press `P`, draw an area, watch the preview, commit, then undo once and
confirm the treasury, roads and parcels all return to their prior state.

**Boundary handles.** `PlanEditModule.get_shape_view()` says what the outline and its handles look
like and `preview/ShapeHandles.gd` draws them. Drawing and picking both size handles through
`metres_per_pixel()` (`session.view_scale`, set by `CommunityRoot`), so a new handle needs a row in
the view and a pick radius in pixels, never a fixed radius in metres. Review runs the Area module.
