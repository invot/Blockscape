# CP1.5 — Community Planner HUD shell (lane H)

## Summary

The planner's pearl-glass HUD is implemented as a pure presenter of the DESIGN.md §11
snapshot, behind `CommunityPlannerHudHost` on the frozen key `&"community_planner_hud"`.
Every intent is one named `request_planner_action` call; nothing in `ui/community/**`
imports `systems/` or `data/`, and no file outside the grant was edited.

## Files created (grant: `ui/community/**`, `tests/test_cp15_hud.gd`)

- `ui/community/community_planner_hud_host.gd` — `CommunityPlannerHudHost` (CanvasLayer)
- `ui/community/community_planner_hud.gd` — `CommunityPlannerHud` (Control, the shell)
- `ui/community/planner_step_rail.gd` — `PlannerStepRail` (six chips, number/icon/label, states)
- `ui/community/planner_param_row.gd` — `PlannerParamRow` (generic ToolOption-shaped row)
- `ui/community/planner_pattern_card.gd` — `PlannerPatternCard` (thumbnail from snapshot polylines)
- `ui/community/dev/planner_hud_probe.gd`, `ui/community/dev/planner_hud_probe_body.gd` — windowed probe
- `tests/test_cp15_hud.gd` — CP1.5 suite
- `.uid` sidecars for all of the above (engine-generated)

**Files edited:** none outside the grant. `ui/HUDRoot.gd` was not touched.
`planner_param_row.gd`, `planner_pattern_card.gd` and `planner_step_rail.gd` were already
tracked by the integrator's mid-wave commit `e7ae5e0`; the first two carry the final styling
edits as working-tree modifications. No git state was changed by this task.

## Commands run (real output, exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/test.sh cp15_hud` | **0** | `test_cp15_hud.gd 253 assertions, 0 failures` |
| `bash scripts/check.sh` (first run) | 1 | `check: 403 scripts, 7 parse failures`, all in `systems/community/generation/**` (`StreetSynth.gd`, `StreetGraph.gd`, `PathSynth.gd`, four `street_patterns/*.gd`) — CP1.3 writes in flight, not this lane |
| `bash scripts/check.sh` (retry, after 20 s) | **0** | `check: 404 scripts, 0 parse failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 714 assertions, 0 failures` |
| `bash scripts/test.sh` (full) | 1 | `tests: 41503 assertions, 4 failures` — all `test_cp13_street_synth.gd` (`collector keys are structural`, four patterns). `test_cp15_hud.gd 253 assertions, 0 failures` inside the same run |
| windowed probe (below) | **0** | `PROBE OK: 2 captures` |

The full-suite failure is CP1.3's own test against its own generator (a `g:collector:e1-c:0`
key appears/disappears with lot width). Nothing in lane H participates. Retried once; still
CP1.3-only.

## Interface handoffs (names and signatures created here)

```gdscript
class_name CommunityPlannerHudHost extends CanvasLayer
const SERVICE_KEY := &"community_planner_hud"
const HUD_LAYER := 10
static func find_registered() -> CommunityPlannerHudHost
static func ensure(anchor: Node = null) -> CommunityPlannerHudHost
static func ensure_for_session(session: Object) -> bool        # CP2.1 mount point
static func logical_size(visible: Vector2, canvas_scale: Vector2) -> Vector2
func bind_session(session: Object) -> bool                     # refuses without the signal
func unbind_session() -> void
func get_session() -> Object
func is_bound() -> bool
func get_hud() -> CommunityPlannerHud
func refresh() -> void
func submit(action: StringName, payload: Dictionary = {}) -> bool
func layout_for_size(viewport_size: Vector2) -> void
signal session_bound(session: Object)
signal session_unbound()
```

`bind_session` requires `get_planner_snapshot()`, `request_planner_action()` **and** the
`planner_state_changed` signal; anything else is refused and the host stays inert (hidden,
no input). Binding a second session disconnects the first. The host ends the session on an
accepted `discard`, or when a snapshot publishes `active = false`.

`ui/community/community_planner_hud.gd` public surface (later prompts bind against these):
`apply_snapshot(dict)`, `set_status(text, tone)`, `set_input_enabled(bool)`,
`handle_shortcut(event) -> bool`, `layout_for_size(vec2)`, `get_panels()`,
`get_param_row(id)`, `get_param_control(id)`, `get_pattern_card(id)`, `get_step_rail()`,
`get_issue_fix_button(code)`, `get_context_action_button(action)`, `open_context_menu()`,
`get_undo_button()/get_redo_button()/get_commit_button()/get_discard_button()`,
`get_modal_confirm_button()/get_modal_cancel_button()`, plus the text accessors the suite uses.

Intents emitted, exactly as DESIGN.md §11 names them:

| Intent | Payload |
|---|---|
| `select_step` | `{step: StringName}` |
| `set_param` | `{id: StringName, value: Variant}` (select values are `StringName`) |
| `select_pattern` | `{pattern: StringName}` |
| `vary_seed` | `{}` |
| `undo` / `redo` | `{}` |
| `commit` | `{}` (asks the session for the quote) |
| `confirm_commit` | `{quote_revision: int}` |
| `discard` | `{}` |
| `request_close` | `{}` (Esc) |
| `context_action` | `{action: StringName, key: StringName}` |
| `fix_issue` | `{code: StringName, target_key: StringName}` |

