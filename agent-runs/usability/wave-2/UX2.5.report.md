# UX2.5 — Hide the unfinished, colour-blind overlays: report

Lane: H · inspector, overlays, creator catalog. Branch `main`, one worktree `D:/projects/Blockscape`. No commits, no git operations that change the tree. `ui/flyout/flyout_content.gd`, `ui/HUDRoot.gd` and `ui/HUDRoot.tscn` were not edited (lane rule; handoff below).

## Files created
- `ui/overlays/overlay_ramp_bar.gd` (+ generated `ui/overlays/overlay_ramp_bar.gd.uid`) — `OverlayRampBar`, a 36×10 px Control that draws the low/mid/high ramp and non-colour cues: hatch at the low end, flat middle, dots at the high end.
- `tests/test_ux25_unfinished.gd` — 5 tests, 79 assertions, all passing:
  - `test_no_control_contains_unfinished_copy`
  - `test_creator_hides_disconnected_rows_and_pool_has_plain_empty_state`
  - `test_overlay_without_provider_is_absent_and_appears_with_provider`
  - `test_legend_colours_change_with_each_palette`
  - `test_tone_two_row_has_warning_colour_and_icon`
- Screenshots in `agent-runs/usability/wave-2/` (1280×720, windowed):
  - `UX2.5.inspector.png`
  - `UX2.5.overlays.png`
  - `UX2.5.palette_deuteranopia.png`, `UX2.5.palette_protanopia.png`, `UX2.5.palette_tritanopia.png`, `UX2.5.palette_standard.png`
  - `UX2.5.studio.png`
- `agent-runs/usability/wave-2/UX2.5.report.md` (this file), `agent-runs/usability/wave-2/UX2.5.done`.

## Files edited (all inside the UX2.5 grant)
- `ui/inspector/inspector_card.gd` — removed the citizen `CITIZEN_EXTRAS` / `follow_cam` placeholder path; a tone 2 row now uses `Tokens.GOLD_500` plus a 12 px warning icon (`Icons.get_mask(&"ti-info-circle")`, modulated `GOLD_500`, node name `WarningIcon`) so colour is not the only signal. Rows and actions still come from the target duck-typed. New `get_row_icon(index)`. Comments reworded without banned copy.
- `ui/overlays/overlay_catalog.gd` — removed `COMING_SOON` (kept `NO_DATA`, still used by the flyout); added palette/ramp constants and helpers and `ids_with_provider()`; `SPECS` keeps the pollution entry.
- `ui/overlays/overlay_picker.gd` — chips are rebuilt dynamically from ids that have a live provider; a group with no live chip is hidden; the hint hides when there is 0 or 1 info chip; zero chips shows `No overlays yet.`; poll compares a signature over all `OverlayCatalog.picker_ids()` so a late provider adds/removes its chip; chip tooltips are plain (`Show`/`Hide`).
- `ui/overlays/overlay_legend_chip.gd` — builds the ramp bar (`OverlayRampBar`), `Low` / `High` end labels, dot uses `ramp_mid`; ramp/labels show only for info overlays (hidden for grids); palette comes from `OverlayCatalog.active_palette()`, updates on `EventBus.setting_changed` for `access/palette`; palette-aware getters added.
- `ui/chrome/utility_bar.gd` — overlay buttons are built dynamically from `OverlayCatalog.ids_with_provider(OverlayCatalog.TOOLBAR_IDS)` into `_overlay_box`; the box and its divider hide when no overlay has a provider; poll compares the provider signature; tooltips are plain (`Show`/`Hide <name>`); no disabled “coming” toggles.
- `ui/building_creator/creator_catalog.gd` — `normalize()`/`_normalize_row()` drop rows with `available == false` (hidden, not disabled); empty states rewritten to plain text that keeps each tab’s module keyword (`No structure tools here`, …, `No saved templates yet`; `Pick another tab to choose a tool.`, `Save a design in the Studio and it appears here.`); comments updated.
- `ui/building_creator/creator_tool_tile.gd` — tooltip no longer says “not available yet” (a tile that renders is pickable; hint or plain label only).
- `ui/building_pool/building_pool_panel.gd` — library note is the exact string `No saved designs yet. Make one in the Studio.` for every source (no “not connected yet” branch).
- Existing tests edited only where they asserted coming-soon / not-connected controls:
  - `tests/test_inspector.gd` — citizen follow-cam placeholder test now asserts no placeholder action and `get_action_button(&"follow_cam") == null`; picker tests now assert provider-less chips are absent, live chips appear, poll adds a chip, losing a provider removes it; grids chip absent/present follows the provider.
  - `tests/test_utilities.gd` — grids picker chip is absent without a provider and appears with one; losing the provider removes it.
  - `tests/test_bc14_hud.gd` — the unavailable `fence` row is hidden (tile `null`, zero tiles for a disconnected-only catalog; two visible rows for Block+Wall fixture); removed old disabled-tile assertions.
  - `tests/test_bc63_hud_workflows.gd` — pool empty-state checks expect the exact new note at the two old “design library is not connected” assertions.
  - `tests/test_finish_swatch.gd` — browse-only finish rows are hidden from `CreatorCatalog` output (HUD shows 0 for that legacy fixture) while the raw catalog still lists all 11 with `available == false` and a swatch; the paint-repaint test drives `FacadeModule.tool_rows(...)` (the producer’s rows) because the legacy rows are hidden; removed the `available: false` fixture in the swatch-tile test.

