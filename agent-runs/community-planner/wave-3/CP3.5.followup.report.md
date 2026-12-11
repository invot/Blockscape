# CP3.5 follow-up — planner-bound tool bar suppression + clean windowed evidence

- **Outcome:** PASS. The ghosted Plan Community / Entry controls are gone while the planner is
  open, the bar comes back when the planner closes, and the six-step windowed walk now runs on a
  valid 3,600 m² plan with clean captures.
- **Grant used:** `ui/HUDRoot.gd` (suppression/restoration only) plus HUD files
  (`ui/community/community_planner_hud.gd`, `ui/community/dev/cp35_probe_body.gd`). No session,
  systems, tests or flyout files were touched. **No git mutations.**

## What changed

### `ui/HUDRoot.gd` — suppress `ToolOptionsBar` while a planner session is bound

- `_on_planner_bound()` now calls `_suppress_tool_options_bar()`; `_on_planner_unbound()` calls
  `_restore_tool_options_bar()`.
- Suppression remembers the bar's visibility at bind, hides it, and **hooks
  `visibility_changed`** so lane I re-showing the bar on tool activation cannot resurrect it while
  the planner is open. The hook is disconnected on restore.
- A bar mounted *after* the bind (lane I mounts a frame after `_ready`) is caught by
  `_on_child_entered_tree` and suppressed deferred, after its own `_ready` has run.
- Restore only shows the bar again if it was visible before the planner opened **and** a tool is
  still active (`ToolService.get_active_tool() != null`); closing the planner deactivates its tool,
  so an empty options bar is not left behind.

### `ui/community/community_planner_hud.gd` — no empty section captions

- `_sync_patterns()` hides the Pattern section unless the active step is Streets.
- `_sync_empty_state()` shows the Settings section only when at least one non-advanced row belongs
  to the active step, so Review/Access/Zones no longer show a bare "Settings" caption.

### `ui/community/dev/cp35_probe_body.gd` — clean evidence

- Fixture is now a closed **60 × 60 m plan (3,600 m²)**, above the 2,500 m² topology gate.
- Still opens with a normal `P` press through the real tree and walks the real rail chips.
- Captures `cp35_followup_<step>_1280x720.png` (the CP3.5 originals are left in place).
- Asserts `ToolOptionsBar` is not visible on every step, and prints its state before/after unbind.

## Commands and real results

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `161 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `302 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `625 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `228 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `787 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp35_probe.gd` | **0** | `steps=6 captures=7 failures=0`, `CP35 PROBE OK` |

**Race found and fixed during this follow-up.** The first probe run after the HUD change failed on
all seven steps (`tool options bar visible while the planner is bound`): lane I activates the
planner tool after the bind and re-shows its bar, so a one-shot hide at bind was not enough. The
`visibility_changed` hook was added for exactly that; the rerun is green on every step.

## Windowed evidence (viewed)

`agent-runs/community-planner/wave-3/evidence/cp35_followup_{area,access,streets,lots,gaps_alleys,zones,review}_1280x720.png`

- `p_opened=true bound=true drawer=true`; fixture `closed=true loaded=true`.
- Every step: `tool_bar=false`, `rail=true bar=true minimap=true`, dock ends at 680, district bar
  starts at 680.
- Review on the 3,600 m² plan: `13 lots · 13 homes · 0 gaps · 0 m street · 0 m alley · 0 m path ·
  3,600 m²`, `0 blocking · 1 advisory`, quote `$1,625`, advisory "No road entry: the planner
  proposes one." — a valid plan, not the old sub-2,500 m² blocking case.
- After unbind: `tool_bar_after_unbind=true` (tool still active in the probe's direct unbind), so
  restoration works.
- Visually confirmed: no faint Plan Community/Entry option row behind the glass, and no empty
  "Pattern"/"Settings" captions on Review or Area.

## Handoff / remaining

- CR-A and CR-B (session routing of step options, published `step_options`/`access_suggestions`/
  `zone_*`) are being handled separately by the session lane; nothing here depends on them.
- `CursorToolbar` (the bottom-left tool cursor strip) is intentionally left alone; it is not the
  options bar and does not overlap the planner panels.
- A headless regression test for suppression would live in `tests/` (outside this follow-up's
  grant); the windowed probe asserts it on every step meanwhile.
