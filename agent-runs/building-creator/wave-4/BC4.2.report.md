## BC4.2 — Resolve feature meshes and quote construction (lane B)

**Verdict: PASS for the lane.** `ExteriorAssembly.assemble()` now resolves the six feature groups, prices
them in integer cents, writes the resolved total into the blueprint, and `BuildingShellBuilder` reproduces the
same building mesh from the saved blueprint. The 109-assertion acceptance suite and every W3/facade/roof/detail/
site/massing/Studio/architecture gate pass. The full suite has exactly two failures, both in the out-of-grant
`tests/test_building_math.gd` helper `_downward_triangles`, which still counts the pre-CR-055 winding. The
one-line integrator patch is in §8.

- **Files created (inside the write grant):**
  - `tests/test_bc42_assembly.gd` — 7 methods, 109 assertions, courtyard/roof/opening/detail/site fixture
  - `tests/test_bc42_assembly.gd.uid`
  - `agent-runs/building-creator/wave-4/BC4.2.report.md`, `BC4.2.done`
- **Files edited (all inside the write grant):**
  - `systems/building_editor/ExteriorAssembly.gd` — feature resolution, groups, costs, authoring handoff
  - `systems/building_editor/BuildingShellBuilder.gd` — authored features and courtyard slabs on reload
  - `systems/building_editor/BuildingMaterials.gd` — named feature slots resolve to the palette
  - `systems/building_editor/MeshSurfaceSet.gd` — CR-055 winding, per-corner normals, group counters
  - `data/BuildingCosts.gd` — `shell_cost()` / `feature_cost()`; `calculate()` remains the one price
- **Not edited:** `WallMeshBuilder.gd`, `RoofGenerator.gd`, `data/BuildingBlueprint.gd`, every `features/**`
  module, `ui/**`, `systems/zoning/**`, `docs/CONTRACT-REQUESTS.md`, and the uncommitted BC4.4 files.

### 1. Interface handoffs

`ExteriorAssembly.assemble(draft, selection = {})` keeps its frozen signature and every old result key. It adds:

```gdscript
"features": {version, roofs, facade, details, site, massing}
"groups": {
    "version": 1, "units": "metres", "origin": Vector2,
    "items": [{id, kind, mesh: ArrayMesh, surface_count, triangle_count,
               material_ids: Array[StringName], empty: bool}],
    "mesh": ArrayMesh,   # merged fallback, the same six groups
}
"mesh": ArrayMesh,
"signature": int,        # over authoring + features + group counts/materials + cents
```

Group ids are stable and ordered: `shell`, `roofs`, `facade`, `details`, `site`, `massing`. Every group is
uninstanced, so BC5.4 can mount one `MeshInstance3D` per group or the merged fallback. `site` stays out of the
building mesh that `BuildingShellBuilder` emits: moving a building must not drag its apron.

Public helpers for the saved path:

- `authoring_story_views(blueprint)` — blocks/components/compiled loops/elevation from `authoring`.
- `append_authoring_features(blueprint, surfaces, origin)` — open walls, curves, facade panels, details, pads.
- `append_authoring_roof(blueprint, surfaces, origin)` — feature roofs, or the legacy roof when none exist.
- `append_slab_with_holes(surfaces, outer, holes, base, origin)` — band-decomposed ring slab.

Other handoffs:

- `MeshSurfaceSet.add_triangle_normals(a,b,c,na,nb,nc,material)` keeps smooth roof/detail shading when a feature
  mesh is merged; `is_empty()`, `triangle_count()`, `material_ids()` feed the group rows.
- `BuildingMaterials.SLOT_MATERIALS`, `resolve(id, fallback)`, `slot_material(slot, base)` map glass/frame/trim/
  roof/panel/reveal names to the seven palette ids. An unknown stored id falls back to the finish material.
- `BuildingCosts.shell_cost(blueprint)` is the old `calculate()` body; `feature_cost(blueprint)` reads the
  resolved `feature_cents`; `calculate()` returns both, so `BuildingBlueprint.calculate_base_cost()` (placement,
  ghost, Studio HUD) charges the same total as `assemble()`.
- Authoring additions, backward compatible: each story may carry `stack_id`, and the top-level record carries
  `feature_cents`. A legacy record has neither and prices/builds exactly as before.

### 2. What the assembly resolves

