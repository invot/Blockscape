# CP5.2 — Snapping guides, dimensions, magnetism and motion

Lane: P (feel). No git mutations. All writes inside the grant
(`systems/community/preview/**`, `systems/community/editing/**`, `tests/test_cp52_feel.gd`)
plus the wave-5 report/evidence paths. `systems/community/editing/**` was not modified.

## 1. Files

| File | State | What it does |
|---|---|---|
| `systems/community/preview/AlignmentGuides.gd` (+`.uid`) | new | Pure plan-space kernel: reference segments from the evaluator result (boundary, street, lot lines), parallel / perpendicular / equal-spacing guides, 1.5 m magnetism, Shift suspend, guide lines **clipped to the plan bounds**, dimension text, per-handle cursor |
| `systems/community/preview/GuideMesh.gd` (+`.uid`) | new | Dashed guide lines (0.6/0.4 m) sampled every 2 m against `height_at` and lifted 0.14 m; `naive_sag_m()` measures what a two-point chord would have buried |
| `systems/community/preview/DimensionLabels.gd` (+`.uid`) | new | Pooled `Label3D`: exactly 64 nodes, billboard, `pixel_size` scaled by camera distance (~34 screen px at any zoom) |
| `systems/community/preview/PlanMotion.gd` (+`.uid`) | new | Grow-from-frontage / fade state machine, `DURATION_S = 0.15`, reduced-motion source (optional `&"settings"` service, then `ProjectSettings`) |
| `systems/community/preview/PlanOverlay.gd` | edited | `GuideLines` node (own reused `ArrayMesh`), `DimensionLabels`, `PlanMotion` mesh, refusal nudge, `set_drag()`, `snap_point()`, `set_reduced_motion()`, stale-revision guard. The seven plan layers and their geometry are untouched |
| `systems/community/preview/OverlayLayers.gd` | edited | Additive `motion_lots()` only (the CP2.2 layers are unchanged) |
| `systems/community/preview/dev/cp52_feel_probe.gd` / `_body.gd` (+`.uid`) | new | Windowed evidence probe (real `Main`, real terrain, real `PlanOverlay`) |
| `systems/community/preview/dev/cp52_diag_probe.gd` / `_body.gd`, `cp52_measure_probe.gd` (+`.uid`) | new | Diagnostics used for the footprint finding in §5 |
| `tests/test_cp52_feel.gd` (+`.uid`) | new | 82 assertions, 0 failures |

## 2. Commands and real results

| Command | Result |
|---|---|
| `bash scripts/check.sh` | **exit 0** — `check: 494 scripts, 0 parse failures` |
| `bash scripts/test.sh cp52_feel` | **exit 0** — `tests: 82 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | **exit 0** — 151 assertions, 0 failures (plan layers unchanged) |
| `bash scripts/test.sh cp36_integration` | **exit 0** — 103 assertions, 0 failures (overlay mounting) |
| `bash scripts/test.sh architecture` | **exit 0** — 853 assertions, 0 failures |
| `bash scripts/test.sh` (full, retried) | **exit 1** — `47,379 assertions, 9 failures`, **all** in `tests/test_cp55_invariants.gd` (CP5.5's own new fuzz/invariant suite: coverage/overlap/junction/access/garage counts, alley commit). None of the failing files are in this task's grant. Earlier in the session the same suite also reported `test_cp22_preview::test_reuse_unchanged_stages` while CP5.3 was mid-edit; that cleared on retry and is not outstanding. |
| windowed probe | **PROBE PASS**, 6 shots (numbers in §4) |

Per the wave reminder the full suite was not re-launched after its 10-minute fuzz suite landed;
the integrator owns that gate.

## 3. Interfaces created (handoff)

```gdscript
# AlignmentGuides (RefCounted, pure)
static func context(result: Dictionary) -> Dictionary            # {segments, bounds}
static func build(drag: Dictionary, reference: Dictionary, options: Dictionary = {}) -> Dictionary
    # -> {point: Vector2, snapped: bool, guides: Array, suspend: bool}
    # guide: {kind: &"parallel"|&"perpendicular"|&"equal_spacing", a, b, target_key, distance_m}
static func dimension_items(result: Dictionary, hover: Dictionary) -> Array[Dictionary]  # [{text, point}]
static func cursor_for(hover: Dictionary) -> StringName           # &"grab"|&"insert"|&"curve"|&"refuse"
static func clip_line(a: Vector2, b: Vector2, rect: Rect2) -> Array
const SNAP_M := 1.5

# GuideMesh
static func build(guides: Array, height_at: Callable) -> Dictionary  # {vertices, colors}, PRIMITIVE_LINES
static func naive_sag_m(a: Vector2, b: Vector2, height_at: Callable, samples: int = 32) -> float

# DimensionLabels (Node3D)
func ensure_pool(); func set_items(items: Array); func update_view(camera: Camera3D)
func clear(); func get_pool_size() -> int; func get_active_texts() -> PackedStringArray
const POOL_SIZE := 64
static func scaled_pixel_size(distance: float) -> float

