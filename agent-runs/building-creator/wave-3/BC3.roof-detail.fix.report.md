# BC3.1 / BC3.3 — Wave 3 fix pass: roof coverage and courtyard details

- Checkout: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Engine: `4.8.beta3.official.c51ff06e8`, resolved through `scripts/godot.sh`
- Input: `BC3.roof-detail.review.md` (FAIL — D1, D2, D3, D4, C1)
- **Verdict: all five review items fixed, covered by regressions, and the gates are green.**
  Every roof outline is now either honoured exactly or refused with a valid alternative; a
  courtyard attachment stays in the courtyard; detail faces are outward in the detail-owned path;
  `ok` means `usable`. `MeshSurfaceSet` is untouched for the assembly handoff. No commits, no tags.
- Full suite: **32,963 assertions, 0 failures, exit 0**. Architecture: 561 assertions, 0 failures.

## 1. What changed

| Review item | Fix | File |
|---|---|---|
| D3 — a slanted concave outline became its bounding rectangle | A rectilinear check runs before the split, and the split is validated for exact coverage. A slanted concave outline is blocking `roof_outline_not_rectilinear` with `alternatives: [flat, shed]`, `can_subdivide: false`. `subdivided` is set only when the plan really produced more than one piece, and the advisory is worded from the actual count. | `roofs/RoofPiecePlanner.gd:128-144, 488-513` |
| D4 — a dome left a 2.27 m band open at the eave | The outer ring is pinned to the eave line; only interior rings follow the sphere. The submitted outline is unchanged. | `roofs/RoofPieceGeometry.gd:610-625` |
| D2 — a courtyard pick jumped to the outer wall | `_edge_candidates` now reads `courtyard_loops` as CW hole loops. A hole keeps its CW order, so the closed-loop normal `(tangent.y, -tangent.x)` points away from the solid, into the courtyard. A pick farther than `EDGE_SNAP_LIMIT` (1.5 m) is an honest `far_pick` fallback with an advisory, never `exact`. | `details/details_solver.gd:30, 426, 451, 546-590, 671-699` |
| D1 — every detail mesh was inside-out | New `DetailSurfaceSet` is the details-side accumulator. It inherits the roof module's correct rule (`cross.dot(normal) > 0` flips), so a face added with its visible normal is stored facing that way. `DetailsMesh` uses it at every call site. `MeshSurfaceSet` was not edited. | `details/detail_surface_set.gd` (new), `details/details_mesh.gd:1-40` and the private signatures |
| C1 — `ok` was true for a blocked detail | One contract, stated in the header: `ok == usable == no blocking issue`. A blocked result keeps its anchor, issues, material map and offered connection options, but carries no parts, rails, columns, footprint, walk surfaces, quantities or cost. `assemble_bucket` reports `ok: not blocking`. | `details/details_solver.gd:88-94, 1820-1860`, `details/exterior_details.gd:139-160` |

Also:

- `roofs/RoofPreview.gd` shows the dome on the review's trapezoid, so the render exercises D4
  instead of a circle. The unused `_circle()` helper was removed.
- **Block envelopes stay reachable.** The courtyard candidates are appended after the block
  fallback, and that fallback is gated on "the story has no exterior envelope"
  (`envelope == 0`), not on "the candidate list is empty". Before this correction a story that
  publishes blocks *and* a courtyard lost its outer wall (audit finding; measured with a
  20 × 20 block and a 10 × 10 courtyard: a pick at `(0, 10)` was pulled to `(5, 10)` as a
  fallback). Regression: `test_a_block_only_story_keeps_its_outer_wall`.
- `_mark_far_pick` no longer overwrites an earlier cause: a missing named wall keeps its
  `slab_edge` fallback name and its reason, and the distance is appended.

New issue code (additive, no frozen signature): `roof_outline_not_rectilinear`
(`RoofPiecePlanner.ISSUE_NOT_RECTILINEAR`). Record: `{code, severity: blocking, reason,
target, alternatives: [flat, shed], can_subdivide: false}`. The handoff doc should list it next
to `roof_needs_convex`.

