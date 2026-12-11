# CP3.1 — Draw and sculpt the area, entries and zone shapes: report

- **Outcome:** PASS. Implementation complete; targeted gate green (`check.sh` on all six files,
  `test_cp31_area_edit` 92 assertions / 0 failures). Full-suite and project-parse gates are red on
  three files outside this grant; attributed below with the exact fix.
- **Lane / tree:** P, `main`, shared checkout. No branch, worktree, commit, tag, stash or checkout.
  Every write is inside the CP3.1 grant plus generated `.uid` sidecars for those files.
  No file outside the grant was edited.

## Files

Created (grant):

| File | What it is |
|---|---|
| `systems/community/editing/PolygonDrawController.gd` | shared click-to-add loop (points, rubber band, close/Backspace/Shift/Ctrl, snap guides, hover) and the static edge-edit helpers (vertex, arc handle with the straight detent, insert lookup, centre, translate) |
| `systems/community/editing/EntrySuggest.gd` | pure entry suggestions (road ≤ 30 m, one per 40 m of perimeter; bike/walk near `paths` rows) and the link preview (T onto a segment, node id when the row carries one, or none) |
| `systems/community/editing/AreaEditModule.gd` | Area step: draw, vertex drag, arc drag with `clamp_bulge`, insert (bi-arc aware, entries remapped by world position), Del + heal, centre move, guides/hover |
| `systems/community/editing/AccessEditModule.gd` | Access step: accept ghosts, add Road/Bike/Walk entries, drag along the perimeter, Del, per-entry link preview |
| `systems/community/editing/ZoneShapeModule.gd` | Zones step: boundary-constrained draw, category option, overlap refusal, vertex reshape of an existing zone |
| `tests/test_cp31_area_edit.gd` | 14 tests, 92 assertions, fake ctx plus one real-`CommunityPlannerSession` integration test |

Generated UID sidecars (untracked, expected): `PolygonDrawController.gd.uid`,
`EntrySuggest.gd.uid`, `AreaEditModule.gd.uid`, `AccessEditModule.gd.uid`,
`ZoneShapeModule.gd.uid`.

## Behaviour, as implemented

- **Drawing:** left click adds a snapped point; a click within 2 m of the first point, or a
  double-click (≤ 350 ms, ≤ 2 m), closes. A close is refused with a reason when the polygon is not
  simple (`Geom2D.is_simple`); the points survive so the player can Backspace and fix it.
  `Backspace` removes the last point while drawing.
- **Shift** suspends snapping entirely (`BoundarySnap.snap_point(..., disabled)`); **Ctrl** projects
  the point onto the 0/45/90° rays relative to the previous point (`BoundarySnap.constrain_angle`,
  45° step) after snapping.
- **Snap guides:** `get_hover()["guides"]` carries the BoundarySnap guide plus the live rubber-band
  edge; hover rows are `{key, kind, handle, cursor_hint, guides}` (plus additive `point`/`snap`/
  `pointer` for the overlay).
- **Arc handle:** the cursor is decomposed into `curve_t` (along the chord, clamped to
  [0.15, 0.85]) and `bulge_h` (perpendicular), and `ArcEdgeMath.clamp_bulge` runs every frame, so
  the handle visibly stops at the limit and the hint carries its reason. The 0.25 m straight snap
  has a detent: from 0 the handle stays at 0 until the cursor is 0.5 m out.
- **Insert:** a press on an edge, or a click (no drag ≥ 0.4 m) on its arc handle, splits at that
  parameter. `ArcEdgeMath.insert_vertex()` returns **two or three** edges; a bi-arc split off its
  apex also brings the apex vertex back. Entries and the selection are therefore remapped by
  **world position** (`param_to_point` → `point_to_param`), never by index.
- **Del** deletes the selected/hovered vertex through `ArcEdgeMath.delete_vertex` and is refused
  when the result is not simple or leaves the district bounds. A triangle refuses the delete.
