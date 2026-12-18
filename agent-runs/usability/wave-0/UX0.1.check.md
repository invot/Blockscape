# UX0.1 — Seams: notices, settings keys, save slots and autosave (reviewer re-check)

- Verdict: **OK**
- Reviewed tree: branch `main`, single worktree `D:/projects/Blockscape` at `d0a080d` (+ uncommitted UX0.1 work, after the UX0.1 fix)
- Task: `docs/usability/prompts/UX0.1.prompt.txt` (corrected at `d0a080d`)
- Fix task: `agent-runs/usability/wave-0/UX0.1.fix.prompt.txt`
- Report: `agent-runs/usability/wave-0/UX0.1.report.md` (updated by the fix)
- Contract: `docs/usability/PLAN.md` §3 (frozen), §2 (player-facing rules)
- Earlier check: `agent-runs/usability/wave-0/UX0.1.check.md` before this rewrite returned ISSUES on four points.

## 1. Files read (this re-check)

`docs/usability/prompts/UX0.1.prompt.txt`, `agent-runs/usability/wave-0/UX0.1.fix.prompt.txt`,
`agent-runs/usability/wave-0/UX0.1.report.md`, `agent-runs/usability/wave-0/UX0.1.done`,
`agent-runs/usability/wave-0/UX0.1.fix.done`, `docs/usability/PLAN.md`,
`core/EventBus.gd`, `core/SaveService.gd`, `ui/chrome/toast_card.gd`, `ui/chrome/toast_stack.gd`,
`ui/settings/game_settings.gd`, `scenes/Main.gd`, `ui/HUDRoot.gd` (toast placement, lines 150-174,
700-735), `ui/theme/tokens.gd` (`TOAST_WIDTH`), `ui/world_read.gd` (`ZONE_COLORS`),
`systems/utilities/UtilityOverlay.gd` (`COLOR_*`), `tests/test_ux01_seams.gd`,
`tests/test_hud_chrome.gd` (toast tests), `tests/run_tests.gd`, `scripts/check.sh`, `scripts/test.sh`,
`skills/01-architecture-contracts.md`, `skills/07-hud-pearl-glass.md`, `skills/11-tools-and-input.md`,
and the new screenshots `UX0.1.fixed_fallback_1280x720.png`, `UX0.1.fixed_fallback_1600x900.png`,
`UX0.1.fixed_short_toast_1280x720.png`.

## 2. Earlier issues — all four closed

| Issue | Status | Evidence |
|---|---|---|
| ISSUE-1 `autosave()` overwrote the current slot | FIXED | `core/SaveService.gd:180-197`: `autosave()` no longer writes `_current_slot`; `save_slot()`/`load_slot()` (`:171-179`, `:337-345`) and `save_to()`/`load_from()` on `DEFAULT_PATH` (`:166-169`, `:265-267`) still set it. Tests: `tests/test_ux01_seams.gd:250-274` and `:349-361` assert autosave leaves `&""` from a new game and keeps a named slot current. |
| ISSUE-2 fallback warning clipped at 1280x720 / 1600x900 | FIXED | `ui/chrome/toast_card.gd:12-13,39-43,109-131` cap and wrap the label at `min(Tokens.TOAST_WIDTH, stack width)`; `ui/chrome/toast_stack.gd:35-38,101-108` constrain the column/card to that cap; `ui/HUDRoot.gd:716-728` still anchors the stack at the right edge above the bottom panel. Screenshots `UX0.1.fixed_fallback_1280x720.png` and `UX0.1.fixed_fallback_1600x900.png` show the full sentence wrapped over two lines inside the window; `UX0.1.fixed_short_toast_1280x720.png` shows "Hello" as a compact one-line pill. |
| ISSUE-3 save-list time shown in UTC | FIXED | `core/SaveService.gd:649-657` adds `Time.get_time_zone_from_system().get("bias", 0) * 60` before `get_datetime_string_from_unix_time(..., true)`; `modified_unix` stays the true Unix timestamp and sorting is unchanged (`:394-401`). Engine check on this machine (UTC-6): `TZ={ "bias": -360, ... }`, `SYS=2026-12-18 14:08:38`, `unix + bias*60` -> `2026-12-18 14:08:38` (UTC would be 20:08:38). Test: `tests/test_ux01_seams.gd:180-192` checks the named rows end with the local time. |
| ISSUE-4 report gaps | FIXED | `UX0.1.report.md:141-166` now lists source file, constant and line for each non-standard palette (`PALETTE_DEUTERANOPIA` :68, `PALETTE_PROTANOPIA` :79, `PALETTE_TRITANOPIA` :91 in `ui/settings/game_settings.gd` — line numbers match the file). `UX0.1.report.md:248-252` (Clarification note 2) now states the prompt asks for 2 minutes, the windowed check used 2, the unit test sets 1 directly, and `set_value(&"game/autosave_minutes", 1)` rejects 1 — all true and covered by `tests/test_ux01_seams.gd:452-468`. |