Not touched: `MeshSurfaceSet.gd`, `RoofGenerator.gd`, `ExteriorAssembly.gd`,
`ExteriorShapeKernel.gd`, `project.godot`, `core/`, `ui/`, `docs/CONTRACT-REQUESTS.md`, and every
sibling lane's files.

## 2. D3 — exact outline or an explicit block

Measured before (review): gable on the chevron `(0,0),(12,0),(12,6),(8,2),(0,6)` gave
`ok=true`, 1 piece, the 12 × 6 bounding rectangle, 23.90 m² of spill over the notch.

Now:

```
plan(gable, chevron) -> ok=false, blocking=true, pieces=0, subdivided=false,
                        issue roof_outline_not_rectilinear, alternatives [flat, shed]
build(gable, chevron) -> 0 surfaces, 0 triangles
build(flat, chevron)  -> ok, projected_area_m2 = 48.00 (the submitted outline)
build(shed, chevron)  -> ok, projected_area_m2 = 48.00
```

The same holds for the comb `(0,0),(12,0),(12,6),(9,2),(6,6),(3,2),(0,6)` and for gable, hip,
Dutch, mansard and gambrel. The orthogonal L still splits into exactly two rectangles, an open U
into three, and a 1 mm jog still splits exactly — the rectilinear path is unchanged, only its
input is now checked.

Two guards, not one: `_is_rectilinear()` refuses a slanted edge before splitting, and
`_covers_outline()` refuses a split whose cells do not add up to the outline's area or whose
centres fall outside it. That is what makes "one bounding rectangle" impossible to reintroduce.

## 3. D4 — the dome closes on the eave

Measured before (review), dome on the trapezoid `(0,0),(10,0),(8,5),(2,5)` at 30°/0.4 m:
shell base above the eave at the four outline corners `0.00, 0.00, 2.27, 2.27` m.

Now the outer ring is built at `eave_y` for every outline point; interior rings keep the spherical
height. Measured on the committed roof surface: every corner rim vertex is at `0.0199999`
(`base_y + ROOF_LIFT`), 68 triangles, 0 bad. An acute triangle outline also builds (51 triangles,
0 bad).

The regression reads the committed roof surface (built with an explicit material so the roof
bucket is identifiable) and asserts, for each of the four outline corners, that the outermost
shell vertex in that direction sits at the eave. It also asserts the lowest roof vertex is on the
eave and `bad_triangle_count == 0`.

## 4. D2 — courtyards and honest snapping

Story: 20 × 20 block, courtyard `(5,5)-(5,15)-(15,15)-(15,5)` (CW) in `courtyard_loops`, elevation 0.
Porch: width 3.0, depth 1.8, `connection = "none"`.

Before (review): anchor `(0.00, 10.00)`, normal `(-1, 0)`, footprint `x -1.8..0.0`, no issue —
a usable porch on the wrong wall, in the street.

Now: anchor `(5.00, 10.00)`, normal `(1, 0)`, footprint `x 5.0..6.8, z 8.5..11.5`, status
`exact`, no `attachment_fallback` — the platform grows into the courtyard. A pick on the east
courtyard wall at `(15, 10)` gives normal `(-1, 0)` and stays at `x = 15`. A CCW source loop is
reversed by `_cw_loop()` and gives the same anchor and normal (tested; a future edit cannot invert
it silently).

A pick 14 m from the nearest wall is now `status = fallback`, `fallback = far_pick`, with an
advisory `attachment_fallback` and the distance in the reason. It stays usable (advisory, not
blocking), so a loose pick still places something but never claims it hit a wall.

A blocks-only story (no `exterior_loops`) keeps its block rectangle as the outer wall even when a
courtyard is published: pick `(0, 10)` gives `(0.0, 10.0)`, normal `(-1, 0)`, `exact`.

## 5. D1 — detail winding

The review proved `MeshSurfaceSet + Vector3.UP -> Geom2D.faces_up() == false` on this checkout, and
0 of 16 porch top triangles facing up. The details path no longer uses that helper; a probe after
this pass still shows the shared helper is unchanged.

