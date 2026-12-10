## BC3.2 — Doors, windows and finish tools: report

- Lane: B · facade · Wave 3 · requires BC2.1 design shell and BC3.5 curves (present as data, no code dependency)
- **Verdict: PASS.** `check.sh` exit 0 (292 scripts, 0 parse failures), `test_bc32_facade` 354 assertions
  0 failures, the whole suite 31 898 assertions 0 failures, `architecture` 538 assertions 0 failures.
  One contract request and one shared-helper note are listed in §6.

### 1. What shipped

**Catalog (Openings and Finishes tabs).** Thirteen opening kinds in three families
(`door`, `double_door`, `patio_door`, `window`, `bay_window`, `transom`, `clerestory` residential;
`storefront`, `shop_window`, `commercial_entry` commercial; `loading_door`, `service_window`,
`personnel_door` service). Each kind row carries a label, hint, icon, default width/height/sill/depth,
per-kind limits that only narrow the shared limits, a geometry shape (`rect`, `band`, `bay`, `mullion_run`,
`rollup`), trim/frame/glass ids, glass divisions and a cost basis that stays in `BuildingCosts`
(`door` $450.00, `window` $280.00 before the kind multiplier). Eleven finishes in six families
(stucco 2, siding 2, masonry 2, timber 1, concrete/metal 2, curtain wall 2) with a per-slot PBR table
(field/base/trim/cornice/frame/glass/panel), pattern id, pattern scale and a $/m² unit price.
The kind rows pass `CreatorCatalog.normalize()` unchanged and `CreatorCatalog.entries_for()` counts all 13, so the HUD needs no new parsing.

**Stable wall anchors.** An anchor is `{source, source_kind, side, t, face, offset_m, witness}`:
the source keeps relative placement, `t` survives a resize, and the witness (start, end, length,
normal) lets the resolver rebind or prove the wall changed. `FacadeRuns` turns a story (plus curves
from BC3.5 or a fixture) into sorted wall-face runs with `sources[]` spans, and resolves an anchor in
`O(runs)` with no RNG and no dictionary-order dependence.

**Named outcomes, never a dropped row.** `kept`, `moved`, `split`, `shortened`, `rebound`, `buried`,
`missing`, `no_fit`. A wall that got longer moves the opening and refreshes the witness; a shorter wall
that still fits reports `shortened` with the old and new length in the reason; a wall cut in two reports
`split`; a wall that became interior reports `buried`; a deleted wall reports `missing` and the row stays
in the bucket as `detached` with a blocking issue, so a rebuild can rebind it (`rebound`).
The overlap test needs a shared wall position **and** a shared height band, so a transom or a clerestory
fits above a door instead of colliding with it.

**Cut geometry as data.** Each placed opening publishes a `cut` (centre, start, end, width, height, sill,
depth, wall thickness, tangent, normal, `arc`, radius, shape) and `panels[]` with `slot`, four corners,
normal and `area_m2`: four reveal returns, the glass plane set back by `depth`, a frame ring, a trim ring
and a sill/apron or head band per kind, split by each pane. All numbers are finite; a 3.6 m storefront on
a 4.636 m arc is faceted along the curve (each glass facet carries its own normal) while a straight run
stays one facet.

**Paint scope.** `story` (precedence 0) < `perimeter` (1) < `face` (2); a later row wins a tie. Face
scope is anchored like an opening and keeps its placement through a resize. Areas are net of the cut:
`cut_area_m2`, `glass_area_m2`, `panel_area_m2`, `trim_area_m2`, `frame_area_m2` are published per
finish record, and the painted area is the gross face minus the openings on it. A paint that names a
missing face is refused with `paint_face_missing`; an unknown slot, finish or scope is `paint_bad_*`.

**Money.** Integer cents only: one `BuildingCosts` lookup per opening, one rounding per record, integer
sum in `facade_cents`. The shell price (BC2.1) already covers the plain wall, so the finish invoice bills
the upgrade only: a slot no paint row set costs nothing, a painted `wall_field` is billed at its net area
(gross less every cut, on both faces of a through-cut), and a band slot (`wall_base` 0.60 m, `trim`
0.12 m, `cornice` 0.18 m) at its band area, not the whole face. Display goes through
`FacadeModule.money_text()`, which divides once.