## 3. Deliverables and acceptance checks (re-verified)

| # | Deliverable / check | Status | Evidence |
|---|---|---|---|
| 1 | EventBus `notice_posted(notice: Dictionary)` and `setting_changed(key: StringName, value: Variant)`, add-only | DONE | `core/EventBus.gd:47-48`; no existing signal re-signed. |
| 2 | ToastStack notice bridge (`notice["text"]`, `notice.get("severity", 0)`); minimal, UX1.3 replaces | DONE | `ui/chrome/toast_stack.gd:17-24`; `ui/chrome/toast_card.gd` change is limited to text wrap and max width as allowed by `UX0.1.fix.prompt.txt` ("EXTRA GRANT, narrow"). |
| 3 | SaveService §3.2 surface: `AUTOSAVE_SLOT`, `autosave_minutes`, `list_slots()`, `delete_slot()`, `next_free_slot()`, `has_any_save()`, `get_current_slot()`, `autosave()` | DONE | `core/SaveService.gd:34-42,352-423`; signatures and row keys match PLAN §3.2. |
| 3a | `save_slot()`/`load_slot()` set current slot; `save_to()`/`load_from()` with default path set `AUTOSAVE_SLOT` | DONE | `core/SaveService.gd:166-183,237-267,337-345`. |
| 3b | `&"save_as"` writes `next_free_slot()` and emits `save_completed` true/false | DONE | `core/SaveService.gd:641-645`; shared writer emits at `:206,216,226,231`. |
| 4 | Autosave timer: real-time accumulator in `_process`, off headless, `autosave_tick()` hook, notices, `is_dirty()` kept true, never changes current slot | DONE | `core/SaveService.gd:180-232,431-461`; tests `tests/test_ux01_seams.gd:298-430`. |
| 5 | GameSettings 8 keys, sections `[controls]`/`[game]`/`[access]`, defaults/values, `get_value`, `set_value`, `reset_tips`, `palette_colors`, `setting_changed` on load/change, pushes autosave minutes | DONE | `ui/settings/game_settings.gd:24-53,195-231,262-365`; standard palette `:57-66` matches `ui/world_read.gd:21-27` and `systems/utilities/UtilityOverlay.gd:27-29`. |
| 5a | Non-standard palettes distinguishable; report records hex + source file | DONE | `ui/settings/game_settings.gd:68-100`; report `:141-166`. |
| 6 | Scenario fallback warning in `Main._apply_launch` SCENARIO branch | DONE | `scenes/Main.gd:112-118`; exact text, severity 1. |
| 7 | Unsaved-state seam check, rules unchanged | DONE | `core/SaveService.gd:302-310,639-640`; test `tests/test_ux01_seams.gd:278-295`. |
| 8 | Tests in `tests/test_ux01_seams.gd` for every prompt case | DONE | 14 test methods; 356 assertions, 0 failures (this re-check). |
| 9 | `bash scripts/check.sh` | DONE | exit 0; `check: 534 scripts, 0 parse failures` / `check.sh: OK (project parse)` (re-run this review). |
| 10 | `bash scripts/test.sh ux01_seams` | DONE | exit 0; `test_ux01_seams.gd 356 assertions, 0 failures` / `tests: 356 assertions, 0 failures` / `test.sh: OK` (re-run this review). |
| 11 | `bash scripts/test.sh architecture` | DONE | exit 0; `test_architecture.gd 893 assertions, 0 failures` / `tests: 893 assertions, 0 failures` / `test.sh: OK` (re-run this review). |
| 12 | Full suite evidence | PARTIAL (pre-fix cp55) | The report labels its `tests: 54907 assertions, 0 failures` run as pre-fix (`UX0.1.report.md:18`), which is accurate. This re-check ran all 109 test files other than `test_cp55_invariants.gd` in one headless process (same runner, only that file skipped): `tests: 54379 assertions, 0 failures`, exit 0, 0 `FAIL` lines. `test_cp55_invariants.gd` (about 80 minutes) was not re-run; see §4. |
| 13 | Windowed notice toast | DONE | `UX0.1.windowed_notice.png`, `UX0.1.toast.png`; `UX0.1.fixed_short_toast_1280x720.png` confirms the compact pill after the fix. |
| 14 | Windowed autosave at 2 minutes | DONE | `UX0.1.windowed_autosave.png`, `UX0.1.autosave.png`; unit test drives the same path (`tests/test_ux01_seams.gd:298-430`). |
| 15 | Windowed missing-scenario fallback warning readable | DONE | `UX0.1.fixed_fallback_1280x720.png`, `UX0.1.fixed_fallback_1600x900.png` show the full warning wrapped over two lines inside the right window edge; the fix driver is deleted and the report states the windowed run result (`UX0.1.report.md:222-243`). |

