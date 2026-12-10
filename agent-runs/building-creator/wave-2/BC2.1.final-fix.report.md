# BC2.1 — final fixes: Studio history for authoring settings, lossless legacy save

**Verdict: PASS.** Both findings from the final review reproduced with numbers, both are fixed
inside the BC2.1 write grant, and each has a regression in `tests/test_bc21_studio.gd`. Every
headless gate and both windowed acceptance runs exit 0 on the final tree. No shared contract, no
`project.godot`, no `core/`, no `ui/**`, no Wave 3 path and no acceptance file was touched. No git
operation was run.

## 1. Reproduction (before the fix)

The regressions were written first and run against the unchanged code:
`bash scripts/test.sh bc21_studio` → `test_bc21_studio.gd 314 assertions, 33 failures`, exit 1.

**Finding 1 — authoring settings bypass history (21 failures).** After a save, `set_facade(&"render")`
left `history.is_dirty()` false and added no undo entry. `history.undo()` then returned false, so the
facade stayed `render`, the thickness stayed 0.35 m, the roof stayed `HIP` and the lot stayed
`lot_40x100`. The discard check saw a clean session: `studio.request_close()` closed the Studio and
dropped the edit (`the discard check keeps a changed session open` failed).

**Finding 2 — a clean legacy save is reprojected (12 failures).** Fixture: a valid L-shaped legacy
shell, 12 × 8 m bounding box, 72 m² of floor, one window on the inner run y = 4. On open the session
showed the exact price. `save_to_library()` then wrote the bounding rectangle:

| Measure | Source / Studio | Saved before the fix |
|---|---|---|
| Slab corners | 6 | 4 |
| Footprint | 72.0 m² | 96.0 m² |
| Windows | 1 | 0 |
| Price | 5,198,000 ¢ | 5,980,000 ¢ |

`save_and_place()` handed the same 4-corner, opening-less, 5,980,000 ¢ shell to the place tool. A
genuine nongeometry edit (facade) against the same fixture lost the same data and did not mark the
session dirty.

## 2. What changed

### 2.1 Authoring settings ride the draft history

`systems/building_editor/ExteriorDraftHistory.gd` (BC1.2 file, inside the BC2.1 grant):

- `bind_settings(capture, restore)` (`:120`) binds an optional primitive settings snapshot. Unbound,
  the history behaves exactly as BC1.2: the snapshot is `{}` and never differs.
- Every entry now carries `settings_before` / `settings_after`. `begin_gesture()` captures the
  settings, `end_gesture()` records them, `cancel_gesture()` restores them, and `undo()` / `redo()`
  restore the matching side. `mark_saved()` and `_sync_dirty_from()` compare the settings baseline,
  so a settings-only edit is dirty and an undo back to the saved state is clean.
- `record_settings(before, label)` (`:410`) records one settings-only entry. Successive changes with
  the same label and no draft edit between them merge (`_merge_settings`, `:424`), so one slider drag
  is one undo entry. A settings edit after undo truncates the redo branch instead of merging.
- `_record()` now returns whether it recorded and refuses an entry when neither the draft nor the
  settings changed.

`systems/building_editor/BuildingStudio.gd`, `StudioSession`:

- `set_roof`, `set_facade`, `set_wall_thickness` and `set_lot` (`:380`–`:426`) take the settings
  snapshot, apply the value, reproject, then call `history.record_settings()`. `set_lot` now
  reprojects too, so the projected blueprint's authoring options match the session.
- `_capture_authoring_settings()` / `_apply_authoring_settings()` (`:428`) are the reversible pair:
  roof, facade, wall thickness, lot id, use tag.
- `request_editor_action(&"set_property", …)` routes `roof`, `facade`, `wall_thickness`/`thickness`
  and `lot`/`lot_id` to those setters (`_apply_setting_intent`, `:462`); every other property
  (`title`, `story_height`, `block_rect`, …) still goes to the draft. This is the BC1.4 HUD seam
  already proposed in the BC2.1 report — no new signal, no new key.
- Purely visual controls stay out: `set_isolated`, `set_snap_step` and the Studio's cutaway toggle
  record nothing and never dirty the draft.

### 2.2 A legacy shell stays exact until its geometry changes

`StudioSession` keeps the opened shell (`_source_shell`) and a geometry-only fingerprint of the
draft at open (`_source_geometry`, `_geometry_signature()` `:612`). `_reproject()` first tries
`_reproject_from_source()` (`:584`): while the draft geometry is unchanged it reuses the source copy,
applies the current roof, facade, use tag, title and wall thickness to it, prices it, and keeps the
assembly's issue list. A title or a view change is not a geometry edit, so it does not rebuild.

Consequences:

- A clean Save to Library and Save & Place write the opened shell unchanged: footprint, openings,
  props and price.
- A nongeometry edit (roof, facade, wall thickness, lot, title) persists on the exact shell. Wall
  thickness is written to every wall, so the accepted value reaches the saved `.tres`.
- The first geometry edit hands the shell to the draft, which is the documented legacy boundary
  (see §5).

