# BC3.1 / BC3.3 — generated exteriors from the camera side

- Review date: 2026-12-10
- Checkout: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Engine: `4.8.beta3.official.c51ff06e8`, resolved through `scripts/godot.sh`
- Scope: completed BC3.1 (roofs) and BC3.3 (exterior details) modules — prompt, code, tests, reports.
  Code and the existing wave-3 reports were read-only.
- **Verdict: FAIL — 4 confirmed defects and 1 contract trap.** Details below are reproducible.

## 0. Summary

The roof module is mostly sound. All ten profiles build on the default rectangle, the orthogonal
concave L splits exactly, extreme handles do not create bad triangles, and `RoofSurfaceSet` is
winding-correct. The details module solves, prices and persists correctly, but it meshes through the
shared `MeshSurfaceSet`, which stores every face with inverted winding **in this checkout**, so all
BC3.3 geometry renders inside-out. A courtyard-wall pick silently moves the detail to the far outer
wall. Two roof outline cases also fail: a non-orthogonal concave outline becomes one bounding
rectangle, and a dome on an asymmetric convex outline leaves a 2.27 m open band at the eave.

The focused suites pass because none of them asserts face orientation on a detail mesh, feeds a
`courtyard_loops` story row, or uses a non-orthogonal concave / asymmetric convex outline.

## 1. Commands and real results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 303 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc31_roofs` | `test_bc31_roofs.gd 398 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh bc33_details` | `test_bc33_details.gd 506 assertions, 0 failures` · `test.sh: OK` | 0 |
| windowed details fixture (below) | `3 frames at 60 FPS`, `1200×700`, `Done recording movie` | 0 |
| headless probe (throwaway) | 21 roof cases, coverage sampling, winding probes, 7 detail cases | 0 |

The windowed run used the engine resolver:

```bash
"$(bash scripts/godot.sh)" --path . --resolution 1200x700 \
  --write-movie shots/bc33_review/preview.png --quit-after 3 \
  res://systems/building_editor/features/details/details_preview.tscn
```

Full suite, architecture suite and an integrated Studio run were **not** run (see §12).

## 2. D1 — every BC3.3 detail mesh is inside-out (high)

**Files**

- `systems/building_editor/features/details/details_mesh.gd:21` — `var surfaces := MeshSurfaceSet.new()`
- `details_mesh.gd:84` — top cap added with `Vector3.UP`; `:88` — bottom cap with `Vector3.DOWN`
- `systems/building_editor/MeshSurfaceSet.gd:25` (`add_quad`) and `:39` (`add_triangle`) — flips when
  `cross.dot(normal) < 0.0`
- `systems/building_editor/features/roofs/RoofSurfaceSet.gd:30` and `:44` — flips when
  `cross.dot(normal) > 0.0` (the correct form for this engine)
- `core/Geom2D.gd:25` — Godot's front face is the **negated** right-hand cross (CR-009)

**Proof (pinned build, this checkout)**

| Accumulator | Passed normal | Stored right-hand cross | `Geom2D.faces_up()` |
|---|---|---|---|
| `MeshSurfaceSet` | `UP` | `(0, 1, 0)` | **false** |
| `RoofSurfaceSet` | `UP` | `(0, -1, 0)` | **true** |
| `PlaneMesh` (engine control) | — | — | true |

A porch built through `ExteriorDetails.build_mesh()` has a top plane at y = 3.10 m with **0 of 16**
top triangles facing up. The authored `BC3.3.preview.png` and a fresh frame from this checkout both
show the symptom: the awning canopy and the porch / balcony / loggia / bridge deck tops render black
because the top faces are culled and the unlit underside is visible. The houses are solid, so the
scene reads as "black slabs", not as an obvious inversion.

**Repro**

```gdscript
var s := MeshSurfaceSet.new()
s.add_triangle(Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.UP, &"roof")
var m: ArrayMesh = s.commit({})
var a := m.surface_get_arrays(0)
var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
var i: PackedInt32Array = a[Mesh.ARRAY_INDEX]
print(Geom2D.faces_up(v[i[0]], v[i[1]], v[i[2]]))   # false
```

Same fixture with `RoofSurfaceSet` prints `true`.

**Impact.** Every detail family (porch, deck, balcony, loggia, rail, column, stair, ramp, awning,
bridge) is affected. With `BuildingMaterials`' default back-face culling the outer surfaces are
invisible; the mesh shows its inside. This also breaks shadows and any later collision extraction.

