# RB3.3 · Free drawing and snap resolution — public interface

Additive under Wave 3 grant `systems/interaction/`. No frozen signature changed. C owns shared
contract files; the core seam (`ToolService.road_plan_tool_intent`) and contract v14 are recorded
in `skills/01-architecture-contracts.md` §15 and `docs/CONTRACT-REQUESTS.md` CR-201.

## `systems/interaction/RoadPlanInput.gd` (`class_name RoadPlanInput`)

Pure world-input resolver for the road map. Priority per PLAYBOOK §2:
node → compatible segment → tangent/parallel guide → grid/angle (delegated to the road tool) →
raw pointer.

- `reset() -> void` clears the held target, last record and trace.
- `reset_hold() -> void` forgets the held target only (after a commit, grip/anchor pick, ring pick
  or plan view change).
- `resolve(tool, hit, snapshot, event, camera, pointer) -> Dictionary` returns
  `{"hit": Dictionary, "record": Dictionary}`. `hit` is the dictionary handed to the tool with
  `snap_free`, `snap_source` and the resolved world position. `record` is the trace row.
- `metres_per_pixel(camera, at) -> float` static helper used for zoom-independent pick radii.
- `record_pick(kind, position, pointer, target_id = &"") -> Dictionary` records a direct pick
  (grip, anchor, continue ring).
- `update_pick(position, pointer) -> Dictionary` updates the last record during an anchor drag.
- `record_kind(kind) -> Dictionary` changes the record/row kind (continue ring) while keeping the
  winning snap source.
- `adopt_tool_source(source) -> Dictionary` lets a deferred legacy resolution adopt the source the
  road tool reports (`grid`, `angle`, `node`, `road`, `free`).
- `get_record() -> Dictionary`, `get_trace() -> Array[Dictionary]` — last record and bounded
  history (`TRACE_LIMIT` rows).

Record fields (keys always present):
`source` (`&"node"`, `&"road"`, `&"guide"`, `&"grid"`, `&"free"`, `&"grip"`, `&"anchor"`,
`&"continue"`, `&"node"`/`&"road"` from legacy tool), `kind` (`&"node"`, `&"segment"`,
`&"tangent"`, `&"parallel"`, `&"grid"`, `&"free"`, `&"bypass"`, `&"grip"`, `&"anchor"`,
`&"continue"`, `&"suppressed"`, `&"tool"`, `&"none"`), `target_id: StringName`,
`position: Vector3` (snapped result), `world: Vector3` (world target given to the tool),
`pointer: Vector2`, `screen: Vector2`, `held: bool`, `bypass: bool`,
`defer_source: bool`, and the active `grid`, `magnets`, `guides`, `free` booleans.

Constants: `NODE_ACQUIRE_M = 5.0`, `NODE_RELEASE_FACTOR = 1.5`, `SEGMENT_MIN_M = 3.0`,
`SEGMENT_RELEASE_FACTOR = 1.35`, `RELEASE_MIN_PX = 24.0`, guide/grid tolerances in pixels.
Magnetic targets acquire inside the acquire radius and release only past the wider release
radius; equal distances break by target id; bridge-level decks and all-bridge nodes are
ineligible (suppressed → grid or free with `snap_free = true`); off-grid tangent extensions
follow the nearby road centreline; a persistent Free option or temporary bypass keeps the raw
point.

## `systems/interaction/InteractionController.gd`

- `get_road_plan_snap() -> Dictionary` — duplicate of the last published record.
- `get_road_input_trace() -> Array[Dictionary]` — trace history of the current map entry.
- `is_road_anchor_dragging() -> bool`, `is_road_grip_dragging() -> bool`.
- `signal road_plan_snap_changed(record: Dictionary)` — emitted when source/kind/position/held
  changes.
- Pointer routing: `_road_plan_press()` intercepts the bend grip (screen radius
  `ROAD_GRIP_PICK_PX = 22`), the continuation ring (`ROAD_CONTINUE_PICK_PX = 18`), and existing
  road anchors (`ROAD_ANCHOR_PICK_PX = 18`, clamped in world metres `1.4–12.0`) before the tool.
  Anchor drags finish on release or cancel via `_road_cancel_pointer_gesture`; grip drags cancel
  through `curve_intent(&"straighten")` (falling back to `cancel()`). Focus loss cancels held
  gestures. Release outside the viewport resolves at the last map point.
- Every active-plan motion/button hit passes through `RoadPlanInput.resolve` and publishes the
  record; deferred legacy results adopt the tool's reported `snap_source`.

## `systems/interaction/ToolOptionsBar.gd`

- `_with_road_plan_specs(base) -> Array[ToolOption]` adds synthetic toggles for the active road
  plan when the road tool does not expose them: `&"free"` ("Free draw") and `&"guides"` ("Guides"),
  pushed through `ToolService.set_option(id, on)`. Existing tool specs keep priority; no tool id
  branching.

## `systems/roads/RoadTool.gd` hook

- `_resolve_point` copies a non-empty `ground_hit["snap_source"]` into `_last_snap` while the
  point is free, so `road_plan_snapshot()["snap_source"]` reflects controller-resolved guides
  and suppressed grid hits.

## Behaviour notes for H/C

- H reads `snap_source` from `ToolService.road_plan_snapshot()` and maps it to text/cue labels.
- C records the pointer/world/source trace from `InteractionController.get_road_input_trace()`.
- Escape twice in a clean plan: first cancels a held drag/stroke, second leaves a clean plan;
  with an armed preview the second Escape drops the preview and closes the clean map.
