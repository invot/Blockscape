# UX1.1 — Game menu and save safety: review (round 2)

Reviewer pass on the current working tree in `D:\projects\Blockscape` (main), after the fix run
recorded in `UX1.1.fix.done` and the "Check fixes" section of `UX1.1.report.md`.
Task: `docs/usability/prompts/UX1.1.prompt.txt`; fix task: `agent-runs/usability/wave-1/UX1.1.fix.prompt.txt`;
contract: `docs/usability/PLAN.md`.
No project file was edited; this file and `UX1.1.check.done` are the only outputs.

**Verdict: OK** (all five round-1 issues are fixed; no blocking bug found; three non-blocking notes below).

---

## 1. Deliverables and acceptance checks

| # | Task item | Status | Evidence |
|---|---|---|---|
| 1 | Centred game menu opened by `EventBus.action_requested(&"open_game_menu", null)`; seven buttons in order; Settings switches mode and closes; clock paused and previous speed restored; Esc/Resume close; ModalHost + pearl glass reused | DONE | `ui/HUDRoot.gd:173` (connect), `1467-1470` (bus handler), `1391-1413` (menu + pause), `1483-1490` (`closed` restores clock), `1506-1526` (actions), `643-647` (`_exit_tree` restores a paused menu clock), `ui/chrome/modal_host.gd:52-58,282-303` (optional `stacked` on the one host). `UX1.1.fixed_game_menu_1280x720.png` viewed: centred card, seven stacked buttons. |
| 2 | One shared `confirm_discard(then)`: clean runs at once; dirty asks the exact question with Save / Don't save / Cancel; Save writes the current slot (PLAN §3.2) and continues only on success; quit_menu, quit_desktop and load routed from the menu, Settings > Game and the bus | DONE | `ui/HUDRoot.gd:1415-1436` (prompt), `1385` (exact question), `1528-1551` (Cancel / Don't save / Save success / Save failure), `1467-1481` (`_on_action_requested` handles `save`, `save_as`, `load`, `quit_menu`, `quit_desktop`, `open_game_menu`), `1360-1378` (`_forward_game_action`: Save writes the named slot, Load/Quit prompt), `1630-1644` (`_save_next_free_slot` / `_save_current_slot`). |
| 3 | Window close: `auto_accept_quit = false` while the district HUD is live; `NOTIFICATION_WM_CLOSE_REQUEST` through the same prompt; default restored on exit; Studio-only builder closes normally; headless guard kept | DONE | `ui/HUDRoot.gd:166-168` (`_enter_tree`), `253-255` (`_notification`), `1582-1590` (`_on_window_close_requested`; hidden HUD quits directly), `643-650` (`_exit_tree`), `1561-1580` (headless guard keeps `Quitting is not available yet` toast and never quits). |
| 4 | Load… list from `SaveService.list_slots()`, newest first, label + district + time, Load and Delete per row, Delete asks first, Load through `confirm_discard`, empty text "No saved games yet."; named rows show their label once (round-1 ISSUE-3) | DONE | `ui/HUDRoot.gd:1438-1456` (list modal), `1592-1605` / `1611-1614` (load/delete row handlers), `ui/menu/save_list_panel.gd:12` (empty text), `195-251` (rows), `253-293` (inline Delete confirm), `312-323` (`_detail_text` returns `""` for named rows; `<district> · <time>` only for autosave), `218` (Detail label hidden for named rows), `326-331` (title fallback `Saved game`, never slot id). `UX1.1.fixed_load_list_1280x720.png` and `UX1.1.fixed_title_load_list_1280x720.png` viewed: each named row shows its label once; Autosave row keeps its detail line. |
| 5 | Save feedback: `Saved to <label>` info notice, `Could not save. Your previous save is unchanged.` error notice, via `EventBus.notice_posted`; Settings > Game Save and bus `save`/`save_as` write named slots (round-1 ISSUE-1, ISSUE-4) | DONE | `ui/HUDRoot.gd:1360-1365` (Settings Save uses `_save_current_slot()` + `_post_save_notice`), `1653-1664` (`_post_save_notice`; severity 0 / 2), `1665-1677` (`_label_for_slot`: `Autosave`, real label, else `your game`; never the slot id), `1403-1408` + `1481-1482` + `1618` (menu/bus/prompt paths). `"Game saved"`, `_pending_game_action`, `_on_save_completed`, the `save_completed` connection are gone. `UX1.1.fixed_settings_save_1280x720.png` viewed: notice `Saved to Harbor — 2026-12-18 18:41`. |
| 6 | Title screen: Continue (newest slot, tooltip = label) + Load… (same list), hidden when `has_any_save()` is false, never disabled; LaunchOptions carries the slot; Main LOAD uses `load_slot()` / `load_from()` fallback; failure toast becomes a notice; scenario brief label only | DONE | `scenes/TitleScreen.gd:110-119` (Continue), `128-139` (Load…), `401-425` (shared `SaveListPanel`), `433-450` (visibility + tooltip, `disabled = false`), `349-368` (brief label only, no tooltip), `456-469` (delete + launch LOAD); `scenes/LaunchOptions.gd:19,26-45,69-75`; `scenes/Main.gd:119-134`. |
| 7 | Windowed "Quitting is not available yet" path removed; headless answer kept | DONE | `ui/HUDRoot.gd:1561-1580`: the toast only fires when `DisplayServer.get_name() == "headless"` or the HUD is out of the tree. |
| 8 | Frozen bus ids `save`, `load`, `quit_menu`, `quit_desktop` handled by the HUD with the prompt; SaveService listener detached while HUD live and reconnected on exit (round-1 ISSUE-2) | DONE | `ui/HUDRoot.gd:1467-1481`, `228-250` (`_detach_save_service_listener` / `_reconnect_save_service_listener` using Callable objects only), `201` (`_ready`), `651` (`_exit_tree`). `tests/test_save.gd` and `tests/test_ux01_seams.gd` stay green; `tests/test_ux11_game_menu.gd:818-859` covers detach/reconnect with the real autoload. CR-078 records the durable core change. |
| 9 | Load-failure text names the next step (round-1 ISSUE-5) | DONE | `ui/HUDRoot.gd:1383` (`Could not load that save. Your district is unchanged. Try another save or start a new game.`), `1625` (the one posting site, severity 2). `UX1.1.fixed_load_failure_1280x720.png` viewed: full sentence visible in the sticky error card. |
| Tests | `tests/test_ux11_game_menu.gd`: 16 tests, **265 assertions**, 0 failures — covers every required bullet plus the five round-1 fixes | DONE | Headless run below; tests drive the real HUD / TitleScreen / Main with a fake SaveService slot surface; no test asserts nothing. |

