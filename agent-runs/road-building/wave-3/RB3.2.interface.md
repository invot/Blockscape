# RB3.2 · Authored road curves — public interface

Additive under Wave 3 grant. No frozen signature changed. C owns the contract file; the one
core seam the lanes need is listed at the end.

## Data (`data/RoadSegment.gd`)

New optional fields, default legacy:

- `curve_version: int = 0` — 0 = legacy sampled polyline; 1 = authored cubic Hermite curve.
- `curve_knots: PackedVector3Array` — authored anchors including both endpoint knots (first/last
  equal the node positions).
- `curve_corners: PackedInt32Array` — knot indices whose tangent breaks (controlled corner).
- `curve_tangents: PackedVector3Array` — optional per-knot plan tangent direction override
  (zero vector = automatic; tangents are normalized and scaled to the local span by the sampler).

Methods: `is_authored_curve() -> bool`, `set_authored(knots, corners = [], tangents = [],
keep_points = false) -> void`, `clear_authored() -> void`, `get_curve_anchors() -> Array[Dictionary]`.

`control_points` stays the single derived polyline used by render, crossing, cost, trim and save
paths. Legacy curves never change representation unless explicitly edited. Path fields
(`path_id`, `lot_id`, `widths`, `handles`) are untouched and separate from `curve_*`.

### Save / version behaviour (`RoadNetwork.capture_state` / `apply_state`)

Authored segments add exactly these keys to their save row: `curve_version: 1`, `curve_knots`,
`curve_corners`, `curve_tangents`. Legacy segments keep the old keys only (verified by
`tests/test_bm5_1_r.gd`: `id, a, b, curve, points, profile, markings, speed`). Saving writes the
stored `points` (canonical sampled geometry, including graded heights) and the knots. Loading a
version-1 row with `curve_knots.size() >= 2` restores all four fields and keeps the saved points
(rebuilds from knots only if points are missing). Missing or unknown versions load as legacy
version 0 with saved points untouched. A version-1 save is refused safely by an older build as an
ordinary row with extra ignored keys.

## Evaluation and anchors (`systems/roads/RoadCurve.gd`, `class_name RoadCurve`)

Constants: `VERSION = 1`, `TOLERANCE_M = 0.05`, `MAX_CHORD_M = 4.0`, `MIN_KNOT_GAP_M = 0.5`,
`MIN_LENGTH_M = 2.0`.

Static methods:

- `sample(knots, corners = [], tangents = [], tolerance = TOLERANCE_M) -> PackedVector3Array` —
  tangent-continuous cubic Hermite through the knots. Smooth interior knots share one tangent;
  `corners` break it; endpoint `tangents` preserve chaining. Adaptive subdivision keeps the plan
  within `tolerance` of the spline and caps curved spans at `MAX_CHORD_M`; straight spans stay
  two points. Endpoints are exactly `knots[0]` and `knots[-1]`. This is the canonical plan used
  for preview, commit, split and persistence (preview = built geometry).
- `through_point(start, through, end, start_tangent = ZERO, end_tangent = ZERO, corner = false) ->
  Dictionary` — `{ok, reason, knots, corners, tangents, points, length_m}`. Refuses near-singular
  grips with a repair sentence.
- `validate_knots(knots) -> String` — consecutive gaps below `MIN_KNOT_GAP_M`.
- `validate(points, half_width = 0.0) -> String` — empty when valid, otherwise a player sentence:
  zero spans, folds/cusps (backwards tangent), self-overlap, too-tight inner curb (offset
  reversal at `half_width`), too short.
- `anchors(segment) -> Array[Dictionary]` — rows
  `{index, point_index, position: Vector3, kind, editable, authored}`.
  Authored: one row per knot (`index` = knot index, `point_index = -1`, kinds `end`, `through`,
  `corner`, `editable` for interior knots). Legacy: endpoints plus simplified interior anchors
  (Douglas-Peucker, tolerance 0.35 m) or path `handles`; rows carry `point_index` into
  `control_points`, kinds `end`/`bend`. `index` is the row ordinal passed to `move_anchor`.
- `move_anchor(segment, anchor_index, position, tolerance = TOLERANCE_M) -> Dictionary` — returns
  `{ok, reason, points, authored, curve_version, curve_knots, curve_corners, curve_tangents}`.
  Authored: moves the knot and resamples. Legacy: only the span between the neighbouring anchors
  is resampled; every control point outside that span stays byte-identical. Legacy paths with
  widths/handles move only their grip point to keep per-point arrays aligned. Refused moves keep
  the original points.
- `straighten(segment) -> Dictionary` — chord result `{ok, points, authored: true, curve_version:
  1, curve_knots: [start, end], curve_corners: [], curve_tangents: []}`.
- `slice_knots(knots, corners, tangents, points, from_m, to_m, start_pos, end_pos) -> Dictionary`
  — piece knots used by crossing splits and `split_segment`; adds synthetic knots every 8 m so a
  split piece keeps its original curvature.
- `simplify_indices(points, tolerance) -> PackedInt32Array`, `length_of(points) -> float`,
  `signed_area(points) -> float`.

## Network (`systems/roads/RoadNetwork.gd`)

