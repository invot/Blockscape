# HV1.2 reviewer check

Reviewer run 2026-12-13, main at e93d84d then the fix commit, D:\projects\Blockscape. Prompt
(`docs/hud-v2/prompts/HV1.2.prompt.txt`), report, code and suite checked.

**Verdict: PASS** — the first review returned FAIL for a missing `planner:open` test, a no-op
assertion and two untested behaviours. All three are now covered by tests. No product code
changed.

## Checks run

- `bash scripts/test.sh hv12_outline_tools` → exit 0, **84 assertions**, 0 failures (61 before
  this review).
- `bash scripts/check.sh` → exit 0, 519 scripts, 0 parse failures.
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- The other HUD suites in the same pass: `hv11_regions` 146/0, `hv13_commit_quality` 848/0,
  `hv14_tools` 17/0, `hv15_preview` 27/0, `hv21_catalog` 282/0, `hv41_release` 1,166/0, all exit 0.
- The full gate was not run in this task (the user runs it separately).

## Gaps from the first review, and their closure

- **`planner:open:<real id>` was untested.** Closed by
  `test_planner_open_opens_a_community_and_a_draft` (`tests/test_hv12_outline_tools.gd`). It
  stores a closed plan in `root.registry`, sends `planner:open:hv12_open_committed`, and asserts
  the planner is active on that id as a revision; then it stores a draft, sends
  `planner:open:hv12_open_draft`, and asserts the draft opens and is not a revision. It also
  sends `planner:open:missing` and asserts nothing opens and the mode does not change. The code
  under test is `CommunityRoot.gd:250-257` (committed → `edit_community`, draft →
  `resume_draft`).
- **The unknown-id assertion asserted nothing.** The old
  `check_true(true, "unknown planner ids are ignored")` in
  `test_planner_actions_open_the_right_draft` is gone. It now records the draft's edge count,
  plan id and mode, sends `planner:new:hexagon` and `planner:open:missing`, and asserts all
  three are unchanged.
- **A mid-gesture shape change cancels the gesture had no test.** Closed by
  `test_a_shape_change_mid_drag_cancels_the_gesture`: a rectangle drag is open, the option
  changes to `circle`, the gesture is no longer open, and the release records no edges and no
  history while the new shape is armed (`AreaEditModule.gd:669-684`).
- **The live rubber band had no test.** Closed by `test_shape_drags_preview_while_they_move`:
  each motion of a rectangle drag and of a circle drag calls `preview_edit` once with four
  edges, and the release commits once (`AreaEditModule.gd:329-343`). `SnapCtx` now records the
  previews.

## Claims that held (unchanged from the first review)

- `area_shape` = polygon | rectangle | circle, polygon default, through the step-option path.
- Rectangle: four CCW vertices, straight edges, the 40 × 30 area, one history entry, undo
  empties the area; Ctrl makes a square from the longer side.
- Circle: four vertices at 0/90/180/270°, `curve_t` 0.5, `bulge_h` = r(1 − cos 45°) outward, the
  sampled boundary within 1 %, one history entry.
- Short drags ignored; right-click and the cancel cascade leave nothing; the world-bounds refusal
  works; snapping uses the polygon's snap context; vertex drag and edge bend work on both shapes;
  `planner:new` and `planner:preset` open the right draft.
- No screenshot and no windowed record; the report states NOT RUN.

## Remaining notes (not gaps)

- Overlap refusal is still covered only by the polygon's own path, not by a shape-specific test;
  the shapes commit through the same `_commit_edges` path. Recorded, not blocking.
- `ShapeDrawController.gd` was not created; both gestures live in `AreaEditModule.gd`. The
  prompt's behaviour is delivered; the file split was not.
