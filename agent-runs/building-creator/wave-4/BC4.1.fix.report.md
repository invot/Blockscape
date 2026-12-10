# BC4.1 fix — Studio session wiring against `BC4.studio-hud.review.md`

- Lane B · wave 4 · tree `D:/projects/Blockscape-creator`, branch
  `codex/building-creator` at `1750f08` plus the uncommitted Wave 4 tree.
- Scope: review defects D1, D1b, D2, D3, D4, D5, D8 and D9 on the session side,
  verified from the real `Main` scene and the real `Build → Studio` entry.
- Result: every in-scope session defect is fixed and gated, and the windowed
  probe passed every check. D6, D7 and the D5 rendering read stay with BC4.5;
  this lane did not touch HUD files. A post-audit pass found one real
  story-scoping risk in the D2 recovery actions; it is fixed and covered by a
  new regression test.
- No commit, no tag, no push, no nested implementation agent.

## 1. What changed

### D1 — the combined catalog reaches the HUD

`StudioSession.get_editor_snapshot()` now publishes one merged `snapshot.catalog`:
the pinned BC2.1 structure rows first, then every descriptor from
`StudioFeatureTools.catalog()` for Roofs, Openings, Finishes, Details and Site.
The old `feature_catalog` key is kept for existing BC4.1 consumers.

The static `StudioSession.catalog()` is unchanged: five structure rows and empty
later tabs. BC2.1 direct readers keep that shape. `tests/test_bc41_tools.gd` pins
both shapes, and `tests/test_bc21_studio.gd` now asserts the integrated snapshot
instead of the old five-row snapshot.

### D1b — the tool keeps its name on a tab switch

No BC4.1 file was needed. `CreatorCatalog.entry_with_tab()` and the BC4.5 HUD now
find the armed row in its own tab. The windowed probe armed Block, switched to
Roofs through the real HUD, and read `Block` in the top bar.

### D2 — a genuinely detached opening is actionable

`StudioFeatureTools.detached_openings()` now reads the evaluated
`FacadeModule` descriptors, not the stored row `state` (which stays `placed`).
`context_rows()` publishes one `remove_opening` row per detached opening with
`payload.opening_id`, plus the existing recovery row.

`StudioSelection` adds `anchor_blocked`, `anchor_reason` and `actions` to a
block, component or story selection when the evaluated assembly reports a
detached opening. The actions are `reattach_anchor` and
`remove_anchor:<opening_id>`. The remove id carries the opening because the HUD
sends only the selected object. `StudioSession` accepts `selection_action` and
parses the id; both actions go through the existing gesture path, so each is one
undo entry.

The recovery actions are scoped by the selection's story, not by the active
story or the cached gesture story. `remove_opening()` and `recover_anchors` take
`payload.story_id`, read that story's rows and write that same story's bucket.
`_candidate_with_story_bucket()` now resolves its target explicitly. This closes
an audit finding: after a story switch, or on a reopened draft whose gesture
cache was empty, the old path could read one story and write another, or refuse
a valid removal with "changed nothing". The context rows also carry `story_id`,
so the HUD's `feature_action` path is scoped too.

### D3 — swatch and paint scope stamp the row

The finish tools publish two controls, `finish` and `paint_scope` (options
`face`, `perimeter`, `story`). `set_property finish` arms that finish tool,
selects its tab and sets the control; `set_property paint_scope` uses the normal
control path. `_paint_request()` reads `finish` and `paint_scope` from the live
controls, and the stored row carries both.

`_select_finish()` keeps the chosen scope when the player changes swatch. A
swatch clicked from another tab starts from the catalog default, because only the
finish tool owns the scope control.

### D4 — invalid and ready state are published

The snapshot now carries `tool_state` (`status`, `reason`) and `tool_hint` (one
dynamic line). The order is: geometry lock → feature readiness → last refusal →
blocking draft issue → ready. A feature tool that needs a wall face is `blocked`
on a story with no runs. A valid tool on a draft with blockers is `warning`, never
`Ready`. A refused press is `blocked` with the refusal reason. A clean tool is
`ready`.

### D5 — context and live controls are published for the HUD

The session already published `feature_context` and `feature_controls`; the BC4.5
HUD now renders them. The context rows carry `action` and `payload`; the HUD
sends `feature_action` with both. `feature_controls` carries the live value of
every control, so the strip shows what the next gesture uses. The windowed probe
pressed the HUD's `Action_remove_opening` button and the session removed that
opening.

### D8 — the legacy column hides with the fallback chrome

`BuildingStudio._chrome` now includes the whole `Panel` node. When the HUD is
bound, `_set_chrome_visible(false)` hides the title, hint, fallback cost block and
the legacy settings column. With no HUD bound the same method restores the whole
legacy entry path.

### D9 — the district camera does not pan behind Studio

`RTSCamera3D._process()` skips the pan poll while its own world SubViewport has
`gui_disable_input` set. `BuildingRoot` already sets that flag for Studio and
clears it on close. The camera keeps damping its last target, so closing restores
panning with no saved camera state. This is the one file outside the named list;
the task grants it explicitly.

## 2. Files

