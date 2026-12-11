# BC2.1 — integration gate: split roof and story meshes

**Verdict: PASS.** The Studio really does draw two nodes in `ModelRoot`: one story mesh and one
roof mesh. The split is intended and the render is correct, so no Studio code changed. The stale
child-count expectation is replaced with real shell and roof assertions plus a cleanup assertion,
and the new assertions fail when the roof draw is removed. Every gate exits 0 on the final tree.
No commit, no nested agents, no Wave 3 path, no `core/`, no `project.godot`, no `MeshSurfaceSet`,
no acceptance file and no original checkout was touched.

## 1. The failure as reported

```
FAIL test_building_math.gd: test_studio_scene_opens_prices_and_closes
     :: one shell mesh is shown: got 2, want 1
```

The test expected one child in `ViewportHost/StudioViewport/StudioWorld/ModelRoot`. It got two.

## 2. Is the split desired? Yes

`_refresh_model_all` (`systems/building_editor/BuildingStudio.gd:1176`) does two things:

1. One `StoryMesh< n >` per draft story, from `ExteriorAssembly.build_story_mesh` (or
   `build_blueprint_story_mesh` while a legacy shell is exact).
2. `_add_roof_preview` (`:1205`) adds one node named `BuildingStudio.ROOF_NODE` (`"RoofMesh"`)
   built by `RoofGenerator.build(_session.blueprint)`.

The two are not duplicates. A placed building gets its roof inside one shell mesh through
`BuildingShellBuilder.build_mesh` → `RoofGenerator.append_roof` (`BuildingShellBuilder.gd:35`).
The Studio needs the roof as its own node so `_refresh_isolation` (`:1231`) can hide or dim it
with the story above the active one. In the Studio the shell is per story, so the roof cannot live
inside a story mesh.

### 2.1 Measured identities (windowed probe, box fixture 15 × 10 m, 1 storey @ 3.2 m)

Flat roof:

| Node | Class | Surfaces | AABB position | AABB size | Visible | Transparency |
|---|---|---|---|---|---|---|
| `StoryMesh1` | `MeshInstance3D` | 2 | (-0.1, -0.25, -0.1) | (15.2, 3.45, 10.2) | true | 0.0 |
| `RoofMesh` | `MeshInstance3D` | 2 | (-0.12, 2.92, -0.12) | (15.24, 0.301, 10.24) | true | 0.0 |

Gable roof, same fixture:

| Node | Surfaces | AABB position | AABB size | Triangles |
|---|---|---|---|---|
| `RoofMesh` | 1 | (0, 3.22, 0) | (15.0, 2.887, 10.0) | 4 up-facing, 0 down-facing, 2 vertical gable ends (+x / -x) |

The shell stops at the storey top (AABB end y = 3.2) and the roof starts there, so neither mesh
contains the other. `roof.mesh != shell.mesh`; each has its own geometry.

### 2.2 Cutaway and isolation

`_refresh_isolation` treats the roof separately:

- hidden when `(_session.isolated or _cutaway) and active_index != top_index`;
- dimmed (`DIMMED_TRANSPARENCY` 0.6) when the active story is not the top story;
- opaque when the active story is the top story.

`_apply_cutaway` (`:1395`) computes the plane from the active story and keeps the camera's own
near-plane cut off (`set_cutaway(plane, false)`), so the roof hides because of the node rule, not
because the camera slices it. With one story and the cutaway off, the roof is shown and opaque —
which is what the test now asserts.

### 2.3 Render check (windowed, temporary probe, deleted after use)

- Gable roof, grid hidden: the roof covers the whole 15 × 10 plan and hides the far wall tops.
- Same view, `RoofMesh.visible = false`: the shell is open-topped and all four wall tops show.
- So the roof is drawn, not missing.
- The open top in `shots/bc21/pointer_studio.png` is correct: that acceptance draft has no closed
  footprint, so `RoofGenerator` returns no surfaces and no roof node is added. The blank-story
  assertion in `test_bc21_studio.gd:474` (`one story mesh`) still holds for the same reason.