Grant files not changed because they needed no edit: `ui/overlays/overlay_ramp_bar.gd` did not exist before (created); `ui/inspector/**` and `ui/overlays/**` files other than the four listed; `ui/building_pool/building_pool_panel.gd` only the not-connected note line changed; `ui/building_creator/creator_catalog.gd`/`creator_tool_tile.gd` only the unfinished-row/copy changes.

## What changed against the prompt

### 1. Hide unfinished features (PLAN §2, F13)
- **Inspector:** the citizen “Follow cam — coming in 0.3” button is gone; citizen cards now expose zero actions (building cards keep the two builder defaults from UX1.5, unchanged).
- **Overlay picker + utility bar:** both surfaces now show an overlay only while `OverlayService.has_provider(id)` is true. The picker hides empty groups and the “one at a time” hint when it has no meaning, and says `No overlays yet.` when no provider is registered; the utility bar hides its overlay box and the divider beside it when there are no overlay buttons. A 2 Hz signature poll (CR-019) picks up providers that register after the HUD is built.
- **Building creator:** `CreatorCatalog` hides rows whose producer marked `available: false` instead of drawing disabled tiles; empty tabs and the Templates tab use plain player text with no “not connected yet”; a tile that renders is always pickable and its tooltip says its hint or label, never “not available yet”.
- **Building pool:** the library empty state is exactly `No saved designs yet. Make one in the Studio.`
- **Grep (see the hit list below):** zero hits remain in the production files of the grant. The two hits in `tests/test_ux25_unfinished.gd` are intentional: the `BANNED` pattern constant and the tone-2 row fixture value `Not connected`. That row value is the UX1.5/PLAN §3.6 live utility status supplied by `BuildingInstance.get_inspect_rows()`, not unfinished copy; it renders in warning colour plus an icon (item 4). The banned-copy scan in the test therefore uses neutral rows on the inspector, and tone 2 is checked separately.

**Grep hit list — old `HEAD` copies of the granted paths and what happened:**

| File:line (HEAD) | Old hit | Action |
|---|---|---|
| `ui/inspector/inspector_card.gd:50` | `"tooltip": "Follow cam — coming in 0.3"` | Removed with the `CITIZEN_EXTRAS` / `follow_cam` placeholder button; citizen card has no actions. |
| `ui/overlays/overlay_catalog.gd:15` | `const COMING_SOON := "coming in 0.2"` | Removed. `NO_DATA` remains for registered providers that have no data yet. |
| `ui/overlays/overlay_picker.gd:94, 217` | `"No-data overlays are coming in 0.2."`, `"%s overlay — coming in 0.2"` | Replaced: provider-less overlays have no chip at all; the empty note is `No overlays yet.` and live chip tooltips are `Show`/`Hide <name>`. |
| `ui/chrome/utility_bar.gd:9, 182` | comment “coming in 0.2”; `"%s overlay — coming in 0.2"` | Provider-less buttons are not created; box/divider hide when empty; tooltip is `Show`/`Hide <name>`; comment updated. |
| `ui/building_creator/creator_catalog.gd:51-57` | `"… tools are not connected yet"`, `"The template library is not connected yet"` | Rewritten to neutral empty titles/bodies; unavailable rows are dropped before rendering. |
| `ui/building_creator/creator_tool_tile.gd:287-288` | `"%s — not available yet"` / `"%s — not available yet. %s"` | Removed; tooltip is the hint when present, else the label. |
| `ui/building_pool/building_pool_panel.gd:483` | `"The design library is not connected yet. Saved templates appear here …"` | Single exact note `No saved designs yet. Make one in the Studio.` for every source. |