- **Centre handle** drags the whole shape; the delta is grid-snapped and the release is validated.
- **Entries:** ghosts are accepted with one click; a perimeter click adds the selected mode;
  dragging rewrites only `edge_index` + `t_along_edge` (id, mode and link preserved); Del removes.
- **Zones:** a point outside the community boundary is refused, not clamped; a self-crossing or
  overlapping zone is refused with a reason; the category comes from the `zone_category` option.
- **Purity:** modules never touch `CommandStack`, `RoadService` or `ParcelManager`; every plan write
  is `ctx.apply_edit(record, label)` and every live drag is `ctx.preview_edit(record)`.
  The world snapshot is gathered through `ctx.build_preview_snapshot()` and cached per activation,
  refreshed after a committed gesture.

Records emitted (exact shapes):

```gdscript
{"kind": &"set_edges",   "edges": [{start, end, curve_t, bulge_h}]}
{"kind": &"set_entries", "entries": [{id, edge_index, t_along_edge, mode, external_kind, external_id}]}
{"kind": &"set_zone",    "key", "category", "edges": [...], "params": {...}}
```

## Commands run (real output)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh res://systems/community/editing/PolygonDrawController.gd` | **0** | `check: 1 script, 0 parse failures` |
| `…/EntrySuggest.gd`, `…/AreaEditModule.gd`, `…/AccessEditModule.gd`, `…/ZoneShapeModule.gd`, `…/test_cp31_area_edit.gd` (one run each) | **0** | `check: 1 script, 0 parse failures` (six runs) |
| `bash scripts/test.sh cp31_area_edit` (first run) | **1** | `85 assertions, 10 failures` — own bugs, fixed (see below) |
| `bash scripts/test.sh cp31_area_edit` (final) | **0** | `test_cp31_area_edit.gd 92 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 787 assertions, 0 failures` |
| `bash scripts/check.sh` (whole project, before the sibling regression) | **0** | `check: 450 scripts, 0 parse failures` |
| `bash scripts/check.sh` (whole project, final + one retry) | **1** | `check: 450 scripts, 1 parse failures` — `systems/community/pipeline/PlanEvaluator.gd:474` (CP2.2/CP5.2, in flight; not this grant) |
| `bash scripts/test.sh cp21_session` | **1** | `228 assertions, 2 failures` — see follow-up 1 |
| `bash scripts/test.sh` (full suite) | **1** | `44,377 assertions, 3 failures` — all three attributed below |
| `"$(bash scripts/godot.sh)" --headless --path . --quit-after 60` | **0** | boots, no `SCRIPT ERROR`, no module-load warning |

Own bugs found by the first targeted run and fixed: the drag release read a gesture dictionary it
had already cleared (no commit on release); the second press of a closing double-click re-selected
the new vertex and left a gesture open (now suppressed for 350 ms via
`PolygonDrawController.recently_closed()`); two test fixtures were wrong (Ctrl expected the
pre-snap point; the overlap fixture started inside the existing zone, which selects it by design).

## Visual check

**NOT RUN — windowed draw/curve/accept.** Reason: this grant has no input-injection harness, and the
overlay that consumes `get_hover()` guides is CP3.5/H (`ui/community/**` is not lane P). Lane H's
existing probes (`ui/community/dev/*_probe_body.gd`) use fake sessions and were being edited by a
parallel task during this run, so using them would couple two lanes.

