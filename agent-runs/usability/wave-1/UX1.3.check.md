# UX1.3 — Reviewer check, round 2: Notices (dismiss, Undo, Show me, history)

**Verdict: OK**

Judged the current tree after both UX1.3 fix rounds (stack cap / NoticeLog shrink / warning icon /
Undo walker, and the wrapped-card layout fix). Checked against
`docs/usability/prompts/UX1.3.prompt.txt`, `agent-runs/usability/wave-1/UX1.3.fix.done`,
`agent-runs/usability/wave-1/UX1.3.report.md`, `docs/usability/PLAN.md` (§2, §3),
`skills/07-hud-pearl-glass.md`, `skills/11-tools-and-input.md`,
`skills/10-agent-lanes-and-handoffs.md`, `skills/08-testing-and-verification.md` and
`skills/01-architecture-contracts.md`. No project file was edited. Branch `main`, single worktree
`D:/projects/Blockscape`.

## 1. Deliverables and acceptance checks

| # | Requirement | Status | Evidence |
|---|---|---|---|
| 1 | One card for both sources: `EventBus.toast(severity, message)` becomes `{"text": message, "severity": severity}`; `EventBus.notice_posted(notice)` used as given | DONE | `ui/chrome/toast_stack.gd:63-68` (`_on_toast`, `_on_notice_posted`), `94-137` (`push_notice`); `ui/chrome/toast_card.gd:87-101` (`setup_notice`) |
| 2a | Lifetimes: info 5 s, warning 8 s, error sticky; `notice["sticky"]` overrides | DONE | `ui/chrome/toast_card.gd:19-24, 87-101`; `ui/chrome/toast_stack.gd:151-159` |
| 2b | Hover pauses timer; leaving resumes remaining time | DONE | `ui/chrome/toast_card.gd:117-135`; tested in `tests/test_ux13_notices.gd` hover test |
| 2c | At most 3 cards; 4th pushes out oldest non-sticky card | DONE | `ui/chrome/toast_stack.gd:107-121`; tested |
| 2d | Identical text within 1 s merges with ×N count | DONE | `ui/chrome/toast_stack.gd:99-106`; `ui/chrome/toast_card.gd:107-112` |
| 3 | Close × on every card; Undo when `notice.undo` and `CommandStack.can_undo()`, calls `CommandStack.undo()` and closes card; Show me for `Vector3` focus calls `frame_position(focus, 30.0)` duck-typed; pearl-glass buttons; 28 px min hit | DONE | `ui/chrome/toast_card.gd:21-31, 228-234, 304-326`; `ui/chrome/toast_stack.gd:69-71, 213-218, 256-273` |
| 4 | History: list button at stack foot (hidden until first notice); panel with last 30, newest first, local time, severity icon; Show me from history; no Undo; panel inside `ToastStack` subtree, same right edge; no `HUDRoot` edit | DONE | `ui/chrome/notice_log.gd:47-65, 161-182, 250-347`; `ui/chrome/toast_stack.gd:122-124, 276-303` |
| 5 | Cards/panel stop only their own rects; stack docked above bottom panel, never covers review card; **fixed:** fitted between top strip (ViewPanel / ToolStrip / MoneyPanel + `TOAST_GAP`) and bottom anchor, never above y = 0 | DONE | `ui/chrome/toast_stack.gd:305-378` (`fit`, `_column_height`, `_fixed_height`), `380-399` (measured heights, unsettled deferral), `417-462` (`_max_content_height`, `_top_reserve`), `481-499` (`_review_card_clearance`); `ui/chrome/notice_log.gd:108-125` (`set_max_height`, `min_height`); `ui/HUDRoot.gd:179, 780-793` (stack `resized` re-docks, no UX1.3 edit) |
| **ISSUE-1 (prev.)** | Stack overlap/clipping at 1280×720 | FIXED | `ui/chrome/toast_stack.gd:305-462`; tests `tests/test_ux13_notices.gd:479-588` (1280×720 30-entry and 6-entry cases with real `HUDRoot.layout_for_size`) and `542-587` (1920×1080 / 2560×1440 with visible `PlannerReviewCard`); screenshot `UX1.3.fixed_1280x720_history.png` |
| **ISSUE-2 (prev.)** | Info and warning share an icon | FIXED | `ui/chrome/toast_card.gd:27` `TONE_ICONS := [&"ti-info-circle", &"ti-traffic-cone", &"ti-x"]`; real file `assets/icons/tabler/ti-traffic-cone.svg` exists; card at `-370` and history row at `ui/chrome/notice_log.gd:283-286` both read `TONE_ICONS`; test `tests/test_ux13_notices.gd:370-420`; screenshot `UX1.3.fixed_warning_icon.png` shows distinct circle vs cone on cards and history rows |
| **ISSUE-3 (prev.)** | "History has no Undo" test only re-asserted a constant | FIXED | `ui/chrome/notice_log.gd:161-182` walks `_rows` and descendants for a Button whose text/name/tooltip offers Undo, returns false safely when unbuilt; test `tests/test_ux13_notices.gd:428-473` walks all rendered buttons, checks false, then positive controls by text and by name, plus unbuilt panel |
| **Wrapped-card regression (fix 2)** | Wrapped multi-line notices must not be evicted before layout | FIXED | `ui/chrome/toast_card.gd:187-210` (`is_layout_settled`, `measured_height`), `381-431` (`_layout_label`, `_measure_height`); `ui/chrome/toast_stack.gd:380-399` (`_column_height` uses measured height; eviction skips unsettled cards and defers `fit()`); test `tests/test_ux13_notices.gd:590-647`; windowed screenshots at 1280×720 and 1600×900 |
| Tests | Required tests in `tests/test_ux13_notices.gd` (both sources, lifetimes/sticky, hover hook, 4th card, duplicate merge, Undo with real dummy command + hidden when `can_undo()` false, Show me on fake camera, history 30 newest first) plus fix tests | DONE | 16 test functions (`tests/test_ux13_notices.gd:37-647`); `253 assertions, 0 failures`, exit 0 |
| Windowed check | Report claims 60 checks / 0 failures at 1280×720 and 1600×900 (fix 2) and 73 checks / 0 failures (fix 1) | SCREENSHOTS REVIEWED; driver deleted, count not re-run | Viewed `UX1.3.wrapped_notice_1280x720.png` (1280×720), `UX1.3.wrapped_notice_1600x900.png` (1600×900), `UX1.3.fixed_1280x720_history.png` (1280×720), `UX1.3.fixed_warning_icon.png` (1280×720). All match the report: wrapped 3-line + 2-line cards visible and inside the window; history full stack below MoneyPanel with title visible, scrollbar present and 3 action-row cards; warning cone glyph distinct from info circle on cards and history rows. Earlier `UX1.3.stack.png` / `.error.png` / `.history.png` are 1600×900 |

