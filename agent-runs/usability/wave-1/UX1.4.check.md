# UX1.4 — Messages in player words: review (round 2)

Reviewer check of `docs/usability/prompts/UX1.4.prompt.txt` against the current working tree in
`D:\projects\Blockscape` (branch `main`, single worktree `D:/projects/Blockscape 76be4de [main]`).
No project file was edited. Only `UX1.4.check.md` and `UX1.4.check.done` were written; the
temporary windowed driver and screenshots were deleted. No git state was changed.

**Verdict: OK**

Round 1 returned `ISSUES` (three items, recorded in the previous `UX1.4.check.md`). The fix run
(`UX1.4.fix.done`, report section "Check fixes (UX1.4.check.md §4)") addressed all three. The
wrapped-toast blocker from that fix run was fixed outside the UX1.4 grant by the UX1.3 Fix lane
in `ui/chrome/toast_stack.gd` and `ui/chrome/toast_card.gd`, and the windowed check was re-run for
this round.

## 1. Commands run (real summary lines and exit codes)

| Command | Summary lines | Exit |
|---|---|---|
| `cd /d/projects/Blockscape && bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `cd /d/projects/Blockscape && bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `cd /d/projects/Blockscape && bash scripts/test.sh ux14_messages` | `test_ux14_messages.gd 231 assertions, 0 failures` / `tests: 231 assertions, 0 failures` / `test.sh: OK` | 0 |
| `cd /d/projects/Blockscape && bash scripts/test.sh` (started 13:10, finished 15:01) | All 114 test files passed with 0 failures. `test_cp55_invariants.gd 541 assertions, 0 failures` (`cp55 fuzz: 2400 cases in 5697510 ms`); `test_ux14_messages.gd 231 assertions, 0 failures`; `tests: 55914 assertions, 0 failures`; `test.sh: OK` | 0 |
| Windowed check via `scripts/godot.sh` (see §2) | `WINDOWED CHECKS=37 FAILURES=0` | 0 |

`grep -c '^func test_' tests/test_ux14_messages.gd` = **15**, matching the 231-assertion gate
result and the report.

## 2. Round-1 issues and the windowed blocker: verified

| Item | Status | Evidence |
|---|---|---|
| ISSUE-1 — industrial-lot toast did not name what to remove | **FIXED** | `systems/scenarios/ScenarioService.gd:686` now emits `This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules.` on `EventBus.toast.emit(1, ...)`. The diff changes only the string; the `no_industrial` rule, check order, severity and channel are unchanged. Covered by `test_an_industrial_lot_in_a_residential_scenario_names_what_to_remove` (`tests/test_ux14_messages.gd:410-429`): real `quiet_residential_haven` start with a fake `&"parcels"` service holding one industrial parcel; asserts the exact toast text, severity 1 and `_check_player_words`. Passes in the focused run and the full suite. |
| ISSUE-2 — relocate-gone notice had no `focus` | **FIXED** | `systems/building_editor/RelocateBuildingCommand.gd:81-86` now posts `{"text": "That building is no longer there. Pick another building.", "severity": 1, "focus": instance.transform.origin}` with the same early `return false` and no moved branch. Covered by `test_a_building_that_is_already_gone_is_refused_with_its_last_place` (`tests/test_ux14_messages.gd:432-453`): real `RelocateBuildingCommand` committed through `CommandStack` refuses an instance not in the registry; asserts exact text, severity 1, non-zero `Vector3` focus equal to `instance.transform.origin` (20, 0, 20) and registry count 0. Passes in the focused run and the full suite. |
| ISSUE-3 — report stated 12 tests instead of 13 | **FIXED** | `UX1.4.report.md:4` and `:24` now state **15 tests, 231 assertions**, matching `grep -c` = 15 and `test.sh ux14_messages` = 231/0. The report's inventory rows were updated for the industrial-lot text and the relocate-gone `focus instance origin`, and the "Check fixes" section lists all three issues. |
| Fix-run windowed blocker — wrapped cards evicted by `ToastStack.fit()` | **RESOLVED (outside UX1.4 grant) and re-checked** | `ui/chrome/toast_stack.gd` / `ui/chrome/toast_card.gd` (UX1.3 Fix lane, mtime 20:24) now measure wrapped card height before layout and never evict an unsettled card. UX1.4 itself did not touch `ui/**`. |

