# HV3.1 — the planner inside the columns, the pending quote and the grouped review

Lane H (run by the integrator, local toolchain). Branch `main`, no worktree.

## What changed

- **Planner in the catalog.** While a session is bound, `HUDRoot` hands
  `CommunityPlannerHud.get_catalog_content()` (a new `PlannerCatalog`) to
  `FlyoutDrawer.set_override`, and the planner moves its step body into the catalog's item
  area (`set_catalog_mounted(true, catalog_rect)`).
  - Steps column (`CatalogColumn`): Area, Access, Streets, Lots, Gaps & Alleys, Zones, Review.
    A done step shows the check icon; a disabled step is dimmed with the session's reason as
    its tooltip ("Close the community outline first." / "Pick at least one entry point
    first."). Pressing a disabled step sends no intent and repeats the reason in the hint.
  - Tools column: Area reads the `area_shape` step option (Polygon, Rectangle, Circle) and
    sends `set_param {key: area_shape}`; Lots reads `mode`; Gaps & Alleys reads `tool`;
    Streets lists the snapshot's patterns (`select_pattern`) and Draw. Fewer than two tools:
    the column is not drawn.
  - Item area: the counts line on top (lots, homes, gaps, street, alley, path, area), then
    the step's own controls. While mounted the step title (the column says it), the step
    hint (the hint strip says it), the pattern cards (the tool column is the pattern
    choice; Vary stays), the Issues column (the review card lists them) and the footer
    Commit (the review card has it) are hidden.
- **Gone while mounted:** the floating step rail, the top-centre quote card, the counts row
  and the full-width docked sheet (`get_panels()` now lists only visible panels).
  Standalone (no HUDRoot) the planner keeps its CP-era dock, so the planner's own unit
  suites still hold.
- **Pending money.** `CommunityPlannerHud.quote_changed(total_cents)`; HUDRoot shows it with
  `MoneyPanel.set_pending(total, "Plan")` (nothing while the total is 0) and clears it on
  unbind (close, discard or commit).
- **Review card** (`PlannerReviewCard`), docked right above the status block when the Review
  step is active: total and balance after, blocking issues as sentences, one row per advisory
  group (tick, label ×count, "Show me"), the quote breakdown, Commit. Commit is live only with
  no blocking issue, every group ticked and `can_commit`. "Show me" frames the group's focus
  points (`focus_framed(center, radius)` and `WorldRefs.current.camera.frame_position`).
- **Confirm dialog** lists groups (from `commit_confirm.advisory_groups`, else grouped from
  the advisories), never one row per advisory; it starts from the card's ticks, and a
  changed quote clears them (fresh acknowledgement).
- **No internal names on screen.** `PlanEvaluator` turns the alley carver's refusal codes
  into sentences (`alley_refusal_sentence`); `ValidationGates.GROUPS` gained labels for the
  evaluator's advisories (block depth, entries, street links, alleys, stubs, greenway,
  cul-de-sacs, collectors, existing buildings/roads, paths, zones). The card turns any label
  that is still a snake_case code into words as a last guard.
- **Refusals in words.** The host shows the session's `get_last_refusal()` for any refused
  action (a refused Commit now says which curve is too tight).
- **Close restores the catalog**: unbinding clears the override and reopens (or keeps
  closed) the drawer for the current mode; the tool strip returns.
- Planner undo/redo: the planner's own buttons and Ctrl+Z / Ctrl+Shift+Z stay; Esc still
  falls through to the session cascade (no keyboard rule changed).

Also in this wave: `CatalogColumn` moved to `ui/flyout/catalog_column.gd` (the §8.3 path)
and restyles its rows once they are in the tree (a column built off-tree had the default
button look).

## Files

- New: `ui/community/planner_catalog.gd`, `ui/community/planner_review_card.gd`,
  `tests/test_hv31_planner_columns.gd`, `agent-runs/hud-v2/wave-3/shot_planner.gd`.
- Changed: `ui/community/community_planner_hud.gd`, `ui/community/community_planner_hud_host.gd`,
  `ui/community/planner_step_panel.gd` (`set_hint_visible`), `ui/HUDRoot.gd` (planner binding
  only), `ui/flyout/catalog_column.gd` (moved + restyle), `systems/community/commit/ValidationGates.gd`
  (GROUPS), `systems/community/pipeline/PlanEvaluator.gd` (alley refusal sentence).
