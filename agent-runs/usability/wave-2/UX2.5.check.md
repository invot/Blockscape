# UX2.5 — Hide the unfinished, colour-blind overlays: review round 1

- Checkout: `main`, one worktree `D:/projects/Blockscape`. No git state changes, no project files edited. Only this file and `UX2.5.check.done` written.
- Scope judged: UX2.5 lane only (`docs/usability/prompts/UX2.5.prompt.txt`). Other wave-2 tasks' uncommitted edits are not owned by UX2.5.
- **Verdict: OK** — every deliverable and acceptance check is met inside the UX2.5 write grant, all gates pass, and the report's claims match the tree. Remaining items are outside the lane (listed below).

## 1. Deliverables and acceptance checks

| # | Deliverable / check | Status | Evidence |
|---|---|---|---|
| 1 | Inspector: disabled "Follow cam — coming in 0.3" removed | DONE | `ui/inspector/inspector_card.gd` — no citizen extras; `_extras_for()` returns only the building defaults (`:486`); `tests/test_inspector.gd:253-270` asserts citizen action list empty and `follow_cam` null; `tests/test_ux25_unfinished.gd:91-118` scans the card. |
| 2 | Overlay picker hides entries with no provider | DONE | `ui/overlays/overlay_picker.gd:78-105` refresh, `:214-248` `_rebuild_chips()` builds chips only from `OverlayCatalog.ids_with_provider(picker_ids())` and hides a group flow with no live chip; `:23` `EMPTY_NOTE := "No overlays yet."`; `:58-68` 2 Hz signature poll (CR-019). No `COMING_SOON` in tree (grep verified). Tests: `tests/test_ux25_unfinished.gd:163-204`, `tests/test_inspector.gd:484-540, 869-887`. |
| 3 | Same rule in `utility_bar.gd` | DONE | `ui/chrome/utility_bar.gd:59-68` poll, `:84-97` refresh, `:100-119` `_rebuild_overlay_buttons()` only for live providers in `TOOLBAR_IDS`, box and divider hidden when empty, tooltips `Show/Hide <name> overlay`. Tests: `tests/test_ux25_unfinished.gd:163-204`, `tests/test_utilities.gd:686-712`. |
| 4 | Creator hides disconnected rows/templates, plain empty copy; pool note exact | DONE (note) | `ui/building_creator/creator_catalog.gd:50-68` plain `EMPTY_TITLES`/`EMPTY_BODIES`, `:196` drops rows with `available == false` (`normalize()`/`entries_for()`); `ui/building_creator/creator_tool_tile.gd:285-286` tooltip is hint or label; `ui/building_pool/building_pool_panel.gd:479` exactly `No saved designs yet. Make one in the Studio.` Real Studio still renders all 11 finishes because `systems/building_editor/BuildingStudio.gd:1546-1558` `session_catalog()` drops the legacy browse-only finish rows and merges `FacadeModule` rows (`available: true`); verified in `UX2.5.studio.png`. Note: tabs themselves stay visible; an empty tab shows plain text `No <tab> tools here` / `Pick another tab to choose a tool.` (no banned copy). Tests: `tests/test_ux25_unfinished.gd:142-161`, `tests/test_bc14_hud.gd:422-428, 524-534`, `tests/test_bc63_hud_workflows.gd:869-879, 1005-1010`, `tests/test_finish_swatch.gd:96-107`. |
| 5 | Grep of granted paths for `coming`, `not connected`, `not available yet` | DONE | My grep matches the report: zero hits in production grant files; two intentional hits in `tests/test_ux25_unfinished.gd:5` (`BANNED` constant) and `:269` (tone-2 fixture value from PLAN §3.6). Report lists every old hit and what replaced it. |
| 6 | Pollution overlay | DONE | Provider registers today: `data/MetricConfig.gd:153-156` (`POLLUTION` in `overlay_specs()`), `systems/metrics/MetricsRoot.gd:29-36` registers every spec. `OverlayCatalog.SPECS` already held the pollution row at HEAD (`overlay_catalog.gd:34`); the provider-driven picker now shows it when live; legend is generic. Test: `tests/test_ux25_unfinished.gd:191-195` (fake pollution provider appears via poll). Report explains why the top strip stays the frozen six `TOOLBAR_IDS`; code matches (`ui/overlays/overlay_catalog.gd:49-51`). `systems/` untouched. |
| 7 | Colour-blind overlay ramps and legends | DONE | `ui/overlays/overlay_catalog.gd:90-133`: `ids_with_provider`, `active_palette()` (reads `access/palette` via `GameSettings.current`, falls back to `standard`), `ramp_colors()` from `GameSettings.palette_colors()` (`ramp_low/mid/high`), end labels, patterns. `ui/overlays/overlay_ramp_bar.gd` (new): 36×10 ramp, hatch low, dots high. `ui/overlays/overlay_legend_chip.gd:246-253` applies palette to ramp + dot, `:280-291` updates on `EventBus.setting_changed(&"access/palette", …)`, `:212-218` `Low`/`High` labels, `:106` ramp hidden for grids. Test: `tests/test_ux25_unfinished.gd:206-259` (all four `GameSettings.PALETTE_OPTIONS`, colours equal `palette_colors`, ramps distinct, labels and patterns kept). Screenshots exist and were viewed (1280×720): ramp/dot differ per palette, `Low`/`High` and hatch/dots visible in all four. |
| 8 | Inspector tone-2 row warning colour + icon | DONE | `ui/inspector/inspector_card.gd:41-44`, `:161-164` `get_row_icon()`, `:405-424` tone 2 gets `Tokens.GOLD_500` value plus a 12 px `WarningIcon` (`ti-info-circle`; asset `assets/icons/tabler/ti-info-circle.svg` exists) with tooltip `Warning`; other tones null. Test: `tests/test_ux25_unfinished.gd:262-283`. Rows/actions still duck-typed from the target. |
| 9 | Tests in `tests/test_ux25_unfinished.gd` | DONE | 5 tests, 79 assertions, 0 failures. All four required cases present and would fail if the feature were removed: banned-copy scan of real controls and copy constants; provider-less absent / provider appears / provider lost; legend follows each palette; tone-2 style + icon. Nodes freed, overlay state restored. |
| 10 | Report files | DONE | `UX2.5.report.md` has files, commands + exit codes, handoffs (names/signatures), F-numbers (F13 closed, F19 overlay half closed), visual evidence, CRs (none new), known gaps. `UX2.5.done` = `PASS`. |

