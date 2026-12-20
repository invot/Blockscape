# UX2.2 — Review check (round 1)

Reviewer ran against `D:\projects\Blockscape` on `main`, uncommitted wave-2 tree (all five wave-2
tasks in one checkout). No project file was edited and the git state was not changed. Only this
file and `UX2.2.check.done` were written. Temporary probes were created for the real-HUD check
(`agent-runs/usability/wave-2/UX2.2.review_probe.gd`, `UX2.2.review_body.gd`,
`UX2.2.review_runner.gd`) and deleted after the runs, together with their temporary
`APPDATA`/`LOCALAPPDATA` folders; no other files remain from this review.

Sources read: `agent-runs/usability/wave-2/UX2.2.check.prompt.txt`,
`docs/usability/prompts/UX2.2.prompt.txt`, `agent-runs/usability/wave-2/UX2.2.report.md`,
`agent-runs/usability/wave-2/UX2.2.done`, `docs/usability/PLAN.md`, `skills/01-architecture-contracts.md`,
`skills/07-hud-pearl-glass.md`, `skills/08-testing-and-verification.md`, `skills/11-tools-and-input.md`,
`skills/10-agent-lanes-and-handoffs.md`, `CONTROLS.md`, `project.godot` (`[input]`); code:
`ui/flyout/flyout_content.gd`, `ui/flyout/catalog_column.gd`, `ui/config/config_schemas.gd`,
`ui/chrome/flyout_drawer.gd`, `ui/HUDRoot.gd`, `ui/widgets/road_thumb_tile.gd`,
`ui/settings/game_settings.gd`, `ui/world_read.gd`, `systems/interaction/RTSCamera3D.gd`,
`systems/roads/RoadService.gd`, `tests/test_ux22_catalog_settings.gd`,
`tests/test_hud_binding.gd`, `tests/test_hv21_catalog.gd`, `tests/test_review_fixes.gd`,
`tests/run_tests.gd`; diffs of all modified/untracked files in `git status`.

## 1. Deliverables and acceptance checks

