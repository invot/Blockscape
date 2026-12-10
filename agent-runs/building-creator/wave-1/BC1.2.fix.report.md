# BC1.2.fix — fix report

Lane: B · draft history · wave 1 · fix pass for BC1.2
Task: `agent-runs/building-creator/wave-1/BC1.2.fix.prompt.txt`
Base task: `docs/building-creator/prompts/BC1.2.prompt.txt`
Review under repair: `agent-runs/building-creator/wave-1/BC1.2.check.md`
Status: **PASS** — all six listed defects fixed; `check.sh`, `test.sh` and `test.sh architecture` exit 0.

## Files touched (all inside the BC1.2 write grant)

| File | Change |
|---|---|
| `systems/building_editor/ExteriorDraft.gd` | re-mint feature ids on duplicate, observe restored feature ids, trim the title on restore and validate its trimmed length, refuse an unknown `add_story` anchor, four private helpers |
| `systems/building_editor/ExteriorDraftHistory.gd` | `unbind()` announces the clean reset; `cancel_gesture()` keeps its documented return |
| `tests/test_bc12_draft.gd` | six regression tests (27 methods, 358 assertions, including three assertions from the audit follow-up) |
| `agent-runs/building-creator/wave-1/BC1.2.report.md` | stale numbers and omissions corrected |
| this file and `BC1.2.fix.done` | fix report and marker |

No other file was edited. `docs/CONTRACT-REQUESTS.md` was not touched. No git command changed the
checkout. The user's in-progress HUD work under `ui/chrome/**`, `ui/theme/tokens.gd`,
`ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd` and `tests/test_hud_chrome.gd` was
not edited or reverted.

## Items

| # | Item | Verdict | Fix | Regression test |
|---|---|---|---|---|
| 1 | `duplicate_story` copied the feature buckets verbatim, so both stories held the same ids | **FIXED** | `ExteriorDraft.gd:256` calls `_copy_features_reminting_ids()` (`:824`). It deep-copies the bucket tree and mints a fresh `Ids.next()` id for every `id` / `*_id` field, keeping the source prefix (`roof_5` → `Ids.next(&"roof")`). `_observe_restored_ids()` (`:898`) also observes the restored feature ids (`:911`), so a counter reset cannot hand the same id back | `test_duplicate_story_remints_feature_ids` (`tests/test_bc12_draft.gd:468`): after `Ids.reset()`, `roof_1` / `opening_1` / `detail_1` are re-minted for the copy; the source keeps its own; the copy keeps its data |
| 2 | `unbind()` cleared dirty without emitting `dirty_changed` | **FIXED** | `ExteriorDraftHistory.gd:90` uses `_set_dirty(false)` before `_refresh()`, so a bound history with unsaved work announces the reset | `test_unbind_emits_dirty_changed` (`:333`): one `true` after the edit, then `false` from `unbind()` |
| 3 | `cancel_gesture()` returned the restore result, not "a gesture was open" | **FIXED** | `ExteriorDraftHistory.gd:187` returns `true` when a gesture was open. If `restore()` ever refuses, the call warns (`:200`) and re-syncs dirty from the current document, not the refused snapshot | `test_cancel_gesture_reports_an_open_gesture` (`:169`): a draft that refuses every restore still gets `true`, the gesture is closed and 0 entries are recorded |
| 4 | The 256-object caps had no test and no DESIGN.md basis | **FIXED** (test added; the cap was already enforced, so no code bug to change) | `ExteriorDraft.MAX_BLOCKS_PER_STORY` and `MAX_COMPONENTS_PER_STORY` asserted on the direct path, the intent path and `restore()` validation | `test_object_caps_refuse_the_257th` (`:547`): 256 accepted, 257 refused, nothing stored, a refused intent records nothing, a snapshot with 257 blocks or 257 components is refused |
| 5 | `restore()` stored the title untrimmed | **FIXED** | `ExteriorDraft.gd:760` stores `snapshot.title.strip_edges()`; `_validate_snapshot()` (`:972`) now measures the trimmed length, so a legal padded title is not refused | `test_restore_trims_the_title` (`:791`): `"  Deck  "` restores as `"Deck"`, setting that visible title records no entry, and a padded title at `MAX_TITLE_LENGTH` restores |
| 6 | A direct `add_story()` with an unknown anchor appended silently | **FIXED** | `ExteriorDraft.gd:233` returns `&""` for a non-empty anchor that no story matches, the same refusal the intent already applies | `test_add_story_refuses_an_unknown_anchor` (`:500`): count and active story unchanged; an empty anchor still appends last |