**Fix.** The integrator should flip `MeshSurfaceSet` to `> 0.0` (one comparison in each function) and
add a `faces_up()` test. This is exactly the change BC3.1 §6 proposed, and it is verified above. After
that, `DetailsMesh` needs no code change and `RoofSurfaceSet` can be retired. Until then, BC4.2 must
not merge details or roofs into `MeshSurfaceSet`. If a details-only workaround is needed now, build a
local winding-correct accumulator in `details/`; do not invert the normals at the call sites.

**Test gap.** `tests/test_bc33_details.gd:534` only checks finite vertices and non-degenerate
triangles; it never checks orientation.

## 3. D2 — a courtyard-wall pick silently relocates to the outer wall (high)

**Files**

- `systems/building_editor/features/details/details_solver.gd:533` — `_edge_candidates()` reads
  `exterior_loops`, `blocks` and `components`, but never `courtyard_loops`
- `details_solver.gd:539` — every loop is re-oriented with `Geom2D.to_ccw()`
- `details_solver.gd:578` — `_nearest_edge()` has no distance limit and always returns an edge
- `systems/building_editor/features/details/exterior_details.gd:170` — `context_from_stories()`
  copies the story rows unchanged, so `courtyard_loops` is present in the context
- `systems/building_editor/ExteriorAssembly.gd:348` — story views publish `courtyard_loops`
- `systems/building_editor/ExteriorShapeKernel.gd:157`, `:188`, `:196` — a courtyard is a **CW** hole
  loop, kept separate from the CCW exterior loops

**Repro.** Story: 20 × 20 block, courtyard loop `(5,5)-(5,15)-(15,15)-(15,5)` (CW), elevation 0.
Porch placement: kind `slab`, point `(5.0, 10.0)` — exactly on the courtyard's west wall — width 3.0,
depth 1.8, `connection = "none"`.

Observed:

```
anchor kind = slab, point = (0.00, 10.00), normal = (-1, 0), status = "exact"
footprint bounds = x -1.8..0.0, z 8.5..11.5
issues = []
```

The pick was 0 m from a real courtyard wall, and the solver moved it 5 m to the outer west wall and
grew the porch into the street. No fallback issue is raised.

If the same hole loop is merged into `exterior_loops` (the only way to reach the wall today), the
anchor point is right — `(5.00, 10.00)` — but the normal is `(-1, 0)`, i.e. **into the building**,
because `to_ccw()` reverses the hole and its "outward" normal now points at the solid.

**Impact.** Porches, awnings, balconies, rails and columns cannot be placed on a courtyard facade.
Worse, a pick there returns a plausible, usable detail on the wrong wall. `DESIGN.md:21` keeps
courtyards as a first-class building shape, and BC3.2's `facade_runs.gd` already distinguishes
`courtyard` runs.

**Fix.** Read `courtyard_loops` as hole loops. Keep their CW orientation (or negate the normal after
`to_ccw`) so the platform grows **into the courtyard**, away from the solid. Add a fallback issue when
the nearest candidate is farther than a sensible snap distance (e.g. 1.5 m), so a far pick cannot
report `"exact"`.

**Test gap.** The suite's `_story()` fixture has no `courtyard_loops` key; no test covers this.

## 4. D3 — a non-orthogonal concave outline becomes one bounding rectangle (high)

**Files**

- `systems/building_editor/features/roofs/RoofPiecePlanner.gd:472` — `_decompose()` builds a grid of
  rectangles from the outline's own coordinates
- `RoofPiecePlanner.gd:486` — a cell is kept when `Geom2D.point_in_polygon(rect.get_center(), poly)`
  is true; a centre that lies on a diagonal edge counts as inside
- `RoofPiecePlanner.gd:129` — `subdivided = true` is set for any concave outline that takes the decompose path, even when the result is one piece
- `RoofPiecePlanner.gd:137` — pieces are emitted as `_rect_polygon(parts[i])`

**Repro.** Gable on the concave chevron `(0,0), (12,0), (12,6), (8,2), (0,6)` (48 m²):

```
plan: ok=true, concave=true, subdivided=true, piece_count=1
piece roof_piece_0_0: rectangle (0,0)-(12,6), projected_area 72.00 m²
sampled coverage: uncovered 0.00 m², spill 23.90 m²
built costable_area 100.51 m², bad_triangle_count 0
issue: roof_subdivided "split into 1 gable pieces"
```