| # | Task item | Status | Evidence |
|---|---|---|---|
| 1 | Names (F8 catalog side): `mode_label_for(&"landscape")` returns "Terrain"; no catalog string says Terraform or Landscape | **DONE** | `ui/flyout/flyout_content.gd:743-751` (`&"landscape"` → `"Terrain"`); terrain shape tile is "Shape" (`:177`); `ui/config/config_schemas.gd:109-110` terrain sheet title `"Terrain"`; `ui/chrome/flyout_drawer.gd:469-479` mode label `"Terrain"` (UX2.1 change). `grep Terraform\|Landscape` over `ui/flyout` finds only comments and internal ids (`&"landscape"`, `&"landscape_bulldoze"`, action `mode_landscape`); no visible string. Test `test_ux22_catalog_settings.gd:136` checks `tree_for` and `tabs_for` for all four modes × three contexts plus the terrain sheet. |
| 2 | Duplicates (F8): one obvious home per road/lot, tooltips say where the road goes, Build shows Lots only in the free-build sandbox and names the Community home; HV2.1 collapse/gating kept | **DONE** | Final map: **Terrain > Roads** = open-land home (`road_picker_rows(context, &"open_land")` `:193-223`, used by `terrain_tree()` around `:954-983`; 4 `road_thumb` rows, description "Lays this road on open land, outside communities. Click the start and end, or drag to draw."); **Community > Streets** = in-community entry (`_street_subs()` `:937-952` calls `road_picker_rows(context, &"community")`, description "Lays this road inside this community. …"); **Community > Lots** = lot home (`community_tree()` `:882` `_lot_category(...)`, items `:851-870`: Place lot, Erase, Lot rules); **Build > Lots** only when `context.free_build` (`build_tree()` `:772-800`, insert at `:789-792`), every item description ends "Find lots in Community > Lots." (`:871-880`). Tooltips reach the drawer: `ui/chrome/flyout_drawer.gd:885-892` sets `thumb.tooltip_text` from the row description after `RoadThumbTile.setup()` (integrator edit); RoadThumbTile's own tooltip (`ui/widgets/road_thumb_tile.gd:56`) is overridden. Gates/reasons/CTAs unchanged (`_gate` `:759-763`; community gate `:926-931`); tests `:162`, `:214`; `test_hv21_catalog` 378/0. |
| 3a | Settings tree: **Camera** (edge pan, pan speed, zoom speed, invert orbit), **Accessibility** (colour palette, show tips, "Show tips again" calling `GameSettings.reset_tips()`), **Autosave** (Off / 2 / 5 / 10 minutes) on Game next to Save and quit | **DONE** | `settings_tree()` `:987-1015`: 8 straight-to-card categories in order Game, Graphics, Sound, Music, Difficulty, Controls, Camera, Accessibility; Game items `[rows[4] "Save and quit", _autosave_row(context)]` (`:1009`); `_camera_rows()` `:1216-1250` (4 controls); `_accessibility_rows()` `:1253-1278` (palette, Show tips, Tips card with action `SETTING_RESET_TIPS` "Show tips again"); `_autosave_row()` `:1281-1291` (4 options). Controls map ids→PLAN §3.3 keys in `SETTING_CONTROL_KEYS` `:1024-1032`; `apply_setting_control()` `:1141-1155` writes through `GameSettings.set_value()`; `handle_setting_action()` `:1158-1168` calls `reset_tips()`; `_context_for` includes `"prefs"` `:97` and `_pref()` `:1172-1183` reads `get_value()` so the sheet reflects stored values on reopen. Tests `:244`, `:303`, `:366`. |
| 3b | "Every control writes through `GameSettings.set_value()` and reflects `get_value()` when the sheet reopens" | **DONE (verified through the real HUD)** | Real-HUDRoot probe (see §2): all 7 controls wrote `user://settings.cfg` and the live `GameSettings`; reopening the sheet showed edge_pan=false, pan_speed 150 %, zoom_speed 75 %, invert_orbit=true, palette `deuteranopia`, show_tips=true, autosave 2 minutes. Drawer emits `setting_changed(id, raw)` (`flyout_drawer.gd:1051-1081, 1172-1173`); `HUDRoot._on_flyout_setting()` `:1121-1126` forwards every non-music id to `FlyoutContent.apply_setting_control()`. |
| 3c | "UI scale moved here [Accessibility] from Graphics if it fits the no-repeat rule" | **PARTIAL — deferred, outside the write grant** | UI scale stays in the Graphics display sheet (`ui/settings/game_settings.gd:510-547` `display_schema`, field "Interface scale (80 to 150 %)"), still reachable; the Graphics card is titled "Display" so the no-repeat rule holds. Moving it needs `ui/settings/game_settings.gd` and `tests/test_hud_binding.gd`'s pinned 5-field display-schema assertion, both outside the UX2.2 grant (`ui/flyout/**`, `ui/config/**`, `ui/widgets/setting_card.gd`, `ui/widgets/chip_group.gd`, the two test files). The report states this deliberately and correctly. No Accessibility card repeats "Accessibility". |
| 4 | Controls page (F20): full map from CONTROLS.md grouped Camera, Modes, Editing, Planner, Studio; corrected mode keys (1 Terrain, 2 Build, 3 Community, 4 Settings); InputMap read where an action exists; includes right-drag pan, right click, R, `,` `.`, P, Enter, Shift, Ctrl, `[` `]`, F12 only in developer builds; read-only | **DONE** | `CONTROL_GROUPS` `:1299`; `controls_groups()` `:1305-1311`; rows `_camera_key_rows` `:1450-1461`, `_mode_key_rows` `:1462-1471`, `_editing_key_rows` `:1474-1496` (F12 gated on `OS.is_debug_build()` `:1490-1491`), `_planner_key_rows` `:1499-1515`, `_studio_key_rows` `:1518-1538`; `controls_rows()` `:1541-1563` (3-per-column dense lists, `read_only: true`). InputMap helpers `_pan_label`, `_mouse_drag_label`, `_zoom_label`, `input_action_names/input_action_label` `:1340-1448` read `project.godot` actions (`mode_landscape`=1, `mode_build`=2, `mode_community`=3, `mode_settings`=4; `camera_orbit`, `camera_pan_drag`, `rotate_45`, `rotate_neg_15/pos_15`, `demolish`, `undo`, `redo`, `ui_cancel` built-in Escape; `screenshot` F12). Old `KEY_MAP` removed. No rebinding path. Pressing a read-only row emits only a drawer-internal `key:…` id that `HUDRoot._on_flyout_action()` does not forward to the bus (falls through after the known prefixes, `ui/HUDRoot.gd:1293-1362`). Test `:415`. |
| 5 | Keep "Save and quit" working through the HUD's confirm path (rows only) | **DONE** | `settings_tree()` Game items keep `rows[4]` "Save and quit" with actions `save`, `load`, `quit_menu`, `quit_desktop` (`ui/flyout/flyout_content.gd:668-677`); `HUDRoot._forward_game_action()` unchanged (`ui/HUDRoot.gd:1370-1383`). Test `:244` asserts all four action ids. Gate results: `test_hud_binding` 669/0 (`test_settings_save_load_quit_answer_with_a_toast`), `test_ux11_game_menu` 290/0, `test_save` 170/0. |
| T1 | Tests in `tests/test_ux22_catalog_settings.gd`: no tree label says Terraform/Landscape | **DONE** | `:136` (trees + legacy tabs across 4 modes × 3 contexts + terrain sheet). |
| T2 | Settings has Camera and Accessibility with one control per §3.3 key, Game has autosave | **DONE** | `:244` (includes every `GameSettings.FROZEN_KEYS` covered; Camera 4, Accessibility 3 rows, Autosave labels literal, Save and quit ids). |
| T3 | Each control round-trips through GameSettings (throwaway path) | **DONE** | `:303` (`session_dir("ux22_settings")/settings.cfg`, all 7 controls + reset tips; refused invalid values leave state unchanged; restores `SaveService.autosave_minutes`, deletes file). |
| T4 | Controls page has every group, mode keys match InputMap | **DONE** | `:415` (5 groups/captions in order; mode keys equal `_input_map_primary_key`; required tokens; F12 iff `OS.is_debug_build()`; P names planner and road profile). |
| T5 | Every gated category still has a reason and a CTA | **DONE** | `:214` (all modes × 3 contexts; exact `NEED_COMMUNITY`/`GOTO_PLAN` and `BUILD_NEEDS_LOT`/`GOTO_LOTS` kept). |
| T6 | No label repeats its parent, every mode × three contexts | **DONE** | `:475` (reuses `CatalogTree.label_pairs`; also no single-child sub level, no subs+items mix, no empty sub, no item equal to category). |

