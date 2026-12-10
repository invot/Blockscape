# Wave 4 review — template persistence and parcel transactions (BC4.3 + BC4.4)

Reviewer run, independent of the implementation agents.
Worktree: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `1750f08`
plus the uncommitted Wave 4 tree. No commit, no tag, no nested agents.
`D:/projects/Blockscape` was not touched.

Scope: BC4.3 (variant, colorway and template persistence) and BC4.4 (move and reshape drawn
parcel lines), reviewed together because BC5.1 will compose the two: a template design placed on
a lot whose boundary is being changed. The review drove the real serializers, the real
`ParcelManager`, the real `ParcelTool`, the real `ParcelRoot` Lots entry and the real
`ServiceLocator` policy seam. Product source and tests were read-only.

Verdict: **NOT READY for BC5**. The happy paths are solid: a template with two variants, a parked
custom opening layout and two colorways survives a two-process Resource round trip; an occupied
parcel moves and reshapes with its buildings, IDs, associations and protection intact; stale plans
refuse; the real Lots entry arms the tool. But the first template write after a restart reuses the
loaded record's ids: `save_copy` reuses the source `template_id`, and `add_variant` /
`add_colorway` write a duplicate id into the `.tres` and leave the template unusable. Separately,
a clockwise boundary proposal commits and then cannot be undone, `ParcelBoundaryEdit.apply()` does
not revalidate a building moved by an earlier composite step, and a refused
`ParcelManager.apply_boundary_polygon()` still replaces the lot outline. The lane suites pass and
do not cover these cases.

---

## 1. How it was run

| Check | Command | Observed | Exit |
|---|---|---|---|
| Parse gate | `bash scripts/check.sh` | `check: 320 scripts, 0 parse failures` (320 includes 4 throwaway probes) | 0 |
| BC4.3 suite | `bash scripts/test.sh bc43_templates` | 217 assertions, 0 failures | 0 |
| BC4.4 suite | `bash scripts/test.sh bc44_boundaries` | 230 assertions, 0 failures | 0 |
| Architecture | `bash scripts/test.sh architecture` | 573 assertions, 0 failures | 0 |
| Full suite | `bash scripts/test.sh` | **33 934 assertions, 2 failures** | **1** |
| Template save | `APPDATA=<temp> godot --headless --path . res://.review-probe/tl/templates_save.tscn -- <stamp>` | `SAVED bp=bp_rev43_<stamp> tmpl=tmpl_1 … parked_width=2.40` | 0 |
| Template reload | `APPDATA=<same temp> godot --headless --path . res://.review-probe/tl/templates_reload.tscn -- <stamp>` | 60+ checks, all pass; 12 defect observations confirmed | 0 |
| Lots probe | `APPDATA=<same temp> godot --headless --path . res://.review-probe/tl/lots_probe.tscn` | real Lots entry + 7 scenarios; 3 defects confirmed | 0 |

The two template runs are separate Godot processes, so the reload reads the `.tres` from disk; the
reader never sees the writer's memory. Both processes used one isolated `APPDATA` directory, so
`user://` never touched the player's library, then the directory was deleted. The full-suite
failures are the known BC4.2 hip/mansard winding assertions, not these lanes:

```
FAIL  test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no hip triangle faces down: got 4, want 0
FAIL  test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no mansard triangle faces down: got 14, want 0
```

---

## 2. What works (verified)

### BC4.3 — template, variants, colorways, stock, invalid selections

The fixture: `Review Terrace`, roof GABLE / facade brick, one 8 × 6 story with one 1.2 m window;
a second variant `Render hip` (HIP / render); variant 1 switched to custom, the window resized to
2.4 m, then switched back to `shared` so the custom map is parked; colorway `Default` (no slots)
and `Slate` (`wall_field`/`trim` = `masonry_block`, `frame_timber`, `glass_clear`). Saved under
`bp_rev43_<stamp>`, record `template_id=tmpl_1`, variants `var_1`/`var_2`, colorways `cw_1`/`cw_2`.

- **Resource round trip.** `BlueprintLibrary.load_blueprint()` in a fresh process returns the
  authoring block, the record, both variants and both colorways; the 2.4 m row is still parked
  while `layout` is `shared`. Switching the loaded template to `custom` resolves 2.4 m; switching
  back resolves 1.2 m and the parked 2.4 m row stays.
- **Two variants share the plan.** Equal `story_ids`, equal `heights`, equal slab, equal wall count
  and endpoints. Roof and facade differ (GABLE/brick vs HIP/render). Each resolve is an independent
  deep copy: mutating one does not touch its sibling or the stored resource.
