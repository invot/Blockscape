# BC2.1 — legacy geometry fix: the real L outline and its window in the Studio

**Verdict: PASS for the BC2.1 scope.** The 72 m² L-shaped legacy shell now opens in the real Studio
as the L, not its bounding rectangle; the rendered preview cuts the untouched window into the wall;
a real mouse resize on a different edge keeps the notch and the window through save/reopen; undo and
redo keep both; a legacy shell the draft cannot rebuild keeps its real shape and refuses geometry
edits with a reason. All BC2.1 gates and all three windowed acceptance runs exit 0. The full headless
suite has 2 failures from a concurrent sibling lane's uncommitted winding change in
`MeshSurfaceSet.gd` (CR-009), outside this grant — see §4. No shared contract, no `project.godot`,
no `core/`, no `ui/**`, no Wave 3 path and no existing acceptance file was touched. No git operation
was run.

## 1. The failure this fixes

Before this change `ExteriorAssembly._legacy_snapshot()` mirrored a legacy slab as one block over its
bounding box, and the preview called `build_story_mesh(story, base_y, options)` with no opening path.
For the L fixture (`(0,0)-(12,0)-(12,4)-(6,4)-(6,8)-(0,8)`, window on the run `(12,4)-(6,4)`, 72 m²,
5,198,000 ¢) that meant:

| Measure | Old adapter / preview | Now |
|---|---|---|
| Draft blocks | 1 (the 12 × 8 box) | 2 (`(0,0,12,4)`, `(0,4,6,4)`) |
| Draft outline | 96 m² rectangle | 72 m² L, 6 corners |
| Preview window | none (no opening path) | cut into the wall run |
| First geometry edit | rebuilt from the box: 96 m², 4 corners, window dropped | keeps the notch, the window and the price |

The four new tests assert the right-hand column, so they fail on the old adapter (1 block, 96 m², no
opening geometry). The user-visible report — "a rectangle on open, then an edit fills the notch and
drops the window" — is exactly the old column.

## 2. What changed

### 2.1 A rectilinear legacy slab becomes exact blocks

`systems/building_editor/ExteriorAssembly.gd`:

- `rectilinear_blocks(polygon)` (`:760`) decomposes a rectilinear slab into axis-aligned blocks: it
  rasterises the slab onto the structural grid (0.25 m) by cell-centre coverage, then greedily merges
  runs and rows. The union of the blocks is the slab, so the draft compiles back to the exact outline
  and every block keeps a usable handle.
- `_legacy_snapshot()` (`:690`) now uses those blocks instead of `_bounds_of(slab)`, and sets
  `legacy_exact` / `legacy_reason` on the snapshot. `_on_structural_grid()` (`:837`) and an area
  check decide exactness; a diagonal edge, an arc edge or an off-grid vertex sets
  `legacy_exact = false` with `LEGACY_LOSSY_REASON`.
- `ISSUE_LEGACY_LOCKED` is the advisory issue code for a locked shell.

### 2.2 The preview draws the real shell and its openings

`ExteriorAssembly.gd`:

- `build_story_mesh(story, base_y, options, openings_floor = null)` (`:942`) takes the projected
  blueprint floor. `_append_span()` (`:996`) asks `_openings_for_run()` (`:1021`) for the openings of
  the blueprint wall on the same run, remaps each `t` into the span's metres (so a reversed or
  sub-range span keeps the opening centred), and draws the span through `WallMeshBuilder.append_wall`
  with a 3 × 3 grid. A span with no matching wall draws as the plain run, exactly as before.
- `build_blueprint_story_mesh(blueprint, index, base_y)` (`:955`) draws the saved slab and its walls
  with openings. The Studio uses it when the draft cannot represent the shell, so the real shape
  stays visible.

### 2.3 A shell that cannot be projected is locked, not silently rebuilt

`systems/building_editor/ExteriorDraftHistory.gd`:

- `bind_guard(callable)` (`:144`) and `get_last_refusal()` (`:149`). `apply_intent()` asks the guard
  before the gesture branch; a refusal changes nothing, records nothing and emits
  `editor_state_changed`. `_refusal_for()` (`:468`).

