## HV1.1 — HUD regions: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

### What the task asked for

- The §1/§8.2 screen regions: ViewPanel top-left, ToolStrip top-centre, MoneyPanel top-right,
  ToastStack on the right, and the 156 px bottom panel (map + four-mode column, catalog area,
  status meters).
- Four mode buttons in `MODE_ORDER`, labels Build, Community, Terrain, Settings, no Data.
- Money in whole §, a pending line, treasury click → `launch:economy_report`, date/time/speed.
- Tool strip for Select/Sample/Bulldoze plus Undo, Redo, grid and grid increment; a replacement for
  `UtilityBar`; hidden while the planner is bound.
- Overlay dropdown opens the existing picker under the ViewPanel; breadcrumb; legend chip; camera
  buttons moved off the minimap; scenario card only while a scenario runs.
- `get_catalog_rect()`, `get_tool_bar_anchor()` and the four accessors.

### What is on main

Commit `cb3f63c` ("updates to hud", the user's commit, not a wave-1 task commit):

- `ui/chrome/view_panel.gd` (new, 284 lines): breadcrumb, overlay dropdown, legend chip, the four
  camera/view buttons and two layer toggles.
- `ui/chrome/money_panel.gd` (new, 375 lines): treasury in whole §, monthly net, pending line
  (`set_pending` / `clear_pending` / `get_pending_text`), date, time, play/pause, speed.
- `ui/chrome/tool_strip.gd` (new, 235 lines): Select, Sample, Bulldoze, Undo, Redo, grid toggle and
  the increment popover.
- `ui/chrome/status_panel.gd` (new), `ui/chrome/bottom_bar.gd`, `ui/chrome/mode_switcher_module.gd`,
  `ui/chrome/mode_button.gd`, `ui/chrome/toast_stack.gd`, `ui/minimap/mini_map_module.gd`.
- `ui/theme/tokens.gd` layout numbers (`BOTTOM_PANEL_H` 156, `MAP_SIZE` 140, `MODE_COLUMN_W` 120,
  `TOAST_WIDTH` 320), `ui/format.gd` (whole-unit money), `ui/HUDRoot.gd` (+211) and
  `ui/HUDRoot.tscn`.
- `ui/chrome/utility_bar.gd` and `ui/chrome/district_status_chip.gd` stay in the tree but nothing
  mounts them; `systems/interaction/CursorToolbar.gd` stays as a class and is not mounted.
- Test: `tests/test_hv11_regions.gd`.

### Test

`bash scripts/test.sh hv11_regions` → `146 assertions, 0 failures`, exit 0 (log:
`agent-runs/hud-v2/audit/paperwork_hv11_regions.log`). It checks docked corners and no overlap at
1280×720, 1920×1080 and 2560×1440; the four labelled mode buttons in `MODE_ORDER` with no Data; whole
§ and the pending line; the treasury click; play/pause and speed; the three tool actions, undo and
the grid; the overlay dropdown and its docked picker; the breadcrumb; toasts capped at three and
stacking upward above the status block; the scenario card hidden in sandbox; `get_tool_bar_anchor()`;
and clicks passing through the gaps.

### Not done, or only partly done

- No 2560×1440 screenshot and no written record of the windowed check. The run left three
  screenshots only: `HV1.1.build.png` (1600×900), `HV1.1.picker-1280.png` (1280×720) and
  `HV1.1.planner-1920.png` (1920×1080).
- `HV1.1.test.log` ended with one failure (`test_cp53_perf`, the mixed_400 golden). It passes at HEAD.
- Planning inset: `HUDRoot` calls `set_bottom_inset(BAR_HEIGHT)` and
  `set_top_inset(_top_strip_bottom())` at `ui/HUDRoot.gd:420-421`; the setters themselves are
  covered by `test_cp15_hud.gd`, but no test pins the new bar height into the planner.
- `agent-runs/hud-v2/wave-1/HV1.1.test.log` is modified in the working tree and no longer matches
  HEAD; its one failure (cp53) is historical.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 1 HV1.1` exited 0 and wrote `agent-runs/hud-v2/wave-1/HV1.1.check.prompt.txt`; no reviewer has answered it, so there is no `HV1.1.check.md` or `HV1.1.check.done`.

### Visual check

Partially recorded: the three screenshots above exist. A written "what I saw" note does not.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the 2560×1440 windowed pass is not on record; the planner inset is unverified.