- `plan_placement(start_node_id, start_position, end_position, profile, is_curve = false,
  curve_bulge = 0.0, end_node_id = "", curve: Dictionary = {}) -> Dictionary` — additive trailing
  parameter. `curve` is `{knots: PackedVector3Array, corners?: PackedInt32Array, tangents?:
  PackedVector3Array, is_curve?: bool}` (endpoints are forced to the resolved start/end).
  The legacy `is_curve` + `curve_bulge` path and `sample_draft_2d` are unchanged. Authored plans
  return the usual placement rows plus
  `authored: true, curve_version: 1, curve_knots, curve_corners, curve_tangents`; `draft` is the
  canonical sample. One `plan["draft"]` drives preview and commit.
- `plan_curve_edit(segment_id, knots, corners = [], tangents = [], is_curve = true) -> Dictionary`
  — existing-segment edit plan: `{ok, reason, curve_edit: true, edited_id, source_revision,
  profile, draft, length_m, is_curve, authored: true, curve_version, curve_knots, curve_corners,
  curve_tangents, charge_cents: 0}`. Validated through `RoadCurve.sample` and `validate`.
- `apply_plan(plan)` handles `curve_edit` (replaces points + authored fields, clears cells, keeps
  nodes/profiles/IDs, updates UV origins in the same transaction) and copies authored fields to
  new segments; when a crossing splits an authored plan, each piece gets `slice_knots` data with
  its exact sliced points. `split_segment` / `_split_raw` preserve authored knots on both halves.

## Tool (`systems/roads/RoadTool.gd`)

- `MODE_OPTIONS` appends `"Through"` at index 6 (`const THROUGH := 6`); existing mode indices and
  the legacy Curve + Shift-bulge behaviour are unchanged. Straight click-click/drag preserved.
  Through mode: click Start -> click Through -> click End (click-only, no modifier).
- Bend grip on an armed Straight preview: `get_bend_grip()` returns
  `{kind: &"bend", role: &"bend", position: Vector3, radius: float, editable: true}` or `{}`.
  Pressing within the radius and dragging bends the span through the grip (authored curve);
  releasing commits one staged stroke; an invalid drag keeps the last valid grip and shows its
  reason.
- `get_curve_grips() -> Array[Dictionary]` — `{kind, role, position, index, editable}` rows for
  preview grips/rings (`start`, `bend`, `through`, `corner`, `continue`).
- `curve_intents() -> PackedStringArray` = `curve, straighten, corner, finish, cancel`.
  `curve_intent(action: StringName) -> bool`: `curve` enters Through mode keeping an armed start;
  `straighten` restores the chord of the armed preview; `corner` toggles a tangent break at the
  through knot; `finish` commits the preview (or finishes an anchor drag); `cancel` drops the
  pending stroke.
- Anchor editing of existing roads (I resolves pick order and calls these):
  `pick_anchor(ground_hit, radius_m = 2.5) -> Dictionary` and `get_anchor_near(xz, radius_m) ->
  Dictionary` return `{segment_id, index, position, kind, distance}` (or `{}`).
  `begin_anchor_drag(anchor) -> bool`, `drag_anchor(point: Vector3) -> bool`,
  `finish_anchor_drag() -> bool`, `cancel_anchor_drag() -> void`, `is_anchor_dragging() -> bool`.
  A drag previews on the road; invalid/blocked moves return false and keep the last valid preview;
  finish stages one draft step (or commits directly outside a plan); cancel changes nothing.
- Options via `set_option`: existing `snap` (grid), `magnets`, `angle_step`; new `guides: bool`
  (stored in `guides_enabled`) and `free: bool` (stored in `force_free`, persistent bypass of
  snap/magnets/grid/angle). `ground_hit["snap_free"] = true` is the temporary bypass and now also
  works in curve gestures.
- `road_plan_snapshot()` adds these keys for I/H: `guides: bool`, `free: bool`,
  `snap_source: StringName` (`&"free"`, `&"node"`, `&"road"`, `&"grid"`, `&"angle"`),
  `curve: bool`, `can_straighten: bool`, `can_finish: bool`, `bend_grip: Dictionary`,
  `grips: Array[Dictionary]`. Existing keys and meanings unchanged.

### Record examples (fixtures)

Through-point placement plan (60 m, through (20, 0, 12)), after `plan_placement(...)`:

    {ok:true, is_curve:true, authored:true, curve_version:1,
     curve_knots:[Vector3(0,0,0), Vector3(20,0,12), Vector3(60,0,0)],
     curve_corners:PackedInt32Array(), curve_tangents:[ZERO, ZERO, ZERO],
     draft:PackedVector3Array([... >= 3 sampled points ...]), length_m: ~60,
     charge_cents: profile cost of length_m, crossings:[], start_node_id:...}

Anchor edit plan produced by `RoadTool.drag_anchor`:

    {ok:true, curve_edit:true, edited_id:&"seg_...", source_revision:int,
     profile:RoadProfile, draft:PackedVector3Array, authored:true, curve_version:1,
     curve_knots:..., curve_corners:..., curve_tangents:..., is_curve:true,
     length_m:float, charge_cents:int (non-negative length delta), crossings:[]}

## Core seam requested from C (additive, no frozen change)

- `ToolService.road_plan_tool_intent(action: StringName) -> bool` forwarding to the active tool's
  `curve_intent(action)` when present (for H buttons/keyboard). `road_plan_snapshot()` already
  forwards the new snapshot keys unchanged.
- I may call the active road tool's anchor API through `ToolService.get_active_tool()` (or a thin
  additive facade if C prefers). No change to `road_plan_intent` actions is required.
