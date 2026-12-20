# Usability pack: plan and contract

Goal: make Blockscape as easy to play as possible. A new player should never lose work, never be
stuck without knowing the next step, and never see a message that does not say what to do.

This file is the contract for the pack. §3 is **frozen**: every name, signature, key and action id in
it is fixed for all waves. A task that needs something §3 does not give records a contract request
in its report (skills/01 §11). It does not invent a seam.

## 1. Findings and where each one is fixed

The audit ran on 2026-12-17 against commit `bf5ce04`. F-numbers are used in prompts and reports.

| # | Finding | Evidence | Task | Status |
|---|---|---|---|---|
| F1 | Quit to menu, Quit to desktop, closing the window and in-game Load discard unsaved work without asking. `SaveService.is_dirty()` exists, but nothing calls it. | `ui/HUDRoot.gd` `_forward_game_action` | UX1.1 | Fixed — UX1.1, CR-078 applied in UX4.1; `tests/test_ux11_game_menu.gd`, `tests/test_ux41_release.gd` |
| F2 | There is no autosave. The only save file is named `autosave.res`, and every Save overwrites it. There is one slot, although `SaveSlots` supports named ones. | `core/SaveService.gd`, `core/save/SaveSlots.gd` | UX0.1, UX1.1 | Fixed — UX0.1 seams, UX1.1 UI; `tests/test_ux01_seams.gd`, `tests/test_ux11_game_menu.gd`, `tests/test_ux41_release.gd` |
| F3 | A right-button press cancels and puts the tool away, and it is consumed before the camera sees it. Right-drag pan is probably dead, and a right-drag drops the armed tool. | `systems/interaction/InteractionController.gd` ~l.110 | UX1.2 | Fixed — UX1.2; `tests/test_ux12_input.gd` |
| F4 | The key docs are stale after `bf5ce04`. The keys are now 1 Terraform, 2 Build, 3 Community, 4 Settings. `CONTROLS.md`, the README and an InteractionController comment still describe the old order. | `project.godot`, `core/GameState.gd` `MODE_ORDER` | UX1.2 (comment), UX4.1 (docs) | Fixed — UX1.2 comment, UX4.1 docs (`CONTROLS.md`, `README.md`); `tests/test_ux41_release.gd`, windowed walkthrough |
| F5 | Outside the planner there is no first-run guidance. A new sandbox opens in Terraform mode with nothing armed. | `scenes/Main.gd` `_apply_launch` | UX3.1 | Fixed — UX3.1; `tests/test_ux31_onboarding.gd`, UX4.1 walkthrough steps 1–5 |
| F6 | The first planner tip says "click points" even when Rectangle or Circle was picked. Dismissed tips are forgotten on restart. | `ui/community/planner_tips.gd` | UX2.3 | Fixed — UX2.3; `tests/test_ux23_planner_review.gd` |
| F7 | Esc never opens a game menu. Save, Load and Quit are buried in Settings > Game. | `InteractionController._escape` | UX1.2, UX1.1 | Fixed — UX1.2 (Esc sender), UX1.1 (game menu); `tests/test_ux12_input.gd`, `tests/test_ux11_game_menu.gd`, `tests/test_ux41_release.gd` |
| F8 | One mode has three names: Terraform on the button, Terrain in the docs, Landscape in code. Roads can be laid from two places, and Lots appear in two modes. | `ui/chrome/mode_switcher_module.gd`, `ui/flyout/flyout_content.gd` | UX2.1, UX2.2 | Fixed — UX2.1 (chrome), UX2.2 (catalog); `tests/test_ux21_chrome.gd`, `tests/test_ux22_catalog_settings.gd`, `tests/test_ux41_release.gd` |
| F9 | Toasts last 4 s. They have no dismiss, no hover pause, no click to locate and no history. | `ui/chrome/toast_card.gd`, `toast_stack.gd` | UX1.3 | Fixed — UX1.3; `tests/test_ux13_notices.gd` |
| F10 | Delete needs a second press within 2.5 s, although demolish can be undone. | `InteractionController.request_demolish_selection` | UX1.2 | Fixed — UX1.2, UX4.1 closes the removed building's inspector; `tests/test_ux12_input.gd`, `tests/test_ux41_release.gd`, walkthrough step 5 |
| F11 | Error messages read like developer logs: "Road placement failed.", "Cannot place this lot.", "Parcel registry is not ready.", "(error 7)". | grep `toast.emit(2` | UX1.4, UX1.5 | Fixed — UX1.4, UX1.5; release scan in `tests/test_ux41_release.gd`; `tests/test_ux14_messages.gd`, `tests/test_ux15_utility_status.gd` |
| F12 | Some failures are silent. A building draws no power or water until its lot is connected, and nothing shows it. A scenario that fails to load quietly becomes a sandbox. | `systems/utilities`, `scenes/Main.gd` | UX1.5, UX0.1 | Fixed — UX0.1 (scenario notice), UX1.5 (utility status); `tests/test_ux01_seams.gd`, `tests/test_ux15_utility_status.gd` |
| F13 | Unfinished features show to players: "Follow cam — coming in 0.3", overlays "coming in 0.2", and Studio groups "not connected yet". | `ui/inspector`, `ui/overlays`, `ui/chrome/utility_bar.gd`, `ui/building_creator` | UX2.5 | Fixed — UX2.5; `tests/test_ux25_unfinished.gd`, `tests/test_ux41_release.gd` |
| F14 | The status meters are empty pip columns. Their numbers exist only in tooltips. | `ui/vitals/vitals_module.gd` | UX2.1 | Fixed — UX2.1; `tests/test_ux21_chrome.gd` |
| F15 | The top bars are icon-only. Mode buttons get tooltips only in compact mode, and no tooltip names its key. | `ui/chrome/*` | UX2.1 | Fixed — UX2.1; `tests/test_ux21_chrome.gd`, `tests/test_ux41_release.gd` |
| F16 | The review card makes the player tick every advisory group before Commit. It shows cents, and its "advisories" heading is unreadable. | `ui/community/planner_review_card.gd` | UX2.3 | Fixed — UX2.3; `tests/test_ux23_planner_review.gd`, `tests/test_ux41_release.gd` |
| F17 | The minimap is an empty grid even with a community committed. The clock text is tiny. | `ui/minimap/**`, `ui/chrome/money_panel.gd` | UX2.4, UX2.1 | Fixed — UX2.1 (clock), UX2.4 (minimap); `tests/test_ux21_chrome.gd`, `tests/test_ux24_minimap.gd`, walkthrough minimap check |
| F18 | Edge pan cannot be turned off, although `CONTROLS.md` promises a setting. | `systems/interaction/RTSCamera3D.gd` | UX0.1, UX1.2, UX2.2 | Fixed — UX0.1 keys, UX1.2 camera, UX2.2 Settings > Camera; `tests/test_ux12_input.gd`, `tests/test_ux22_catalog_settings.gd` |
| F19 | Missing settings: camera speeds, invert orbit, colour-blind palette, show tips again, autosave interval. | `ui/settings/game_settings.gd` | UX0.1, UX2.2, UX2.5, UX3.2 | Fixed — UX0.1 keys, UX2.2 pages, UX2.5 overlays, UX3.2 zone tints; `tests/test_ux22_catalog_settings.gd`, `tests/test_ux25_unfinished.gd`, `tests/test_ux32_zone_palette.gd`, `tests/test_ux41_release.gd` |
| F20 | The in-game Controls page lists 12 keys and leaves out rotate, `P`, `Enter`, modifiers and the Studio keys. | `FlyoutContent.KEY_MAP` | UX2.2 | Fixed — UX2.2; `tests/test_ux22_catalog_settings.gd` |
| F21 | A scenario starts with no brief on screen. The goals sit in a small panel. | `ui/scenario/ScenarioHud.gd` | UX3.3 | Fixed — UX3.3; `tests/test_ux33_scenario_brief.gd`, walkthrough scenario brief check |

