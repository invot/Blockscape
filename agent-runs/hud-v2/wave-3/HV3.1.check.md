# HV3.1 reviewer check

2026-12-13. Read-only verification on `main`, HEAD `cd6a18a`. No project file changed. Read:
`docs/hud-v2/prompts/HV3.1.prompt.txt`, `agent-runs/hud-v2/wave-3/HV3.1.report.md`,
`docs/hud-v2/PROPOSAL.md` §3 and §8, `CONTROLS.md`, and the code and test below. Logs (untracked):
`agent-runs/hud-v2/audit/checks-hv01-hv31-2026-12-13.log`; full gate in
`agent-runs/hud-v2/final-gate.md`.

## Verdict

**PASS**, with two partial items recorded below (the three missing Lots tools, CR-077, and the
windowed end-to-end run, NOT RUN). The planner renders inside the catalog, the quote is the money
panel's Pending line, the review card groups advisories, the confirm dialog lists groups, and the
suite proves each of the prompt's test items.

## Deliverables

| # | Requirement (task prompt) | Status | Evidence |
|---|---|---|---|
| 1 | While bound, the planner mounts into the catalog with `FlyoutDrawer.set_override`, using `CatalogColumn` | DONE | `ui/HUDRoot.gd:429-467` (`set_override` at `:463`); `ui/chrome/flyout_drawer.gd:192-213`; `ui/community/planner_catalog.gd` builds both columns from `CatalogColumn` in `_init` (`:28-62`) |
| 2 | Steps column: Area, Access, Streets, Lots, Gaps & Alleys, Zones, plus Review; check on done steps; disabled steps show the session's reason; a disabled press sends no intent | DONE | `planner_catalog.gd:64-88` (`set_steps`); `community_planner_hud.gd:956-996` (`OUTLINE_REASON`/`ENTRY_REASON` at `:32-33`, reasons at `:988`, `:994`), `:1071-1079`; the suite checks the seven ids, the check icon, the tooltip text, no intent, the hint |
| 3 | Tools column: Area shapes from `area_shape` (Polygon, Rectangle, Circle), Streets patterns and Draw, collapsed when a step has one tool | DONE | `community_planner_hud.gd:1001-1018` (`set_param` for a shape, `select_pattern` for a pattern, Draw selects); `planner_catalog.gd:90-107` (`set_tools`; the collapse at `:106`); suite: 3 shapes, reason and sent intents, 3 streets rows, one-tool collapse |
| 4 | Item area: the step's thumbnails, cards and sliders, with the counts as the header line | DONE | `planner_catalog.gd:33-66` (counts label above the body host), `:131-136`; `community_planner_hud.gd:822-856` moves the step body in and hides the docked copy; suite asserts `24 lots` in the counts line |
| 5 | The floating step rail, the top-centre quote card and the full-width review sheet go away | DONE | `community_planner_hud.gd:836-853` hides the rail, quote, counts and content panels; `:553-559` returns only visible panels; suite asserts no `StepRailPanel`, `QuotePill` or `StepContentPanel` |
| 6 | The quote goes to `MoneyPanel.set_pending(total, "Plan")` and clears on close or commit | DONE | `ui/HUDRoot.gd:465-487` (nothing at a zero total), `:470-477` (clear on unbind); suite: Pending shows the total, follows a changed quote, clears on close |
| 7 | Review is a card docked right above the status block: total, balance after, blocking issues, advisory groups (label, count, one tick each, Show me), quote breakdown, Commit | DONE | `ui/community/planner_review_card.gd:135-154` (setup), `:120-133` (groups), `_sync_commit()` gates Commit; `community_planner_hud.gd:518-528` (bottom above the status block), `:1056-1068`; suite: right half, above the bar, 2 groups not 3 rows, ticks gate Commit, Show me frames the centre, modal opens from the ticks |
| 8 | The confirm modal lists groups, never one row per advisory, and no internal id reaches the screen | DONE | `community_planner_hud.gd:1098-1126`; `planner_review_card.gd:111-118` (code-shaped labels read as words); suite: 2 checkboxes for 3 advisories; every library preset and every step and the dialog are scanned for ids |
| 9 | Planner undo/redo stay available and every planner keyboard rule in CONTROLS.md still holds | HELD BY LEGACY SUITES | The tool strip stays hidden (`HUDRoot.gd` bind path); `tests/test_cp35_hud_panels.gd:543-570` (Enter/Esc on the planner), `tests/test_cp21_session.gd:241` (`test_escape_cascade_is_gesture_then_step_then_discard`) and `:563` (`test_escape_runs_the_cascade_through_real_scene_tree_events`); `CONTROLS.md:140-147`. The full gate is green; I did not re-run these suites alone |
| 10 | Closing the planner clears the override and restores the catalog for the mode | DONE | `HUDRoot.gd:438-451` (reopen or close the drawer, restore the tool strip), `:470-477`; suite: no override, body home, title back to Community, tool strip returns |
| 11 | Lots tools: Brush, Line, Merge, Split, Freeform | PARTIAL | `systems/community/editing/LotEditModule.gd:19-23` publishes `select`, `brush`, `freeform`; Line, Merge and Split do not exist as tools. Recorded as CR-077, with the right-click Merge/Split fallback. The column is data-driven (`tool_rows()` reads the option), so publishing them needs no HUD change. The report says "brush \| freeform only"; the list also carries `select` |
| 12 | The windowed full flow: New > Circle, entries, generate, Review, Commit; Pending then the new balance | NOT RUN | The report says NOT RUN and gives the exact check for the integrator. Four `HV3.1.planner-*.png` screenshots exist (area, streets, review, confirm) |
| 13 | Remaining work the report names | RECORDED | A toast raised while Review is open sits behind the card; the drawer's X while bound hides the columns but keeps the session. Both are in the report's "Remaining work", not in the prompt's test list |

