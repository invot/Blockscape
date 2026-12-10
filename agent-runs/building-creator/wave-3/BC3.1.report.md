# BC3.1 — Roof pieces, handles and trim (lane B · roofs)

**Verdict: PASS.** The roof feature module is complete and independent: ten
profile descriptors, per-piece geometry and measurements, clamped handles, concave planning,
multi-piece roofs, material slots, fascia/soffit/gutter/coping geometry and trim attachment
points. It does not touch `RoofGenerator`, `BuildingStudio`, `BuildingCosts`, `ExteriorAssembly`,
`project.godot`, `core/`, `ui/` or `docs/CONTRACT-REQUESTS.md`. The isolated windowed preview
passes; the integrated Studio windowed check is the integrator's wave gate.

## 1. What shipped

- **Ten descriptors** (`RoofProfileCatalog`): gable, hip, Dutch/half-hip, mansard, gambrel, shed,
  flat, parapet, barrel vault, dome/cupola. Each carries a stable id, player label, profile kind,
  `needs_convex` / `subdivides` flags, pitch role, material slots, trim kinds and controls with
  unit, range, step and default. Defaults preserve the existing roof look: 30° pitch, 0.4 m
  overhang, 0.9 m parapet, 0.3 m fascia, 0.02 m roof lift.
- **Handles** (`clamp_handles`): pitch 0–60°, overhang 0–2 m, parapet 0.3–1.8 m. Missing,
  non-numeric, NaN and infinite values fall back to the profile default; finite extremes clamp.
  `pitch` is accepted as an alias for `pitch_deg`.
- **Geometry** (`RoofPieceGeometry`): one builder per profile, all Godot-native triangles, no CSG.
  Gable and Dutch split on the ridge; hip and mansard use inward miter rings; gambrel uses three
  bands and a five-point gable end; shed is one plane; flat/parapet is a deck with a parapet wall
  and coping; barrel is a banded sine vault with arch end faces; dome is a four-ring shell with an
  apex. Every triangle is emitted with the normal the player sees; degenerate triangles are
  counted and dropped, never stored.
- **Concavity and applicability** (`RoofPiecePlanner`): a concave outline is reported
  (`concave: true`). Gable/hip/Dutch/mansard/gambrel are split into convex rectangles with stable
  `<parent>_<n>` ids and an advisory `roof_subdivided` issue. Flat and shed accept a concave
  outline as one piece. Barrel and dome refuse it with a blocking `roof_needs_convex` issue that
  carries `alternatives: [flat, shed]` and `can_subdivide: false`. A supplied but unusable outline
  (self-intersecting, NaN point, degenerate segment) is `roof_outline_invalid`; only an absent
  outline is `roof_outline_missing`. Too-small and over-complex outlines are blocking with
  readable reasons. A gable, gambrel or barrel end that cannot be capped gets an advisory
  `roof_open_end` with `alternatives: [hip, flat]`.
- **Multi-piece roofs**: `pieces` at the top level, or `build_many(records)` for the `&"roofs"`
  bucket. Each piece takes its own profile, handles, outline/segment, base height and slots.
- **Measurements**: projected area, roof surface area, end-cap area, total cladding area, costable
  area, slope factor, eave/ridge/hip/fascia/gutter/parapet/coping/crown lengths, soffit and cap
  areas, maximum height, triangle and trim-point counts. Areas are float m²; no money is created
  here, so a caller prices them in integer cents with its own table.
- **Trim**: fascia, soffit, gutter and downspout attachment points on every eave; ridge and rake
  points on pitched profiles; hip points on hip/mansard; coping points on parapet. Each point has
  a stable id, piece id, kind, position, unit normal and unit tangent.
- **Material slots**: `roof`, `trim`, `gutter`; a piece may map each slot to a different material
  id. The committed mesh has one surface per used material.
- **Isolated preview**: `roof_preview.tscn` shows a hip, a shed, a dome and a barrel on plinths,
  with no district, HUD or save.

## 2. Files

**Created (all inside the write grant):**

| Path | Purpose |
|---|---|
| `systems/building_editor/features/roofs/RoofProfileCatalog.gd` (+`.uid`) | Ten descriptors, defaults, clamping, controls, legacy mapping |
| `systems/building_editor/features/roofs/RoofPieceGeometry.gd` (+`.uid`) | Per-profile surfaces, trim geometry, measurements, trim points |
| `systems/building_editor/features/roofs/RoofPiecePlanner.gd` (+`.uid`) | Plan/build/append entry points, concavity, decomposition, totals |
| `systems/building_editor/features/roofs/RoofSurfaceSet.gd` (+`.uid`) | Winding-correct surface accumulator (see §6) |
| `systems/building_editor/features/roofs/RoofPreview.gd` (+`.uid`) | Isolated windowed preview harness |
| `systems/building_editor/features/roofs/roof_preview.tscn` | Preview scene |
| `tests/test_bc31_roofs.gd` (+`.uid`) | 25 test methods, 398 assertions |