A second audit on 2026-12-20 found 15 gaps in the work above. All are fixed; the CHANGELOG entry
"Usability follow-up" lists them, and `tests/test_cp62_fitted_neighbourhood.gd`,
`tests/test_ux23_planner_review.gd` and `tests/test_ux31_onboarding.gd` hold the new behaviour.

## 2. Rules every task follows

- **The player never loses work silently.** Anything that discards unsaved changes asks first, in
  one sentence, with **Save**, **Don't save** and **Cancel**.
- **Every message says what to do next.** A failure names the cause in player words and the fix:
  "This lot is too small for that house. Pick a smaller design or merge lots." It never shows an
  error code, an internal id, a class name or "not ready".
- **Undo replaces confirmation.** An action that can be undone happens at once and offers **Undo**.
  Only an action that cannot be undone (overwriting a save, quitting) asks first.
- **Nothing unfinished is visible.** A control whose system does not exist is hidden, not greyed.
  The exception is the community-first gate, which explains itself and offers the step.
- **The user's HUD rule still holds:** no label repeats at two levels, and a level with one child is
  not drawn (`docs/hud-v2/PROPOSAL.md` §1).
- **Visible names are plain.** The mode is **Terrain** in every visible string. The internal
  `landscape` id, the action names and the save data stay unchanged.

## 3. Frozen seams (the contract)

UX0.1 lands all of §3.1 to §3.4. Later waves only consume them.

### 3.1 EventBus (add only; `toast` keeps working)

```gdscript
signal notice_posted(notice: Dictionary)
signal setting_changed(key: StringName, value: Variant)
```

`notice` keys (all optional except `text`):

| Key | Type | Meaning |
|---|---|---|
| `text` | String | The message, in player words |
| `severity` | int | 0 info, 1 warning, 2 error. Default 0 |
| `undo` | bool | Show an **Undo** button that calls `CommandStack.undo()` when `CommandStack.can_undo()` |
| `focus` | Vector3 | Show a **Show me** button that frames this world point |
| `sticky` | bool | Stay until dismissed. Default: true for severity 2, false otherwise |

