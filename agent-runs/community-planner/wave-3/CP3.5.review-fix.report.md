# CP3.5 review-fix — one authoritative intent result, no silent retry

- **Outcome:** PASS. The host no longer retries a refused `set_param` through a void
  `set_option`; the session's `request_planner_action` result is the only answer, a refusal is
  shown in the HUD, and one click can no longer apply twice. Fake-refusal and real
  `ToolOptionsBar` hidden/restore regressions are in the CP3.5 suite.
- **Files:** `ui/community/community_planner_hud_host.gd`,
  `ui/community/community_planner_hud.gd` (comment only), `tests/test_cp35_hud_panels.gd`.
  **No git mutations.**

## What changed

### `CommunityPlannerHudHost.submit()` — one call, one result

- Removed `_forward_step_option()` entirely. A refused intent is now a clean `false`; the host
  never calls `set_option`, so a module edit cannot be applied twice (once by the refusal path and
  once by the session's own retry).
- The documented action and payload are unchanged: step-owned controls still send
  `set_param {id, key, value}`; the host passes them through untouched.
- A refusal sets the HUD status (`"That setting is not available yet."` for `set_param`,
  `"That action is not available right now."` otherwise, tone 2) and refreshes the last snapshot,
  so the hint strip states the refusal and the control snaps back to the session's value.
- `STEP_OPTION_IDS` stays as the documented list of step-owned ids, now described as waiting on
  CR-A rather than as a fallback trigger.

### Tests (`tests/test_cp35_hud_panels.gd`, 161 → 173 assertions)

- `test_refused_step_option_is_reported_not_retried`: a slider move on a refusing session sends
  **exactly one** `set_param` with the documented payload, calls `set_option` **zero** times,
  leaves the snapshot unchanged, shows the refusal in `get_status_text()`, and a direct
  `host.submit()` returns `false` without a retry.
- `test_real_hud_hides_the_tool_options_bar_while_bound`: instantiates the real `HUDRoot.tscn`,
  mounts a `ToolOptionsBar`, binds the real host, and asserts the bar is hidden on bind, is
  re-hidden if lane I shows it again, and is released (not re-hidden) after unbind.

## Commands and real results

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `173 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `302 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `625 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `228 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `787 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp35_probe.gd` | **0** | `steps=6 captures=7 failures=0`, `CP35 PROBE OK` |

`grep -rn "set_option\|_forward_step_option" ui/community` returns nothing: the fallback is gone
from the HUD layer.

## Behaviour change to expect

Until CR-A lands, the step-owned controls (Access mode, Accept all, brush width, gap width/kind,
zone category and zone parameters) are **refused by the real session** and the HUD says
"That setting is not available yet." They no longer appear to work through `set_option`. That is
the intended review outcome: the session lane owns the routing, and the HUD no longer guesses.

## Handoff

- **CR-A (session lane):** route an unknown `set_param` key to the active `PlanEditModule` and
  publish `step_options`; when it lands, these controls start succeeding with no HUD change.
- **CR-B (session lane):** publish `access_suggestions`, `zone_categories`, `zone_params` so the
  HUD's fallbacks can be removed.
- The windowed probe still walks all six steps with the real session and confirms
  `tool_bar=false` on every step and `tool_bar_after_unbind=true`.