## 2. Lane discipline (git status / git diff, read-only)

UX1.3 changes are inside its write grant:
- `ui/chrome/toast_card.gd` (M)
- `ui/chrome/toast_stack.gd` (M)
- `ui/chrome/notice_log.gd` + `.uid` (new)
- `tests/test_ux13_notices.gd` + `.uid` (new)
- `tests/test_hud_chrome.gd` (M) — diff is confined to `test_toasts_cap_at_three_and_expire`
  (`tests/test_hud_chrome.gd:385-415`). It covers the old 4 s lifetime assertions and also updates
  the `get_tone_icon()` warning assertion to `&"ti-traffic-cone"` inside the same function, which
  is required for the ISSUE-2 icon change. No other test function touched.
- Reports/screenshots under `agent-runs/usability/wave-1/` (allowed report paths).

Other modified/untracked files map to parallel wave-1 tasks or the user: `ui/HUDRoot.gd`,
`ui/chrome/modal_host.gd`, `ui/menu/**`, `scenes/TitleScreen.gd`, `scenes/LaunchOptions.gd`,
`scenes/Main.gd`, `tests/test_ux11_*` (UX1.1); `systems/interaction/**`,
`tests/test_interaction.gd`, `tests/test_ux12_input.gd` (UX1.2);
`systems/building_editor/**`, `systems/roads/**`, `systems/zoning/**`, `systems/terrain/**`,
`systems/interaction/props/**`, `systems/scenarios/**`, `tests/test_ux14_messages.gd` and message
tests (UX1.4); `systems/utilities/**`, `data/UtilityConfig.gd`, `data/BuildingInstance.gd`,
`tests/test_utilities.gd`, `tests/test_ux15_utility_status.gd` (UX1.5); `docs/CONTRACT-REQUESTS.md`
and `tests/test_hud_binding.gd` (other wave-1 lanes / integrator). No file outside the grant is
attributable to UX1.3 beyond the same test function noted above.