Final grep over `ui/inspector`, `ui/overlays`, `ui/chrome/utility_bar.gd`, `ui/building_creator/creator_catalog.gd`, `ui/building_creator/creator_tool_tile.gd`, `ui/building_pool/building_pool_panel.gd`, `tests/test_ux25_unfinished.gd`:
`tests/test_ux25_unfinished.gd:5:const BANNED := ["coming", "not connected", "not available yet"]` and `tests/test_ux25_unfinished.gd:269: {"label": "Power", "value": "Not connected", "tone": 2}`. No production hit. `COMING_SOON` has no remaining reference in the repo.

### 2. Pollution
The pollution field provider **registers today**:
- `data/MetricConfig.gd:147-165` `overlay_specs()` includes `{"id": POLLUTION, "field": POLLUTION, "label": "Pollution", "min": 0.0, "max": 100.0, "ramp": RAMP_POLLUTION}` alongside noise, safety, education and land value.
- `systems/metrics/MetricsRoot.gd:29-36` loops `MetricConfig.overlay_specs()` in `_ready()` and calls `OverlayService.register_provider(id, provider)` for each, including pollution (teardown unregisters only if still ours).
- `OverlayCatalog.SPECS` already contains the `pollution` entry; the picker is now provider-driven and the legend is generic, so the Pollution entry appears whenever a provider is live and gets the same ramp/legend as other info overlays. Verified with a fake pollution provider in `test_ux25_unfinished.gd` and in the windowed probe (`UX2.5.overlays.png`).
- `systems/` was not touched. Pollution is intentionally **not** added to the UtilityBar top strip: `OverlayCatalog.TOOLBAR_IDS` is the frozen six-toggle strip (`noise, traffic, safety, education, land_value, grids`) from the HUD catalogue; pollution remains a picker row and UX2.1’s Green meter opens it.

### 3. Colour-blind overlays (overlay half of F19)
- `OverlayCatalog.PALETTE_KEY := &"access/palette"`, `DEFAULT_PALETTE := &"standard"`; `active_palette()` reads `GameSettings.current.get_value(access/palette)` duck-typed (falls back to `standard` when there is no live settings object); `ramp_colors(palette := &"")` returns `[ramp_low, ramp_mid, ramp_high]` from `GameSettings.palette_colors()`.
- `OverlayRampBar` draws the three stops and marks the low end with hatch lines and the high end with dots (`RAMP_PATTERNS = [&"hatch", &"flat", &"dots"]`), so the ends stay distinguishable without colour.
- `OverlayLegendChip` adds the ramp bar and `Low` / `High` labels (from `OverlayCatalog.ramp_end_labels()`), tints its dot with `ramp_mid`, hides the ramp for non-info (grids) overlays, and listens to `EventBus.setting_changed`: when the key is `access/palette` it updates the palette and re-applies colours immediately. It also re-reads the palette in `sync()`/poll.
- `test_legend_colours_change_with_each_palette` iterates `GameSettings.PALETTE_OPTIONS` (`standard`, `deuteranopia`, `protanopia`, `tritanopia`), emits `setting_changed(&"access/palette", palette)`, and asserts the legend’s ramp colours, bar segment colours and dot colour equal `GameSettings.palette_colors(palette)`’s `ramp_low/ramp_mid/ramp_high`, that every palette gives a distinct ramp, that `Low`/`High` labels remain, and that both `hatch` and `dots` patterns are present. Windowed screenshots exist for every option (`UX2.5.palette_*.png`), including `standard`.

