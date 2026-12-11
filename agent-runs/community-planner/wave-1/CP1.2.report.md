# CP1.2 — Arc-edge boundary kernel, clamping and snapping: report

- **Outcome:** PASS for this grant. Implementation complete, targeted headless gate green.
- **Tree state:** `main`, shared checkout, no branch/worktree/commit/tag/stash. Nothing edited outside the grant.
- **Model routing:** Tier 1 local (no escalation; the arc maths passed on the first two local iterations).

## Files created (all inside the grant)

| File | What |
|---|---|
| `systems/community/geometry/ArcEdgeMath.gd` (+`.uid`) | `sample_edge`, `apex`, `departure_angles`, `boundary_polygon`, `clamp_bulge`, `param_to_point`, `point_to_param`, `distance_to_edge`, `insert_vertex`, `delete_vertex`, `hit_test`, `validate_boundary`, `snap_bulge`, `right_of_travel`, `snap_point` (forwarder) |
| `systems/community/geometry/BoundarySnap.gd` (+`.uid`) | `snap_point(point, context)`, `constrain_angle(prev, point, step_deg)` |
| `tests/test_cp12_arc_edges.gd` (+`.uid`) | 500 assertions over 13 tests |

Files edited: none. `docs/CONTRACT-REQUESTS.md` untouched (integrator owns it).

## Commands run (real output, run from the repo root)

| # | Command | Result |
|---|---|---|
| 1 | `bash scripts/test.sh cp12_arc_edges` | `test_cp12_arc_edges.gd 500 assertions, 0 failures` — **exit 0** |
| 2 | `bash scripts/check.sh` | **exit 1** — `check: 404 scripts, 8 parse failures`: `generation/PathSynth.gd`, `StreetGraph.gd`, `StreetSynth.gd`, `street_patterns/{Courts,Curving,Grid,Mixed}Pattern.gd`, `tests/test_cp13_street_synth.gd`. All CP1.3 (streets lane) files, still being written in this shared checkout. Retried once, still red, attribution unchanged. |
| 3 | `bash scripts/check.sh res://systems/community/geometry/ArcEdgeMath.gd` | `check: 1 script, 0 parse failures` — **exit 0** |
| 4 | `bash scripts/check.sh res://systems/community/geometry/BoundarySnap.gd` | **exit 0** |
| 5 | `bash scripts/check.sh res://tests/test_cp12_arc_edges.gd` | **exit 0** |
| 6 | `bash scripts/test.sh architecture` | `test_architecture.gd 714 assertions, 0 failures` — **exit 0** |
| 7 | `bash scripts/test.sh` | **exit 1** — `tests: 41481 assertions, 298 failures`, every one in `test_cp13_street_synth.gd` (CP1.3, in flight). `test_cp12_arc_edges.gd 500 assertions, 0 failures`, `test_cp11_plan_data.gd 340/0`, `test_cp15_hud.gd 253/0`. |
| 8 | `bash scripts/test.sh` (earlier, first attempt) | **exit 1** — `tests: 39986 assertions, 34 failures`, all in `test_cp14_lot_tiling.gd` (CP1.4). `test_cp12_arc_edges.gd` green in that run too. |

Parallel-wave gate: two attempts, 40 minutes apart, both red on *other* tasks' half-written files (CP1.4 then
CP1.3). No failure in either run names a CP1.2 file. The integrator's gate is the authority once the wave settles.

**Visual check: NOT APPLICABLE.** Headless maths only, no scene, no rendering; the prompt says no windowed check
applies to this task.

## Algorithms as built (DESIGN §5.1–§5.3)

- **Sampling.** `curve_t == 0.5` is the one circle through start, apex and end; any other `curve_t` is the bi-arc
  whose half-circles come from `C = P + n*r`, `r = |Q-P|^2/(2*(Q-P)·n)`. Sampling is by equal angle (equal arc
  length on a circle), ≥ 8 samples on a curved edge, ≤ `max_step` apart, start included / end excluded. Measured:
  every symmetric sample equidistant from the centre to < 1e-4, apex included to < 1e-6, bi-arc apex tangent
  mismatch < 0.5°, spacing uniform within 5 %, `theta = 2*atan(2|h|/L)` to < 1e-4 rad.