Exact check for the integrator (after the HUD host is mounted and CP3.5's overlay lands): in
Community mode press `P`, draw a five-point area with one curved edge beside an existing road
(close on the first vertex), drag the curved edge's handle until it stops and read the reason in the
hint, accept the suggested road ghost, then `Ctrl+Z` once — the area, its entries and the ghost must
all return to the previous frame. Handles and guide lines must be readable at 1280×720.

## Proposed contract requests (integrator writes `docs/CONTRACT-REQUESTS.md`)

1. **`set_zone` carries no geometry.** `PlanRecords._SPECS[&"set_zone"]` validates only
   `{key, category}`, and `CommunityPlannerSession._apply_record` refuses `set_zone` until CP2.5, so
   a drawn zone can be validated locally but not read back.
   - Requested by: lane P (CP3.1). Callers: `ZoneShapeModule._close_drawing`/`_drag_candidate`.
   - Proposed: additive `edges: Array[Dictionary]` and `params: Dictionary` keys on the `set_zone`
     record, applied by CP2.5's session handler (`params` reuses `CustomZonePlan.default_params`).
   - Fallback used meanwhile: the keys are emitted today (validation tolerates extra keys); the
     session's refusal is surfaced as the module's reason. Blocks: zones are not authorable until
     CP2.5. Nothing else in CP3.1 blocks.
2. **One gesture that changes the edge count needs two records.** Entry anchors are
   `edge_index + t_along_edge`, so an insert/delete that re-indexes the boundary must also rewrite
   the entries; the record vocabulary has no combined kind.
   - Requested by: lane P (CP3.1). Callers: `AreaEditModule._commit_edges` (insert, delete, and a
     re-draw over an existing boundary with entries).
   - Proposed: additive optional `entries: Array[Dictionary]` on `set_edges`, applied atomically by
     `CommunityPlannerSession._apply_record`.
   - Fallback used meanwhile: a second `ctx.apply_edit({"kind": "set_entries"})`, so that one
     gesture takes two undos. Blocker: none (correctness beats granularity here).
3. **`WorldSnapshot.road_edges` rows have no node ids.** DESIGN §2.1's "join an external node"
   preview cannot be produced from `{segment_id, a, b, side, half_width, sidewalk_width}`.
   - Requested by: lane P (CP3.1). Callers: `EntrySuggest.link_preview`.
   - Proposed: additive `a_node_id` / `b_node_id` on the CR-010 rows (lane R / `WorldSnapshot`).
   - Fallback used meanwhile: `link_preview` reads those keys when present and otherwise reports a
     T (`kind = &"segment"`). Gate 2 accepts a segment link. Blocker: advisory only.

## Known gaps / prioritized follow-ups

1. **CP2.1's `test_inactive_session_consumes_no_pointer_events` is now red because this module
   exists** (2 of the 3 full-suite failures). The test calls `session.setup()` — which loads the six
   real modules — and then registers a `FakeModule`; `_activate_module_for()` picks the first
   matching module, which is now `AreaEditModule`. Fix in `tests/test_cp21_session.gd`:
   `session.clear_modules()` after `setup()` before registering the fake (or register it before
   `setup()`). Owner: CP2.1 / integrator; outside this grant.
2. **CP3.5 breaks `test_cp01_baseline::test_p_is_not_bound_to_anything_else`** — `KEY_P` appears in
   `ui/community/dev/cp35_probe_body.gd`. Owner: CP3.5 / lane H. (Not this grant.)
3. **Project-wide `check.sh` is red on `systems/community/pipeline/PlanEvaluator.gd:474`** ("variable
   type inferred from a Variant value"), confirmed on one retry; that file belongs to the
   CP2.2/CP5.2 lane and was being edited during this run. My six files parse (individual runs, exit 0).
4. **Keyboard events do not reach modules yet.** `CommunityRoot.handle_input()` forwards only mouse
   events to `ToolService`, so `Backspace`/`Del` arrive only if a caller forwards `InputEventKey`.
   The modules accept them in `handle_pointer` and the tests drive them; the forwarding belongs to
   the interaction/session owner.
5. **Visual/windowed draw check** — see above; needs the HUD overlay (CP3.5) and the HUD host mount
   (CP2.1 follow-up P1).
6. **A vertex drag does not re-clamp a neighbouring arc.** A legal bulge can become illegal after a
   vertex move; `_invalid_reason` checks simplicity/bounds only, and CP4.1's Gate 1 is the authority.
   Suggest a CP4.1 "re-clamp every arc after a boundary change" pass.
7. **Zone selection is edge-local:** clicking inside an existing zone selects it (`_edit_key`), so a
   new zone cannot be *started* inside another one — which would overlap and be refused anyway. The
   class comment records this as intended.
8. **HUD-held keys after a split:** a `selection.key` string such as `edge_3` goes stale when a split
   re-indexes the boundary; modules re-emit a fresh key on every hover, so only a HUD that caches the
   key between hovers is affected.

## Interface handoffs (exact names and signatures for later prompts)

```gdscript
# systems/community/editing/PolygonDrawController.gd
class_name PolygonDrawController extends RefCounted
const CLOSE_RADIUS_M := 2.0; const MIN_POINT_SPACING_M := 0.5; const DOUBLE_CLICK_MSEC := 350
const ANGLE_STEP_DEG := 45.0; const VERTEX_RADIUS_M := 1.5; const HANDLE_RADIUS_M := 1.5
const EDGE_RADIUS_M := 1.0; const CENTRE_RADIUS_M := 2.5; const ARC_DETENT_RELEASE_M := 0.5
var points: PackedVector2Array; var cursor: Vector2; var snap_disabled: bool
var angle_locked: bool; var last_reason: String; var hover: Dictionary
func reset() -> void
func is_drawing() -> bool
func point_count() -> int
func rubber_band() -> PackedVector2Array
func recently_closed() -> bool
func remove_last() -> bool
func handle_pointer(event: InputEvent, ground_point: Vector2, context: Dictionary = {}) -> Dictionary
	# {consumed, action: &"add"|&"close"|&"backspace"|&"hover"|&"refuse"|&"none", reason, points}
static func edges_from_points(source: PackedVector2Array) -> Array
static func rows(edges: Array) -> Array[Dictionary]
static func copy_edges(edges: Array) -> Array
static func nearest_vertex(edges: Array, point: Vector2, radius: float) -> Dictionary
static func nearest_handle(edges: Array, point: Vector2, radius: float) -> Dictionary
static func nearest_edge(edges: Array, point: Vector2, radius: float) -> Dictionary
static func nearest_centre(edges: Array, point: Vector2, radius: float) -> Dictionary
static func move_vertex(edges: Array, index: int, point: Vector2) -> Array
static func translate(edges: Array, delta: Vector2) -> Array
static func drag_arc(edges: Array, index: int, cursor: Vector2, context: Dictionary,
		previous_h: float) -> Dictionary   # {edges, curve_t, h, limited, reason, detent}

# systems/community/editing/EntrySuggest.gd
class_name EntrySuggest extends RefCounted
const ROAD_RANGE_M := 30.0; const PATH_RANGE_M := 15.0; const SPACING_M := 40.0; const NODE_SNAP_M := 6.0
static func suggest(edges: Array, context: Dictionary) -> Array[Dictionary]
	# {mode, edge_index, t, point, distance, external_kind, external_id}
static func nearest_road_point(edges: Array, row: Dictionary) -> Dictionary
static func link_preview(point: Vector2, context: Dictionary) -> Dictionary
	# {kind: &"", &"node", &"segment", id, point, distance, label}

# modules
AreaEditModule  : get_module_id() &"area_edit",  get_step() &"area",  controller: PolygonDrawController,
                  get_selection(), get_last_refusal()
AccessEditModule: get_module_id() &"access_edit", get_step() &"access", get_suggestions(),
                  option &"entry_mode" (road|bike|walk)
ZoneShapeModule : get_module_id() &"zone_edit",  get_step() &"zones",  option &"zone_category"
```

`get_hover()` in every module returns `{key, kind, handle, cursor_hint, guides: Array}` (additive
`point`/`snap`/`pointer` where useful). Hover handles used by the overlay: `draw`,
`drag_vertex`, `drag_arc`, `insert_vertex`, `move_area`, `accept`, `add_entry`, `drag_entry`,
`select_zone`.