| File | Change |
| --- | --- |
| `systems/building_editor/BuildingStudio.gd` | merged `catalog`, `tool_state`, `tool_hint`, `set_property finish`, `selection_action`, `Panel` chrome, scope-preserving `_select_finish` |
| `systems/building_editor/StudioFeatureTools.gd` | finish controls, paint stamp, evaluated detached openings, remove-opening op, readiness, stale-refusal clear |
| `systems/building_editor/StudioSelection.gd` | blocked-anchor fields and actions on block/component/story selections |
| `systems/interaction/RTSCamera3D.gd` | district-input guard, granted exception |
| `tests/test_bc41_tools.gd` | merged catalog, swatch/scope stamp, detached fixture and actions, story-scoped recovery, tool state, chrome, camera; 349 assertions |
| `tests/test_bc21_studio.gd` | 8-line integration assertion update (test-only, outside the named grant): the snapshot now has 11 structure rows and non-empty Wave 3 tabs |
| `agent-runs/building-creator/wave-4/BC4.1.fix.report.md` | this file |
| `agent-runs/building-creator/wave-4/BC4.1.fix.done` | one line |

`tests/test_bc21_studio.gd` was changed only because its pinned snapshot shape
became false with D1. The old BC2.1 shape is still pinned in
`tests/test_bc41_tools.gd`, and no BC2.1 product file changed. No file under
`ui/` was edited.

## 3. Gates

Run from the repo root on the final tree.

| Command | Result | Exit |
| --- | --- | --- |
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc41_tools` | `test_bc41_tools.gd 349 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc21_studio` | `test_bc21_studio.gd 388 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34 503 assertions, 0 failures` — OK | 0 |

The two known `test_building_math.gd` winding failures from the review are gone:
the BC4.2 fix corrected the downward-face helper. The full run above is the
final tree. It also re-ran `test_architecture.gd` (576/0), `test_bc21_studio.gd`
(388/0) and `test_bc41_tools.gd` (349/0) inside the same process.

## 4. Windowed evidence

Command (the probe was temporary and is deleted):

```
"$(bash scripts/godot.sh)" --path . res://.fix-probe/probe.tscn
```

The probe loaded `res://scenes/Main.tscn`, opened Studio with
`EventBus.action_requested(&"edit_shell", null)`, and used the real host and HUD.
It printed `FPROBE TOTAL fails=0` and exited 0. The checks:

- Studio opened; the host was bound; the real `Panel` column was hidden.
- `snapshot.catalog` had rows on Roofs (10), Openings, Finishes, Details and
  Site; `feature_catalog` was still present.
- The Roofs tab showed its tile; the top bar kept `Block` after a Roofs switch.
- An Exterior Details tool on an empty story showed
  `Blocked: Point at a wall face on the active story.`; `tool_hint` was
  `Point at a wall face on the active story.`
- An armed finish showed 11 swatches in the real strip.
- The district camera moved 0.000 m while W was held for 30 frames with Studio
  open, and 3.860 m after close.
- The 12 × 4 block + window + crossing block fixture reported
  `anchor_blocked` and a `remove_anchor:` action.
- The real HUD's `Action_remove_opening` button removed the opening and made one
  undo entry.
- `selection_action` removed the opening and made one undo entry.
- `set_property finish` and `set_property paint_scope` were accepted; the armed
  finish and both live control values were `finish` and `perimeter`.

No screenshot was saved. The checks above are printed probe output, not a visual
review.

## 5. Limits and handoffs

- **D6 and D7 stay with BC4.5.** This lane did not edit the side panel or the
  viewport-to-layout path, and the probe did not use a 20-story draft or resize
  the window. The review assigns both to the HUD lane.
- **D1b is a BC4.5 fix.** The session publishes the merged rows; the HUD lookup
  change is not in this lane's grant. It passed in the windowed probe.
- **D5 rendering is a BC4.5 fix.** The session publishes `feature_context` and
  `feature_controls`; the HUD now renders them. The probe exercised the real
  context button and the real swatch strip. `settings` and `massing` are still
  published but no current HUD file reads them; the HUD uses equivalent rows.
  That read path belongs to BC4.5.
- **Open follow-ups from the audit, not fixed here.** The HUD can show both
  `selection.actions` and the `feature_context` anchor row for one opening (two
  Remove buttons). The HUD paint-scope chip can keep the old value after a
  cross-tab swatch click. `StudioSelection` and `StudioFeatureTools` evaluate
  detached openings with slightly different options. All three are HUD-side or
  shared-helper cleanups, outside this lane's write grant.
- The existing `bc21_studio` suite covers selection and story retention through
  tab switches, hotkeys and cancel; it is green. The new edits do not touch that
  path.
- The probe used synthetic `Input.action_press` for W; it did not use a real
  keyboard. No gamepad or touch check was made.

## 6. Post-audit change

One audit pass ran after the report was first written. It found that the D2
recovery actions were not story-scoped: `remove_opening()` read the active story
but wrote through the cached `_story_id`, and `_selection_action()` ignored
`payload.story_id`. That could refuse a valid removal on a reopened draft, or
write one story's rows into another after a switch.

Fixed: `remove_opening()` and `_op_recover_anchors()` take a story id, read it
and pass it to `_candidate_with_story_bucket()`; `selection_action` forwards the
HUD's `story_id`; the context rows carry it too. The new test
`test_recovery_actions_target_the_selected_story_not_the_active_one` removes an
opening on story 1 while story 2 is active, checks story 2 is untouched, and
checks one undo restores the opening. The tool-state test now also asserts the
`warning` branch with a blocking issue. A stale comment above the merged
`catalog` assignment was corrected.

The audit's other notes are left as stated follow-ups above. The gate table is
from after this change.