## 2. Lane discipline

UX2.5 changes, all inside the write grant:
- `ui/inspector/inspector_card.gd`
- `ui/overlays/overlay_catalog.gd`, `ui/overlays/overlay_picker.gd`, `ui/overlays/overlay_legend_chip.gd`, new `ui/overlays/overlay_ramp_bar.gd` (+ `.uid`)
- `ui/chrome/utility_bar.gd`
- `ui/building_creator/creator_catalog.gd`, `ui/building_creator/creator_tool_tile.gd`
- `ui/building_pool/building_pool_panel.gd` (only the not-connected note line, diff verified)
- `tests/test_ux25_unfinished.gd` (+ `.uid`)
- Existing tests only in the coming-soon / not-connected clause: `tests/test_inspector.gd`, `tests/test_utilities.gd`, `tests/test_bc14_hud.gd`, `tests/test_bc63_hud_workflows.gd`, `tests/test_finish_swatch.gd`.
  - Small scope note: `tests/test_finish_swatch.gd` `test_picking_a_paint_colour_repaints_every_finish_thumbnail` swapped its fixture from `BuildingStudio.StudioSession.finish_rows()` (browse-only, now hidden) to `FacadeModule.tool_rows(FacadeModule.TAB_FINISHES)`. It does not assert the banned copy, but the fixture change is required by the hide rule; behaviour is unchanged and the real Studio still shows all finishes (verified in `session_catalog()` and the Studio screenshot).

