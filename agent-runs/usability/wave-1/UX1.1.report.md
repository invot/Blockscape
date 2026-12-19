## UX1.1 — Game menu and save safety: report

- Files created:
  - `ui/menu/save_list_panel.gd` (+ `ui/menu/save_list_panel.gd.uid`)
  - `tests/test_ux11_game_menu.gd` (+ `.uid`)
  - `agent-runs/usability/wave-1/UX1.1.game_menu.png` (refreshed by the fix run)
  - `agent-runs/usability/wave-1/UX1.1.unsaved_prompt.png` (refreshed by the fix run)
  - `agent-runs/usability/wave-1/UX1.1.title_load_list.png` (refreshed by the fix run)
  - `agent-runs/usability/wave-1/UX1.1.fixed_game_menu_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.fixed_unsaved_prompt_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.fixed_title_load_list_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.fixed_settings_save_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.fixed_load_list_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.fixed_load_failure_1280x720.png`
  - `agent-runs/usability/wave-1/UX1.1.report.md`
  - `agent-runs/usability/wave-1/UX1.1.done`
  - `agent-runs/usability/wave-1/UX1.1.fix.done`
- Files edited (all inside the UX1.1 grant):
  - Original UX1.1: `ui/HUDRoot.gd`, `ui/chrome/modal_host.gd`, `scenes/TitleScreen.gd`, `scenes/LaunchOptions.gd`, `scenes/Main.gd` (`_apply_launch` LOAD branch only).
  - UX1.1 fix (this pass): `ui/HUDRoot.gd`, `ui/menu/save_list_panel.gd`, `tests/test_ux11_game_menu.gd`.
