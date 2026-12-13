# HV1.2 reviewer check

Reviewer run 2026-12-13, main at 2068f9f, D:\projects\Blockscape. I checked the prompt
(`docs/hud-v2/prompts/HV1.2.prompt.txt`), the report, the code and the suite. I did not change
any project file.

**Verdict: FAIL** — the outline tools are delivered, but a prompt-mandated test case
(`planner:open` opening the right draft) is missing, and one "unknown ids are ignored"
assertion asserts nothing. Two prompt behaviours have no test at all.

## Checks run

- `bash scripts/test.sh hv12_outline_tools` → exit 0, 61 assertions, 0 failures.
- `bash scripts/check.sh` → exit 0 (519 scripts, 0 parse failures).
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- Full gate `bash scripts/test.sh`: started; the long cp55 suite was still running when this
  review ended, so no full-gate result is recorded here. The task's own gate is green
  (`agent-runs/hud-v2/wave-1/wave1.test.log`, 61 assertions for this suite).

## Claims that held

- `area_shape` is a step option with `polygon` | `rectangle` | `circle`, polygon by default
  (`systems/community/editing/AreaEditModule.gd:561-571`, asserted
  `tests/test_hv12_outline_tools.gd:94-106`).
- Rectangle: press, drag, release gives four vertices, CCW by `Geom2D.signed_area`, straight
  edges, the 40 × 30 area, one history entry, and undo empties the area
  (`test_hv12_outline_tools.gd:109-124`; code `AreaEditModule.gd:359-392`).
- Ctrl square keeps the sides equal and takes the longer drag side
  (`test_hv12_outline_tools.gd:127-136`).
- Circle: four vertices at 0/90/180/270°, `curve_t` 0.5, `bulge_h` = r(1 − cos 45°) outward,
  each apex on the circle, sampled boundary within 1 %, one history entry
  (`test_hv12_outline_tools.gd:139-164`; `AreaEditModule.gd:394-412`).
- Short drags are ignored without an error; right-click mid-drag and the cancel cascade leave
  nothing and record nothing (`test_hv12_outline_tools.gd:167-186`).
- A circle past the district bounds is refused, no edges, no history
  (`test_hv12_outline_tools.gd:189-197`).
- Snapping uses the polygon's own snap context (a rectangle corner snaps to a neighbour's
  vertex) (`test_hv12_outline_tools.gd:200-213`; `AreaEditModule.gd:693-727`).
- Vertex drag and edge bend work on a rectangle and on a circle, one history entry per drag
  (`test_hv12_outline_tools.gd:216-257`).
- `planner:new:<shape>` switches to Community, opens the planner on a fresh Area draft with
  the shape armed, and `planner:preset:<id>` opens a fresh draft and applies the preset on
  close (`test_hv12_outline_tools.gd:260-282`; `systems/community/CommunityRoot.gd:238-249`).

## Claims that did not hold, or gaps

- **`planner:open:<community_id>` is implemented but never tested with a real id.**
  `CommunityRoot._on_planner_action` handles it (`CommunityRoot.gd:250-257`: a committed id
  goes to `edit_community`, a draft id to `resume_draft`). The prompt's test list says "each
  `planner:*` action opens the right draft". The suite only sends `planner:open:missing`
  (`tests/test_hv12_outline_tools.gd:284`) and follows it with
  `check_true(true, "unknown planner ids are ignored")` (line 286) — an assertion that can
  never fail.
- **A mid-gesture shape change cancels the gesture (prompt behaviour) has no test.**
  Implemented at `AreaEditModule.gd:669-684` (`set_option` aborts an open gesture). The report
  admits it; no assertion exists.
- **The live rubber band has no test.** Both shape drags call `ctx.preview_edit` on every
  motion (`AreaEditModule.gd:329-343`), but no test checks that a shape drag previews. The
  report admits it.
- **Overlap refusal is not tested.** The suite checks the world-bounds refusal only
  (`test_hv12_outline_tools.gd:189-197`); the prompt asks for the same reasons as the polygon,
  "overlap, world bounds".
- **`ShapeDrawController.gd` was not created.** The prompt's write grant lists it as a new
  file; both gestures live in `AreaEditModule.gd`. The prompt's behaviour is delivered, so this
  is recorded as a shape deviation, not a product gap. The report states it.
- No screenshot and no windowed record; the report states NOT RUN.

## What must change for PASS

1. Add a test that `planner:open:<existing committed id>` opens the revision draft and
   `planner:open:<draft id>` resumes the draft; make the unknown-id case assert the state it
   leaves (not `check_true(true)`).
2. Add assertions for the prompt's two untested behaviours: a shape change mid-drag aborts the
   gesture, and a shape drag calls `preview_edit` while it moves.
3. Add the overlap refusal to the shape tests, or record in the report why the polygon's
   overlap rule does not apply to the closed-shape commit.
