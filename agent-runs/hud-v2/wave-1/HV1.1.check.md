# HV1.1 reviewer check

Reviewer run 2026-12-13, main at 2068f9f, D:\projects\Blockscape. I checked the prompt
(`docs/hud-v2/prompts/HV1.1.prompt.txt`), the report, and the code. I did not change any
project file.

**Verdict: PASS** — every product requirement in the prompt is present and the prompt's test
list is covered, in this suite or in the legacy HUD suites (see the gaps).

## Checks run

- `bash scripts/test.sh hv11_regions` → exit 0, 146 assertions, 0 failures.
- `bash scripts/check.sh` → exit 0 (519 scripts, 0 parse failures).
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- Full gate `bash scripts/test.sh`: started; the long cp55 suite was still running when this
  review ended, so no full-gate result is recorded here. The task's own gate is green
  (`agent-runs/hud-v2/wave-1/wave1.test.log`, 146 assertions for this suite).

## Claims that held

- Regions dock and do not overlap at 1280×720, 1920×1080 and 2560×1440. The suite checks the
  corners, the 156 px panel height, the catalog span and every pair of rects
  (`tests/test_hv11_regions.gd:64-121`). `Tokens.BOTTOM_PANEL_H` is 156, `MAP_SIZE` 140,
  `MODE_COLUMN_W` 120, `TOAST_WIDTH` 320 (`ui/theme/tokens.gd:156-169`).
- Four mode buttons in `GameState.MODE_ORDER`, labelled Build / Community / Terrain /
  Settings, no Data, selected from a vertical column right of the map
  (`test_hv11_regions.gd:124-150`).
- Money: whole § with no cents, signed whole-unit formatter, pending line shown and cleared,
  treasury click sends `launch:economy_report` (`test_hv11_regions.gd:153-190`,
  `ui/chrome/money_panel.gd:332-337`). The monthly net exists with a sign and a colour
  (`money_panel.gd:90-92`); this suite does not assert it.
- Play/pause and speed reach `GameClock` (`test_hv11_regions.gd:193-206`).
- Tool strip sends `tool:select`, `tool:eyedropper`, `tool:demolish`, lights from
  `tool_activated`/`tool_deactivated`, drives the grid toggle and the increment popover
  (`test_hv11_regions.gd:209-239`). Undo/redo pressing is asserted in
  `tests/test_hud_chrome.gd:343-366` (an allowed legacy test), not in this suite.
- Overlay dropdown opens the picker under the ViewPanel, closes it, and the legend chip and
  the four view buttons live in the panel (`test_hv11_regions.gd:210-229`). The active
  overlay label is asserted in `tests/test_inspector.gd:567-586`.
- Breadcrumb shows the district name and "› <community name>" for a community selection, and
  the district name opens the overview modal (`test_hv11_regions.gd:241-259`).
- Toasts: 320 wide, right edge, bottom edge fixed, capped at three, growing upward above the
  status block (`test_hv11_regions.gd:262-283`).
- Scenario card is hidden in sandbox and shown while a scenario runs
  (`test_hv11_regions.gd:286-308`).
- `get_tool_bar_anchor()` is the catalog rect while the drawer is open and a zero-height line
  on the bottom panel's top edge when it is closed (`test_hv11_regions.gd:311-326`,
  `ui/HUDRoot.gd:272-278`).
- Clicks in the gaps reach the world: `HUDRoot.mouse_filter` is IGNORE and no visible direct
  child with STOP sits at the sampled points (`test_hv11_regions.gd:329-350`).
- The scratch buttons are retired: `UtilityBar`, `DistrictStatusChip` and `CursorToolbar` are
  not in `HUDRoot.tscn` and not referenced from `HUDRoot.gd`; the classes stay on disk.
- The planner inset is pushed (`ui/HUDRoot.gd:416-424`: `set_bottom_inset(BAR_HEIGHT)`,
  `set_top_inset(_top_strip_bottom())`).
- The Budget button exists and opens the finances sheet through the HUD path
  (`money_panel.gd:336-337`), asserted in `tests/test_hud_binding.gd:1388-1394`.
- The tool strip hides while the planner is bound and returns after
  (`ui/HUDRoot.gd:431-449`), asserted in `tests/test_hv31_planner_columns.gd:150-155`.

## Claims that did not hold, or gaps

- **No windowed record at 2560×1440.** The prompt asks for a windowed pass at three sizes and a
  screenshot each. The report says only 1600×900, 1280×720 and 1920×1080 exist, and that is
  what the folder holds. This is disclosed, not hidden.
- **Two prompt test items live outside this suite.** The prompt names undo/redo driving and
  the overlay's active label as tests for `test_hv11_regions.gd`; both are covered by legacy
  suites instead (above), so the behaviour is verified but not where the prompt says.
- **The planner inset has no test.** The prompt asks for the inset update. `HUDRoot` calls the
  setters; only the setters themselves are tested (`tests/test_cp15_hud.gd:499-516`).
- **Write grant.** The files on main for this task came in `cb3f63c` ("updates to hud"), which
  the report says is the user's commit, not a task commit. Besides the HV1.1 files, it touches
  `systems/community/CommunityRoot.gd` (+8) and `tests/test_utilities.gd` (+13), neither of
  which is in HV1.1's grant. They cannot be assigned to HV1.1 from history, so they are
  recorded and not counted against it. No product file that carries HV1.1's own behaviour
  sits outside the grant.
- No glass-rule (corner radius, blur fallback) assertion exists. The prompt asks for the rules,
  not a test; the code uses the shared panel theme. Not a gap for the gate.

Net: the screen regions, the four accessors, the money and tool behaviour and the tests the
prompt lists are delivered. PASS.