### 2. Files

**Created (all inside the write grant):**

| Path | Purpose |
|---|---|
| `systems/building_editor/features/facade/facade_catalog.gd` | 13 kinds, 11 finishes, limits, controls, PBR slots, trim/frame/glass tables, tool rows |
| `systems/building_editor/features/facade/facade_runs.gd` | Wall-face runs, anchor value + resolver, witness, arc point/tangent/normal math |
| `systems/building_editor/features/facade/facade_openings.gd` | Read/with_rows/add/move/repeat/remove/reattach/evaluate/preview, cut + panel descriptors, issues, quantities |
| `systems/building_editor/features/facade/facade_finishes.gd` | Read/with_rows/paint/remove/resolve/preview/palette, scope precedence, net areas |
| `systems/building_editor/features/facade/facade_module.gd` | The one seam: catalog, evaluate, summarize, describe rows, money text, edit passthroughs |
| `tests/test_bc32_facade.gd` | 15 test methods, 354 assertions |
| `.uid` sidecars | Generated by the engine for the scripts above |

**Edited:** none. `ExteriorDraft`, `ExteriorAssembly`, `BuildingBlueprint`, `project.godot`, `core/`,
`docs/CONTRACT-REQUESTS.md` and every sibling lane are untouched. The module only reads and returns the
`features` buckets those files already round-trip. No git operations were run.

### 3. Commands run (real output)

| Command | Exit | Result |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 292 scripts, 0 parse failures` · `check.sh: OK (project parse)` |
| `bash scripts/test.sh bc32_facade` | 0 | `test_bc32_facade.gd 354 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh` | 0 | `tests: 31898 assertions, 0 failures` (whole suite) |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 538 assertions, 0 failures` |
| windowed probe, `--write-movie`, 1600×900 | 0 | 5 openings, 74 panels, 17.95 m² glass, 228.97 m² painted, 682 275 cents; no script error |

The shared gate was briefly red on sibling files mid-wave (`facade_runs.gd` while it was mid-write at 21:47,
`BuildingStudio.gd:115`, and `test_bc34_site.gd`). All cleared before the final run above; no facade test
failed in any of those runs.

### 4. Acceptance evidence (tests)

- **Catalog.** `test_catalog_publishes_three_families_and_named_slots`: 13 valid kinds, every limit inside
  the shared range, every numeric control has a unit and an in-range default, every named slot resolves to
  a palette material, 11 finishes in 6 families, the opening rows pass `CreatorCatalog.normalize()` and
  `entries_for()` counts 13.
- **Several openings on one wall.** `test_multiple_openings_on_one_wall`: a door and two windows on the 6 m
  south wall of a 6 × 4 block; three placements, no issue, the counts are 1 door and 2 windows, the cut area
  is 0.9 × 2.05 + 2 × 1.2 × 1.2, the glass area is measured, and the cost is the integer-cent sum of one
  door and two windows. The window descriptor is at 3 m, normal (0, 0, −1), sill 1.0, depth 0.09,
  with 13 finite panels (the door has 12: no sill reveal).
- **Overlap and oversize refused.** `test_overlap_and_oversize_are_refused`: a second window on the same `t`
  is refused with blocking `opening_overlap` and the stored rows do not change; an 8 m window on the 6 m wall
  is refused with `opening_oversized`, and so are a 5 m tall window, a door with a sill, an unknown kind
  and a non-number width.
- **Band openings.** `test_band_openings_fit_above_a_door`: a transom at the door's position is placed with
  no issue; a window at the door's height band is still refused with `opening_overlap`.
