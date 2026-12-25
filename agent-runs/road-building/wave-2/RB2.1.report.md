## RB2.1 — Core: road plan lifecycle and transaction · PASS

- Base b249050b8ef66f0b028868e2f2f8ef4e196c7d1f at `road-building-wave-1-end` (Wave 2 preflight). Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08, the Wave 2 README section, PLAYBOOK.md, SURFACES.md, FIELD-NOTES.md and the baseline reports.
- Created `tests/test_rb2_1_c.gd` (+ UID), `tests/acceptance/road_building/rb2/{board.gd,board.tscn}` (+ UID), `agent-runs/road-building/wave-2/{WAVE-HANDOFF.md,RB2.1.interface.md,this report,WAVE-GATE.md}` and `RB2.1.evidence/`.
- Edited `core/{ToolService,CommandStack,SaveService,GameClock}.gd`, `docs/CONTRACT-REQUESTS.md` and `skills/01-architecture-contracts.md` (CR-200, additive contract v13). No frozen signature changed. Lane R also contributed `systems/roads/RoadDraft.gd`, `RoadDraftCommand.gd` and `systems/roads/{RoadTool,RoadNetwork,RoadPreview}.gd` under CR-200; lane T contributed `systems/terrain/{TerrainCanvas,TerrainRoot,TerrainService,RoadPlanMap}.gd` plus `road_plan.gdshader`. This report covers the C integration.
- No core adapter was needed outside ToolService. `RoadRoot` activates the same `RoadTool`; `ToolService.activate_tool()` calls `begin_road_plan()` for tools exposing it.

### What was built

- `ToolService.road_plan_active()`, `road_plan_snapshot()` (empty outside Roads; merges active, inspecting, grade, exit_pending and fresh-funds reason onto the RoadTool quote), `road_plan_intent(action)` for `undo redo apply discard keep inspect grade exit`, and `road_plan_changed`. Apply revalidates through `RoadTool.road_plan_command()` and commits exactly one `RoadDraftCommand`; a late participant refusal (PropertyTransaction) rolls back executed parts and leaves the draft editable. Apply or Discard closes a pending tool switch and activates the requested tool once.
- `CommandStack.undo/redo/can_undo/can_redo` route to local draft history while a road plan is active, so the district stack is untouched. `GameClock.hold_road_plan()` pauses the clock for the plan and restores the previous speed (including through speed shortcuts) without changing the saved speed. `SaveService.apply_save()` asks for the dirty decision and returns `ERR_BUSY` while the plan is unsettled. `ToolService` suspends active overlays on entry and restores them on exit, and releases the clock and overlays if the owner is freed or the tree exits.
- `RoadDraft` stages each gesture on a private emission-free graph with a sandboxed `Ids` snapshot, and stores frames for local undo/redo. Grading uses `SiteGrading` on a read-only height patch, rests straight decks on the graded ground (resampling a straight road so its deck follows the graded profile) and measures worst grade. High bridges crossing a street at 4 m clearance make no junction and no split. `RoadDraftCommand` writes the height patch once, publishes the final graph with one `road_network_changed`, charges once, and restores exact graph, IDs, heights and money on undo/redo.

### Verification (Git Bash, isolated APPDATA under build/)

| Command | Exit | Result |
|---|---:|---|
| `bash scripts/check.sh` | 0 | 711 scripts, 0 parse failures |
| `bash scripts/test.sh rb2_1_c` | 0 | 50 assertions, 0 failures |
| `bash scripts/test.sh save` | 0 | 170 assertions, 0 failures |
| `bash scripts/test.sh road_math` | 0 | 1043 assertions, 0 failures |
| `bash scripts/test.sh cp23_road_batch` | 0 | 262 assertions, 0 failures; retargeted to Apply the staged alley plan |
| `bash scripts/test.sh architecture` | 0 | 1093 assertions, 0 failures |
| `bash scripts/test.sh contract` | 0 | 712 assertions, 0 failures |
| `bash scripts/test.sh` | see WAVE-GATE.md | combined suite result recorded at the gate |
| windowed `res://tests/acceptance/road_building/rb2/board.tscn -- --dev` | 0 | `RB2 window failures []`; 10 quote readings |

Focused `test_rb2_1_c.gd` (50 assertions): interrupted release leaves no draft; dirty switch defers then Keep resumes and Discard switches once with clock and overlays restored; discard leaves no graph or ID trace; stale network refuses Apply and keeps external edits; local undo/redo changes the quote only and never the district stack; fresh funds refusal publishes nothing; Apply emits one network event, one charge and one commit; district undo/redo restore exact state with stable IDs; save/load round-trips the applied graph; late participant refusal rolls back IDs, money and history and blocks save load with the dirty decision offered; owner removal restores clock and overlay.

### Windowed exercise (combined with I, T, R, H)

`tests/acceptance/road_building/rb2/board.gd` runs in Main's real world viewport with a paused angled camera and active traffic overlay over a steep shoreline. It enters Roads, checks true orthographic north-up view and suspended overlay, draws two streets, checks the two-street total, resizes/rejects insufficient funds, toggles grade, inspects in 3D (perspective while keeping the same draft), undoes and redoes one stroke, exits with discard, then repeats and applies. Observed exit 0 with no engine errors and `RB2 window failures []`: one charge for two streets, exact graph/terrain/money restoration after one district undo, and camera, overlay and paused time restored. Captures: `RB2.1.evidence/{before,plan,rejected,grade,inspect,exit,applied,undo}.png`; lane copies in `RB2.2.evidence/`.

### Contract requests and limitations

- CR-200 was resolved serially in `docs/CONTRACT-REQUESTS.md` and contract §15 (v13). No other request.
- `test_cp23_road_batch.gd::test_picker_entry_builds_a_marking_free_alley` previously expected an immediate live segment from the Roads picker. Under the Wave 2 plan model the armed tool stages the street; the test now asserts the staged state and applies the plan before checking the built alley (262 assertions, exit 0).
- Existing engine shutdown allocation warnings from the baseline remain. The board drives tool handlers directly; real pointer input across the SubViewport is covered headlessly in `test_rb2_2_i.gd`.