### 4. Inspector tone 2
`InspectorCard._rebuild_rows()` applies `Tokens.GOLD_500` to the value text of tone 2 rows and puts a `WarningIcon` `TextureRect` (12 px, `Icons.get_mask(&"ti-info-circle")`, modulate `GOLD_500`) at the start of the row; other tones get `null` icons. `get_row_icon(index)` exposes it for tests. The row text/value still comes from the duck-typed target; the actions (including UX1.5’s `connect_utilities` → “Connect water and power”) are unchanged. `test_tone_two_row_has_warning_colour_and_icon` asserts tone colour `Tokens.GOLD_500`, visible icon, non-null texture, icon modulate `Tokens.GOLD_500`, and a neutral row having no icon.

## Interface handoffs (names and signatures created for later prompts)
- `ui/overlays/overlay_ramp_bar.gd`, `class_name OverlayRampBar extends Control`:
  - constants `WIDTH := 36.0`, `HEIGHT := 10.0`, `PATTERN_INK`;
  - `func set_colors(colors: Array[Color]) -> void`; `func get_colors() -> Array[Color]`; `func get_segment_color(index: int) -> Color`; `func get_patterns() -> Array[StringName]` (returns `[&"hatch", &"flat", &"dots"]`). All public and typed.
- `ui/overlays/overlay_catalog.gd` (`OverlayCatalog`):
  - constants `PALETTE_KEY := &"access/palette"`, `DEFAULT_PALETTE := &"standard"`, `RAMP_LOW_LABEL := "Low"`, `RAMP_HIGH_LABEL := "High"`, `RAMP_PATTERNS: Array[StringName] = [&"hatch", &"flat", &"dots"]`;
  - `static func ids_with_provider(ids: Array) -> Array[StringName]`;
  - `static func active_palette() -> StringName`;
  - `static func ramp_colors(palette: StringName = &"") -> Array[Color]` (3 stops: low, mid, high);
  - `static func ramp_end_labels() -> Array[String]` (`["Low", "High"]`);
  - `static func ramp_patterns() -> Array[StringName]` (copy of `RAMP_PATTERNS`);
  - removed `COMING_SOON`; kept `NO_DATA`, `state()`, `states()`, `provider_signature()`, `POLL_SECONDS`.
- `ui/overlays/overlay_picker.gd` (`OverlayPicker`):
  - `const EMPTY_NOTE := "No overlays yet."`; `func get_note_text() -> String` (existing `get_chip`, `get_chips`, `get_chip_count`, `is_note_visible`, `refresh`, `poll` unchanged in signature; `get_chip` now returns only a live chip, `null` when provider-less).
- `ui/overlays/overlay_legend_chip.gd` (`OverlayLegendChip`):
  - `func get_palette() -> StringName`;
  - `func get_ramp_bar() -> OverlayRampBar`;
  - `func get_ramp_colors() -> Array[Color]`;
  - `func get_ramp_low_text() -> String`, `func get_ramp_high_text() -> String`;
  - `func get_ramp_patterns() -> Array[StringName]`;
  - `func get_dot_color() -> Color`.
- `ui/chrome/utility_bar.gd` (`UtilityBar`): public API unchanged (`poll`, `get_overlay_buttons`, `get_overlay_button`, `refresh_overlay_buttons`, `get_grid_button`, `get_increment_button`, `get_undo_button`, `get_redo_button`); overlay buttons are now created only for ids with a provider in `TOOLBAR_IDS`, and `refresh_overlay_buttons()` rebuilds them when the provider signature changes.
- `ui/inspector/inspector_card.gd` (`InspectorCard`):
  - constants `TONE_WARNING := 2`, `WARNING_ICON := &"ti-info-circle"`, `WARNING_ICON_SIZE := 12.0`;
  - `func get_row_icon(index: int) -> TextureRect` (returns `null` for non-warning rows or an out-of-range index). Existing `show_target`, `get_row_tone_color`, `get_action_button`, `get_action_ids` unchanged.
- `ui/building_creator/creator_catalog.gd` (`CreatorCatalog`): no new API; `normalize()`/`_normalize_row()` now drop rows with `available == false`, and `entries_for()` returns only those rows; static `EMPTY_TITLES` / `EMPTY_BODIES` copy is plain text (`templates`: title `No saved templates yet`, body `Save a design in the Studio and it appears here.`).
- `ui/building_creator/creator_tool_tile.gd` (`CreatorToolTile`), `ui/building_pool/building_pool_panel.gd` (`BuildingPoolPanel`): no new public API.