File count check: 8 `test_*` functions, `test_ux22_catalog_settings.gd 5353 assertions, 0 failures`.

## 2. Integrator follow-up verified through the real HUD (not just FlyoutContent)

A temporary probe mounted the real `res://ui/HUDRoot.tscn` at 1280×720 plus a real `RTSCamera3D`
under the root, with isolated `APPDATA`/`LOCALAPPDATA`, and drove the real drawer controls,
`HUDRoot._on_flyout_setting()` / `_on_flyout_action()` and `EventBus.setting_changed`.
Result: **`UX22 REVIEW PROBE PASSES=45 FAILURES=0`, exit 0**.

- **Camera controls**: real `CheckButton` toggle → `GameSettings` `controls/edge_pan=false` →
  `setting_changed` → live `RTSCamera3D.edge_pan_enabled=false`. Pan speed option index 3 →
  `controls/pan_speed=150` → camera `pan_speed_scale=1.5`; zoom speed index 1 → `zoom_speed=75` →
  camera `zoom_speed_scale=0.75`; invert orbit check → `controls/invert_orbit=true` → camera
  `invert_orbit=true`.
- **Accessibility**: palette option index 1 → `access/palette=deuteranopia` + `setting_changed`;
  Show tips check off → `game/show_tips=false`; real **Show tips again** button
  (`get_action_button(&"settings_reset_tips")`) → `show_tips=true`, `tips_seen` empty,
  `setting_changed` emitted for `game/show_tips`. `HUDRoot.gd:1293-1296` now runs
  `FlyoutContent.handle_setting_action()`.
- **Game**: Autosave option index 1 → `game/autosave_minutes=2` and
  `SaveService.autosave_minutes=2`.
- **Persistence**: `user://settings.cfg` held all six changed values; reopening the drawer
  (`close()` + `open_with(&"settings")`) showed the stored state on every control.
