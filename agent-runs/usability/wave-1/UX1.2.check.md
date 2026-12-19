# UX1.2 — Review check (round 2)

Reviewer ran against `D:\projects\Blockscape` on `main`, uncommitted wave-1 tree, commit `76be4de`.
No project file was edited and the git state was not changed. Only this file and
`UX1.2.check.done` were written. Two temporary windowed driver scripts
(`agent-runs/usability/wave-1/UX1.2.check_boot.gd`, `UX1.2.check_driver.gd`) were created for the
windowed run and deleted afterwards; the screenshots were saved in the system temp folder and are
not deliverables.

Sources read: `agent-runs/usability/wave-1/UX1.2.check.prompt.txt`, `UX1.2.fix.done`,
`UX1.2.fix.prompt.txt`, `UX1.2.report.md`, `UX1.2.check.md` (round 1), `UX1.2.done`,
`docs/usability/prompts/UX1.2.prompt.txt`, `docs/usability/PLAN.md`, `docs/usability/README.md`,
`skills/07-hud-pearl-glass.md`, `skills/08-testing-and-verification.md`,
`skills/10-agent-lanes-and-handoffs.md`, `skills/11-tools-and-input.md`; code:
`systems/interaction/InteractionController.gd`, `systems/interaction/RTSCamera3D.gd`,
`systems/interaction/DemolishTool.gd`, `systems/interaction/InteractionRoot.gd`,
`systems/interaction/props/PropField.gd`, `systems/interaction/props/PropHandle.gd`,
`systems/building_editor/BuildingRoot.gd`, `systems/building_editor/BuildingRegistry.gd`,
`systems/roads/RoadRoot.gd`, `systems/roads/RoadService.gd`, `systems/zoning/ParcelRoot.gd`,
`ui/chrome/toast_stack.gd`, `ui/chrome/toast_card.gd`, `ui/chrome/modal_host.gd`,
`ui/HUDRoot.gd`, `scenes/Main.gd`, `scenes/LaunchOptions.gd`, `project.godot`,
`tests/test_ux12_input.gd`, `tests/test_interaction.gd` diff, `tests/test_ux13_notices.gd`.

## 1. Round-1 issues — re-check

| Issue (round 1) | Status | Evidence |
|---|---|---|
| B1 / ISSUE-1 (HIGH): Delete and other keys reached the world behind an open modal | **FIXED** | `InteractionController.gd:92-97` returns at once in `MODAL` before keys and pointers (no `_consume()`); `:247-249` `_handle_shortcut()` returns false in `MODAL`; `RTSCamera3D.gd:90-94` returns at once in `MODAL`. Test `tests/test_ux12_input.gd:416` (`test_modal_blocks_delete_shortcuts_and_camera_keys`, 105-assertion file). Windowed: real Esc opened the Game menu, real Delete behind it left the building in the registry, the menu stayed open, `play_state` stayed MODAL (2) and no notice/card appeared; Esc closed the menu, `play_state` returned to PLAYING (0) and the building survived. |
| B2 / ISSUE-2 (MEDIUM): `controls/pan_speed` did not change drag pan | **FIXED** | `RTSCamera3D.gd:222-225` (`drag_pan`) and `:228-231` (`_drag_pan`) both use `_elevation * DRAG_METRES_PER_PIXEL * pan_speed_scale` (old value exact at 1.0). Test `tests/test_ux12_input.gd:473` (200 % = 2.0× and 50 % = 0.5× for both paths). Windowed live right-drag focus deltas: 100 % = `(-7.999999, 0.0, 0.0)`, 200 % = `(-16.0, 0.0, 0.0)`, ratio **2.0000**. |
| B3 / ISSUE-3 (LOW): drag/marquee demolish could name and focus a refused item | **FIXED** | `DemolishTool.gd:266-277` appends the `{"title","focus"}` candidate only when the owning service held the target before the synchronous emit and lost it after (`_owner_service_for` `:556`, `_target_is_live` `:577`); absent-service fixture fallback kept (`:267-270`). Tests `tests/test_ux12_input.gd:494` (two real lots, last refused: name/focus of the committed lot) and `:543` (three lots, middle refused: `"Removed 2 items."`, focus = average of committed lots only); existing 7-lot test `:303` unchanged and passing. Windowed: real building "Terrace House" + stale `BuildingInstance` "Stale House" drag through the live Bulldoze tool → one card `"Removed Terrace House."` (never "Stale House"), Undo and Show me visible, focus `(20, 0, 20)`. |
| B4 / ISSUE-4 (LOW): Delete on a stale prop posted two warnings | **FIXED** | `InteractionController.gd:400-404` pre-checks a `PropHandle` against `prop_field.has_prop(id)`, posts one refusal `"That prop is already gone. Pick another prop."` (severity 1, no undo) and returns false with no `action_requested`. Test `tests/test_ux12_input.gd:595`. Windowed: exactly one `notice_posted` (exact text, severity 1, no undo key) and **one visible card on screen** (rect 320×40 at canvas (1272, 660), inside the HUD and the 1280×720 window). |
| B5 / ISSUE-5 (LOW): two refusal strings had no next step; road fallback casing | **FIXED** | `InteractionController.gd:399` `"Only buildings, roads, lots and props can be removed. Select one of those, then try again."`; `:415` `"That is already gone. Select another target to remove."`; road fallback `"Road"` in both `InteractionController.gd:720-729` and `DemolishTool.gd:610-617`. Assertions in `tests/test_ux12_input.gd:227`. Windowed: both refusal cards were on screen together with the exact texts (`"Select a building, road, lot or prop to remove it."` and `"Only buildings, roads, lots and props can be removed. Select one of those, then try again."`), severity 1. |