---

## 2. Lane discipline

Read-only `git status` / `git diff`: UX1.1's files are all inside the write grant.

- Edited: `ui/HUDRoot.gd`, `ui/chrome/modal_host.gd`, `scenes/TitleScreen.gd`, `scenes/LaunchOptions.gd`, `scenes/Main.gd` (`_apply_launch` LOAD branch only, `scenes/Main.gd:119-134`).
- New: `ui/menu/save_list_panel.gd` (+ `.uid`), `tests/test_ux11_game_menu.gd` (+ `.uid`), `agent-runs/usability/wave-1/UX1.1.*`.
- Untouched (in grant, not needed): `ui/HUDRoot.tscn`, `scenes/TitleScreen.tscn`, `tests/test_hv41_release.gd`.
- Not edited by UX1.1: `project.godot`, `core/**`, `data/**`, `systems/**`, `skills/**`.
- `tests/test_hud_binding.gd` is modified in the tree by its owner to the new UX1.1 contract (named-slot save, `Saved to <label>`, bus ids handled by the HUD, named-slot backup/restore); it is outside the UX1.1 grant and is not a UX1.1-authored edit. `docs/CONTRACT-REQUESTS.md` is modified by the integrator only (CR-078 from the UX1.1 report, CR-079 from UX1.5).
- Other uncommitted files belong to the parallel wave-1 tasks: UX1.2 (`systems/interaction/*`, `tests/test_ux12_input.gd`, `tests/test_interaction.gd`), UX1.3 (`ui/chrome/toast_card.gd`, `toast_stack.gd`, new `notice_log.gd`, `tests/test_ux13_notices.gd`, `tests/test_hud_chrome.gd`), UX1.4 (`systems/{terrain,roads,zoning,building_editor,scenarios}/*`, wording tests), UX1.5 (`systems/utilities/*`, `data/UtilityConfig.gd`, `data/BuildingInstance.gd`, new `UtilityStatusMarkers.gd` + shader, `tests/test_utilities.gd`, `tests/test_ux15_utility_status.gd`). No file outside the wave-1 grants is attributable to UX1.1.