The roof is a plain 12 × 6 gable over the **bounding box**. It covers the notch, which is the part of
the plan the player deliberately cut out. A comb outline `(0,0),(12,0),(12,6),(9,2),(6,6),(3,2),(0,6)`
gives the same result: 1 piece, 24.00 m² spill.

What still works: the orthogonal L (`(0,0),(10,0),(10,4),(4,4),(4,10),(0,10)`) gives 2 pieces,
64.00 = 64.00 m², 0.00 spill; the open U courtyard (12 × 10, notch 4 × 6 to one side) gives 3 pieces,
96.00 = 96.00 m², 0.00 spill.

**Impact.** A concave footprint that is not axis-aligned gets a solid roof across its void, and the
result is `ok=true`. The advisory even says it was split into one piece.

**Fix.** Only use rectangular decomposition for orthogonal outlines. For a non-orthogonal concave
outline, either (a) block with a readable issue that offers flat or shed (both triangulate the real
polygon as one piece), or (b) clip each grid cell to the polygon before merging. Set
`subdivided` only when `pieces.size() > 1`, and word the advisory from the actual count. Add a
chevron and a comb to `tests/test_bc31_roofs.gd`.

**Test gap.** `tests/test_bc31_roofs.gd:342` only covers the orthogonal L.

## 5. D4 — a dome on an asymmetric convex outline leaves a 2.27 m eave gap (medium)

**Files**

- `systems/building_editor/features/roofs/RoofPieceGeometry.gd:595` — `_build_dome()`
- `RoofPieceGeometry.gd:616` — every ring, including the outer one, gets
  `height = eave + rise * sqrt(1 - (r / max_radius)²)`

**Repro.** Dome on the trapezoid `(0,0), (10,0), (8,5), (2,5)`, pitch 30°, overhang 0.4. The two
short-edge corners are closer to the centroid than the long-edge corners, so their outer-ring height
is not the eave. Measured on the committed roof surface, the shell base above the eave at the four
outline corners is:

```
-0.00, 0.00, 2.27, 2.27   metres
```

That is a 2.27 m open band along the 6 m top edge, with the fascia and gutter still at the eave. The
only issue reported is `roof_dome_elongated` ("a dome reads best on a round footprint"), an aesthetic
advisory. The same trapezoid with a gable reports `roof_open_end`; the dome has no equivalent, so the
hole is silent.

Rectangles and regular polygons are fine (all corners are equidistant, so the outer ring is at the
eave). The failure needs an asymmetric convex outline, which the planner accepts for a dome.

**Fix.** Pin the outer ring (`t = 1`) to the eave and use `share` only for the interior rings, or
refuse an outline whose vertex radii differ by more than a tolerance and offer flat / hip. Add a test
that the lowest shell vertex sits on `base_y + ROOF_LIFT` for a trapezoid.

**Test gap.** `test_dome_has_an_apex` uses a circle only.

## 6. C1 — `ok` does not mean `usable` (contract trap)

- `details_solver.gd:91` says a refusal carries `ok: false`, a blocking issue and **empty geometry**.
- `details_solver.gd:1776` returns `"ok": true` unconditionally; `"usable"` and `"blocking"` carry the
  refusal.
- `_layout_cantilever` adds the deck at `details_solver.gd:785`, raises the blocking
  `impossible_span` at `:808`, then adds the rails at `:846`, so the blocked result still carries
  6 parts and a cost.
- `exterior_details.gd:149` returns `"ok": true` for the whole bucket and adds the blocked
  placement's cents to `cost_cents`.

**Repro.** A 2.4 m balcony is usable; change `depth` to 3.0. Observed:

```
balcony depth 3.0: ok=true usable=false blocking=true parts=6 cost_cents=396060
```

**Risk.** BC4.2 or BC4.1 can gate on `ok`, merge blocked geometry and charge for it. The Studio must
gate on `usable` / `blocking`. Either change `ok` to mean usable, or state the exact rule in the
handoff and add a test. This is a documentation/API defect, not a geometry one.

## 7. Shared `MeshSurfaceSet` vs the local fallback — verified

- On this branch, `MeshSurfaceSet` is inside-out for up-facing and outward-facing triangles
  (`< 0.0` at `MeshSurfaceSet.gd:25,39`). `RoofSurfaceSet` is correct (`> 0.0` at `:30,44`).
