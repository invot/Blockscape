## BC1.3 — Fix pass: report

- **Prompt:** `agent-runs/building-creator/wave-1/BC1.3.fix.prompt.txt`
- **Review:** `agent-runs/building-creator/wave-1/BC1.3.check.md`
- **Files edited:** `systems/building_editor/StudioViewInput.gd`, `tests/test_bc13_camera.gd`,
  `agent-runs/building-creator/wave-1/BC1.3.report.md` (corrections R1–R5). `StudioCamera.gd` was
  not changed by this pass; its line map in the report was corrected instead.
- **Files not touched:** `BuildingStudio.gd`, `BuildingStudio.tscn`, `project.godot`,
  `systems/interaction/RTSCamera3D.gd`, `docs/CONTRACT-REQUESTS.md`, every sibling lane file, and
  the user's uncommitted HUD work. No git command that changes files was run.
- **Contract requests:** none. No frozen name, signature, signal, autoload or input action changed.

### Item verdicts

| Item | Verdict | Evidence |
|---|---|---|
| **B1** auto-detected modal does not cancel a live capture | **FIXED** | `StudioViewInput.gd:479` `_watch_modals()` connects `SceneTree.node_added`/`node_removed` and each `Window.visibility_changed`; `:532` `_on_window_visibility_changed()` cancels the live capture when `:539` `_modal_window_open()` finds a visible exclusive Window. `:295-300` in `handle_pointer_button()` also cancels a live `Capture.TOOL` when `_modal_now()` is true at release, so a dialog that took the release cannot commit the stroke. A visible non-exclusive Window leaves the stroke alone. Test: `test_an_auto_detected_modal_ends_a_live_stroke` (`tests/test_bc13_camera.gd:661`). |
| **B2** `get_pointer_hit()` ignores GUI, modal and active state | **FIXED** | `StudioViewInput.gd:232` `get_pointer_hit()` now returns a no-hit with reason `&"no_pointer"`, `&"unbound"`, `&"inactive"`, `&"modal"`, `&"outside"` or `&"gui"` (the last from `:618` `_panel_owns_pointer()`, which covers `set_gui_blocked`, the host edge and `gui_owns()` of the hovered Control). The modal test is the same `_modal_now()` predicate (`:643`) that guards the input paths, so an auto-detected dialog blocks the hover too. `screen_to_plane(pos)` stays an explicit-point query. Test: `test_hover_stops_at_the_gui` (`tests/test_bc13_camera.gd:734`). |
| **B3** `is_bound()` does not validate the host | **FIXED** | `StudioViewInput.gd:115` `is_bound()` is `is_instance_valid(_host) and is_instance_valid(_viewport) and is_instance_valid(_camera)`; `host_to_viewport()`/`viewport_to_host()`/`_inside_host()`/`_panel_owns_pointer()`/`gui_owns()`/`_local_from_event()` use `is_instance_valid` instead of `== null`. A freed host makes the router inert instead of erroring. Test: `test_a_freed_host_unbinds_the_router` (`tests/test_bc13_camera.gd:793`). |
| **B5** `bind()` keeps stale session flags | **FIXED** | `StudioViewInput.gd:80-84`: `bind()` clears `_gui_blocked`, clears `_modal_open` and restores `_active = true` after `unbind()`. Test: `test_bind_clears_the_previous_session_flags` (`tests/test_bc13_camera.gd:828`). |
| **R1** report says `test_architecture.gd 477 assertions` | **FIXED (report)** | Real output: `test_architecture.gd 478 assertions, 0 failures`. The report's command table and its parallel-lane paragraph now say 478. |
| **R2** report says `29362 assertions` for the whole suite | **FIXED (report)** | The review measured 29363. The final fix-pass run reports `29561 assertions, 0 failures` (this lane +54 assertions over the review tree; sibling lanes the rest). The report records the review number, the fix-pass number and notes that the total moves while sibling lanes land. |
| **R3** report says "12 test methods" | **FIXED (report)** | 13 at review time, **17** now. The report lists `test_the_host_side_panel_is_gui_not_world` and the four new regression methods. |
| **R4** `StudioCamera` line references are 3 lines stale | **FIXED (report)** | The table now uses the real lines: `get_view_size :72`, `screen_to_plane :88`, `ray_plane_hit :98`, `zoom_by_at :125`, `pan_by_screen :148`, `frame_aabb :159`, `frame_rect :170`, `frame_points :178`, `top_view :188`, `oblique_view :194`, `set_orbit :201`. |
| **R5** "Cancellation ... a visible exclusive dialog" overstated | **FIXED** | The claim is now true in a stronger form: the window watcher cancels at the moment an exclusive Window becomes visible (`:532`), and the press/wheel/key paths plus the tool-release guard cover a dialog that was already visible (`:643` `_modal_now()`). The report's cancellation paragraph states this exactly. Test: `test_an_auto_detected_modal_ends_a_live_stroke`. |

Out of this pass by the prompt's scope: **B4** (`MAX_DISTANCE` 60 → 400) stays the disclosed
product change the review accepted, and **N1** (the source-scan text match) stays a note with no
action.

### Fix behaviour notes

- The watcher is signal-driven, so pointer motion does no tree walk. `_modal_now()` is one
  predicate for every path: the session flag, `GameState.MODAL`, or `_modal_window_open()`. The
  press/wheel/key paths and the hover helper therefore cannot disagree about a dialog.
- The test models the desktop case where an embedded dialog does not take OS focus: it temporarily
  removes the router's `Window.focus_exited` handler, otherwise headless cancels as `focus_lost`
  first and the watcher is not exercised. The handler is restored in the same test.
- `unbind()`/`_exit_tree()` disconnect the watcher, so a detached router holds no tree or Window
  signal.

### Regression tests fail before the fix (measured)

With only the four fixes reverted in `StudioViewInput.gd` and the final tests kept:

```
test_bc13_camera.gd             263 assertions, 26 failures
tests: 263 assertions, 26 failures
test.sh: FAILED (exit 1)
```

The failures include all four new tests (`a dialog that appears ends the live stroke`,
`a flyout blocks the hover hit`, `a freed host unbinds the router`,
`bind clears the GUI block`). The file was restored byte-identically from a backup
(`diff -q` clean) and re-ran green.

### Gates after the fix (repo root, real output)

| Command | Exit | Summary line |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 257 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh` | **0** | `tests: 29561 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 478 assertions, 0 failures` / `tests: 478 assertions, 0 failures` |
| `bash scripts/test.sh bc13_camera` | **0** | `test_bc13_camera.gd 268 assertions, 0 failures` / `test.sh: OK` |

The full suite ran once with no sibling lane failure this time; no retry was needed. The windowed
acceptance script was **NOT RUN** by this pass: the router is still not mounted by `BuildingStudio`
(that is BC2.1), and the shared window is the integrator's. The BC2.1 checklist in
`BC1.3.report.md` is unchanged and still applies.
