# UX2.1 — Readable chrome: labels, keys, meters, clock: report

Lane: H · chrome. Branch `main`, single worktree `D:/projects/Blockscape`. No commits.

## Files created
- `ui/chrome/shortcut_text.gd` (+ `ui/chrome/shortcut_text.gd.uid`) — `ShortcutText`: input-action key names read from InputMap at runtime.
- `tests/test_ux21_chrome.gd` (+ `.uid`) — 5 tests, 655 assertions, all passing.
- Screenshots in `agent-runs/usability/wave-2/` (27 PNGs, 1280x720 / 1920x1080 / 2560x1440):
  - `UX2.1.chrome_<WxH>.png` (3)
  - `UX2.1.happy_overlay_<WxH>.png` (3)
  - `UX2.1.tooltip_top_left_<WxH>.png`, `UX2.1.tooltip_top_centre_<WxH>.png`, `UX2.1.tooltip_top_right_<WxH>.png` (9)
  - `UX2.1.tooltip_mode_terrain_<WxH>.png`, `..._build_...`, `..._community_...`, `..._settings_...` (12)
- `agent-runs/usability/wave-2/UX2.1.report.md` (this file), `UX2.1.done`.

## Files edited (all inside the UX2.1 grant)
- `ui/HUDRoot.gd` — `layout_for_size()` calls `_tool_strip.fit_to_width(viewport.x)` before measuring the top strip.
- `ui/chrome/icon_button.gd` — optional text caption beside the glyph (`set_caption`, `set_caption_visible`, `is_caption_visible`, `get_caption_text`); glyph-only size unchanged when hidden.
- `ui/chrome/tool_strip.gd` — undo/redo/grid tooltips from InputMap (`Undo (Ctrl+Z)`, `Redo (Ctrl+Shift+Z)`, `Grid snap (G)`; no more on/off text); Select / Sample / Bulldoze captions; `LABELS_MIN_WIDTH := 1600.0`, `fit_to_width(width)`, `set_labels_visible(value)`, `are_labels_visible()`.
- `ui/chrome/view_panel.gd` — view-button tooltips read InputMap: `Zoom in (Wheel up)`, `Zoom out (Wheel down)`, `Rotate 45° (R)`, `Frame selection (F)`. Layer buttons stay `Map parcels` / `Map roads`.
- `ui/chrome/money_panel.gd` — play/pause tooltip `Play (Space)` / `Pause (Space)`; date and time labels at `Tokens.FS_BODY`, `TEXT_900`, line separation -2; `get_date_label()`, `get_time_label()`.
- `ui/chrome/mode_button.gd` — `setup(p_mode, text, icon_name, tooltip := "")`; tooltip shown in both full and compact layouts.
- `ui/chrome/mode_switcher_module.gd` — player label `Terrain` for `GameState.Mode.LANDSCAPE`; `ACTIONS` map (mode → InputMap action); button tooltips `Terrain (1)`, `Build (2)`, `Community (3)`, `Settings (4)` in full and compact rows. Internal ids unchanged.
- `ui/chrome/flyout_drawer.gd` — `mode_label(&"landscape")` returns `Terrain` (drawer title); the road-thumbnail tiles in `_build_row` get the row's description as their tooltip (`:889-891`).
- `ui/vitals/vitals_module.gd` — meters are toggle buttons (row width 34) holding pips, a numeric label (FS_CAPTION) and the icon; value text is `"72%"` … or `"—"` with no residents; number shows the reading at once while the pips animate to it; click toggles the mapped overlay through `OverlayService` and pressed state follows `EventBus.overlay_toggled`; tooltip is `<Label> · <reading>` (or `· no residents yet` / `· no data yet`), one sentence on what raises it (from SentimentScorer / MetricModels / VitalsFeed inputs), and `Click to show the <overlay label> overlay.` only when a provider exists (later changed to `Click to hide ...` while that overlay is on, and with no provider the row drops the pointing cursor and hover fill). New getters and `set_vitals(values, has_reading := true)`.
- `tests/test_hv11_regions.gd` — mode label list `["Terrain", "Build", "Community", "Settings"]` (label text only).