- **Finish invoice.** `test_finish_invoice_bills_only_painted_slots`: an unpainted 6 × 4 block bills
  `cost_cents == 0` and no invoice line; a story field paint nets the 1.2 × 1.2 cut on both faces of the
  south run (15.36 m² per face) and bills 109.12 m² at $9.00 = 98 208 cents; a face trim paint bills its
  0.72 m² band, not the whole face (98 856 cents in total).
- **Corner and depth are advisory.** `test_corner_and_depth_are_advisory`: an opening inside the corner
  clearance raises `opening_corner_clearance` (advisory, still placed); a glass pane deeper than the wall
  thickness raises a depth note, never a block.
- **Resize carry-through.** `test_openings_carry_through_a_valid_wall_resize`: the same anchor row follows a
  6 → 10 m wall as `moved`, still `placed`, and its centre moves from 3 m to 5 m at the same width; a second
  `reattach` over the unchanged shell reports `changed == false` and `kept`; on a 5 m wall it is `shortened`
  and its reason says the wall is shorter; on a 1 m wall it is `no_fit` and `detached` with a blocking reason,
  and the row is still stored and read back.
- **Missing and rebound.** `test_missing_anchor_keeps_the_row_and_explains` and
  `test_rebuilt_wall_rebinds_the_opening`: deleting the block keeps the row as `detached` with a blocking
  reason; rebuilding the same wall rebinds it as `rebound` at the same offset.
- **Split and buried.** `test_split_and_buried_walls_report_named_outcomes`: a crossing block splits the south
  wall into two spans (`split`), and a block that covers the face reports `buried`; both differ from `missing`.
- **Straight, 45° and curved.** `test_straight_45_and_curved_fits`: a free-standing 45° wall (6, 6) is one
  8.4853 m run and takes a 1.2 m window whose normal is (0.7071, 0, −0.7071) and whose chord is the opening
  width; a 3.0 m storefront on a 4.636 m arc (bulge 0.25, 3.6 m story) reports `cut.arc == true`, its glass
  area is within 0.4 m² of 3.0 × 2.6, and at least two glass facets carry different normals; a 5.0 m
  storefront on the same arc is refused with `opening_oversized`.
- **Move, repeat and remove.** `test_move_repeat_and_remove`: a move keeps the id and shifts the cut; a repeat
  makes the requested copies spaced along the wall with fresh ids; a remove deletes only the named row.
- **Paint scope.** `test_paint_changes_only_the_requested_scope`: a story paint, a perimeter paint and a face
  paint on the same slot resolve face > perimeter > story; the face paint leaves the trim slot at
  `masonry_brick`; an unanchored face paint is refused with `paint_face_missing`; the palette lists the
  winning finish per slot.
- **Authoring round trip.** `test_rows_round_trip_through_authoring_and_json`: opening and paint rows are
  primitive-only, survive `ExteriorAssembly.snapshot_from_authoring`/`authoring_from_snapshot` and a JSON
  round trip, and keep ids, numbers and faces.
- **Module composition.** `test_module_composes_and_describes`: `evaluate` publishes runs, openings, finishes,
  issues, `blocking` and `facade_cents`; `summarize` counts placements and detached rows; `describe_rows`
  returns Type, Size, Sill, Fit and Price as display strings only.

### 5. Interfaces (exact)

