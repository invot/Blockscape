# RB3.1 · Geometry identity, history and integration — interface

Lane C owns the shared contract additions and integration acceptance. Base
`000e2444b11d582c36b3dd3a7d1ec7ab9857509b` = Wave 2 end = `road-building-wave-3-start`.

## Contract addition (serial, additive)

- `skills/01-architecture-contracts.md` §15 Wave 3 addendum (v14 header) and
  `docs/CONTRACT-REQUESTS.md` CR-201: additive authored curve save keys and version, additive
  `ToolService.road_plan_tool_intent(action)` seam, additive input trace/snap record and UI
  teaching seam. No frozen signature changed.
- `core/ToolService.gd`: `road_plan_tool_intent(action: StringName) -> bool` forwards to the active
  tool's `curve_intent(action)` when present and emits `road_plan_changed` on success; returns
  false outside an active plan, while applying or without the method.
- `RoadSegment` authored curve data is optional and versioned (see `RB3.2.interface.md`). Legacy
  saves without `curve_version/curve_knots/curve_corners/curve_tangents` load as version 0 with
  the saved sampled points; authored rows round-trip knots/corners/tangents/version and keep
  their derived `control_points`. Splitting an authored curve keeps both pieces authored with
  sparse knot rows; derived samples are never promoted into anchors.

## Input trace (see `RB3.3.interface.md`)

- `InteractionController.get_road_plan_snap() -> Dictionary` — last published record.
- `InteractionController.get_road_input_trace() -> Array[Dictionary]` — rows with
  `pointer`, `screen`, `position` (snapped target), `world` (ground target), `source`, `kind`,
  `target_id`, `held`, `bypass`, `defer_source`, `grid`, `magnets`, `guides`, `free`.
- `RoadTool._resolve_point` copies the controller's `snap_source` while free, so the trace,
  controller record and `ToolService.road_plan_snapshot()["snap_source"]` agree for nodes,
  guides, grid and free hits.

## Test and acceptance seams

- `tests/test_rb3_1_c.gd`:
  - legacy sampled curve vs authored curve saved/reloaded through `SaveGame` +
    `RoadService.save_state()/load_state()` (ResourceSaver/ResourceLoader round trip), including
    the pre-Wave-3 row without curve keys;
  - grip move staged as one step, draft undo/redo, subsequent drag cancelled without altering
    accepted points, Apply as one district command with exact undo/redo;
  - draft re-entry guard after staging, split into authored pieces with authored-only anchors,
    state undo/redo guard and re-entry after split;
  - end-to-end input trace through the production `InteractionController` with a real
    `RoadTool` and plan camera: node target, grid fallback/adopted source, persistent Free.
- `tests/acceptance/road_building/rb3/board.tscn` + `board.gd`: windowed Main exercise. Fixture:
  paused angled camera over a procedural shoreline bank (`coast = 46 + 7*sin(x*0.05)`), traffic
  overlay active, one pre-existing east–west street at z = -6. Steps: enter top-down map, drag the
  bend grip of a straight shoreline preview without grid, append an S through a second authored
  curve, snap the next end to the existing street node, enable grid and draw a side road from the
  shoreline junction, move the original bend with the anchor API, undo/redo it, check two zoom
  silhouettes, Apply once, save, undo to baseline, redo, reload and verify authored curves and
  camera/overlay/pause restoration. Evidence PNGs live in `RB3.1.evidence/`.