## 3. Commands run and real results

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux13_notices` | `test_ux13_notices.gd 253 assertions, 0 failures` / `tests: 253 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 572 assertions, 0 failures` / `tests: 572 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 665 assertions, 0 failures` / `tests: 665 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `tests: 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hv11_regions` | `test_hv11_regions.gd 146 assertions, 0 failures` / `tests: 146 assertions, 0 failures` / `test.sh: OK` | 0 |
| Full `bash scripts/test.sh` | **NOT COMPLETED.** Started in the background and stopped after ~5 minutes: 62 test files had completed with 0 failures (through `test_cp53_perf.gd`) and the log had 0 `FAIL` lines; the slow CP6 suites were still running. The full suite takes ~80 minutes here because of `tests/test_cp55_invariants.gd` (see previous check §3). The report's `55597 assertions` row is explicitly marked as the implementation run only, not re-run by the fixes and not independently confirmed. | n/a |

## 4. Bugs found in the current tree

No open bugs found in the UX1.3 lane.

- The previous overlap bug is fixed: `fit()` computes `max_content` from the live bottom anchor
  (`global_position.y + size.y`, kept by `HUDRoot._place_toasts` via the stack's `resized` signal,
  `ui/HUDRoot.gd:179, 780-793`) minus the review-card clearance minus the lowest overlapping visible
  top-strip panel edge plus `TOAST_GAP`; it shrinks `NoticeLog` via `set_max_height()` first (the
  `ScrollContainer` stays, minimum one row) and only then drops settled non-sticky cards. Verified by
  the two real-`HUDRoot` tests at 1280×720, 1920×1080 and 2560×1440 and the 1280×720 screenshot.
- Wrapped cards: `measured_height()` uses the height measured for the capped width until layout;
  `_column_height()` sums it; the eviction loop only drops settled non-sticky cards and defers
  `fit()` when unsettled cards remain (`ui/chrome/toast_stack.gd:380-399`). Verified by the
  1280×720 test and the 1280×720 / 1600×900 screenshots.
- No work-loss, modal-clock, Esc/right-click, settings or input-stealing paths exist in this lane.
  `ToastStack` is `MOUSE_FILTER_IGNORE`; cards (`ui/chrome/toast_card.gd:66`) and the open panel
  (`ui/chrome/notice_log.gd:39`) stop only their own rects.
- Undo visibility re-checks `CommandStack.can_undo()` on every `EventBus.stack_changed`
  (`ui/chrome/toast_stack.gd:73-77`, `ui/chrome/toast_card.gd:228-234`); the Undo press calls
  `CommandStack.undo()` then closes the card (`ui/chrome/toast_stack.gd:213-218`). Tested.
- Sticky errors never auto-expire; info 5 s / warning 8 s; cap 3 cards; history 30 entries.
- Colour is not the only severity signal: three distinct glyph names and textures
  (`ti-info-circle`, `ti-traffic-cone`, `ti-x`), verified on rendered cards and history rows.