**Shell and courtyards.** Every connected or disconnected kernel loop becomes `FloorData` walls. A courtyard is
a hole in the slab and a real wall face: its openings, paint and trim attach to it. `append_slab_with_holes()`
uses a horizontal band decomposition, because `Geometry2D.clip_polygons()` returns the boundary and the hole as
two separate loops rather than a triangulable ring. The fixture's two 104 m² rings produce exactly 208 m² of
upward concrete; the hole is not filled and no band overlaps another.

**Roofs.** `features.roofs` rows go through `RoofPiecePlanner.build_many()`. Each piece keeps its own profile,
handles, overhang and base; a missing `base_y` defaults to `total_height()`, while an explicit `0.0` is kept.
The two-wing fixture builds a 30° gable and a 0.9 m parapet. Roof cost is summed per piece profile; the shell
already charged one legacy roof, so the feature line bills only the positive excess over that allowance.

**Facade and openings.** `FacadeModule.evaluate()` runs once per story at the story's elevation. Openings on an
envelope wall are written into the saved `FloorData` wall, so the shell price, the preview mesh and the reloaded
mesh cut the same hole. Open-wall, curve and extra-run openings stay in the `facade` group, which also emits
glass, frames, reveals and trim. Wall paint resolves through `FacadeCatalog` to the wall's material id; a curved
run is tessellated with `WallSegment.tessellate()` so its openings follow the arc.

**Details, site, massing.** `ExteriorDetails.assemble_bucket()` resolves porches/balconies/rails/stairs with the
story views and terrain; `SitePlan.preview()` + `SitePreview.build_mesh()` resolves the apron, parking, garage and
hardscape; `MassingPlan.evaluate()` returns pads, skirts/retaining walls and access. All three are priced by
their own integer-cent totals, appended to the breakdown and merged as their own groups.

**Materials.** One surface per palette material in every group. Feature meshes are merged triangle by triangle,
so their material identity is preserved; a material outside the palette falls back to `concrete`. The fixture
checks `shell={concrete,brick}`, `facade={glass,trim,...}`, and every group material is in `BuildingMaterials.IDS`.

### 3. Cost policy

Every line is integer cents; only `BuildingCosts.round_to_100()` rounds a feature line.

| Line | Source | Notes |
|---|---|---|
| `construction` | `BuildingCosts.shell_cost()` | walls, slabs, envelope openings, legacy roof allowance, foundation, props |
| `open_walls` / `half_walls` / `fences` | `open_run_costs()` | runs no floor owns; unchanged BC2.1 path |
| `facade_finishes` | `FacadeModule` finishes | upgrade only; the plain wall is in `construction` |
| `curved_walls` | curve wall area + curve opening costs | envelope openings are not charged twice |
| `details` | `ExteriorDetails.assemble_bucket()` | placements that solve; blocked rows add no cost |
| `site_work` | `SitePlan.preview()` | apron/parking/garage/hardscape |
| `massing` | `MassingPlan.evaluate()` | pads, skirts/retaining walls, access |
| `roof_pieces` | `RoofPiecePlanner` per piece | positive excess over the shell's one-roof allowance |

`assemble()` writes the resolved feature total to `authoring.feature_cents`. `BuildingCosts.calculate()` is
`shell_cost() + feature_cost()`, and `BuildingBlueprint.calculate_base_cost()` adds open runs. The acceptance
fixture asserts the preview quote, the saved quote and the JSON-reloaded quote are the same integer.

### 4. Gates (real output)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 316 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc42_assembly` | `test_bc42_assembly.gd 109 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh bc21_studio` | `388 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc31_roofs` | `504 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc32_facade` | `409 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc33_details` | `571 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc34_site` | `769 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc35_massing` | `606 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc41_tools` | `188 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc43_templates` | `192 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh bc45_catalog` | `165 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh architecture` | `573 assertions, 0 failures` · `OK` | 0 |
| `bash scripts/test.sh` | `tests: 33876 assertions, 2 failures` — both are the stale CR-055 helper in §5; every other suite is green | 1 |

The full-suite number is from the last complete run. After it, the 10-assertion CR-055 winding test was added
to `test_bc42_assembly.gd`; the focused suite then ran `109 assertions, 0 failures`. The shared gate could not be
re-run on the final tree because a BC4.3 sibling file is currently mid-edit. Two retries of `check.sh` after the
last green run were blocked by the in-flight BC4.3 edit
`features/templates/variant_resolver.gd:184` (`There is already a variable named "story_id"`). That file is
outside this lane and was changing between runs; the last green parse was 316 scripts, 0 failures. A direct
`test.sh bc44_boundaries` attempt returned exit 127 while that sibling rewrote its test file; the earlier full
suite ran `test_bc44_boundaries.gd 209 assertions, 0 failures`.