```gdscript
# systems/building_editor/features/facade/facade_module.gd
FacadeModule.catalog() -> Dictionary                        # {&"openings": tool rows, &"finishes": tool rows}
FacadeModule.tool_rows(tab_id: StringName) -> Array[Dictionary]
FacadeModule.kind_descriptors() -> Array[Dictionary]
FacadeModule.finish_descriptors() -> Array[Dictionary]
FacadeModule.has_tab(tab_id: StringName) -> bool

FacadeModule.evaluate(story: Dictionary, extra_runs: Array = [], options: Dictionary = {}) -> Dictionary
#   story: {story_id, height, blocks, components, features{openings, finishes}}
#   extra_runs: [{source_id, a, b, bulge, height, thickness}]   (BC3.5 curves, Vector2 plan)
#   options: {facade, finish, base_y, thickness}
#   result: {version, story_id, tab_ids, runs, openings, finishes, issues, blocking, facade_cents,
#            quantities{openings, finishes}}

FacadeModule.summarize(result: Dictionary) -> Dictionary
#   {openings, detached, paint_records, cut_area_m2, glass_area_m2, painted_area_m2, facade_cents}

FacadeModule.describe_rows(descriptor: Dictionary) -> Array[Dictionary]   # {label, value, tone} strings
FacadeModule.money_text(cents: int) -> String                             # "$18,722.50"

FacadeModule.preview_opening(story, request, extra_runs := []) -> Dictionary
FacadeModule.preview_paint(story, request, extra_runs := []) -> Dictionary
FacadeModule.add_opening(story, request, extra_runs := []) -> Dictionary
FacadeModule.move_opening(story, opening_id, request, extra_runs := []) -> Dictionary
FacadeModule.repeat_opening(story, opening_id, request, extra_runs := []) -> Dictionary
FacadeModule.remove_opening(story, opening_id) -> Dictionary
FacadeModule.reattach_openings(story, extra_runs := []) -> Dictionary
FacadeModule.paint(story, request, extra_runs := []) -> Dictionary
FacadeModule.remove_paint(story, paint_id) -> Dictionary
FacadeModule.with_openings(story, rows: Array[Dictionary]) -> Dictionary
FacadeModule.with_finishes(story, rows: Array[Dictionary]) -> Dictionary
```

`add`, `move`, `repeat` and `remove` return `{ok, rows, row, issues, reason, reason_code}` plus
`descriptor`/`outcome` on a placement and `added`/`skipped` on a repeat; `paint`/`remove_paint` return
`{ok, rows, paint_id, issues, reason, reason_code}`; `reattach` returns
`{rows, outcomes, changed, issues, blocking}`. `rows` is the full new bucket: the caller stores it in one
intent, so one edit is one undo entry. `preview` stores nothing: it returns
`{valid, row, descriptor, issues, reason, reason_code}`; `preview_paint` returns
`{ok, changed[], rows, issues, reason, reason_code}`, where each change is `{run_id, face, slot, from, to}`.

Openings result (`evaluate` → `openings`): `rows`, `descriptors`, `issues`, `blocking`, `runs`,
`quantities{count, cut_area_m2, glass_area_m2, panel_area_m2, trim_area_m2, frame_area_m2, cost_cents}`.
Descriptor: `opening_id`, `kind`, `family`, `label`, `shape`, `status` (`placed`/`detached`), `outcome`,
`reason`, `reason_code`, `run_id`, `face`, `valid`, `issues`, `cut`, `panels[]`, `slots`, `quantities`.
A detached row keeps its empty `cut`/`panels` and its blocking issue. Panel: `{slot, corners, normal,
area_m2}`. A descriptor is a plain Dictionary of primitives, rebuilt from the rows on each evaluation;
nothing stores it. BC3.3's `DetailDescriptor` Resource is the pattern to copy if a later wave needs an
editable descriptor with signals.
Finishes result (`evaluate` → `finishes`): `rows`, `faces`, `issues`, `blocking`, `quantities`,
`cost_cents`, `palette`, `base_finish`, `assignments`, `runs`. A face row carries `run_id`, `wall`, `side`,
`face`, `slot`, `finish_id`, `source` (`base`/`story`/`perimeter`/`face`), `gross_area_m2` and `area_m2`.
An invoice row carries `finish_id`, `slot`, `area_m2`, `base_material`, `unit_cents_per_m2`, `cost_cents`;
only a slot set by a paint row has one.

Request keys: `{kind, anchor, width, height, sill, depth, divisions, trim, frame, glass, label}` for an
opening; `{slot, finish_id, scope, anchor, face}` for a paint; `{anchor}` for a move; `{count, spacing_m}`
for a repeat. An anchor row is `{source, source_kind, side, t, face}`, and the stored row also carries
`offset_m` and `witness`.

Issue rows are `{code, severity: &"blocking"|&"advisory", reason, target_id}`; `FacadeModule.evaluate`
adds `tab` when it merges the two tabs.