**Windowed re-run (1280×720, real window):** `scripts/godot.sh` with a real `DisplayServer=Windows`
window (Vulkan 1.4 Forward+, AMD RX 9060 XT), isolated `APPDATA`/`LOCALAPPDATA`, real
`scenes/Main.tscn` + real HUD, `--no-title --scenario=quiet_residential_haven`. The project uses a
1600×900 logical canvas (`canvas_items` stretch), so `window=(1280,720)` and the logical viewport is
`(1600,900)`, scaled to the 1280×720 window. Result: **`WINDOWED CHECKS=37 FAILURES=0`, exit 0**.

- **ISSUE-1 path:** added one industrial parcel to the live `ParcelManager`, called
  `ScenarioService._check_constraints(active_def)`. The toast fired with severity 1 and the exact
  new text; the card stayed in the stack (count 1), was visible and layout-settled, showed the
  exact text, and sat below the MoneyPanel (logical y 38), above the bottom panel (logical y 744)
  and inside the screen. Logical card rect `P:(1272,637) S:(320,63)`; screenshot 1280×720, viewed:
  the card shows the warning icon and the full text, wrapped to 3 lines at the right edge.
- **ISSUE-2 path:** committed a real `RelocateBuildingCommand` for a `BuildingInstance` not in the
  live `BuildingRegistry`. The command refused and `notice_posted` fired with the exact text,
  severity 1 and focus `(20, 0, 20)`. Both wrapped cards stayed in the stack (count 2); the
  relocate card was visible and settled, `has_focus_point()` true, focus equal to `(20, 0, 20)`,
  **Show me** button visible, and it sat below the MoneyPanel, above the bottom panel and inside
  the screen. Logical card rect `P:(1272,622) S:(320,78)`, stack rect `P:(1272,551) S:(320,185)`;
  screenshot 1280×720, viewed: both cards visible, the relocate card wrapped to 2 lines with its
  **Show me** button and the whole stack clear of the top strip and bottom panel.
- All 37 windowed checks passed (window present and 1280×720, canvas 1600×900, HUD/stack/panels
  present, both signal payloads exact, both card texts exact, both cards visible/settled/on screen,
  focus and Show me present, screenshot sizes 1280×720). Temporary driver and screenshots were
  deleted; no file under `agent-runs/usability/wave-1/` was added or replaced.

## 3. Deliverables and acceptance checks (current tree)

| # | Deliverable / check | Status | Evidence |
|---|---|---|---|
| 1 | Inventory every toast and player-facing reason in granted files; before → after tables in report | DONE | Unchanged from round 1; the fix only edits the two message rows already recorded in the report (`ScenarioService.gd` and `RelocateBuildingCommand.gd`), and the report rows match the code. |
| 2 | Rewrite each message to cause + next step; no codes, ids, class names, "registry", "service", "profile library", "not ready" | DONE | ISSUE-1 fixed at `ScenarioService.gd:686`; no banned word, code or identifier in the changed strings; `_check_player_words` passes in the tests. |
| 3 | Specific reason passed through; located failures post `notice_posted` with `focus`; severity 1 player-fixable, 2 real failure | DONE | ISSUE-2 fixed with `focus: instance.transform.origin` at `RelocateBuildingCommand.gd:81-86`; all other notices unchanged from round 1 and still carry focus where a place exists. |
| 4 | One shared "Not enough money: this costs §X and you have §Y." sentence, whole §, never cents | DONE | Unchanged from round 1; tests still cover road/lot/prop money cases including whole-§ rounding (`tests/test_ux14_messages.gd:171-240`). |
| 5 | `ScenarioService` "not in the catalog" toast becomes `push_warning` only | DONE | `ScenarioService.gd:136` unchanged; `test_a_missing_scenario_only_warns_for_developers` passes in the full suite. |
| 6 | No rule, cost or outcome changed | DONE | Fix diff changes only the industrial-lot string, the relocate-gone `focus` key and two tests; no branch, cost, severity or outcome moved. |
| 7 | Tests: at least 8 rewritten paths; text / no code / no banned words / focus | DONE | `tests/test_ux14_messages.gd`: 15 tests, 231 assertions, 0 failures; real tools/commands and state assertions (treasury, registry, parcels, field). New tests cover ISSUE-1 and ISSUE-2. |
| 8 | Run `check.sh`, `test.sh ux14_messages`, `test.sh`, `test.sh architecture` | DONE | All exit 0 (table in §1); the full suite now completes with 0 failures. |
| 9 | Windowed check of ≥5 rewritten failures + screenshots | DONE | Original five screenshots remain; the re-run windowed check in §2 passes at 1280×720 with both fixed notices on screen. |
| 10 | Report under `agent-runs/usability/wave-1/` + `.done` | DONE (historical FAIL markers noted) | Report is accurate and the test-count claim is corrected. `UX1.4.fix.done` and `UX1.4.done` still read `FAIL` from the fix run's blocked windowed step; those are historical markers, not the current tree's state. The two `UX1.4.fixed_*_1280x720.png` files still show the pre-fix no-card state. |

