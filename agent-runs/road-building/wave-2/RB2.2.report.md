## RB2.2 — Interaction: switch projection and preserve input · PASS (lane checks)

- Base b249050b8ef66f0b028868e2f2f8ef4e196c7d1f at road-building-wave-1-end (Wave 2 preflight). Godot 4.8.beta3.official.c51ff06e8 via scripts/godot.sh. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/11, the wave-2 handoff and interfaces, and RB2.2.prompt.txt.
- Created `tests/test_rb2_2_i.gd` (+ UID), `agent-runs/road-building/wave-2/RB2.2.evidence/{plan_topdown.png,dirty_prompt_still_map.png,windowed-board.txt}`, this report and `RB2.2.done`. Rewrote `RB2.2.interface.md` with the additive lane I surface.
- Edited only lane I production files: `systems/interaction/RTSCamera3D.gd` and `systems/interaction/InteractionController.gd`.
- No frozen signature changed. No contract requests.

### What was built

- `RTSCamera3D`: `apply_road_plan(active, inspecting)`, map entry saves projection, transform, focus, yaw, pitch, elevation, fov, ortho size, near/far and capture state; exit restores all of them exactly (transform assigned from the saved value). Map view is true `PROJECTION_ORTHOGONAL` with basis right `+X`, screen-up `-Z`, forward `-Y`, camera 300 m above clamped focus. Wheel zoom is cursor-centred and clamped 24..450 m; WASD, edge and right-drag pan are clamped to district + 40 m; orbit, yaw and framing stand down. Inspect restores the saved perspective view for navigation only and returns to the same top-down focus and size. Public test seam: `is_road_plan_view`, `is_road_plan_inspecting`, `get_plan_size`, `get_plan_focus`, `plan_zoom_at`, `end_road_plan_view`.
- `InteractionController`: observes `ToolService.road_plan_changed`, mirrors the snapshot into the camera, cancels held gestures on view changes, restores the camera on `_exit_tree`. Inspecting blocks hover, picking, drawing and tool keys; left or right drag pans only. Esc cancels a held pan first, then returns from inspect to the map; the normal Esc cascade still cancels a stroke or exits. Backspace sends `ToolService.road_plan_intent(&"undo")` only in the map view, with no held gesture and when no HUD/text control owns keyboard focus. HUD drags never draw or pan. Public getters: `is_road_plan_view`, `is_road_plan_inspecting`.

### Commands and results (isolated APPDATA under build/)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh res://systems/interaction/InteractionController.gd` | 0 | — | 1 script, 0 parse failures |
| `bash scripts/check.sh` | 0 | — | 709 scripts, 0 parse failures |
| `bash scripts/test.sh rb2_2_i` | 0 | 220 | 0 failures |
| `bash scripts/test.sh interaction` | 0 | 334 | 0 failures |
| `bash scripts/test.sh bm1_3_i` | 0 | 184 | 0 failures |
| `bash scripts/test.sh bc41_tools` | 0 | 349 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1090 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 712 | 0 failures (404 + 308) |
| `bash scripts/test.sh` | 1 | 93072 | **2 failures, neither in lane I** (see below); `test_rb2_2_i` passed 220 in this run |
| `"$(bash scripts/godot.sh)" --path . res://tests/acceptance/road_building/rb2/board.tscn -- --dev` | 0 | — | `RB2 window failures []` |

Focused test coverage: projected-node ground picking round trips at three zooms and both 1280×720 / 1024×768 aspects; north-up orientation after zoom/pan; cursor-centred zoom anchor; clamped pan and zoom limits; inspect perspective navigation-only, no tool pointer/keys, Esc return, toggle return with map focus/size preserved; dirty switch deferral and exact restore across keep/discard/exit and two repeated entry cycles; WASD north pan, right-drag pan interrupted by focus loss (no stuck pan), modal blocking draw/pan/zoom and clean resume; wheel cursor anchor; Backspace undo ownership including held gesture and focused LineEdit; HUD drag.

### Follow-ups and limitations

- Shared full suite failed on two sibling in-progress items, not lane I: `tests/test_rb2_4_r.gd :: test_slope_and_terrain_version :: peak grade of graded deck` (lane R; reproduced alone) and `tests/test_cp23_road_batch.gd :: test_picker_entry_builds_a_marking_free_alley :: the drawn alley is one segment: got 0, want 1` (reproduced alone: 252 assertions, 1 failure; road batch/RoadTool/C changes, not interaction). Reported to RB2.1 for the combined gate.
- Windowed board logged non-failing engine errors `The target vector can't be zero` from `RoadSegment.get_length()` via `RoadPreview.show_draft()` while a drag starts at zero length (lane R preview). It does not fail the board; reported to RB2.1.
- The windowed board drives the tool handlers directly; real pointer/controller events are covered in `tests/test_rb2_2_i.gd` headlessly. A human windowed check of mouse-wheel/right-drag feel remains for the combined acceptance run.
- `RB2.1.evidence/*.png` in C's folder was refreshed by the board run; copies of the map and dirty-prompt captures are in `RB2.2.evidence/`.
