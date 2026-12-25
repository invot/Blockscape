## RB3.3 — Interaction: separate free drawing from snapping · PASS

- Base `000e2444b11d582c36b3dd3a7d1ec7ab9857509b` = Wave 2 end = `road-building-wave-3-start`. Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`, isolated scratch APPDATA under `build/`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/11, Wave 2 gate and interfaces, PLAYBOOK.md §2, RB3.3.prompt.txt and `RB3.2.interface.md`.
- Created `systems/interaction/RoadPlanInput.gd` (+ UID), `tests/test_rb3_3_i.gd` (+ UID), `agent-runs/road-building/wave-3/{RB3.3.interface.md,this report,RB3.3.done,RB3.3.evidence/}`.
- Edited lane I files: `systems/interaction/InteractionController.gd`, `systems/interaction/ToolOptionsBar.gd`. One small hook in `systems/roads/RoadTool.gd::_resolve_point` copies a non-empty controller `snap_source` while free so the snapshot reflects resolved guides/suppressed hits. No frozen signature changed. Contract v14/CR-201 recorded by C (`skills/01-architecture-contracts.md` §15, `docs/CONTRACT-REQUESTS.md`).

### What was built

- **Resolver (`RoadPlanInput`).** World-input candidate priority: road node → compatible segment → tangent/parallel guide → grid/angle (delegated to the road tool) → raw pointer. Magnetic acquire radii scale with zoom; held targets use wider release hysteresis, switch only when clearly closer, and break exact ties by target id. All-bridge nodes and bridge decks at ground level are ineligible (`suppressed` → grid or raw with `snap_free = true`), off-grid tangent guides follow a nearby road's centreline, and persistent Free or temporary Shift/bypass keeps the raw point. Every resolution returns `{hit, record}` with pointer/screen coordinates, world target, winning source/kind, target id, held/bypass and the active snap state flags; the last `TRACE_LIMIT` rows are kept.
- **Controller routing.** `_road_plan_press` intercepts the bend grip (`ROAD_GRIP_PICK_PX = 22`), continuation ring (`ROAD_CONTINUE_PICK_PX = 18`), and existing-road anchors (`ROAD_ANCHOR_PICK_PX = 18`, world clamp 1.4–12 m) before the tool at every zoom. Continue-ring press resolves through `RoadPlanInput.resolve` then records `kind = continue` while keeping the winning source. Anchor drags update the trace and finish on release; grip drags cancel through `curve_intent(&"straighten")` with `cancel()` fallback. Focus loss, mode switch, plan entry/exit and release outside the viewport clear held state and never leave a stuck gesture. `get_road_plan_snap()`, `get_road_input_trace()`, `is_road_anchor_dragging()`, `is_road_grip_dragging()` and the `road_plan_snap_changed` signal are public.
- **Options.** `ToolOptionsBar._with_road_plan_specs` adds synthetic `Free draw` (`&"free"`) and `Guides` (`&"guides"`) toggles through `ToolService.set_option`, without burying the road tool's own default options.
- **Deferred legacy source.** When no controller candidate wins, the resolver passes the hit to the road tool and adopts its reported `snap_source` (grid, angle, node, road, free) into the record/trace.

### Commands and results (Git Bash, APPDATA under build/app-rb3-*)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh` | 0 | — | 719 scripts, 0 parse failures (final combined tree) |
| `bash scripts/test.sh rb3_3_i` | 0 | 64 | 0 failures |
| `bash scripts/test.sh interaction` | 0 | 334 | 0 failures |
| `bash scripts/test.sh rb2_2_i` | 0 | 220 | 0 failures |
| `bash scripts/test.sh rb3_2_r` | 0 | 204 | 0 failures |
| `bash scripts/test.sh rb2_4_r` | 0 | 52 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1099 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 715 | 0 failures (404 + 311) |
| `bash scripts/test.sh` (full suite) | 0 | 93,838 | 0 failures, combined gate (`build/rb3-full.log`) |

`test_rb3_3_i.gd` covers: node resolution replayed at three zooms; off-grid tangent guide; persistent Free and mid-curve bypass; equal-distance target tie-break; magnet hysteresis acquire/release; ineligible bridge span and all-bridge node suppression with grid fallback; options bar Free/Guides toggles through `ToolService`; `RoadTool` snapshot adopting controller `snap_source` for guide and grid; controller intercept and cancel of an existing authored bend anchor and of a straight-preview bend grip without changing accepted points; Escape ending a held drag then closing a clean plan; release outside the viewport and focus loss clearing held state.

### Follow-ups, contracts and risks

- Fixed during the lane: an indentation regression in `_handle_left_button` that made the tool-less click-selection path unreachable (`test_interaction.gd` 3 failures → 0). Regression covered by `interaction` (334) and `rb2_2_i` (220).
- `test_rb3_3_i.gd` passes on the real controller and road tool; lane I owns no windowed board. Combined windowed shoreline/grid/bend exercise is C's `tests/acceptance/road_building/rb3/board.tscn` (exit 0, `RB3 window failures []`), with HUD snap labels confirmed in the screenshots (`Snap: Free draw`, `Snap: Grid`).
- Full headless suite is the combined gate in `WAVE-GATE.md`. Residual risk: real mouse-wheel/right-drag feel remains a human check; focus statements assume the production single-window layout.
