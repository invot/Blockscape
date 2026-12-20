# UX2.1 — Readable chrome: labels, keys, meters, clock — review (round 1)

- **Scope:** `docs/usability/prompts/UX2.1.prompt.txt` checked against the current tree (main, single worktree `D:/projects/Blockscape`), not the report's earlier failure notes.
- **Report under review:** `agent-runs/usability/wave-2/UX2.1.report.md`.
- **Contract:** `docs/usability/PLAN.md` §2/§3, `skills/01`, `skills/07`, `skills/10`, `skills/11`.
- **Method:** all UX2.1 files read in full; `git status` / `git diff` read-only; `check.sh`, focused tests, full `test.sh` (stopped in the seeded `cp55` fuzz) and all 55 remaining test files run; 4 of the 27 windowed screenshots viewed. No project file edited; only this file and `UX2.1.check.done` written.

## Verdict — OK

Every deliverable in the prompt is implemented and tested, all required tests exist and pass, every UX2.1 edit is inside its write grant, and no frozen seam changed. No blocking bug found. Two small player-visible flaws and three report inaccuracies are listed below as **non-blocking** notes with next steps.

---

## 1. Deliverables

| # | Deliverable | Status | Evidence |
|---|---|---|---|
| 1 | Mode name reads **Terrain** on button, tooltip, drawer title and everywhere in `ui/chrome`; internal ids unchanged | **DONE** | `ui/chrome/mode_switcher_module.gd:15` (`LABELS[LANDSCAPE] = "Terrain"`), `:116` tooltip from `ShortcutText.with_key(label, action)`, `ui/chrome/flyout_drawer.gd:478` (`mode_label(&"landscape") -> "Terrain"`). `grep` over `ui/` finds only code comments with "Terraform"/"Landscape" (`ui/HUDRoot.gd:1351`, `ui/flyout/flyout_content.gd:18`, `ui/widgets/road_thumb_tile.gd:3`, `ui/world_read.gd:85`); no visible string in `ui/chrome/`. Internal id `&"landscape"`, `mode_landscape`, `GameState.Mode.LANDSCAPE` unchanged. Test `tests/test_ux21_chrome.gd:35`; `tests/test_hv11_regions.gd:110` updated to `["Terrain", "Build", "Community", "Settings"]` only |
| 2 | Keyed tooltips from InputMap at runtime for view panel, tool strip, money panel, mode switcher; mode tooltips in full and compact; tool strip labels at 1920, icons at 1280 | **DONE** | `ui/chrome/shortcut_text.gd` (`ShortcutText.key_for`, `with_key` read `InputMap.action_get_events`). `ui/chrome/view_panel.gd:205-208` (`Zoom in/out`, `Rotate 45°`, `Frame selection`); `ui/chrome/tool_strip.gd:154,160,168` (`Undo (Ctrl+Z)`, `Redo (Ctrl+Shift+Z)`, `Grid snap (G)`); `ui/chrome/money_panel.gd:307,373` (`Pause (Space)` / `Play (Space)`); `ui/chrome/mode_switcher_module.gd:116` + `ui/chrome/mode_button.gd:39-51` (tooltip kept in both layouts: `Terrain (1)`, `Build (2)`, `Community (3)`, `Settings (4)` — matches `project.godot:119-134`). Captions `Select` / `Sample` / `Bulldoze`: `ui/chrome/tool_strip.gd:22` (`LABELS_MIN_WIDTH := 1600.0`), `:102-111`, `ui/chrome/icon_button.gd:58-111`, `ui/HUDRoot.gd:730-732`. Tests `tests/test_ux21_chrome.gd:67` (InputMap keys re-read independently) |
| 3 | Status meters show numeric reading (`72%`, `—` with no residents); click toggles the explaining overlay through `OverlayService`; tooltip states what raises the value from real metric inputs | **DONE** (two non-blocking notes) | `ui/vitals/vitals_module.gd:150-166` (`get_value_texts`, `get_value_labels`, `get_meter_rows`), `:240-247` (`_percent_text`), `:255-268` (`_tooltip_for`), `:271-291` (toggle + pressed state), `:314-360` (one Button row per meter, value label + pips + icon). Overlays: Happy→`land_value`, Safety→`safety`, School→`education`, Green→`pollution`, Water→`grids` (`vitals_module.gd:40-46`); all ids match `ui/overlays/overlay_catalog.gd:31-37` and providers (`systems/metrics/MetricsRoot.gd`, `systems/utilities/UtilityOverlay.gd:23-25`). Why-sentences match the real inputs: `systems/sim/sentiment/SentimentScorer.gd:31-56` (noise, shops, canopy, commute, utilities, pollution), `systems/metrics/MetricModels.gd` (safety: road/building lighting, parks, road access, industry; education: school + library; pollution: industry + road load/congestion), `ui/vitals/vitals_feed.gd:8-14` (sentiment mean, water share). Tests `tests/test_ux21_chrome.gd:143,188` |
| 4 | Clock date/time at least body size, readable at 1280×720 @ 100 % | **DONE** | `ui/chrome/money_panel.gd:287-295` (`Tokens.FS_BODY` = 13, `TEXT_900`, both lines), getters `:165-172`. Test `tests/test_ux21_chrome.gd:290-296`; screenshots `UX2.1.chrome_1280x720.png`, `UX2.1.chrome_1920x1080.png` show `Jan 1, Year 1` / `Day 1 · 00:02` clearly |
| 5 | HV1.1 region invariants and no-repeated-label rule kept | **DONE** | `tests/test_hv11_regions.gd` 146/0 unchanged except label text; `tests/test_ux21_chrome.gd:239-296` docking/no-overlap at 1280×720, 1920×1080, 2560×1440; visible labels in new meter rows are the numeric values only (label lives in the tooltip, no parent label repeated) |