**Edited:** none. No file outside the grant was written. `RoofGenerator.gd`, `BuildingStudio.gd`,
`BuildingCosts.gd`, `ExteriorAssembly.gd`, `project.godot`, `core/`, `ui/` and
`docs/CONTRACT-REQUESTS.md` are untouched. No git operation changed the checkout.

## 3. Interfaces (exact handoff)

```gdscript
# RoofProfileCatalog
static func all() -> Array[Dictionary]
static func descriptor(profile: StringName) -> Dictionary
static func default_handles(profile: StringName) -> Dictionary
static func clamp_handles(profile: StringName, handles: Variant) -> Dictionary
static func control_specs(profile: StringName) -> Array[Dictionary]
static func legacy_profile(roof_type: Variant) -> StringName
static func resolve(value: Variant) -> StringName
static func is_known(value: Variant) -> bool
static func is_valid_id(profile: StringName) -> bool
static func slot_ids(profile: StringName) -> Array[StringName]
static func trim_kinds(profile: StringName) -> Array[StringName]

# RoofPiecePlanner
static func plan(input: Dictionary) -> Dictionary
static func build(input: Dictionary, materials: Dictionary = {}) -> Dictionary
static func append_to(input: Dictionary, surfaces: RoofSurfaceSet, origin: Vector2 = Vector2.ZERO) -> Dictionary
static func build_many(records: Array, materials: Dictionary = {}) -> Dictionary
static func record(profile: StringName, outline: PackedVector2Array, handles: Dictionary = {}, roof_id: StringName = &"") -> Dictionary
static func legacy_record(roof_type: Variant, outline: PackedVector2Array, handles: Dictionary = {}) -> Dictionary

# RoofPieceGeometry
static func build_piece(piece: Dictionary, surfaces: RoofSurfaceSet, origin: Vector2 = Vector2.ZERO) -> Dictionary

# RoofSurfaceSet
func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, material: StringName) -> void
func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material: StringName) -> void
func commit(materials: Dictionary = {}) -> ArrayMesh
func surface_count() -> int
func triangle_count() -> int
func is_empty() -> bool
```

**Input** (all value data, never mutated):

```gdscript
{
  "profile": StringName,                 # or "roof_profile" / legacy "roof_type"
  "outline": PackedVector2Array,         # or "polygon"; CCW or CW, normalised
  "segment": {"a": Vector2, "b": Vector2, "width": float},   # alternative to outline
  "handles": {"pitch_deg"|"pitch": float, "overhang": float, "parapet_height"|"parapet": float},
  "base_y": float,
  "slots": {"roof": StringName, "trim": StringName, "gutter": StringName},
  "pieces": [ {same keys, per piece} ],  # multi-piece roof
}
```

**Plan result keys:** `ok`, `blocking`, `profile`, `descriptor`, `handles`, `base_y`, `slots`,
`pieces`, `piece_count`, `concave`, `subdivided`, `issues`, `material_slots`, `trim`.
A piece row is `{piece_id, profile, outline, handles, base_y, slots, source_id,
projected_area_m2}`.

**Build result adds:** `surfaces` (`RoofSurfaceSet`), `mesh` (`ArrayMesh`), `piece_results`,
`trim_points`, `quantities`, `resolved_slots`.

**Quantities:** `projected_area_m2`, `roof_surface_area_m2`, `end_area_m2`, `surface_area_m2`,
`costable_area_m2`, `trim_area_m2`, `gutter_area_m2`, `soffit_area_m2`, `cap_area_m2`,
`slope_factor`, `eave_length_m`, `ridge_length_m`, `hip_length_m`, `fascia_length_m`,
`gutter_length_m`, `parapet_length_m`, `coping_length_m`, `crown_length_m`, `max_height_m`,
`trim_point_count`, `triangle_count`, `bad_triangle_count`, `piece_count`, `profile`,
`pitch_deg`, `overhang_m`, `parapet_height_m`, `concave`, `subdivided`.

**Issue record:** `{code, severity, reason, target, alternatives: Array[StringName],
can_subdivide: bool}`. Severity is `&"advisory"` or `&"blocking"`. Codes: `roof_outline_missing`,
`roof_outline_invalid`, `roof_outline_too_small`, `roof_needs_convex`, `roof_subdivided`,
`roof_outline_too_complex`, `roof_unknown_profile`, `roof_geometry_failed`,
`roof_overhang_limited`, `roof_hip_fallback`, `roof_open_end`.

**Trim point:** `{id, piece_id, kind, position: Vector3, normal: Vector3, tangent: Vector3}`.
Kinds: `fascia`, `soffit`, `gutter`, `downspout`, `ridge`, `rake`, `hip`, `coping`.