## Commands

| Command | Result |
|---|---|
| `bash scripts/check.sh` | exit 0 — `check: 519 scripts, 0 parse failures` |
| `bash scripts/test.sh hv31_planner_columns` | exit 0 — `test_hv31_planner_columns.gd 2896 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | exit 0 — `879 assertions, 0 failures` |
| `bash scripts/test.sh contract_requests` | exit 0 — `239 assertions, 0 failures` |

Context: the full gate in `agent-runs/hud-v2/final-gate.md` is green — 104 files, 53,958 assertions,
0 failures.

## Report claims checked

- The report records 2,884 assertions for its own run; the suite has 2,896 today. `c5eb579`
  (Wave 4) added 44 lines to the suite, outside this task. Not a false claim.
- The Wave 3 full run (52,069 assertions) is lower than the current 53,958 because later waves added
  tests. The report's gate section is consistent with `wave3.test.log`.
- "PlanEvaluator is back to its committed state" — true: `git show --stat 19b02ea` does not list it.
- The four screenshots exist; the report's "NOT RUN" for the committed end-to-end flow is honest.
- One loose statement: "LotEditModule publishes `mode` = brush | freeform only" (see row 11).

## Lane

- In grant: `ui/community/**`, `ui/HUDRoot.gd` (planner binding and inset — the diff touches only
  that), `tests/test_hv31_planner_columns.gd`.
- Out of grant, listed in the report: `systems/community/commit/ValidationGates.gd` (+17 lines, an
  additive `GROUPS` label map, no signature change), `ui/flyout/catalog_column.gd` (moved to the
  PROPOSAL §8.3 path), `tests/test_cp21_session.gd` (the report marks it "outside the prompt's
  list"), and `tests/test_hv13_commit_quality.gd` (a preset name that silently tested nothing).
- The report carries all four with a reason, so none is hidden. The first two are outside the letter
  of the grant; a future reader should treat them as recorded deviations, not as granted files.

## Verdict

**PASS.** The catalog is the planner while a session is bound, the quote is Pending, the review card
groups advisories with one tick each and holds Commit, the confirm dialog lists groups, and the suite
proves the prompt's test list (2,896/0) with the engine, architecture and contract gates green (519/0,
879/0, 239/0). On the record: the three missing Lots tools are CR-077, the committed end-to-end run
was not re-run (NOT RUN, as the report says), and the two HUD quirks stay in the report's remaining
work.