- **Apex and outward.** `apex()` takes the caller's `outward_normal`; `sample_edge` uses
  `right_of_travel(d) = (d.y, -d.x)`, which is outward for a CCW edge by `Geom2D.signed_area` (not by a centroid
  test). `boundary_polygon` detects the edges' winding and re-wraps CW input (reverse order, `curve_t -> 1-t`,
  `bulge_h` unchanged, because positive bulge means outward in the caller's frame), then `Geom2D.to_ccw`.
- **Clamping.** Side-aware analytic limit per DESIGN §5.2 (inward `alpha - neighbour`, outward `360 - alpha -
  neighbour`, both minus 5°, always ≤ 90°) inverted to `|h| <= a*tan(theta/2)` with `a = L*t` / `L*(1-t)`; then
  simplicity (on a 2 m resample), world bounds and overlap bisection, max 12 halvings. The spec's
  `min(pi/2, alpha)` rule is **not** used. Measured: inward at a 60° corner is cut to the 55° room, outward at 60°
  keeps an 8 m request; a curved inward neighbour (θ=61.9°) drops a 90° corner's room from 85° to 23.1°;
  200 seeded random pentagons × 5 random requests stay simple and CCW.
- **Params.** `t` is the arc-length fraction of the edge's sampled polyline (0.1 m step, so a split point is
  within ~0.2 mm of the true arc). Round-trip `param_to_point` → `point_to_param` recovers edge index exactly and
  `t` within 0.02 for probes on straight and curved edges.
- **insert_vertex.** Circular half → symmetric refit on the *same* circle (measured deviation < 0.001 m). A half
  that spans a bi-arc's apex is refit as a symmetric arc through that half's midpoint (DESIGN §5.1 wording):
  0.033 m at `curve_t 0.4, h 2, L 20`; 0.23 m at `curve_t 0.25, h 2`. `delete_vertex` merges the previous edge
  into a straight edge to the removed edge's end; a triangle is never reduced below three edges.
- **Validation.** `{code, severity, reason, target_key}` issues for `not_simple`, `area_too_small` (< 2,500 m²),
  `out_of_bounds`, `overlap`; shared edges/vertices within 0.05 m are allowed, two identical areas are not.
- **Snapping.** vertex 1.5 m > edge 1.0 m > road ROW 1.0 m > grid; `disabled` returns the raw point with
  `kind: &"none"`.

## Interface handoffs (names and signatures later prompts code against)

```gdscript
# systems/community/geometry/ArcEdgeMath.gd  — class_name ArcEdgeMath, RefCounted, all static
ArcEdgeMath.sample_edge(start: Vector2, end: Vector2, curve_t: float, bulge_h: float, max_step: float = 1.0) -> PackedVector2Array
ArcEdgeMath.apex(start: Vector2, end: Vector2, curve_t: float, bulge_h: float, outward_normal: Vector2) -> Vector2
ArcEdgeMath.departure_angles(start: Vector2, end: Vector2, curve_t: float, bulge_h: float) -> Vector2   # radians, unsigned
ArcEdgeMath.boundary_polygon(edges: Array) -> PackedVector2Array                                          # always CCW
ArcEdgeMath.clamp_bulge(edges: Array, index: int, requested_h: float, context: Dictionary) -> Dictionary  # {h, limited, reason}
ArcEdgeMath.param_to_point(edges: Array, edge_index: int, t: float) -> Vector2
ArcEdgeMath.point_to_param(edges: Array, point: Vector2) -> Dictionary   # {edge_index, t, distance, point}
ArcEdgeMath.distance_to_edge(edges: Array, point: Vector2) -> Dictionary # contract §14 name; = point_to_param
ArcEdgeMath.insert_vertex(edges: Array, index: int, t: float) -> Array
ArcEdgeMath.delete_vertex(edges: Array, index: int) -> Array
ArcEdgeMath.hit_test(edges: Array, point: Vector2, radius: float) -> Dictionary  # {kind, index, t}; vertex > arc_handle > edge
ArcEdgeMath.validate_boundary(edges: Array, context: Dictionary) -> Array[Dictionary]
ArcEdgeMath.snap_bulge(bulge_h: float) -> float
ArcEdgeMath.right_of_travel(start: Vector2, end: Vector2) -> Vector2
ArcEdgeMath.snap_point(point: Vector2, context: Dictionary) -> Dictionary  # forwarder to BoundarySnap

# systems/community/geometry/BoundarySnap.gd — class_name BoundarySnap
BoundarySnap.snap_point(point: Vector2, context: Dictionary) -> Dictionary  # {point, kind, target_key, guide}
BoundarySnap.constrain_angle(previous: Vector2, point: Vector2, step_deg: float) -> Vector2
```