## 4. Commands run in this re-check (real output, exit codes)

All commands were started with `cd /d/projects/Blockscape`.

| Command | Summary lines | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 534 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `tests: 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 893 assertions, 0 failures` / `tests: 893 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh save` | `test_save.gd 170 assertions, 0 failures` / `tests: 170 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud_chrome` | `test_hud_chrome.gd 562 assertions, 0 failures` / `tests: 562 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh hud` | `tests: 3500 assertions, 0 failures` / `test.sh: OK` (includes `test_hud_binding.gd 659`, `test_hud_chrome.gd 562`) | 0 |
| `bash scripts/test.sh contract` | `test_contract.gd 400 assertions, 0 failures`, `test_contract_requests.gd 239 assertions, 0 failures` / `tests: 639 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh scene` | `test_scene.gd 100 assertions, 0 failures` / `tests: 100 assertions, 0 failures` / `test.sh: OK` | 0 |
| All test files except `test_cp55_invariants.gd`, one headless process via a temporary runner in the system temp folder (same `tests/run_tests.gd` logic, only that one file skipped; temp files deleted) | `tests: 54379 assertions, 0 failures`, 109 files with 0 failures, `NO_FAIL_LINES` | 0 |

**What I did not run:** the full `bash scripts/test.sh` including `tests/test_cp55_invariants.gd`.
That file's 2400-case fuzz takes about 80 minutes on this machine (the pre-fix run took
4,851,582 ms). I judged a re-run unnecessary because the fix changes only:
- `SaveService` autosave/current-slot and `_format_save_time` — `test_cp55_invariants.gd` uses
  `SaveService.collect_save()` and `SaveService.apply_save()`, which are unchanged (the `save_to()`
  refactor to `_write_save()` keeps the same writes and emits);
- `ToastCard`/`ToastStack` wrapping and width — covered by `test_hud_chrome.gd`, `test_hud` group,
  `test_scene.gd` and the windowed screenshots;
- tests/report only.
The report does not claim a post-fix full-suite pass; it labels the 54907-assertion run as pre-fix
(`UX0.1.report.md:18`), which matches reality.

## 5. Bugs and checklist findings

No open bugs found in UX0.1's changed files. Checklist items checked with no finding:

- Work lost without a prompt / prompt that cannot be cancelled / prompt fires clean: no new prompt
  added; autosave writes `autosave.res` and keeps `is_dirty()` true (`core/SaveService.gd:180-232`).
- Clock left paused after a modal closes / input over empty HUD / world stealing input from a modal
  / Esc or right-click cascade / undo offered when `CommandStack.can_undo()` is false: no modal,
  clock, input or undo UI code changed; `ToastStack` and cards keep `MOUSE_FILTER_IGNORE`
  (`ui/chrome/toast_stack.gd:12`, `ui/chrome/toast_card.gd:26,57,62,85-87`), and the wrapped warning
  sits above the bottom panel as before (`ui/HUDRoot.gd:716-728`).
