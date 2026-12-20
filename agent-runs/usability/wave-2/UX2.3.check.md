# UX2.3 — Planner review and tips: review round 2

Verdict: **ISSUES**

Both round-one blockers are fixed and verified: the orphan-host tips leak no longer
fails the required tests (pair run, 10-file group and full suite all clean), and the
Review card now shows "Balance after" from the real session shape. Two issues remain:
the fix round edited `ui/HUDRoot.gd`, outside UX2.3's write grant (not granted by the
user), and the real-session Review card still drops the evaluator's advisory groups
after Commit (19 advisories counted in the step panel, only 3 listed as one note on
the card, visible in the fix round's own real-session screenshot).

Method: read-only review of the current tree. No project file was edited and no git
state changed; the only project files written are this file and `UX2.3.check.done`.
Reviewer probes, logs and app-data folders lived in the system temp folder.

## 1. Deliverables and acceptance checks

| # | Requirement | Status | Evidence |
|---|---|---|---|
| 1 | Only blocking issues stop Commit; Commit live at 0 blocking + `can_commit`, no interaction | DONE | `ui/community/planner_review_card.gd:308-315` (`_sync_commit`: `_commit.disabled = _blocking > 0 or not _can_commit`); `ui/community/community_planner_hud.gd:2370-2380` (`_commit_allowed`), `:2735-2743` (`_sync_confirm_gate`); `systems/community/CommunityPlannerSession.gd:373-376` (`can_commit` already excludes blocking) |
| 2 | Advisories are an informational list: grouped label + count, **Show me**, no checkbox | **PARTIAL** | `planner_review_card.gd:126-145` (`groups_for`), `:244-306` (`_rebuild`: note rows + `Show me`, no `CheckBox`); test proves no CheckBox and labels/counts. Real session drops preview advisories: `groups_for` prefers `commit_confirm.advisory_groups` (`CommunityPlannerSession.gd:419`, gates only) over `snapshot["issues"]` (`:2357-2364`, preview + gates). See bug 2 |
| 3 | Per-group ticks, acknowledge-all and confirm-dialog ticks removed | DONE | `community_planner_hud.gd:724-738` (accessors return 0/null); old builders removed; confirm body one sentence (`:2695-2733`); tests in `test_ux23_planner_review.gd`, `test_cp44_hud_review.gd` 147/0 |
| 4 | Confirm dialog is one sentence with total and balance after, plus Commit and Cancel | DONE | `community_planner_hud.gd:2695-2733`; `planner_review_card.gd:148-157` (balance falls back to `commit_confirm.balance_after_cents`, matching `CommunityPlannerSession.gd:416-419`); windowed 1280×720 check: "This commits the plan for § 7,055 and leaves § 92,944." with Commit/Cancel |
| 5 | Session acknowledgements: do not edit systems; UI-side adapter reports everything acknowledged | DONE | No systems file edited. `CommunityPlannerSession.gd:602-616` checks only `quote_revision`; adapter at `planner_review_card.gd:217-230` |
| 6 | Money: whole § everywhere in `ui/community` (total, line items, balance after, Pending) | DONE | `planner_review_card.gd:150,157,304`; `community_planner_hud.gd:1913-1915,1949,2714-2718`; `planner_step_panel.gd:442`; `ui/chrome/money_panel.gd:105,131` (Pending whole); no `format_money(` left in `ui/community` non-dev |
| 7 | Readability: advisories heading and warning text meet 4.5:1 on glass, Tokens colours, not pale gold | DONE | `planner_review_card.gd:19-20,256,265` (`TEXT_900`); `community_planner_hud.gd:2294-2314`; `planner_step_panel.gd:399-400`; `planner_selection_card.gd:197`; contrast test in `test_ux23_planner_review.gd` |
| 8 | First tip follows the outline tool with the exact four sentences | DONE | `planner_tips.gd:31-42`, `:290-307`; real session publishes `step_options[area_shape]` (`params.area_shape`); headless real-session probe: `step_option area_shape=rectangle`, `tip_body=Drag from corner to corner. Hold Ctrl for a square.`; preset hint via `community_planner_hud.gd:308-316` on `planner:preset:*`, cleared by `planner:new:*` and a Shape pick (`:2506-2510`) |
| 9 | Persist dismissal and per-tip completion in `game/tips_seen` as `planner:<tip_id>`; respect `game/show_tips` | DONE | `planner_tips.gd:150-200` (`mark_seen` uses `TIP_ID_PREFIX`), `:264-288` (`_apply_snapshot` marks seen only from a fresh snapshot), `:423-432` (dismiss no longer marks the tip seen); windowed restart: no tips after restart, `reset_tips()` brings the Rectangle tip back |
| 10 | Skip asks the exact question with Hide and Keep; only Hide sets `show_tips` false; focus chain and Esc | DONE | `planner_tips.gd:29`, `:448-480`; `community_planner_hud.gd:431-433` (Esc consumes question), `:1132-1142` (focus order), `:1274-1286` (`_on_tips_confirm_changed`); tests `test_ux23_planner_review.gd:304-420`; windowed Skip/Keep/Esc/Hide passed |
| 11 | Required tests in `tests/test_ux23_planner_review.gd` | DONE | All seven required cases present; 208 assertions, 0 failures alone, in the pair run, in the 10-file group, and in the full suite (`test_ux23_planner_review.gd 208 assertions, 0 failures`) |
| 12 | Round-one bug 1: orphan host tips leak | DONE | `planner_tips.gd:130-141` (`_reset_for_new_tips` renders with `allow_mark_seen=false`), `:115-121` (`shutdown()` disconnects `setting_changed`), `:264-288`; `test_ux23_planner_review.gd:435-462` frees every planner host/tips under the root; pair run 381 assertions, 0 failures; 10-file group 9,476 assertions, 0 failures |
| 13 | Round-one bug 2: "Balance after" with the real session snapshot | DONE | `planner_review_card.gd:151-157`; test `test_balance_after_reads_commit_confirm_like_the_real_session` (`test_ux23_planner_review.gd:223-239`) uses quote without `balance_after_cents` and `commit_confirm` with it; windowed check shows "Balance after § 92,944"; fix-round screenshot `UX2.3.review_card_real_session.png` shows the real session's "Balance after § 78,774" |

## 2. Round-one issues and fix verification

1. **HIGH — orphan planner host re-marking tips: FIXED.** The setting-change reset no
   longer writes `planner:<tip_id>` from a stale snapshot (`planner_tips.gd:130-141`,
   `:264-288`), `shutdown()` detaches `EventBus.setting_changed` (`:115-121`), and
   the test cleanup frees every queued host/tips under the root
   (`test_ux23_planner_review.gd:435-462`). Verified:
   - `test_cp35_hud_panels.gd` then `test_ux23_planner_review.gd` in one headless
     process: `173 assertions, 0 failures` and `208 assertions, 0 failures`
     (381 total), exit 0, no engine error output.
   - Larger 10-file group: `test_cp15_hud` 302, `test_cp35_hud_panels` 173,
     `test_cp44_hud_review` 147, `test_cp54_hud_polish` 394,
     `test_hv31_planner_columns` 2117, `test_ux21_chrome` 655,
     `test_ux22_catalog_settings` 5353, `test_ux23_planner_review` 208,
     `test_ux24_minimap` 48, `test_ux25_unfinished` 79 — 9,476 assertions,
     0 failures, exit 0.
   - Full suite: `test_ux23_planner_review.gd 208 assertions, 0 failures`;
     `test_cp35_hud_panels.gd 173 assertions, 0 failures`.
2. **MEDIUM — "Balance after" with the real snapshot: FIXED.** Verified with the
   real snapshot shape in tests (`quote` has no `balance_after_cents`,
   `commit_confirm` has it), in the windowed probe, and in the fix round's real
   session capture (`Balance after § 78,774`).
3. Round-one minors: dismiss no longer marks seen (verified `planner_tips.gd:423-432`
   and windowed Hide leaves `planner:accept_entry` absent); the Hide/Keep question is
   in the focus chain and Esc keeps the tip (windowed and headless); the no-cents
   test now rejects any fractional `§` figure (`test_ux23_planner_review.gd:176-177`).

## 3. Lane discipline

Inside UX2.3's write grant:
- `ui/community/community_planner_hud.gd`, `planner_review_card.gd`,
  `planner_tips.gd`, `planner_step_panel.gd`, `planner_selection_card.gd`
- `tests/test_ux23_planner_review.gd` (+ `.uid`)
- `tests/test_hv31_planner_columns.gd`, `tests/test_cp44_hud_review.gd`
  (ticks / acknowledge-all / confirm-dialog assertions)
- `tests/test_cp15_hud.gd`, `tests/test_cp35_hud_panels.gd`,
  `tests/test_cp54_hud_polish.gd` — the three test edits are **granted by the user
  this round** (`test_cp15` money expectations, `test_cp35` money expectation,
  `test_cp54` modal button count and tip isolation).
- `agent-runs/usability/wave-2/UX2.3.*`

**Out of grant — needs integrator decision:** `ui/HUDRoot.gd:656-663` was edited in
the fix round (mtime 19:31, same edit session as `planner_tips.gd`). It adds
`PlannerTips.shutdown()` + `ServiceLocator.unregister` before the existing
`queue_free()` in `_exit_tree`. UX2.3's write grant is `ui/community/**` only, and the
user did not grant this edit. The other `ui/HUDRoot.gd` hunks (`_tool_strip.fit_to_width`,
`_on_flyout_setting`, `_on_flyout_action`) belong to UX2.1/UX2.2.

Other uncommitted files in `git status` are wave-2 lanes UX2.1 (chrome, HUDRoot,
tool strip, tests), UX2.2 (flyout/config/settings), UX2.4 (minimap), UX2.5
(overlays/vitals/inspector/building_creator) and the integrator's tests; none were
touched by this review.

## 4. Commands run (from `cd /d/projects/Blockscape`)

| Command | Real summary | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 549 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 903 assertions, 0 failures` / `tests: 903 assertions, 0 failures` | 0 |
| `bash scripts/test.sh ux23_planner_review` | `test_ux23_planner_review.gd 208 assertions, 0 failures` / `tests: 208 assertions, 0 failures` | 0 |
| `test_cp35_hud_panels.gd` then `test_ux23_planner_review.gd` in one headless process (temp runner) | `test_cp35_hud_panels.gd 173 assertions, 0 failures`; `test_ux23_planner_review.gd 208 assertions, 0 failures`; `GROUP tests: 381 assertions, 0 failures` | 0 |
| 10-file group in one headless process: cp15, cp35, cp44, cp54, hv31, ux21, ux22, ux23, ux24, ux25 | `GROUP tests: 9476 assertions, 0 failures` (key lines in §2) | 0 |
| `bash scripts/test.sh` (full suite, run to the end) | `cp55 fuzz: 2400 cases in 3232909 ms`; `test_cp55_invariants.gd 541 assertions, 0 failures`; `test_cp55_repro.gd 204 assertions, 0 failures`; `test_ux23_planner_review.gd 208 assertions, 0 failures`; `tests: 61602 assertions, 1 failures`; `test.sh: FAILED (exit 1)` | 1 |

Full-suite single failure (outside UX2.3):
`FAIL test_ux21_chrome.gd: test_regions_and_clock_hold_at_three_resolutions :: strip centred at (1280.0, 720.0): got 669.0000, want 640.0000 ± 1.0000`
(UX2.1 lane; passes alone and in the 10-file group: 655 assertions, 0 failures —
order-dependent, same failure as round one). Every UX2.3 file had 0 failures in the
full run: cp15 302/0, cp35 173/0, cp44 147/0, cp54 394/0, hv31 2117/0,
ux23 208/0.

## 5. Independent windowed runs

Temp probe in `/tmp`, real `Main.tscn` + real `HUDRoot` + real planner host,
isolated `APPDATA`/`LOCALAPPDATA`, `--path . --resolution <R> -s <temp probe>`.
Project base viewport is 1600×900 with `canvas_items` stretch, so the window size
is physical and the logical layout size is 1600×900 for all three resolutions.

| Window | Results | Observed |
|---|---|---|
| 1280×720 (`full`) | **PASSES=56 FAILURES=0**, exit 0 | Rectangle first tip "Drag from corner to corner. Hold Ctrl for a square."; polygon/circle copies; real-shape Review: 0 CheckBox, 3 groups, "Lots narrower than the zone allows ×2", Show me enabled, Commit live, "§ 7,055", "Balance after § 92,944", no cents; confirm one sentence "This commits the plan for § 7,055 and leaves § 92,944." with Commit/Cancel and no checkboxes; 1 blocking disables Commit and shows "Fix before commit" + reason; Skip question exact copy, Hide/Keep, Keep keeps tip, Hide sets `game/show_tips=false`; fresh `Main` with same app data: no tips; `reset_tips()` brings the Rectangle tip back and clears `tips_seen` |
| 1920×1080 (`layout`) | **PASSES=39 FAILURES=0**, exit 0 | Same tip, Review card, confirm dialog and blocking checks; tips rect within 1600×900 logical viewport; review card fits above the bottom panel; confirm fits |
| 2560×1440 (`layout`) | **PASSES=39 FAILURES=0**, exit 0 | OS reported the window as 2560×1415 (desktop height cap); logical viewport 1600×900; all layout/content checks passed |

Rect facts measured at 1600×900 logical: tips `[P:(12,96) S:(320,76)]`; Review card
`[P:(1290,506) S:(300,228)]`, bottom 734 ≤ 900−156; blocked card
`[P:(1290,469) S:(300,265)]`; skip question `[P:(12,96) S:(320,116)]`. The
implementer's real-session screenshot `UX2.3.review_card_real_session.png` was
viewed: it shows § 21,225, "Balance after § 78,774", Notes with "Lots below the
minimum size ×3" + Show me, whole-§ line items and live Commit — and also shows the
step panel "0 blocking · 19 advisory" against the single ×3 note (bug 2).

## 6. Bugs and remaining gaps

1. **Lane violation (needs integrator): `ui/HUDRoot.gd:656-663` edited outside the
   write grant.** Failure scenario: the wave is integrated as UX2.3-owned without
   UX2.1's acceptance, and a later UX2.1 edit to the same `_exit_tree` hunk conflicts
   with or reverts this one. It is a 6-line detach/unregister before `queue_free()`;
   either grant it to the integrator/UX2.1 or revert it (the functional fix for the
   orphan leak is in `planner_tips.gd`, and the pair test cleanup now frees queued
   planners, so the tree should stay green without it).
2. **MEDIUM — real-session Review card drops the evaluator's advisory groups after
   Commit.** `ui/community/planner_review_card.gd:126-137` (`groups_for`) prefers
   `commit_confirm.advisory_groups` whenever that list is non-empty. The session
   builds that list in `CommunityPlannerSession.gd:391-423` from `prepared.issues`,
   which is `ValidationGates.run` only (`:89-92`), while `snapshot["issues"]`
   (`_issues()`, `:2357-2364`) is preview issues + gate issues, annotated. Failure
   scenario: player presses Commit on a real plan; the step panel reads
   "0 blocking · N advisory" but the card lists only the gate advisories.
   Reproduced on a real headless session (40×40 plan with one entry): snapshot
   20 issues (13 advisory), preview 16 (10 advisory), gates 4 (3 advisory),
   `commit_confirm` would group 3 (count 3); card falls back to snapshot issues only
   when `commit_confirm` is empty (7 groups). Fix round's real screenshot shows the
   same: "0 blocking · 19 advisory" vs one note "Lots below the minimum size ×3".
   Next step (UX2.3 lane): in `PlannerReviewCard.groups_for`, group from
   `snapshot["issues"]` when it carries advisories, using
   `commit_confirm.advisory_groups` only as fallback; add a test with a real-shape
   snapshot where `issues` has more advisories than `commit_confirm.advisory_groups`
   (the current fake derives both from the same list, hiding this).
3. **MINOR — footer Commit ignores blocking issues on its own.**
   `community_planner_hud.gd:2362-2368` (`_sync_footer`) sets the footer button from
   `snapshot.can_commit` only, unlike the card (`:308-315`) and modal gate
   (`:2370-2380`, `:2735-2743`). Real `can_commit()` includes the blocking check
   (`CommunityPlannerSession.gd:373-376`), so no real-session path breaks; a fake or
   future producer with `can_commit=true` + blocking would show a live footer button
   that opens a disabled confirm.
4. **Pre-existing (not introduced by UX2.3) — Review card has no scroll.**
   `planner_review_card.gd` has no `ScrollContainer`; `_layout_review_card`
   (`community_planner_hud.gd:537-545`) clamps the top to `RAIL_TOP` but the height
   is the combined minimum, so many distinct groups at 1280×720 can push the card
   past the bottom edge. Not seen with the 3-group probe.

## 7. Seams (PLAN §3)

No mismatches. UX2.3 consumes the frozen `GameSettings` keys `game/show_tips` and
`game/tips_seen`, `GameSettings.reset_tips()`, `EventBus.setting_changed`, and the
existing `planner:new:*` / `planner:preset:*` action ids. Tip ids are
`planner:draw_area`, `planner:accept_entry`, `planner:pick_pattern`. No new §3 seam
or systems edit; `test_architecture.gd` 903 assertions, 0 failures; no `res://systems/`
reference under `ui/community` or `ui/HUDRoot.gd`; no float money; no unseeded RNG.

## 8. Player-facing strings added or changed

- Review card: `Notes`, `Fix before commit`, `Balance after %s`,
  `Nothing is charged until Commit`, `Show me`, `Frame where this happens`,
  `No place to frame`, `Fix the blocking issues first`,
  `Fix what blocks this plan first`, `Commit` (tooltip `Commit the plan (Enter): one
  charge and one undo entry` pre-exists).
- Confirm dialog: `Commit this community?`,
  `This commits the plan for § X and leaves § Y.`, `Commit`, `Cancel`.
- Tips: the four exact outline sentences, `Skip tips`, `Hide`, `Keep`,
  `Hide all tips? You can turn them back on in Settings > Accessibility.`,
  `Hide every tip. Settings > Accessibility can turn them back on.`,
  `Keep showing the planner tips`, `Hide all tips (asks first)`.
- Step panel / HUD: `Blocking`, `Advisory`, `%d blocking · %d advisory`, whole-§
  quote chips and `Pending −§ … · Plan`.

No code, internal id, "not ready", "registry", "coming in", "Terraform",
"Landscape" or cents appears in these strings. Each says what to do next.
(Pre-existing `planner_selection_card.gd:181` tooltip `Send %s for this selection`
still formats an action id from its input; not changed by UX2.3.)

## 9. Report accuracy

True and verified: both round-one fixes and their code paths; 208 assertions in
`test_ux23_planner_review.gd` alone and in groups; check.sh 549/0; architecture
903/0; cp15 302/0; cp35 173/0; cp44 147/0; cp54 394/0; hv31 2117/0; the pair run
381/0; the real-session screenshot contents and its `quote`/`commit_confirm` shape;
`reset_tips`/restart behaviour; the report is honest that the fix round did not run
the full suite.

Corrections / omissions:
- The report's "Files edited (all in lane H / the granted tests)" list omits
  `ui/HUDRoot.gd`, edited in the fix round (it appears only in the "Check fixes"
  prose). The file is lane H, but outside UX2.3's write grant.
- The original body still says `test_ux23_planner_review.gd` has 193 assertions and
  `test_hv31_planner_columns.gd` 2317; the fix section corrects both (208, 2117).
- The real-session screenshot described in the fix section also shows the advisory
  count mismatch (19 advisory in the step panel vs one ×3 note on the card); the
  report does not mention it (bug 2).
- Full suite (this review): `tests: 61602 assertions, 1 failures`, exit 1; the only
  failure is `test_ux21_chrome.gd` (UX2.1 lane, order-dependent); UX2.3 has 0
  failures.

## 10. Next steps

1. Integrator: accept/grant the `ui/HUDRoot.gd:656-663` hunk (or have UX2.3 revert
   it) and add it to the UX2.3 file list; UX2.3's other files are within grant.
2. UX2.3: fix `PlannerReviewCard.groups_for` so the real-session Review card lists
   every advisory from `snapshot["issues"]` (use `commit_confirm.advisory_groups`
   only as fallback), and add a real-shape test where `issues` holds more advisories
   than `commit_confirm.advisory_groups`.
3. UX2.1/integrator: the full-suite failure in `test_ux21_chrome.gd` (strip centred
   at 1280×720, order-dependent) is outside UX2.3; it passes alone and in the
   10-file group.
4. Optional: give the Review card a bounded scroll for many groups, and make
   `_sync_footer` use `_commit_allowed()` for consistency.

## What I need from you

- A decision on `ui/HUDRoot.gd:656-663`: grant the out-of-grant fix or have UX2.3
  revert it.
- A decision on the real-session advisory list (bug 2): assign the card-side fix to
  UX2.3, or a session-side change to lane P if the confirm groups should be built
  from `_issues()` instead.