`systems/building_editor/BuildingStudio.gd`, `StudioSession`:

- `legacy_exact` / `legacy_reason` are read from the snapshot (`:93`), `can_edit_geometry()` (`:168`),
  `geometry_lock_reason()` (`:172`), `preview_uses_blueprint()` (`:177`) and `blueprint_floor()`
  (`:181`) expose the state.
- `_refuse_geometry()` (`:654`) is the bound guard: it refuses block/component/story intents and
  `block_rect` / `component_endpoints` / `story_height` properties with the reason, and allows every
  nongeometry intent. `_is_geometry_action()` (`:662`).
- `_reproject_from_source()` appends the advisory `ISSUE_LEGACY_LOCKED` issue, so the reason is in the
  issues panel as well as the toast.
- `get_editor_snapshot()` carries `legacy_locked` / `legacy_reason`.
- `_refresh_model_all()` routes a locked shell to `build_blueprint_story_mesh()` and every other shell
  to `build_story_mesh(..., blueprint_floor(index))`.
- The tool PRESS refuses a locked shell with a toast before a gesture opens; `request_editor_action()`
  toasts the history's refusal reason; the Studio card disables the height slider and the
  add/duplicate/delete floor buttons while locked.

### 2.4 Tests and windowed evidence

`tests/test_bc21_studio.gd` (326 → 388 assertions): four tests, the chamfered pentagon fixture and
three helpers.

| Test | Covers |
|---|---|
| `test_a_legacy_l_opens_with_its_exact_outline_and_window` (`:725`) | 2 blocks, 72 m², one 6-corner loop, 6 walls, 1 window, and the preview mesh has more vertices than the no-openings build |
| `test_a_legacy_l_edit_on_another_edge_keeps_the_notch_and_window` (`:749`) | south edge of the left block 8 → 10 through the tool: 84 m², 6 corners, 6 walls, the window, the preview, save/reopen keeps all of it and the price |
| `test_legacy_geometry_undo_redo_keeps_the_window` (`:779`) | one undo entry, undo restores 72 m² / 6 walls / the window / a clean session, redo restores 84 m² / 6 walls / the window |
| `test_a_legacy_shape_that_cannot_be_projected_is_locked` (`:798`) | pentagon: not exact, a reason, the blueprint preview, the exact price, the HUD snapshot keys, a refused intent and a refused draw record nothing, a facade edit is allowed, save keeps the pentagon and the window |

New windowed driver `tests/acceptance/studio_legacy_acceptance.gd` (+ `.tscn`, `.sh`): opens the
fixture through `BuildingRoot.open_studio()`, compares the rendered `ModelRoot` mesh with
`build_story_mesh(..., floor)` and with the no-openings build, clicks `(3,6)` and drags the south edge
`(3,8) → (3,10)` with real `Input.parse_input_event()` mouse events, checks 84 m² / 6 corners / 6
walls / 1 window, undoes and redoes, saves through the real button, reopens, and writes
`shots/bc21/legacy_geometry.png` and `legacy_geometry_edited.png`. The pointer and placement
acceptances are unchanged.

## 3. Windowed evidence

| Shot | What it shows |
|---|---|
| `shots/bc21/legacy_geometry.png` | the L outline with the notch, the window on the right block's front wall, `$ 51,980` (5,198,000 ¢), `Studio · saved` |
| `shots/bc21/legacy_geometry_edited.png` | after the real mouse drag: the left block 2 m longer, the notch still open, the window still in the wall, `$ 58,774`, `Studio · unsaved changes` |

Both were captured at 1600 × 900 from the live `SubViewport` after `RenderingServer.frame_post_draw`.
The driver also asserts the rendered mesh equals the expected opening-aware mesh, so the pixels and
the mesh agree.

## 4. Commands and real results (final tree)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 303 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc21_studio` | `test_bc21_studio.gd 388 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 559 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `tests: 32515 assertions, 2 failures` | 1 |
| `bash tests/acceptance/studio_pointer_acceptance.sh` | `41 checks, 0 failures`, `shots/bc21/pointer_studio.png` | 0 |
| `bash tests/acceptance/studio_placement_acceptance.sh` | `43 checks, 0 failures` | 0 |
| `bash tests/acceptance/studio_legacy_acceptance.sh` | `39 checks, 0 failures`, both legacy shots | 0 |