# PlanMotion (RefCounted)
func begin(previous: Dictionary, current: Dictionary); func advance(delta: float) -> bool
func set_reduced_motion(on: bool); func is_reduced_motion() -> bool
func get_progress(key) -> float; func grow_scale(key) -> Vector2; func fade_alpha(key) -> float
func get_grown_keys() -> Array[StringName]; func get_removed_keys() -> Array[StringName]
func origin_of(key) -> Vector2
const DURATION_S := 0.15

# PlanOverlay (all additive)
func set_drag(session_snapshot: Dictionary) -> void
func snap_point(point: Vector2, suspend: bool = false) -> Dictionary   # magnetic point for a module drag
func set_reduced_motion(on: bool); func is_reducing_motion() -> bool
func nudge(direction: Vector2); func get_nudge_offset() -> Vector2; func is_nudging() -> bool
func tick(delta: float)                                                 # headless advance
func get_guides() -> Array; func get_guide_layer() -> MeshInstance3D
func get_guide_vertex_count() -> int; func get_guide_footprint() -> Rect2
func get_label_pool() -> DimensionLabels; func get_motion() -> PlanMotion
```

`CommunityRoot` needs no edit: it already calls `set_result(result, session.get_planner_snapshot())`
and the overlay now consumes the snapshot's `hover` for guides and labels.

## 4. Visual evidence (real window, 1600×900, real terrain via `TerrainService`)

Probe: `systems/community/preview/dev/cp52_feel_probe.gd` — mid plan, 120 lots, two streets.

| Evidence | Number |
|---|---|
| `CP5.2.guides.png` | lot line drag: 2 width labels `["16.0 m","16.0 m"]`, vertical dashed guide; guide pixels changed **194** samples with the layer hidden/visible diff |
| guide footprint | `0.4 × 168.0 m` inside the `240 × 160 m` plan (clipped to bounds + 4 m) |
| `CP5.2.street.png` | street node drag label `228.0 m · 0°` |
| `CP5.2.area.png` | arc-handle drag label `160.0 m · R 404 m` plus the module's stem guide |
| `CP5.2.grow.png` / `CP5.2.grown.png` | 10 reshaped + 3 removed lots; grow window state closed at **0.150 s**, settled on screen in 327 ms of real frames |
| `CP5.2.nudge.png` | refusal nudge peak **0.17 m**, returns to exactly `(0,0)` |
| terrain occlusion | on the real terrain a straight 240 m chord would sink **0.45 m**; built guide clearance **min 0.220 m, buried 0** |
| drag cost | **1274 µs** average per `set_drag` over 300 frames; object count **4611 → 4611** |

## 5. Finding: the wave-3 "3× boundary guide" is not the plan overlay

`agent-runs/community-planner/wave-3/INTEGRATION.report.md` note 1 attributes a blue boundary
drawn ~3× the plan's footprint to the area guide. Measured in this checkout:

- `PlanOverlay` layers are exactly the plan's geometry: boundary/lots/guides world AABB
  `(0,0)..(100,100)`, overlay transform identity, `(0,0)`→`(800,447)` and `(100,100)`→`(1002,620)`
  on screen (`cp52_diag_probe`, `cp52_measure_probe`).
- The large blue trapezoid **survives `overlay.visible = false`** —
  `agent-runs/community-planner/wave-5/CP5.2.diag.hidden.png` shows it unchanged.
  It is lane Z's world overlay (`systems/zoning/CommunityOverlay.gd`), not lane P.

So no plan-overlay regression needed fixing; the CP5.2 work was to make the **new** guides
provably on-plan (footprint assertion + clipping) and unoccluded (terrain sampling), which the
numbers above do. Worth handing to the Z/HUD owner as its own issue.

## 6. Contract requests

**None.** Everything is additive inside lane P; no frozen signature was renamed, re-signed or
removed. `PlanOverlay` gained methods; `OverlayLayers` gained `motion_lots()`.

## 7. Remaining work (prioritised)

1. **Magnetism on the actual gesture.** `AlignmentGuides.build()` and `PlanOverlay.snap_point()`
   exist and are tested, but `StreetEditModule` / `LotEditModule` still drag the raw pointer.
   Wire their drag points through `snap_point(point, shift)` (Shift is already available on the
   press/motion events) and add a Shift test to those suites; expect their position assertions to
   need the snapped coordinates. This is the one functional gap against the prompt.
2. **Refusal nudge trigger.** `PlanOverlay.nudge()` is implemented and tested but nothing calls
   it: the module's `_last_refusal` / `hover.refused` path should call it when a gesture is
   refused. One call site in the session or module base.
3. **Cursor hints are published, not applied.** `AlignmentGuides.cursor_for()` returns
   grab/insert/curve/refuse; applying an OS cursor is lane I/H work (needs a contract handoff).
4. **Fade rendering.** `PlanMotion.fade_alpha()` is state-tested; the overlay draws the grow-in
   only. Removed lots pop at the end of the window instead of fading. Needs per-lot vertex alpha
   in `OverlayLayers.motion_lots()`.
5. **Integrated planner windowed pass.** The probe drives the real overlay directly because a
   parallel task owned `pipeline/` during this run. The integrator's windowed check should repeat
   this over the real session: `P`, draw an area, drag a street node and a lot line, watch guides
   and labels, then commit/undo.
6. Equal-spacing guides currently consider lot/boundary line pairs only; street-to-street
   spacing is the natural next case.
