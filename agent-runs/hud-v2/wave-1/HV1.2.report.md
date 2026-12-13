## HV1.2 — Outline tools: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

### What the task asked for

- The Area step publishes `area_shape` = `polygon` | `rectangle` | `circle`, default `polygon`,
  through the existing step-option path; a change mid-gesture cancels the gesture.
- Rectangle: drag corner to corner, `Ctrl` for a square, four CCW vertices, straight edges.
- Circle: drag centre to radius, four vertices at 0/90/180/270°, each edge `curve_t = 0.5` and
  `bulge_h = r·(1 − cos 45°)` outward; sampled boundary within 1 % of the radius.
- Both gestures: live band, the same snapping and clamping as the polygon, one history entry, a
  closed boundary whose vertices drag and edges bend, Esc/right-click leaves nothing, short drags
  ignored.
- `CommunityRoot` answers `planner:new:polygon|rectangle|circle`, `planner:preset:<id>` and
  `planner:open:<community_id>`; unknown ids ignored.

### What is on main

Commit `46d6e58`:

- `systems/community/editing/AreaEditModule.gd` (+152): `area_shape`, `SHAPES`, `circle_edges()`,
  the rectangle and circle drag paths, one record per gesture.
- `systems/community/CommunityRoot.gd` (+50): the `planner:*` actions.
- `systems/community/pipeline/StreetOverrides.gd` (2 lines, same commit; not attributed to this task).
- Test: `tests/test_hv12_outline_tools.gd` (289 lines).

Deviation from the grant: the separate `systems/community/editing/ShapeDrawController.gd` was not
created. The two gestures live inside `AreaEditModule.gd`. The behaviour is delivered; the file
shape the prompt sketched is not.

### Test

`bash scripts/test.sh hv12_outline_tools` → `61 assertions, 0 failures`, exit 0 (log:
`agent-runs/hud-v2/audit/paperwork_hv12_outline_tools.log`). It drives real pointer events on a fake
ground against the real session: four CCW edges and one record per rectangle, the 40 × 30 area,
undo, the Ctrl square, the circle's radius and `bulge_h` with the 1 % boundary check, the short-drag
and Esc/right-click cancels, the bounds refusal, snapping to a neighbour vertex, vertex drag and edge
bend on both shapes, and the `planner:*` actions opening the right draft (circle armed, fresh draft
on a second `planner:new`, preset applied on close, unknown ids ignored).

### Not done, or only partly done

- No screenshot and no windowed record. The prompt asked for a rectangle, a Ctrl-square, a circle,
  a vertex drag and an edge bend in a window; none is recorded.
- `ShapeDrawController.gd` does not exist (see above).
- Implemented but not tested: the mid-gesture shape switch aborts the open drag
  (`systems/community/editing/AreaEditModule.gd:681-683`), and the live rubber band
  (`PolygonDrawController.rubber_band():79`) is never asserted.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 1 HV1.2` exited 0 and wrote `agent-runs/hud-v2/wave-1/HV1.2.check.prompt.txt`; no reviewer has answered it, so there is no `HV1.2.check.md` or `HV1.2.check.done`.

### Visual check

NOT RUN. No `HV1.2.*.png` exists in `agent-runs/hud-v2/wave-1/`.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the windowed gesture pass is missing; the named controller file was not used.
