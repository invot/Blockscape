## CP5.4 — HUD polish, onboarding and player docs (lane H)

- Files created:
  - `ui/community/planner_tips.gd` (+ `.uid`) — dismissible three-tip first-run sequence.
  - `ui/community/dev/cp54_probe.gd`, `ui/community/dev/cp54_probe_body.gd` (+ `.uid`) —
    windowed proof over the real `Main` scene and the real HUD host.
  - `docs/community-planner/PLAYER-GUIDE.md` — one page, four release-scenario walkthroughs.
  - `tests/test_cp54_hud_polish.gd` (+ `.uid`).
- Files edited (all in the grant):
  - `ui/community/community_planner_hud.gd`
  - `ui/community/planner_param_row.gd`
  - `ui/community/planner_pattern_card.gd`
  - `ui/community/planner_step_panel.gd`
  - `CONTROLS.md` (new Community Planner section, verbatim DESIGN §3 table)

### Commands run (repo root)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 494 scripts, 0 parse failures` (retry; see gate note) |
| `bash scripts/test.sh cp54_hud_polish` | **0** | `tests: 364 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 157 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `tests: 637 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 855 assertions, 0 failures` |
| `bash scripts/test.sh` (one run, kept) | **1** | `tests: 47252 assertions, 84 failures` — all in other Wave-5 lanes' suites |
| Godot `-s ui/community/dev/cp54_probe.gd` | **0** | `PROBE PASS cp54_hud_polish`, 51 checks, 6 screenshots |

Gate note: the first `check.sh` run failed on 10 **lane P in-flight** files
(`generation/PresetLibrary.gd:633`, `pipeline/PlanEvaluator.gd:639`, `pipeline/PreviewPipeline.gd`,
`preview/dev/planner_overlay_probe.gd`, `tests/test_cp22/32/34/36/45/55*`). None is in this grant.
Retried once after those edits landed: green at 494 scripts. Full-suite failures are
`test_cp22_preview.gd` (2), `test_cp51_revise.gd` (8), `test_cp55_invariants.gd` (74) — all lane P
CP5.1/CP5.3/CP5.5. `test_cp54_hud_polish.gd` in that same run: 364/0. Not rerun, per the
integrator's note that CP5.5's fuzz suite makes the full gate a ~10-minute integrator check.

### What changed

- **First-run tips** (`PlannerTips`): one side panel, one tip at a time, "1 of 3 … 3 of 3".
  It advances on snapshot state only: the tip step's `done` flag, `area_closed` /
  `entry_accepted` / `entries_accepted` / `pattern_chosen`, `counts.area_m2` / `counts.street_m`,
  or the player moving past that step. Dismissal (`Skip tips`) is remembered **for the session**
  in a static store, so close/reopen inside one app run does not replay. The panel is
  `MOUSE_FILTER_IGNORE` with one STOP button — no scrim, no modal, no key capture.
- **Tooltips**: every planner button now has one; shortcut controls name the key
  (`Undo (Ctrl+Z)`, `Redo (Ctrl+Shift+Z)`, `Discard (Esc)`, `Commit (Enter)`, context
  `Delete (Del)`), the lot brush names `[` / `]`, and a parameter without a hint gets a real
  fallback instead of an empty tooltip. Icon buttons had `FOCUS_NONE` forced by `IconButton._ready`;
  the planner restores `FOCUS_ALL` after build so they are reachable.
- **Keyboard order**: `CommunityPlannerHud.get_focus_order()` walks the visible, enabled controls
  top-to-bottom / left-to-right (quote pill → step rail → tips → header → step controls → presets →
  name → settings → advanced → vary → pattern cards → issue fixes → footer), and
  `focus_next`/`focus_previous` are wired to that order with wrap-around. Rebuilt on every
  snapshot, step change, advanced toggle and modal open/close.
- **Issue chips**: a sentence with a verb fix — `"3 lots are narrower than 9 m."` + `Merge them`.
  Standalone counts of 4+ digits are grouped (`12,000`), decimals untouched; the severity is
  carried by the icon and the existing Blocking/Advisory headings. Descriptor fixes keep the
  session's own label.
- **Layout at 720p**: presets without thumbnail polylines render as 28 px label-only cards
  (`PlannerPatternCard.set_compact`), and the pattern scroll floor is the 84 px card. At 720p the
  bottom panel now needs 258 px (hint 370, rail ends 368, panel 398–656); pattern cards and the
  footer stay inside it.
- **Reduced motion**: tips fade 0.18 s normally; with reduced motion there is no tween and the
  tip is opaque at once. The default reads the read-only project setting
  `blockscape/accessibility/reduced_motion` (absent = full motion); `set_reduced_motion()` is the
  explicit override.
- **Docs**: `CONTROLS.md` has a Community Planner section whose key table is DESIGN §3 verbatim.
  `PLAYER-GUIDE.md` is one page: before-you-start, then the four DESIGN §13 scenarios as
  player walkthroughs (first neighbourhood + undo/redo, alleys and garages, zones/paths/save-reload,
  revise/neighbours).

### Interface handoffs (names and signatures for later prompts)

```gdscript
# ui/community/planner_tips.gd
class_name PlannerTips extends GlassPanel
signal dismissed()
func apply_snapshot(snapshot: Dictionary) -> void
static func completion(snapshot: Dictionary) -> Array[bool]   # one flag per tip, in order
func get_tip_id() -> StringName
func get_tip_index() -> int
func get_tip_count() -> int                              # 3
func get_progress_text() -> String                       # "1 of 3"
func get_done_count() -> int
func is_dismissed() -> bool
func is_fade_running() -> bool
func dismiss() -> void
func reset() -> void
func set_reduced_motion(value: bool) -> void
func is_reduced_motion() -> bool
func layout_for_size(viewport: Vector2, at: Vector2) -> void
static func is_dismissed_for_session(key: String = SESSION_KEY) -> bool
static func remember_dismissed(key: String = SESSION_KEY) -> void
static func reset_session_memory() -> void