`DetailSurfaceSet extends RoofSurfaceSet` is deliberately a subclass, not a third copy: one
implementation of the winding rule, two names. `DetailsMesh` adds every face with the normal the
player should see, and the accumulator stores it that way.

Regression, on a bare 3 × 1.8 m deck prism built through `ExteriorDetails.build_mesh()`:

- top cap: every triangle at `y = 0.16` faces up (2 of 2);
- underside: every triangle at `y = 0` faces down (2 of 2);
- sides: 8 triangles, each facing away from the deck centre.

And on the full porch: the deck top at `walk_y` has at least two up-facing triangles. Post and
column bottom caps share that height and correctly face down, which is why the test counts
up-facing triangles instead of demanding that all of them face up.

## 6. C1 — `ok`/`usable`

The header promised "a refusal carries `ok: false` … and empty geometry"; `_result` returned
`ok: true` unconditionally. The header and the code now agree.

Balcony 2.4 × 3.0 m on storey 2:

```
ok=false usable=false blocking=true parts=0 rails=0 walk_surfaces=0 footprint=0
cost_cents=0 cost_items=0 quantities={} issues: impossible_span (blocking)
build_mesh(result) -> 0 triangles
assemble_bucket([...]) -> ok=false, usable=false, cost_cents=0
```

The material map is kept: it is not geometry, and the Studio needs it to render the panel and
the refusal.

A usable result still reports `ok=true`, and the bucket still totals the usable placements (the
existing 348,936-cent fixture is unchanged).

## 7. Commands and real results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 305 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc31_roofs` | `test_bc31_roofs.gd 504 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc33_details` | `test_bc33_details.gd 571 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 561 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `tests: 32963 assertions, 0 failures` · `test.sh: OK` | 0 |
| windowed roof preview | `4 frames at 60 FPS`, `1600×900`, `Done recording movie` | 0 |
| windowed details preview | `4 frames at 60 FPS`, `1600×900`, `Done recording movie` | 0 |

Sibling churn seen and left alone: one whole-suite run during this pass could not load
`test_bc32_facade.gd` because `facade_runs.gd` called a missing `_source_direction()`, and a later
run had four save/settings test failures. Both cleared without an edit from me — the facade
function landed, and the save/settings tests pass in isolation and in the final whole run. No file
outside my grant was edited or reverted.

## 8. Visual evidence

Both are isolated preview scenes (no district, no HUD, no save), rendered windowed with the engine
resolver:

```bash
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  --write-movie <tmp>/roof.png --quit-after 4 \
  res://systems/building_editor/features/roofs/roof_preview.tscn
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  --write-movie <tmp>/details.png --quit-after 4 \
  res://systems/building_editor/features/details/details_preview.tscn
```

Frames copied to this folder: `BC3.roof-detail.fix.roofs.png`, `BC3.roof-detail.fix.details.png`.
Temporary frames and the recorded `.wav` were deleted.

- **Roofs** — hip, shed, trapezoid dome, barrel on plinths. The green dome now meets the plinth
  top along the visible long and short edges; no band of plinth or sky shows under the shell.
  That is the D4 symptom gone. A refused chevron has nothing to render; D3 is test evidence only.
- **Details** — porch, balcony, loggia, awning, skybridge. Every deck top and the awning canopy
  read as lit surfaces, not the black slabs in `BC3.3.preview.png`. That is the D1 symptom gone.
  The courtyard case (D2) is not in the preview scene; it is test evidence only.
- **Not checked:** the integrated Studio (roof/details tools are not wired yet, `BuildingStudio.gd`
  still has `"details": []`), and any screen size or interaction.

## 9. Tests added

`tests/test_bc31_roofs.gd` — 27 methods, 504 assertions (was 25 / 398):

| Test | Covers |
|---|---|
| `test_a_slanted_concave_outline_is_refused_not_boxed` | D3: chevron and comb on five profiles refuse with flat/shed and commit nothing; flat and shed keep the exact area |
| `test_dome_shell_meets_the_eave_on_an_asymmetric_outline` | D4: every corner of the trapezoid meets the eave; lowest vertex on the eave; no bad triangle |