### Exact handoff request for `ui/flyout/flyout_content.gd` (UX2.2 owns; not edited)
The Data flyout’s overlay tab still lists provider-less overlays as disabled `No data yet` tiles and shows the note “Overlay toggles light up here as soon as their provider registers. Heatmaps arrive with the 0.2 metric fields.” (`FlyoutContent.data_tabs()`, around lines 435-463). If the integrator wants the same hide rule there as in `OverlayPicker`:
1. In the `for overlay in context.get("overlays", [])` loop, after reading `available`, `continue` when `not available` instead of calling `_tile(...)` with `NO_DATA`.
2. When no rows remain (no providers), append `_note("No overlays yet.")` (same wording as `OverlayPicker.EMPTY_NOTE`); otherwise do not add the “Heatmaps arrive with the 0.2 metric fields.” note.
3. Update the doc comment at line 12 (“Data overlay toggles from OverlayCatalog, disabled until a provider registers”).
No change is needed in `ui/HUDRoot.gd` or `ui/HUDRoot.tscn`: it already mounts `OverlayPicker`/`OverlayLegendChip`; the new `get_note_text()` is additive and the existing `OverlayCatalog.NO_DATA` contract is kept. (If the integrator prefers, `OverlayCallback` can use `OverlayCatalog.ids_with_provider(OverlayCatalog.picker_ids())` in the flyout context.)

## PLAN.md §1 findings
- **Closed: F13** — unfinished controls are hidden: inspector Follow-cam placeholder removed; overlay picker and utility bar only build controls for registered providers and hide empty groups/sections; creator catalog drops rows from disconnected systems and neutral empty copy replaces “not connected yet”; building pool empty state is the exact plain string.
- **Closed: F19 (overlay/legend half)** — ramps and legend chips take colours from `GameSettings.palette_colors()` for the active `access/palette`, update on `setting_changed`, and every ramp has `Low`/`High` labels plus pattern cues (hatch at low, dots at high); inspector tone-2 rows use warning colour plus an icon. Any map/terrain sheet palette rendering outside `ui/overlays` and `ui/inspector` is not in this lane/prompt.
- **Not closed here:** F17 minimap (UX2.4), F8 flyout content (UX2.2), and any remaining wave-2 findings outside the UX2.5 grant. No F-number was reopened.

## Commands run (from `cd /d/projects/Blockscape`)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux25_unfinished` | `test_ux25_unfinished.gd 79 assertions, 0 failures` / `tests: 79 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh inspector` | `test_inspector.gd 283 assertions, 0 failures` | 0 |
| `bash scripts/test.sh utilities` | `test_utilities.gd 325 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc14_hud` | `test_bc14_hud.gd 410 assertions, 0 failures` | 0 |
| `bash scripts/test.sh finish_swatch` | `test_finish_swatch.gd 496 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc63_hud_workflows` | `test_bc63_hud_workflows.gd 303 assertions, 0 failures` | 0 |
| `bash scripts/test.sh metrics` | `test_metrics.gd 248 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hv11_regions` | `test_hv11_regions.gd 146 assertions, 0 failures` | 0 |
| Grouped runs of all remaining files after `test_cp55_invariants.gd` via filters (`cp61_release`, `economy`, `finish_swatch`, `hud`, `hv`, `inspector`, `interaction`, `metrics`, `mobility`, `music`, `p61`, `perf`, `review_fixes`, `road`, `sandbox`, `save`, `scenarios`, `scene`, `sentiment`, `sim`, `terrain_math`, `utilities`, `ux`, `zoning`, plus `cp55_repro`) | 53 files after cp55 ran; all pass except the 3 stale out-of-grant expectation files below (`hud_binding`, `hud_chrome`, `review_fixes`) and a transient `ux21_chrome` failure that passed on retry. The `ux` group run: 7669 assertions, 1 failure (that transient); `ux25_unfinished` 79/0 inside it. | mixed |
| `bash scripts/test.sh hud_binding` (first run and retry) | `669 assertions, 1 failure`: `test_flyout_refreshes_when_the_world_changes :: terrain drawer: got Terrain, want Terraform` | 1 |
| `bash scripts/test.sh hud_chrome` (first run and retry) | `576 assertions, 2 failures`: `Play (Space), want Play` and `Pause (Space), want Pause` in `test_vitals_follow_money_clock_and_speed` | 1 |
| `bash scripts/test.sh review_fixes` (first run and retry) | `147 assertions, 3 failures`: Happy tooltip now starts `Happy · 72%`; two `Terrain (1)` vs “”/“Terraform” tooltip expectations | 1 |
| `bash scripts/test.sh ux21_chrome` (first run / retry) | first: 655 assertions, 1 failure (`strip centred at 1280×720: got 669, want 640`); retry: `655 assertions, 0 failures` | 0 on retry |
| `bash scripts/test.sh cp55_repro` | `test_cp55_repro.gd 204 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` (full suite) | **Did not finish in this session — stopped by me, no exit code.** 63 files alphabetically before `test_cp55_invariants.gd` reported through `test_cp54_hud_polish.gd`, all 0 failures (`test_architecture.gd 903/0` included, rest of that block 0 failures). `test_cp55_invariants.gd::test_three_hundred_seeded_boundaries_hold_every_invariant` reached `cp55 fuzz: 25/300 boundaries, 497455 ms` and `50/300 boundaries, 940578 ms` (~80-minute test; wave-1 UX1.1 report also stopped it at ~80 min). Remaining files after cp55 were run in groups above. | no exit (incomplete) |
| Windowed probe via `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 -s <temp probe>` | real window, Vulkan 1.4 Forward+ on AMD RX 9060 XT; probe exit 0; 7 screenshots saved, all 7 viewed | 0 |