**Authored record** for the `&"roofs"` bucket:
`{roof_id: StringName, profile: StringName, outline: PackedVector2Array,
handles: {pitch_deg, overhang, parapet_height}, slots: {slot: material}}`.
`ExteriorDraft.duplicate_story()` already re-mints `roof_id` and any `*_id` key inside the bucket.

## 4. Commands and real results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 293 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc31_roofs` | `test_bc31_roofs.gd 398 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `tests: 31648 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 541 assertions, 0 failures` · `test.sh: OK` | 0 |
| windowed preview (below) | `8 frames at 60 FPS`, `1600×900`, `Done recording movie` | 0 |

**Parallel-lane note.** Two transient sibling failures were observed and both cleared. An earlier
whole-project `check.sh` run (277 scripts) reported 6 parse failures in
`features/facade/facade_runs.gd` and `features/site/SiteCatalog.gd` (`const` arrays assigned
non-constant expressions). During the final pass a sibling lane left `BuildingStudio.gd` with an
empty `options()` body; `check.sh` reported 6 parse failures and the full suite 3 failures
(`test_bc13_camera`, `test_bc21_studio`, `test_building_math`). I did not edit either sibling file.
After the sibling settled, the retry above was green: 293 scripts, 0 parse failures; 31,648
assertions, 0 failures. My files passed the per-file gate (`check.sh <path>` exit 0) throughout.

## 5. Tests

`tests/test_bc31_roofs.gd` — 25 methods, 398 assertions. Fixtures are value data only; no scene,
save, treasury or `RoofGenerator` call.

| Acceptance | Test |
|---|---|
| every profile builds, no invalid triangles, costable area | `test_every_profile_builds_a_valid_surface` |
| roof faces are visible from above | `test_roof_surface_is_visible_from_above` |
| gable area/ridge/eave/end caps/height | `test_gable_measurements` |
| hip ring area, eave perimeter, no cap | `test_hip_measurements` |
| shed plane, low eave, no ridge | `test_shed_measurements` |
| Dutch ridge shortened, ends closed | `test_dutch_ridge_is_shorter` |
| mansard two stages, gambrel break line | `test_mansard_and_gambrel_have_two_stages` |
| parapet wall, coping, height | `test_parapet_builds_walls_and_coping` |
| barrel crown, rise, end caps | `test_barrel_has_crown_and_end_caps` |
| dome apex, shell area | `test_dome_has_an_apex` |
| concave L → two convex pieces | `test_concave_l_is_planned_into_pieces` |
| flat/shed accept concave | `test_concave_l_supports_flat_and_shed` |
| barrel/dome refuse concave with alternatives | `test_curved_profiles_refuse_concave_with_alternatives` |
| invalid outline is not called missing | `test_invalid_outline_is_not_reported_as_missing` |
| open gable/barrel ends are advisory | `test_open_ends_are_reported` |
| segment input | `test_segment_input_becomes_a_roof` |
| multi-piece roof | `test_multi_piece_roof_builds_each_profile` |
| trim ids stable, positions finite, unit normals | `test_trim_points_are_stable_and_finite` |
| material slots resolve, one surface per material | `test_material_slots_resolve` |
| deterministic quantities | `test_deterministic_quantities` |
| origin offset keeps measurements | `test_origin_offsets_the_mesh_and_keeps_quantities` |
| clamped extremes build without invalid triangles | `test_extreme_handles_do_not_make_invalid_triangles` |
| catalog ids, labels, controls, legacy names | `test_catalog_has_every_profile` |
| unconfigured defaults, legacy mapping, winding | `test_unconfigured_defaults_preserve_existing_roof` |
| handle clamping | `test_handle_clamping_extremes` |

## 6. Shared defect found by the windowed check (important for BC4.2)

The first windowed preview showed the roof faces culled: only the plinth tops and a few inside
faces were visible. A headless probe proved the cause:

```
MeshSurfaceSet.add_triangle(..., Vector3.UP, ...) -> stored triangle Geom2D.faces_up() == false
PlaneMesh first triangle                            -> Geom2D.faces_up() == true
```

`MeshSurfaceSet` flips the winding so the **right-hand** cross aligns with the passed normal.
Godot draws the front face from the **negated** cross (`Geom2D` header and
`tests/test_contract.gd`), so a triangle added with `UP` is stored facing down. The existing
`RoofGenerator`, `WallMeshBuilder` and `ExteriorAssembly` story meshes pass outward/up normals to
the same helper, so those shells are inside-out too (the BC2.1 Studio screenshot shows the inside
of the box, not its outside). This is outside my write grant, so I did not edit the shared file.