Out-of-grant files in the working tree, attributed to the other wave-2 tasks or the integrator (not UX2.5):
- UX2.1: `ui/HUDRoot.gd`, `ui/chrome/flyout_drawer.gd`, `icon_button.gd`, `mode_button.gd`, `mode_switcher_module.gd`, `money_panel.gd`, `tool_strip.gd`, `view_panel.gd`, new `ui/chrome/shortcut_text.gd` (+ `.uid`), `ui/vitals/vitals_module.gd`, `tests/test_hv11_regions.gd`, new `tests/test_ux21_chrome.gd` (+ `.uid`). (HUDRoot.gd diff is UX2.1's tool-strip/settings routing, not UX2.5.)
- UX2.2: `ui/flyout/catalog_column.gd`, `ui/flyout/flyout_content.gd`, `ui/config/config_schemas.gd`, `tests/test_hv21_catalog.gd`, new `tests/test_ux22_catalog_settings.gd` (+ `.uid`).
- UX2.3: `ui/community/community_planner_hud.gd`, `planner_review_card.gd`, `planner_selection_card.gd`, `planner_step_panel.gd`, `planner_tips.gd`, `tests/test_hv31_planner_columns.gd`, `tests/test_cp15_hud.gd`, `test_cp35_hud_panels.gd`, `test_cp44_hud_review.gd`, `test_cp54_hud_polish.gd`, new `tests/test_ux23_planner_review.gd` (+ `.uid`).
- UX2.4: `ui/minimap/mini_map_module.gd`, `mini_map_render_model.gd`, `mini_map_snapshot.gd`, `mini_map_view.gd`, new `tests/test_ux24_minimap.gd` (+ `.uid`).
- Integrator: `tests/test_hud_binding.gd:1553`, `tests/test_hud_chrome.gd:572,574`, `tests/test_review_fixes.gd` — the three updates the task described, confirmed in the diff; all three files now pass.
- `docs/CONTRACT-REQUESTS.md` untouched. No new `ui/ → systems/` import (architecture test passes).

## 3. Commands run (all from `cd /d/projects/Blockscape`)

| Command | Real summary | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux25_unfinished` | `test_ux25_unfinished.gd 79 assertions, 0 failures` / `tests: 79 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh` (full suite, background) | **Did not finish — stopped at the seeded cp55 fuzz.** 63 files (`test_architecture.gd` … `test_cp54_hud_polish.gd`), **20,070 assertions, 0 failures**. Then `test_cp55_invariants.gd::test_three_hundred_seeded_boundaries_hold_every_invariant` printed `cp55 fuzz: 0/300 boundaries, 10461 ms` and `cp55 fuzz: 25/300 boundaries, 589566 ms` (~2 h projected for 300). The tool cap (5 min per sync command) forced a stop; the background process was stopped at 25/300. No final `tests:` line, no exit code. | no exit (incomplete) |
| Remaining 55 files after `test_cp55_invariants.gd`, run in filter groups | All pass, **40,976 assertions, 0 failures** across: `cp55_repro` 204; `cp61_release` 219; `economy` 190; `finish_swatch` 496; `hud` (post-cp55: hud 539, hud_binding 669, hud_chrome 576; group total 3513/0); `hv` 5006/0 (9 files); `inspector` 283; `interaction` 326; `metrics` 248; `mobility` 327; `music` 222; `p61` 5505/0; `perf` (test_perf 223); `review_fixes` 147; `road` (road_math 423, rings 47, traffic 26); `sandbox_setup` 138; `save` 170; `scenarios` 288; `scene` 100; `sentiment` 594; `sim` 15733/0; `terrain_math` 190; `utilities` 325; `ux` 7669/1 (see transient below; ux25_unfinished 79/0); `zoning` 312. | 0 (see transient) |
| `bash scripts/test.sh ux21_chrome` ×2 (retry after the transient) | `test_ux21_chrome.gd 655 assertions, 0 failures` both times | 0 |
| Focused re-runs of the edited / updated test files | `inspector` 283/0; `utilities` 325/0; `finish_swatch` 496/0; `bc63_hud_workflows` 303/0; `hud_binding` 669/0; `hud_chrome` 576/0; `review_fixes` 147/0 | 0 |

Transient failure seen once in the combined `ux` group (out of UX2.5 lane):
`FAIL test_ux21_chrome.gd: test_regions_and_clock_hold_at_three_resolutions :: strip centred at (1280.0, 720.0): got 669.0000, want 640.0000 ± 1.0000`.
It passed alone twice. This is the same transient the UX2.5 report saw, in UX2.1's test, and is not caused by UX2.5 files.

## 4. Bugs and risks found

No real bug found in the UX2.5 code. No hits for: lost work, prompt/cancel, clock pause, input consumption, Esc cascades, undo offered when not possible, expiring notices, settings round-trip (the legend follows `set_value(&"access/palette", …)` → `setting_changed` and falls back to `standard` with no live `GameSettings.current`), banned player text, colour-only signal, single-child HUD level / repeated label, HUD overlap at 1280×720 (view panel with legend ends ~437 px, ToolStrip starts ~456 px in `UX2.5.overlays.png`), `ui/ → systems/`, frozen signatures, float money, unseeded RNG, tautological tests.

Minor nits (not blocking):
- `ui/overlays/overlay_picker.gd:37-38, 208`: `_group_labels` is written and never read (dead member).
- `ui/overlays/overlay_picker.gd:23`: `No overlays yet.` gives no next step. Nothing the player can do exists yet, so this is borderline against PLAN §2.
- `ui/overlays/overlay_legend_chip.gd:103-107`: for an info overlay whose provider has no data yet, the `Low`/`High` labels and ramp stay visible beside `no data yet` (a colour key with no data).
- `ui/building_creator/creator_catalog.gd:4-6`: header comment still says the empty state "names the module still to land" (stale comment).

## 5. PLAN.md §3 seams

Consumed exactly as frozen: `EventBus.setting_changed(key, value)`; `GameSettings.get_value(&"access/palette")`; `GameSettings.palette_colors(palette)` keys `ramp_low/ramp_mid/ramp_high`; palette values `standard/deuteranopia/protanopia/tritanopia`; contract §5c `OverlayService` calls (`has_provider`, `get_group`, `get_provider`, `get_heatmap`, `get_label`, `get_active`, `set_overlay`, `unregister_provider`) and `EventBus.overlay_toggled`. No PLAN §3 name, signature, key or action id changed. Additive names are the ones listed in the report (`OverlayCatalog.ids_with_provider/active_palette/ramp_colors/ramp_end_labels/ramp_patterns` + constants, `OverlayRampBar`, `OverlayLegendChip` getters, `OverlayPicker.EMPTY_NOTE/get_note_text`, `InspectorCard.get_row_icon`). `OverlayCatalog.COMING_SOON` removed with no remaining reference (grep verified). No contract request needed; CR-019 remains the reason for the 2 Hz poll.

## 6. Player-facing strings added or changed

- `No overlays yet.` (picker empty note) — describes the state; no next action exists. Borderline against "say what to do next".
- `Show <name> overlay` / `Hide <name> overlay` (picker chips and utility bar) — states the action.
- `No structure/roof/opening/finish/detail/site tools here` + `Pick another tab to choose a tool.` — gives the next step.
- `No saved templates yet` + `Save a design in the Studio and it appears here.` — gives the next step.
- `No saved designs yet. Make one in the Studio.` (building pool) — exact prompt wording, gives the next step.
- `Low` / `High` (ramp ends) — plain key labels.
- `Warning` (tone-2 icon tooltip) — names the icon.
- Removed: `Follow cam — coming in 0.3`; `coming in 0.2` (catalog const, picker and bar tooltips); `… tools are not connected yet`; `The template library is not connected yet`; `<name> — not available yet`; `The design library is not connected yet…`.
- Preexisting and unchanged: legend `no data yet`, flyout `No data yet`.
None of the added/changed strings contains a code, id, class name, `not ready`, `registry`, `coming in`, `Terraform`, `Landscape`, or cents.

## 7. Report claims vs reality

All measurable claims check out: 5 tests / 79 assertions; `check.sh` 549 scripts; architecture 903 assertions; every edited file is in the grant; the grep hit list and `COMING_SOON` removal are exact; pollution registers from `MetricsRoot`; the seven screenshots exist, are 1280×720, and show what the report describes (inspector rows in gold with icon, no Follow cam; picker with only live Noise/Pollution/Grids; legend `Low` ramp `High` with hatch/dots; four distinct palette ramps; Studio Finishes tab with 11 tiles and no not-connected copy). The three stale tests it listed (`hud_binding` 669/0, `hud_chrome` 576/0, `review_fixes` 147/0) now pass after the integrator's updates.

Minor inaccuracies (not false results):
- "Existing tests edited only where they assert a coming-soon or not-connected control" — the `test_finish_swatch.gd` paint-repaint fixture swap (see §2) is a small extension beyond that wording.
- The report lists `ui/overlays/overlay_ramp_bar.gd` both under "Files created" and under "Grant files not changed because they needed no edit (did not exist before)" — wording only.
- The report header says `ui/HUDRoot.gd` "was not edited"; true for UX2.5, but the tree has UX2.1 edits in that file.
- The windowed probe mounted a standalone HUD with fixture building rows and a fake pollution provider; it did not run `scenes/Main.tscn`, so real `BuildingInstance` rows, live `MetricsRoot` pollution and the real Settings switch were not viewed. The report marks this as left to the integrator (the prompt says "where possible"), so it is a limitation, not a false claim.

## 8. Remaining issues and next steps (outside UX2.5)

1. **Data flyout still shows unfinished overlay copy (UX2.2 grant).** `ui/flyout/flyout_content.gd:434-462` renders provider-less overlays as disabled `No data yet` tiles and, when none is live, the note `Overlay toggles light up here as soon as their provider registers. Heatmaps arrive with the 0.2 metric fields.` This is player-visible "coming" copy under PLAN §2. UX2.5 cannot edit it (outside grant) and gave an exact handoff in its report. Next step: UX2.2 or the integrator applies that handoff (skip unavailable rows, show `No overlays yet.` when none remain, drop the 0.2 note).
2. **Full suite runtime.** `test_cp55_invariants.gd`'s seeded fuzz takes ~10 s per boundary (~2 h for 300), so the full `scripts/test.sh` cannot finish in a normal review window. All other 118 test files pass (63 before cp55 in the single-process run, 55 after in groups). Next step: integrator runs the full gate to the end at wave close, or the project decides to shorten/exclude the cp55 fuzz from the routine gate.
3. **UX2.1 test flake.** `test_ux21_chrome.gd::test_regions_and_clock_hold_at_three_resolutions` failed once under load (`strip centred … got 669, want 640`) and passed alone twice. Next step: UX2.1 checks whether the test depends on layout timing or another test's settings.
4. **Real-game windowed check.** The integrator should do the live check listed in the report: select a building lacking utilities (gold `Not connected` rows with icon, `Connect water and power`), select a citizen (no Follow cam), open the overlay dropdown with `MetricsRoot` live (Pollution present, provider-less ones absent), switch each palette in Settings → Accessibility, open the Studio (no not-connected copy, plain Templates empty state), open the pool empty state.

Verdict: **OK**.