`EventBus.toast(severity, message)` stays valid. The HUD renders it as
`{"text": message, "severity": severity}`.

`setting_changed` fires once per key after `GameSettings.load_settings()` and again on every change,
for every key in §3.3.

### 3.2 SaveService (core, additive)

```gdscript
const AUTOSAVE_SLOT := &"autosave"          # == SaveSlots.DEFAULT_SLOT; file stays autosave.res
var autosave_minutes: int = 5               # 0 = off; set from the game/autosave_minutes setting
func list_slots() -> Array[Dictionary]      # newest first
func delete_slot(slot: StringName) -> Error
func next_free_slot() -> StringName         # "save-1", "save-2", …
func has_any_save() -> bool
func get_current_slot() -> StringName       # slot last saved to or loaded from; &"" for a new game
func autosave() -> Error                    # writes AUTOSAVE_SLOT; does NOT clear is_dirty()
```

A `list_slots()` row is `{"slot": StringName, "label": String, "district": String,
"modified_unix": int, "autosave": bool}`. `label` is player-facing: "Autosave" or the district name
plus the save time.

The autosave timer counts real seconds while `GameState.play_state` is PLAYING and `is_dirty()` is
true. It skips a tick while the active tool is armed (`ToolService.get_active_tool()` with
`is_armed()`) and tries again on the next second. A successful autosave posts one info notice:
"Autosaved". A failed one posts an error notice.

Player saves go to named slots. **Save** writes `get_current_slot()`, or `next_free_slot()` when that
is empty or the autosave slot. **Save as new** always writes `next_free_slot()`. The title screen's
Continue loads the newest row of `list_slots()`.

### 3.3 GameSettings keys (`ui/settings/game_settings.gd`, same `user://settings.cfg`)

| Key | Type | Default | Values |
|---|---|---|---|
| `controls/edge_pan` | bool | `true` | |
| `controls/pan_speed` | int | `100` | 50, 75, 100, 150, 200 (percent) |
| `controls/zoom_speed` | int | `100` | 50, 75, 100, 150, 200 (percent) |
| `controls/invert_orbit` | bool | `false` | |
| `game/autosave_minutes` | int | `5` | 0, 2, 5, 10 |
| `game/show_tips` | bool | `true` | |
| `game/tips_seen` | PackedStringArray | `[]` | tip ids, e.g. `planner:draw_area`, `start:plan` |
| `access/palette` | StringName | `&"standard"` | `standard`, `deuteranopia`, `protanopia`, `tritanopia` |

Access is `GameSettings.get_value(key: StringName) -> Variant` and
`GameSettings.set_value(key: StringName, value: Variant) -> bool`. `set_value` rejects a value
outside the table, saves, and emits `setting_changed`. `GameSettings.reset_tips()` clears
`game/tips_seen` and sets `game/show_tips` to true.

`GameSettings.palette_colors(palette: StringName) -> Dictionary` returns the zone and overlay ramp
colours for a palette. Its keys are `residential`, `commercial`, `civic`, `park`, `ramp_low`,
`ramp_mid` and `ramp_high`. The `standard` values are today's colours. The other palettes stay
distinguishable for that colour-vision type.

### 3.4 Action ids on `EventBus.action_requested`

| Id | Sent by | Handled by |
|---|---|---|
| `&"open_game_menu"` | InteractionController: Esc with nothing to cancel and no tool armed | HUD game menu (UX1.1) |
| `&"save_as"` | HUD game menu | SaveService writes `next_free_slot()` |
| `&"connect_utilities"` (target: the BuildingInstance) | Inspector action on a building | UtilityService connects that building's lot to the nearest served network, as one undoable command |

The existing `save`, `load`, `quit_menu` and `quit_desktop` ids keep their meaning. Before acting,
the HUD runs the unsaved-changes prompt (UX1.1).

### 3.5 Camera (`systems/interaction/RTSCamera3D.gd`, lane I)

The camera listens to `EventBus.setting_changed` for the four `controls/*` keys. It exposes
`edge_pan_enabled: bool` (exists), `pan_speed_scale: float`, `zoom_speed_scale: float` and
`invert_orbit: bool`, and keeps `frame_position(point: Vector3, radius: float)` (exists) for
**Show me**.

### 3.6 Building utility status (data/BuildingInstance.gd, lane B, UX1.5)

`get_inspect_rows()` adds one row per service whose status is not served. It is
`{"label": "Power" | "Water" | "Sewer", "value": "Not connected", "tone": 2}`. The status is read
duck-typed through `ServiceLocator.get_service(&"utilities")`. When any service is missing,
`get_inspect_actions()` adds `{"id": &"connect_utilities", "label": "Connect water and power"}`.

## 4. Not in this pack

Picking a citizen with the mouse, the pollution overlay's data quality, applying insolvency,
enforcing `max_road_segments`, vehicles, gamepad, localisation and key rebinding. Key rebinding is a
read-only list in this pack. It needs its own design first.