# ui/community/community_planner_hud.gd (additive)
func get_tips() -> PlannerTips
func set_reduced_motion(value: bool) -> void
func is_reduced_motion() -> bool
func get_focus_order() -> Array[Control]
static func issue_sentence(issue: Dictionary) -> String
static func issue_fix_label(issue: Dictionary) -> String
static func grouped_digits(text: String) -> String

# ui/community/planner_pattern_card.gd (additive)
func set_compact(value: bool) -> void
func is_compact() -> bool
```

Snapshot keys read (all optional; a snapshot without them behaves as before): `active`, `step`,
`steps[].done`, `area_closed`, `entry_accepted`, `entries_accepted`, `entries`, `pattern_chosen`,
`counts.area_m2`, `counts.street_m`. No frozen name, parameter or return type changed.

### Visual evidence (windowed, real Main + real HUD host)

`agent-runs/community-planner/wave-5/evidence/` (probe log `cp54_probe.log`):

| Shot | What it shows |
|---|---|
| `cp54_720p_tips_area.png` | 1 of 3 "Draw an area" under the quote pill, Skip tips, map clear; Area step |
| `cp54_720p_tips_access.png` | 2 of 3 "Accept an entry" after the area closed; Access controls right |
| `cp54_720p_tips_streets.png` | 3 of 3 "Pick a pattern"; compact Classic preset, four pattern cards, footer inside the dock |
| `cp54_720p_commit_modal.png` | Review + commit confirmation with the sentence chip and `Merge them`; modal inside 720p |
| `cp54_1080p_streets.png` | same shell at 1920×1080 |
| `cp54_720p_reduced_motion.png` | tips shown with reduced motion (opaque, no tween) |

Probe assertions: tips advance at each snapshot change; tips cover < 1/8 of the screen and are not
a modal; every visible button has a tooltip (14/20/12/15 per surface); every `focus_next` resolves
(including the open modal); panels on screen and the footer/pattern cards inside the bottom panel
at 1280×720, 1920×1080 and 2560×1440.

**Limitations, stated plainly:**
- The planner session is a probe double bound to the real HUD host. The **integrated P → Commit run
  with a live plan, treasury and undo** remains the integrator's windowed check.
- 2560×1440 was asserted through `layout_for_size`; the window itself caps at the display, so only
  1280×720 and 1920×1080 were captured as images.
- Tip completion is derived from generic snapshot state. Without an explicit flag a tip can stay
  until the step changes; the real session publishes `steps[].done`, so this tracks correctly.

### Proposed contract requests (for the integrator; `docs/CONTRACT-REQUESTS.md` not edited)

**CR-5.4-A — publish explicit first-run progress (additive snapshot keys).**
- Requested by: lane H (CP5.4), caller `PlannerTips.completion()`.
- Why: tips currently infer `area_closed` / `entry_accepted` / `pattern_chosen` from `steps[].done`,
  counts and step order. An explicit flag makes the sequence exact even when the player jumps steps.
- Proposed keys (no signature change): `tips` → `{area: bool, entry: bool, pattern: bool}`, or the
  three flat booleans already read today.
- Fallback used meanwhile: `steps[].done` + counts + step order, all optional.
- Blocks: nothing.

**CR-5.4-B — a HUD preference store for reduced motion and tip dismissal.**
- Requested by: lane H (CP5.4), callers `PlannerTips._prefers_reduced_motion()` and `dismiss()`.
- Why: "remember dismissal in settings if a settings store exists" — none exists. Reduced motion is
  only a read-only ProjectSettings key (`blockscape/accessibility/reduced_motion`, default false),
  and dismissal lives for the app session only.
- Proposed: a small settings provider (`&"ui_settings"`) with `get_bool(key, default)` /
  `set_bool(key, value)` persisted through `SaveService`, keys `ui.reduced_motion`,
  `planner.tips_dismissed`.
- Fallback used meanwhile: static session memory + the project setting.
- Blocks: nothing (documented in the player guide as session-only).

### Known gaps / remaining work

- Integrated windowed P-to-Commit with the live session — integrator.
- No settings store, so tip dismissal does not survive an app restart (CR-5.4-B).
- The three tips are English copy like the rest of the HUD; no localisation existed to hook into.
- The probe log shows lane P's `CommunityRoot._ready` error (`Nonexistent function 'new'`) while
  CP5.3 was mid-edit; the host still mounts. Not this lane's file.
- No git operations were run; only `git status` for this report. No files outside the grant touched.