## 4. Lane discipline

- **UX1.4 files (all inside its write grant):** `systems/roads/RoadCommand.gd`, `RoadTool.gd`;
  `systems/zoning/ZoneCommand.gd`, `ParcelTool.gd`, `CommunityTool.gd`, `CommunityCommand.gd`;
  `systems/terrain/TerrainTool.gd`; `systems/building_editor/PlaceBuildingCommand.gd`,
  `RelocateBuildingCommand.gd`, `BuildingStudio.gd` (strings/helpers only), `StudioLotContext.gd`,
  `ApplyLotEditCommand.gd`; `systems/interaction/props/PlacePropCommand.gd`,
  `RemovePropCommand.gd`, `PropTool.gd`; `systems/scenarios/ScenarioService.gd` (toast strings,
  warning and the industrial-lot string); new `tests/test_ux14_messages.gd` (+ `.uid`); existing
  tests edited only for message/notice assertions (`test_zoning.gd`, `test_road_math.gd`,
  `test_interaction.gd`, `test_bc44_boundaries.gd`, `test_cp43_lot_access.gd`,
  `test_bc51_transactions.gd`, `test_bc61_workflows.gd`, `test_bc64_creator_integration.gd`,
  `test_building_math.gd`). The fix-run diff touches only `ScenarioService.gd`,
  `RelocateBuildingCommand.gd`, `tests/test_ux14_messages.gd` and the report/markers under
  `agent-runs/usability/wave-1/`.
- **Outside the grant, attributed to other wave-1 tasks:** UX1.1 (`ui/HUDRoot.gd`,
  `ui/chrome/modal_host.gd`, `ui/menu/**`, `scenes/Main.gd`, `scenes/TitleScreen.gd`,
  `scenes/LaunchOptions.gd`, `tests/test_ux11_game_menu.gd`, `tests/test_hud_binding.gd`); UX1.2
  (`systems/interaction/InteractionController.gd`, `DemolishTool.gd`, `RTSCamera3D.gd`,
  `tests/test_ux12_input.gd`); UX1.3 (`ui/chrome/toast_card.gd`, `ui/chrome/toast_stack.gd`,
  `ui/chrome/notice_log.gd`, `tests/test_hud_chrome.gd`, `tests/test_ux13_notices.gd`); UX1.5
  (`data/BuildingInstance.gd`, `data/UtilityConfig.gd`, `systems/utilities/**`,
  `tests/test_utilities.gd`, `tests/test_ux15_utility_status.gd`); integrator bookkeeping in
  `docs/CONTRACT-REQUESTS.md` (CR-078 from UX1.1, CR-079 from UX1.5). No UX1.4 edit landed in
  `ui/**`, `scenes/**`, `core/**`, `data/**`, `project.godot` or another task's files. No branch or
  worktree was created; git state was not changed.