`tests/test_bc33_details.gd` — 23 methods, 571 assertions (was 17 / 506):

| Test | Covers |
|---|---|
| `test_detail_mesh_faces_outward` | D1: top up, underside down, sides outward; porch deck top faces up |
| `test_a_courtyard_wall_pick_stays_in_the_courtyard` | D2: west and east courtyard walls, exact, normal into the courtyard, footprint inside |
| `test_a_clockwise_courtyard_loop_is_normalised` | D2: a CCW source hole is reversed, same anchor and normal |
| `test_a_block_only_story_keeps_its_outer_wall` | D2: a courtyard does not hide the block envelope |
| `test_a_far_pick_reports_a_fallback` | D2: 14 m pick is a named `far_pick` fallback, still usable |
| `test_a_blocked_detail_is_not_ok_and_carries_no_geometry` | C1: `ok`/`usable` agree, no geometry, no cost, empty mesh, bucket not ok |

Each test pins a value the review measured on the old code: the chevron/comb returned one
rectangle with `ok=true` and 72.00 m²; the trapezoid dome corner sat 2.27 m above the eave; the
courtyard pick reported `(0, 10)` with no issue; the porch deck had 0 up-facing top triangles; the
blocked balcony returned `ok=true` with 6 parts and 396,060 cents. I did not revert the code and
re-run them; those are the review's numbers, and the new assertions contradict them one by one.
The block-envelope test fails on the first version of this fix (before the audit correction),
which I did measure.

## 10. Known gaps / remaining work

- **`MeshSurfaceSet` is still inside-out** in this checkout. BC4.2 must not merge details or roofs
  into it until the assembly handoff applies the one-comparison fix (`cross.dot(normal) > 0`) and
  adds a `faces_up()` test. Then `DetailSurfaceSet` and `RoofSurfaceSet` can both be retired; no
  frozen signature changes.
- **D2's geometry is planar, not carved.** A courtyard porch now projects into the courtyard, but
  nothing checks that the footprint clears the opposite courtyard wall or the building's own
  steps. A deep porch across a narrow courtyard will overlap the far wall. That needs a footprint
  containment check against the courtyard hole; it is not in this fix.
- **The snap limit is a heuristic.** 1.5 m is a constant, not a tuning key. A context cannot
  override it yet; if the Studio wants a different snap, it needs a parameter or a setting.
- **Roofs still cannot take a hole loop** (known gap K5): a closed courtyard ring is not
  expressible as a roof outline. BC4.2 owns passing each courtyard as a separate piece.
- **No valley trim between split pieces** (unchanged from BC3.1).
- **Studio wiring is still absent** (`BuildingStudio.gd` details tab, roof tool), so the integrated
  windowed check remains the wave gate, not something this pass could run.
- **The preview dome is now the trapezoid**, so a circular dome is covered by
  `test_dome_has_an_apex` only, not by a render.
- **`DetailSurfaceSet` inherits from `RoofSurfaceSet`.** One winding implementation, two names,
  but details now depends on `features/roofs`. The exit plan is in the class header: retire both
  when the shared helper is corrected.

## 11. Lane discipline

- Writes: `systems/building_editor/features/roofs/**` (planner, geometry, preview),
  `systems/building_editor/features/details/**` (`detail_surface_set.gd` new, `details_mesh.gd`,
  `details_solver.gd`, `exterior_details.gd`), `tests/test_bc31_roofs.gd`,
  `tests/test_bc33_details.gd`, this report, `.done`, and the two preview frames.
- No edit outside that grant. `MeshSurfaceSet.gd`, `ExteriorAssembly.gd`,
  `ExteriorShapeKernel.gd`, `BuildingStudio.gd`, `RoofGenerator.gd`, `core/`, `ui/`,
  `project.godot` and `docs/CONTRACT-REQUESTS.md` are untouched.
- Sibling changes present in the checkout were neither reverted nor reformatted.
- No `git add`, no commit, no tag, no push. No implementation subagents.
- `shots/` was not used; render scratch lived in the system temp folder and was deleted.