Files in the grant not changed (not needed): `ui/HUDRoot.tscn`, `ui/icons.gd`, `ui/format.gd`, `ui/theme/tokens.gd`, `tests/test_hv41_release.gd` (passed 1291/0 unchanged).

## What changed against the prompt
1. **Mode name (F8, UX2.1 part).** The Landscape mode reads `Terrain` on its mode button, its tooltip, the flyout drawer title and everywhere in `ui/chrome`; `grep` for `Terraform`/`Landscape (` in `ui/` finds no visible string. Internal ids (`&"landscape"`, `mode_landscape`, `GameState.Mode.LANDSCAPE`) are unchanged. The flyout content/config-schema strings are UX2.2's and are already `Terrain` in the working tree.
2. **Keyed tooltips (F15).** Every view-panel, tool-strip, money-panel and mode-switcher button names itself; buttons with an InputMap action append the runtime key from `ShortcutText.with_key()` (reads `InputMap.action_get_events` at call time, so project.godot is the only source). Tool strip captions `Select`, `Sample`, `Bulldoze` show at >= 1600 px logical width (shown at 1920 and 2560) and collapse to icons at 1280.
3. **Status meters (F14).** Numbers under each meter; `—` with no residents; click toggles the overlay that explains it (Happy→`land_value`, Safety→`safety`, School→`education`, Green→`pollution`, Water→`grids`; the last is `UtilityOverlay`'s id `&"grids"`). No sentiment overlay exists, so Happy opens the land-value overlay; the tooltip's why-sentences are the real metrics inputs (residents' sentiment from parks, services, taxes and crowding; safety from coverage; school from education coverage; green from pollution; water from utility coverage).
4. **Clock (F17, clock part).** `Jan 1, Year 1` and `Day 1 · 04:35` render at FS_BODY (13 px) in `TEXT_900`; verified at 1280x720 in the windowed run. The minimap half of F17 belongs to UX2.4.
5. **Region invariants and labels.** `tests/test_hv11_regions.gd` 146/0 and `tests/test_hv41_release.gd` 1291/0; `tests/test_ux21_chrome.gd` checks docking/no overlap and the strip centred at 1280x720, 1920x1080 and 2560x1440.

## Tests added
`tests/test_ux21_chrome.gd` (7 tests, 699 assertions, passing at the wave-2 close-out):
- `test_no_visible_chrome_string_says_terraform_or_landscape`
- `test_every_icon_button_has_a_tooltip_and_its_inputmap_key` (every IconButton in view/tool strip/money; keys match expected action strings; mode tooltips full and compact; tool strip captions at 1920 vs 1280)
- `test_meters_show_numbers_that_match_their_values` (numbers `72%`…, `—` with no residents, tooltips name the reading and the why-sentence, `no residents yet`/`no data yet` variants)
- `test_a_meter_click_toggles_its_overlay_through_overlay_service` (fake providers via `OverlayService.register_provider`, click opens/toggles the mapped id, pressed state syncs, restores the previous providers/active state)
- `test_regions_and_clock_hold_at_three_resolutions` (region invariants at 1280x720, 1920x1080, 2560x1440; clock font >= FS_BODY; money panel top-right, strip centred)
- `test_meter_tooltip_says_show_or_hide_with_the_overlay_state` (wave-2 close-out: the click line says show while off and hide while on, and refreshes on any toggle)
- `test_a_meter_without_a_provider_has_no_clickable_look` (wave-2 close-out: with no provider the rows keep arrow cursor and no hover fill, late registration restores the look, removal clears it)

## Commands run (from `cd /d/projects/Blockscape`)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux21_chrome` | `test_ux21_chrome.gd 655 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv11_regions` | `test_hv11_regions.gd 146 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv41_release` | `test_hv41_release.gd 1291 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv01_modes` | `test_hv01_modes.gd 98 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 576 assertions, 2 failures` — both stale expectations outside grant (see integrator handoff) | 1 |
| `bash scripts/test.sh review_fixes` | `test_review_fixes.gd 147 assertions, 3 failures` — all stale expectations outside grant | 1 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 669 assertions, 1 failure` — stale flyout title expectation outside grant | 1 |
| Windowed probe via `scripts/godot.sh` (real window, Vulkan 1.4 Forward+, isolated APPDATA/LOCALAPPDATA) | `WINDOWED CHECKS=199 FAILURES=0`, exit 0; 27 screenshots saved and 12 viewed | 0 |
| `bash scripts/test.sh` (full suite) | 63 of 119 test files reported through `test_cp54_hud_polish.gd`, all `0 failures`; the run then entered `test_cp55_invariants.gd` (the seeded fuzz that took about 80 min in the wave-1 report) and was stopped there after roughly 12 min. Not a full-suite pass; the remaining 54 files were not reached. | stopped (exit 130) |

Transient gate note: the first `check.sh` runs failed on two files of UX2.5 that were mid-edit (`ui/chrome/utility_bar.gd`, `ui/overlays/overlay_picker.gd`: `COMING_SOON` missing from `OverlayCatalog`). After UX2.5 finished, `check.sh` passed with 0 parse failures. No UX2.5 file was edited here.

## Interface handoffs (names and signatures created for later prompts)
- `ui/chrome/shortcut_text.gd`, `class_name ShortcutText`:
  - `static func key_for(action: StringName) -> String` — first key/mouse binding of the action as text (`"Ctrl+Z"`, `"G"`, `"F"`, `"1"`, `"Space"`, `"Delete"`, `"Wheel up"`/`"Wheel down"`), `""` when the action is unbound.
  - `static func with_key(label: String, action: StringName) -> String` — `"Name (Key)"`, or `label` alone when the action has no key. Reads InputMap at call time. Use this for any new button tooltip that has an action.
- `ui/chrome/icon_button.gd` (`IconButton`):
  - `func set_caption(text: String) -> void`, `func set_caption_visible(value: bool) -> void`, `func is_caption_visible() -> bool`, `func get_caption_text() -> String`. Caption is drawn beside the glyph; hidden caption costs no width.
- `ui/chrome/tool_strip.gd` (`ToolStrip`): `const LABELS_MIN_WIDTH := 1600.0`; `func fit_to_width(width: float) -> void`; `func set_labels_visible(value: bool) -> void`; `func are_labels_visible() -> bool`.
- `ui/chrome/money_panel.gd` (`MoneyPanel`): `func get_date_label() -> Label`; `func get_time_label() -> Label`.
- `ui/chrome/mode_button.gd` (`ModeButton`): `func setup(p_mode: int, text: String, icon_name: StringName, tooltip: String = "")` (tooltip is shown in both layouts now).
- `ui/chrome/mode_switcher_module.gd` (`ModeSwitcherModule`): `const ACTIONS: Dictionary` (mode int → `StringName` InputMap action); `func get_button(mode: int) -> ModeButton`; `func get_full_width() -> float`, `func get_compact_width() -> float` (unchanged names, wider with captions in the tool strip only).
- `ui/vitals/vitals_module.gd` (`VitalsModule`):
  - constants `NO_READING := "—"`, `HAPPY_OVERLAY := &"land_value"`, `SAFETY_OVERLAY := &"safety"`, `SCHOOL_OVERLAY := &"education"`, `GREEN_OVERLAY := &"pollution"`, `WATER_OVERLAY := &"grids"`, `ROW_WIDTH := 34`.
  - `func get_value_texts() -> Array[String]`, `func get_value_labels() -> Array[Label]`, `func get_meter_rows() -> Array[Button]`, `func overlay_id_for_meter(index: int) -> StringName`, `static func overlay_for_label(label: String) -> StringName`, `func activate_meter(index: int) -> void`, `func set_vitals(values: Array, has_reading: bool = true) -> void`, `func advance_meters(delta: float) -> void`, `func is_animating() -> bool`, `func get_targets() -> Array[float]`.
  - `get_value_texts()` / tooltip line 1 show the reading (target) at once while the pips animate; `apply_reading(reading)` keeps its `{values, residents, available}` dictionary shape.
- `ui/HUDRoot.gd`: unchanged public API; `layout_for_size()` now also feeds the logical width to the tool strip so captions switch at the same moment as layout.

## Integrator handoff: stale tests outside the UX2.1 grant
These files assert old UX2.1-replaced text; UX2.1's grant does not allow editing them. Exact edits:

1. `tests/test_review_fixes.gd:199-201` — `check_eq(vitals.get_tooltip_texts()[0], "Happy · 72%", ...)`. Now the tooltip is `"Happy · 72%\n<why sentence>\nClick to show the Land value overlay."` (provider-dependent last line). Change to `check_true(vitals.get_tooltip_texts()[0].begins_with("Happy · 72%"), ...)` or assert against `vitals.get_value_texts()[0] == "72%"`.
2. `tests/test_review_fixes.gd:465` — `check_eq(bar.get_mode_switcher().get_buttons()[0].tooltip_text, "", "a labelled button needs no tooltip")`. Mode buttons now show tooltips in both layouts (prompt item 2). Change expected text to `"Terrain (1)"` (or `ShortcutText.with_key("Terrain", &"mode_landscape")`).
3. `tests/test_review_fixes.gd:483` — `"Terraform"` → `"Terrain (1)"` (same button, compact row).
4. `tests/test_hud_chrome.gd:572` and `:574` — `"Play"` → `"Play (Space)"`, `"Pause"` → `"Pause (Space)"` (prompt item 2: money panel tooltips include the key).
5. `tests/test_hud_binding.gd:1553` — `flyout.get_title_text()` expected `"Terraform"`; the drawer title is `"Terrain"` (this line is also in UX2.2's flyout scope).

## Proposed contract requests
None. No PLAN.md §3 name, signature, key or action id was changed. `ui/flyout/flyout_content.gd` was not edited (UX2.2 owns it; it already reads Terrain in the working tree). No new UI→systems import: `ui/vitals/vitals_module.gd` reaches `OverlayService` (autoload) and `OverlayCatalog` (ui) only, as before; the why-sentences are static UI text written from reading `systems/metrics` (SentimentScorer, MetricModels, VitalsFeed), not imported.

## Visual / windowed evidence
Windowed probe through `scripts/godot.sh` (real window, Vulkan 1.4 Forward+ on AMD RX 9060 XT, isolated `APPDATA`/`LOCALAPPDATA` in a temp folder, temporary driver deleted afterward): mounted `ui/HUDRoot.tscn` at 1280x720, 1920x1080 and 2560x1440 with 100 % UI scale (`content_scale_size` = the resolution, `content_scale_factor = 1.0`), set Terrain mode, fed a synthetic reading of 12 residents (72 / 85 / 64 / 58 / 92 %) because a standalone HUD has no world, and registered fake `OverlayService` providers for `land_value`, `safety`, `education`, `pollution`, `grids` with their catalog labels. Log: `WINDOWED CHECKS=199 FAILURES=0`, exit 0.

Observed and screenshots viewed:
- `UX2.1.chrome_1280x720.png`, `UX2.1.chrome_1920x1080.png`, `UX2.1.chrome_2560x1440.png`: Terrain mode active; mode column reads Terrain, Build, Community, Settings; meters show `72% 85% 64% 58% 92%` under the pips with icons; clock reads `Jan 1, Year 1` / `Day 1 · 00:02` at body size; tool strip is icon-only with tooltips at 1280 and shows Select, Sample, Bulldoze labels at 1920 and 2560; docked bars stay docked with the Plan drawer and meters at the right.
- `UX2.1.tooltip_top_left_1280x720.png` (and 1920/2560): hovering Frame selection shows `Frame selection (F)`; `UX2.1.tooltip_top_centre_1280x720.png`: hovering Undo shows `Undo (Ctrl+Z)`; `UX2.1.tooltip_top_right_1280x720.png`: hovering play/pause shows `Pause (Space)`.
- `UX2.1.tooltip_mode_terrain_1280x720.png`, `UX2.1.tooltip_mode_terrain_2560x1440.png`, `UX2.1.tooltip_mode_build_1920x1080.png` (and the other mode images): tooltips `Terrain (1)`, `Build (2)`, `Community (3)`, `Settings (4)`.
- `UX2.1.happy_overlay_1920x1080.png`: after clicking the Happy meter row (through the live Button `pressed` signal in the probe), the view panel reads `Land value` with the legend chip `Low ▮▮▮ High No data yet`; a second click closes it (`is_active` false, legend cleared).
- Every button was hovered at every size: 23 buttons x 3 sizes (8 top-left: 4 view, 2 layer, overlay, district; 7 top-centre: Select, Sample, Bulldoze, Undo, Redo, grid snap, grid increment; 4 top-right: treasury, budget, play/pause, speed; 4 mode). The visible tooltip panel's text was read and compared with the button's `tooltip_text` for each; all 69 matched and all were non-empty.

Notes for reproduction:
- The probe checked the real tooltip `PopupPanel` under each hovered button after 0.8 s; screenshots capture the root viewport texture (2560x1440 texture from the 2560x1440 window).
- This machine's display is 2048x1152, so at 2560x1440 the window is taller than the screen. The probe slid the window up 350 px while hovering the four bottom mode buttons at 2560 only (layout and texture stayed 2560x1440), because Godot clamps tooltip placement to the screen rect and otherwise hides bottom-edge tooltips. No other hover needed this.

## Known gaps
- The windowed probe mounts `ui/HUDRoot.tscn` standalone (not `scenes/Main.tscn`) with a synthetic vitals reading and fake overlay providers; the standalone HUD also had no environment, hence the plain background. Exact check left for the integrator on a display >= 1440p: run the real game, confirm the 2560x1440 window shows the same chrome, press 1-4 and hover all top bars and mode buttons, click the Happy meter and see the real Land value overlay + legend and the pressed meter row.
- Tooltips for the bottom mode buttons are placed below the button and overlap the next mode button while visible (Godot default placement) at 1280 and 1920; the text is fully readable in the screenshots.
- At 1280 the mode column sits left of the bottom drawer; the tool strip collapses to icons there by design (prompt item 2).
- `test_review_fixes.gd`, `test_hud_chrome.gd` and `test_hud_binding.gd` (outside grant) still fail on the old text expectations listed above until the integrator applies the five edits.
- Full suite: `bash scripts/test.sh` reported 63 of 119 files through `test_cp54_hud_polish.gd` with 0 failures and was stopped inside `test_cp55_invariants.gd` (seeded fuzz, ~80 min on this machine per wave 1). Not a full-suite pass. The 54 files after it were not run by the full-suite command; the UX2.1-relevant ones were run individually: `ux21_chrome`, `hv11_regions`, `hv41_release`, `hv01_modes` and `architecture` pass; `hud_chrome`, `review_fixes` and `hud_binding` fail only on the stale out-of-grant expectations listed above.

## Closing findings
- Closed in UX2.1: F8 (mode name Terrain in `ui/chrome`; internal ids unchanged), F14 (meter numbers, click-to-overlay, why-tooltips), F15 (keyed tooltips from InputMap, mode tooltips in both layouts, tool strip captions where there is room), F17 clock part (date/time at body size).
- Not closed here: F17 minimap part (UX2.4) and the remaining F8 flyout content strings (UX2.2, already Terrain in the working tree).