- Files in the grant not changed (not needed): `ui/HUDRoot.tscn`, `scenes/TitleScreen.tscn`, `tests/test_hv41_release.gd` (it has no quit-toast assertion and passes 1202/0).
- Tests added: `tests/test_ux11_game_menu.gd` — 17 tests, 291 assertions, all passing (wave close adds the failed-delete notice test and the Autosave confirm-row detail check). Covers: `open_game_menu` opens/pauses/restores the clock and all seven buttons; Resume, Esc, Settings close paths; Save, Save as new and failed-save notices; empty Load list message; `confirm_discard` clean/dirty, exact question and buttons, Cancel, Don't save, Save success/failure, current/autosave slot fallback; Settings > Game quit/load paths; window-close notification + `auto_accept_quit` restore; Load list order/label/detail/Delete two-step/load through prompt; title Continue/Load… hidden/shown, tooltip, title Load list; LaunchOptions slot; Main LOAD branch chosen slot + failure notice. Fix pass adds: Settings > Game Save writes the named slot (current slot, or `next_free_slot()` when empty/autosave) and posts `Saved to <label>` / the failure notice, never the autosave slot or `request_game_action` (`test_settings_save_writes_the_named_slot_and_posts_the_notice`); bus `load` prompts when dirty, Cancel keeps the district, Don't save loads newest, Save writes then loads only on success, clean loads at once, empty list warns (`test_bus_load_runs_through_the_prompt`); bus `save` / `save_as` write named slots (`test_bus_save_and_save_as_write_named_slots`); bus `quit_menu` / `quit_desktop` prompt when dirty and answer with the headless guard when clean (`test_bus_quit_ids_run_through_the_prompt_and_headless_guard`); real-autoload bus save detaches SaveService while the HUD is live, leaves the autosave file untouched, and reconnects SaveService on `_exit_tree()` (`test_bus_save_detaches_save_service_and_reconnect_restores_it`); named row detail empty, autosave row keeps `<district> · <time>` (in `test_load_list_matches_slots_and_delete_asks_first`); slot-id label fallback and autosave label (`test_label_fallback_never_shows_the_slot_id`); load-failure next-step text from Settings and the Load list (`test_load_failure_notice_names_the_next_step`).
- Commands run (from `cd /d/projects/Blockscape`):

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux11_game_menu` | `test_ux11_game_menu.gd 291 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 665 assertions, 0 failures` / `test.sh: OK` (the owner's update to the new UX1.1 contract is in the tree) | 0 |
| `bash scripts/test.sh save` | `test_save.gd 170 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv41_release` | `test_hv41_release.gd 1202 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 572 assertions, 0 failures` / `test.sh: OK` | 0 |
| Windowed check via `scripts/godot.sh` (1280x720, real Main + TitleScreen, isolated APPDATA/LOCALAPPDATA) | `WINDOWED CHECKS=87 FAILURES=0`, exit 0; six new + three refreshed screenshots viewed | 0 |
| `bash scripts/test.sh` (full suite, earlier UX1.1 run; not re-run by this fix) | Started at 16:04; 63 test files reported through `test_cp54_hud_polish.gd`. `test_architecture.gd` (4 failures) and `test_building_math.gd` (1 failure) failed on concurrent uncommitted edits outside the UX1.1 grant; the run then entered `test_cp55_invariants.gd` seeded fuzz (about 80 min) and was stopped. Not a full-suite pass. Both failing suites passed when re-run. | stopped |
| `bash scripts/test.sh architecture` (earlier retry after concurrent fix) | `test_architecture.gd 899 assertions, 0 failures` | 0 |
| `bash scripts/test.sh building_math` (earlier) | `test_building_math.gd 426 assertions, 0 failures` | 0 |
| `bash scripts/test.sh test_save` (earlier) | `test_save.gd 170 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux01_seams` (earlier) | `test_ux01_seams.gd 356 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hv41_release` (earlier) | `test_hv41_release.gd 1202 assertions, 0 failures` | 0 |
| Windowed check via `scripts/godot.sh` (earlier UX1.1 run) | `WINDOWED PASSES=45 FAILURES=0` | 0 |

Shared-gate note: the first architecture run failed 3 assertions (`systems/interaction/props/PropTool.gd`, `systems/roads/RoadTool.gd`, `systems/zoning/ParcelTool.gd`) and the retry failed 4 (adding `systems/building_editor/ApplyLotEditCommand.gd`). The violations were `Class._private` strings in `push_warning(...)` calls added by a parallel lane's message-wording work (UX1.4/other concurrent task files, outside the UX1.1 grant). Those files were fixed by that lane moments later; architecture now passes 0 failures. `test_building_math.gd`'s 1 failure came from concurrent `data/BuildingInstance.gd` / `systems/building_editor/ApplyLotEditCommand.gd` edits and also passes now. Integrator: run the full `bash scripts/test.sh` at commit time (the cp55 fuzz is the long pole).

## What landed

1. **Game menu** — `HUDRoot.open_game_menu()` is opened by `EventBus.action_requested(&"open_game_menu", null)` (UX1.2 sends it on Esc). Centred `ModalHost` card titled `Game menu`, stacked pearl-glass buttons: Resume, Save, Save as new, Load…, Settings, Quit to menu, Quit to desktop. Settings closes the menu and switches to Settings mode. Open pauses `GameClock` and close restores the previous speed (Resume, Esc, X, shade, Settings, or replacing with the prompt). Save writes the current slot (`next_free_slot()` when empty or autosave); Save as new writes `next_free_slot()` directly (with the fake `save_service_override` or the real autoload).
2. **Unsaved-changes prompt** — one `HUDRoot.confirm_discard(then: Callable)`. Clean session runs `then` at once. Dirty session asks with the exact text `You have unsaved changes. Save before you continue?` and Save / Don't save / Cancel. Save writes the current slot and continues only when the save succeeded; a failed Save keeps the prompt open and posts the error notice. Quit to menu, Quit to desktop and Load from the game menu and Settings > Game all go through it; the same ids on `EventBus.action_requested` (`load`, `quit_menu`, `quit_desktop`, `save`, `save_as`) are handled by the HUD too. Settings > Game Save now writes the player's named slot through `_save_current_slot()` and posts `Saved to <label>` / `Could not save…` (never the autosave file, never `Game saved`). Settings > Game Load with no saves posts the warning notice `No saved games yet.`; with saves it loads the newest slot through the prompt.
3. **Window close** — `HUDRoot._enter_tree` sets `get_tree().auto_accept_quit = false`; `_exit_tree` restores `true` (and restores a paused menu clock). `NOTIFICATION_WM_CLOSE_REQUEST` routes through `confirm_discard(_do_quit_to_desktop)` when the HUD is visible; a hidden HUD (Studio-only builder) quits directly. Headless runs keep the old `Quitting is not available yet` toast and never quit/change scene through the test runner.
4. **Load… list** — `SaveListPanel` (shared by HUD `ModalHost.open_content` and the title screen panel) shows `SaveService.list_slots()` newest first. Each named row shows its label once (which already carries district and save time); its Detail line is hidden and takes no space. The `Autosave` row keeps the detail line `<district> · <time>`. Load and Delete per row; Delete turns the row into an inline `Delete "<label>"? You cannot undo this.` with Cancel / Delete; only the confirmed Delete calls `delete_slot()`. Loading a row goes through `confirm_discard`. Empty list shows exactly `No saved games yet.`. Row titles never show an internal slot id (empty label or label equal to the slot id shows `Saved game`).
5. **Save feedback** — Game menu Save, Save as new, Settings > Game Save and prompt Save post `EventBus.notice_posted` with `{"text": "Saved to <label>", "severity": 0}`; failures post `{"text": "Could not save. Your previous save is unchanged.", "severity": 2}`. Load success posts `Game loaded` info; load failure posts `Could not load that save. Your district is unchanged. Try another save or start a new game.` error (sticky). The label fallback for an unlisted slot or a row with no label is `your game`.
6. **Title screen** — `Load game` is replaced by `Continue` (loads newest row, tooltip is its label) and `Load…` (same `SaveListPanel` in a pearl-glass panel). Both are hidden when there is no save and are never shown disabled; deleting the last save hides them and the panel. Scenario buttons no longer carry the brief tooltip (the label stays). `LaunchOptions` carries the chosen slot; Main's LOAD branch calls `SaveService.load_slot(slot)`, falls back to `load_from()` for an empty slot, and posts `No saved game could be loaded. Try another save or start a new game.` as an error notice.
7. **Legacy quit path** — the windowed `Quitting is not available yet` path is removed; the headless answer stays.

## Exact interface handoffs

- `ui/menu/save_list_panel.gd` — `class_name SaveListPanel extends VBoxContainer`
  - Signals: `load_requested(slot: StringName)`, `delete_requested(slot: StringName)`
  - `setup(rows: Array) -> void`, `refresh(rows: Array) -> void`, `get_rows() -> Array`, `get_row_count() -> int`, `get_slot_order() -> Array[StringName]`, `get_row_label(slot: StringName) -> String`, `get_row_detail(slot: StringName) -> String`, `get_load_button(slot: StringName) -> Button`, `get_delete_button(slot: StringName) -> Button`, `get_confirm_button() -> Button`, `get_cancel_button() -> Button`, `is_confirming() -> bool`, `get_pending_delete() -> StringName`, `get_empty_text() -> String`, `is_empty_state_visible() -> bool`
  - `get_row_detail(slot: StringName) -> String` — exact meaning after the fix: the visible detail text of that row. It is `""` for a named (non-autosave) row, because its Detail label is hidden and takes no space (the row title already carries `<district> — <time>`); it is `<district> · <time>` for the `autosave` row; it is `""` when the slot is not listed or is showing the inline delete-confirm row.
  - `get_row_label(slot: StringName) -> String` — the visible row title: the `list_slots()` `label`; when that label is empty or equals the internal slot id it shows `Saved game` (never the slot id). The inline delete prompt uses the same title.
  - `static format_time(unix: int) -> String`; constants `EMPTY_TEXT := "No saved games yet."`, `WIDTH_HINT := 420.0`
- `ui/chrome/modal_host.gd`
  - New signal: `closed(modal_id: StringName)`
  - `open(modal_id: StringName, title: String, body: Array, actions: Array, opts: Dictionary = {}) -> bool` — additive `opts` key `"stacked": bool` for vertical action buttons; existing callers unchanged. Action buttons carry meta `&"action_id"`.
  - New: `open_content(modal_id: StringName, title: String, content: Control, actions: Array = [], opts: Dictionary = {}) -> bool`, `recenter() -> void`
  - Body/action children are detached and `queue_free()`d, never freed while a button signal is emitting.
- `ui/HUDRoot.gd`
  - `var save_service_override: Object = null` (duck-typed SaveService slot surface seam)
  - `open_game_menu() -> bool`, `confirm_discard(then: Callable) -> void`, `open_load_list() -> bool`, `get_save_list_panel() -> SaveListPanel`
  - Modal ids: `&"game_menu"`, `&"confirm_discard"`, `&"load_list"`; menu action ids: `&"resume"`, `&"save"`, `&"save_as"`, `&"load"`, `&"settings"`, `&"quit_menu"`, `&"quit_desktop"`; prompt ids: `&"save"`, `&"discard"`, `&"cancel"`.
  - Bus action ids handled by `HUDRoot._on_action_requested()` while the HUD is live: `&"open_game_menu"` (opens the game menu), `&"save"` (`_save_current_slot()` → `Saved to <label>` notice), `&"save_as"` (`next_free_slot()` → `Saved to <label>` notice), `&"load"` (`_begin_settings_load()`: newest slot through the prompt, or `No saved games yet.` warning when empty), `&"quit_menu"` and `&"quit_desktop"` (through `confirm_discard`; clean headless runs answer with the `Quitting is not available yet` toast).
  - SaveService listener ownership: in `_ready()`, after connecting its own handler, the HUD walks `EventBus.action_requested.get_connections()` and disconnects every callable whose object is the `SaveService` autoload, keeping those callables in `_detached_save_callables`. In `_exit_tree()` it reconnects each saved callable only when not already connected. Other lanes' bus connections are untouched. This is a temporary HUD-side bridge; see Contract requests for the durable `core/SaveService.gd` change.
  - Constants: `SAVE_FAILED_TEXT := "Could not save. Your previous save is unchanged."`, `LOAD_FAILED_TEXT := "Could not load that save. Your district is unchanged. Try another save or start a new game."`, `SAVE_LABEL_FALLBACK := "your game"`, `DISCARD_QUESTION := "You have unsaved changes. Save before you continue?"`
  - New private helpers only: `_save_next_free_slot()`, `_detach_save_service_listener()`, `_reconnect_save_service_listener()`. No new public methods or signatures.
- `scenes/LaunchOptions.gd`
  - `static var load_slot: StringName = &""`
  - `static func request(launch_kind: int, id: StringName = &"", slot: StringName = &"") -> void`
  - `take() -> Dictionary` now has `{"kind", "scenario_id", "slot"}`; `reset()` clears `load_slot`
  - `static func start(tree: SceneTree, launch_kind: int, id: StringName = &"", slot: StringName = &"") -> void` (additive optional arg)
- `scenes/TitleScreen.gd`
  - `var save_service_override: Object = null`
  - `continue_game() -> void` (new), `load_game() -> void` (alias), `toggle_save_list() -> void`, `get_save_list_panel() -> SaveListPanel`, `get_save_panel() -> GlassPanel`
  - Button ids: `&"continue"` (`Continue`), `&"load"` (`Load…`); `Continue` tooltip = newest row label.
  - `scenes/Main.gd` — LOAD branch: `request.get("slot", "")` non-empty → `SaveService.load_slot(slot)`, empty → `SaveService.load_from()`; failure notice `{"text": "No saved game could be loaded. Try another save or start a new game.", "severity": 2}`.

## Check fixes (UX1.1.check.md §4)

1. **ISSUE-1 — Settings > Game Save used the legacy autosave path and posted `Game saved`.** `HUDRoot._forward_game_action(GAME_ACTION_SAVE)` now calls `_post_save_notice(_save_current_slot())`: it writes `get_current_slot()`, or `next_free_slot()` when that is empty or the autosave slot, through `save_slot()`, posts `Saved to <label>` (severity 0) or `Could not save. Your previous save is unchanged.` (severity 2), never emits `save` on the bus and never waits on `save_completed`. The `GAME_ACTION_SAVE` branch of `_on_save_completed()`, the `EventBus.save_completed` connection, `_on_save_completed()` and `_pending_game_action` are removed; `"Game saved"` is no longer a notice this HUD can post. The stale `save_completed` comments were refreshed. Covered by `test_settings_save_writes_the_named_slot_and_posts_the_notice` (clean, dirty, autosave-current, failure; asserts no autosave write, no `request_game_action`/`save_to` call, no `Game saved` text).
2. **ISSUE-2 — frozen `load`, `quit_menu`, `quit_desktop` ids not handled by the HUD.** `HUDRoot._on_action_requested()` now handles `load` → `_begin_settings_load()`, `quit_menu` → `_request_quit_to_menu()`, `quit_desktop` → `_request_quit_to_desktop()`, `save` → `_post_save_notice(_save_current_slot())`, `save_as` → `_post_save_notice(_save_next_free_slot())`, and keeps `open_game_menu`. `_menu_save_as()` uses the direct `_save_next_free_slot()` helper instead of emitting `save_as` on the bus. To fix the listener-order conflict with the earlier-connected SaveService autoload, `_ready()` detaches SaveService's `EventBus.action_requested` callable(s) by Callable object (no dependency on its private method name) and `_exit_tree()` reconnects them when not already connected; other lanes' connections are untouched and core-only runs keep SaveService's bus behaviour. Covered by `test_bus_load_runs_through_the_prompt`, `test_bus_save_and_save_as_write_named_slots`, `test_bus_quit_ids_run_through_the_prompt_and_headless_guard` and `test_bus_save_detaches_save_service_and_reconnect_restores_it`.
3. **ISSUE-3 — every non-autosave row repeated its label in the detail line.** `SaveListPanel._detail_text()` returns `""` for any row where `autosave` is false; `_build_row()` hides the `Detail` label (and it takes no space) for those rows. The `Autosave` row keeps `<district> · <time>`. `get_row_detail()` returns `""` for named rows and the detail text for the autosave row. Row titles stay the `list_slots()` label; an empty label or one equal to the slot id falls back to `Saved game` so the slot id is never shown (also in the delete prompt). Load/Delete buttons, the inline delete confirm and the row keys are unchanged. Covered by the updated `test_load_list_matches_slots_and_delete_asks_first` and the windowed title/HUD load-list checks.
4. **ISSUE-4 — `_label_for_slot()` fell back to the internal slot id.** It now returns `Autosave` for `SaveService.AUTOSAVE_SLOT`; a matching row's label when non-empty and not the slot id; otherwise `SAVE_LABEL_FALLBACK := "your game"` (the notice reads `Saved to your game`). It never returns `String(slot)`. Covered by `test_label_fallback_never_shows_the_slot_id` (save OK with an empty list, save with a row whose label is empty, autosave label check).
5. **ISSUE-5 — load-failure notice said nothing about what to do next.** `LOAD_FAILED_TEXT` is now `"Could not load that save. Your district is unchanged. Try another save or start a new game."` (severity 2). `_load_slot_now()` is the one place that posts it, so the Load list failure and Settings > Game load failure share it. Covered by `test_load_failure_notice_names_the_next_step` (Settings/bus path and Load-list row path).

### Player-facing strings (changed/added by the fix)

- Save success: `Saved to <label>` (unchanged wording; now also used by Settings > Game Save and the bus `save`/`save_as`).
- Save fallback label: `your game` → notice `Saved to your game` (when the slot is not listed or its row has no label).
- Autosave label: `Autosave` (notice `Saved to Autosave` when that label is used).
- Save failure: `Could not save. Your previous save is unchanged.` (unchanged).
- Load failure: `Could not load that save. Your district is unchanged. Try another save or start a new game.` (new; replaces `Could not load that save. Your district is unchanged.`).
- Removed: `Game saved`.
- Load list: named row title `<district> — <time>` once, no detail line; `Autosave` row title `Autosave` with detail `<district> · <time>`; row title fallback `Saved game` when a label is empty or equals the slot id; delete prompt `Delete "<title>"? You cannot undo this.`.

## PLAN.md §1 findings closed

- **F1** closed: Quit to menu, Quit to desktop, window close and in-game Load all ask before discarding unsaved work via the one `confirm_discard` prompt; the headless guard is kept. The frozen bus ids (`save`, `load`, `quit_menu`, `quit_desktop`, `save_as`) now route through the same HUD paths.
- **F2** closed (UI side): Save (including Settings > Game Save) writes the current slot or the next free slot, Save as new adds a free slot, the autosave slot is never overwritten by a player Save, the Load list lists all named/autosave slots newest first with label/district/time (named rows show their label once), and the title Continue loads the newest slot.
- **F7** closed (with UX1.2's Esc sender): Esc opens the game menu via `open_game_menu`; Resume and Esc close it, and Save/Load/Quit are in that menu.
- Not in UX1.1 scope and not claimed: other findings (F3–F21).

## Visual / windowed evidence

Fix pass windowed run through `scripts/godot.sh` (real window, Vulkan 1.4 Forward+ on RX 9060 XT, 1280x720, isolated `APPDATA`/`LOCALAPPDATA` in a temp folder, real `scenes/Main.tscn` -> `TitleScreen.tscn` startup flow and the real title Load… -> `Main.tscn` LOAD flow; temporary driver in the wave-1 folder, deleted afterward along with the temp app data). Log: `WINDOWED CHECKS=87 FAILURES=0`, exit 0. Observed and screenshots viewed:

- `UX1.1.fixed_game_menu_1280x720.png` (and refreshed `UX1.1.game_menu.png`): centred pearl-glass `Game menu` card over the Harbor district with all seven stacked buttons (Resume primary, Save, Save as new, Load…, Settings, Quit to menu, Quit to desktop); the clock paused (0).
- `UX1.1.fixed_unsaved_prompt_1280x720.png` (and refreshed `UX1.1.unsaved_prompt.png`): after a real committed edit, `EventBus.action_requested(&"load", null)` opened the centred `Unsaved changes` card with `You have unsaved changes. Save before you continue?` and Save / Don't save / Cancel; the district stayed current (Harbor, save-2, still dirty) until Cancel closed it and kept both the district and the edit.
- `UX1.1.fixed_settings_save_1280x720.png`: Settings > Game page with the Save game / Load game / Quit to menu / Quit to desktop buttons; pressing Save posted the bottom-right info card `Saved to Harbor — 2026-12-18 18:41`, kept save-2 as the current slot, wrote the matching named slot file, and left the autosave file bytes and modified time unchanged.
- `UX1.1.fixed_load_list_1280x720.png`: the HUD Load game modal with three rows, newest first: `Harbor — 2026-12-18 18:41`, `Riverside — 2026-12-18 18:41`, `Autosave` with the detail line `Riverside · 2026-12-18 18:41` under it; named rows show their label once with no repeated district/time line, each row has Load and Delete, Close at the foot.
- `UX1.1.fixed_load_failure_1280x720.png`: with the listed `save-1` file deleted behind the open Load list, pressing its Load button closed the list and posted the sticky red error card `Could not load that save. Your district is unchanged. Try another save or start a new game.` (full sentence visible over three lines); the district stayed Harbor (save-2).
- `UX1.1.fixed_title_load_list_1280x720.png` (and refreshed `UX1.1.title_load_list.png`): title screen with Continue and Load… visible and the Load game panel listing `Harbor — …`, `Riverside — …`, `Autosave` (with `Riverside · …` detail); named rows show their label once. Continue's tooltip equalled the newest label.
- Exact check not covered by scripted input: clicking the OS titlebar close X. Earlier UX1.1 invoked `Node.NOTIFICATION_WM_CLOSE_REQUEST` on the live windowed HUD (same handler). For a manual check: make an edit in the district, click the window X, confirm the prompt appears, then Cancel and confirm the district stays.

## Contract requests

- None of the frozen PLAN §3 names/signatures were changed. All additions are backwards-compatible optional arguments or new helpers listed above.
- **Settings > Game Save / bus ids — implemented in the HUD (replaces the earlier proposed exception).** `_forward_game_action(GAME_ACTION_SAVE)` and the bus `save` / `save_as` ids now write the player's named slot (`get_current_slot()`, or `next_free_slot()` when empty or autosave) and post `Saved to <label>` / `Could not save…`; bus `load`, `quit_menu` and `quit_desktop` run through `confirm_discard`.
- **Temporary HUD-side bridge; durable change requested in `core/SaveService.gd` (skills/01 §11):**
  - Caller: `ui/HUDRoot.gd::_ready()` / `_exit_tree()` and any caller that emits the player save ids on `EventBus.action_requested` while a district HUD is live.
  - Proposed change at `core/SaveService.gd:642-648` (SaveService's bus handler): stop acting on the player save ids (`save`, `load`, `quit_menu`, `quit_desktop`, and `save_as` if the HUD owns it) when a HUD owns them — for example a HUD-owned flag checked by the handler, or removing those ids from the bus handler while keeping `request_game_action()` for direct callers and core-only tests.
  - Fallback used meanwhile: `HUDRoot._ready()` walks `EventBus.action_requested.get_connections()` and disconnects every callable whose object is the `SaveService` autoload (stored in `_detached_save_callables`); `_exit_tree()` reconnects them only when not already connected, restoring SaveService's bus behaviour for core-only runs (for example `tests/test_save.gd` and `tests/test_ux01_seams.gd` stay green). This detach/reconnect is a temporary HUD-side bridge, not the durable ownership fix.
  - Blocker: none for the HUD contract; the integrator decides whether to move the ownership into core.
- **Request to the owner of `tests/test_hud_binding.gd` (outside the UX1.1 grant) — resolved in the tree:** `tests/test_hud_binding.gd` now pins the new contract and passes 665/0.
  - `test_settings_save_load_quit_answer_with_a_toast` (`:1451-1488`): `:1471` and `:1478` pin the old `Game saved` wording (and expect Settings Save to touch the autosave slot). Update them to the new contract: Settings > Game Save writes a named slot (`get_current_slot()` / `next_free_slot()`) and posts `Saved to <label>` (severity 0 notice; the HUD's toast stack shows the notice text); Quit still answers `Quitting is not available yet` in headless runs; Load still posts/loads `Game loaded`.
  - `test_save_card_asks_on_the_action_signal` (`:1491-1526`): `:1510-1512` expect `[&"save"]` on `EventBus.action_requested` and the `Game saved` toast from `save_completed`. The HUD now handles the bus `save` id itself (SaveService's bus listener is detached while the HUD is live), so update the test to the new contract (or to the durable core change above).
  - Cleanup note for both tests: they today back up and restore only the autosave file. Because Settings Save now writes a named slot (for example `save-1`), the update must also delete or restore that named slot so test runs do not leave saves in the player's save folder.

## Wave-close follow-ups (UX1.1 check §4 and §6)

1. `ui/menu/save_list_panel.gd` — `get_row_detail()` now returns `""` while `_confirm_slot == slot`, so the Autosave row reports no detail text while its inline delete-confirm row is shown (named rows already returned `""`). Covered in `test_load_list_matches_slots_and_delete_asks_first`.
2. `ui/HUDRoot.gd` and `scenes/TitleScreen.gd` — a `delete_slot()` that returns non-OK now posts the error notice `Could not delete that save. The file may be locked or read-only. Close other apps using it, then try again.` (`HUDRoot.DELETE_FAILED_TEXT`, severity 2) and the refreshed list still shows the row. Covered by `test_failed_row_delete_posts_an_error_notice` (HUD Load list and title Load… list).
3. `scenes/Main.gd:128` — the failed-load notice now reads `No saved game could be loaded. Try another save or start a new game.` Covered by `test_main_load_branch_uses_the_chosen_slot_and_posts_a_notice_on_failure`.

## Known gaps / remaining work

1. Resolved: `tests/test_hud_binding.gd` was updated by its owner to the new UX1.1 contract and passes **665 assertions, 0 failures** (the old-contract failures are gone).
2. Full `bash scripts/test.sh` did not complete in the fix run: it reported 63 files through `test_cp54_hud_polish.gd`, hit two failures from concurrent uncommitted files outside this grant that pass now when re-run, then entered the ~80-minute `test_cp55_invariants.gd` fuzz and was stopped. The integrator runs the full suite at wave close; every gated suite listed above passes, including `hud_binding` 665/0.
3. Settings > Game Load with no saves posts `No saved games yet.` (severity 1) and does not open a modal; the prompt did not specify this empty Settings path, only the Load… list text.
4. `tests/test_hv41_release.gd` needed no edit (no quit-toast assertion there) and passes 1202/0; `tests/test_ux11_game_menu.gd` is the coverage for this work.
