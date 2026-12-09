# 01 — Architecture & Cross-Lane Contracts (v2, FROZEN)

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
`systems/economy/EconomyRoot.tscn` — CR-040). No lane edits `Main.tscn`; adding a root means showing up in a list
that is already there. The list is `Main.LANE_ROOTS` in the order above — 11 paths, verified
against `scenes/Main.gd` at v2.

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