- **Road tooltips through the real drawer**: with live-shaped picker rows
  (`FlyoutContent.tree_for()` → `FlyoutDrawer.set_tree()`), Terrain > Roads rendered 4
  `RoadThumbTile`s whose tooltips read "Lays this road on open land, outside communities. …";
  Community > Streets thumbnails (Roads sub, 2 rows) read "Lays this road inside this community. …".
  `flyout_drawer.gd:885-892` is the path that applies the row description; it is live.
- **Minor observation from the probe**: after **Show tips again** while the Show tips switch was
  off, the still-visible switch reads `pressed=false` until the sheet is reopened (stored value is
  `true`; reopened sheet shows it on). See §5.

## 3. Lane discipline

UX2.2 wrote only inside its grant:

- `ui/flyout/flyout_content.gd` (614 changed lines), `ui/flyout/catalog_column.gd` (+11:
  `_reveal_selected()`), `ui/config/config_schemas.gd` (terrain title), `tests/test_ux22_catalog_settings.gd`
  (+ `.uid`), `tests/test_hv21_catalog.gd` (only the Settings category-id assertion, `:132`), plus
  the `agent-runs/usability/wave-2/UX2.2.*` screenshots/report/done. `ui/widgets/setting_card.gd`
  and `ui/widgets/chip_group.gd` are unchanged.
- No `project.godot`, `core/`, `systems/`, or another lane's file has a UX2.2 change. The integrator
  edited `ui/HUDRoot.gd:1114-1126, 1293-1296` and `ui/chrome/flyout_drawer.gd:889-891` after the
  report (as recorded in the report's requests) and `tests/test_hud_binding.gd:1553` (Terraform →
  Terrain).

Other uncommitted files belong to other wave-2 lanes / the integrator per their grants:

- UX2.1: `ui/HUDRoot.gd` (tool strip fit + the integrator UX2.2 wiring), `ui/chrome/flyout_drawer.gd`
  (mode_label + integrator tooltip), `ui/chrome/icon_button.gd`, `mode_button.gd`,
  `mode_switcher_module.gd`, `money_panel.gd`, `tool_strip.gd`, `view_panel.gd`, new
  `ui/chrome/shortcut_text.gd` (+ `.uid`), `ui/vitals/vitals_module.gd`, `tests/test_hv11_regions.gd`,
  new `tests/test_ux21_chrome.gd` (+ `.uid`).
- UX2.3: `ui/community/community_planner_hud.gd`, `planner_review_card.gd`,
  `planner_selection_card.gd`, `planner_step_panel.gd`, `planner_tips.gd`, new
  `tests/test_ux23_planner_review.gd` (+ `.uid`), `tests/test_hv31_planner_columns.gd`,
  `tests/test_cp44_hud_review.gd`.
- UX2.4: `ui/minimap/mini_map_module.gd`, `mini_map_render_model.gd`, `mini_map_snapshot.gd`,
  `mini_map_view.gd`, new `tests/test_ux24_minimap.gd` (+ `.uid`).
- UX2.5: `ui/inspector/inspector_card.gd`, `ui/overlays/overlay_catalog.gd`,
  `overlay_legend_chip.gd`, `overlay_picker.gd`, new `ui/overlays/overlay_ramp_bar.gd` (+ `.uid`),
  `ui/chrome/utility_bar.gd`, `ui/building_creator/creator_catalog.gd`, `creator_tool_tile.gd`,
  `ui/building_pool/building_pool_panel.gd`, new `tests/test_ux25_unfinished.gd` (+ `.uid`).
- Integrator / other-lane test updates: `tests/test_bc14_hud.gd`, `test_bc63_hud_workflows.gd`,
  `test_cp15_hud.gd`, `test_cp35_hud_panels.gd`, `test_cp54_hud_polish.gd`, `test_finish_swatch.gd`,
  `test_hud_binding.gd`, `test_hud_chrome.gd`, `test_inspector.gd`, `test_review_fixes.gd`,
  `test_utilities.gd`.

No file outside UX2.2's grant is attributable to UX2.2.

## 4. Commands run (from `cd /d/projects/Blockscape`)