### Stale tests outside the UX2.5 grant (retried once, unchanged)
These failures are from parallel UX2.1/UX2.2 chrome changes, not from UX2.5 files; they do not assert coming-soon/not-connected controls, so the grant does not allow editing them. They are also listed in UX2.1’s report integrator handoff:
1. `tests/test_hud_binding.gd:1553` — `flyout.get_title_text()` expected `"Terraform"`, now correctly `"Terrain"` (UX2.1/UX2.2).
2. `tests/test_hud_chrome.gd:572,574` — expected `"Play"` / `"Pause"`, now `"Play (Space)"` / `"Pause (Space)"` (UX2.1 keyed tooltips).
3. `tests/test_review_fixes.gd` — Happy tooltip now includes the why sentence (`Happy · 72%` prefix), and mode tooltip is `Terrain (1)` in both full and compact rows (UX2.1). Exact edits are in the UX2.1 report; not repeated here.

Transient note: during the full suite the first `check.sh` failure was `tests/test_bc14_hud.gd` parse (a leftover `fence` block from the UX2.5 test edit), fixed before the final gates; the final `check.sh`, `ux25_unfinished` and `architecture` runs above all exited 0.

## Visual / windowed evidence
Probe: external temp GDScript (in the system temp folder, not in the repo) loaded project scripts at runtime after autoloads, mounted `ui/HUDRoot.tscn` standalone at 1280×720 over a plain blue background (no `scenes/Main.tscn` world in the probe), and added the real widgets on a CanvasLayer above it. It registered fake `OverlayService` providers for `noise`, `pollution` and `grids` (generated heatmaps for info overlays) and used a duck-typed building target with the same row/action shape as `BuildingInstance` (including tone-2 Power/Water/Sewer `Not connected` and `connect_utilities` → “Connect water and power”), plus a real `BuildingStudio.StudioSession.new(null)` snapshot for the Studio shot. All screenshots are 1280×720 root-viewport captures and were viewed.

