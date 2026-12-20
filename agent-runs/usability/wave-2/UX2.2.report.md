## UX2.2 — Catalog names, Controls page, new settings: report

- Files created:
  - `tests/test_ux22_catalog_settings.gd` (+ `tests/test_ux22_catalog_settings.gd.uid`)
  - `agent-runs/usability/wave-2/UX2.2.accessibility_changed.png`
  - `agent-runs/usability/wave-2/UX2.2.camera_changed.png`
  - `agent-runs/usability/wave-2/UX2.2.catalog_build.png`
  - `agent-runs/usability/wave-2/UX2.2.catalog_community.png`
  - `agent-runs/usability/wave-2/UX2.2.catalog_settings.png`
  - `agent-runs/usability/wave-2/UX2.2.catalog_terrain.png`
  - `agent-runs/usability/wave-2/UX2.2.restart_accessibility.png`
  - `agent-runs/usability/wave-2/UX2.2.restart_camera.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_accessibility.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_camera.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_controls.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_game.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_graphics.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_music.png`
  - `agent-runs/usability/wave-2/UX2.2.settings_sound.png`
  - `agent-runs/usability/wave-2/UX2.2.terrain_roads.png`
  - `agent-runs/usability/wave-2/UX2.2.report.md`
  - `agent-runs/usability/wave-2/UX2.2.done`
  - A temporary windowed probe (`agent-runs/usability/wave-2/UX2.2.probe.gd`, not part of the deliverable) was run and then deleted; its isolated temp app-data folder was deleted too.
- Files edited (all inside the UX2.2 grant):
  - `ui/flyout/flyout_content.gd`
  - `ui/flyout/catalog_column.gd` (within `ui/flyout/**`; adds scroll-to-selected for the 8-category Settings column)
  - `ui/config/config_schemas.gd` (`terrain()` sheet title `Terraform` → `Terrain`)
  - `tests/test_hv21_catalog.gd` (only the Settings category ids assertion)
- Files in the grant not changed (not needed): `ui/widgets/setting_card.gd`, `ui/widgets/chip_group.gd`, other `ui/flyout/**` files (`catalog_tree.gd`, `mode_switcher` etc. were not needed; `flyout_drawer.gd` is UX2.1-owned and untouched). `tests/test_hv41_release.gd` needed no edit and passes 1291/0.
- Tests added: `tests/test_ux22_catalog_settings.gd` — 8 tests, 5353 assertions, all passing. Covers:
  1. `test_no_tree_label_contains_terraform_or_landscape` — every mode × three contexts (empty sandbox, one community with no lots, populated district) for `tree_for` and `tabs_for`, plus `ConfigSchemas.terrain()`; `mode_label_for(&"landscape") == "Terrain"`.
  2. `test_roads_and_lots_have_one_home_and_tooltips_name_where_they_go` — Terrain > Roads holds the four open-land road thumbnails with open-land descriptions; Community > Streets holds the four in-community thumbnails with inside-this-community descriptions; Community > Lots is the lot home with 3 rows; Build hides Lots outside the sandbox and shows it in the free-build sandbox with `Community > Lots` in every tooltip; no self-pointer in the home.
  3. `test_every_gated_category_still_has_a_reason_and_a_cta` — every disabled category in every mode × context has a non-empty reason and goto CTA; the HV2.1 gates and exact reasons/CTAs stay (`NEED_COMMUNITY`/`GOTO_PLAN`, `BUILD_NEEDS_LOT`/`GOTO_LOTS`).
  4. `test_settings_has_camera_accessibility_and_game_autosave` — 8 Settings categories in order (`game, graphics, sound, music, difficulty, controls, camera, accessibility`); Camera has 4 controls, Accessibility has 3 rows; every one of the 8 frozen `GameSettings.FROZEN_KEYS` is reachable (`show tips again` covers `game/tips_seen`); Show tips again button label and action id; Game has `Autosave` next to `Save and quit` with `Off, 2 minutes, 5 minutes, 10 minutes`; Save and quit keeps `save`, `load`, `quit_menu`, `quit_desktop`.
  5. `test_each_control_round_trips_through_game_settings` — throwaway `GameSettings` at `session_dir("ux22_settings")/settings.cfg`: each control writes through `set_value()` and `get_value()` matches; reopened tree from `{"prefs": FlyoutContent.settings_values(settings)}` reflects each control; invalid values are refused without changing state; `Show tips again` calls `reset_tips()` (clears `tips_seen`, turns tips on); restores `SaveService.autosave_minutes` and deletes the file.
  6. `test_the_settings_drawer_renders_the_new_controls_and_emits_changes` — drawer renders `CheckButton` for Edge pan, `OptionButton`s with 5 pan steps / 4 palettes / 4 autosave intervals, Show tips again button; toggling Edge pan emits `setting_changed(&"camera_edge_pan", false)` once.
  7. `test_controls_page_has_every_group_and_mode_keys_match_input_map` — groups `["Camera","Modes","Editing","Planner","Studio"]` with one caption each; mode keys 1 Terrain, 2 Build, 3 Community, 4 Settings equal InputMap; includes right mouse drag, right click, `R`, `P`, `Enter`, `Shift`, `Ctrl`, `, / .`, `[ / ]`, `Escape`, `Backspace`; `P` names the planner and road profile; `F12` present iff `OS.is_debug_build()`.
  8. `test_no_label_repeats_its_parent_for_every_mode_and_context` — reuse of `CatalogTree.label_pairs` over all modes × three contexts; no single-child level (`subs.size() != 1`); no category with both subs and items; no empty sub; no item equal to its category label.