## 5. Bugs and checklist

No remaining issue in the UX1.4 lane. The previous three issues are fixed and covered by tests.
Checked again on the current tree:

- Work lost / prompts / clock / modal / input / Esc cascades / settings / HUD layout: not changed
  by UX1.4; UX1.4 changes only strings and notice payloads.
- Undo offered when `CommandStack` cannot undo: no UX1.4 notice sets `undo`.
- Notices that never expire or pile up: no `sticky` key added; default lifetimes apply; the
  re-run confirms wrapped cards stay visible and both fit at 1280×720.
- Player-visible strings: the changed industrial-lot text and relocate-gone text name the cause
  and the next step; no error codes, ids, underscore identifiers, "not ready", "registry",
  "service", "profile library", "Terraform", "Landscape", "coming in", or cents. The generic
  "That tool isn't available in this game." for a missing service is the wording the task allows.
- Colour-only signal / single-child HUD level / repeated labels: UX1.4 touches no HUD scene or
  widget.
- `ui/` importing `systems/`: `test_architecture.gd 899 assertions, 0 failures`.
- Float money / unseeded RNG: none added; money is integer cents; the shared sentence shows whole
  § only (rounding tested).
- Tests that assert nothing: `tests/test_ux14_messages.gd` drives real tools/commands and asserts
  exact text, severity, player words, non-zero focus where a place exists, and unchanged
  treasury/registry/parcel state.

## 6. Seams vs PLAN §3

- `EventBus.notice_posted` payloads use only the frozen keys: `text` (String), `severity` (int,
  1 for player-fixable), `focus` (Vector3, added to the relocate-gone notice). The scenario
  constraint stays on `EventBus.toast(1, text)` as the task requires.
- No `undo` or `sticky` key invented; no signal, settings key, action id, SaveService member or
  ServiceLocator key added or renamed; no frozen signature changed. Additive static helpers are
  unchanged from round 1.
- Contract requests: none needed.

## 7. Player-facing strings without a clear next step

- `systems/scenarios/ScenarioService.gd:686` — "This scenario doesn't allow industrial lots.
  Remove the industrial lots to meet the scenario rules." Names the cause and what to remove;
  clear.
- `systems/building_editor/RelocateBuildingCommand.gd:82` — "That building is no longer there.
  Pick another building." Names the cause and next step; carries a world focus so the card offers
  **Show me**; clear.
- No other player-facing string was changed by the fix run.

## 8. Report claims versus reality

- **Verified true:** 15 test functions and 231 assertions; `check.sh`, `ux14_messages`,
  `architecture` and every listed filtered suite pass; the fix-run file list matches the diff;
  no frozen signature change; no contract request; the inventory rows match the code; the
  report's "full suite could not finish" gap is now closed by this round's full run (114 files,
  55914 assertions, 0 failures, exit 0).
- **False claims:** none. The fix report's statement that the fix-run windowed check was blocked
  by the outside-grant UX1.3 `ToastStack.fit()` bug was accurate when written (before the UX1.3
  fix landed at 20:24). It is resolved now: the re-run in §2 passes with both cards visible.
- **Stale artifacts (not false claims, noted for the integrator):** `UX1.4.fix.done` and
  `UX1.4.done` still record `FAIL` from the blocked fix run, and the two
  `UX1.4.fixed_industrial_lots_1280x720.png` / `UX1.4.fixed_relocate_focus_1280x720.png`
  screenshots still show the live HUD with no card.

## 9. Verdict

**OK** — ISSUE-1, ISSUE-2 and ISSUE-3 are fixed and verified in the current tree. Headless gates
pass (`check.sh` exit 0, `architecture` 899/0, `ux14_messages` 231/0, full `test.sh` 55914/0 exit
0), and the re-run 1280×720 windowed check passes (`WINDOWED CHECKS=37 FAILURES=0`, exit 0) with
both fixed notice cards visible on screen. No remaining UX1.4 issue.