| Command | Exit | Real summary |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh ux22_catalog_settings` | 0 | `test_ux22_catalog_settings.gd  5353 assertions, 0 failures` / `tests: 5353 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd            903 assertions, 0 failures` / `tests: 903 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh hud_binding` | 0 | `test_hud_binding.gd             669 assertions, 0 failures` / `tests: 669 assertions, 0 failures` / `test.sh: OK` (the report's stale Terraform assertion at `:1553` is now `Terrain`) |
| `bash scripts/test.sh` (full) | **not completed** | Started as a background process. Every test file alphabetically through `test_cp54_hud_polish.gd` ran; only two failures printed: `test_bc42_assembly.gd 202 assertions, 1 failures` and `test_bc64_creator_integration.gd 300 assertions, 1 failures`; every other file 0 failures (incl. `test_cp53_perf.gd 131/0`, `test_cp54_hud_polish.gd 394/0`). Then entered `test_cp55_invariants.gd` seeded fuzz; only visible progress line `cp55 fuzz: 0/300 boundaries, 10449 ms` (stdout buffered). Stopped there after ~20 minutes because the 300-boundary × 4-pattern × 2-alley fuzz alone needs ~50 minutes. **No final summary line and no exit code; `test_cp55_invariants.gd` did not complete — this is not a full-suite pass.** |
| Remaining 55 files after `test_cp55_invariants.gd`, one headless process (`run_tests.gd` logic, isolated `APPDATA`/`LOCALAPPDATA`) | 1 | `tests: 41175 assertions, 1 failures (55 files)`. The one failure is order-dependent and outside UX2.2: `test_ux21_chrome.gd: test_regions_and_clock_hold_at_three_resolutions :: strip centred at (1280.0, 720.0): got 669.0000, want 640.0000 ± 1.0000`. Every other file 0 failures. |
| `bash scripts/test.sh`-equivalent single files alone (isolated app data) | 0 | `test_bc42_assembly.gd 202 assertions, 0 failures`; `test_bc64_creator_integration.gd 326 assertions, 0 failures` (note: the full run reported only 300 assertions for it, so a test there exited early in-suite); `test_ux21_chrome.gd 655 assertions, 0 failures`. |
| Real-HUDRoot probe (§2) | 0 | `UX22 REVIEW PROBE PASSES=45 FAILURES=0` |

Key lines from the 55-file continuation: `test_hv21_catalog.gd 378/0`, `test_hv41_release.gd 1291/0`,
`test_hud_binding.gd 669/0`, `test_review_fixes.gd 147/0`, `test_save.gd 170/0`,
`test_ux11_game_menu.gd 290/0`, `test_ux01_seams.gd 356/0`, `test_music.gd 222/0`,
`test_ux22_catalog_settings.gd 5353/0`, `test_ux23_planner_review.gd 193/0`,
`test_ux24_minimap.gd 48/0`, `test_ux25_unfinished.gd 79/0`.

Failures belonging to other tasks (not UX2.2): `test_bc42_assembly.gd` and
`test_bc64_creator_integration.gd` in the full-suite process (both pass alone: 202/0, 326/0;
building-creator lane, order/shared-state issue), and `test_ux21_chrome.gd` in the continuation
process (passes alone 655/0; UX2.1's new test). UX2.2's own gates all pass.

Windowed run: not re-run by the reviewer. The lane's 16 screenshots were opened and inspected
(all 1280×720 PNGs): `catalog_terrain` (Terrain title, Shape/Roads/Water/Plants, no
Terraform/Landscape), `terrain_roads` (road thumbnail grid), `catalog_community`, `catalog_build`,
`catalog_settings`, `settings_game` (Save and quit next to Autosave 5 minutes), `settings_camera`
(Edge pan, Pan speed, Zoom speed, Invert orbit partly off the right chevron), `restart_camera`
(Edge pan off, Pan speed 150 % after restart), `settings_accessibility` (category column scrolled
to Accessibility; palette, Show tips, Tips/Show tips again partly off the right edge),
`settings_controls` (Camera and Modes columns with InputMap keys), `settings_graphics/sound/music`,
`camera_changed`, `accessibility_changed`, `restart_accessibility`. My probe independently
confirms the live behaviour those screenshots claim.

## 5. Bugs and failure scenarios checked

No blocking bug found in UX2.2's files. Minor, non-blocking observations:

1. **Show tips again leaves the visible Show tips switch stale until the sheet is reopened**
   (`ui/HUDRoot.gd:1293-1296` → `FlyoutContent.handle_setting_action()` `:1158-1168` →
   `GameSettings.reset_tips()`; no flyout refresh follows). Scenario: player switches Show tips
   off, presses Show tips again; tips return and `game/show_tips` is true, but the switch still
   shows off. Confirmed in the real-HUD probe (`INFO visible Show tips checkbox after reset:
   pressed=false`; the reopened sheet shows it on). The task requires "reflects `get_value()`
   when the sheet reopens", which holds. Next step: refresh the flyout (or update the checkbox)
   after `reset_tips()`.
2. **Settings category column at 1280×720 hides Accessibility below the fold without a visible
   scroll affordance** (`ui/flyout/catalog_column.gd:139-182`: 8 rows × 19 px in a band that shows
   ~6; `vertical_scroll_mode = AUTO`, but no scrollbar/thumb is visible in
   `UX2.2.catalog_settings.png` / `settings_camera.png`). Wheel scroll works and
   `_reveal_selected()` scrolls a selected row into view, but a player who does not guess the
   wheel cannot see Accessibility. The report already lists this as remaining work #4. Next step:
   a visible scroll indicator/chevron for the column or tighter rows.
3. **No automated test covers the HUDRoot wiring path** (`_on_flyout_setting()` forwarding and
   `handle_setting_action()` in `_on_flyout_action()`). `tests/test_ux22_catalog_settings.gd:366`
   checks the drawer emits and `:303` checks `FlyoutContent` helpers, so a regression in HUDRoot
   would still pass the suite. Verified manually this round (45/0 probe). Next step: add a
   HUD-mounted test (pattern of `tests/test_hud_binding.gd::_make_hud`) asserting toggle →
   `GameSettings` and Show tips again → `reset_tips()`.
4. **UI scale stayed in Graphics** (task item 3 conditional; see §1 row 3c) — integrator decision,
   not a lane defect.
5. **Order-dependent failures in other lanes' tests** (§4): `test_bc42_assembly`,
   `test_bc64_creator_integration`, `test_ux21_chrome`. Next step: integrator finds the shared
   state leak; they are not UX2.2 files.

Checked and clean (with the new code included):

- Work lost without a prompt / prompt that cannot be cancelled / fires when nothing is dirty:
  UX2.2 touches no save or prompt path; Save and quit rows are unchanged and route through the
  UX1.1 confirm path (`test_hud_binding` 669/0, `test_ux11_game_menu` 290/0).
- Clock left paused after a modal closes; Esc/right-click cascades; undo offered when
  `CommandStack` cannot undo; notices that never expire or pile up; input over empty HUD space or
  the world stealing input from a modal: UX2.2 adds no modal, tool, prompt, clock call, undo
  action or notice; out of scope for its diff.
- Settings round-trip / `setting_changed`: all 7 controls verified through the real HUD and the
  settings file; `reset_tips()` emits `game/tips_seen` and `game/show_tips` (`ui/settings/game_settings.gd:337-342`,
  `tests/test_ux01_seams.gd:524`).
- PLAN §2 strings: no codes, internal ids, class names, "not ready", "registry", "coming in",
  "Terraform", "Landscape" or cents in any UX2.2 visible string (see §7). `grep` over `ui/flyout`
  and the new test confirm; "The road lane is not loaded…" note predates UX2.2.
- Colour used as the only signal: no new state is signalled by colour; palette names are words,
  controls are labelled, tips reset is a labelled button.
- Single-child HUD level or repeated parent label: test `:475` passes for every mode × three
  contexts; Settings has 8 categories each straight to cards, no sub column
  (`tests/test_hv21_catalog.gd:132`).
- Overlapping HUD regions: Settings cards live inside the existing drawer band and scroll
  horizontally with the existing right chevron; nothing overlaps at 1280×720 in the screenshots;
  no new HUD region was added. (UX2.1's region tests own 1920×1080/2560×1440; `test_hv11_regions`
  146/0, `test_ux21_chrome` 655/0 alone.)
- `ui/` importing `systems/`: none; `test_architecture` 903/0 (enforces the layer rules).
- Frozen-signature changes: none; see §6. Float money: none touched; no money string in new UI.
  Unseeded RNG: none in UX2.2 files.
- Tests that assert nothing / only re-assert the implementation: the 5353 count is dominated by
  exhaustive no-repeat loops, but the file also asserts observable state (GameSettings values and
  cfg round trip, drawer `CheckButton`/`OptionButton` emission, InputMap equality, gate
  reasons/CTAs), and each test would fail if the feature were removed. The gap is #3 above.

## 6. Frozen seams vs PLAN.md §3

- §3.3 keys/values: uses `GameSettings.KEY_EDGE_PAN`, `KEY_PAN_SPEED`, `KEY_ZOOM_SPEED`,
  `KEY_INVERT_ORBIT`, `KEY_AUTOSAVE_MINUTES`, `KEY_SHOW_TIPS`, `KEY_TIPS_SEEN`, `KEY_PALETTE`
  (`ui/flyout/flyout_content.gd:1024-1032`); option tables are the §3.3 values (50/75/100/150/200;
  0/2/5/10; standard/deuteranopia/protanopia/tritanopia) read from `GameSettings.*_OPTIONS`; bools
  for the three checks. Writes go through `GameSettings.set_value()`; reads through
  `get_value()`; reset through `reset_tips()`. Match.
- §3.1 `EventBus.setting_changed(key: StringName, value: Variant)`: emitted by `GameSettings`,
  never by UI. No new signal added. Match.
- §3.4 action ids: `save`, `load`, `quit_menu`, `quit_desktop` unchanged; road pick ids stay
  `road_pick:<id>`; lot actions unchanged. The Show tips again button's id
  `settings_reset_tips` is drawer/HUD-internal (`FlyoutDrawer.action_requested` →
  `HUDRoot._on_flyout_action`), not a bus id and not in §3.4. Match.
- §3.5 camera: consumes the four `controls/*` values unchanged; `RTSCamera3D.gd:57-70` maps
  percent/100 and bools. Match.
- Additive helpers in `ui/flyout/flyout_content.gd` (not frozen): `SETTING_CONTROL_KEYS`,
  `SETTING_RESET_TIPS`, `CAMERA_SPEED_LABELS`, `AUTOSAVE_LABELS`, `PALETTE_LABELS`,
  `settings_values`, `setting_key_for`, `setting_options`, `setting_control_value`,
  `apply_setting_control`, `handle_setting_action`, `CONTROL_GROUPS`, `CONTROLS_PER_COLUMN`,
  `controls_groups`, `controls_rows`, `input_action_names`, `input_action_label`, and the optional
  `placement` argument on `road_picker_rows`. Existing callers keep working. No mismatch found,
  no contract request needed.

## 7. Player-facing strings added or changed

| String | Where | Verdict |
|---|---|---|
| "Lays this road on open land, outside communities. Click the start and end, or drag to draw." | `flyout_content.gd:198-203` (Terrain > Roads thumbnails) | Good: where the road goes + next step. |
| "Lays this road inside this community. Click the start and end, or drag to draw." | same (Community > Streets thumbnails) | Good. |
| "Find lots in Community > Lots." (appended to each sandbox Build > Lots tooltip) | `flyout_content.gd:871-880` | Good: names the home. |
| "Edge pan" / "Pan when the mouse touches the screen edge" | `:1216-1233` | Good: plain, says what it does. |
| "Pan speed" / "How fast the camera pans across the district"; "Zoom speed" / "How fast the mouse wheel zooms" | `:1234-1247` | Good. |
| "Invert orbit" / "Reverse the mouse drag direction when orbiting" | `:1248-1250` | Good. |
| "Colour palette" / "Colours that stay distinct for colour-blind players"; "Standard", "Red-green, green weak", "Red-green, red weak", "Blue-yellow" | `:1253-1267` | Good: plain words, no codes. |
| "Show tips" / "Show first-run tips on the map"; "Tips" / "Bring back the tips you skipped or dismissed"; "Show tips again" | `:1268-1278` | Good: button says what it does. |
| "Autosave" / "Save automatically while you work"; "Off", "2 minutes", "5 minutes", "10 minutes" | `:1281-1291` | Good. |
| Pan/zoom speed options "50 %", "75 %", "100 %", "150 %", "200 %" | `:1034` | Good. |
| Controls page rows: e.g. "Pan — W A S D or arrows", "Pan at the edge — Screen edge", "Turn 45° left / right — Q / E", "Orbit — Middle mouse drag", "Drag the map — Left mouse drag", "Pan — Right mouse drag", "Zoom — Mouse wheel", "Frame selection — F", "Terrain 1 / Build 2 / Community 3 / Settings 4", "Cycle modes Tab", "Open Build B", "Planner / road profile P", "Use tool", "Cancel stroke", "Cancel / close", "Undo", "Redo", "Demolish", "Grid snap", "Rotate +45°", "Rotate −15° / +15°", "Pause or resume", "Save screenshot", "Place / select", "Move handle", "Draw street", "Close outline", "Remove last point", "Delete item", "Suspend snapping", "Constrain 0° / 45° / 90°", "Lot brush narrower / wider", "Go to Review / commit", "Cancel gesture, leave step", "Cancel gesture / item menu", "Draw block or run", "Resize block", "Move block", "Move run / reshape", "Snaps to 45°", "Frame building", "Top view", "3/4 view", "Paint wall faces", "Delete selection", "Undo slider step", "Cancel drag / close" | `:1450-1538` | Key-map action names, same style as the old page; keys are read from InputMap so they cannot drift. Two Camera rows read "Pan" (keys vs right mouse drag); the key column disambiguates. No codes/ids/forbidden words. |
| "Terrain" sheet title | `ui/config/config_schemas.gd:110` | Good. |

No string in the UX2.2 diff breaks PLAN §2.

## 8. Report claims vs reality

True (re-verified): 8 tests / 5353 assertions / 0 failures in `tests/test_ux22_catalog_settings.gd`;
`check.sh` `549 scripts, 0 parse failures`; `architecture` 903/0; `hv21_catalog` 378/0;
`hv41_release` 1291/0; `save` 170/0; `ux01_seams` 356/0; `music` 222/0; `ux11_game_menu` 290/0
(report said 291 — another lane's file changed since; still 0 failures); file list and edits all
inside the grant; `test_hv21_catalog.gd` changed only at the Settings category ids; UI scale
deliberately left in Graphics with the grant reason; road/lot final map; Controls page groups and
keys; windowed screenshots exist and are 1280×720 and consistent with the report's descriptions;
the report's remaining-work item 1 (HUDRoot wiring + road tooltip) was completed by the
integrator and is verified working through the real HUD in §2 (45/0).

No false claims found. Notes:

- The report's stale outside-grant test counts (`hud_binding` 669/1, `review_fixes` 147/3) were
  accurate at report time; the integrator has since updated both and they now pass 669/0 and 147/0.
- The report's windowed probe logs (`PASSES=82`, `PASSES=12`) cannot be re-run because the probe was
  deleted; the screenshots and my independent real-HUD probe corroborate the behaviour. The
  report's statement that the click path was NOT RUN end-to-end through HUDRoot alone is now
  superseded — it was run this round (45/0).
- `UX2.2.done` says `PASS`; headless gates pass, and the remaining gaps are the documented
  conditional/outside-grant items above.

## 9. Verdict

**OK.** Every deliverable is implemented in UX2.2's files, the six test bullets are present and
passing, lane discipline holds, seams match PLAN §3, no player-facing string breaks PLAN §2, and
the integrator follow-ups (`_on_flyout_setting()` forwarding, Show tips again → `reset_tips()`,
road thumbnail tooltip) work through the real `HUDRoot` (probe: 45 passes, 0 failures). The
conditional UI scale relocation is blocked by the write grant and openly reported; the remaining
items are minor non-blocking notes with next steps (§5): stale Show tips switch after reset, no
visible scroll affordance for the 8th Settings category at 1280×720, no automated test for the
HUDRoot wiring path, and the full-suite completion (`test_cp55_invariants.gd` ~50-minute fuzz still
unfinished). Order-dependent failures in `test_bc42_assembly`, `test_bc64_creator_integration` and
`test_ux21_chrome` pass alone and are not UX2.2 files.