- Commands run (from `cd /d/projects/Blockscape`):

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux22_catalog_settings` | `test_ux22_catalog_settings.gd 5353 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv21_catalog` | `test_hv21_catalog.gd 378 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv41_release` | `test_hv41_release.gd 1291 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh save` | `test_save.gd 170 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux11_game_menu` | `test_ux11_game_menu.gd 291 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh music` | `test_music.gd 222 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv01_modes` | `test_hv01_modes.gd 98 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 669 assertions, 1 failures` — only `test_hud_binding.gd:1553` expects `Terraform`, drawer now says `Terrain` (stale test outside this grant; see requests) | 1 |
| `bash scripts/test.sh review_fixes` | `test_review_fixes.gd 147 assertions, 3 failures` — 1 vitals tooltip wording and 2 mode-switcher tooltip expectations from UX2.1's chrome changes (all outside this grant) | 1 |
| Windowed check via `scripts/godot.sh` (1280x720, isolated `APPDATA`/`LOCALAPPDATA`, real `scenes/Main.tscn`) | Phase 1 `UX22 PASSES=82 FAILURES=0 PENDING=3`, exit 0; phase 2 (`restart`) `UX22 PASSES=12 FAILURES=0 PENDING=0`, exit 0; screenshots viewed | 0 |
| `bash scripts/test.sh` (full suite) | Started; 63 test files reported through `test_cp54_hud_polish.gd`, all `0 failures` (including `test_cp53_perf.gd 131/0`, `test_cp54_hud_polish.gd 394/0`), then entered the known ~80-minute `test_cp55_invariants.gd` seeded fuzz and was stopped. Not a full-suite pass; integrator runs it to completion at wave close. No `FAIL` line appeared in the completed 63 files. | stopped |

Shared-gate note: an earlier run of the targeted suites logged `Parse Error: Cannot find member "COMING_SOON" in base "OverlayCatalog"` at `ui/overlays/overlay_picker.gd:94,217` and a failed reload of `HUDRoot.gd` (UX2.5's files, outside this grant). The suites were retried later: `hv21_catalog` 378/0, `hv41_release` 1291/0, `architecture` 903/0 and `ux22_catalog_settings` 5353/0 all pass cleanly. `hud_binding` (1 stale Terraform assertion) and `review_fixes` (3 UX2.1-chrome tooltip assertions) are the only observed failures and are stale tests outside the UX2.2 grant.

## What landed

1. **Names (F8 catalog side)** — `FlyoutContent.mode_label_for(&"landscape")` returns `"Terrain"`. `ConfigSchemas.terrain()` sheet title is `"Terrain"` (was `"Terraform"`). The terrain shape tile reads `"Shape"` instead of `"Terraform"`. No catalog string (tree or legacy tabs) contains `terraform` or `landscape`; internal ids (`landscape`, `landscape_bulldoze`, etc.) are unchanged. `ui/chrome/flyout_drawer.gd::mode_label()` already returns `"Terrain"` (UX2.1 edit in the shared tree), so the drawer title reads `Terrain` in the windowed run.
2. **One obvious home for roads and lots (F8) — final map:**
   - **Roads — Terrain > Roads (home of open-land roads).** `road_picker_rows(context)` defaults to `placement = &"open_land"`; four `road_thumb` rows (Street, Avenue, Alley, Footpath variants from `WorldRead` road picker data) with description: `Lays this road on open land, outside communities. Click the start and end, or drag to draw.` Actions stay `road_pick:<variant id>`.
   - **Roads — Community > Streets (in-community entry).** `_street_subs()` calls `road_picker_rows(context, &"community")`; the same four thumbnails live under Streets' subs (Roads, Alleys, Paths) with description: `Lays this road inside this community. Click the start and end, or drag to draw.`
   - **Lots — Community > Lots (home).** Three rows (Place lot, Erase, Lot rules) with action ids unchanged and no pointer text.
   - **Lots — Build > Lots (free-build sandbox only).** `build_tree` passes `in_build = true` to `_lot_category(free_build, in_build)`; when `context.free_build` is true each Build > Lots item's description ends `Find lots in Community > Lots.`; outside the sandbox `_lot_category(true)` is not added (`Build` shows Buildings/Props and the gate/CTA screenshot confirms the sandbox-free case is absent).
   - All HV2.1 collapse/gating rules stay: `CatalogTree.normalize` still drops single-child levels and repeated labels; every gate keeps its reason and goto CTA. `test_hv21_catalog` stays green (378/0) and `test_hv41_release` stays green (1291/0).
3. **Settings tree (F18/F19)** — `settings_tree()` now returns eight straight-to-cards categories in order: Game, Graphics, Sound, Music, Difficulty, Controls, **Camera**, **Accessibility** (still no sub-category column, preserving `test_settings_tree_has_no_sub_column`).
   - Game gains a `card` row `game_autosave` right after the `Save and quit` card: title `Autosave`, description `Save automatically while you work`, options `Off, 2 minutes, 5 minutes, 10 minutes`; the existing Save and quit card and its four actions (`save`, `load`, `quit_menu`, `quit_desktop`) are untouched and still route through the HUD confirm path (UX1.1 tests `ux11_game_menu` 291/0, `save` 170/0).
   - Camera (`ti-focus-centered`): Edge pan (check), Pan speed (options 50/75/100/150/200 %), Zoom speed (options same), Invert orbit (check).
   - Accessibility (`ti-accessible`): Colour palette (options Standard / Red-green, green weak / Red-green, red weak / Blue-yellow), Show tips (check), Tips card with one action `Show tips again` (action id `settings_reset_tips`) that calls `GameSettings.reset_tips()`.
   - Every control row has a drawer `id` from `SETTING_CONTROL_KEYS`; `apply_setting_control(id, raw)` converts the drawer's bool/option index to the frozen key value and writes `GameSettings.set_value(key, value)`. `settings_tree` reads current values from `context["prefs"]` when supplied, else `GameSettings.current.get_value()` via `_pref`, so reopening the sheet reflects `get_value()`; `current_context()` includes `"prefs": settings_values()` (live values). Out-of-table values are refused.
   - **UI scale stays in Graphics (deliberate):** moving it from `display_schema` in `ui/settings/game_settings.gd` is outside the write grant and would break the pinned 5-field contract in `tests/test_hud_binding.gd` (and `ConfigRow`/`apply_display_values`); it is still reachable on the Graphics Display sheet and there is no repeated label, so the conditional "if it fits the no-repeat rule" is left for the integrator if they want it moved. Recorded under remaining work.
4. **Controls page (F20)** — `KEY_MAP` and the 12-row list are replaced with `CONTROL_GROUPS` / `controls_groups()` / `controls_rows()`: full map from `CONTROLS.md`, grouped **Camera, Modes, Editing, Planner, Studio**, rendered as dense read-only list columns (first column of each group carries the group caption with 2 rows; continuation columns hold 3 rows — fits `CONTENT_BAND_H` in the existing music-column pattern; `controls_rows()` marks every item `read_only: true`). Key text is read from `InputMap` where an action exists (`_pan_label`, `_mouse_drag_label`, `_zoom_label`, `input_action_label`, `_code_name` mapping `, . [ ]` and arrows to plain text); literals are used only for the unbound gestures (Screen edge, Left click, Right click, Double-click, Backspace, Shift, Ctrl, Enter, P, T, O, Shift + click, drag gestures). Corrected mode keys: 1 Terrain, 2 Build, 3 Community, 4 Settings; Tab cycles; B opens Build. Right-drag pan, right click, `R`, `,`/`.` (shown `, / .`), `P` (Planner / road profile), `Enter`, `Shift`, `Ctrl`, `[`/`]` (shown `[ / ]`) are included; `F12` is appended only when `OS.is_debug_build()` is true. Read-only: no rebinding path.
5. **Category column scroll** — `ui/flyout/catalog_column.gd` (inside the UX2.2 grant) now calls `ensure_control_visible()` for the selected row after `_sync()`, so selecting Camera/Accessibility in the 8-category Settings column scrolls it into view (the column is already an auto-scrolling `ScrollContainer`). `test_hv21_catalog` and `test_architecture` pass unchanged.

## Exact interface handoffs

- `ui/flyout/flyout_content.gd` — new public constants and helpers (no frozen names/signatures changed):
  - `const SETTING_CONTROL_KEYS: Dictionary` — drawer control id → frozen key: `&"camera_edge_pan"`→`GameSettings.KEY_EDGE_PAN`, `&"camera_pan_speed"`→`KEY_PAN_SPEED`, `&"camera_zoom_speed"`→`KEY_ZOOM_SPEED`, `&"camera_invert_orbit"`→`KEY_INVERT_ORBIT`, `&"game_autosave"`→`KEY_AUTOSAVE_MINUTES`, `&"access_palette"`→`KEY_PALETTE`, `&"access_show_tips"`→`KEY_SHOW_TIPS`.
  - `const SETTING_RESET_TIPS := &"settings_reset_tips"`; `const CAMERA_SPEED_LABELS`, `AUTOSAVE_LABELS`, `PALETTE_LABELS`.
  - `static func settings_values(settings: GameSettings = null) -> Dictionary` — all 8 `FROZEN_KEYS` from `settings` or `GameSettings.current` with defaults when unavailable.
  - `static func setting_key_for(control_id: StringName) -> StringName`
  - `static func setting_options(control_id: StringName) -> Array` — allowed values (int speeds/minutes, StringName palettes).
  - `static func setting_control_value(control_id: StringName, raw: Variant) -> Variant` — bool for checks; index→int or palette StringName; `null` when out of table.
  - `static func apply_setting_control(control_id: StringName, raw: Variant, settings: GameSettings = null) -> bool` — writes through `GameSettings.set_value()`; uses `GameSettings.current` when `settings` is null.
  - `static func handle_setting_action(action_id: StringName, settings: GameSettings = null) -> bool` — for `SETTING_RESET_TIPS` calls `reset_tips()`; false for any other action id.
  - `static func road_picker_rows(context: Dictionary, placement: StringName = &"open_land") -> Array` — new optional `placement` arg (`&"open_land"` / `&"community"`); additive, existing callers unchanged.
  - `const CONTROL_GROUPS: Array[StringName] = [&"camera", &"modes", &"editing", &"planner", &"studio"]`, `const CONTROLS_PER_COLUMN := 3`.
  - `static func controls_groups() -> Array` — `[{id, label, rows: [{key, action}]}]`.
  - `static func input_action_names(action: StringName) -> Array[String]`, `static func input_action_label(action: StringName, fallback: String = "") -> String`.
  - `settings_tree()` now has 8 categories; `_context_for` includes `"prefs"`; internal row ids unchanged except new row ids above.
- `ui/flyout/catalog_column.gd`: private `_reveal_selected()` deferred from `_sync()` (no public API change).
- `ui/config/config_schemas.gd`: `terrain()` title now `"Terrain"`.

## PLAN.md §1 findings closed

- **F8 (catalog side) — closed.** One name: Terrain in visible strings (`mode_label_for`, terrain sheet title, terrain shape tile, catalog tiles; `flyout_drawer.mode_label` already returns Terrain from UX2.1). One home each for roads (`Terrain > Roads` open-land, `Community > Streets` in-community with where-it-goes tooltip data) and lots (`Community > Lots` home; `Build > Lots` only in free-build sandbox with tooltip naming the home). Residual: `ui/chrome/flyout_drawer.gd` must apply the row `description` as the road tile's tooltip (request below); mode-button/docs wording outside this lane is UX2.1's shared work (mode buttons in the windowed run already read Terrain/Build/Community/Settings).
- **F18 — closed for this lane.** Edge pan on/off is reachable as Settings > Camera > Edge pan, round-trips through `GameSettings.set_value(KEY_EDGE_PAN)`, and `RTSCamera3D` applies it live via `EventBus.setting_changed` (verified in the windowed probe after calling the helper; HUD click-path wiring request below).
- **F19 — closed for this lane.** Camera pan speed, zoom speed, invert orbit, colour palette, show tips, show tips again (`reset_tips`), autosave interval are all reachable controls; each round-trips through the frozen keys with a throwaway settings path; Game autosave sits next to Save and quit. UI scale intentionally remains in Graphics (reason above).
- **F20 — closed.** Controls page lists the full grouped map from `CONTROLS.md` (Camera, Modes, Editing, Planner, Studio), reads keys from `InputMap`, corrects mode keys (1 Terrain, 2 Build, 3 Community, 4 Settings), includes right-drag pan, right click, `R`, `,`/`.`, `P`, `Enter`, `Shift`, `Ctrl`, `[`/`]` and `F12` in developer builds only, and stays read-only.

## Visual / windowed evidence

Windowed run through `scripts/godot.sh` at 1280x720 (Vulkan 1.4 Forward+, RX 9060 XT), real `scenes/Main.tscn` instantiated with isolated `APPDATA`/`LOCALAPPDATA` in a temp folder; temporary probe in the wave-2 folder was deleted afterward with the temp app data. Log: phase 1 `UX22 PASSES=82 FAILURES=0 PENDING=3`, exit 0; phase 2 (`-- restart`) `UX22 PASSES=12 FAILURES=0 PENDING=0`, exit 0. Screenshots viewed:

- `UX2.2.catalog_terrain.png` — Terrain catalog: title/mode list says **Terrain**; tabs `Shape, Roads, Water, Plants`; hint `Pick a brush, then drag over the land. Ctrl+Z Undo`. No Terraform/Landscape text in the drawer.
- `UX2.2.catalog_build.png` — normal non-sandbox Build catalog shows `Buildings`, `Props` with the gate text `Build works on lots, and lots go inside a community.` and `Plan a community` CTA; no Lots.
- `UX2.2.catalog_community.png` — Community categories (`Plan, Communities, Streets, Lots, Zones, Services, Rules`), Plan selected; `Lots` is listed under Community.
- `UX2.2.terrain_roads.png` — Terrain > Roads thumbnail grid. Observed thumbnail tooltip in the probe: `Residential, Compact · 11.4 m. Click the start and end, or drag to draw.` — this is `RoadThumbTile.setup()`'s own tooltip; the drawer does not yet apply the row `description` (see request).
- `UX2.2.settings_game.png` / `UX2.2.catalog_settings.png` — Settings page with Save and quit card plus the new **Autosave** card showing `5 minutes`; category column `Game, Graphics, Sound, Music, Difficulty, Controls, Camera` with Accessibility reachable by scroll (next shot).
- `UX2.2.settings_graphics.png`, `UX2.2.settings_sound.png`, `UX2.2.settings_music.png` — remaining existing categories still render (Display, Volume levels, Music with its columns).
- `UX2.2.settings_controls.png` — Controls list columns: group captions `Camera`, `Modes` visible on the first page with rows `Pan — W A S D or arrows`, `Pan at the edge — Screen edge`, `Turn 45° left / right — Q / E`, `Orbit — Middle mouse drag`, `Drag the map — Left mouse drag`, `Pan — Right mouse drag`, `Zoom — Mouse wheel`, `Frame selection — F`; `Modes` rows `Terrain 1`, `Build 2`, `Community 3`, `Settings 4`, `Cycle modes Tab`; the right chevron pages to `Editing`, `Planner`, `Studio`. Probe confirmed every list token and all five captions render.
- `UX2.2.settings_camera.png` / `UX2.2.camera_changed.png` — Camera tab: Edge pan, Pan speed, Zoom speed, Invert orbit (trailing card reachable by the right chevron at 1280; drawer horizontal scroll). Toggling the real Edge pan checkbox emitted `setting_changed` but the live camera stayed `edge_pan_enabled=true` because `HUDRoot._on_flyout_setting()` currently handles only `music_volume` (PENDING handoff). Calling `FlyoutContent.apply_setting_control(&"camera_edge_pan", false)` wrote the setting and the camera went to `edge_pan_enabled=false`. Selecting Pan speed index 3 (150 %) and calling `apply_setting_control(&"camera_pan_speed", 3)` made camera `pan_speed_scale=1.5` (same HUD-forwarding pending).
- `UX2.2.settings_accessibility.png` / `UX2.2.accessibility_changed.png` — Accessibility tab selected; the category column scrolled `Accessibility` into view (auto-reveal); Colour palette `Standard`, Show tips on, Tips card with the Show tips again button (button partially off the right edge at 1280 until the drawer's right chevron scrolls; existing wide-card pattern). Selecting palette index 1 emitted `setting_changed`; after `apply_setting_control(&"access_palette", 1)` the setting became `deuteranopia` and `MiniMapView.get_palette()` changed live to `deuteranopia` (same HUD-forwarding pending).
- `UX2.2.restart_camera.png` / `UX2.2.restart_accessibility.png` — after quitting and starting a new process with the same isolated app data: `edge_pan=false`, `pan_speed=150`, `palette=deuteranopia` loaded from `user://settings.cfg`; camera mounted with `edge_pan=false` and `pan_speed_scale=1.5`; Edge pan checkbox unchecked and Pan speed control reading `150 %`; Colour palette reading `Red-green, green weak`. Settings file existed (`user://settings.cfg`) and values were restored to defaults at the end of the probe inside the isolated temp folder.
- Exact check NOT RUN end-to-end: clicking a Camera/Accessibility/Game control in the live HUD and seeing it apply/persist **through HUDRoot alone**. Reason: `HUDRoot._on_flyout_setting()` only handles `music_volume` and `_on_flyout_action()` has no `settings_reset_tips` branch; both are UX2.1-owned files outside this lane's write grant. The probe exercised the controls' emission and then called `FlyoutContent.apply_setting_control()` (the intended HUD handler body) to verify the rest of the chain. Integrator check after applying the two HUDRoot edits below: open Settings > Camera, click Edge pan off, pick Pan speed 150 %, open Accessibility and pick Red-green, green weak, press Show tips again; restart and confirm the three camera/palette values are still set and tips reappear.