---

## 3. Commands run (from `cd /d/projects/Blockscape`)

| Command | Real summary lines | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux11_game_menu` | `test_ux11_game_menu.gd 265 assertions, 0 failures` / `tests: 265 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 665 assertions, 0 failures` / `tests: 665 assertions, 0 failures` / `test.sh: OK` (the owner's update is in the tree; round-1/round-2-fix's 4 old-contract failures are gone) | 0 |
| `bash scripts/test.sh save` | `test_save.gd 170 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hv41_release` | `test_hv41_release.gd 1202 assertions, 0 failures` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 572 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux12_input` | `test_ux12_input.gd 105 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux13_notices` | `test_ux13_notices.gd 253 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` (unfiltered) | **NOT RUN**. The runner has no exclude filter and `test_cp55_invariants.gd` is the ~80-minute fuzz; per-file loop instead (next row). | — |
| All 113 files `tests/test_*.gd` except `test_cp55_invariants.gd`, each via `bash scripts/test.sh <name>` | `TOTAL_FILES=113` / `ALL_EXCEPT_CP55_OK` (every file 0 failures, exit 0) | 0 for all 113 |
| Windowed evidence | Not re-run by this reviewer. The six `UX1.1.fixed_*_1280x720.png` screenshots and the refreshed `UX1.1.title_load_list.png` exist; the fixed screenshots were viewed at 1280x720 (see §1, §6). Report claims `WINDOWED CHECKS=87 FAILURES=0` at 1280x720. | — |

No failures from any task in the current tree. `test_hud_binding.gd` now passes 665/0.

---

## 4. Real bugs / issues

No blocking bug found in the current tree. Checked and not broken:

- Work lost without a prompt: quit_menu / quit_desktop / load from the menu, Settings > Game, Load-list rows, bus ids and window close all go through `confirm_discard` (`ui/HUDRoot.gd:1415-1436,1553-1559,1582-1614`); Save failure keeps the prompt open (`1528-1551`); Studio-only hidden HUD closes normally.
- Cancellable prompt, no prompt when clean: `tests/test_ux11_game_menu.gd:249-340`; ModalHost X / Esc / shade all call `close()`.
- Clock: `open_game_menu` pauses, `closed(GAME_MENU_ID)` and `_exit_tree` restore the previous speed (`ui/HUDRoot.gd:1483-1485,1493-1503,643-647`).
- Input: `HUDRoot`/`ModalHost` are `mouse_filter = IGNORE`; only the visible shade/panel STOP; `InteractionController` returns early while `GameState.play_state == MODAL` (`systems/interaction/InteractionController.gd:75,95,248`). Esc closes only the open modal; the world calls `open_game_menu` only when nothing is armed (`:332-337`).
- Undo is not offered by any UX1.1 notice; colour is never the only signal (all notices/rows carry text).
- No `ui/` → `systems/` import, no frozen-signature change, no float money, no unseeded RNG (architecture 899/0; `git diff` confined to the UX1.1 files).
- No overlapping regions in the 1280x720 screenshots: game menu / prompt / load list are centred within the viewport; title menu and save panel sit side by side. `Modal` width is `min(480, vw-40)` and the scroll list caps at 280 px, so the layout also holds at 1920x1080 and 2560x1440.
- Player-facing strings: `Game menu`, `Resume`, `Save`, `Save as new`, `Load…`, `Settings`, `Quit to menu`, `Quit to desktop`, `Unsaved changes`, `You have unsaved changes. Save before you continue?`, `Save`, `Don't save`, `Cancel`, `Saved to <label>`, `your game` fallback (`Saved to your game`), `Autosave`, `Could not save. Your previous save is unchanged.`, `Could not load that save. Your district is unchanged. Try another save or start a new game.`, `No saved games yet.`, `Load game`, `Load`, `Delete`, `Delete "<label>"? You cannot undo this.`, `Game loaded`, `Continue`, `Choose a saved game to load`, `Saved game`. No code, internal id, "not ready", "registry", "coming in", "Terraform", "Landscape" or cents in the strings this task added or changed. `Quitting is not available yet` only exists on the headless path.
- `No saved game could be loaded.` (`scenes/Main.gd:128`) is the existing wording kept per task item 6; it names the result but no next step (see §6 note).