- Notices that never expire or pile up: bridge uses the existing 4 s, 3-card `ToastStack`
  (`ui/chrome/toast_card.gd:8`, `ui/chrome/toast_stack.gd:8,40-43`); sticky error cards remain UX1.3.
- Settings round-trip or missing `setting_changed`: all 8 keys round-trip through a throwaway
  `settings.cfg`, bad values are rejected without save/emit, and each accepted change emits once
  (`ui/settings/game_settings.gd:195-365`; tests `tests/test_ux01_seams.gd:392,499`).
- Colour as the only signal: no new UI beyond wrapping; tone icon and colour unchanged.
- HUD level with one child / repeated parent label: no HUD node added; toast card keeps its one
  margin/row/icon/label structure with no repeated text.
- Overlapping HUD regions at 1280x720 / 1600x900 / 2560x1440: no layout change; the wrapped toast
  grows upward by one line at the right edge above the bottom panel (screenshots), no other panel is
  covered.
- `ui/` importing `systems/`, frozen signatures, float money, unseeded RNG: none;
  `test_architecture.gd` passes 893/893.
- Tests that assert nothing or only re-assert the implementation: all 14 tests assert observable
  behaviour. Observation (not a defect): `_local_save_time_text()` in `tests/test_ux01_seams.gd:673-676`
  mirrors `_format_save_time()`; it catches a regression to UTC whenever the machine bias is non-zero,
  and I verified the sign against the engine separately on this UTC-6 machine. The fix prompt asked
  for this exact timezone-independent assertion.
- `autosave()` emits `save_completed(ok)` through the shared writer, as the fix prompt requires
  (`core/SaveService.gd:200-231`); consumers must still use `is_dirty()` to know whether unsaved work
  remains, and a test pins that `is_dirty()` stays true after autosave.

## 6. Lane discipline

`git status --short` shows only UX0.1's files:

- `M core/EventBus.gd` — in grant.
- `M core/SaveService.gd` — in grant.
- `M scenes/Main.gd` — only the SCENARIO fallback branch (`git diff`: 4 added lines at `:112-118`); in grant.
- `M ui/chrome/toast_stack.gd` — notice bridge plus ISSUE-2 width handling; in grant per `UX0.1.fix.prompt.txt`.
- `M ui/chrome/toast_card.gd` — text wrap and max width only; covered by the fix prompt's named
  "EXTRA GRANT, narrow" for ISSUE-2 (`UX0.1.fix.prompt.txt:37-39`). The diff (`git diff ui/chrome/toast_card.gd`)
  adds `LABEL_CHROME`, `_max_width`, `set_max_width()`, `_layout_label()` and a horizontal expand flag;
  no dismiss, undo, sticky, history or styling changes.
- `M ui/settings/game_settings.gd` — in grant.
- `?? tests/test_ux01_seams.gd`, `tests/test_ux01_seams.gd.uid` — in grant (UID sidecar allowed).
- `?? agent-runs/usability/wave-0/` — report, done files, screenshots, prompts; no project source.

No file outside the UX0.1 write grant (as extended by the fix prompt) was changed.
`tests/test_architecture.gd`, `tests/test_contract.gd`, `core/save/**`, `docs/CONTRACT-REQUESTS.md`
and `project.godot` are unchanged. No other wave-0 tasks are present. Branch is `main`;
`git worktree list` shows only `D:/projects/Blockscape`.

## 7. Seam conformance with PLAN.md §3

- §3.1: `notice_posted(notice: Dictionary)`, `setting_changed(key: StringName, value: Variant)` match
  exactly (`core/EventBus.gd:47-48`); `toast` unchanged. Notice keys `text`/`severity` are read;
  `undo`/`focus`/`sticky` are UX1.3's full card as the prompt allows.
- §3.2: `AUTOSAVE_SLOT := &"autosave"` (== `SaveSlots.DEFAULT_SLOT`), `autosave_minutes: int = 5`,
  `list_slots() -> Array[Dictionary]`, `delete_slot(slot: StringName) -> Error`,
  `next_free_slot() -> StringName`, `has_any_save() -> bool`, `get_current_slot() -> StringName`,
  `autosave() -> Error` all match. Row keys are exactly `slot: StringName`, `label: String`,
  `district: String`, `modified_unix: int`, `autosave: bool`. `autosave()` does not clear `is_dirty()`
  and does not change the current slot. `autosave_tick(seconds: float)` is the test hook.