## 2. Required tests (`tests/test_ux21_chrome.gd`)

| Required test | Status | Evidence |
|---|---|---|
| No visible chrome string contains "Terraform" or "Landscape" | **DONE** | `:35` collects labels/tooltips of view, strip, money, status, bottom bar, flyout title, modal body lines + mode labels; 655/0 |
| Every IconButton in chrome has a non-empty tooltip; those with InputMap action include the key | **DONE** | `:67` walks all IconButtons in the chrome panels, asserts exact `Name (Key)` for undo/redo/grid/play/4 view buttons from InputMap, mode tooltips full + compact, captions at 1920 vs 1280 |
| Meters expose numeric text matching their values | **DONE** | `:143` checks `—` with no reading / no residents, `72% 50% 38% 90% 100%` against `PipMeter.value`, target shown immediately while pips animate, why-sentence keywords |
| Meter click toggles the right overlay through fake/real OverlayService | **DONE** | `:188` registers fake providers on the real `OverlayService`, clicks each row, checks `overlay_toggled`, active state, pressed state, view panel label, and restores prior providers |
| Region invariants at the three resolutions | **DONE** | `:239` checks 1280×720, 1920×1080, 2560×1440 (docking, no overlap, catalog span, strip labels follow width) + clock font/visibility |

`test_ux21_chrome` = **655 assertions, 0 failures** (5 tests). Tests read real InputMap/OverlayService and are not tautological.

## 3. Lane discipline

All UX2.1-attributed edits are inside its grant: `ui/HUDRoot.gd` (`fit_to_width` hunk only), `ui/chrome/{icon_button,tool_strip,view_panel,money_panel,mode_button,mode_switcher_module,flyout_drawer}.gd`, `ui/vitals/vitals_module.gd`, new `ui/chrome/shortcut_text.gd` (+uid), `tests/test_hv11_regions.gd` (label text only), new `tests/test_ux21_chrome.gd` (+uid).

Other modified files belong to other tasks / the integrator, not UX2.1:
- UX2.2: `ui/flyout/**`, `ui/config/config_schemas.gd`, `tests/test_hv21_catalog.gd`.
- UX2.3: `ui/community/**`, `tests/test_cp15_hud.gd`, `test_cp35_hud_panels.gd`, `test_cp44_hud_review.gd`, `test_cp54_hud_polish.gd`, `test_hv31_planner_columns.gd`.
- UX2.4: `ui/minimap/**`.
- UX2.5: `ui/inspector/**`, `ui/overlays/**`, `ui/chrome/utility_bar.gd`, `ui/building_creator/{creator_catalog,creator_tool_tile}.gd`, `ui/building_pool/building_pool_panel.gd`, `tests/test_inspector.gd`, `test_utilities.gd`, `test_bc14_hud.gd`, `test_bc63_hud_workflows.gd`, `test_finish_swatch.gd`.
- Integrator (per brief): the `_on_flyout_setting` / `_on_flyout_action` hunks in `ui/HUDRoot.gd` (:1117-1128, :1292-1298) and the updated expectations in `tests/test_hud_chrome.gd`, `tests/test_review_fixes.gd`, `tests/test_hud_binding.gd`.

