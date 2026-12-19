# UX1.5 — Utility status on buildings: review check (round 2)

Reviewer: read-only review of the uncommitted UX1.5 changes on `main` (D:\projects\Blockscape),
after the UX1.5 fix (see `UX1.5.fix.done` and the "Check fixes" section of `UX1.5.report.md`).
Task: `docs/usability/prompts/UX1.5.prompt.txt`. Report: `agent-runs/usability/wave-1/UX1.5.report.md`.
Contract: `docs/usability/PLAN.md` (§3 frozen, §2 player rules).

**Verdict: OK** (the single blocking issue from round 1 is fixed; the optional test note is fixed;
no new issue found).

---

## 1. Deliverables and acceptance checks

| # | Task requirement | Status | Evidence |
|---|---|---|---|
| 1 | `BuildingInstance.get_inspect_rows()` adds `{"label": "Power"|"Water"|"Sewer", "value": "Not connected", "tone": 2}` per unserved service, duck-typed through `ServiceLocator.get_service(&"utilities")`, no-op when missing | DONE | `data/BuildingInstance.gd:79-127` (service guard at 99-101; rows at 126) |
| 1 | `get_inspect_actions()` adds `{"id": &"connect_utilities", "label": "Connect water and power"}` when any service is missing | DONE | `data/BuildingInstance.gd:130-166` (append at 165) |
| 1 | Parcel lookup matches the building lane; fallback recorded in report | DONE | `data/BuildingInstance.gd:102-113` and `134-163`: stored `parcel_id` if it still resolves to a `ZoneParcel`, else `get_parcels_for_building(id)`, else `parcel_at(origin)`. `UtilityService.resolve_building_parcel_id` (`systems/utilities/UtilityService.gd:445-475`) uses the same order; the origin fallback is recorded in the report. |
| 2 | `UtilityService` handles `&"connect_utilities"` with a `BuildingInstance` target (PLAN §3.4) | DONE | `UtilityService.gd:29, 477-479, 510-614` (connected in `_ready` at 53) |
| 2 | Runs `ConnectUtilityCommand` per missing service to the nearest served network, as one undoable step | DONE | `UtilityService.gd:547-548` (`nearest_served_node`, at `266-283`), `596-604` (`begin_group` + one command per missing service + `end_group`); the group is one undo entry (`core/CommandStack.gd`). |
| 2 | Charges the normal cost, refunds on undo/failure | DONE (accepted as CR-079) | Fee `UtilityConfig.CONNECT_FEE_CENTS = 25_000` (`data/UtilityConfig.gd:127`), accepted in `docs/CONTRACT-REQUESTS.md:302-309`. Charged in `ConnectUtilityCommand.execute()` (`ConnectUtilityCommand.gd:55-62`), refunded in `_refund()` (86-92) on failure and in `undo()` (114-123). Group abort rolls earlier members back. |
| 2 | Success posts "Connected water and power." and offers Undo (PLAN §2) | DONE (round-1 ISSUE 1 fixed) | `UtilityService.gd:608-612`: `{"text": "Connected water and power.", "severity": 0, "undo": true}`. The group is committed at 604 before the notice, so `CommandStack.can_undo()` is true and `ToastCard.refresh_actions()` (`ui/chrome/toast_card.gd:243-250`) shows the Undo button. Screenshot `UX1.5.marker_after.png` shows the notice with the **Undo** button. |
| 2 | Failure names the service and the fix, with `focus` on the building | DONE | `UtilityService.gd:527-531` (no lot), `546-555` (grid full), `564-574` (no main within 120 m), `584-593` (short funds); all `severity 1` + `focus`. In-group commit failure falls back to the command toast (unreachable after the prechecks; non-blocking note, see §4). |
| 3 | World marker: billboard icon above each unserved building, one MultiMesh, hides above 250 m camera elevation | DONE | `systems/utilities/UtilityStatusMarkers.gd` (MultiMesh at 163-175, `refresh_now` at 80-105, elevation hide at 108-125, `HIDE_ELEVATION = 250.0` at 16), shader `systems/utilities/utility_marker.gdshader:10-14`, node `%UtilityStatusMarkers` in `UtilityRoot.tscn:24-26`, wired in `UtilityRoot.gd:25, 34`. `ti-droplet.svg` fallback accepted (no `bolt-off`/`droplet-off` asset exists). |
| 3 | Updates on the utility re-evaluation | DONE | `UtilityStatusMarkers.gd:34-41, 47-68` listens to `service.network_changed`, `building_placed`, `building_removed`, `parcel_changed`; covered by the marker test. |
| 4 | Every player-facing utility message rewritten; `UNPAID_MESSAGE` exact wording | DONE | `UtilityService.gd:28, 651`; strings in `UtilityTool.gd`, `ConnectUtilityCommand.gd`, `PlaceUtilityNodeCommand.gd` rewritten. Grep finds no banned visible string (remaining `registry` hits are local variable names or a comment only). |
| 5 | Do not change who carries demand | DONE | Diff shows only message/cost/visibility changes; `UtilityConfig.demand_for`/`parcel_demand` unchanged. |
| Tests | `tests/test_ux15_utility_status.gd` covers rows/actions, connect + one undo step + charge, failing connect notice + focus, marker set after re-evaluation, missing-service tolerance | DONE | 8 test functions, 105 assertions, 0 failures (round-1 note N1 fixed: `test_connected_building_shows_no_utility_rows_or_action` at 187-213 asserts `rows.size() == 4` and no `Power`/`Water`/`Sewer` labels). The success-notice test (229-289) asserts the exact notice dictionary `{"text", "severity": 0, "undo": true}` and that undo refunds and re-serves; the failure tests assert no `undo` key. |
| Windowed check | Badge before, gone after Connect, back after Undo; notice Undo button | DONE (evidence inspected, not re-run by me) | `UX1.5.marker_before.png`, `UX1.5.marker_after.png`, `UX1.5.marker_after_undo.png` are 1280x720 and show: badge + 3 amber "Not connected" rows + "Connect water and power" at § 250,000; § 249,250, lines, notice "Connected water and power." with **Undo** button, badge and 3 rows gone; § 250,000, badge and 3 rows back, notice closed. Report records `WINDOWED CHECKS=53 FAILURES=0`, exit 0. |

