# 01 — Architecture & Cross-Lane Contracts (v21, FROZEN)

> v21 is an additive bump for build-mode Wave 11 (CR-208 to CR-211): see "16. Build mode, Wave 11" below. No frozen name, parameter or return type is renamed or removed; old saves load unchanged.

> v20 is an additive bump for road-building Wave 9 (CR-207), following road-building Waves 3-8 (CR-201 to CR-206, v14-v19): see "15. Road plans" below. No frozen name, parameter or return type is renamed or removed; old saves load unchanged.


> v17 is an additive bump for build-mode Wave 10 (CR-105): the key `&"presentation"`
> (`PresentationService`, created by `ServiceLocator`: light looks, photo views that put everything
> back, bookmarks, build feedback) with the core classes `BuildFeedback` and `LightLooks`
> (`core/build_mode/bm10_5_c/`). `GameState.load_state()` ends an open view. No frozen name, parameter
> or return type is renamed or removed; saves are unchanged.

> v16 is an additive bump for build-mode Wave 9 (CR-104): the core classes `DetailRules` and `FinishShelf`
> (`core/build_mode/bm9_4_c/`), the optional keys `detail_rules`, `details` and `detail_cents` in
> `BuildingBlueprint.blocks`, which `BuildingCosts.feature_cost()` prices, and `ClimberRules.gen_of()` with
> plant rules 2, and the ServiceLocator key `lot_gardens` (`get_plants()`, `garden_changed`). No frozen name, parameter or return type is renamed or removed; old saves load unchanged.

> v15 is an additive bump for build-mode Wave 8 (CR-103): the core classes `ClimberRules`, `ClimberStore` and
> `ClimberCommand` (`core/build_mode/bm8_5_c/`), the optional keys `climbers` and `climber_cents` in
> `BuildingBlueprint.blocks`, the save section and ServiceLocator key `climbers`, the key `climber_view`,
> `SaveService.is_restoring()`, `AttachmentRules.renamed()` and `FenceField`'s climb surfaces. No frozen name,
> parameter or return type is renamed or removed; old saves load unchanged.

> v14 is an additive bump for build-mode Wave 7 (CR-102): the core class `AttachmentRules`
> (`core/build_mode/bm7_4_c/`) and the optional keys `attachments`, `attachment_cents`,
> `attachment_ground` and `attachment_cut` in `BuildingBlueprint.blocks`, which `BuildingCosts.feature_cost()` prices. No
> frozen name, parameter or return type is renamed or removed; old saves load unchanged.

> v13 is an additive bump for build-mode Wave 6 (CR-100, CR-101): the core classes `LinkedEdit` and
> `LinkRules` (`core/build_mode/bm6_5_c/`), the keys `&"building_links"`, `&"fence_links"` and
> `&"fences"`, the save section `fences` (version 1), the optional key `links` in
> `BuildingBlueprint.blocks`, `get_link_change()` on `RoadCommand` and `RemoveRoadCommand`, and
> `get_path_ends` / `get_path_crossings` on `&"path_surfaces"`. `CommandStack` refuses commit, undo and
> redo from listeners of its own signals. No frozen name, parameter or return type is renamed or
> removed; old saves load unchanged.

> v12 is an additive bump for build-mode Wave 5 (CR-095, CR-096, CR-099): the drawn and the walked
> height and the cover revision on `TerrainService`, the key `&"path_surfaces"` (`PathRibbons`), the
> table `PathSurfaces`, the optional `RoadProfile.surface` / `edge` and the optional
> `RoadSegment.path_id` / `lot_id` / `widths` / `handles`. Private paths are not in
> `query_edges_in_rect()`. No frozen name, parameter or return type is renamed or removed; old saves
> load unchanged.

> v11 is an additive bump for build-mode Wave 4 (CR-098): the key `&"environment"`
> (`EnvironmentService`: shared wind, plant detail, reduced motion) with the shader include
> `core/build_mode/bm4_5_c/wind.gdshaderinc` and mesh weights in `CUSTOM0`, and the key
> `&"ground_cover"` (`GroundCover`). No frozen name, parameter or return type is renamed or removed;
> saves are unchanged.

> v10 is an additive bump for build-mode Wave 3 (CR-094, CR-097): the optional
> `BuildingInstance.primary_id`, a lot with one primary building and any number of accessories,
> `get_primary` / `get_accessories` / `get_property` on `BuildingRegistry`, `get_property` /
> `evaluate_property` on `ParcelManager`, and `PropertyTransaction` with the `property_part`
> protocol. No frozen name, parameter or return type is renamed or removed; old saves load
> unchanged. An older build refuses a save that contains an accessory.

> v9 is an additive bump for build-mode Wave 2 (CR-093): the optional keys `gen`, `next_id`, `family`,
> `overrides`, `cuts` and `carry` in `BuildingBlueprint.blocks` (its `version` stays 1, unknown keys are
> kept), and the static rules in `BuildDetail`. `SaveService` moves a save it refuses to a free slot
> before writing over it. No frozen name, parameter or return type is renamed or removed; old saves
> load unchanged.

> v8 is an additive bump for build-mode Wave 1 (CR-090–CR-092): the key `&"build_drafts"`
> (`BuildDraftStore`), the optional `GameState.district_uid` in the `state` section, and
> `cancel_gesture(reason)` / `has_held_gesture()` / `gesture_cancelled` on `InteractionController`
> and `BlockBuilder`, with `RTSCamera3D.release_capture()`. No frozen name, parameter or return type
> is renamed or removed; old saves load unchanged.