Non-blocking notes (no player impact, no need to change before commit):

1. `ui/menu/save_list_panel.gd:77-87` — `get_row_detail()` does not return `""` while the **Autosave** row is showing its inline delete-confirm row: `_build_confirm_row` stores only `{"row": row}` (`:286`), so `get_row_detail` falls through to `_detail_text(row)` and returns `<district> · <time>`, although the row shows no Detail label. Named rows correctly return `""`. This helper is a test seam only; the report handoff's "`\"\"` ... showing the inline delete-confirm row" is slightly too broad. One-line fix: return `""` when `_confirm_slot == slot`, or move `_detail_text` only to the non-confirming path.
2. `ui/HUDRoot.gd:1611-1614` and `scenes/TitleScreen.gd:456-465` ignore the `Error` from `delete_slot()`. Failure scenario: a locked/read-only save file makes delete fail; the row stays in the refreshed list with no message. Edge case; a later pass can post an error notice on a non-OK delete.
3. Report figures are slightly stale (see §7): 264 vs 265 assertions; the `test_hud_binding.gd` failure note and Known gap #1 predate the owner's update now in the tree.

---

## 5. PLAN §3 seam check

| Seam | Match | Evidence |
|---|---|---|
| `notice_posted` notice keys `text`, `severity` 0/1/2 only | ✓ | `ui/HUDRoot.gd:1625,1653-1664`, `1604`; `scenes/Main.gd:126-130` |
| SaveService §3.2 names: `AUTOSAVE_SLOT`, `is_dirty`, `list_slots`, `delete_slot`, `next_free_slot`, `has_any_save`, `get_current_slot`, `save_slot`, `load_slot`, `load_from` | ✓ | `ui/HUDRoot.gd:1630-1684`, `scenes/TitleScreen.gd:473-492`, `scenes/Main.gd:123-125` |
| `list_slots()` row keys read: `slot`, `label`, `district`, `modified_unix`, `autosave` | ✓ | `ui/menu/save_list_panel.gd:312-331`, `scenes/TitleScreen.gd:435-446` |
| Save writes `get_current_slot()`, or `next_free_slot()` when empty/autosave; Save as new writes `next_free_slot()` | ✓ | `ui/HUDRoot.gd:1630-1644`; game-menu Save as new calls the helper directly (`1626-1627`, as the fix prompt directs); bus `save_as` also writes `next_free_slot()` (`1480-1481`) |
| Title Continue loads newest `list_slots()` row; tooltip is its label | ✓ | `scenes/TitleScreen.gd:110-119,433-450` |
| `&"open_game_menu"` opens the HUD game menu | ✓ | `ui/HUDRoot.gd:1467-1469` |
| `save`, `load`, `quit_menu`, `quit_desktop` keep meaning and prompt before acting | ✓ | `ui/HUDRoot.gd:1467-1481`, `228-250` (SaveService detached while HUD live, reconnected on `_exit_tree`) |
| Exact strings: question, Save / Don't save / Cancel, seven menu labels, `No saved games yet.`, save/failure notices, Continue / Load… | ✓ | `ui/HUDRoot.gd:1382-1388,1399-1408`, `ui/menu/save_list_panel.gd:12` |
| Frozen signatures unchanged | ✓ | No changes under `core/`/contract; `ModalHost` additions (`closed`, optional `opts`, `open_content`, `recenter`) and `LaunchOptions` optional `slot` arg are additive HUD/scene helpers |