### 5. CR-055 — shared winding

`MeshSurfaceSet` flipped on `cross.dot(normal) < 0`, the opposite of Godot's front face (the negated right-hand
cross, `Geom2D.faces_up()`). It now flips on `> 0` for both quads and triangles, and the new
`add_triangle_normals()` uses the same rule against the average corner normal. The new
`test_roof_surfaces_use_the_corrected_front_face` builds FLAT/GABLE/HIP/MANSARD/PARAPET roofs through
`RoofGenerator.build()` and asserts zero triangles face away from above. It passes.

The two full-suite failures are the old helper `tests/test_building_math.gd:1640 _downward_triangles()`:

```gdscript
# today
if (b - a).cross(c - a).y < -0.001:
# after CR-055 (a triangle seen from above has geometric cross.y < 0)
if (b - a).cross(c - a).y > 0.001:
```

The helper measures the old convention; `test_hip_and_mansard_build_without_downward_faces` then reports 4 hip
and 14 mansard "down" triangles, which are the correctly oriented front faces. The edit is one comparison and
is outside this lane's write grant, so it was not made. With it, the full suite is expected green; the new
BC4.2 winding test already pins the product side.

### 6. Proposed exceptions / integrator actions (skills/01 §11)

| ID | Caller | Proposed change | Fallback | Blocker |
|---|---|---|---|---|
| A1 | full suite | flip `tests/test_building_math.gd:1650` to `> 0.001` (or `not Geom2D.faces_up`) | none; the two assertions stay red | grant excludes `test_building_math.gd` |
| A2 | `BlueprintLibrary.resolve_template()` → `VariantResolver.resolve()` | after applying a variant that changes roof/facade/attachments, rebuild the authoring through `ExteriorAssembly.assemble()` or recompute/clear `authoring.feature_cents` | stale `feature_cents`; placement price keeps the saved variant's feature total | BC4.3 owns the resolver |
| A3 | BC5 lot/placement | decide whether `site_work` stays in the building quote or moves to the parcel | current behavior charges it with the building | no BC4.2 grant holds lot pricing |

No signature changes were requested. `ExteriorAssembly.assemble(draft, selection)` is unchanged.

### 7. Known gaps

- **CR-055 test expectation** (A1): full suite is 33 876 assertions with exactly those 2 failures. Not hidden,
  not worked around. The product rule is covered by the new BC4.2 test.
- **Template variant feature cost** (A2): a variant resolved without reassembly can keep a stale feature total.
  Direct `assemble()` drafts are always fresh.
- **Site cost ownership** (A3): `site_work` is in `feature_cents` and therefore travels with the building quote.
- **Curved-opening end-to-end fixture**: `_append_facade_group` uses `WallSegment.tessellate()` and the module
  suites cover curve placement/rebinding, but the BC4.2 fixture does not include a curve. A dedicated assembly
  curve fixture is a reasonable Wave 5 addition.
- **Windowed check: NOT RUN.** There is no BC4.2-specific window harness; the shared
  `agent-runs/building-creator/wave-4/_window_check.tscn` is integrator-owned and was not driven from this lane.
  No visual claim is made. The exact check for the integrator is
  `"$(bash scripts/godot.sh)" --path . res://agent-runs/building-creator/wave-4/_window_check.tscn`.

### 8. Test fixture (acceptance coverage)

`test_bc42_assembly.gd` builds a two-storey 10 × 14 m ring around a 6 × 6 m courtyard from four blocks:
a 30° gable over the north wing, a 0.9 m parapet over the south wing, one 1.4 × 1.2 m window on the upper south
face, a linked upper story, a 3 × 1.5 m porch and a 4 m driveway apron. It asserts: two 104 m² ring slabs (208 m²
total, no courtyard fill), six versioned groups and their extents, two roof profiles, one placed opening with
panels, one detail placement, one site item, one linked stack, palette-only materials, deterministic cents /
signature / triangles on a repeated draft, a changed roof profile changing the signature, `BuildingShellBuilder`
reproducing the preview building triangles, JSON reload reproducing the same triangles and price, an
authoring-free legacy shell still meshing/pricing, and the corrected CR-055 roof winding for five profiles.