- Note: the work grid draws over the roof at the story plane. That is the authoring overlay, is
  not part of this split, and was left alone.

## 3. The change

Only `tests/test_building_math.gd`, inside `test_studio_scene_opens_prices_and_closes`
(29 insertions, 1 deletion):

- `check_eq(model.get_child_count(), 1, ...)` becomes `check_eq(..., 2, "the shell and its roof are drawn")`.
- Shell: named `StoryMesh1`, has geometry, visible, spans 15 m × 10 m (± 0.5 m), reaches 3.2 m (± 0.1 m).
- Roof: named `BuildingStudio.ROOF_NODE`, has geometry, is its own mesh (not the shell's), visible,
  transparency 0, starts at the storey top (± 0.4 m), covers the 15 m × 10 m plan (± 0.5 m).
- Cleanup: after `studio.close()`, `ModelRoot` has 0 children (`_clear_model` in `close()`).
- The file goes from 388 to 403 assertions; this test from 6 to 21.

### 3.1 The regression is real

Mutation check on the unchanged Studio: the single call `_add_roof_preview()` in
`_refresh_model_all` was replaced with `pass`, then

```
bash scripts/test.sh building_math
test_building_math.gd  396 assertions, 2 failures
FAIL :: the shell and its roof are drawn: got 1, want 2
FAIL :: the chosen roof is drawn as RoofMesh
```

`BuildingStudio.gd` was then restored byte-identically (md5 `d40a732768862052d201a234fa9eba9b`
before and after). No Studio change remains.

## 4. Gates on the final tree

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 305 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh` | `tests: 32909 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 561 assertions, 0 failures` | 0 |
| `bash scripts/test.sh building_math` | `test_building_math.gd 403 assertions, 0 failures` | 0 |
| `bash tests/acceptance/studio_pointer_acceptance.sh` | `41 checks, 0 failures`, 1600 × 900, `shots/bc21/pointer_studio.png` | 0 |
| `bash tests/acceptance/studio_legacy_acceptance.sh` | `39 checks, 0 failures`, `legacy_geometry.png`, `legacy_geometry_edited.png` | 0 |

**Sibling churn seen during the gate (not a BC2.1 blocker).** Two full-suite runs before the final
one failed only in untracked Wave 3 files that were being written at the time:
`test_bc33_details.gd` (34 failures, file mtime 00:45) and then `test_bc32_facade.gd` (1) plus
`test_bc35_massing.gd` (3). Both files passed or changed again on their own; the final run above,
after that churn settled, is green with no edit from this task. Those paths were not read for a fix
and not edited.

## 5. Touched paths

| Path | Change |
|---|---|
| `tests/test_building_math.gd` | shell / roof / cleanup assertions in `test_studio_scene_opens_prices_and_closes` |
| `agent-runs/building-creator/wave-2/BC2.1.integration-gate.report.md`, `.done` | this report and marker |

Not edited: `systems/building_editor/BuildingStudio.gd`, `RoofGenerator.gd`, `ExteriorAssembly.gd`,
`MeshSurfaceSet.gd`, `project.godot`, `core/**`, `ui/**`, `tests/acceptance/**`, Wave 3 modules
(`systems/building_editor/features/**`, `tests/test_bc3*.gd`), `docs/CONTRACT-REQUESTS.md` and the
original `D:/projects/Blockscape` checkout. No git operation was run.

## 6. Remaining gaps

1. **Cutaway roof-hiding is not asserted here.** The rule is verified by code reading and the
   windowed probe, not by an assertion: the cutaway has no public API (a private `CheckButton`),
   and the roof only hides when a lower story is active. `test_bc21_studio.gd` covers the story
   selection; a cutaway test would need a public seam first.
2. **The roof assertions are bands, not vertices.** The test checks the plan cover (± 0.5 m) and
   the roof's start height (± 0.4 m), so a roof redesign inside those bounds still passes. The
   exact roof geometry is covered by the existing roof tests.
3. **The pointer acceptance draft stays open-topped.** Its shell has no closed footprint, so it
   cannot show a roof; the closed-shell render was a temporary probe and was deleted.