- No single-child HUD level or label repeated from a parent. `NoticeLog` title "Recent notices"
  does not repeat row text; no label repeats its parent.
- Observation (not a defect): `ToastStack._process` calls `advance_time()` which calls `fit()` every
  frame; while the history is open at 1280×720 `fit()` resets and re-applies the max height each
  call. It is small and has no visible effect in the screenshots.
- Observation (not a defect): with three sticky cards visible, a fourth notice enters history only
  and `push_notice()` returns null (documented, tested).

## 5. Seams vs PLAN.md §3

- `EventBus.notice_posted(notice: Dictionary)` consumed with keys `text`, `severity`, `undo`,
  `focus`, `sticky`; defaults match §3.1 (severity 0; sticky defaults true only for severity 2;
  undo false; focus only when `Vector3`) — `ui/chrome/toast_card.gd:87-101`.
- `EventBus.toast(severity, message)` still works and renders as `{"text": message,
  "severity": severity}` — `ui/chrome/toast_stack.gd:63-65`.
- Undo uses `CommandStack.can_undo()` / `CommandStack.undo()` and refreshes on
  `EventBus.stack_changed(can_undo, can_redo)` — no signature mismatch.
- Show me calls `frame_position(point, radius)` with `(focus, 30.0)` duck-typed through
  `get_viewport().get_camera_3d()` + `has_method` (`ui/chrome/toast_stack.gd:256-273`); the extra
  `WorldRefs.current.camera` fallback is read-only for the SubViewport world.
- No frozen signature changed, no contract request needed. `ui/` files contain no `res://systems/`
  reference (grep returns none; architecture test passes). No float money, no RNG, typed GDScript.

## 6. Player-facing strings added or changed

Buttons/tooltips: "Undo" ("Undo the last change"), "Show me" ("Frame where this happened"), close ×
("Dismiss"), history button ("Notice history"). History panel: "Recent notices", "No notices yet",
row time `HH:MM`, count `×N`. None shows an error code, internal id, class name, "not ready",
"Terraform"/"Landscape", or cents. The labels name their controls; no new message text is missing a
next step.

## 7. Report claims vs reality

- File list, grant, interface names/signatures, test counts (16 tests, 253 assertions) and all
  focused gate numbers (`check.sh`, `ux13_notices`, `architecture`, `hud_chrome`, `hud_binding`,
  `ux01_seams`, `hv11_regions`) match what I re-ran.
- The report matches the code for the three previous issues and the wrapped-card fix, including the
  `has_undo_buttons()` walker and positive controls, `TONE_ICONS[1] = &"ti-traffic-cone"` with an
  existing icon file, and `ToastStack.fit()` reading live top-strip rects, not hardcoded sizes.
- Windowed claims (60 checks / 0 failures at 1280×720 and 1600×900; 73 checks / 0 failures in the
  fix run) could not be re-run because the drivers were deleted as required; the saved screenshots
  exist at the stated sizes and show the claimed behaviour.
- The full-suite `55597 assertions, 0 failures` row is honestly marked as the implementation-run
  result, not re-run and not independently confirmed. No false claim found.

## 8. Verdict

**OK.** All three previous issues and the wrapped-card regression are fixed in the current tree.
All headless gates pass (check.sh 0; ux13_notices 253/0; architecture 899/0; hud_chrome 572/0;
hud_binding 665/0; ux01_seams 356/0; hv11_regions 146/0). The 1280×720 / 1600×900 windowed
screenshots match the claims and show the wrapped cards, the capped history panel clear of the
MoneyPanel and bottom panel, and the distinct warning glyph. Lane discipline and PLAN §3 seams
hold. The only incomplete item is the full `scripts/test.sh` run (~80 minutes); the first 62 files
had 0 failures before I stopped it.