## 2. Lane discipline

UX1.5 changed only files in its write grant:

- `data/BuildingInstance.gd` — only `get_inspect_rows`/`get_inspect_actions` (one diff hunk).
- `data/UtilityConfig.gd`
- `systems/utilities/UtilityService.gd`, `ConnectUtilityCommand.gd`, `PlaceUtilityNodeCommand.gd`, `UtilityTool.gd`, `UtilityRoot.gd`, `UtilityRoot.tscn`, new `UtilityStatusMarkers.gd` (+ `.uid`), new `utility_marker.gdshader` (+ `.uid`)
- `tests/test_utilities.gd` — only assertions on old message strings
- `tests/test_ux15_utility_status.gd` (+ `.uid`), `agent-runs/usability/wave-1/UX1.5.*`

Other modified/untracked files belong to UX1.1 (menu/save), UX1.2 (input), UX1.3 (notices, `ui/chrome/notice_log.gd`), UX1.4 (messages/commands) and the integrator's `docs/CONTRACT-REQUESTS.md` (CR-079). No UX1.5 change was found outside its grant. `data/BuildingInstance.gd` has no `res://systems/` or `res://ui/` reference; `systems/utilities/**` references no `ui/` script. No frozen signature was renamed or removed. No `push_warning("Class._private")` string was added by UX1.5.

## 3. Commands run (from `cd /d/projects/Blockscape`)