No finding in the fix list was wrong. Each was reproduced in the code before the change.

### Audit follow-up (found by the independent audit of this fix pass)

| Gap | Fix | Test |
|---|---|---|
| A restore did not move the `Ids` counter for feature ids, so a counter reset plus a duplicate could still mint the restored id (`roof_1`) again | `_observe_restored_ids()` (`ExteriorDraft.gd:898`) calls `_observe_feature_ids()` (`:911`) for every story and for the draft `site` bucket | `test_duplicate_story_remints_feature_ids` now uses `roof_1`/`opening_1`/`detail_1` after `Ids.reset()` |
| `_validate_snapshot()` measured the raw title length while `restore()` stores the trimmed title, so a legal padded title was refused | `_validate_snapshot()` (`:972`) measures `snapshot.title.strip_edges().length()` | `test_restore_trims_the_title` asserts a padded title at `MAX_TITLE_LENGTH` restores |
| The component cap was not asserted through `restore()` | one more snapshot assertion | `test_object_caps_refuse_the_257th` (`tests/test_bc12_draft.gd:580`) |

## Proof that the new tests are regression tests

The five code fixes were temporarily reverted: both source files were backed up, patched back to
their pre-fix form, the focused suite was run, and the backups were restored, all in one command
and with no git operation. With the pre-fix code:

```
test_bc12_draft.gd              354 assertions, 12 failures
tests: 354 assertions, 12 failures
test.sh: FAILED (exit 1)
```

The 12 failures are exactly the five new tests. Defect 4's test asserts behaviour that already
worked, so it passes both ways.

The two audit-follow-up code fixes (feature-id observation and trimmed-title validation) were
reverted the same way in a second run:

```
test_bc12_draft.gd              358 assertions, 5 failures
tests: 358 assertions, 5 failures
test.sh: FAILED (exit 1)
```

The failures are the reused `roof_1`/`opening_1`/`detail_1` ids and the refused padded maximum
title. Restoring the file and re-running:

```
test_bc12_draft.gd              358 assertions, 0 failures
tests: 358 assertions, 0 failures
test.sh: OK
```

## Gates (real output, repo root)

```
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)                                     exit 0

$ bash scripts/test.sh bc12_draft
test_bc12_draft.gd              358 assertions, 0 failures
tests: 358 assertions, 0 failures
test.sh: OK                                                      exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK                                                      exit 0

$ bash scripts/test.sh
tests: 29549 assertions, 0 failures
test.sh: OK                                                      exit 0
```

Sibling note: the first full-suite run on this tree had one failure in a file outside this lane,
`test_bc13_camera.gd: test_an_auto_detected_modal_ends_a_live_stroke :: the dialog cancellation is
named`. BC1.3 is a parallel fix agent and its file was in flux. The immediate re-run on the settled
tree was green, with no change to my files. My lane's file reported 358/0 in both runs.

The BC1.2 suite prints one expected `push_warning` from `cancel_gesture()`: the
`FailingRestoreDraft` fixture deliberately refuses the restore. It is a warning, not a failure.

## Notes, not fixed here

- **Defect 7** (a direct draft edit pays one full capture when a history is bound) and the
  **`selection.label`/`rows` seam** belong to BC2.1, per the fix prompt. Both are unchanged.
  BC2.1 should route document edits through a gesture or the history, and add `label`/`rows` once
  `ExteriorAssembly` can describe an object.
- Defects 5 (a copied snapshot keeps the source fingerprint), 6 (32-bit `hash()`) and 10 (no
  `save_state()`, deferred by the task prompt) were not in the fix list and are unchanged.
- The id key convention (`id`, `*_id`) is this wave's guess at the BC3.x bucket schema.
  `_is_feature_id_key()` is the one place to extend when BC3.1 names its piece ids.
- `bind()` still emits `dirty_changed` unconditionally after `unbind()` now announces the reset, so
  rebinding a dirty history emits `false` twice. Harmless; no listener counts emissions.

## Contract requests

**None.** No frozen signature changed. `add_story()` and `cancel_gesture()` are new BC1.2 APIs, and
the change only tightens the behaviour their docstrings already promised.