- **Colorways remap named slots only.** Within a variant, the two colorways share the geometry
  signature and the slab; `Slate` writes two paint rows, restyles the opening frame, and its
  `wall_field` base material drives the priced facade to `concrete`. A colorway changes the
  blueprint value (`signature`) but not the shape.
- **Missing and malformed input.** Unknown template → `blueprint_missing`; unknown variant →
  `variant_missing`; unknown colorway → `colorway_missing`; legacy stock shell → `template_missing`;
  a malformed record → `template_malformed`. A refusal carries `blueprint: null`.
- **Invalid selections do not persist.** An invalid variant or colorway is refused and the stored
  `selected` pair is unchanged. A valid selection persists; an empty resolve uses it.
- **Stock collisions.** A save under `stock_terrace` is refused with `stock_locked`; the stock is
  not shadowed and its price (10 413 800 cents) is unchanged. `save_copy` writes a fresh blueprint
  id and the requested copy name and leaves the source selection alone.
- **Rename by blueprint id.** `rename_template(bp_id, …)` persists; the browse row sees the new name.

### BC4.4 — occupied parcel, stale guards, undo/redo, save

The fixture: `lot_a` 20 × 20 at the origin, commercial, density 1, subdivision `sub_1`,
provenance `frontage`, `bld_a` (6 × 6 at 4,4; protected manual; 30° basis at (5,3,5)) and `bld_b`
(4 × 4 at 12,12), `lot_b` at 40,0, and a fake road edge at `y=-5` (frontage within 30 m).

- **Real Lots entry.** `ParcelRoot.tscn` instantiated with the autoloads present, `GameState` set to
  `BUILD`, then `EventBus.action_requested.emit(&"tool:parcel", null)`: `ToolService` arms the real
  `ParcelTool` (`tool_id=parcel`, label `Lots`), and the options row is exactly
  `[Marquee, Polygon, Frontage, Erase, Move, Reshape]`. The root's `ParcelManager` starts empty.
  This was headless; see §7.
- **Pure plan vs mutation.** Preparing the move leaves the manager revision, the live polygon and
  both building transforms unchanged. `plan.apply()` yields exactly `plan.get_after_polygon()` and
  the revision the plan recorded. Staging and resolving never write the lot.
- **Occupied move.** A move that leaves `bld_a` outside the new outline reports one `outside_parcel`
  advisory and no blocker. After commit: `bld_a`/`bld_b` keep their transforms and ids,
  `move_calls=0`, the lot keeps `lot_a`, commercial, density 1, `sub_1`, `frontage`, the lock, and
  the association/protected lists. The spatial index follows the outline.
- **Undo/redo.** One gesture is one `parcel_boundary` entry; undo restores the outline, redo
  re-applies it; the building transforms are untouched by both. The inverse edge and corner
  reshapes through `ParcelTool` also commit one entry each and undo exactly.
- **Stale guards.** A plan whose revision moved between staging and apply refuses; a stale command
  is not pushed; an `expected_revision` older than the manager reports `stale_target`; a removed lot
  comes back as a `stale_target` plan and cannot apply. The tool's press→release guard also refuses
  when another lot is touched mid-gesture, with no undo and the outline intact.
- **Neighbours and roads.** A neighbour-parcel overlap blocks; sharing an edge is legal; covering
  the asphalt band blocks; a lot far from the only street gets the `no_site_access` advisory; a
  neighbour building blocks; the refusals leave the lot untouched.
- **Advisory gate.** A strict plan (`allow_advisories` off) with one `outside_parcel` advisory has
  `can_apply=false` and `apply()` returns false; acknowledging that code opens the gate. A code that
  was not raised changes nothing.
- **Save/load.** `save_state().save_version == 2`; a new manager loads the moved lot with its
  polygon, id, zone, density, provenance, lock, associations and protected subset; `save -> load ->
  save` is unchanged. The building registry is not part of this section and is not modified.
- **Invariants.** One undo entry per gesture; the lane suite pins one `command_committed` and no
  nested commit. The plan costs 0; no `res://` write, no stock shadow, no product file changed.

---

## 3. Defects

### D1 (blocker) — the first template write after a restart reuses loaded ids

**Input**: save `Review Terrace` in process A, then in process B (fresh `Ids` counters) call
`BlueprintLibrary.save_template_copy()`, `add_template_variant()` or `add_template_colorway()`.

**Observed** (reload process):