**Fallback shipped:** `RoofSurfaceSet` in `features/roofs/` has the same bucket/dedupe/commit
shape but flips the winding the other way. Every roof surface is now visible from above; the test
`test_roof_surface_is_visible_from_above` asserts it for the hip and shed and for the accumulator
itself.

**Proposed fix (CR-style, skills/01 §11):**

- Requested by: lane B (BC3.1).
- Why: every generated shell is inside-out; roofs are invisible from above.
- Proposed change: in `MeshSurfaceSet.add_triangle` and `add_quad`, flip when
  `cross.dot(normal) > 0` (today `< 0`), or add a `winding` mode. No signature change.
- Concrete callers: `RoofGenerator.append_roof`, `WallMeshBuilder.append_wall`,
  `ExteriorAssembly` Story mesh, BC4.2 assembly.
- Fallback used meanwhile: `RoofSurfaceSet` (local, winding-correct).
- Blocks: BC4.2 cannot merge roof surfaces into a `MeshSurfaceSet` until the shared helper is
  fixed; it should use `RoofSurfaceSet` or wait for the fix. Existing shells stay inside-out until
  the integrator fixes the helper.

No frozen signature was changed. No new `data/` Resource or `ServiceLocator` key was introduced.

## 7. Visual evidence

Windowed, isolated preview, engine resolver:

```bash
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  --write-movie shots/bc31/preview.png --quit-after 8 \
  res://systems/building_editor/features/roofs/roof_preview.tscn
```

Observed: `Movie Maker mode enabled, recording movie in 1600×900 @ 60 FPS`, `8 frames at 60 FPS`,
`Done recording movie`, exit 0. The last frame is `shots/bc31/preview00000007.png` (gitignored).
It shows four roofs on plinths: a blue hip with a visible ridge and eaves, a salmon shed as one
sloping plane, a green faceted dome with an apex, and a tan barrel vault with arch ends. Dark
fascia/gutter bands read along the eaves. The first run (before `RoofSurfaceSet`) showed the
culled faces described in §6; the second run shows the corrected surfaces.

The integrated Studio windowed check (open Studio, place a roof piece, orbit, undo) is **NOT RUN**
here: this task is a feature module and does not wire the tool into Studio. Exact check for the
integrator at the wave gate: open the real Studio, select the Roofs tab, place a hip on a closed
story, orbit to confirm the roof faces are visible from above, change pitch/overhang, and press
Ctrl+Z once.

## 8. Known gaps / remaining work

- **Not wired into Studio or assembly.** BC4.1 owns the tool; BC4.2 owns merging the surfaces and
  pricing. This module is deliberately independent.
- **No persistence path.** Records are value dictionaries for the `&"roofs"` bucket; BC4.3 owns
  the versioned save/migration. `record()` mints `roof_id` with `Ids.next(&"roof")`.
- **Rectangular decomposition only.** A concave orthogonal L becomes two rectangles; a
  non-orthogonal concave outline can produce many cells (capped at 32) and the planner reports the
  split. Valley trim between pieces is not modelled; BC4.2 may need a valley/trim pass.
- **Barrel and dome do not subdivide** a concave outline; they refuse with alternatives.
- **Open ends are advisory, not closed.** A gable, gambrel or barrel on a non-rectangular end
  builds with an open end and a `roof_open_end` advisory; the player can switch to hip or flat. A
  future pass can add a custom end cap.
- **Dome/barrel rise is derived from pitch** (`sin`), not a separate height handle. A future
  control can add an explicit rise without changing the record shape.
- **`plan()` is a long branch tree** (~140 lines) and `RoofSurfaceSet` duplicates ~100 lines of
  `MeshSurfaceSet`. Both are maintainability costs, not behavior bugs; the duplication goes away
  when the shared winding fix lands.
- **No frieze, rafter tails, corbels or downspout geometry.** Fascia, soffit, gutter and coping
  are geometry; downspouts are trim attachment points only.
- **The shared `MeshSurfaceSet` winding defect** (§6) remains for other lanes; my module uses
  `RoofSurfaceSet`. If the integrator fixes the shared helper, `RoofSurfaceSet` can be removed and
  `append_to` can take a `MeshSurfaceSet`.
- **The preview is isolated**, not the district. The integrated windowed check is the wave gate.
- **No cost table changes.** `costable_area_m2` is the roof surface area; the caller multiplies
  by its integer-cent unit cost. No float money exists in this module.

## 9. Lane discipline

My changes are confined to the granted paths: `systems/building_editor/features/roofs/**` and
`tests/test_bc31_roofs.gd` (plus their `.uid` sidecars). `git status` also shows sibling-lane
changes (`BuildingStudio.gd`, `StudioCamera.gd`, `ui/**`, `data/BuildingBlueprint.gd`, acceptance
tests and other untracked files); I did not edit or revert any of them. No git operation changed
the shared checkout. The report and `.done` are the only files written outside the code grant, as
the prompt requires.