The round-1 blocked windowed checks (stale-prop and refusal cards) now pass: UX1.3's fix in
`ui/chrome/toast_card.gd:191-208` (`is_layout_settled()`, `measured_height()`) and
`ui/chrome/toast_stack.gd:305-405` (`fit()` sums measured heights and never height-evicts an
unsettled wrapped card) keeps the autowrapped cards on screen; `tests/test_ux13_notices.gd:590`
covers it and `bash scripts/test.sh ux13_notices` is 253/0.

## 2. Deliverables and acceptance checks (original task items)

| # | Task item | Status | Evidence |
|---|---|---|---|
| 1 | Right button (F3): press candidate, >6 px = pan, camera pans and stroke/tool stay, click = cancel else deactivate | **DONE** | `InteractionController.gd:27` (`RIGHT_DRAG_THRESHOLD_PX := 6.0`), `:131-150` (`_handle_right_button` press consumes, release after pan does nothing), `:212-233` (`_handle_motion` starts panning past 6 px and calls `_pan_camera`), `:663-667` (`_pan_camera` -> `RTSCamera3D.drag_pan`), `:152-162` (`_right_click` cancel live stroke else deactivate). Test `tests/test_ux12_input.gd:138`, `:166`. Windowed: road tool armed by a real left press; a real right-drag moved the focus `(0,0,0) -> (-7.999999,0,0)` while the road tool stayed active and the stroke stayed armed; first right click cancelled the stroke and kept the tool; second right click put the tool away. |
| 2 | Esc (F7): stroke cancel -> deactivate -> `EventBus.action_requested(&"open_game_menu", null)`; text fields/modals keep Esc | **DONE** | `InteractionController.gd:323-337` (`_escape`: stroke -> `ToolService.cancel()`, active tool -> deactivate, idle -> emit `open_game_menu` with `null`); `:247-249` text-field guard and modal guard; `ui/chrome/modal_host.gd:43-49` consumes `ui_cancel` while open. Test `tests/test_ux12_input.gd:190`, `:416`. Windowed: real Esc opened the Game menu modal (title "Game menu", `play_state` MODAL); Esc closed it and `play_state` returned to PLAYING. |
| 3 | Delete (F10): one press removes through the undoable owner path and posts `{"text": "Removed <title>.", "undo": true, "focus": Vector3}`; refusals in one sentence; same rule for Bulldoze single click; drag/marquee = one undo step and one notice | **DONE** | `InteractionController.gd:390-419` one press, refusal branches `:393, :399, :403, :415`, notice `:417`; `_focus_of` `:430-452`; `DemolishTool.gd:246-283` group path, `:390-407` `CommandStack.begin_group/end_group`, `:409-425` `_on_command_committed`, `:437-454` one notice per gesture. Tests `tests/test_ux12_input.gd:227`, `:303`, `:494`, `:543`, `:595`; `tests/test_interaction.gd:435-503` one-press prop delete. Windowed: one Delete removed the building, card `"Removed Terrace House."` with Undo and Show me, focus `(20, 0, 20)`; real Ctrl+Z restored the building. |
| 4 | Camera settings (F18, PLAN §3.5): listens to `EventBus.setting_changed` for the four `controls/*` keys; applies to `edge_pan_enabled`, `pan_speed_scale`, `zoom_speed_scale` (percent/100), `invert_orbit`; defaults equal old feel; edge pan off over HUD and when unfocused | **DONE** | `RTSCamera3D.gd:24-31` properties, `:45-70` connect/disconnect and mapping with `/100.0` clamped 0.1..10.0, `:143-162` `_poll_pan` uses `pan_speed_scale`, `:222-231` drag pan uses `pan_speed_scale`, `:242-244` `zoom_by` keeps the exact old step at 1.0, `:131` orbit inversion, `:167-196` `_mouse_in_world` checks `_window_focused()` (`:192-195`) and `_hud_owns_pointer()` (`:198-208`). Test `tests/test_ux12_input.gd:346`, `:473`. Windowed: live pan-speed ratio 2.0000 (above). Edge-pan off with restart was verified in the original implementation windowed run (report) and by code/tests here; the fix did not change that path and it was not re-run this round. |
| 5 | Mode-key comment (F4 comment half): 1 Terrain (landscape), 2 Build, 3 Community, 4 Settings; no binding change | **DONE** | `InteractionController.gd:251-256` matches `project.godot` (`mode_landscape` key 1, `mode_build` key 2, `mode_community` key 3, `mode_settings` key 4) and `core/GameState.gd:12` (`MODE_ORDER`); `project.godot` unmodified. |
| 6 | Tests in `tests/test_ux12_input.gd` for the five bullets | **DONE** | **11** `test_*` functions, **105** assertions, 0 failures: `:138` right-drag pan keeps tool; `:166` right-click cancel then deactivate; `:190` Esc idle/active/stroke; `:227` one-press Delete + undo + refusal branches (no selection, unsupported target, already gone); `:303` 7-item drag = one undo entry + one notice; `:346` four settings keys + defaults + 100 % zoom step; `:416` modal blocks Delete/shortcuts/camera keys (fix); `:473` drag pan follows pan speed, both paths (fix); `:494` drag refusal names/focuses committed lot (fix); `:543` refused middle lot averages committed only (fix); `:595` stale prop one warning/no request (fix). Each asserts observable behavior and would fail on the old code. |
| 7 | Windowed check | **DONE (round 2)** | Real 1280×720 window, real `scenes/Main.tscn` + live HUD, isolated `APPDATA`/`LOCALAPPDATA`: **72 checks, 0 failures, exit 0**. Screenshots viewed: stale-prop card, both refusal cards, Game menu modal, Delete notice with Undo/Show me, drag notice for the removed building. Details in §9. |