```
DEFECT CONFIRMED  copy_reuses_the_source_template_id :: got tmpl_1, source tmpl_1
DEFECT CONFIRMED  add_colorway_after_reload_persists_a_duplicate_colorway_id ::
                  ok=true validate=template_bad_colorway ids=["cw_1", "cw_2", "cw_1"]
DEFECT CONFIRMED  add_variant_after_reload_persists_a_duplicate_variant_id ::
                  ok=true validate=template_bad_variant ids=["var_1", "var_2", "var_1"]
DEFECT CONFIRMED  two_stored_variants_share_var_1
DEFECT CONFIRMED  the_template_becomes_unusable_after_the_late_add :: template_malformed
DEFECT CONFIRMED  the_next_write_refuses_the_corrupt_record ::
                  code=template_bad_variant reason=Two variants share the id 'var_1'.
```

**Why**: `Ids.next()` counters are process-local (`core/ids.gd:11`). `Ids.observe()` exists for
exactly this case (`core/ids.gd:27`, and `ParcelManager.load_state` calls it at
`systems/zoning/ParcelManager.gd:387`), but no template load path observes the record's
`template_id`, `variant_id`, `colorway_id`, opening or attachment ids. `TemplateLibrary._load()` /
`_find_blueprint()` (`systems/building_editor/features/templates/template_library.gd:339`) read the
record without observing it. After a restart the first `Ids.next("tmpl")` is `tmpl_1`, the first
`Ids.next("var")` is `var_1`, the first `Ids.next("cw")` is `cw_1` — the same ids the file already
contains.

`TemplateSchema.add_variant()` (`template_schema.gd:605` → `_new_variant`, `:675`),
`add_colorway()` (`:589`), `duplicate_variant()` (`:650`) and the opening remint (`:703`) mint ids
without checking the loaded record. `TemplateLibrary._persist()` (`:380`) then saves the changed
record through `BlueprintLibrary.save_user()`, which validates the *blueprint* but not the template
record (`BuildingBlueprint.validate()` ignores the `authoring["template"]` key). So the duplicate is
written, not refused. The next schema read catches it (`template_bad_variant`), and every later
write refuses until a human repairs the file.

The first `bp` mint after a restart is also `bp_1`; `BlueprintLibrary.save_user()` overwrites an
existing `user://blueprints/bp_1.tres`. The probe deleted its copy, so this was not exercised
against a pre-existing file, but the code has no existence guard. Treat it as the same blocker: a
copy saved after a restart can replace an unrelated player blueprint.

**Impact**: BC5.3/BC6.1 add variants and colorways after the player restarts. Today that corrupts
the template in one click and makes it unresolvable. A `save_copy` gives two files one identity, and
`resolve_template(template_id)` then returns whichever file the directory scan finds first.

**Fix direction**: observe every id in the loaded record (template, variants, custom/shared opening
rows, attachments, colorways) in `TemplateLibrary._load`/`_find_blueprint`/`list_templates`, and
re-run `TemplateSchema.validate()` on the transformed record inside `_persist` (or in each mutator)
before saving, so a collision becomes a refusal, not a corrupt file. `save_copy` must also avoid an
existing `bp` path.

### D2 (major) — a write by the published template handle forks the file

**Input**: on the saved template, call `BlueprintLibrary.rename_template(tmpl_1, "Forked by handle")`
— the other handle the browse row publishes.

**Observed**:

```
DEFECT CONFIRMED  rename_by_template_handle_accepts
DEFECT CONFIRMED  write_by_template_handle_creates_a_second_file :: user://blueprints/tmpl_1.tres
DEFECT CONFIRMED  write_returns_the_template_id_as_a_blueprint_id :: tmpl_1
DEFECT CONFIRMED  original_file_keeps_the_old_name :: Review Terrace
DEFECT CONFIRMED  two_library_rows_share_one_template_id :: 2
DEFECT CONFIRMED  handle_now_resolves_the_fork :: tmpl_1
```

**Why**: `_find_blueprint()` accepts the record's `template_id` through the scan
(`template_library.gd:339`), but `rename()` / `select()` / `add_variant()` / every mutator persist
with `_persist(..., template_id)` (`:172`, `:191`, `:254`, `:276`). `_persist()` forces
`stored.id = forced_id` (`:385`), so the file is written under `tmpl_1`, not under the source
blueprint id. The original `.tres` is untouched and now holds the old name; two files carry the same
`template_id`. `list_templates()` returns two rows for one template.