## Requests for files outside the UX2.2 grant (exact)

1. **`ui/HUDRoot.gd` wiring (UX2.1 owner / integrator).** Required for the live click path to write through `GameSettings.set_value()` and for the Show tips again button:
   - At `ui/HUDRoot.gd:1119-1121` replace
     ```gdscript
     func _on_flyout_setting(id: StringName, value: Variant) -> void:
         if id == &"music_volume" and _music != null:
             _music.set_volume(float(value))
     ```
     with
     ```gdscript
     func _on_flyout_setting(id: StringName, value: Variant) -> void:
         if id == &"music_volume" and _music != null:
             _music.set_volume(float(value))
             return
         FlyoutContent.apply_setting_control(id, value)
     ```
     (`apply_setting_control` ignores unrelated ids; `music_volume` keeps its path. This covers `game_autosave`, camera and accessibility controls; `GameSettings.set_value()` saves the cfg, pushes autosave minutes, and emits `EventBus.setting_changed`, which `RTSCamera3D`, `MiniMapView`, `OverlayLegendChip` and `PlannerTips` already listen to.)
   - In `ui/HUDRoot.gd:1288 _on_flyout_action(action_id: StringName)` after `_close_popover()` add:
     ```gdscript
     if FlyoutContent.handle_setting_action(action_id):
         return
     ```
     so the Accessibility card action `settings_reset_tips` calls `GameSettings.current.reset_tips()`.