Snapshot keys read: `active`, `step`, `steps` (`id/label/enabled/done`), `params`,
`param_specs` (ToolOption dicts, int or name `kind`), `patterns` (`id/label/preview` as a
`PackedVector2Array` or an array of polylines), `pattern` (falls back to `params.pattern`),
`counts` (`lots/homes/gaps/street_m/alley_m/path_m/area_m2`), `quote`
(`items[{label,cents}]`, `total_cents`, `balance_after_cents`, `revision`), `issues`
(`code/severity/reason/target_key|target_id|target/fix`), `hint`, `can_undo`, `can_redo`,
`can_commit`, `dirty`, `is_revision`, `seed`, `name`, `selection` (`kind/key/label/rows`),
`commit_confirm` (`items`, `balance_after_cents`, `advisories`, `quote_revision`).
Missing keys degrade to empty/false; an unknown key is ignored.

Money is `int` cents end to end and formatted only through `HudFormat.format_money`
(the one core formatter). No float money, no JSON, no save path.

## Visual evidence (windowed, real Vulkan/Forward+)

```
"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/planner_hud_probe.gd
    exit 0 · PROBE bound=true · PROBE OK: 2 captures
```

The probe binds a fake session over a bright-sky / dark-terrain backdrop, disables the canvas
stretch so design units equal physical pixels, and captures one frame per acceptance size:

- `agent-runs/community-planner/wave-1/evidence/cp15_hud_1280x720.png` (1280×720)
- `agent-runs/community-planner/wave-1/evidence/cp15_hud_2560x1440.png` (2560×1440)

Observed at 1280×720: step rail `(0,64) 184×272` with Area/Access marked done (check glyph)
and the active Streets chip in ink; quote pill `(480,8) 320×58` reading `§ 16,745` and
`Balance after § 83,255`; counts row `(353,72) 575×28`; hint strip `(0,476) 1280×28`; bottom
panel `(0,502) 1280×218` with Settings (slider/select/toggle), Pattern (three cards, the picked
one in ink), Issues (gold info "Advisory", red X "Blocking" — words, not colour alone, plus Fix),
undo/redo, Discard and Commit. At 2560×1440 the same five panels lay out at the full size with
the centre and the world band clear. Both screenshots read cleanly: dark ink and 10 px captions
on pearl, pattern labels whole on their own fill, no overlapping chrome.

One intentional layer decision: `HUD_LAYER = 10`, the district HUD's band, mounted as a later
sibling so the planner draws above the district chrome and the district HUD is never hidden.
This is a lane-H choice, not a frozen value; the integrator may want a named band next to
`HUDRoot.Z_*` at the gate.

## Contract requests

**None.** No frozen name, parameter or return type was changed. Two observations for the
integrator (documentation only, no signature change):

1. `planner_state_changed` is treated as required for binding (the prompt says "checks
   … and the planner_state_changed signal"); a session without it is refused, unlike the
   creator host which warns and binds. CP2.1 must declare the signal.
2. The HUD accepts `target_key`, `target_id` or `target` on an issue, matching skills/01 §13.4,
   and both `pattern` and `params.pattern` for the picked card. No producer needs to change.

## Remaining work and prioritized follow-ups

1. **CP2.1 — mount and feed the host.** Nothing mounts it yet (HUDRoot is out of grant). Call
   `CommunityPlannerHudHost.ensure_for_session(session)` on open, publish the §11 keys, declare
   `signal planner_state_changed`, and keep `active = false` after close so the shell hides.
2. **CP2.2 / CP4.1 — publish the commit surface.** Until `quote.items`, `balance_after_cents`,
   `commit_confirm.quote_revision` and `commit_confirm.advisories` exist, Commit emits `commit`
   and opens no confirm modal by design. The `commit` → `confirm_commit` round trip is tested
   with exactly those keys.
3. **CP1.3 / CP1.4 — pattern previews.** `patterns[].preview` is drawn as-is (single polyline or
   an array of polylines, any scale). Four cards with real street previews are a one-key change,
   no UI edit.
4. **Integrator — integrated windowed gate.** This probe's fake session is not the district. The
   wave gate still needs the real district + `CommunityRoot` over the live world at 1280×720 and
   2560×1440, checking that a drag between panels still orbits the camera with the planner open.
5. **Lane H polish (later).** Pattern thumbnails are literal polylines; a lily-pad style preview
   would read better. The step rail is six chips because Review is the commit surface, not a
   step; if CP2.1 publishes seven steps the rail renders seven without a UI edit.

## Known gaps (honest list)

- The windowed run used a fake session and a stand-in backdrop, not the district; the integrated
  windowed check is the integrator's (see follow-up 4).
- `Esc` sends `request_close` when no modal/menu is open; "cancel gesture, then leave the step,
  then offer discard" is the session's decision (the HUD cannot see a gesture).
- The `Vary` key is not bound: DESIGN.md §3's planner key table does not assign one, so the
  button only names its action.
- The full headless suite is red on CP1.3's `test_cp13_street_synth.gd` only (4 assertions);
  `scripts/check.sh`, `scripts/test.sh cp15_hud` and `scripts/test.sh architecture` are green.