The stock check has the same handle problem: `_stock_refusal(template_id)` asks
`BlueprintLibrary.is_stock_only()` about the handle, not about the loaded blueprint. No stock
template exists in this tree yet (BC5.5), so the bypass is not reachable today; it becomes reachable
as soon as a stock template ships with a record.

**Impact**: BC4.3's own contract says `template_id` is a browse handle. BC6.1 that keeps the row's
`template_id` and calls `select_template(row.template_id, …)` forks the design on every click. The
old file stays, the new file wins the handle, and selection/resolve can disagree depending on which
id the caller passes.

**Fix direction**: a write must load the record, use `loaded["blueprint"].id` as the forced id, and
keep the `template_id` only inside the record. `_stock_refusal` must check the loaded blueprint id.
`_find_blueprint` should return the blueprint, not just accept the handle.

### D3 (major) — a clockwise boundary proposal commits and then cannot be undone

**Input**: `lot_a` 20 × 20; prepare `ParcelBoundaryEdit` with a clockwise but valid square
`(10,10), (10,30), (30,30), (30,10)`; commit `plan.to_command()`; press undo once.

**Observed**:

```
DEFECT CONFIRMED  clockwise_plan_is_valid
DEFECT CONFIRMED  clockwise_command_commits
DEFECT CONFIRMED  stored_array_differs_from_the_staged_array
DEFECT CONFIRMED  clockwise_undo_is_refused_after_a_successful_commit :: undo=false undo_count=1
DEFECT CONFIRMED  the_refused_undo_leaves_the_plan_applied
```

The lot geometry is the candidate (400 m²), but the stored array is the CCW-normalized one. `undo()`
returns false, the command stays on the undo stack, and the plan thinks it is still applied.

**Why**: `ParcelBoundaryEdit.prepare()` stores the caller's array verbatim
(`systems/zoning/ParcelBoundaryEdit.gd:91`). `ParcelManager.apply_boundary_polygon()` calls
`ZoneParcel.assign_polygon()`, whose `_clean()` ends in `Geom2D.to_ccw()` (`data/ZoneParcel.gd:237`,
`:251`), which reverses a clockwise outline. `revert()` then requires exact array equality with
`after_polygon` (`ParcelBoundaryEdit.gd:355`) and refuses. The same failure exists for any cleaning
difference: a vertex closer than 0.05 m is dropped, and the recorded array no longer matches. The
`ParcelTool` today always feeds a CCW parcel outline, so the real drag passes; BC5.1 can hand
`prepare()` any simple polygon, as this probe did.

**Fix direction**: normalize once in `prepare()` (same `_clean`/CCW rule as the manager) and use
that array for the policy, `after_polygon` and `revert()`. Or make `revert()` compare the cleaned
form. A plan must never record an array the manager will not store.

### D4 (major) — the composite plan does not revalidate a building moved after staging

**Input**: stage a move of `lot_a` while `bld_a` is inside it; then move `bld_a` in the building
registry so its footprint overlaps `lot_b`; then apply the staged plan. The parcel revision is not
bumped by the building move.

**Observed**:

```
DEFECT CONFIRMED  a_fresh_plan_after_the_building_move_blocks ::
                  ["outside_parcel", "overlaps_neighbor_parcel"]
DEFECT CONFIRMED  the_stale_plan_applies_without_revalidating_the_building
```

A fresh plan prepared after the building move is correctly blocked by
`overlaps_neighbor_parcel`. The plan staged before the move applies without any re-evaluation, so
the city ends with a building on the neighbour lot.

**Why**: `apply()` (`ParcelBoundaryEdit.gd:325-343`) checks only the exact `before` polygon and, on
the first apply, the manager revision. The building/road/neighbour data is a snapshot taken by
`prepare()`; `apply()` never calls the policy again. A building move through `BuildingRegistry`
does not touch `ParcelManager.get_revision()`. This is exactly the order BC5.1's composite will use:
stage the lot edit, move the buildings, apply the lot.

**Impact**: the BC5 transaction seam cannot guarantee "occupied parcel stays legal" by ordering the
boundary edit last, because the plan's building snapshot is already stale.

**Fix direction**: either re-prepare after any building/road change in the composite, or add a
`reevaluate()`/`apply(options)` hook that re-runs `BuildingLotPolicy.evaluate_boundary()` with
fresh `buildings`/`roads`/`neighbors` immediately before the write. Keep the exact-polygon and
revision guards; add the snapshot freshness check.

### D5 (major) — a refused `ParcelManager.apply_boundary_polygon()` still changes the lot