### 6. Contract requests

1. **Draft feature setter (needed by BC4.1).** The session has no way to write one story's feature bucket
   without `capture()`/`restore()` of the whole draft. Requested, additive:

   ```gdscript
   # systems/building_editor/ExteriorDraft.gd
   func set_story_feature(story_id: StringName, bucket: StringName, rows: Array) -> bool
   ```

   It must sanitize through the same primitive filter as `to_dict()` and mark the draft dirty exactly once.
   Until it lands, the Studio can capture the draft, edit `story["features"][bucket]` in the snapshot and
   restore it as one undo step — correct, but heavier.
2. **Shared mesh winding (note for BC4.2).** `MeshSurfaceSet.add_quad` stores a winding whose
   front face is opposite to the normal it is given, for this engine build (Godot 4.8.beta3, front faces are
   clockwise). Evidence: the same panel quads are invisible from their `normal` side under a default
   `StandardMaterial3D` and appear when the normal is negated or `cull_mode` is disabled; a 20 × 5 m backdrop
   quad committed the same way is invisible while its coplanar strips that face sideways show. Facade
   descriptors publish the true outward normal (correct for lighting), so BC4.2 must draw them with a
   two-sided material (duplicate the shared material and set `cull_mode = CULL_DISABLED`) or the shared
   helper needs its winding fixed. Do not flip the descriptor normals: that would light the cut from inside.

No frozen name, parameter or return type was changed. No edits to `docs/CONTRACT-REQUESTS.md` (integrator owns it).

### 7. Visual check

Windowed, `--write-movie` at 1600 × 900, exit 0. Evidence: `agent-runs/building-creator/wave-3/BC3.2.preview.png`.
A temporary probe scene drew the descriptor panels through `MeshSurfaceSet` (two-sided copies of the shared
materials, see §6.2) and was deleted after the capture; it is not part of the shipped code and the headless
suite never loads it. The shot was taken from the final source state (after the finish-invoice and overlap
fixes).

Observed: five placements from one `evaluate` call — a curved storefront on a 4 m arc whose glass, frame and
trim follow the arc with the mullions normal to the curve; a 1.8 m window; a bay window with its box; a
1.2 m window; and a door. The trim ring sits on the wall face, the frame and glass sit behind it at the
declared depth, and the reveal returns close the cut. The preview log reported 5 openings, 0 detached,
74 panels, 17.95 m² of glass, 228.97 m² painted and 682 275 cents; all five openings read
`placed`/`kept`/`valid`, and the storefront reports `arc == true`.

### 8. Known gaps / remaining work

- Studio wiring (Openings/Finishes tabs, tool, handles, context panel, selection) is BC4.1/BC4.5, not in this
  grant. The module is headless plus the isolated preview.
- The cut is data, not a hole: BC4.2 must subtract `cut` from the wall face (or draw the reveal over it). No
  wall mesh is edited here.
- Curves come in through `extra_runs`; BC3.5 must pass `{source_id, a, b, bulge, height, thickness}`. A bent
  or multi-segment curve is not accepted by this module (one arc per run).
- `repeat_openings` places copies at `spacing_m` along the same wall. A copy that would overlap or leave the
  wall is not placed: it is counted in `skipped` with one `opening_repeat_skipped` advisory, and `ok` is
  false when no copy landed. It does not search for another wall.
- A `split` wall keeps the row on the span that still holds it; moving it to the other span is a manual
  `t` edit.
- Paint covers the four wall slots. Per-opening frame/glass finishes are part of the opening row, not a paint.
- Known debt, not fixed here: `facade_openings.gd` is 1 341 lines and carries row hygiene, placement,
  evaluation, overlap, panel geometry and quantities; `_anchor_for` and the anchor request resolver exist in
  both `facade_openings.gd` and `facade_finishes.gd`, and the quantities key list is written three times.
  A later pass should move the panel geometry to `facade_panels.gd` and put the anchor helpers in
  `FacadeRuns`; the behavior and the tests would not change.