2. **`ui/chrome/flyout_drawer.gd` road tooltip (UX2.1 owner / integrator).** In `_build_row()` `&"road_thumb"` branch (around line 885-891) after `thumb.setup(...)` add:
   ```gdscript
   thumb.tooltip_text = String(row.get("description", ""))
   ```
   (`RoadThumbTile.setup()` sets its own tooltip after creation, so the assignment must come after `setup()`. The row descriptions are already produced by `FlyoutContent.road_picker_rows()`: open-land text for Terrain > Roads and in-community text for Community > Streets.)
3. **Stale tests outside the grant (owners):**
   - `tests/test_hud_binding.gd:1553` (`test_flyout_refreshes_when_the_world_changes`) expects `flyout.get_title_text() == "Terraform"`; update to `"Terrain"` (drawer now reads Terrain via `FlyoutDrawer.mode_label`, UX2.1 change). This is the only failure in `hud_binding` (669/1).
   - `tests/test_review_fixes.gd` has 3 failures from UX2.1 chrome updates: vitals tooltip text now has the long description (got `Happy · 72%\nRises with quiet streets…`, want `Happy · 72%`), and two bottom-bar mode-button tooltip assertions expecting `Terraform`/empty (mode button now says `Terrain (1)` with tooltip). UX2.1 owner to update.
   - `tests/test_hv01_modes.gd:43,54` still has `Terraform` in assertion messages only; it passes 98/0; optional wording cleanup.
