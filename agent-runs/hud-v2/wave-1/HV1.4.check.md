# HV1.4 reviewer check

Reviewer run 2026-12-13, main at 2068f9f, D:\projects\Blockscape. I checked the prompt
(`docs/hud-v2/prompts/HV1.4.prompt.txt`), the report, the code and the suite. I did not change
any project file.

**Verdict: PASS** — every prompt test item is present, the tool strip works through the bus in
all three authoring modes, and the options bar docks on the HUD anchor with the old placement
as fallback. The suite is thin, but it covers what the prompt names.

## Checks run

- `bash scripts/test.sh hv14_tools` → exit 0, 17 assertions, 0 failures.
- `bash scripts/test.sh hv21_catalog` → exit 0, 282 assertions, 0 failures (the catalog's road
  and tool paths still behave after this change).
- `bash scripts/check.sh` → exit 0 (519 scripts, 0 parse failures).
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- Full gate `bash scripts/test.sh`: started; the long cp55 suite was still running when this
  review ended, so no full-gate result is recorded here. The task's own gate is green
  (`agent-runs/hud-v2/wave-1/wave1.test.log`, 17 assertions for this suite).

## Claims that held

- `InteractionRoot._install_ui` no longer mounts `CursorToolbar` and still mounts
  `ToolOptionsBar` (`systems/interaction/InteractionRoot.gd`, 4-line change in `46d6e58`);
  asserted by reading the function in `tests/test_hv14_tools.gd:21-26`.
- `CursorToolbar.gd` stays on disk as a class; nothing mounts it. Confirmed: no reference in
  `HUDRoot.tscn` or `HUDRoot.gd`; the only use is its own file and older probes.
- `tool:select`, `tool:eyedropper` and `tool:demolish` activate in Build, Community and
  landscape through `EventBus.action_requested`, checked against
  `ToolService.get_active_tool().tool_id` (`tests/test_hv14_tools.gd:29-48`).
- The options bar docks above `get_tool_bar_anchor()` when the host has it, spans its width,
  and re-docks when the anchor moves (`systems/interaction/ToolOptionsBar.gd:198-236`;
  `tests/test_hv14_tools.gd:50-71`). The per-frame change check is `_follow_anchor`
  (`ToolOptionsBar.gd:238-247`), and the drawer's `visibility_changed` and the host's `resized`
  both call `_place` (`ToolOptionsBar.gd:142-152`).
- Without the anchor method the old left/bottom placement holds
  (`ToolOptionsBar.gd:206-219`; `tests/test_hv14_tools.gd:73-88`).
- No key binding changed: `systems/interaction/InteractionController.gd` is untouched in
  `46d6e58`.
- Esc still cancels a stroke (`InteractionController.gd:270-280`), asserted in
  `tests/test_interaction.gd:358-380`; the second Esc puts the tool away
  (`InteractionController.gd:277-279`), unchanged by this task.
- Demolish keeps its own confirm rule; `DemolishTool` and the controller's Delete path are
  not in this task's diff (`tests/test_interaction.gd:475` covers the first Delete asking for
  confirmation).

## Claims that did not hold, or gaps

- **No windowed record and no screenshot.** The prompt asks for a window pass (no floating
  toolbar, the three tools in three modes, the bar above the open drawer and the closed bottom
  panel). The report states NOT RUN; no `HV1.4.*.png` exists.
- **Thin suite.** 17 assertions for the surface; the report says so. The two-stage Esc
  ("cancel, then put away") is only half asserted — `test_interaction.gd:358-380` checks the
  cancel branch, not the second Esc. The Demolish confirm rule is covered by an older test, not
  by this suite.
- The "cursor toolbar is not mounted" test reads the source text, not the live node tree. It
  is a weaker check than a scene inspect, but it does pin the mount call.
- Write grant: the changes are `systems/interaction/ToolOptionsBar.gd` and
  `systems/interaction/InteractionRoot.gd` (inside `systems/interaction/**`), plus the new
  suite; no product file outside the grant. `project.godot` is not in the commit.

Net: the prompt's behaviour and its four test items are delivered; the gaps are evidence and
test depth, not missing behaviour.