- The two are otherwise the same bucket/dedupe/commit code. `RoofSurfaceSet` is now a 100-line
  duplicate that exists only because of the shared sign.
- The BC3.1 prompt names `D:\projects\Blockscape` as its working directory. That copy already has
  the `> 0.0` form in `MeshSurfaceSet`; this branch does not. The report's §6 claim is therefore
  accurate **for this branch**, and the proposed one-line fix has not landed here. Apply it once,
  here, and do not apply it again if the branches are merged.
- The local fallback's header comment ("MeshSurfaceSet flips the other way") is true on this branch.
  After the shared fix, delete `RoofSurfaceSet` and let `append_to()` take a `MeshSurfaceSet`; no
  frozen signature changes.

## 8. Confirmed known gaps (already stated in the reports; not the verdict)

| # | Gap | Measured |
|---|---|---|
| K1 | Unequal-height bridge: the deck is level at the higher anchor and no stair is built | `walk_y = 2.80`, `entry_a = entry_b = (…, 2.8, …)`, near `host_elevation = 0.00`, `level_difference_m = 2.80`, parts = 3 prisms + 2 rails, no stair. The walk surface and `connection_options` do disclose the mismatch. |
| K2 | A stair or ramp samples the ground away from its foot | Slab 1.40, terrain −0.1 m/m, pick at z = 6: 15 steps, run 4.20, `bottom_y = −1.200`, ground at the foot (z = 10.2) = −1.020 → the last tread is **0.180 m below grade**. `details_solver.gd:974` samples at `origin + normal * (3 × pick rise)`, not at the platform centre (the report's wording is also imprecise). |
| K3 | A wall-run anchor's side depends on the drag direction | `details_solver.gd:405` uses only `face`. A run drawn loop-aligned gives normal `(0, 1)` and an outside footprint; the same run reversed gives `(0, -1)` and the footprint **inside** the building (z 4.80..6.00). Components store the raw a→b order (`ExteriorDraft.add_component`), and the BC3.3 handoff list omits `face`. See F2. |
| K4 | Edge snapping has no distance limit | Pick `(4, 20)`, 14 m from an 8 × 6 building → anchor `(4.00, 6.00)`, `status = "exact"`, no issue. Works as documented ("project onto the nearest edge"), but a far pick is indistinguishable from a real one. |
| K5 | No roof hole input | `_outline_of` reads `outline` / `polygon` / `segment` only (`RoofPiecePlanner.gd:411`). A closed courtyard ring cannot be expressed; an open U works exactly. BC4.2 owns "separate courtyards". |

### Landing check (measured, same fixture)

- Flat site (story 2.8, elevation 1.4): 8 steps, 2.24 m run, 0.90 m landing. The pad spans
  z 8.24..9.14 at top 0.020, ground 0.000 — 2 cm proud of the last tread. Correct.
- 10% slope (same pick): 15 steps, 4.20 m run. The pad spans z 10.20..11.10 at top −1.180,
  ground −1.020 (start) .. −1.110 (end) — **buried 0.07–0.16 m**. Same root cause as K2.
- Narrow porch (1.2 m wide, 0.4 m stoop, 8 m clear): the ramp opening consumes the whole front,
  so only the 2 side rails are built. This follows the opening rule; it is not a defect, but the
  Studio must not expect a front rail on a porch narrower than the opening.

## 9. Future Studio / BC4 wiring (separate from the defects)

- **F1 — Studio details tab and tool.** `BuildingStudio.gd:359` still has `&"details": []`; the
  details tab and placement tool are not wired. This is expected for BC3.3's grant.
- **F2 — `face` from the pick side.** The Studio wall tool must set `DetailPlacement.face` from the
  side the pointer picked, or `wall` anchors on reverse-drawn runs will put balconies inside walls.
  Document `face` in the BC3.3 handoff (it is missing from the list in the report). See K3 for the
  measurement.
- **F3 — one accumulator for BC4.2.** Roofs use `RoofSurfaceSet`, details use `MeshSurfaceSet`. After
  the shared fix, both should use `MeshSurfaceSet` and `RoofSurfaceSet` should be deleted. Until then,
  merging the two into one mesh will mix correct and inverted surfaces.
- **F4 — navigation.** `walk_surfaces` are published but no consumer reads them;
  `navigation_available()` is false until `MobilityService` registers. This is the documented state.
- **F5 — roof over a courtyard.** BC4.2 must pass each courtyard as a separate roof piece or add a
  hole loop; BC3.1 cannot represent a ring.

## 10. Windowed fixture inspection

- Available fixtures: `features/details/details_preview.tscn` and `features/roofs/roof_preview.tscn`.
  No roof preview image exists in the tree (`shots/bc31/` is absent); `BC3.3.preview.png` is the only
  committed visual evidence.
- I ran the details fixture windowed (3 frames, 1200×700, exit 0) and viewed the last frame. The
  houses are solid; the rails read as thin dark trim; the awning canopy and every deck top are black.
  That is the D1 symptom: the top faces are culled and the underside is shown.
- I also viewed the authored `agent-runs/building-creator/wave-3/BC3.3.preview.png` (1600×900). It
  shows the same black canopy and black deck tops. The report's "Visual check" describes the layout
  correctly but does not notice the inverted shading.
- The roofs were not inspected windowed. The built roof meshes were checked headlessly instead.
  `tests/test_bc31_roofs.gd:215` passes for every roof-material triangle of the hip and shed (the
  direct check that `RoofSurfaceSet` is correct), and the 1 × 1 gable mesh has 4 up-facing
  triangles in the mixed mesh.

## 11. Test coverage gaps found

| Suite | Missing |
|---|---|
| `test_bc33_details.gd` | no `faces_up()` on a detail mesh (D1); no `courtyard_loops` story row (D2); no assertion that `ok` agrees with `usable` (C1) |
| `test_bc31_roofs.gd` | no non-orthogonal concave outline (D3); no dome on an asymmetric convex outline (D4); no assertion that `subdivided` agrees with the piece count |

The existing assertions are otherwise good: 398 + 506 assertions, exact integer-cent checks,
deterministic anchor tests, persistence round-trips, and the winding test for `RoofSurfaceSet`.

## 12. What I did not run

- `bash scripts/test.sh` (whole suite) and `bash scripts/test.sh architecture`: not needed for this
  review; `check.sh` parsed 303 scripts and both focused suites are green.
- An integrated Studio run: the details tab is not wired (`BuildingStudio.gd:359`), so there is
  nothing to drive yet.
- A windowed roof preview: no committed frame exists, and the mesh winding check is the direct
  evidence. If the integrator wants pixels, run
  `roof_preview.tscn` with `--write-movie` after the shared winding fix.

## 13. Lane discipline

- Code, tests and the existing wave-3 reports were not modified.
- The only writes in this checkout are this report and `BC3.roof-detail.review.done`,
  plus two throwaway probes under `shots/` that were deleted after use. `shots/` is gitignored.
- One throwaway probe was briefly created under `D:/projects/Blockscape/shots/` by a tool-root
  mistake and deleted at once. No tracked file in that checkout changed; `git status` there shows
  only its pre-existing changes. I state it here because the prompt asked to leave it alone.
- No commits and no tags. No implementation subagents were run; the required read-only review
  audit ran once and changed nothing.

## 14. Source index

| Topic | Reference |
|---|---|
| Godot front-face rule | `core/Geom2D.gd:8-25`, `docs/CONTRACT-REQUESTS.md` CR-009 |
| Shared winding bug | `systems/building_editor/MeshSurfaceSet.gd:25,39` |
| Correct local winding | `systems/building_editor/features/roofs/RoofSurfaceSet.gd:30,44` |
| Details mesh entry | `systems/building_editor/features/details/details_mesh.gd:21,84,88` |
| Details edges / walls | `details_solver.gd:405,533,539,578,616` |
| Courtyard publication | `ExteriorAssembly.gd:348`, `ExteriorShapeKernel.gd:157,188,196` |
| Concave decomposition | `RoofPiecePlanner.gd:129,137,472,486` |
| Dome shell | `RoofPieceGeometry.gd:595,616` |
| Stair ground sample | `details_solver.gd:963-975` |
| Bridge level | `details_solver.gd:1139` |
| `ok` vs `usable` | `details_solver.gd:91,1776`, `exterior_details.gd:149` |
| Studio details stub | `BuildingStudio.gd:359` |
| Tests | `tests/test_bc31_roofs.gd:215,342`, `tests/test_bc33_details.gd:316,534` |