Edge dict: `{start: Vector2, end: Vector2, curve_t: float, bulge_h: float}` — plain values, no Resource, so
workers and tests can call the kernel directly. `clamp_bulge` context: `{world_rect: Rect2, others:
Array[PackedVector2Array]}`; every key is optional and a missing key means "no constraint". Snapping context:
`{vertices: [{point, key}], edges: [{points: PackedVector2Array, key}], road_edges: [<RoadService.query_edges_in_rect
row>], grid_step: float, disabled: bool}`. Road rows are used as-is: `a`/`b` are already the curb polyline, i.e. the
centreline offset by `half_width`, so no second offset is applied (adding it would snap into the carriageway).

## Contract requests

**None.** Every frozen name in §10/§14 exists with the frozen shape; `snap_point` is reachable as both
`ArcEdgeMath.snap_point` and `BoundarySnap.snap_point`. Additions are new functions in new files only, so no
`docs/CONTRACT-REQUESTS.md` entry is needed. CP2.1/CP3.1 should read `BoundarySnap` by class name (new, additive).

## Known gaps (honest)

1. **Sharp bi-arc split is approximate.** A bi-arc split away from its apex cannot stay two circular arcs exactly;
   measured worst case 0.48 m at `curve_t 0.15, h 1.5, L 20`, 0.23 m at `curve_t 0.25`. Gentle bi-arcs and every
   symmetric arc are inside 0.05 m (0.033 m and < 0.001 m respectively). The test guards the sharp case at 0.3 m.
2. **Validity sampling is coarse by design** (`VALIDATE_STEP = 2.0`): a sub-2 m fold that the analytic limit does
   not already forbid could slip through `_candidate_passes`. Lowering it costs O(n²) `is_simple`.
3. **`validate_boundary` does not emit DESIGN §9's advisory "very thin area" (inradius < `lot_depth`)**: the
   prompt listed four issues, so the advisory is left to CP4.1's gate work.
4. **`_polygons_overlap` is O(n·m) per other polygon** and sets `others` resampling aside; fine for a handful of
   neighbours, wrong tool for hundreds. CP4.1/CP5.3 should reuse a spatial index if it needs bulk checks.
5. **No windowed evidence** — by design for a headless kernel; the HUD cannot show anything until CP1.5/CP2.1.
6. The full-suite and `check.sh` gates were red during this run **only** on CP1.3 (`street_patterns`, `StreetGraph`,
   `StreetSynth`, `test_cp13_street_synth`) and earlier on CP1.4 (`test_cp14_lot_tiling`). Nothing here may be
   treated as a project pass until the integrator re-runs them.

## Follow-ups, prioritized

1. **CP3.1 (area editing): split curved edges at the apex** (or split twice, once per circle) when the player adds a
   vertex, and use the < 0.05 m path for symmetric arcs; that removes gap 1 from the player's view. Track it in the
   CP3.1 report if the UI ever allows a vertex drop on a sharp bi-arc.
2. **CP2.1 (session): store edges as plain dictionaries built from `data/community/CommunityEdge`** and never
   convert per pointer move; `point_to_param` samples at 0.1 m, which is fine for hover but should be cached for a
   drag if a profile shows it.
3. **CP4.1 (validation gates): map `validate_boundary()` codes onto Gate 1 and add the thin-area advisory**, so the
   gate table comes from one place. `MIN_AREA` and `SHARED_TOLERANCE` are exported constants to read, not copy.
4. **Integrator:** re-run `scripts/check.sh`, `scripts/test.sh`, `scripts/test.sh architecture` once CP1.3/CP1.4 stop
   writing; then this kernel's 500 assertions ride the wave gate.
