## HV1.4 — Tool strip support: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

### What the task asked for

- Stop mounting `CursorToolbar` (keep the class if anything references it).
- `tool:select`, `tool:eyedropper` and `tool:demolish` arm in every authoring mode (Build, Community,
  Terrain/landscape); Demolish keeps its confirm rules; Esc still cancels the stroke, then puts the
  tool away.
- `ToolOptionsBar` docks above `HUDRoot.get_tool_bar_anchor()` when the HUD has it, spanning the
  anchor's width, and keeps today's placement without it; re-docks on resize and drawer changes.
- No key-binding change.

### What is on main

Commit `46d6e58`:

- `systems/interaction/ToolOptionsBar.gd` (+35): `_place()`, `DOCK_GAP`, the anchor lookup and the
  fallback.
- `systems/interaction/InteractionRoot.gd` (4 lines): `_install_ui` no longer mounts the cursor
  toolbar and still mounts the options bar.
- `systems/interaction/CursorToolbar.gd` stays in the tree as a class; nothing mounts it.
- Test: `tests/test_hv14_tools.gd` (89 lines).

### Test

`bash scripts/test.sh hv14_tools` → `17 assertions, 0 failures`, exit 0 (log:
`agent-runs/hud-v2/audit/paperwork_hv14_tools.log`). It reads `InteractionRoot._install_ui` and
asserts the cursor toolbar is not mounted while the options bar is; arms each of the three tools in
each of the three authoring modes through `EventBus.action_requested` and checks
`ToolService.get_active_tool().tool_id`; docks a real `ToolOptionsBar` above a fake
`get_tool_bar_anchor()` (bottom edge, left, width, re-dock when the anchor moves); and checks the old
left/bottom placement when the host has no anchor.

### Not done, or only partly done

- No screenshot and no windowed record. The prompt asked for a window pass showing no floating
  toolbar, the three tools working in three modes, and the bar above the open drawer and above the
  bottom panel when closed.
- 17 assertions is a thin suite for the surface; it does not test Esc's two-stage cancel or the
  Demolish confirm rule.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 1 HV1.4` exited 0 and wrote `agent-runs/hud-v2/wave-1/HV1.4.check.prompt.txt`; no reviewer has answered it, so there is no `HV1.4.check.md` or `HV1.4.check.done`.

### Visual check

NOT RUN. No `HV1.4.*.png` exists in `agent-runs/hud-v2/wave-1/`.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the windowed pass is missing; Esc/Demolish behaviour is covered by older interaction
  tests, not by this suite.