| Command | Real result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux15_utility_status` | `test_ux15_utility_status.gd 105 assertions, 0 failures` / `tests: 105 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh utilities` | `test_utilities.gd 326 assertions, 0 failures` / `tests: 326 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux13_notices` | `test_ux13_notices.gd 253 assertions, 0 failures` / `test.sh: OK` (round 1 had 2 failures in `test_stack_layout_stays_clear_at_large_sizes` from UX1.3's in-progress edits; now green after UX1.3's fix) | 0 |
| `bash scripts/test.sh` (full suite, background) | Reached and passed 63 test files with 0 failures (20,083 assertions, `test_architecture.gd` through `test_cp54_hud_polish.gd`, no `FAIL` line). Then entered `test_cp55_invariants.gd`: `cp55 fuzz: 0/300 boundaries, 8632 ms` (~13+ s per boundary, so ~65+ min for that test alone). Stopped there; **no full-suite exit code**. Same finding as round 1 and UX1.4's report. | not finished (stopped) |

## 4. Bugs

No blocking bug found in the current tree.

Round-1 ISSUE 1 (success notice did not offer Undo): **fixed**. `UtilityService.gd:608-612` posts `{"text": "Connected water and power.", "severity": 0, "undo": true}` after the group commit; `ToastCard` reads `notice.get("undo", false)` and shows the Undo button when `CommandStack.can_undo()` (`ui/chrome/toast_card.gd:79-84, 243-250`); pressing it calls `CommandStack.undo()` and the group refunds the fee and removes the lines. Tested (`test_ux15_utility_status.gd:229-289`) and shown in `UX1.5.marker_after.png` / `UX1.5.marker_after_undo.png`.

Checked and not issues:
- Work lost / non-cancellable prompt / clock paused / HUD input: UX1.5 adds no prompt, modal, pause or HUD input consumer.
- Undo offered when CommandStack cannot undo: the notice is posted only after `end_group()` committed a non-empty group; empty cases return before any notice with `undo`.
- Notices that never expire or pile: success is severity 0 non-sticky; failures are severity 1 non-sticky; the HUD caps and merges (UX1.3).
- Settings round-trip / `setting_changed`: untouched.
- Player strings: no codes, ids, class names, "not ready", "registry", "coming in", "Terraform", "Landscape" or cents in visible text; money uses `EconomyManager.format_cents()`.
- Colour as the only signal: rows carry the text "Not connected"; the badge is a droplet glyph, not only colour.
- HUD single-child level / repeated label / overlapping regions: no HUD layout change by UX1.5.
- `ui/` -> `systems/`, frozen signatures, float money, unseeded RNG: none.
- Tests that assert nothing: all 8 tests assert concrete state; the connected-building negative test now also checks row count and labels (round-1 note N1 fixed).

Non-blocking notes (unchanged from round 1, accepted):
- `UtilityService.gd:594-604`: if a member command refuses inside the open group after the prechecks pass, the function returns false with only the command toast (no `notice_posted`/`focus`). Unreachable in practice.
- `UtilityService.gd:538-542`: "Water and power are already connected." has no next step; info no-op, unreachable from the inspector card because the action is hidden once all services are served.
- `data/BuildingInstance.gd:102-113` and `134-163`: lot lookup is duplicated between the two inspect methods (matches `UtilityService.resolve_building_parcel_id`).
- Off-lot shells show three "Not connected" rows and the action; clicking gives the correct "not on a lot ... Place it on a lot first." notice.
- `ConnectUtilityCommand._refund()` uses the transaction reason "Undo utility connection" also on a failed-command refund; only visible in the economy ledger on the unreachable in-group failure path.
- `UtilityService.gd:608-612` posts the frozen "Connected water and power." even when only one service (e.g. sewage) was missing; the prompt mandates that text.

## 5. Seams vs PLAN.md §3

- §3.4 `&"connect_utilities"` (target: `BuildingInstance`) sent by the inspector, handled by `UtilityService`: exact (`UtilityService.gd:29, 477-479`; `ui/inspector/inspector_card.gd` routes action ids with the target).
- §3.6 rows `{"label": "Power"|"Water"|"Sewer", "value": "Not connected", "tone": 2}` — exact (`data/BuildingInstance.gd:126`). Action `{"id": &"connect_utilities", "label": "Connect water and power"}` — exact (`data/BuildingInstance.gd:165`). Status read duck-typed via `ServiceLocator.get_service(&"utilities")` and `get_parcel_status()`.
- §3.1 notice keys used: `text`, `severity`, `undo`, `focus` — all valid; no unknown key.
- Additive symbols in lane U, all listed in the report: `UtilityService.ACTION_CONNECT_UTILITIES`, `connect_building_utilities()`, `nearest_served_node()`, `resolve_building_parcel_id()`, `UtilityConfig.CONNECT_REACH_M`, `CONNECT_FEE_CENTS`, `SERVICE_MAIN_LABELS`, `SERVICE_LINE_LABELS`, `service_main_label()`, `service_line_label()`, `ConnectUtilityCommand.REASON`, `ConnectUtilityCommand._init` optional third parameter `p_cost_cents: int = 0`, `UtilityStatusMarkers` + methods/constants, `%UtilityStatusMarkers` scene node. No frozen name, parameter or return type renamed or removed. The $250-per-service fee is accepted as CR-079 (`docs/CONTRACT-REQUESTS.md:302-309`).

## 6. Player-facing strings added or changed

All say what to do next, use plain words, no codes/ids/class names/"not ready":
- `UtilityService.gd:28` — "Utility bills are unpaid, so outside water and power are cut off. Raise money, then reconnect." (exact frozen wording)
- `UtilityService.gd:529` — "This building is not on a lot, so it can't connect. Place it on a lot first."
- `UtilityService.gd:540` — "Water and power are already connected." (no next step; unreachable no-op, see §4)
- `UtilityService.gd:549-553` — "The water grid is full, so this lot still has no water. Add a water main or tie-in first." (and power/sewer variants)
- `UtilityService.gd:567-571` — "No water main within 120 m. Lay a water line toward this lot first." (and power/sewer variants)
- `UtilityService.gd:586-589` — "Not enough money to connect. This costs § 250 and you have § 240. Raise money, then try again."
- `UtilityService.gd:609` — "Connected water and power." (frozen; now offers Undo)
- `UtilityService.gd:733-735` — "Power is out on 1 lot. Connect it to a working power line." (plural "lots ... them")
- `ConnectUtilityCommand.gd:50, 53, 58-61, 72, 105-108` — reconnect/retry and money/duplicate-line messages in plain words
- `PlaceUtilityNodeCommand.gd:27-40` — cost/refusal messages in plain words
- `UtilityTool.gd:209-277` — district bounds, unavailable, spacing, import pick, connect start/finish messages in plain words

## 7. Report claims vs reality

No false claim found.
- Fix claims match the code: notice dictionary `{"text": "Connected water and power.", "severity": 0, "undo": true}` (`UtilityService.gd:608-612`); connected-building test asserts 4 base rows and no utility labels (`tests/test_ux15_utility_status.gd:187-213`); test file has 105 assertions, 0 failures.
- Reported test counts match this run: check 542 scripts 0 failures (exit 0), ux15 105/0 (exit 0), architecture 899/0 (exit 0), utilities 326/0 (exit 0), ux01_seams 356/0 (exit 0).
- The report's `ux13_notices` 233 assertions / 2 failures was the state during the fix; UX1.3's fix landed after, and `ux13_notices` is now 253 assertions / 0 failures (exit 0).
- The windowed run claim (1280x720, 53 checks, 0 failures) was not re-run by me; the three refreshed screenshots exist, are 1280x720, and show the claimed before/after/undo states including the Undo button.
- The report honestly says the full suite did not finish (cp55 fuzz); my run confirmed the same through 63 files / 20,083 assertions with 0 failures before stopping in `test_cp55_invariants.gd`.
