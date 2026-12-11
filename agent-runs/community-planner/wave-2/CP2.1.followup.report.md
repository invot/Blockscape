# CP2.1 follow-up — HUDRoot mounts the planner (P1/P2/P4): report

- **Outcome:** PASS. `HUDRoot` mounts/reuses the planner host, docks it, hides the district
  drawer while the planner is open, and the real `Main` now shows the planner on `P`.
- **Tree:** `main`, shared checkout, no branch/commit/tag/stash/checkout. Writes: `ui/HUDRoot.gd`
  (granted by this handoff), plus two files in the original CP2.1 grant that the new real-shell
  test exposed: `systems/community/CommunityPlannerSession.gd` and `tests/test_cp21_session.gd`
  (and `systems/community/CommunityRoot.gd` for the `P` dispatch fix below). No other file touched.

## What changed

### `ui/HUDRoot.gd`

- `_build_community_planner_host()` runs in `_ready()` beside the creator host: reuses a host
  another lane registered under `&"community_planner_hud"`, otherwise
  `CommunityPlannerHudHost.ensure(_building_creator_anchor())` — mounted under `Main`, outside the
  district `CanvasLayer`. `_owns_community_planner_host` decides cleanup; `_exit_tree()` disconnects
  both host signals and `queue_free()`s only a host this root mounted.
- `get_community_planner_host()` and `open_community_planner(session) -> bool` (bind + inset), mirroring
  the Building Creator accessors. The planner is still reached only through ServiceLocator.
- `_apply_planner_inset()` calls `host.get_hud().set_bottom_inset(BAR_HEIGHT)` (`BottomBar.HEIGHT`,
  40 px), so the shell docks above the district bar (CP1.5's inset API).
- `session_bound` / `session_unbound`: the district drawer is closed on bind (CP1.5's ghosting) and
  restored to its prior open state on unbind. `_on_ui_mode_changed` and the same-mode toggle in
  `_on_mode_requested` never reopen it underneath a bound planner.
- `owns_history_shortcuts()` now includes a bound planner, and `_unhandled_input()` forwards
  Ctrl+Z / Ctrl+Shift+Z to the planner session (`request_planner_action(&"undo"/&"redo")`) instead
  of leaving them dead behind the early return. The district stack is never unwound while the
  planner is open.

### `systems/community/CommunityRoot.gd` (P dispatch, found by the real-shell test)

`handle_input()` now evaluates the `P` shortcut **before** the `&"interaction"` stand-down. It is a
mode-gated keyboard shortcut, not pointer handling: lane I's `InteractionController` only forwards
keys to an *already active* tool, so the fallback's old ordering made `P` dead in the real shell.
Outside Community mode the shortcut returns `false` before consuming, so RoadTool keeps `P` and no
input map changed.

### `systems/community/CommunityPlannerSession.gd` (HUD rendering bug, found by the real host)

`params` is now keyed by `StringName` (the HUD reads rows by `StringName` id) and `setbacks_m`
(a `Vector3`) is no longer emitted as a slider spec — the three scalar setbacks replace it. Before
this, the real `CommunityPlannerHud` logged three `Nonexistent 'float' constructor` script errors
per refresh (`PlannerParamRow.set_value` on a null/vector value). Snapshot shape is otherwise
unchanged.

## Test evidence (real output)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 431 scripts, 0 parse failures` |
| `bash scripts/test.sh cp21_session` | **0** | `test_cp21_session.gd 192 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `test_cp15_hud.gd 302 assertions, 0 failures` |
| `bash scripts/test.sh cp01_baseline` | **0** | `test_cp01_baseline.gd 41 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 759 assertions, 0 failures` |
| `bash scripts/test.sh` | **0** | `tests: 43552 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --headless --path . --quit-after 30` | **0** | boots; 0 `SCRIPT ERROR` / parse errors |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/planner_hud_probe.gd` | **0** | `PROBE district=true hud=true bound=true` · `panels=5` · `PROBE OK: 2 captures` |

One earlier whole-suite attempt flaked: exit 1, output stopped after `test_hud.gd` with no summary
(no failing assertion printed); `test_hud_binding` passes alone, and the retry above is green. Recorded
for the integrator; no CP2.1 test failed in any run.

New assertions (`tests/test_cp21_session.gd`, now 192):

- `test_hud_root_mounts_and_docks_the_real_planner` — spawns the real `Main.tscn`:
  `&"community_planner_hud"` exists at boot (HUDRoot mounted it), starts unbound/hidden in the
  district band; `P` opens the planner on the normal Main; the host is bound, visible, the drawer
  closes, `owns_history_shortcuts()` is true, and the inset is exactly `HUDRoot.BAR_HEIGHT`;
  a live gesture is cancelled by Esc through lane I's `InteractionController`; an edit lands,
  Ctrl+Z through `HUDRoot._unhandled_input()` reaches the planner history (undo then redo);
  `request_close()` hides the shell, restores the drawer and returns history to the district.
- `test_hud_root_leaves_ordinary_modes_unchanged` — in Build mode the planner host stays hidden,
  the drawer opens normally, `owns_history_shortcuts()` is false, and the planner action does not bind.
- `test_param_specs_have_values_the_hud_can_render` — every spec's `params` value is present by
  `StringName`; slider/stepper values are numeric, toggles are bool.

## Windowed evidence (viewed)

`agent-runs/community-planner/wave-1/evidence/cp15_hud_over_district_1280x720.png` (regenerated by the
probe over the real `Main` with HUDRoot's host doing the binding): the planner shell is visible over
the real terrain and boundary — step rail Area/Access/Streets/Lots/Gaps & Alleys/Zones, quote pill,
counts, hint strip, Streets panel with four pattern cards and issues, Discard/Commit — the district
drawer is gone, and the district bottom bar (modes, zoning, treasury, date) is fully visible.
The 2560×1440 capture shows the same five panels. The probe uses a fake session; the real session is
covered by the headless test above.

Both evidence PNGs are tracked and now show `M` in `git status` (the probe rewrites them). No git
operation was used to revert them; the integrator may `git checkout --` them or keep the regenerated
frames.

## Notes / remaining

1. **Esc semantics in the real shell:** lane I's `InteractionController` owns `ui_cancel`; with a live
   gesture it calls `ToolService.cancel()` (planner gesture cancel), otherwise it deactivates the tool,
   which keeps the modified plan as a draft. The session's step-by-step cascade still answers
   `session.cancel()` / the HUD path; the deep cascade inside `InteractionController` is lane I's call
   (Wave 3 / CP3.1), not changed here.
2. **Pointer:** `InteractionController` already forwards pointer events to the active tool, so the Area
   module will receive them once Wave 3 lands; no InteractionController edit was needed.
3. **CP2.2 predelete bug (unchanged):** `PreviewPipeline._notification(NOTIFICATION_PREDELETE)` still
   logs `SCRIPT ERROR: … 'shutdown' … null instance` when its driver is freed in production. CP2.1
   avoids it in tests (fake pipeline) and calls `shutdown()` on teardown.
4. **Contract requests:** none. `HUDRoot` calls only `CommunityPlannerHudHost`'s frozen surface
   (`ensure`, `bind_session`, `get_hud`, `set_bottom_inset`) and the session's frozen §14 surface.
5. **P4 windowed P/Esc remains the integrator's:** press `P` in Community mode on a windowed district
   → shell appears docked above the bar with Area selected; press `Esc` → gesture, then leave; any
   edit is kept as a draft; switch to Build → `P` still cycles RoadTool's profile.
