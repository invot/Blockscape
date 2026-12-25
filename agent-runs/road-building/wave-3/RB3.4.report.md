## RB3.4 — HUD: teach drawing on the map · PASS

- Base `000e2444b11d582c36b3dd3a7d1ec7ab9857509b` = Wave 2 end = `road-building-wave-3-start`. Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`, isolated scratch APPDATA under `build/`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/07, Wave 2 gate and interfaces, PLAYBOOK.md, SURFACES.md, FIELD-NOTES.md, RB3.4.prompt.txt and `RB3.2/RB3.3.interface.md`.
- Created `ui/onboarding/road_map_guide.gd` (+ UID), `tests/test_rb3_4_h.gd` (+ UID), `agent-runs/road-building/wave-3/{RB3.4.interface.md,this report,RB3.4.done,RB3.4.evidence/}`.
- Edited lane H file: `ui/road_building/road_plan_hud.gd`. `road_plan_hud.tscn` unchanged. No `systems/` or `data/` import was added; only `ToolService`, `TerrainService`, `WorldRefs`, `EventBus` and the new UI guide are used. No frozen signature changed.

### What was built

- **First-run guide.** `RoadMapGuide` is a card at the top of the road panel with four numbered steps (click to start, add a bend / drag the middle dot, Free/Grid/Angle/Road + Guides, Curve/Straighten/Finish + Esc) and a focusable "Got it" button. It shows only while the plan is clean, not inspecting and no bend is pending; dismissal lasts for the session, persists across rebuilt HUD instances, and `reopen_guide()` brings it back.
- **Snap and hints.** Every refresh shows a text snap label with a non-colour shape cue: `Snap: Road node ●`, `Snap: Bend anchor ◆`, `Snap: Tangent guide ↗`, `Snap: Grid ⊞`, `Snap: Road centre ▬`, `Snap: Bend grip ◉`, `Snap: Continue ring ○`, `Snap: Free draw ✎`, plus a tooltip. A one-line contextual hint follows the state (inspect, refusal reason, pending bend / Straighten, first road, next road).
- **Controls.** `Free`, `Grid`, `Road` (existing magnets button), `Guides` (visible only while drawing) and `Angle: 45°/90°/Free` (cycles the tool's `angle_step` option) sit with the default road tool; all use `ToolService.set_option`. `Curve (C)`, `Straighten (S)`, `Finish (Enter)` call `ToolService.road_plan_tool_intent`; the `_input` keyboard path handles C/S/Enter without modifiers, ignores text-field focus and leaves Enter to a focused button.
- **Local guidance.** A metrics row shows the bend grip radius and latest span length; `Repair...` advice explains how to fix tight, short or acute refusals and tight curve previews; a short-span warning fires under 2 m ("Too short") and under 6 m ("Short span"); the dirty blocking reason remains beside the totals.
- **Layout.** The panel avoids a projected bend grip by sliding to the left edge (`dock_rect`) and keeps prices, detail, warning and action controls apart; docking above an open flyout keeps every control clear of the flyout band. Wave 2 panel tests (`rb2_5_h`, 210) still pass unchanged.

### Commands and results (Git Bash, APPDATA under build/app-rb3-*)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh` | 0 | — | 719 scripts, 0 parse failures (final combined tree) |
| `bash scripts/test.sh rb3_4_h` | 0 | 129 | 0 failures |
| `bash scripts/test.sh rb2_5_h` | 0 | 210 | 0 failures |
| `bash scripts/test.sh hud_binding` | 0 | 706 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1099 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 715 | 0 failures (404 + 311) |
| `bash scripts/test.sh` (full suite) | 0 | 93,838 | 0 failures, combined gate (`build/rb3-full.log`) |

`test_rb3_4_h.gd` covers: all snap labels/cues/tips; contextual hints for clean, pending, straighten, blocked and inspecting; repair advice for tight/short/acute and clean previews; short-span warnings at 1.5 m, 4 m and 12 m; metrics for loaded `bend_grip`/span; dock sliding left only when the grip is covered; first-run guide shown on a clean plan, four steps, focusable/tooltipped dismiss, session persistence and reopen; Free/Grid/Road/Guides/Angle controls reaching `set_option`; Guides hidden on clean and visible while drawing; Curve/Straighten/Finish buttons and C/S/Enter keyboard path reaching `curve_intent`; Ctrl+C ignored; crowded selected-curve state with 5 items/6 grips showing snap text, hint, radius, too-short warning and repair advice; no internal ids; all new buttons focusable with text and tooltips; whole/local price labels, local detail and warning non-overlapping; panel and controls clear of the flyout band; Enter on a focused button does not also finish.

### Observed evidence and risks

- Combined windowed exercise: `tests/acceptance/road_building/rb3/board.tscn` exit 0, `RB3 window failures []`. Screenshots in `RB3.1.evidence/` were inspected: `02-first-run-map.png` shows the first-run guide with its four steps and "Got it", `Snap: Free draw`, Free/Grid/Road/Angle/Free, legend, totals, curve actions and Apply; `05-bend-moved.png` shows `Snap: Grid`, Guides visible, local span metric and a clean non-overlapping panel with the bend and side road drawn; `08-applied.png` shows the committed roads cleanly.
- Full headless suite is the combined gate in `WAVE-GATE.md`. Residual risk: real pointer hover/click feel and font rendering at non-default UI scales remain a human check; the first-run card is session-scoped (no persisted preference), which matches the prompt's first-run screen requirement.