---

## 6. Player-facing strings added/changed (all reviewed)

Clear and plain: `Game menu`, `Resume`, `Save`, `Save as new`, `Load…`, `Settings`, `Quit to menu`,
`Quit to desktop`, `Unsaved changes`, `You have unsaved changes. Save before you continue?`,
`Save`, `Don't save`, `Cancel`, `Saved to <label>`, `Saved to your game` (fallback), `Autosave`,
`Could not save. Your previous save is unchanged.`, `Could not load that save. Your district is
unchanged. Try another save or start a new game.`, `No saved games yet.`, `Load game`, `Load`,
`Delete`, `Delete "<label>"? You cannot undo this.`, `Game loaded`, `Continue`,
`Choose a saved game to load`, `Saved game`, `Saved to Autosave`.

String that names no next step: `No saved game could be loaded.` (`scenes/Main.gd:128`, title-screen
Continue/Load failure notice). This is the existing wording the task told the lane to keep
("Keep the existing failure toast as a notice"), so it is not counted as a UX1.1 failure; a later
wording pass could append a next step.

Removed: `Game saved` (no occurrence in the UX1.1 files).

---

## 7. Report claims versus reality

Verified true: file lists, lane discipline, check.sh 542/0, `test_ux11_game_menu` pass,
architecture 899/0, `save` 170/0, `ux01_seams` 356/0, `hv41_release` 1202/0, `hud_chrome` 572/0,
interface handoffs (`SaveListPanel` API, `ModalHost.closed` / `open_content` / `recenter`,
`HUDRoot.open_game_menu` / `confirm_discard` / `open_load_list` / `get_save_list_panel`,
`LaunchOptions.load_slot` / `take().slot`, `TitleScreen.continue_game` / `toggle_save_list` /
`get_save_list_panel` / `get_save_panel`), the five fixes with their covering tests, the 16 tests,
the windowed screenshot files, and CR-078 in `docs/CONTRACT-REQUESTS.md`.

Stale or slightly inaccurate claims:

1. "16 tests, 264 assertions" — the current test file has 16 tests and **265 assertions** (run above).
2. Command table row `bash scripts/test.sh hud_binding`: "663 assertions, 4 failures ... (expected)" and Known gap #1 ("still pins the old contract in two tests"): no longer true in the current tree. The test owner's update is present (`tests/test_hud_binding.gd` diff: named-slot target, `Saved to <label>`, removed `[&"save"]` bus assertion, named-slot backup/restore) and the file passes **665/0**. The Contract request to update it is now resolved in the tree.
3. `SaveListPanel.get_row_detail()` handoff says it is `""` "when ... showing the inline delete-confirm row" — true for named rows, not for the Autosave confirm row (§4 note 1).
4. "Every gated suite passes (`hud_binding` only on the documented old-contract assertions)" — now every gated suite passes with 0 failures; all 113 non-fuzz files pass.

No false claim about the implemented behaviour or the five fixes was found. The windowed run
(`WINDOWED CHECKS=87 FAILURES=0`) was not re-run by this reviewer; the six fixed 1280x720
screenshots were viewed and match the report. The OS titlebar close X remains a manual check
(the windowed driver invoked the notification on the live HUD); the headless test covers the
notification path and `auto_accept_quit` restore.

---

## 8. Verdict

**OK.** Round-1 ISSUE-1 to ISSUE-5 are all fixed in the current tree with substantive test
coverage (`test_ux11_game_menu.gd` 265 assertions, 0 failures), `check.sh` exits 0,
`architecture` 899/0, `hud_binding` 665/0, and all 113 test files except the ~80-minute
`test_cp55_invariants.gd` fuzz pass. The remaining items are non-blocking: the
`get_row_detail()` confirm-row detail for Autosave, silent delete errors, and the report's stale
test-count / `hud_binding` notes.