- §3.3: all 8 keys, types, defaults, allowed values, `get_value`, `set_value`, `reset_tips`,
  `palette_colors`, and `setting_changed` on load and change match; palette keys are exactly
  `residential`, `commercial`, `civic`, `park`, `ramp_low`, `ramp_mid`, `ramp_high`; standard values
  match the named sources.
- §3.4: `&"save_as"` is handled on `EventBus.action_requested` and writes `next_free_slot()`; existing
  `save`, `load`, `quit_menu`, `quit_desktop` ids keep their old meaning.

No mismatches found.

## 8. Player-facing strings added or changed

No player-facing string changed in the fix. Current strings:

| String | Where | Says what to do next? |
|---|---|---|
| `Autosaved` | `core/SaveService.gd:186` | Info; no action needed. |
| `Autosave failed. Your last save is unchanged.` | `core/SaveService.gd:188-191` | Frozen by prompt; says what happened. UX1.3/UX1.4 own the next-step wording. |
| `That scenario could not be loaded, so a sandbox opened instead.` | `scenes/Main.gd:114-117` | Frozen by prompt; now fully readable. |
| `Autosave` (slot label) | `core/SaveService.gd:378` | Label, fine. |
| `<district> — YYYY-MM-DD HH:MM` (slot label) | `core/SaveService.gd:380-382,649-657` | Label; local time now. |

None contains an error code, internal id, class name, "not ready", "registry", "coming in",
"Terraform", "Landscape", or cents. Pre-existing strings outside UX0.1's grant remain as before:
`systems/scenarios/ScenarioService.gd:136` (UX1.4 wording) and the HUD mode label `Terraform`
(via UX2.1/UX2.2; internal id unchanged).

## 9. Report claims vs reality

| Claim | Reality |
|---|---|
| Files created/edited lists include new screenshots and `ui/chrome/toast_card.gd` (narrow extra grant) | True (`git status`, `agent-runs/usability/wave-0/` listing, fix prompt grant). |
| `check.sh` 534 scripts, 0 parse failures, exit 0 | True (re-run this review). |
| `test.sh ux01_seams` 356 assertions, 0 failures, exit 0 | True (re-run this review). |
| `test.sh architecture` 893 assertions, 0 failures, exit 0 | True (re-run this review). |
| Full `bash scripts/test.sh` not re-run after fix; 54907-assertion run is pre-fix | True; report states this plainly (`UX0.1.report.md:18`). This review confirmed all other 109 test files pass on the fixed tree (54379 assertions, exit 0). |
| Windowed check `WINDOWED PASSES=30 FAILURES=0`, exit 0, full warning at 1280x720 and 1600x900 | Screenshots exist and show the full warning; the temporary driver is gone, so the 30/0 count itself could not be re-run here, but the visible result matches. |
| ISSUE-1/2/3/4 fixed statements in the report | True against the code and tests (see §2). |
| Palette hex values and source file/constant/line | True: `ui/settings/game_settings.gd:57-100`; line numbers 68, 79, 91 match. |
| Clarification note 2 (autosave check value 2, unit test 1, set_value rejects 1) | True. |
| No contract requests; `docs/CONTRACT-REQUESTS.md` untouched | True. |

## 10. Observations (not defects)

- `tests/test_ux01_seams.gd:499` (`test_reset_tips_works`) still loads a fresh settings file and
  pushes `SaveService.autosave_minutes = 5` without restoring the previous value; no failure today.
- `tests/test_contract.gd:36-64` keeps its own EventBus signal map without the two new signals; outside
  this grant, no test fails.
- The toast label height is computed with `get_multiline_string_size()` using default break flags
  (`ui/chrome/toast_card.gd:121-125`); it matches the rendered warning in both screenshots, but a
  future UX1.3 card should use the Label's own minimum size instead of a mirrored measurement.

## Verdict

**OK.** All four earlier issues are fixed, the three required fast gates pass, all other test files
except the 80-minute `test_cp55_invariants.gd` pass on the fixed tree (54379 assertions, 0 failures),
the fix stays inside the granted files, and no open bug was found.
