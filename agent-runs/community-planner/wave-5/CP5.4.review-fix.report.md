## CP5.4 review-fix — tips must not invent an accepted entry (lane H)

Scope: fix `PlannerTips.completion()` so it prefers the fields the real session publishes and only
falls back to counts/step order for legacy or fake snapshots that carry none of them. Add a test for
nonzero streets with zero entries and no premature step advance. Validate the planner docs against
the real Escape and rotation controls. Targeted checks only; no git mutations.

### The bug

`completion()` OR-ed every signal together, so:
- `counts.street_m > 0` marked the entry tip done even when no entry was accepted — a generated
  fallback street network was enough.
- `counts.area_m2 > 0` marked the area tip done on any positive area, and `step` order alone
  advanced/retired tips.

### The fix (`ui/community/planner_tips.gd`)

Each tip now resolves one value, first published field wins:

| Tip | Order |
|---|---|
| area | `area_closed` → `steps[area].done` → `counts.area_m2` → step order |
| entry | `entry_accepted` → `entries_accepted` → `entries` → `steps[access].done` → `counts.street_m` → step order |
| pattern | `pattern_chosen` → `steps[streets].done` → step order |

`_flag()` returns `null` when the key is absent (a published `false` is authoritative), and
`_step_done_flag()` returns `null` when the row has no `done` key. Counts and step order are only
consulted when every explicit field is missing. The real session publishes `steps[].done`, so its
`false` for Access/Streets now wins over `street_m` and step order.

### Tests (`tests/test_cp54_hud_polish.gd`, 391 assertions, 0 failures)

- New `test_tips_do_not_advance_on_generated_streets_without_an_entry`:
  - `street_m: 1450`, `entries: []`, `steps[access].done: false` → tip stays `accept_entry`.
  - step `lots` with the same rows → still `accept_entry` (no step-order advance).
  - `area_m2: 38000` with `steps[area].done: false` → still `draw_area`.
  - legacy snapshot (no `steps`, no `entries`, no flags) with `street_m` → `pick_pattern`, so the
    fallback still serves old/fake shapes.
- `test_tips_follow_the_real_session_milestones` now asserts the honest real-session path: area
  advances on `steps[area].done`, then Streets and Lots leave the tip on `accept_entry` because the
  session publishes no accepted entry. Skip persistence and reduced motion are unchanged.

### Real-session probe re-run

`ui/community/dev/cp54_followup_probe.gd` updated to the corrected expectations and re-run:
`PROBE PASS cp54_followup_real_session`, 23 checks, 4 shots, **0 `SCRIPT ERROR`** lines
(`cp54_review_fix_probe.log`). `cp54_followup_720p_tips_streets.png` now shows **2 of 3 — Accept an
entry** while the Streets step is open, which is the point of the fix. This supersedes the
"3 of 3 on Streets" claim in `CP5.4.followup.report.md`; the 3-of-3 visual now comes only from the
fake-snapshot probe (`cp54_probe`), which publishes explicit flags.

### Docs validation (`CONTROLS.md`)

Checked against the code, not the design text:

- Escape: `CommunityRoot.handle_input` routes `ui_cancel` to `ToolService.cancel()` →
  `CommunityPlannerSession.cancel()` = gesture → step → discard offer → close (draft kept). The
  planner row now says the next `Esc` closes the planner and keeps a draft, and the notes say `Esc`
  never puts the planner tool away.
- Rotation: `R`, `,`, `.` are handled only by `PlaceBuildingTool` (`KEY_R`, `KEY_COMMA`,
  `KEY_PERIOD`); the planner tool has no `handle_key`, so they are inert there. The note now says so
  and points at `Ctrl` instead.
- `Ctrl` = angle lock and `Shift` = snap off: `PolygonDrawController` sets `angle_locked` from
  `ctrl_pressed` and `snap_disabled` from `shift_pressed`; the table already matched.
- `[` / `]` lot brush: `LotEditModule._on_key` steps `brush_width`; the table already matched.

### Commands

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 496 scripts, 0 parse failures` |
| `bash scripts/test.sh cp54_hud_polish` | **0** | `tests: 391 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 157 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 857 assertions, 0 failures` |
| `godot -s ui/community/dev/cp54_followup_probe.gd` | **0** | `PROBE PASS`, 23 checks, 0 `SCRIPT ERROR` |

No full-suite run (integrator owns it). No git mutations.

### Limitation

The real session still publishes no entry/pattern acceptance, so tip 2 now correctly stays until the
player accepts an entry (or skips). Closing that gap needs the session to publish `entry_accepted` /
`pattern_chosen` (CR-5.4-A, lane P); the tips already prefer those fields when they appear.