One in-grant hunk not listed in the report: `ui/chrome/flyout_drawer.gd:889-891` sets `RoadThumbTile.tooltip_text = description` (UX2.2's report says it did not touch this file). It is inside UX2.1's grant, so not a lane violation; attribution is ambiguous.

## 4. Gates and commands (from `cd /d/projects/Blockscape`, current tree)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux21_chrome` | `test_ux21_chrome.gd 655 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv11_regions` | `146 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv41_release` | `1291 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv01_modes` | `98 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `576 assertions, 0 failures` / `test.sh: OK` (integrator fix confirmed) | 0 |
| `bash scripts/test.sh review_fixes` | `147 assertions, 0 failures` / `test.sh: OK` (integrator fix confirmed) | 0 |
| `bash scripts/test.sh hud_binding` | `669 assertions, 0 failures` / `test.sh: OK` (integrator fix confirmed) | 0 |
| `bash scripts/test.sh` (full) | 63 files reported through `test_cp54_hud_polish.gd`, all `0 failures`; then entered `test_cp55_invariants.gd` and printed `cp55 fuzz: 0/300 boundaries, 10535 ms` (plus expected `Convex decomposing failed!` engine prints from `LotTiler`). Stopped there to release the tree; not a full-suite pass | stopped (process killed) |
| Remaining 55 files (`test_cp55_repro` … `test_zoning`), each run with `bash scripts/test.sh <file>` | All 55 **exit 0**, `0 failures`: cp55_repro 204, cp61_release 219, economy 190, economy_balance 155, finish_swatch 496, hud 1784, hud_binding 669, hud_chrome 576, hv01_modes 98, hv11_regions 146, hv12_outline_tools 84, hv13_commit_quality 848, hv14_tools 17, hv15_preview 27, hv21_catalog 378, hv31_planner_columns 2117, hv41_release 1291, inspector 283, interaction 326, metrics 248, mobility 327, music 222, p61_command_replay 373, p61_fuzz 635, p61_geometry 209, p61_migration 132, p61_money 2731, p61_replay 71, p61_systems 1135, perf 223, review_fixes 147, road_math 470, road_math_rings 47, road_traffic 26, sandbox_setup 138, save 170, scenarios 288, scene 100, sentiment 594, sim_tier_a 4237, sim_tier_b 11496, terrain_math 190, utilities 325, ux01_seams 356, ux11_game_menu 291, ux12_input 105, ux13_notices 253, ux14_messages 231, ux15_utility_status 105, ux21_chrome 655, ux22_catalog_settings 5353, ux23_planner_review 193, ux24_minimap 48, ux25_unfinished 79, zoning 312 | 0 |

Not run to completion: `tests/test_cp55_invariants.gd` (300-boundary seeded fuzz, ~80 min). It is unrelated to UX2.1; stopped after the 0/300 progress line.

## 5. Bugs / risk review

Blocking bugs found: **none**. Checked against the review list: UX2.1 adds no prompts, modals, notices, settings, undo paths or input handlers; no `ui/`→`systems/` imports (`architecture` enforces it); no frozen signature changed; no float money in the touched HUD; no unseeded RNG; no cents, error codes, internal ids, "not ready", "coming in", "Terraform" or "Landscape" in visible strings; colour is not the sole signal (active overlay also named in the view-panel dropdown + legend chip; numbers are text); no single-child drawn level and no repeated parent label in the chrome.

Non-blocking notes:

1. **Stale meter tooltip while the overlay is on.** `ui/vitals/vitals_module.gd:267` always appends `Click to show the <label> overlay.` when a provider exists, and `_on_overlay_toggled` / `_sync_overlay_states` (`:285-296`) refresh pressed state but not tooltips. Failure scenario: click the Happy meter (Land value overlay opens), hover the Happy meter again — it still says "Click to show the Land value overlay." although a click now hides it. Next step: refresh tooltips in `_sync_overlay_states()` and use "Click to hide" while `OverlayService.is_active(overlay_id)`.
2. **Meter looks clickable with no provider.** `vitals_module.gd:265-268` omits the click line without a provider, but the row button still has a pointing-hand cursor and hover fill (`:315-320`) and a click silently does nothing (`OverlayService.set_overlay` returns). Non-blocking; consider disabling the row cursor/hover or adding "Overlay not available yet"-free plain copy when no provider exists.
3. **Happy → Land value overlay** (`vitals_module.gd:40-41`) is disclosed in the report; there is no sentiment overlay provider anywhere in `systems/`. The tooltip names "Land value", so it does not mislead, but it is not the Happy meter's own field. Acceptable judgment.
4. `ui/chrome/status_panel.gd:4` comment still says "readings in the tooltips"; readings are now under the pips. Comment-only.
5. `VitalsModule` wraps its single `meters` HBox in an outer HBox (`vitals_module.gd:331-337`); a layout wrapper only, not a drawn level or repeated label.

## 6. Seams (PLAN.md §3)

No mismatches. UX2.1 does not touch `EventBus` (`notice_posted`, `setting_changed`), `SaveService`, `GameSettings` keys, action ids, camera keys, or `BuildingInstance`; it only consumes `OverlayService` and the InputMap actions that already exist. New UI-only helpers (`ShortcutText`, `IconButton.set_caption*`, `ToolStrip.fit_to_width`/`set_labels_visible`/`are_labels_visible`, `MoneyPanel.get_date_label`/`get_time_label`, `ModeButton.setup(..., tooltip)`, `ModeSwitcherModule.ACTIONS`, `VitalsModule` getters/`set_vitals(values, has_reading := true)`) are additive inside `ui/`. No contract request needed; none proposed.

## 7. Player-facing strings added or changed

`Terrain`; `Select` / `Sample` / `Bulldoze`; `Undo (Ctrl+Z)`, `Redo (Ctrl+Shift+Z)`, `Grid snap (G)`, `Zoom in (Wheel up)`, `Zoom out (Wheel down)`, `Rotate 45° (R)`, `Frame selection (F)`, `Play (Space)`, `Pause (Space)`, `Terrain (1)`, `Build (2)`, `Community (3)`, `Settings (4)`; `72%`… / `—`; `Happy · 72%`, `· no residents yet`, `· no data yet`; the five why-sentences; `Click to show the <Overlay> overlay.`

All are plain, say what the control is and (where a key exists) how to reach it, and keep to PLAN §2. The only copy defect is note 1 above (stale "show" while active). The why-sentences match the metric lanes' real inputs.

## 8. Report accuracy

Claims verified as true: files created/edited lists (except the flyout_drawer hunk below); `ux21_chrome` 5 tests / 655 assertions; 27 screenshots exist with the named files; 4 screenshots viewed (`chrome_1280`, `chrome_1920`, `happy_overlay_1920`, `tooltip_mode_terrain_1280`) match the claims (Terrain label, tooltips with keys, meter percentages, clock, Land value overlay + legend chip, labels at 1920 / icons at 1280); `hv11_regions` 146/0 and `hv41_release` 1291/0 unchanged; no visible Terraform/Landscape string in `ui/`; full-suite stop inside `cp55` after 63 files.

False / inaccurate claims:
1. `UX2.1.report.md:34` and `:42` say the region test covers `1280x720, 1600x900 and 1920x1080`. Actual `tests/test_ux21_chrome.gd:9` is `[1280x720, 1920x1080, 2560x1440]` (the three acceptance sizes; 1600×900 is not in this test).
2. `UX2.1.report.md:34` says `test_ux21_chrome.gd` "checks the no-repeated-label rule on the new meter rows". No such assertion exists in the file (5 tests only; no parent/repeat check). The implementation does satisfy the rule; the report overstates the test.
3. The `ui/chrome/flyout_drawer.gd` entry lists only the `mode_label` rename; the diff also adds the road-thumbnail description tooltip at `:889-891`.
4. Earlier failure notes for `hud_chrome`, `review_fixes`, `hud_binding` are now resolved by the integrator (576/0, 147/0, 669/0 in the current tree) — not false at authoring time.

Windowed probe claim (`WINDOWED CHECKS=199 FAILURES=0`) was not re-run by this reviewer; the screenshots support the visual claims. The 2560×1440 window and the real `Main.tscn` with a real Land value provider remain an integrator display check.