**The 2 full-suite failures are external and pre-existing to this lane's change.**
`test_building_math.gd: test_hip_and_mansard_build_without_downward_faces` reports
`no hip triangle faces down: got 4, want 0` and `no mansard triangle faces down: got 14, want 0`.
The working tree carries an uncommitted sibling change in `systems/building_editor/MeshSurfaceSet.gd`
(not made by this lane) that flips the winding convention in `add_quad` / `add_triangle`
(`cross.dot(normal) < 0` → `> 0`, documented as CR-009). `_downward_triangles()`
(`tests/test_building_math.gd:1612`) still uses the old right-hand convention, so it counts the
reversed triangles as downward. The failure reproduces with `bash scripts/test.sh building_math`
alone, and no BC2.1 file is involved. This lane did not edit `MeshSurfaceSet.gd` or
`test_building_math.gd`; the sibling lane owns that reconciliation. The previous BC2.1 gate run on
the same tree was `32403 assertions, 0 failures`, so the flip landed after it.

## 5. Remaining gaps

1. **An opening on a run that moves is still dropped.** The lock covers shells the draft cannot
   represent. A representable shell whose *opening's own run* changes (e.g. resizing the right block's
   north edge at y = 4 on the L) still loses that opening, because `carry_openings` matches whole
   runs. The preview maps openings by run, so it shows the loss immediately; the fix is to
   re-parameterise openings by wall identity or nearest run.
2. **The lock is conservative.** Any off-grid vertex or diagonal edge locks the whole shell, even when
   only one edge is non-representable. A per-edge projection would allow more edits.
3. **The HUD's own geometry controls are not disabled.** The Studio card's height slider and floor
   buttons are disabled while locked; a HUD `set_property` geometry intent is refused by the guard
   and toasted, but the HUD control itself still moves until the next sync.
4. **Two preview paths differ in tessellation.** A plain span draws through `_append_run`; a span with
   openings draws through `WallMeshBuilder.append_wall` (3 × 3 cells, end caps). Both render
   consistently in the shots, but the vertex counts differ by path.
5. **`legacy_exact` is recomputed, not persisted.** It is derived from the slab on every open, which
   is correct for the current fixtures; a future authoring format that can store a non-rectilinear
   shell would need an explicit flag.
6. **Pre-existing:** a lot change on an unedited legacy shell marks the session dirty but is not
   written into the legacy `.tres` (the lot only frames the Studio).

## 6. Touched paths

| Path | Change |
|---|---|
| `systems/building_editor/ExteriorAssembly.gd` | `rectilinear_blocks`, exact/lossy legacy snapshot, `ISSUE_LEGACY_LOCKED`, opening-aware `build_story_mesh`, `_append_span`, `_openings_for_run`, `build_blueprint_story_mesh` |
| `systems/building_editor/ExteriorDraftHistory.gd` | `bind_guard`, `get_last_refusal`, guard in `apply_intent` |
| `systems/building_editor/BuildingStudio.gd` | `StudioSession` legacy state, geometry lock, preview routing, PRESS refusal, refusal toast, disabled geometry controls |
| `tests/test_bc21_studio.gd` | 4 tests, 1 fixture, 3 helpers (326 → 388 assertions) |
| `tests/acceptance/studio_legacy_acceptance.gd`, `.tscn`, `.sh` | new windowed driver (verification artifact) |
| `shots/bc21/legacy_geometry.png`, `legacy_geometry_edited.png` | new windowed evidence |
| `agent-runs/building-creator/wave-2/BC2.1.legacy-geometry-fix.report.md`, `.done` | this report and the marker |

Not edited: `project.godot`, `core/**`, `ui/**`, `docs/CONTRACT-REQUESTS.md`, `skills/**`,
`systems/building_editor/features/**`, `StudioCamera.gd`, `MeshSurfaceSet.gd`,
`tests/test_building_math.gd`, the pointer and placement acceptance files, and every other Wave 3
path. No git command was run.
