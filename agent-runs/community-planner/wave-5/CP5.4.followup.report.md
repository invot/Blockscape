## CP5.4 follow-up — real-session tips, Skip persistence, reduced motion (lane H)

Scope: exercise the tip milestones against the **real mounted `Main` + `CommunityRoot` session +
real HUD host** (no probe double), prove Skip survives a host rebuild inside the app session, prove
reduced motion settles immediately, and capture a clean 720p run with zero script errors.
Session-only preferences kept; no new `SaveService` provider. No git mutations.

- Files edited (grant):
  - `ui/community/community_planner_hud.gd` — the bottom panel's body now scrolls inside a bounded
    panel (`ContentScroll`), header and footer stay outside it.
  - `tests/test_cp54_hud_polish.gd` — new `test_tips_follow_the_real_session_milestones`.
- Files created:
  - `ui/community/dev/cp54_followup_probe.gd`, `ui/community/dev/cp54_followup_probe_body.gd`
    (+ `.uid`) — windowed proof over the real session.
  - `agent-runs/community-planner/wave-5/cp54_followup_probe.log`, `cp54_followup_check.log`.

### Real-session milestone mapping (what the session publishes today)

| Tip | Real trigger observed | Evidence |
|---|---|---|
| 1 → 2 | `steps[0].done == true` after `load_plan` of a closed boundary | probe check + `cp54_followup_720p_tips_access.png` |
| 2 → 3 | step order: `select_step("streets")` moves past Access | probe check + `cp54_followup_720p_tips_streets.png` |
| 3 retired | step order: `select_step("lots")` moves past Streets | probe check |

`pattern_chosen` / `entry_accepted` are not published by the session yet, so the sequence relies on
`steps[].done` and step order — exactly the fallback recorded as CR-5.4-A. `select_pattern("curving")`
was still exercised on the real session (it succeeds) even though it does not move the tip.

### Skip and reduced motion

- Skip: `tips.dismiss()` → `PlannerTips.is_dismissed_for_session()` true; the host is freed and
  `CommunityPlannerHudHost.ensure_for_session(session)` rebuilds it; the new host's tips are hidden.
  Headless test asserts the same path.
- Reduced motion: after `set_reduced_motion(true)` and a real `refresh()`, the tip is visible,
  `is_fade_running()` is false and `modulate.a == 1.0` immediately. No tween is created.

### 720p fix found by the real session

The probe double's Streets step (one preset, one slider) fit; the real session's (five presets,
four sliders, patterns, issues) overflowed the 258 px panel and pushed the footer over the district
bar. The body is now a `ScrollContainer` (`ContentScroll`, vertical auto, `MOUSE_FILTER_PASS` for the
wheel) with the header and footer outside it, so the panel stays bounded and the footer docked at
every step. This supersedes the fixed 258 px figure in `CP5.4.report.md`.

### Commands run

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 496 scripts, 0 parse failures` |
| `bash scripts/test.sh cp54_hud_polish` | **0** | `tests: 384 assertions, 0 failures` (20 new) |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 157 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 857 assertions, 0 failures` |
| `godot -s ui/community/dev/cp54_followup_probe.gd` | **0** | `PROBE PASS cp54_followup_real_session`, 23 checks, 4 shots, **0 `SCRIPT ERROR` lines** |

No full-suite run (integrator owns it; CP5.5's fuzz suite makes it ~10 minutes).

### Visual evidence

`agent-runs/community-planner/wave-5/evidence/`:

| Shot | What it shows |
|---|---|
| `cp54_followup_720p_tips_area.png` | real session, first run, 1 of 3 |
| `cp54_followup_720p_tips_access.png` | 2 of 3 after the real closed plan loaded; real counts `1,600 m²` |
| `cp54_followup_720p_tips_streets.png` | 3 of 3; five real presets, four sliders, pattern cards, footer docked inside the panel |
| `cp54_followup_720p_reduced_motion.png` | 2 of 3 with reduced motion, opaque immediately |

### Limitations

- The fixture's 40 × 40 m plan makes the real gates report blocking boundary issues in the preview
  (`Boundary needs three non-collinear points`, `The area crosses itself`) while counts still show
  1,600 m² and 11 lots. That is lane P's preview/gate output on a loaded fixture, not HUD state; the
  tips and layout assertions do not depend on it. Commit was not exercised.
- 2560 × 1440 was not re-shot; the earlier probe's layout assertions still cover it.
- Session-only preferences are unchanged: no SaveService provider was added, so Skip still does not
  survive an app restart (CR-5.4-B remains open).