4. **UI scale (optional, integrator decision).** If the integrator wants UI scale moved from Graphics to Accessibility, it needs `ui/settings/game_settings.gd::display_schema()` changed and `tests/test_hud_binding.gd`'s display-sheet field-count assertion updated (both outside the UX2.2 grant). Current state is deliberate and documented above.

## Remaining work / known gaps

1. Apply the two `ui/HUDRoot.gd` wiring edits and the `ui/chrome/flyout_drawer.gd` road-tooltip edit above (all UX2.1-owned); until then the click path from HUD to `GameSettings` and road thumbnail tooltips are not live (verified in headless helper tests and windowed probe with the helper bridge; the HUDRoot click path is NOT RUN end-to-end).
2. Refresh the stale outside-grant tests listed above (`hud_binding` 1 failure, `review_fixes` 3 failures).
3. Full suite: see command table; `test_cp55_invariants.gd` seeded fuzz is the long pole (known ~80 minutes in prior waves). The integrator should run `bash scripts/test.sh` to completion at wave close.
4. Settings category column at 1280x720 has 8 categories and scrolls; `CatalogColumn._reveal_selected()` now keeps the selected one visible, but a visible scrollbar/affordance for the extra row is a UX2.1 drawer/chrome nicety, not a functional blocker (mouse wheel scrolls the column; Accessibility is reachable).
5. No contract exception was needed for PLAN §3 names/signatures; all additions are additive helpers/optional args.