**Input**: `manager.apply_boundary_polygon(&"lot_a", tiny_triangle)` where the triangle has area
0.005 m².

**Observed**:

```
CHECK PASS        a_sub_20_m2_outline_is_refused
DEFECT CONFIRMED  the_refused_apply_still_replaced_the_polygon :: area=0.005000
DEFECT CONFIRMED  the_refused_apply_bumped_no_revision
```

The call returns false, but the lot now holds the 0.005 m² triangle and the revision did not move.

**Why**: `apply_boundary_polygon()` assigns first (`systems/zoning/ParcelManager.gd:224`) and checks
the `MIN_AREA_EPSILON` floor afterwards (`:226`). The false path returns without restoring the old
polygon. The class comment says a false return "changes nothing"; it does not. The
`ParcelBoundaryEdit` path is protected by the policy's `lot_too_small` blocker, so this is not
reachable through a plan, but it is reachable for BC5.1 calling the manager directly.

**Fix direction**: validate the candidate before assigning (area and simplicity), or keep a
snapshot and restore on every false path. A refused mutation must be a no-op, or rollback in the
composite is impossible.

---

## 4. The BC5 transaction seam

### What BC4.4 gives BC5.1

```gdscript
static func prepare(manager, parcel_id, proposed_polygon, options = {}) -> ParcelBoundaryEdit
func is_valid() -> bool                  # no blocking issue
func can_apply() -> bool                 # no blocking and no unacknowledged advisory
func acknowledge(codes: Array[StringName]) -> void
func apply() -> bool                     # changes the live lot; never commits
func revert() -> bool                    # puts the recorded outline back; never commits
func to_command() -> EditorCommand       # inner Command, cost 0, no nesting
func to_dict() -> Dictionary             # kind "parcel_boundary", id, edit, before, after, revision
```

The shape is usable for a composite: `prepare` is pure, `apply`/`revert` do not touch
`CommandStack`, the cost is 0, and the command can sit inside `begin_group()`/`end_group()`. The
occupied-move probe confirms IDs, transforms, associations, protection and provenance survive
apply/revert/undo/redo and a save round trip.

### What BC5.1 must not assume

| Assumption | Reality |
|---|---|
| `apply()` re-checks the building/road snapshot | **No** (D4). Only the exact `before` polygon and, on the first apply, the revision. Re-prepare after moving buildings, or add revalidation. |
| a false manager return changes nothing | **No** (D5). The polygon is already replaced. Snapshot and restore, or fix `apply_boundary_polygon`. |
| `revert()` always reverses `apply()` | **Only if the array is exactly what the manager stored** (D3). Normalize before staging. |
| `allow_advisories: true` is the composite gate | **No.** It bypasses the strict acknowledgement gate the tool uses for a direct drag. The composite should leave it off and call `acknowledge()` / pass `acknowledged`. |
| a locked lot cannot move | **It can.** `locked` only stops automatic replacement. BC5.1 must decide whether a protected lot's outline may be edited manually, and say so in the quote/confirmation. |
| `to_dict()` is enough to replay the composite | **No.** It has the two outlines and the revision, not the building footprints, roads or acknowledged codes. A save/replay of a composite lot edit must store its own snapshot or re-prepare from live data. |
| undo order is safe inside a group | Only if no later member edits the same polygon. `CommandStack` undoes newest first; a member that touches the lot before the boundary command can make `revert()`'s exact-array test fail. |

Recommended composite shape: stage all building/relocation steps first; **prepare the boundary plan
last**, with fresh building/road data; `begin_group`; move buildings; apply the plan; `end_group`;
on any failed member, roll back in reverse order and restore the manager snapshot the composite
took before the first write. Keep the plan's cost at 0; price the whole transaction elsewhere.

### Template seam for BC5.3 / BC6.1

- Use the **blueprint id** (`row.blueprint_id`) for every write until D2 is fixed. Passing the
  published `template_id` forks the file.
- After any restart, the **first** copy/variant/colorway write collides with the loaded ids (D1).
  Do not expose those actions to the player until `Ids.observe` (or a scan) is added and `_persist`
  re-validates the transformed record.
- `resolve_template()` accepts both handles and is stable; only writes are unsafe.
- A copy currently shares the source `template_id`; an id-keyed cache or selection store that keys
  on `template_id` will collapse the two files.

---

## 5. Reproduce