## 3. Lane discipline

In-grant files changed by UX1.2 (working tree diff): `systems/interaction/InteractionController.gd`,
`systems/interaction/RTSCamera3D.gd`, `systems/interaction/DemolishTool.gd`,
`tests/test_ux12_input.gd` (+ `.uid`), `tests/test_interaction.gd` (the UX1.2 prop Delete test at
`:435-503`), plus the `agent-runs/usability/wave-1/UX1.2.*` deliverables. The fix added no file and
no file outside the grant.

- `systems/interaction/DemolishGestureCommand.gd`, `systems/interaction/SelectTool.gd`,
  `tests/test_hv14_tools.gd`, `project.godot` and `core/` have no diff.
- `tests/test_interaction.gd:989` is a concurrent UX1.4 message-string edit (not UX1.2's; the report
  attributes it to UX1.4 and says it was left untouched). Not counted against UX1.2.
- Other modified/untracked files belong to UX1.1 (game menu, `ui/HUDRoot.gd`, `ui/chrome/modal_host.gd`,
  `scenes/TitleScreen.gd`, `ui/menu/`), UX1.3 (`ui/chrome/toast_card.gd`, `toast_stack.gd`,
  `notice_log.gd`), UX1.4 (`systems/interaction/props/**`, `systems/roads/**`, `systems/zoning/**`,
  `systems/terrain/TerrainTool.gd`, `systems/building_editor/**`, `data/BuildingInstance.gd`,
  `systems/scenarios/ScenarioService.gd`) and UX1.5 (`systems/utilities/**`,
  `data/UtilityConfig.gd`). Architecture test passes (899/0).