> v7 is an additive, documentation-only bump for CP6.1 (CR-074): `EntryNode.pair_id` is now saved
> with the entry row (old saves load it empty), and a commit/revision/delete keeps the zoning
> community row (`ParcelManager`'s optional `communities` section) in step with the plan. No frozen
> name, parameter or return type is renamed or removed; a caller that ignores `pair_id` keeps its
> v6 behaviour.

> v6 is a documentation-only bump for Community Planner Wave 5 integration (CR-070–CR-073).
> Additive only: `PlanEvaluator.evaluate()` gains an optional cancellation token
> (`job: RefCounted = null`; `PlanJob` provides `is_stale()`), a cancelled result is reported by
> `cancelled: true`, `incremental_report()` publishes the incremental counters, and
> `PreviewPipeline` gains `preview_drag()`; the planner snapshot gains `area_closed`,
> `entry_accepted`, `pattern_chosen` and `site`, and the session gains `get_site_metadata()`,
> `open_revision()`, `is_revision()`, `get_revision_base()` and `adopted_segment_ids()`. The
> generator snapshot may carry `params.adopted_edges` and `entries[].pair_id`. No frozen name,
> parameter or return type was renamed or removed since v5; a caller that ignores a new key or
> leaves the new argument at its default keeps its v5 behaviour.

> v5 is a documentation-only bump for Community Planner Wave 3 integration (CR-069). Additive
> only: the session gained `handle_key()`, `replace_overrides()`, step-option routing in
> `set_param`, `context_action` routing, and the snapshot keys `step_options`,
> `access_suggestions` and `context_actions`; `PlanEvaluator` gained `pending_snapshot()`; the
> `set_edges` record gained optional `entries` and `set_zone` gained optional `edges`/`params`;
> `PlanEditModule` gained `owns_option()`, `get_option_value()`, `get_context_actions()`,
> `handle_context_action()` and `handle_key()`. No frozen name, parameter or return type was
> renamed or removed since v4, and a record without the new keys keeps its old meaning.

> v4 is a documentation-only bump for the Community Planner pack: four ServiceLocator keys
> (`&"communities"`, `&"community_planner"`, `&"community_planner_hud"`, `&"road_batch"`), the
> `CommunityRoot.tscn` lane root and §14's planner seam. Additive only — no frozen name, parameter
> or return type was renamed or removed since v3.

> v3 is a documentation-only bump for the Building Creator pack: two ServiceLocator keys
> (`&"building_creator_hud"`, `&"lot_policy"`) and §13's creator seam. Additive only — no frozen
> name, parameter or return type was renamed or removed since v2.

> v2 is a documentation-only bump: every change since v1 is an addition (the `CommandStack` group
> API, the `&"economy"` key and its report shape, the utility and metrics additions, the optional
> save-provider owner). No frozen name, parameter or return type was renamed or removed.

This file is the inter-lane API. Five agents work in one workspace at once; **the only reason that
is safe is that every name below is fixed before Wave 1 starts.**

> Changing anything here without a `docs/CONTRACT-REQUESTS.md` entry is a bug, even if the code
> "works". A lane may *add* a private function freely; it may not rename, re-sign or remove a
> public one.

## 1. Layers and the dependency rule

```
ui/          presentation only            may import  core/, data/
systems/     simulation & authoring tools may import  core/, data/  (+ other systems via ServiceLocator)
core/        services, commands, maths    may import  data/ only
data/        Resources, pure data         may import  Nothing (constants only)
```

Hard rules, enforced by `tests/test_architecture.gd`:

| Rule | Why |
|---|---|
| `ui/**` must not contain `res://systems/` | the HUD must survive any lane's refactor |
| `systems/**` must not contain `res://ui/` | systems never touch widgets |
| `data/**` must not contain `res://systems/` or `res://ui/` | Resources stay serialisable and cheap |
| no file outside `tests/` may reference another lane's private members (`_prefixed`) | lane independence |

Cross-system reads go through a **facade autoload** (`TerrainService`, `RoadService`) or
`ServiceLocator.get_service(&"metrics")` and **must tolerate `null`** — in early waves the service
does not exist yet. Degrade, never crash:

```gdscript
var metrics: Node = ServiceLocator.get_service(&"metrics")
if metrics == null:
	return 0.0          # honest neutral value, not an error
return metrics.sample_noise(world_pos)
```

## 2. Autoloads (order is load order — do not reorder)

| # | Name | File | Owns |
|---|---|---|---|
| 1 | `EventBus` | `core/EventBus.gd` | signals only, **zero state** |
| 2 | `GameClock` | `core/GameClock.gd` | sim time, speed, pause, tick dispatch |
| 3 | `GameState` | `core/GameState.gd` | mode, scenario id, district meta, play state |
| 4 | `EconomyManager` | `core/EconomyManager.gd` | treasury in **int cents**, cashflow |
| 5 | `GridManager` | `core/GridManager.gd` | world bounds, snap increments, angle snap |
| 6 | `CommandStack` | `core/CommandStack.gd` | undo/redo, max depth 100 |
| 7 | `SelectionService` | `core/SelectionService.gd` | hover + selection of inspectables |
| 8 | `ToolService` | `core/ToolService.gd` | the one active tool, its options |
| 9 | `OverlayService` | `core/OverlayService.gd` | info overlays + heatmap textures |
| 10 | `ServiceLocator` | `core/ServiceLocator.gd` | late-bound services (metrics, utilities, sim) |
| 11 | `SaveService` | `core/SaveService.gd` | `.res` save/load (`.tres` for authored content), provider registry, version migration |
| 12 | `TerrainService` | `systems/terrain/TerrainService.gd` | height/raycast facade (flat stub in W0) |
| 13 | `RoadService` | `systems/roads/RoadService.gd` | road graph facade (empty stub in W0) |

`project.godot`:

```ini
[autoload]
EventBus="*res://core/EventBus.gd"
GameClock="*res://core/GameClock.gd"
GameState="*res://core/GameState.gd"
EconomyManager="*res://core/EconomyManager.gd"
GridManager="*res://core/GridManager.gd"
CommandStack="*res://core/CommandStack.gd"
SelectionService="*res://core/SelectionService.gd"
ToolService="*res://core/ToolService.gd"
OverlayService="*res://core/OverlayService.gd"
ServiceLocator="*res://core/ServiceLocator.gd"
SaveService="*res://core/SaveService.gd"
TerrainService="*res://systems/terrain/TerrainService.gd"
RoadService="*res://systems/roads/RoadService.gd"
```

### `EconomyManager` — cash-flow sources and the municipal delta (v2, additive)

```gdscript
func add_hourly_cashflow(delta_cents: int) -> void
func set_hourly_cashflow_source(id: StringName, cents: int) -> void
func get_hourly_cashflow_source(id: StringName) -> int
func get_hourly_cashflow_sources() -> Dictionary
func clear_hourly_cashflow_sources() -> void
func apply_budget_delta(delta_cents: int, reason: String = "") -> void
```

`hourly_cashflow_cents` is the sum of the named sources plus one unattributed term that
`set_hourly_cashflow()`/`add_hourly_cashflow()` write into; `set_hourly_cashflow()` keeps its old
whole-value meaning when no source exists. `apply_budget_delta()` is signed, may take the balance
below zero (a deficit is a modelled soft-fail state, not a refusal), and posts exactly one
`transaction_posted` and one `funds_changed` per call (a zero applied delta while
`is_infinite_funds`).

## 3. `EventBus` signals (v1 — add only, never re-sign)

```gdscript
# time
signal sim_tick(tick: int)
signal hour_changed(hour: int, day: int, month: int, year: int)
signal speed_changed(speed_index: int, paused: bool)

# money
signal funds_changed(balance_cents: int, delta_cents: int)
signal transaction_posted(amount_cents: int, reason: String)
signal insufficient_funds(required_cents: int, available_cents: int)

# commands / undo
signal command_committed(cmd: EditorCommand)
signal command_undone(cmd: EditorCommand)
signal command_redone(cmd: EditorCommand)
signal stack_changed(can_undo: bool, can_redo: bool)

# world mutations (emitted by systems, consumed by UI + metrics + save)
signal terrain_edited(rect: Rect2)
signal road_network_changed()
signal parcel_changed(parcel_id: StringName)
signal parcel_removed(parcel_id: StringName)
signal building_placed(instance_id: StringName)
signal building_removed(instance_id: StringName)

# interaction
signal tool_activated(tool_id: StringName)
signal tool_deactivated(tool_id: StringName)
signal tool_options_changed()
signal selection_changed(target: Object)
signal hover_changed(target: Object)
signal action_requested(action_id: StringName, target: Object)   # card/tool -> owning system

# ui / meta
signal ui_mode_changed(mode: StringName)
signal overlay_toggled(overlay_id: StringName, enabled: bool)
signal toast(severity: int, message: String)      # severity: 0 info, 1 warn, 2 error
signal save_completed(ok: bool)
signal objective_updated(objective_id: StringName, progress: float)
```

Emit-ownership: a signal is emitted **only** by its owning service (`funds_changed` by
`EconomyManager`, `parcel_changed` by `ParcelManager`, …). No lane emits another lane's signal.

## 4. `EditorCommand` — undo/redo contract

```gdscript
class_name EditorCommand
extends RefCounted

var command_name: StringName
var timestamp_msec: int
var cost_cents: int = 0          # signed: <0 spends, >0 refunds. Applied inside execute/undo.

func execute() -> bool:  return false      # override
func undo() -> bool:     return false      # override
func get_description() -> String: return ""
func can_merge_with(_other: EditorCommand) -> bool: return false
func merge_with(_other: EditorCommand) -> void: pass
func to_dict() -> Dictionary: return {}
```

Rules that make undo actually work:

1. **`execute()` applies the cost and the world change.** `undo()` reverses both. The caller never
   touches `EconomyManager`; otherwise undo cannot refund.
2. **`execute()` returns `false` on refusal** (out of funds, invalid geometry) *after* emitting
   `EventBus.toast`. A refused command is not pushed.
3. **The stack emits the signals**, never the command: `CommandStack.commit()` emits
   `command_committed`, `undo()` emits `command_undone`, `redo()` emits `command_redone`.
4. **`CommandStack` guards reentrancy**: `is_executing` is true inside execute/undo; a command that
   commits another command is a bug and is rejected with `push_error`.
5. **Drag strokes merge.** A terrain brush stroke or a road drag produces one command per *stroke*;
   `can_merge_with()` / `merge_with()` collapse successive ticks of the same stroke.
6. **`max_depth = 100`**, oldest dropped first, `stack_changed` emitted on every mutation.
7. **`to_dict()` exists on every command** from Wave 2 on (save/load + replay).
8. **`merge_with()` absorbs the other command's `cost_cents`.** The merged command is the only
   undo entry, so its `cost_cents` becomes the sum and its `undo()` refunds that sum. The stack
   never edits cost. Merge geometry without merging cost and undo refunds the first tick only.
9. **Groups: one gesture, one entry (CR-024, additive in v2).**

   ```gdscript
   func begin_group(label: StringName) -> void
   func end_group() -> void
   func is_group_open() -> bool
   ```

   Every `commit()` between `begin_group()` and `end_group()` is recorded as one undo entry,
   including a command another lane's owner commits while answering
   `EventBus.action_requested` (the signal is synchronous, so the owner's command lands in the open
   group). `end_group()` pushes the group; `undo()` reverses the members newest first and `redo()`
   re-applies them in commit order. The stack emits `command_committed` and `stack_changed` once for
   the group; members emit neither. A nested `begin_group()` is refused with `push_error`, an empty
   group adds nothing, and a member whose `execute()` returns false rolls the earlier members back
   under `is_executing` and leaves the group open but empty. `undo()`/`redo()` return false while a
   group is open, `clear()` drops it, and a group never merges into the previous entry.

## 5. Facades

### `TerrainService` (owner: lane T, stub from Wave 0)

```gdscript
func is_ready() -> bool
func get_height_at(x: float, z: float) -> float
func get_normal_at(x: float, z: float) -> Vector3
func raycast_ground(origin: Vector3, direction: Vector3, max_distance: float = 2000.0) -> Dictionary
	# -> {"hit": bool, "position": Vector3, "normal": Vector3}
func sample_height_grid(rect: Rect2, step: float) -> PackedFloat32Array
func get_revision() -> int          # bumps on every edit; caches key off this
# CR-095, additive
func get_drawn_height_at(x: float, z: float) -> float    # the visible triangle, dips of paths included
func get_surface_height_at(x: float, z: float) -> float  # what feet stand on: path, deck, street or ground
func get_cover_revision() -> int                         # bumps when painted cover changes
```

Wave 0 stub: `height = 0.0`, raycast intersects the `Y = 0` plane analytically. **Never**
`await` on it — it is called from input, per frame.

### `RoadService` (owner: lane R, stub from Wave 0)

```gdscript
func is_ready() -> bool
func get_segments() -> Array[RoadSegment]
func get_nodes() -> Array[RoadNode]
func get_segment(segment_id: StringName) -> RoadSegment
func query_edges_in_rect(rect: Rect2) -> Array[Dictionary]
	# -> [{"segment_id": StringName, "a": Vector2, "b": Vector2, "side": int,
	#      "half_width": float, "sidewalk_width": float}]        # CR-010 keys, additive
func nearest_segment(world_xz: Vector2, max_distance: float = 60.0) -> Dictionary
	# -> {"segment_id": StringName, "distance": float, "point": Vector2, "tangent": Vector2}
func get_revision() -> int
```

Wave 0 stub: empty arrays / `{}`. `ParcelManager` must therefore work with **zero** roads and
encode that case in a test.

## 5b. Persistence contract (implemented by every stateful lane in Wave 1)

`SaveService` must never know what it is saving. Every system that owns state implements:

```gdscript
func get_save_version() -> int          # 1 for everything in 0.1
func save_state() -> Dictionary         # primitives, Packed*Array, nested Array/Dictionary only
func load_state(state: Dictionary) -> Error
```

- Keys are stable `StringName`s. Renaming one is a save-format break and requires a version bump plus
  a migration step — not a rename in place.
- **No `Object` or `Resource` references** inside `save_state()`. Store ids (`StringName`), never
  pointers: a save must survive a scene reload.
- `load_state()` tolerates **missing** keys (older save) and **unknown** keys (newer save): warn once
  and skip. It must never fail the whole load because of one unfamiliar field.
- Registration: `SaveService.register_provider(id: StringName, node: Node)`; the provider calls
  `unregister_provider(id, self)` in `_exit_tree()`. The optional owner (CR-030) erases the id only
  while it still points at that provider, so a freed instance cannot remove a newer one; the
  one-argument form keeps its old behaviour.
- A provider that does not exist yet is **skipped and recorded** in the save's `absent` list, so a
  later wave can tell "no data" from "feature existed but was empty".

## 5c. Late-bound service interfaces (Wave 3+)

These are `ServiceLocator` services, not autoloads, so later waves never edit `project.godot`.
Every consumer tolerates `null`: a missing service means "not built yet", never an error.

### `OverlayService` (autoload; complete in P0.1)

```gdscript
func register_provider(id: StringName, provider: Object) -> void
func unregister_provider(id: StringName) -> void
func set_overlay(id: StringName, enabled: bool) -> void
func toggle_overlay(id: StringName) -> void
func is_active(id: StringName) -> bool
func get_active() -> Array[StringName]
func has_provider(id: StringName) -> bool
func get_provider(id: StringName) -> Object
func get_group(id: StringName) -> StringName       # &"info" | &"grids"
func get_label(id: StringName) -> String
func get_heatmap(id: StringName) -> Texture2D      # null when the provider has no data yet
```

A provider implements `get_overlay_group() -> StringName` (`&"info"`, `&"grids"`) and either
`get_heatmap() -> Texture2D` or `draw_overlay(canvas: CanvasItem)`. Overlays are **exclusive within
a group**: enabling one disables the rest of its group.

### `MetricsService` (key `&"metrics"`)

```gdscript
func sample_noise(xz: Vector2) -> float            # dB(A)
func sample_pollution(xz: Vector2) -> float        # AQI 0..100
func sample_safety(xz: Vector2) -> float           # 0..100
func sample_education(xz: Vector2) -> float        # 0..100
func sample_land_value(xz: Vector2) -> float       # 0..100
func get_field(id: StringName) -> PackedFloat32Array
func get_cell_size() -> float                      # 4.0 m
func get_revision() -> int
func recompute_dirty() -> void                      # caller debounces (250 ms)
func set_congestion(segment_id: StringName, saturation: float) -> void   # CR-028; vph / capacity
func set_sentiment(parcel_index: int, mean: float, count: int) -> void
func get_sentiment(parcel_index: int) -> Dictionary   # {"mean": float, "count": int}
```

### `UtilityService` (key `&"utilities"`)

```gdscript
func is_served(parcel_id: StringName, service: StringName) -> bool   # &"power" | &"water" | &"sewage"
func get_load(service: StringName) -> float
func get_capacity(service: StringName) -> float
func get_outages() -> Array[StringName]
func get_parcel_status(parcel_id: StringName) -> Dictionary          # {service: bool, load: float}
func get_nodes(service_id: StringName) -> Array[UtilityNode]         # CR-048; insertion order, [] if unknown
const IMPORT_REASON := "Utility imports"                             # CR-049; the hourly bill's reason
```

### `EconomyService` (key `&"economy"`, CR-041)

```gdscript
signal report_ready(report: Dictionary)
signal insolvency_started(report: Dictionary)
func get_last_report() -> Dictionary
func get_current_report() -> Dictionary
func is_insolvent() -> bool
func get_deficit_days() -> int
func get_service_level() -> float                                  # 1.0, or 0.6 while insolvent
func take_loan(index: int) -> bool
func get_loan_options() -> Array[Dictionary]
```

Report keys: `title`, `month`, `year`, `label`, `revenue_lines`, `expense_lines`, `revenue_cents`,
`expense_cents`, `net_cents`, `opening_balance_cents`, `closing_balance_cents`, `deficit_days`,
`insolvent`, `partial`, `hours`, `service_level`. One line is
`{"id": StringName, "label": String, "cents": int}`. The budget's save section is `&"budget"`, not
`&"economy"` — `&"economy"` is the core treasury's section id.

### `MobilityService` (key `&"mobility"`)

```gdscript
func get_sidewalk_path(from_xz: Vector2, to_xz: Vector2) -> PackedVector3Array
func get_route_length(from_xz: Vector2, to_xz: Vector2) -> float
func get_edge_speed(segment_id: StringName) -> float
func get_intersection_delay(node_id: StringName) -> float
func get_commute_index(a: Vector2, b: Vector2) -> float
```

`SimService` (key `&"sim"`) is defined by P4.1 and exposes **read-only** accessors only: agent count,
an inspectable proxy by index, and per-parcel aggregates. The HUD never reads `AgentTable` directly.

## 6. `ToolBase` + `ToolOption` (owner: core; implemented per lane)

```gdscript
class_name ToolBase
extends Node

var tool_id: StringName
var display_name: String
var icon_name: StringName

func activate() -> void: pass
func deactivate() -> void: pass
func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool: return false  # true = consumed
func get_option_specs() -> Array[ToolOption]: return []
func set_option(_id: StringName, _value: Variant) -> void: pass
# Optional keys (CR-027): "valid": bool (default true), "reason": String (empty when valid).
func get_cost_preview() -> Dictionary: return {"items": [], "total_cents": 0}
func commit() -> bool: return false
func cancel() -> void: pass
```

```gdscript
class_name ToolOption
extends Resource
enum Kind { TOGGLE, SLIDER, SELECT, STEPPER, BUTTON }

@export var id: StringName
@export var label: String
@export var kind: Kind = Kind.TOGGLE
@export var value: Variant = null
@export var min_value: float = 0.0
@export var max_value: float = 1.0
@export var step: float = 0.1
@export var options: PackedStringArray
@export var unit: String = ""
@export var live_preview: bool = true
```

`ToolService`:

```gdscript
func activate_tool(tool: ToolBase) -> bool      # deactivates the previous one
func deactivate() -> void
func cancel() -> void                            # Esc: cancels the stroke, keeps the tool
func get_active_tool() -> ToolBase
func get_option_specs() -> Array[ToolOption]
func set_option(id: StringName, value: Variant) -> void
```

The **UI never types a tool**: it renders `get_option_specs()` generically and calls
`ToolService.set_option()`. That is what lets four lanes ship four tools with zero UI edits.

## 7. Inspectable contract (duck-typed — no base class)

Any node or RefCounted that wants an inspector card implements:

```gdscript
func get_inspect_kind() -> StringName            # &"parcel" | &"building" | &"road" | &"citizen"
func get_inspect_title() -> String
func get_inspect_rows() -> Array[Dictionary]     # [{"label": String, "value": String, "tone": int}]
	# tone: 0 neutral, 1 good, 2 warn, 3 bad
func get_inspect_actions() -> Array[Dictionary]  # [{"id": StringName, "label": String}]
```

`SelectionService` validates with `has_method()` before storing; `InspectorCard` renders rows and
routes action ids back to `EventBus` (`action_requested(id, target)`) — it knows no domain.
Entities are addressed by `StringName` id, never by object identity, so a card survives a reload.

## 8. Units, coordinates, ids

| Thing | Convention |
|---|---|
| Length | **1 Godot unit = 1 metre** |
| Up | `+Y`. Ground plane is `XZ`. `Vector2(x, z)` for all plan-view 2D geometry |
| Origin | district centre; bounds `Rect2(-200, -200, 400, 400)` in XZ |
| Terrain height | `-8.0 … 80.0` m (negative for water beds — see ADR-006) |
| Water level | `0.0` m |
| Grid | world snap ∈ {0.25, 0.5, 1.0, 2.0, 5.0} m, default 1.0; angle snap ∈ {45°, 90°, free} |
| Structural grid (building editor) | 0.25 m |
| Money | `int` **cents**; display divides by 100, never the reverse |
| Time | 1× = 1 in-game hour per 10 real seconds; 20 Hz sim tick |
| Ids | `StringName`, format `<kind>_<base36 counter>` — `parcel_1f`, `bld_2k`, `seg_4a` |

Id generation lives in one place: `core/ids.gd` (`static func next(prefix: StringName) -> StringName`).
Never build an id inline; `HistoryCanvas`-style collisions break save/load.

## 9. `ServiceLocator` keys (reserved)

| Key | Service | Introduced |
|---|---|---|
| `&"parcels"` | `ParcelManager` | Wave 1 |
| `&"buildings"` | `BuildingRegistry` | Wave 1 |
| `&"interaction"` | `InteractionController` | Wave 2 |
| `&"metrics"` | `MetricsService` | Wave 3 |
| `&"utilities"` | `UtilityService` | Wave 3 |
| `&"mobility"` | `MobilityService` | Wave 3 |
| `&"sim"` | `SimService` | Wave 4 |
| `&"sentiment"` | `SentimentService` | Wave 4 |
| `&"scenarios"` | `ScenarioService` | Wave 5 |
| `&"economy"` | `EconomyService` | Wave 5 |
| `&"lot_policy"` | `BuildingLotPolicy.LotPolicyService` (Zoning root, CR-052) | Creator W3 |
| `&"building_creator_hud"` | `BuildingCreatorHudHost` (CR-051) | Creator W1 |
| `&"communities"` | `CommunityRegistry` (lane P, CR-064) | Planner W2 |
| `&"community_planner"` | the planner session (lane P, CR-064) | Planner W2 |
| `&"community_planner_hud"` | the planner HUD host (lane H, CR-064) | Planner W1 |
| `&"road_batch"` | lane R's batch planner, registered by `RoadRoot` (CR-064) | Planner W2 |
| `&"build_drafts"` | `BuildDraftStore` (core, registered by `SaveService`, CR-091) | Build mode W1 |
| `&"environment"` | `EnvironmentService` (core, created by `ServiceLocator`, CR-098) | Build mode W4 |
| `&"ground_cover"` | `GroundCover` (lane T, the district's field, CR-098) | Build mode W4 |
| `&"path_surfaces"` | `PathRibbons` (lane R, registered by `RoadRoot`, CR-096) | Build mode W5 |
| `&"building_links"` | `BuildingLinkService` (lane B, registered by `BuildingRoot`, CR-100) | Build mode W6 |
| `&"fence_links"` | `FenceField` (lane I, CR-100) | Build mode W6 |
| `&"fences"` | `FenceField` (lane I, registered by `InteractionController`, CR-101) | Build mode W6 |
| `&"climbers"` | `ClimberStore` (core, CR-103) | Build mode W8 |
| `&"climber_view"` | the drawing of climbing plants (lane T, CR-103) | Build mode W8 |
| `&"lot_gardens"` | `LotGardens` (lane Z, CR-104) | Build mode W9 |
| `&"presentation"` | `PresentationService` (core, created by `ServiceLocator`, CR-105) | Build mode W10 |

Registration happens in `Main._ready()` (or the service's own `_ready` with `ServiceLocator.register`)
and **unregistration in `_exit_tree()`**. Tests register fakes under the same keys.

## 10. Scene topology (frozen)

```
Main.tscn
└─ Root (Control, anchors full rect)
   ├─ ViewportHost (SubViewportContainer, stretch=true, mouse_filter=STOP)
   │  └─ WorldViewport (SubViewport, own_world_3d=true, update_mode=ALWAYS)
   │     └─ World (Node3D)
   │        ├─ Sun (DirectionalLight3D)
   │        ├─ WorldEnvironment
   │        ├─ TerrainCanvas (Node3D)
   │        ├─ LayerRoots (Node3D)  -> RoadRoot, ParcelRoot, BuildingRoot, PropRoot, AgentRoot
   │        └─ RTSCamera3D (Camera3D)
   ├─ BlurChain (Node)                     # 2-3 helper SubViewports for the glass backdrop
   └─ HUD (CanvasLayer)
      └─ HUDRoot (Control)
```

**Lane roots are optional scenes.** `Main.gd` instantiates a fixed list of them when the file
exists (`systems/terrain/TerrainRoot.tscn`, `systems/roads/RoadRoot.tscn`, `systems/zoning/ParcelRoot.tscn`,
`systems/building_editor/BuildingRoot.tscn`, `systems/interaction/InteractionRoot.tscn`,
`systems/sim/AgentRoot.tscn`, and from Wave 3 `systems/utilities/UtilityRoot.tscn`,
`systems/metrics/MetricsRoot.tscn`, `systems/mobility/MobilityRoot.tscn` — CR-026; from Wave 5 `systems/scenarios/ScenarioRoot.tscn`,
`systems/economy/EconomyRoot.tscn` — CR-040; and from Community Planner Wave 2
`systems/community/CommunityRoot.tscn` — CR-063). No lane edits `Main.tscn`; adding a root means showing up in a list
that is already there. The list is `Main.LANE_ROOTS` in the order above — 12 paths, verified
against `scenes/Main.gd` at v5.

The world lives in a `SubViewport` for three reasons: the glass shader needs a texture to blur,
render resolution stays independent of the 2D UI scale, and a fixed-size render target makes
visual smoke tests reproducible. Mouse positions inside the world come from
`WorldViewport.get_mouse_position()`, never `get_viewport().get_mouse_position()`.

## 11. Contract-request protocol

When a lane needs a change to a frozen signature:

1. **Do not edit the shared file.** Implement a local workaround, and
2. append an entry to `docs/CONTRACT-REQUESTS.md`:

```markdown
### CR-000 — RoadService needs `get_segment_count()`
- Requested by: lane R (P1.2)
- Why: minimap wants a cheap count without materialising the array each frame
- Proposed signature: `func get_segment_count() -> int`
- Fallback used meanwhile: `get_segments().size()` cached on `road_network_changed`
- Blocks: nothing
```

`CR-000` is the format example, not a request: take the next free id from
`docs/CONTRACT-REQUESTS.md`, and never reuse one.

The integrator resolves all open CRs at the end of the wave, in one serial commit, then bumps the
contract version at the top of this file.

## 12. Verify

```bash
scripts/check.sh
scripts/test.sh architecture          # enforces the layer rules in §1
scripts/test.sh contract              # autoloads exist, signals present, facade stubs answer
```

## 13. Building Creator seam (Wave 1–3, additive)

The Building Creator is one authored session behind one HUD. This section freezes the two keys and
the value shapes Waves 1–3 already code against. Every field below is additive: a consumer reads a
missing key as empty or false, and no `ui/` file imports a `systems/` script.

### 13.1 Keys

| Key | Service | Registered by |
|---|---|---|
| `&"building_creator_hud"` | `BuildingCreatorHudHost` (CanvasLayer 40) | the host, in `_ready()` (CR-051) |
| `&"lot_policy"` | `BuildingLotPolicy.LotPolicyService` | `ParcelRoot._register_lot_policy()` (CR-052) |

Both unregister with the owner argument in `_exit_tree()`, so a departing owner cannot erase a newer
registration under the same key.

### 13.2 HUD host — `ui/building_creator/building_creator_hud_host.gd`

```gdscript
const SERVICE_KEY := &"building_creator_hud"
const HUD_LAYER := 40
static func find_registered() -> BuildingCreatorHudHost
static func ensure(anchor: Node = null) -> BuildingCreatorHudHost
func bind_session(session: Object) -> bool
func unbind_session() -> void
func get_session() -> Object
func is_bound() -> bool
func refresh() -> void
func submit(action: StringName, payload: Dictionary = {}) -> bool
func get_hud() -> BuildingCreatorHud
func layout_for_size(viewport_size: Vector2) -> void
signal session_bound(session: Object)
signal session_unbound()
```

`HUDRoot` mounts the host outside the district CanvasLayer and exposes
`get_building_creator_host()`, `open_building_creator(session: Object) -> bool` and
`owns_history_shortcuts() -> bool`. While a session is bound the district undo/redo handler stands
down and Esc reaches the district modal check first.

### 13.3 Session surface — `BuildingStudio.StudioSession`

```gdscript
func get_editor_snapshot() -> Dictionary
func request_editor_action(action: StringName, payload: Dictionary = {}) -> bool
signal editor_state_changed()
```

Snapshot keys published today: `session_mode`, `tab_id`, `tool_id`, `story_id`, `stories`,
`selection`, `catalog`, `issues`, `estimated_cents`, `apply_quote`, `can_apply`, `can_undo`,
`can_redo`, `dirty`, `lot`, `snap_step`, `isolated`, `can_save`, `legacy_locked`, `legacy_reason`.
No key is required; `settings` is **not** published yet (CR-053).

- `selection` is `StudioSelection.describe()`: `{kind, id, story_id, label, rows: [{label, value,
  tone}]}`, tone 0 neutral / 1 good / 2 warn / 3 bad, and `{}` when nothing is selected.
- `stories` rows carry `id`, `story_id`, `label`, `height`, `height_m`, `elevation`, `blocks`,
  `components`, `linked`, `isolated`. The HUD presents the snapshot order; the session owns
  top-first ordering.
- `catalog` is `{tab_id: [row]}`; a row is `{id, label, icon, hint}` plus an optional `available`.
  Tab ids are `structure`, `roofs`, `openings`, `finishes`, `details`, `site`, `templates`.

Intents accepted today: `select_tab`, `select_tool`, `select_story`, `set_property`, `undo`,
`redo`, `save_template`, `save_and_place`, `apply_lot`, `acknowledge_advisories`, `request_close`,
`delete_selection`, `frame_view`, `top_view`, `oblique_view`. An unknown action, a malformed
payload or a refused story pick returns `false`; the HUD then re-reads the snapshot.

`set_property` carries `{property: StringName, value: Variant}`. The session handles `roof`,
`facade`, `wall_thickness` / `thickness` and `lot` / `lot_id` as authoring settings, recorded through
`ExteriorDraftHistory.bind_settings()` as one undoable entry per change (a slider drag merges).
Every other property is draft state and goes to `ExteriorDraftHistory.apply_intent()`.

### 13.4 Issue records

`code`, `severity` and `reason` are the same in every producer. `severity` is `&"advisory"` or
`&"blocking"` — never a number and never a display string. The target key has two spellings today:
`BuildingLotPolicy` emits `target` (StringName, `&""` when none) plus `target_kind`, and the
Building feature modules (`MassingPlan`, `FacadeModule`, `ExteriorDetails`, `SiteValidation`) emit
`target_id`. Same value, different key: a consumer reads `target_id` then `target`.

`ok` means "no blocking issue"; `can_apply` means "no blocking issue and every advisory
acknowledged"; `strict_eligible` / the growth `eligible` flag means "no issue at all".

### 13.5 Lot policy — `systems/zoning/BuildingLotPolicy.gd`

```gdscript
static func default_rules() -> Dictionary
static func evaluate(shell_polygons: Array[PackedVector2Array], site_polygon: PackedVector2Array,
		parcel: ZoneParcel, request: Dictionary = {}) -> Dictionary
static func evaluate_for_growth(shell_polygons: Array[PackedVector2Array],
		site_polygon: PackedVector2Array, parcel: ZoneParcel, request: Dictionary = {}) -> Dictionary
static func zone_allows_use(zone_value: int, use_tag: StringName) -> bool
static func make_issue(code: StringName, severity: StringName, reason: String = "",
		target: StringName = &"", target_kind: StringName = &"") -> Dictionary
```

Result keys: `ok`, `can_apply`, `strict_eligible`, `issues`, `blocking`, `advisory`,
`unacknowledged`, `codes`, `target`; growth adds `eligible`. The policy is pure — world-space
polygons in, no price, no parcel write. Request keys: `rules`, `use_tag`, `height_m`, `roads`
(CR-010 edge rows), `neighbors`, `driveway`, `acknowledged`, `ignore_ids`,
`expected_parcel_revision` / `parcel_revision`.

### 13.6 Assembly — `systems/building_editor/ExteriorAssembly.gd`

```gdscript
static func assemble(draft: Dictionary, selection: Dictionary = {}) -> Dictionary
```

Result keys: `blueprint`, `authoring`, `stories`, `issues`, `blocking`, `can_save`,
`estimated_cents`, `lot_id`, `selection`. One call serves Studio, placement and runtime. BC4.2
extends the implementation without changing this signature.

### 13.7 Not frozen here

- **CR-053** — no `settings` array on the snapshot; the Studio card cannot retire.
- **CR-054** — no draft-side writer or history for authored feature buckets;
  `ExteriorDraft.gd` and `ExteriorDraftHistory.gd` have no Wave 4 owner.
- **CR-055** — `MeshSurfaceSet` stores the opposite winding to Godot's front face (CR-009); BC4.2
  owns the fix and the three local builders retire afterwards.
- Template, variant and colorway storage (BC4.3) is not frozen until it ships.

## 14. Community Planner seam (additive, CR-065 / CR-067 / CR-069)

New lane **P (Planner)**. `skills/12-community-planner.md` is its operating manual;
`docs/community-planner/DESIGN.md` §10–§12 is the detailed contract.

### 14.1 Reserved keys and root

| Name | Kind | Owner |
|---|---|---|
| `&"communities"` | `ServiceLocator` service and save provider id (`CommunityRegistry`) | P (CP2.1) |
| `&"community_planner"` | `ServiceLocator` key for the planner session | P (CP2.1) |
| `&"community_planner_hud"` | `ServiceLocator` key for the HUD host | H (CP1.5) |
| `&"road_batch"` | `ServiceLocator` key for lane R's batch planner, registered by `RoadRoot` | R (CP2.3) |
| `res://systems/community/CommunityRoot.tscn` | last `Main.LANE_ROOTS` entry | P (CP2.1) |

### 14.2 Session and HUD surface

```gdscript
func get_planner_snapshot() -> Dictionary
func request_planner_action(action: StringName, payload: Dictionary) -> bool
signal planner_state_changed

func bind_session(session: Object) -> bool     # HUD host
func unbind_session() -> void

# Wave 3 integration additions (v5, CR-069), all additive:
func handle_key(event: InputEvent) -> bool                              # Del/Backspace, [ ]
func replace_overrides(rows: Array, label: String = "Reset overrides") -> bool
func build_preview_snapshot(extra: Dictionary = {}) -> Dictionary      # + `preview_edit`

# Wave 5 additions (v6, CR-071–CR-073), all additive:
func get_site_metadata() -> Dictionary
func open_revision(source: CommunityPlan) -> bool
func is_revision() -> bool
func get_revision_base() -> CommunityPlan
func adopted_segment_ids(source: CommunityPlan) -> Array[StringName]
```

Snapshot and intent keys are in DESIGN.md §11. An unknown action or malformed payload returns
`false`; the HUD re-reads the snapshot. Three additive snapshot keys (v5): `step_options`
(`[{id, label, kind, value, min_value, max_value, step, options, unit}]`, the active module's own
options), `access_suggestions` (the Access step's accepted-entry ghosts) and `context_actions`
(`[{id, label}]` for the current selection). A caller that ignores them sees exactly the v4
snapshot.

Four more additive keys (v6, CR-071/CR-072): `area_closed`, `entry_accepted` and
`pattern_chosen` are booleans derived from the authored plan on every read (boundary closed, at
least one entry, an explicit pattern pick — a loaded or revision plan counts as authored, and
undo/redo recompute it); `site` is the optional plain-data row from `get_site_metadata()` and is
**absent** when the plan has no neighbour, no adopted road and no entry, so a snapshot without a
world stays byte-identical. Existing consumers that ignore these keys are unaffected; the HUD
tips prefer the explicit booleans and fall back to the v5 inference when they are missing.

`set_param` accepts the active step's option ids and these HUD spellings:
`access_mode` → `entry_mode`, `brush_width_m` → `brush_width`, `gap_width_m` → `gap_width`,
plus `gap_kind`, `zone_category`, `accept_suggestions` and `zone_<category>_<param>` (applied to
the selected zone as one `set_zone` record, or kept as the next zone's default).
`context_action` is routed to the module that owns the active step; a step with no selection
refuses. `handle_key` is what `CommunityRoot` forwards before any global world delete.

### 14.3 Pre-approved additive seams (Waves 2–5, CR-067)

Lane R, the `&"road_batch"` service plus the `&"alley"` road profile:

```gdscript
func profile_table() -> Dictionary
func sample_draft_2d(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array
func plan(edges: Array[Dictionary]) -> Dictionary   # {ok, reason, failed_key, charge_cents, per_edge_cents}
func apply(edges: Array[Dictionary]) -> Dictionary  # {ok, reason, before_state, after_state, key_to_segment_ids, key_to_node_ids}
func revert(before_state: Dictionary) -> bool
func reapply(after_state: Dictionary) -> bool
```

Lane Z, additive `ZoneParcel` fields `community_id`, `lot_key`, `frontage_dir`, `access_dir`,
`garage`, `setbacks_m`, `pinned`, plus:

```gdscript
func register_batch(parcels: Array[ZoneParcel]) -> bool
func remove_batch(ids: Array[StringName]) -> Array[ZoneParcel]
func community_parcels(community_id: StringName) -> Array[ZoneParcel]
```

`EventBus.action_requested` ids: `tool:community_planner`, `edit_community`, `delete_community`.

### 14.4 Planner records and module surface (v5, CR-069)

The Wave 3 records are additive to the DESIGN §6.6 set; validation is shape-only and a record
without the new keys keeps its old meaning:

```gdscript
set_edges  {edges: Array, entries:    Array = []}   # entries = EntryNode.to_dict() rows;
                                                    # one record = one mutation = one undo
set_zone   {key, category, edges: Array = [], params: Dictionary = {}}
```

`PlanEditModule` additions (every one has a safe default, so a module authored against v4 still
loads unchanged):

```gdscript
func owns_option(id: StringName) -> bool
func get_option_value(id: StringName) -> Variant
func get_context_actions(key: StringName) -> Array[Dictionary]
func handle_context_action(action: StringName, key: StringName) -> bool
func handle_key(event: InputEvent) -> bool          # default: handle_pointer(event, {})
```

A pending `set_edges`/`set_entries`/`set_zone`/`remove_zone` arrives at the evaluator as
`snapshot["preview_edit"]`; `PlanEvaluator.pending_snapshot()` applies it to a **copy** before
evaluation, so a live drag moves the preview while the plan, the revision and the history stay
untouched.

**Existing zoning communities do not move.** `ParcelManager` keeps owning them (CR-062: the optional
`communities` key inside its `&"parcels"` save section, and `add_community` / `get_communities` /
`community_at` unchanged). `CommunityRegistry` owns committed *planner plans* under the separate
`&"communities"` provider id; a plan references a zoning community through the additive
`ZoneParcel.community_id`. No existing API, save key or id changes.

### 14.5 Wave 5 pipeline, site and revision seams (v6, CR-070–CR-073)

All of §14.5 is additive. Defaults are part of the contract: a caller that passes no token, reads
no new key or ignores a new method gets exactly the v5 behaviour.

```gdscript
# PlanEvaluator (lane P). `job` is any RefCounted exposing is_stale(revision: int) -> bool;
# PlanJob is the shipped implementation. null / a job without is_stale = no cancellation.
static func evaluate(snapshot: Dictionary, previous: Dictionary = {}, job: RefCounted = null) -> Dictionary
static func incremental_report(result: Dictionary) -> Dictionary
```

A cancelled pass returns the normal top-level key set plus `cancelled: true`, with `ok: false`,
empty collections, `quote.total_cents = 0` and `timings_usec.cancelled_at`. **Normal results do not
carry `cancelled`**; read `bool(result.get("cancelled", false))`. `RESULT_VERSION` stays 1.

`incremental_report()` returns `tile_calls`, `reused_blocks`, `blocks`, `graph_reused`,
`retiled_block_keys`, `dirty_block_keys`, `total_usec` and `stages_usec`; it reads only
`timings_usec`, the bag `PlanGolden` and `test_cp22_preview` already ignore. `PreviewPipeline`
adds `preview_drag(snapshot: Dictionary) -> Dictionary` (`{}` when there is no submitted revision
or no base result; the returned partial is not the accepted revision — `get_latest()` stays the
worker's authoritative result).

The planner snapshot's four v6 keys and the session's site/revision methods are described in
§14.2. `site` keys are `boundary`, `neighbours`, `adoption`, `links`, `pairs`, `entries`, `ok` and
`issues`; the generator snapshot may additionally carry `params.adopted_edges` and
`entries[].pair_id`. Since v7 (CR-074) the pairing is also stored on `EntryNode.pair_id`, and the
commit/revision/delete commands upsert the zoning community row (`{id: plan.id, name, polygon}`)
so both save providers carry the community.

Private by design, **no contract**: the `remnant: true` flag on a sub-`min_block_area_m2` block
(`BlockExtractor` → `LotTiler`; public block rows stay `{key, polygon, holes, alley}`), Gate 4's
coverage-tolerance classifier, and the evaluator's stage cache (`_blocks_cache.graph_key` /
`graph_base`). A consumer must not read them across the pipeline seam.

## 15. Road plans (CR-200, additive)

ToolService begins planning after activating a tool exposing begin_road_plan() -> void. The tool ends the session on deactivate. Direct standalone activation remains compatible. RoadTool owns the staged graph. Its road_plan_history(redo: bool) -> bool moves one gesture and road_plan_command() -> EditorCommand revalidates revisions, returning null on failure. A successful command carries the negative of the total quote in cents. Grid (snap) and road magnets (magnets) are independent ToolOptions.

ToolService.road_plan_active() -> bool marks local history ownership. ToolService.road_plan_snapshot() -> Dictionary returns {} outside Roads. It copies RoadTool.road_plan_snapshot() fields dirty, can_undo, can_redo, cost_cents (positive total), reason (blocking string), revision, length_m, worst_grade_pct, affected_owners, pending_nodes, items, grid and magnets, adding active, inspecting, grade and exit_pending booleans plus budget validation. Each item contains cost_cents, length_m, worst_grade_pct and affected_owners. Pending node IDs are provisional.

ToolService.road_plan_intent(action: StringName) -> bool accepts undo, redo, apply, discard, keep, inspect, grade and exit. Inspect and grade toggle. Apply or Discard closes the plan and completes a pending switch. ToolService.road_plan_changed() signals lifecycle, exit and display changes. Read the snapshot for gesture changes. GameClock.hold_road_plan(enabled: bool) -> void belongs exclusively to ToolService.

TerrainService.road_plan_sample(point: Vector2) -> Dictionary reads XZ and returns height_m, grade_percent, label, water_level_m, revision, cover_revision and relief_revision, or {} outside the map or without terrain.

Wave 3 (CR-201, additive): ToolService.road_plan_tool_intent(action: StringName) -> bool forwards curve, straighten, corner, finish and cancel to the active tool's curve_intent() when present, emitting road_plan_changed on success. The road snapshot adds guides, free, snap_source, curve, can_straighten, can_finish, bend_grip and grips. RoadSegment adds optional curve_version, curve_knots, curve_corners and curve_tangents; save rows include them only for authored segments, and missing or unknown versions load as legacy sampled curves. RoadNetwork.plan_placement takes an additive trailing curve: Dictionary = {}; plan_curve_edit and RoadCurve expose authored anchors. Details: agent-runs/road-building/wave-3/RB3.2.interface.md.

Wave 4 (CR-202, additive v15): `RoadProfile.one_way` keeps legacy two-way rows when 0 and writes only nonzero values; `RoadSegment.lane_edits` holds interval rows (empty for old roads, persisted only when non-empty, remapped across `split_segment`). ToolService owns the lane session: `road_lane_active()`, `road_lane_snapshot()`, `road_lane_begin(host_id, params)`, `road_lane_update(params)`, `road_lane_intent(action)` and `road_lane_commit()`. The snapshot returns `{}` outside a session and otherwise copies the `RoadLaneEdit.plan` dictionary plus `active`, `host_id`, `selected_id`, `requested`, `reason`, `blocked_reason`, `can_apply`, `arrival_label`, `side_label` and stable lane IDs. One accepted plan commits one `LaneEditCommand` (single `road_network_changed` per direction, exact cents refunded on undo). `LaneGraph` lane reads and `find_lane_route()` supplement aggregate edges; lane-less segments keep every legacy result. `RoadLaneInput` is the pure handle/hit/hysteresis model; `RoadLaneOverlay` reads only the snapshot and sends intents. Details: agent-runs/road-building/wave-4/RB4.*.interface.md.

Wave 5 (CR-203, additive v16): `ToolService.road_lane_intent` accepts `approve_parking`/`use_parking`; the lane snapshot adds `parking_loss`, `parking_lost`, `parking_approval_required`, `parking_conversion` and `affected_sites`, plus `road_lane_handles(project, selected_id) -> Array[Dictionary]` and `road_lane_changed_serial() -> int`. `RoadLaneEdit.plan` accepts `accept_parking_loss`, `entrances` and `community_owned`, and screens real `ParcelManager`/`BuildingRegistry` services for locked, community, occupied and entrance conflicts. `InteractionController` handles the live plus/branch gesture in the 3D view; `HUDRoot` mounts `RoadLaneOverlay`, which refreshes on the serial and exposes the parking decision button. `TrafficSim` consumes lane links (`sync_lane_strips`, `add_lane_trip`, lane flow/saturation/delay reads). Details: agent-runs/road-building/wave-5/RB5.*.interface.md.

Wave 6 (CR-204, additive v17): `RoadNode.junction` stores an authored junction record and is written only when non-empty. `RoadJunctionEdit` builds candidate arms, movement and crossing IDs, validates phase conflicts (same approach, same exit, head-on), crossing sidewalk access, stale revisions and protected/occupied sites, and applies the record. `JunctionEditCommand` commits one reversible transaction with exact cents. ToolService owns the junction session: `road_junction_active()`, `road_junction_snapshot()`, `road_junction_changed_serial()`, `road_junction_begin(node_id, params)`, `road_junction_update(params)`, `road_junction_intent(action, value = null)` and `road_junction_commit()`. `JunctionOverlay` is mounted by `HUDRoot.get_junction_overlay()`. Details: agent-runs/road-building/wave-6/RB6.*.interface.md.

Wave 7 (CR-205, additive v18): `TrafficTrial` owns repeatable schedules and isolated fixed-step runs on copied graphs. ToolService exposes `road_trial_*` session methods with stale detection against graph/draft identity, session best, restore best and apply guard; live graph, clock and money stay untouched. `TrafficSim.set_junction_records()` lets authored junction records change node delay and `get_trip_samples()` feeds schedule sampling. `TrafficTrialOverlay` draws measured vehicles and lane-change blending at 1x/fast speed. `JunctionOverlay` draws the world-space junction diagram and supports pointer drag of the stop line via `road_junction_handles()`/`road_junction_diagram()`. Details: agent-runs/road-building/wave-7/RB7.*.interface.md.

Wave 8 (CR-206, additive v19): four road workshop/challenge content files join the catalog without changing the original six. `ScenarioService.is_workshop_id()`/`is_workshop()` and the `traffic_delay`/`traffic_saturation` metric reads expose traffic criteria. `RoadLaneEdit.plan` discovers driveways automatically from built parcels (`auto_entrances`), blocks community parcels with a revise-the-community reason, and `RoadJunctionEdit` does the same for junction footprints. Details: agent-runs/road-building/wave-8/RB8.*.interface.md.

Wave 8 completion (CR-206, v19): ScenarioDef carries content_version/challenge; ScenarioService exposes versioned records/drafts, publish guard, retry and continue-in-free-build, and save provider version 2 with v1 pass-through. ScenarioHud exposes Road Workshop entry, challenge picker labels, optional hints, Retry, Edit again and Keep in free build. Reports: agent-runs/road-building/wave-8/.

Wave 9 (CR-207, v20): release verification adds no production API. Release tests and the RB9 windowed board cover catalog compatibility, six passing challenge traces, geometry at 400 segments, traffic conservation and replay, input action paths and first-use HUD wording. Release report: agent-runs/road-building/RELEASE.md.

## 16. Build mode, Wave 11 (v21, additive)

- **Ways (CR-208):** `MobilityService.get_walk_route(from_xz, to_xz) -> {reachable, blocked, points, metres}` knows doors, steps, rails, garden paths, fences and gates. For a click or a report, not for every frame. `get_sidewalk_path()` is unchanged.
- **Removal (CR-209):** `DemolishTool.get_removal_targets()` is what is marked and what goes; `RemovalRules.problem()` says why something stays. `RoadClearance.removal_problem()` has an optional last parameter `without`. Tools may offer `get_chip_options()` and `get_pointer_note()`. `CommunityPlannerSession.is_drag_live()`.
- **Zoned areas (CR-213):** `DemolishTool` kind `communities` also takes a zoned area of the Zone community tool. `RemovableCommunity` gains `zoned`, `of_zone(area)`, `zone_at(xz)` and `ZONE_DELETE_ACTION := "delete_zone_community:%s"`; a planned community wins where both cover the point. `ParcelRoot` answers `delete_zone_community:<id>` with `CommunityCommand.erase()`. `CommunityCommand.delete_problem(parcels, id)` and `holds_lots(parcels, community)` are the one refusal rule for the command and the pointer.
- **Moving nodes (CR-210):** a plan with the key `rows` is a node move; `RoadDraft.stage()` and `RoadDraftCommand.validate()` take it. `RoadAngles.chosen` is the Angle option of the Roads tool and of the planner's Streets step. Lane handles are off (`RoadTool.lanes_are_drawn`).
- **Previews and looks (CR-211):** `BlockPlan.compile_preview()` is for prices only. Whoever adds something that shapes a wall bay, platform or decor adds it to that piece's key (`PieceBook`). All road paint is computed in `road_surface.gdshader`; bays come only from `RoadMeshBuilder.parking_slots()`; `apron_reach()` is the only source for trims.