```bash
cd D:/projects/Blockscape-creator

# The four gates (isolated user:// so a sibling run cannot collide)
ISO="$(mktemp -d)"; export APPDATA="$(cygpath -w "$ISO")"
bash scripts/check.sh                          # 0
bash scripts/test.sh bc43_templates            # 217/0
bash scripts/test.sh bc44_boundaries           # 230/0
bash scripts/test.sh architecture              # 573/0
bash scripts/test.sh                           # 33 934/2, exit 1 (BC4.2 hip/mansard)
rm -rf "$ISO"
```

Template probes (two processes; one stamp; one isolated `APPDATA`):

```bash
STAMP="$(date +%s)"
APPDATA="$WIN_ISO" godot --headless --path . res://.review-probe/tl/templates_save.tscn -- "$STAMP"
APPDATA="$WIN_ISO" godot --headless --path . res://.review-probe/tl/templates_reload.tscn -- "$STAMP"
```

Lots probe:

```bash
APPDATA="$WIN_ISO" godot --headless --path . res://.review-probe/tl/lots_probe.tscn
```

The probes were deleted after the run; `.review-probe/tl/` was the only throwaway tree.

**Shortest manual reproductions**

1. **D1**: save a template, restart the game, add a variant or colorway. Inspect the `.tres`: two
   rows share `var_1` / `cw_1`; the next write says "Two variants share the id".
2. **D2**: browse row has `blueprint_id` and `template_id`; call `rename_template(template_id, "x")`.
   A second `user://blueprints/<template_id>.tres` appears; the original keeps the old name.
3. **D3**: `ParcelBoundaryEdit.prepare(manager, id, clockwise_square)`, commit, `CommandStack.undo()`.
   Undo returns false and the lot stays moved.
4. **D4**: stage a lot move, move an associated building onto the neighbour lot, apply the plan.
   A fresh plan would report `overlaps_neighbor_parcel`; the staged one applies.
5. **D5**: `manager.apply_boundary_polygon(id, tiny_triangle)` returns false but the lot is now
   the tiny triangle.

---

## 6. Probe result summary

| Area | Checks | Result |
|---|---|---|
| Template .tres round trip, parked custom openings | 11 | PASS |
| Two variants share plan/heights; roof/style differ | 14 | PASS |
| Colorway slots, paint, frame/glass, shape neutrality | 14 | PASS |
| Invalid template/variant/colorway/legacy/malformed | 10 | PASS |
| Invalid selection does not persist; stored selection resolves | 6 | PASS |
| Stock save refusal, no shadow, price unchanged | 5 | PASS |
| Copy save and source isolation | 4 | PASS (identity defect D1) |
| Rename by blueprint id | 2 | PASS |
| Real Lots entry and modes | 9 | PASS |
| Occupied move: staging, apply, association/lock/transform/ID | 18 | PASS |
| Undo/redo and save → load → save | 12 | PASS |
| Neighbour/road/stale/tool stale guard | 20 | PASS |
| Clockwise proposal and undo | 6 | **1 defect (D3)** |
| Composite building move and revalidation | 4 | **1 defect (D4)** |
| Refused manager apply is a no-op | 3 | **1 defect (D5)** |

---

## 7. Not checked

- **No windowed OS-mouse drag.** The real `ParcelRoot` Lots entry was loaded headless and armed by
  the real `EventBus` action; the pointer events in the tool scenarios are synthetic
  `InputEventMouseButton`/`InputEventMouseMotion` pushed to `handle_pointer`, as in
  `tests/test_bc44_boundaries.gd`. The real acceptance ("press Build, press Lots, drag, Ctrl+Z")
  still needs the integrator's windowed run.
- **No Templates UI.** BC6.1 owns the tab; this review exercised the BC4.3 API only.
- **No stock template.** BC5.5 has not shipped one, so the handle-bypass of the stock lock (D2's
  second half) is a forward risk, not a reproduced failure.
- **No mesh/visual inspection.** Geometry was checked by slab, wall endpoints, ids and signatures;
  no camera frame was rendered.
- **No performance measurement.**
- The full-suite 2 failures belong to BC4.2's hip/mansard winding work; they are not in these lanes.

---

## 8. Files written by this review

- `agent-runs/building-creator/wave-4/BC4.templates-lots.review.md` (this file)
- `agent-runs/building-creator/wave-4/BC4.templates-lots.review.done`
- `.review-probe/tl/` (3 probe scripts, 3 probe scenes) — created for the run, deleted after it.

No product file, test file, `project.godot`, `core/` file or another lane's file was edited. No
commit, tag, stash, push or nested agent.
