# UX1.3 — Notices: dismiss, Undo, Show me, history (lane H · toasts)

Closes **F9**. One notice card now renders both `EventBus.toast` and `EventBus.notice_posted`,
with severity lifetimes, sticky override, hover pause, the three-card cap, 1 s duplicate merge,
close / Undo / Show me controls, and a 30-notice history panel inside `ToastStack`'s subtree.

**UX1.3 fix (after `UX1.3.check.md` §5):** the stack now caps itself to the free space between
the top row and its bottom anchor, warning has its own distinct glyph (`ti-traffic-cone`), and
`NoticeLog.has_undo_buttons()` walks the built rows instead of returning a constant.

**UX1.3 fix 2 (after UX1.4's windowed 1280×720 run found the `ToastStack.fit()` regression):**
`fit()` now builds the card height from each card's measured height for the capped width and
never evicts a card whose layout has not settled, so wrapped multi-line notices stay on screen.

## Files created
- `ui/chrome/notice_log.gd` (+ `.uid`) — `NoticeLog` (`GlassPanel`) history panel: last 30 notices,
  newest first, local `HH:MM` time, severity icon/tone, Show me on rows with a `Vector3` focus, no
  Undo, scrolls past 240 px and shrinks its list under `set_max_height()`. A child of `ToastStack`.
- `tests/test_ux13_notices.gd` (+ `.uid`) — 16 tests, 253 assertions (11 tests, 166 assertions in
  the original UX1.3 implementation; 4 tests added by the UX1.3 fix; 1 wrapped-notice regression
  test added by UX1.3 fix 2).
- `agent-runs/usability/wave-1/UX1.3.stack.png`, `UX1.3.error.png`, `UX1.3.history.png` (refreshed
  by the fix at 1600×900).
- `agent-runs/usability/wave-1/UX1.3.fixed_1280x720_history.png`,
  `UX1.3.fixed_warning_icon.png` (new, 1280×720 fix evidence).
- `agent-runs/usability/wave-1/UX1.3.wrapped_notice_1280x720.png`,
  `UX1.3.wrapped_notice_1600x900.png` (new, UX1.3 fix 2 windowed evidence: wrapped cards visible).
- `agent-runs/usability/wave-1/UX1.3.report.md`, `UX1.3.done`, `UX1.3.fix.done`.

## Files edited
- `ui/chrome/toast_card.gd` — rewrote the card: `setup_notice(notice)`, merge count (`×N`),
  lifetimes/sticky, hover pause, close ×, Undo, Show me, per-tone icon, pearl-glass `PillButton`
  actions and `IconButton` close, minimum hit size 28 px. Fix: `TONE_ICONS[1]` is now
  `&"ti-traffic-cone"` (info circle / warning cone / error ×) and `get_icon_rect()` exposes the
  rendered `TextureRect` for tests. UX1.3 fix 2: `_measured_height` is computed in `_layout_label()`
  for the capped width, and `measured_height()` / `is_layout_settled()` expose the stable height
  before layout so a wrapped card is never measured at Godot's temporary width-0/width-1 height.
- `ui/chrome/toast_stack.gd` — replaced UX0.1's bridge: both EventBus sources go through
  `push_notice(notice)`; records history, merges identical text within 1 s, caps at 3 by pushing
  out the oldest non-sticky card, sticky-safe expiry, hover-safe removal, Undo → `CommandStack.undo()`
  then closes the card, Show me framing, history button (hidden until first notice) and panel
  placement inside `fit()`; clears a visible `PlannerReviewCard` so notices never cover it.
  Fix: `fit()` now caps the stack to the free vertical space (top-strip reserve and review-card
  clearance), shrinking the history list first and degrading the card area if still too short;
  re-runs on viewport / parent resize and toggles. UX1.3 fix 2: `_column_height()` sums each
  card's `measured_height()` plus the column gap instead of the column's raw minimum height, and
  the height-eviction loop skips non-sticky cards whose layout has not settled (`_has_unsettled_card()`
  defers `fit()` instead), so wrapped multi-line cards stay on screen.
- `ui/chrome/notice_log.gd` — fix: max-height input (`set_max_height`), `min_height()`, row icon /
  rows / scroll getters, and `has_undo_buttons()` now walks the built rows for an Undo button.
- `tests/test_hud_chrome.gd` — `test_toasts_cap_at_three_and_expire` only: the old 4 s
  lifetime/sticky assertions were updated for UX1.3, and the fix changed its warning-icon check
  from `&"ti-info-circle"` to `&"ti-traffic-cone"` (same test function, required by ISSUE-2).
  No other file outside the grant was touched. UX1.3 fix 2 adds
  `test_wrapped_multi_line_notices_stay_visible_at_1280x720` in `tests/test_ux13_notices.gd`
  (real `HUDRoot` at 1280×720, the wrapped 99-char industrial-lot warning and the wrapped 56-char
  relocate-gone notice; both stay visible and on screen).

## Commands run and real results

### Wrapped-notice fix run (UX1.3 fix 2, final tree)
| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux13_notices` | `test_ux13_notices.gd 253 assertions, 0 failures` / `tests: 253 assertions, 0 failures` / `test.sh: OK` (16 test functions) | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 572 assertions, 0 failures` / `tests: 572 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 665 assertions, 0 failures` / `tests: 665 assertions, 0 failures` / `test.sh: OK` (UX1.1's updated `tests/test_hud_binding.gd` now matches its `ui/HUDRoot.gd`; the earlier blocker is gone) | 0 |

### First UX1.3 fix run (before UX1.3 fix 2)
| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux13_notices` | `test_ux13_notices.gd 233 assertions, 0 failures` / `tests: 233 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` / `tests: 899 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 572 assertions, 0 failures` / `tests: 572 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_binding` | **FAILED: `test_hud_binding.gd 663 assertions, 4 failures`** — all 4 failures are from the concurrent UX1.1 edit to `ui/HUDRoot.gd` (outside this grant), not from UX1.3: `test_settings_save_load_quit_answer_with_a_toast` expects `["Game saved"]` and gets `["Saved to Blockscape — 2026-12-18 18:40"]`; `test_save_card_asks_on_the_action_signal` expects the save toast / `&"save"` action routing and gets neither. Re-ran 3 times over ~5 minutes with the same 4 failures; UX1.1's `ui/HUDRoot.gd` changed at 18:33–18:37 while its `tests/test_hud_binding.gd` still expects the old string. The earlier fix-run pass (before UX1.1's edit landed) was `663 assertions, 0 failures`, exit 0; the UX1.3.1 check also recorded 663/0. | 1 |

### Original UX1.3 implementation run (before the fix)
| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | 542 scripts, 0 parse failures — OK (project parse) | 0 |
| `bash scripts/test.sh ux13_notices` | 166 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh architecture` | 899 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh hud_chrome` | 572 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh hv11_regions` | 146 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh ux01_seams` | 356 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh hud_binding` | 663 assertions, 0 failures — OK | 0 |
| `bash scripts/test.sh` | 55597 assertions, 0 failures — OK — **implementation-run result only**: not re-run by the fix and not independently confirmed by the reviewer (`UX1.3.check.md` §3, §7). | 0 |

Focused reruns were also used during development: `ux01_seams` and `hv11_regions` passed after the
bridge and fit changes; `hud_chrome` and `hud_binding` passed after the lifetime/docking changes.
A full suite run was started before the final review-card clearance guard; it was stopped and
restarted on the final revision (the table reports the restarted run).

## Interface handoffs (names and signatures)
### `ToastCard` (`ui/chrome/toast_card.gd`)
- Signals: `dismissed(card: ToastCard)`, `undo_requested(card: ToastCard)`, `show_me_requested(focus: Vector3)`.
- Constants: `INFO_LIFETIME := 5.0`, `WARNING_LIFETIME := 8.0`, `ERROR_LIFETIME := 8.0`,
  `LIFETIMES := [5.0, 8.0, 8.0]`, `MIN_HIT := 28.0`, `TONE_COLORS`,
  `TONE_ICONS := [&"ti-info-circle", &"ti-traffic-cone", &"ti-x"]` (fix: entry 1 is now
  `&"ti-traffic-cone"`; entries 0 and 2 unchanged).
- `setup(p_severity: int, message: String)` (kept), `setup_notice(notice: Dictionary)`,
  `static lifetime_for(p_severity: int) -> float`, `merge_repeat()`, `set_max_width(pixels: float)`,
  `set_hovered(value: bool)`, `is_hovered() -> bool`, `advance_time(delta: float) -> bool`,
  `refresh_actions()`, `get_message() -> String`, `get_remaining() -> float`, `get_lifetime() -> float`,
  `is_sticky() -> bool`, `get_count() -> int`, `get_count_text() -> String`, `wants_undo() -> bool`,
  `has_focus_point() -> bool`, `get_focus() -> Vector3`, `get_tone_color() -> Color`,
  `get_tone_icon() -> StringName`, `get_icon_rect() -> TextureRect` (fix, returns the rendered icon),
  `get_close_button() -> IconButton`, `get_undo_button() -> Button`,
  `get_show_me_button() -> Button`, `get_count_label() -> Label`; field `event_clock: float`.
- UX1.3 fix 2 additions: `is_layout_settled() -> bool` (true once the card is laid out at its
  column width; wrapped labels require the target label width and a stable minimum height),
  `measured_height() -> float` (settled minimum when laid out, otherwise the height measured for
  the capped width; stable before layout); private `_measure_height(p_wrapped_label_height: float) -> float`.
- Semantics: `notice["sticky"]` overrides `severity == 2`; an explicit `sticky=false` error gets the
  8 s finite fallback. Undo is visible only when `notice.undo` is true and `CommandStack.can_undo()`.

### `NoticeLog` (`ui/chrome/notice_log.gd`)
- Signal: `show_me_requested(focus: Vector3)`.
- `record(notice: Dictionary, time_unix: int = 0) -> Dictionary`, `get_entries() -> Array[Dictionary]`
  (each: `text`, `severity`, `focus` or null, `time_unix`, `time`), `get_count() -> int`, `clear()`,
  `open() -> bool`, `close()`, `toggle() -> bool`, `is_open() -> bool`, `desired_height() -> float`,
  `get_show_me_button(index: int) -> Button`, `has_undo_buttons() -> bool` (signature unchanged;
  now walks `_rows` and descendants for a `Button` whose text, name or tooltip says Undo, safe
  before build), `static format_time(unix: int) -> String`.
- Fix additions: `const CHROME_H`, `set_max_height(pixels: float) -> void` (0 removes the cap),
  `get_max_height() -> float`, `min_height() -> float`, `get_row_icon(index: int) -> TextureRect`,
  `get_rows_container() -> VBoxContainer`, `get_scroll() -> ScrollContainer`.
- Rows carry no Undo; Show me only for rows with a `Vector3` focus.

### `ToastStack` (`ui/chrome/toast_stack.gd`)
- Existing `push_toast(severity: int, message: String) -> ToastCard`, `advance_time(delta: float)`,
  `clear()`, `get_toast_count() -> int`, `get_messages() -> Array[String]`,
  `get_cards() -> Array[ToastCard]`, `get_column() -> VBoxContainer`, `fit()` kept.
- New: `push_notice(notice: Dictionary) -> ToastCard` (returns null only when three sticky cards
  occupy the cap; the notice still enters history), `clear_history()`, `get_log() -> NoticeLog`,
  `get_history_button() -> IconButton`, `is_history_open() -> bool`, `toggle_history() -> bool`.
- Consumes `EventBus.toast(severity, message)` as `{"text": message, "severity": severity}`,
  `EventBus.notice_posted(notice)` as given, and `EventBus.stack_changed` to refresh Undo visibility.
- History panel/footer live in `ToastStack.fit()`, so `HUDRoot._place_toasts` docks the whole stack
  (panel + cards + button) above the bottom panel with no `HUDRoot` edit. Fix: `fit()` caps content
  height to the free space between the stack's bottom anchor and the top-strip reserve (see Notes);
  constants `TOP_PANEL_NAMES := [&"ViewPanel", &"ToolStrip", &"MoneyPanel"]`.
- UX1.3 fix 2: `fit()` uses card `measured_height()` values in `_column_height()` and only
  height-evicts settled non-sticky cards; private `_has_unsettled_card() -> bool` triggers a
  deferred `fit()` instead. No PLAN §3 signature changed.

## Findings closed
- **F9** — closed: toasts have 5/8 s or sticky lifetimes, dismiss ×, hover pause, 30-notice history,
  Undo and Show me. (Remaining message wording defects under F11 belong to UX1.4/UX1.5.)

## Check fixes (UX1.3.check.md §5)
- **ISSUE-1 — stack overlapped the MoneyPanel and clipped above y = 0 at 1280×720.** `ToastStack.fit()`
  now computes the free height between its bottom anchor (`global_position.y + size.y`, kept by
  `HUDRoot._place_toasts`) and the top reserve (lowest bottom edge of the visible, horizontally
  overlapping `ViewPanel` / `ToolStrip` / `MoneyPanel` rects plus `Tokens.TOAST_GAP`), minus the
  planner review-card clearance. It shrinks `NoticeLog` first through `set_max_height()` (the
  `ScrollContainer` stays, so all rows remain reachable down to one row plus title/padding); if
  still too short it drops the oldest non-sticky card (the notice stays in history). `fit()` also
  re-runs on viewport `size_changed`, parent resizes (deferred) and history toggles. At 1920×1080
  and 2560×1440 the history keeps its full 240 px list height. Covered by
  `test_stack_fits_below_top_strip_and_on_screen_at_1280x720` (30-entry and 6-entry cases with
  three action-row cards, real `HUDRoot.layout_for_size`) and
  `test_stack_layout_stays_clear_at_large_sizes` (1920×1080 / 2560×1440 with a visible
  `PlannerReviewCard`), plus the windowed 1280×720 check below.
- **ISSUE-2 — info and warning used the same icon.** `ToastCard.TONE_ICONS[1]` is now
  `&"ti-traffic-cone"` (existing `assets/icons/tabler/ti-traffic-cone.svg`; info stays
  `&"ti-info-circle"`, error stays `&"ti-x"`). Both the card and `NoticeLog` rows read
  `TONE_ICONS`, so the warning triangle-cone silhouette differs from the info circle and error ×.
  Covered by `test_warning_icon_differs_from_info_and_error` (three distinct names, real icon file,
  warning texture differs from info, error and the missing-icon fallback, rendered card and history
  row textures differ) and the windowed warning screenshot; `tests/test_hud_chrome.gd`'s
  warning-icon assertion in `test_toasts_cap_at_three_and_expire` was updated to the new glyph.
- **ISSUE-3 — the "history has no Undo" test only re-asserted a constant.**
  `NoticeLog.has_undo_buttons()` (same signature) now walks `_rows` and all descendants and returns
  true only when a real `Button` exists whose text, name or tooltip offers Undo; it returns false
  safely when the panel is not built. `test_history_has_no_rendered_undo_and_the_walker_finds_a_real_one`
  opens history with notices carrying `undo: true` and a `Vector3` focus, walks every rendered
  button for no Undo, asserts `has_undo_buttons()` is false, then adds positive-control Undo
  buttons (by text and by name) to the rows and asserts the walker returns true, and checks an
  unbuilt `NoticeLog` returns false safely.

### UX1.3 fix 2 — wrapped notice cards were evicted before layout (UX1.4 windowed blocker)
- **Cause:** `ToastStack.fit()` measured the column with `_column.get_combined_minimum_size().y`
  synchronously inside `push_notice()` right after adding the card. Until its first real layout,
  an autowrapped `Label` reports its height at width 0/1 (~1539 px for the 99-char scenario
  warning), which exceeded the free-space budget, so the just-added wrapped card was evicted.
  One-line cards survived because their height does not depend on width.
- **Change:** `ToastCard` stores `_measured_height` from `_layout_label()` for its capped width and
  exposes `measured_height()` and `is_layout_settled()`. `ToastStack.fit()` builds the column
  height in `_column_height()` from each card's `measured_height()` plus the column gap, and the
  free-space eviction loop only drops a non-sticky card whose layout is settled; if only
  unsettled cards are left, they stay and `fit()` is deferred until after layout (the deferred
  `fit()` already at the end of `push_notice()` then corrects the stack height to the settled
  card height). A wrapped card is therefore never evicted just because it has not been laid out.
- **Regression test:** `test_wrapped_multi_line_notices_stay_visible_at_1280x720` in
  `tests/test_ux13_notices.gd` lays out the real `HUDRoot` at 1280×720, emits both wrapped
  notices (99-char industrial-lot warning via the `toast` path and 56-char relocate-gone notice
  via `notice_posted` with `focus`), and asserts: the cards are not evicted right after the push,
  they are visible in the tree, their measured height is small while their raw unlaid-out minimum
  is > 500 px, the column reserves the measured height, both texts stay in the stack, the stack
  and cards stay below the MoneyPanel, above the bottom panel and on screen, and the relocate
  card keeps **Show me**.

## Visual check — windowed
### UX1.3 fix 2 windowed run (1280×720 and 1600×900)
Run with `scripts/godot.sh` in a real window (`DisplayServer = Windows`, real `scenes/Main.tscn`
with the live `HUDRoot`), isolated `APPDATA`/`LOCALAPPDATA`, temporary bootstrap/body driver
scripts deleted after the run. The driver emitted through the real `EventBus.toast` and
`EventBus.notice_posted` signals the two wrapped notices: the 99-char industrial-lot warning
(severity 1) and the 56-char relocate-gone notice (severity 1, focus `(20, 0, 20)`). Result:
**60 checks, 0 failures, exit 0** (30 checks per size).
- **1280×720** (`UX1.3.wrapped_notice_1280x720.png`, viewed): both wrapped cards are visible at the
  right edge — the scenario warning wraps to 3 lines and the relocate notice wraps to 2 lines with
  its **Show me** button; both use the warning traffic-cone icon. They sit below the MoneyPanel
  and above the bottom panel, fully inside the window.
- **1600×900** (`UX1.3.wrapped_notice_1600x900.png`, viewed): the same two wrapped cards are
  visible at the right edge, fully inside the window and clear of the MoneyPanel and bottom panel.
- Checks: each card stays in the stack right after its signal emit (count 1 then 2), both remain
  after layout, each layout is settled, each rect is non-empty and inside the window, each message
  label shows the exact text and wraps to >= 2 lines, and the saved PNG dimensions match
  1280×720 / 1600×900.

### UX1.3 fix run (1280×720 and 1600×900)
Run with `scripts/godot.sh` on the real `scenes/Main.tscn` in a real window (`Vulkan 1.4.359 -
Forward+`, `DisplayServer = Windows`, AMD RX 9060 XT), isolated `APPDATA`, `--no-title`, temporary
bootstrap/body driver scripts in this folder deleted after the run (only screenshots remain).
Result: **73 checks, 0 failures, exit 0**. Synthetic pointer events went through
`Input.parse_input_event` at the real control rects; timers used real engine time.
- **1280×720 full stack + history** (`UX1.3.fixed_1280x720_history.png`, viewed): 27 earlier
  history notices plus Autosaved (info + Undo), Building removed (Undo), Look at the new park
  (Show me) and Power outage in Maple Court (error, Show me) → 30 history entries and three
  action-row cards. MoneyPanel occupies y 0..38; the stack top is y 46 (**8 px clear, no rect
  intersection**), the history title "Recent notices" is fully visible at y 56, the history panel
  is capped while its scrollbar is present (scroll content 1076 px in a 229 px list; setting
  `scroll_vertical` to 80 moved it), and the stack bottom y 556 clears the bottom bar top y 564.
- **1280×720 warning icon** (`UX1.3.fixed_warning_icon.png`, viewed): an info card and a warning
  card plus history rows with info and warning. The warning glyph is a triangle-cone shape,
  clearly different from the info circle outline, on both the card and the history row; rendered
  textures differ and are not the fallback; the stack clears the MoneyPanel.
- **1600×900 earlier flow** (`UX1.3.stack.png`, `UX1.3.error.png`, `UX1.3.history.png`, refreshed
  and viewed): four notices left three cards (oldest non-sticky evicted); **Show me** moved the
  world camera target to `(45, 0, -20)` with elevation 120 (radius 30 m); clicking **×** closed the
  focus card; pointer hover on the undo card kept it past 5.6 s and leaving resumed the timer;
  **Undo** called `CommandStack.undo()` and closed its card; the sticky error stayed alone after
  1.2 s and closed only via its ×; the history button opened the panel with four rows newest first,
  no Undo button anywhere in the rendered rows, and Show me from history framed `(45, 0, -20)`
  again. With the real `PlannerReviewCard` made visible at rect x 1290..1590, y 800..890, the
  stack content ended at y 744 (8 px above the card), cleared the MoneyPanel and stayed above the
  bottom panel.

### Original UX1.3 windowed run (pre-fix, 1600×900)
Run with the engine resolver on `scenes/Main.tscn` (1600×900, Vulkan Forward+), temporary
bootstrap/body script deleted after the run. Result: **28 checks, 0 failures, exit 0**. Screenshots
`UX1.3.stack.png`, `UX1.3.error.png`, `UX1.3.history.png` were reviewed by the checker and matched
the report. Pointer hover/clicks were synthetic events at the real control rects, timers real time:
- Posted info ("Autosaved"), undo ("Building removed", `undo: true`), focus ("Look at the new park",
  focus `(45, 0, -20)`), and error ("Power outage in Maple Court", severity 2). Four notices made
  three cards; the oldest non-sticky info card was pushed out of the stack, while the history kept
  all four and the stack foot showed the history button.
- **Show me** moved the live world camera (`WorldRefs.current.camera` via the fallback) to
  `(45, 0, -20)`.
- Clicking **×** on the focus card closed it; the undo and error cards stayed.
- Moving the pointer over the undo info card entered hover; the card was still present after a real
  5.6 s wait. Moving the pointer to the world left hover.
- Clicking **Undo** called `CommandStack.undo()` (a real `EditorCommand` probe went 1 → 0) and
  closed its card. The error card stayed after 1.2 s and until its **×** was clicked.
- Clicking the history button opened the panel with four rows newest first, each with its local
  time and severity icon, no Undo; the row's **Show me** moved the camera back to `(45, 0, -20)`.
- The planner review-card clearance was verified headless; the fix run also verified it windowed
  with the real `PlannerReviewCard`.

## Notes / decisions
- **Minimum hit size**: `ToastCard.MIN_HIT := 28.0`, equal to `Tokens.TOP_BUTTON`, because the
  project's HUD tokens expose no larger explicit button minimum; `PillButton` Undo / Show me and
  the history Show me are 28 px tall, the close × and history button are 28×28. `IconButton._ready`
  sets 30 px; the card and history button override `custom_minimum_size` to keep 28.
- **History button icon**: `ti-stack-2` (the icon set has no bell; `ti-stack-2` is the list glyph
  already shipped).
- **Warning icon (ISSUE-2)**: `ti-traffic-cone`, an existing file in `assets/icons/tabler/` (no new
  asset, `ui/icons.gd` unchanged); its cone/triangle silhouette is distinct from the info circle
  and the error × without relying on colour.
- **Stack height cap (ISSUE-1)**: `ToastStack.fit()` reads the live bottom anchor
  (`global_position.y + size.y`, placed by `HUDRoot._place_toasts`), the live rects of the visible
  `ViewPanel` / `ToolStrip` / `MoneyPanel` that overlap the stack horizontally (plus
  `Tokens.TOAST_GAP`), and the planner review-card rect through `_review_card_clearance()`. It
  gives `NoticeLog.set_max_height()` the room left after the cards, gaps and history button; the
  panel's minimum is its chrome plus one row, and the `ScrollContainer` stays. If even that does
  not fit, the oldest non-sticky card is dropped (still recorded in history). No 1280×720 numbers
  are hardcoded; the layout at 1920×1080 and 2560×1440 keeps the uncapped 284 px history panel.
- **Wrapped card settlement (UX1.3 fix 2)**: a Godot `Label` with autowrap reports a huge minimum
  height at width 0/1 until a container gives it its real width (~1539 px for the 99-char scenario
  warning). `ToastCard` measures its own height for the capped width in `_layout_label()` and marks
  a wrapped card settled only when its label has the target width and a stable minimum height.
  `ToastStack.fit()` sums `measured_height()` in `_column_height()` and never height-evicts an
  unsettled card; it defers `fit()` to the next idle instead. No 1280×720 numbers are hardcoded.
- **Duplicate merge**: matching is by identical text against an active card created or merged
  within `MERGE_WINDOW = 1.0` s of the stack clock; a merge bumps `×N`, resets the card timer, and
  still records a history entry. The 1 s window is measured from the newest matching event.
- **Cap with all sticky cards**: a new notice is not stacked (returns null) but is still recorded
  in history; three sticky cards are never pushed out.
- **Removed cards**: detached and hidden synchronously so counts/height drop at once; card buttons
  emit while the card is locked by Godot, so freeing is deferred to the next process tick/idle (or
  `_exit_tree`), avoiding "Attempted to free a locked object".
- **Review card guard**: `ToastStack` looks up a `Control` named `PlannerReviewCard` by node name
  (duck-typed read-only, no planner edits) and reserves bottom space so content clears it; this
  keeps `HUDRoot._place_toasts` untouched and preserves the stack bottom anchor.
- `tests/test_hud_chrome.gd` was edited because it is a test that asserts the old 4 s lifetime;
  the fix also updated its warning-icon assertion inside the same `test_toasts_cap_at_three_and_expire`
  function because ISSUE-2 changes that icon. All other existing tests were left untouched.

## Contract requests
None. No shared API outside PLAN §3 changed.

## Known gaps / remaining work
- The history button uses a stack/list icon instead of a bell (no bell asset exists).
- Planner review-card clearance uses a node-name lookup because `HUDRoot` is frozen for this wave;
  a future HUD-owned layout slot for notices + review card would remove that coupling. Note: once
  a review card is cached, a later second node with the same name is ignored (tests must add their
  probe card before the HUD).
- The earlier `hud_binding` blocker is resolved: UX1.1 updated `tests/test_hud_binding.gd` to
  match its `ui/HUDRoot.gd` (mtime 19:37), and `bash scripts/test.sh hud_binding` now reports
  `665 assertions, 0 failures`, exit 0. All five headless gates exit 0 and the windowed check
  passed with viewed screenshots, so `UX1.3.done` and `UX1.3.fix.done` record `PASS`.
- Full-suite result is recorded in the table above; unrelated wave-1 work is changing shared files
  in this checkout concurrently, so a failure outside `ux13_notices`/`hud_chrome`/HUD files would
  be triaged against the owning task.
- Observation (not a defect): with three sticky cards on screen, a 4th notice is recorded only in
  history and returns `null` from `push_notice`; the player sees no card for that notice until
  they dismiss one.