Observed:
- `UX2.5.inspector.png` — Corner shop card in the right-hand dock: rows `Storeys`, `Footprint`, `Shell cost`, then `Power`, `Water`, `Sewer` in gold with the warning icon before each label; actions `Edit Shell in Builder`, `Relocate`, `Connect water and power`; no Follow cam button (no citizen placeholder exists; the card is a building). The shell cost row is green (tone 1). The building card renders over the HUD chrome.
- `UX2.5.overlays.png` — overlay picker docked under the view panel lists only the live providers: grouped `OVERLAYS / INFO / GRIDS`, `Noise`, `Pollution` under INFO and `Grids` under GRIDS; no `Traffic`, `Safety`, `Education`, `Land value` or `Zoning` placeholders; `one at a time` hint shows because two info chips are live. To its right the legend chip reads `Pollution`, `Low`, hatch-marked ramp, `High`; the dot/swatch uses the pollution heatmap; the top-left view panel shows `Pollution` active.
- `UX2.5.palette_deuteranopia.png`, `UX2.5.palette_protanopia.png`, `UX2.5.palette_tritanopia.png`, `UX2.5.palette_standard.png` — same live pollution legend/picker, legend chip scaled 2× for inspection, after `EventBus.setting_changed(&"access/palette", palette)`. The three ramp segments and the legend dot differ for every palette and match `GameSettings.palette_colors()` (standard green/yellow/red style, deuteranopia blue/orange-style, protanopia blue/yellow/orange-style, tritanopia blue/cyan/magenta-style as shown); `Low`/`High` labels stay visible in every shot and the low end has hatch lines, the high end dots. The picker is unchanged and still only live overlays.
- `UX2.5.studio.png` — Building Creator at 1280×720, `Finishes` tab active with `All items / Stucco / Siding / Masonry / Timber / Concrete metal / Curtain wall` filters and 11 finish tiles (Fine stucco … Tinted curtain wall); no category or tile says “not connected”/“not available”; seven tabs render; the context panel shows the existing shell warning (unrelated live state) and the paint palette. No unavailable rows are drawn.

Limitations / exact check left for the integrator:
- The probe mounts the HUD standalone with fixture data, not `scenes/Main.tscn`; there is no live terrain heatmap mesh in the screenshots (only the legend/ramp UI; world heatmap palette behaviour is outside `ui/overlays`), and the utility rows/Connect action come from the fixture mirroring `BuildingInstance`. Exact integrator check in the real game: select a building whose lot lacks water/power/sewer (rows must be gold `Not connected` with the info icon and `Connect water and power` must show; select a citizen and confirm no Follow cam action); open the overlay dropdown (must list only working overlays, with Pollution present once `MetricsRoot` is ready, and none of the provider-less ones); open Settings → Accessibility and switch each colour-blind palette (legend ramp, Low/High labels and hatch/dots must update live); open the Studio (no category/tile may say “not connected”; Templates empty state must be the plain copy); open the building pool empty state and confirm `No saved designs yet. Make one in the Studio.`

## Proposed contract requests
None new. No PLAN.md §3 name, signature, key or action id was changed, and no new `ui/ → systems/` import was added (`OverlayCatalog`, picker, legend and inspector read autoloads `OverlayService`/`GameSettings.current`/`EventBus` or duck-typed target methods only). `OverlayService` still has no provider-registration signal, so the existing CR-019 (provider registry signal) remains the reason for the 2 Hz signature poll in the picker and utility bar. Removing `OverlayCatalog.COMING_SOON` leaves no reference anywhere in the tree; `NO_DATA` is retained for the flyout and registered-but-empty providers.

## Known gaps
- The full single-process `bash scripts/test.sh` cannot complete quickly on this checkout because the unrelated `test_cp55_invariants.gd` seeded fuzz takes ~80 minutes (stopped at 50/300 boundaries); all 63 files before it in the same run passed with 0 failures, and the 53 files after it (including `cp55_repro`) were run in groups with only the stale out-of-grant expectations above failing. The integrator should run the full suite at wave close after those tests are updated (or with the cp55 fuzz excluded from the normal gate).
- `tests/test_hud_binding.gd` (1), `tests/test_hud_chrome.gd` (2) and `tests/test_review_fixes.gd` (3) still fail on the old UX2.1 chrome strings; retried once, unchanged, outside the UX2.5 grant.
- Data flyout overlay rows still show disabled `No data yet` tiles and the old “0.2 metric fields” note in `ui/flyout/flyout_content.gd` (UX2.2-owned); the exact edit request is in the handoff above.
- Utility bar top strip deliberately stays the frozen six toggles and does not add a Pollution toggle; Pollution is available from the picker and via UX2.1’s Green meter.
- Windowed probe used fixture building rows/actions and standalone HUD (no Main scene); the live-building and palette-check details left to the integrator are listed under Visual evidence.