## 3. Tests added (`tests/test_bc21_studio.gd`, 314 → 326 assertions)

| Test | Covers |
|---|---|
| `test_authoring_settings_are_reversible_and_mark_dirty` (`:499`) | facade, thickness, roof and lot each mark dirty, record one entry, and undo/redo restore the exact value, the exact estimate and the projected options |
| `test_a_slider_drag_merges_into_one_undo_entry` (`:558`) | five thickness steps are one entry; undo returns to the pre-drag value and a clean state |
| `test_a_setting_edit_after_undo_truncates_the_redo_branch` (`:573`) | a settings edit after undo is a new branch, for a different and for the same setting |
| `test_view_controls_stay_out_of_the_draft_history` (`:590`) | isolate and snap record nothing and do not dirty |
| `test_the_discard_check_sees_an_authoring_setting` (`:607`) | the real Studio scene: save, change the roof, `request_close()` keeps the session open |
| `test_a_clean_legacy_save_keeps_footprint_opening_and_cost` (`:660`) | the L fixture: Save to Library and Save & Place keep 6 corners, 72 m², the window and 5,198,000 ¢ |
| `test_a_nongeometry_edit_keeps_the_legacy_shell_exact` (`:697`) | facade + thickness on the L fixture: both persist, the footprint, the window and the price the Studio showed survive |

Fixtures added: `_legacy_l_blueprint()` (valid L, one window on the inner run) and `_bounds_of()`.

## 4. Commands and real results (final tree)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 302 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc21_studio` | `test_bc21_studio.gd 326 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `tests: 32403 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 557 assertions, 0 failures` | 0 |
| `bash tests/acceptance/studio_pointer_acceptance.sh` | `41 checks, 0 failures`, 1600 × 900, `shots/bc21/pointer_studio.png` written | 0 |
| `bash tests/acceptance/studio_placement_acceptance.sh` | `43 checks, 0 failures`, three placements and the undo | 0 |

The pointer run drives real `Input.parse_input_event()` mouse events through `View.gui_input` →
`StudioViewInput` → story-plane hit → `StudioSelection.pick` → `StudioStructureTool`: two blocks, a
standalone wall, a centre move, an east-edge resize, a fence and a half wall. The placement run
opens the real Studio from `BuildingRoot`, saves the stock legacy shell, hands it to
`PlaceBuildingTool`, places three shells on a sculpted slope and undoes the third. Both acceptance
files are unchanged: neither reproduced a failure, so neither needed an edit.

**Sibling gate note.** One full-suite run reported `32403 assertions, 6 failures` while the BC3.5
massing lane was writing `tests/test_bc35_massing.gd` (the script count moved 301 → 302 between
runs). The retry on the byte-stable tree passed `32403 assertions, 0 failures`. No persistent
sibling blocker; no Wave 3 path was read for a fix or edited.

## 5. Remaining gaps

1. **A geometry edit on a legacy shell still rebuilds from the draft.** The draft mirrors a legacy
   slab as its bounding rectangle, so moving a block on the L fixture turns it into a 12 × 8 box and
   drops an opening whose run the rebuild does not reproduce (`carry_openings` matches whole runs
   only). This is the documented legacy→authoring boundary, not the reviewed finding; fixing it
   needs a rectilinear decomposition of the slab into blocks, which is a separate change.
2. **The Studio preview of an opened legacy shell still draws the draft**, i.e. the bounding box, so
   a nonrectangular legacy shell is saved exactly but previewed as its box until the first geometry
   edit. Every stock shell is rectangular, so nothing visible changes for them.
3. **`carry_openings` still matches whole runs.** An opening on a run that is split or moved is not
   re-parameterised onto the new run.
4. **Wall thickness is persisted and reversible but does not change the price.** `BuildingCosts`
   prices wall face area (length × height), not thickness, so a thickness edit is expected to leave
   the estimate unchanged; the tests assert the value and the estimate separately.
5. **A legacy shell has no lot field.** A lot change on an unedited legacy shell marks the session
   dirty but is not written into the legacy `.tres` (the lot only frames the Studio). Authored shells
   persist it through `authoring.options.lot_id`.
6. **The HUD still has no settings surface.** The Studio card remains the only control surface; the
   `set_property` route above is the seam the BC2.1 CR proposal already describes.

## 6. Touched paths

| Path | Change |
|---|---|
| `systems/building_editor/ExteriorDraftHistory.gd` | settings snapshot, `record_settings`, merge rule, undo/redo/cancel/dirty/save integration |
| `systems/building_editor/BuildingStudio.gd` | `StudioSession` setters through history, settings capture/apply, `set_property` route, legacy source preservation |
| `tests/test_bc21_studio.gd` | 7 test methods, 2 fixtures, 1 bounds helper (314 → 326 assertions) |
| `agent-runs/building-creator/wave-2/BC2.1.final-fix.report.md`, `.done` | this report and the marker |

Not edited: `project.godot`, `core/**`, `ui/**`, `docs/CONTRACT-REQUESTS.md`, `skills/**`,
`tests/acceptance/**`, `systems/building_editor/features/**` and every other Wave 3 path. No git
command was run.