- UX1.2's fix edited no other lane's file.

## 4. Commands run (from `cd /d/projects/Blockscape`)

| Command | Exit | Real summary |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh ux12_input` | 0 | `test_ux12_input.gd 105 assertions, 0 failures` / `tests: 105 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh interaction` | 0 | `test_interaction.gd 326 assertions, 0 failures` / `tests: 326 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh hv14_tools` | 0 | `test_hv14_tools.gd 17 assertions, 0 failures` / `tests: 17 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | 0 | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh ux01_seams` | 0 | `test_ux01_seams.gd 356 assertions, 0 failures` / `tests: 356 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh ux13_notices` | 0 | `test_ux13_notices.gd 253 assertions, 0 failures` / `tests: 253 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh ux14_messages` | 0 | `test_ux14_messages.gd 231 assertions, 0 failures` / `tests: 231 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh` (full) | 0 | `tests: 55914 assertions, 0 failures` / `test.sh: OK` (114 test files, every one 0 failures; ~103 min spent in the pre-existing `test_cp55_invariants.gd` fuzz: `541 assertions, 0 failures`) |
| Windowed check via `scripts/godot.sh` (1280×720, real window, real `scenes/Main.tscn` + HUD, isolated `APPDATA`/`LOCALAPPDATA`) | 0 | `WINDOWED CHECKS=72 FAILURES=0` |

## 5. Bugs found

No bug remains in UX1.2's files. All five round-1 findings (B1-B5) are fixed with code, tests and
windowed evidence (§1).

Checked and clean, with the new code included:

- Work lost without a prompt: UX1.2 touches no save/quit path. The modal gate cannot lose work.
- Prompt that cannot be cancelled or fires when clean: UX1.2 adds no prompt.
- Clock left paused after a modal closes: `ModalHost.close()` restores `play_state`; windowed run
  showed `play_state` MODAL behind the menu and PLAYING after Esc. UX1.2 does not touch the clock.
- Input consumed over empty HUD space / world stealing input from a modal: the modal gate in
  `InteractionController._unhandled_input` and `RTSCamera3D._unhandled_input` returns **without**
  `_consume()`, so Esc still reaches `ModalHost`; windowed run confirmed Delete behind the menu is
  inert and Esc closes it.
- Esc / right-click cascades skipping a rung: Esc stroke -> tool -> game menu (`:323-337`);
  right click stroke -> tool away (`:152-162`); both verified in the windowed run.
- Undo offered when `CommandStack` cannot undo: `undo: true` is posted only after a real commit
  (`InteractionController.gd:409-417`, `DemolishTool.gd:409-454`); `ToastCard.refresh_actions()`
  gates the button on `CommandStack.can_undo()` (UX1.3). Refusals carry no `undo` key.
- Notices that never expire or pile up: UX1.3's lifetimes; the two refusal cards and the stale-prop
  card are non-sticky warnings and expired normally in the windowed run.
- Settings that do not round-trip or emit `setting_changed`: UX0.1's `GameSettings`; the camera
  listens to all four `controls/*` keys (`RTSCamera3D.gd:57-70`) and the live pan-speed run showed
  the setting taking effect.
- PLAN §2 strings: no error codes, internal ids, class names, "not ready", "registry", "coming in",
  "Terraform", "Landscape" or cents in any UX1.2 string (§7).
- Colour as the only signal: UX1.2 adds no colour cue; severity uses distinct icons in UX1.3's card.
- Single-child HUD level or repeated label: UX1.2 adds no HUD node.
- Overlapping HUD regions: UX1.2 adds no HUD region; the windowed cards sat at canvas y 600-700
  (window y 480-560), above the bottom panel (window y 564) and inside the window.
- `ui/` importing `systems/`, frozen-signature changes, float money, unseeded RNG: none
  (`ui/**` untouched by UX1.2; architecture 899/0; no money or RNG in UX1.2 code).
- Tests that assert nothing or only re-assert the implementation: every test asserts observable
  state (focus deltas, tool active/armed, notices, registry/parcel membership, undo restore); the
  two ISSUE-3 tests and the stale-prop test use real `ParcelManager`/`PropField` objects.

## 6. Frozen seams vs PLAN.md §3

- §3.1 notice dict: keys `text`, `severity`, `undo`, `focus`, `title`-independent shape with the
  frozen types (`String`, `int`, `bool`, `Vector3`) and `EventBus.notice_posted.emit(...)`. Match.
- §3.4 action id: `&"open_game_menu"`, target `null` (`InteractionController.gd:336`). Match.
- §3.5 camera: `edge_pan_enabled: bool` (export, kept), `pan_speed_scale: float`,
  `zoom_speed_scale: float`, `invert_orbit: bool` (`RTSCamera3D.gd:24-31`); listens to
  `EventBus.setting_changed(key: StringName, value: Variant)` for `controls/edge_pan`,
  `controls/pan_speed`, `controls/zoom_speed`, `controls/invert_orbit` (`:57-70`);
  `frame_position(point: Vector3, radius: float)` unchanged (`:282`). Match.
- skills/11 §4 signatures unchanged: `InteractionController._unhandled_input(event: InputEvent) -> void`,
  `pick(ground_hit: Dictionary) -> Object`, `get_marquee_world_polygon(screen_rect: Rect2) -> PackedVector2Array`;
  `request_demolish_selection() -> bool` unchanged. All new methods are additive private helpers
  (`_owner_service_for`, `_target_is_live`, `_post_refusal`, `_focus_of`, `_is_demolishable`).
- No contract request is needed or claimed. No mismatch found.

## 7. Player-facing strings added or changed (UX1.2 diff)

| String | Where | Verdict |
|---|---|---|
| `"Select a building, road, lot or prop to remove it."` | `InteractionController.gd:393` | Good: says what to do. |
| `"Only buildings, roads, lots and props can be removed. Select one of those, then try again."` | `InteractionController.gd:399` | Fixed: names the cause and the next step. |
| `"That prop is already gone. Pick another prop."` | `InteractionController.gd:403` | Good: cause + next step. |
| `"That is already gone. Select another target to remove."` | `InteractionController.gd:415` | Fixed: names the cause and the next step. |
| `"Removed %s."` / `"Removed %d items."` | `InteractionController.gd:417`; `DemolishTool.gd:440,447` | Good: names the result; card offers Undo. |
| Road fallback title `"Road"` | `InteractionController.gd:720-729`; `DemolishTool.gd:610-617` | Fixed: consistent casing in both delete paths. |

No error codes, internal ids, class names, "not ready", "registry", "coming in", "Terraform",
"Landscape" or cents appear in UX1.2's strings or HUD output.

## 8. Report claims vs reality

True (re-verified this round): `tests/test_ux12_input.gd` has **11** `test_*` functions and **105**
assertions (`grep -c '^func test_'` = 11; gate 105/0); all six gate counts in the fix run
(check.sh 542 scripts; ux12_input 105; interaction 326; hv14_tools 17; architecture 899;
ux01_seams 356); the corrected descriptions of the delete test's refusal branches, the seven-item
drag test (no focus assertion; the two new ISSUE-3 tests assert focus), the `CommandStack` group
handoff (`DemolishTool.gd:390-402`), the new refusal texts, `_owner_service_for`/`_target_is_live`
and the absent-service fallback; `DemolishGestureCommand.gd`, `SelectTool.gd` and
`tests/test_hv14_tools.gd` untouched; `UX1.2.done` is `FAIL` (explained in the report as the
completion-protocol state while the windowed check was blocked; it is a marker, not a code claim);
the round-1 windowed blocker is real and now fixed in UX1.3's `ui/chrome` files, and this round's
independent windowed run confirms the cards show on screen (72/0).

False / overstated: **none found**. The report's round-1 claim that the windowed run was
`WINDOWED CHECKS=56 FAILURES=2` matches the blocking cause that UX1.3 then fixed; the fix run's
own log is not stored, but every field behaviour it claims was independently re-observed in this
round's 72/0 run.

## 9. Windowed check (this round, 1280×720)

Run with `scripts/godot.sh` in a real window (`DisplayServer=Windows`, `window=(1280, 720)`,
Vulkan 1.4.359 Forward+ on AMD RX 9060 XT), `--windowed --resolution 1280x720 -- --no-title`,
isolated `APPDATA`/`LOCALAPPDATA` in a temp folder, real `scenes/Main.tscn` with the live
`HUDRoot`/`ToastStack`/`ModalHost`/`RTSCamera3D`/`InteractionRoot`. `root.size=(1280,720)`; the
canvas (`root.get_visible_rect()` and `HUDRoot`) is `1600×900` (`canvas_items` stretch, 0.8 scale).
The two temporary driver scripts (`UX1.2.check_boot.gd` loader + `UX1.2.check_driver.gd` body)
were deleted after the run; screenshots went to the system temp folder and were opened and
inspected. Result: **WINDOWED CHECKS=72 FAILURES=0, exit 0**. Synthetic pointer/key events went
through the real root viewport (`Viewport.push_input` at canvas→window rects and live key codes).

- **ISSUE-1 modal Delete — PASS.** Real Esc (nothing armed) emitted `open_game_menu` through the
  real input path: `ModalHost` opened `game_menu` ("Game menu": Resume, Save, Save as new, Load…,
  Settings, Quit to menu, Quit to desktop), `play_state == 2 (MODAL)`. Real Delete behind it left
  the live building in `BuildingRegistry`, kept the menu open and `play_state == MODAL`, posted
  no notice (`0`) and put no card on the stack (`0`). Real Esc closed the menu and `play_state`
  returned to `0 (PLAYING)`; the building survived. Screenshot (viewed):
  `UX1.2.check_modal_1280x720.png` — centred Game menu over the district, the selected building's
  inspector card behind it, no notice/card.
- **Delete once + Ctrl+Z — PASS.** Real Delete removed the selected building; one notice
  `{"text": "Removed Terrace House.", "undo": true, "focus": (20, 0, 20)}`; one card on screen
  with visible **Undo** and **Show me**. Real Ctrl+Z restored the building in the registry.
  Screenshot (viewed): `UX1.2.check_delete_notice_1280x720.png` — bottom-right card
  "Removed Terrace House." with Undo and Show me.
- **ISSUE-2 pan speed — PASS.** Live right-drag through the real viewport on the live camera at
  `set_view(Vector3.ZERO, 0.0, 60.0, 100.0)`: `controls/pan_speed = 100` focus delta
  `(-7.999999, 0.0, 0.0)`, `= 200` focus delta `(-16.0, 0.0, 0.0)`, ratio **2.0000**.
- **ISSUE-3 drag notice — PASS.** Live building "Terrace House" at (20, 0, 20) in the real
  `BuildingRegistry` and a stale `BuildingInstance` named "Stale House" (not registered) at
  (120, 0, 20); the live Bulldoze tool's `picker` returned the live building on the first point and
  the stale instance on the second; the real `BuildingRoot` owner removed the live building and
  refused the stale one. One notice: `"Removed Terrace House."` (never "Stale House"), `undo: true`,
  `focus: (20, 0, 20)`; one card on screen with visible **Undo** and **Show me**; `CommandStack.undo()`
  restored the live building. Screenshot (viewed): `UX1.2.check_drag_notice_1280x720.png` —
  bottom-right card "Removed Terrace House." with Undo and Show me (the tool options bar shows the
  hovered stale target's preview text; the notice card names the removed building).
- **ISSUE-4 stale prop — PASS (card now visible).** Bench added to the live `PropField`, selected,
  removed from the field, then real Delete: exactly **one** `notice_posted` with
  `"That prop is already gone. Pick another prop."`, severity 1, no `undo` key; **one card on
  screen** (rect 320×40 at canvas (1272, 660), inside the HUD and inside the 1280×720 window; one
  text line, warning icon, close ×). Screenshot (viewed):
  `UX1.2.check_stale_prop_1280x720.png` — the card is visible at the right edge above the bottom
  panel; the stale Bench inspector card is still shown (selection/inspector ownership outside
  UX1.2, as recorded in the report).
- **ISSUE-5 refusals — PASS (both cards visible).** Real Delete with no selection emitted
  `"Select a building, road, lot or prop to remove it."` (severity 1) and a card of 320×46 at
  canvas (1272, 600); real Delete with a stray non-demolishable selection emitted
  `"Only buildings, roads, lots and props can be removed. Select one of those, then try again."`
  (severity 1) and a card of 320×46 at canvas (1272, 654). Both cards were on screen together
  (`get_messages()` held both exact texts, both visible and inside the HUD). Screenshot (viewed):
  `UX1.2.check_refusals_1280x720.png` — both warning cards at the right edge above the bottom
  panel.
- **Right button (F3) with the road tool — PASS.** Road tool activated (`arm_tool(&"road")`); a
  real left press armed a live road stroke; a real right-drag (40 canvas px) moved the live camera
  focus `(0, 0, 0) -> (-7.999999, 0, 0)` while the road tool stayed active and the stroke stayed
  armed; a real right click with no motion cancelled the stroke and kept the tool active; a second
  right click put the tool away (`get_active_tool() == null`).
- **Not re-run this round:** edge pan off via `settings.cfg` with a restart. It was verified in the
  original implementation windowed run (report) and remains covered by code
  (`RTSCamera3D.gd:143-196`) and `tests/test_ux12_input.gd:346`; the fix did not change that path.

## 10. Verdict

**OK.** All five round-1 issues (B1-B5) are fixed in the current tree, each with a test that fails
on the old code and with windowed evidence. The round-1 windowed blocker (wrapped toast cards
evicted by UX1.3's `ToastStack.fit()`) is fixed in `ui/chrome`; the fresh 1280×720 windowed run
passed with **72 checks, 0 failures, exit 0**, and the screenshots show the stale-prop card, both
refusal cards, the Game menu modal, the Delete notice and the drag notice. All headless gates named
by the task pass (`check.sh` 542 scripts/0 parse failures exit 0; `ux12_input` 105/0; `interaction`
326/0; `hv14_tools` 17/0; `architecture` 899/0; `ux01_seams` 356/0). Seams match PLAN §3; no false
report claims were found. All three wave gates required by the brief pass: `check.sh` exit 0,
`test.sh` exit 0 (`tests: 55914 assertions, 0 failures`), `test.sh architecture` exit 0 (899/0).

## 11. Full suite

`bash scripts/test.sh` exited **0**: `tests: 55914 assertions, 0 failures`, `test.sh: OK`.
The run covered 114 test files and every file printed 0 failures; no failure needs to be attributed
to another task. It spent ~103 min in the pre-existing `test_cp55_invariants.gd` seeded-boundary
fuzz (`test_three_hundred_seeded_boundaries_hold_every_invariant`, `541 assertions, 0 failures`).
UX1.2's files in the same run: `test_ux12_input.gd 105 assertions, 0 failures`;
`test_interaction.gd 326/0`; `test_hv14_tools.gd 17/0`; `test_architecture.gd 899/0`;
`test_ux01_seams.gd 356/0`. Other wave-1 files in the same run: `test_ux11_game_menu.gd 265/0`;
`test_ux13_notices.gd 253/0`; `test_ux14_messages.gd 231/0`; `test_ux15_utility_status.gd 105/0`.
This is the first clean full-suite run on the wave-1 tree after the UX1.2, UX1.3 and UX1.4 fixes
(round 1's full run had 58 failures from mid-edit files in other lanes). The temp driver files
used for the windowed run sat under `agent-runs/usability/wave-1/` only after the full run had
started and were not part of `tests/`; they were deleted before the run ended.