- Legacy tests updated (assertion → why):
  - `test_cp44_hud_review.gd`: "Acknowledge all 3 advisories" → "… 3 groups" (the dialog
    acknowledges groups).
  - `test_cp21_session.gd` (outside the prompt's list; integrator): "the district drawer is
    hidden while the planner is open" → the drawer stays open with the planner as its
    override (this task's deliberate change).
  - `test_hv13_commit_quality.gd`: the preset loop named `grid`, which is not a library id
    and silently tested nothing; it now uses `alley_grid` and fails if a preset builds no plan.

## Tests

- `bash scripts/test.sh hv31_planner_columns`: 2884 assertions, 0 failures. Covers binding
  sets/clears the override, steps with checks and reasons, Area tools → `area_shape`,
  Streets patterns + Draw and the one-tool collapse, Pending follows the quote and clears on
  close, the card groups (2 groups from 3 advisories), one tick per group enables Commit,
  "Show me" frames the focus centre, a blocking issue keeps Commit off, no internal id and
  no code-shaped group label for every library preset (garden_suburb, alley_grid, courts,
  town_centre, row_streets) across all steps and the confirm dialog, and layout at
  1280x720, 1920x1080 and 2560x1440.
- Planner/HUD suites rerun green: cp01, cp15, cp21, cp35, cp44, cp54, cp61, hud, hud_chrome,
  hud_binding, hv11, hv13, cp55_invariants.
- Full gate: see `wave3.check.log`, `wave3.arch.log`, `wave3.test.log` (results appended
  below by the integrator).

## Visual evidence (windowed, 1600x900, real session)

- `HV3.1.planner-area.png`: P in Community; the catalog shows the steps, the three outline
  tools and the counts; the hint strip sits on the catalog's top edge; no rail, no quote card.
- `HV3.1.planner-streets.png`: the alley_grid preset loaded; Streets with its pattern tools.
- `HV3.1.planner-review.png`: Review card on the right — § 27,730.29, the blocking sentence,
  four groups with counts and Show me, the quote lines; Money panel "Pending −§ 27,730 · Plan".
- `HV3.1.planner-confirm.png`: ticks + Commit on a plan with two blocking curves; the session
  refuses and the hint now states the reason.
- NOT RUN: a committed end-to-end flow (circle, entries, generate, commit, new balance). The
  probe cannot draw and the preset plans carry blocking curve issues. Check for the
  integrator: in a window, Community > Plan > New > Circle, drag a circle, accept an entry,
  pick Grid, open Review, tick the groups, Commit; the Money panel shows Pending while
  planning and the lower balance after.

## Interface handoffs (new names)

- `CommunityPlannerHud`: `signal quote_changed(total_cents: int)`,
  `signal focus_framed(center: Vector2, radius: float)`, `get_catalog_content() -> Control`,
  `get_catalog() -> PlannerCatalog`, `get_review_card() -> PlannerReviewCard`,
  `set_catalog_mounted(value: bool, rect: Rect2 = Rect2())`, `is_catalog_mounted() -> bool`,
  `set_catalog_rect(rect: Rect2)`, `get_catalog_rect() -> Rect2`, `get_quote_total_cents() -> int`,
  `frame_focus(points: Array)`, `get_planner_texts() -> Array[String]`, `step_rows() -> Array`,
  `tool_rows() -> Array`, `active_tool() -> StringName`.
- `PlannerCatalog`: `step_pressed(id)`, `tool_pressed(id)`, `set_steps(rows, active)`,
  `set_tools(rows, selected)`, `set_counts_text`, `get_counts_text`, `get_step_column`,
  `get_tool_column`, `is_tool_column_visible`, `get_body_host`.
- `PlannerReviewCard`: `commit_pressed()`, `show_me(points: Array)`, `setup(snapshot)`,
  `static group_issues(issues)`, `static groups_for(snapshot)`, `static readable_label(text)`,
  `get_group_count`, `get_group_check(i)`, `get_show_me_button(i)`, `get_commit_button`,
  `get_blocking_count`, `get_acknowledged_groups`, `is_group_acknowledged`,
  `set_group_acknowledged`, `clear_acknowledgements`, `get_texts`.
- `CommunityPlannerHud.alley_refusal_sentence(code: StringName) -> String` (moved from PlanEvaluator at the gate; see below).

## Proposed contract requests

- **Lots tools (Line, Merge, Split).** PROPOSAL §3 lists Brush, Line, Merge, Split, Freeform;
  `LotEditModule` publishes `mode` = brush | freeform only, and merge/split are context
  actions on a selection. The tool column is data-driven, so publishing more `mode` values
  shows them with no HUD edit. Callers: `CommunityPlannerHud.tool_rows()`. Fallback: today's
  two modes. Blocker: none.
- **Step reasons in the snapshot.** The HUD restates the step-gate sentences; a
  `steps[i].reason` key would make the session the single source. Fallback: the HUD text.

## Remaining work

- The toast stack and the review card share the right edge above the status block; a toast
  raised while Review is open sits behind the card (seen in `HV3.1.planner-confirm.png`).
  Needs HUDRoot to lift or shift the toast stack while the card is visible.
- Closing the drawer with its X (or clicking the active mode) while planning hides the
  planner's columns; the planner stays bound. A follow-up could make `close()` keep an
  override open.

## Gate results (integrator, 2026-12-12)

First full run: check 0, architecture 0, test.sh 1. Two failures, both from this prompt's
PlanEvaluator change, which put a sentence in the `alley_refused` issue's `reason`:
- `test_cp53_perf`: the mixed_400 golden hash changed (the reason feeds the hash).
- `test_cp55_repro`: scenario 2 pins the reason to the shipped carver refusal codes.

Fix: PlanEvaluator is back to its committed state (the reason stays the code). The sentence
moved to the HUD: `CommunityPlannerHud.ALLEY_REFUSAL_TEXT` and
`CommunityPlannerHud.alley_refusal_sentence(code)`, applied by `issue_sentence()` when
`code == alley_refused`. hv31, cp55_repro, cp53_perf, hv13 and cp44 reran green.

Second full run: `bash scripts/check.sh` exit 0; `bash scripts/test.sh architecture` exit 0;
`bash scripts/test.sh` exit 0, 52,069 assertions, 0 failures. Logs:
`agent-runs/hud-v2/wave-3/wave3.{check,arch,test}.log`.
