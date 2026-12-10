## BC1.3 — Camera and gesture routing: report

- **Lane:** B · Studio camera
- **Prompt:** `docs/building-creator/prompts/BC1.3.prompt.txt`
- **Files created:** `systems/building_editor/StudioViewInput.gd` (+ `.uid`),
  `tests/test_bc13_camera.gd` (+ `.uid`)
- **Files edited:** `systems/building_editor/StudioCamera.gd` (extended; `orbit()`, `zoom_by()`,
  `apply()`, `set_cutaway()`, `target`, `yaw`, `pitch` and `orbit_distance` keep their names and
  meaning. The public API is unchanged; the `apply()` and `set_cutaway()` bodies now share one
  near-plane update so a preset or orbit cannot leave a stale cutaway plane.) The fix pass also
  edited the two files it created: `systems/building_editor/StudioViewInput.gd` and
  `tests/test_bc13_camera.gd`.
- **Files not touched:** `BuildingStudio.gd`, `BuildingStudio.tscn`, `project.godot`,
  `systems/interaction/RTSCamera3D.gd`, `docs/CONTRACT-REQUESTS.md`, every sibling lane file,
  and the user's uncommitted HUD work under `ui/chrome/**`, `ui/theme/tokens.gd`,
  `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd`.
- **Tests added:** `tests/test_bc13_camera.gd` — 17 test methods, **268 assertions, 0 failures**
  (13 methods / 214 assertions at review time; the fix pass added four regression methods).
- **Contract requests:** none. `StudioCamera` and `StudioViewInput` are lane B internals; no
  frozen signature, signal, autoload, facade or ServiceLocator key was renamed, re-signed or
  removed, and no global input action was added.

### What shipped

**`StudioCamera` (extended).** The old Studio orbit path still goes through the same methods:

| Method | Line | Purpose |
|---|---|---|
| `get_view_size() -> Vector2` | `:72` | the actual SubViewport size, not the window |
| `screen_to_plane(pos: Vector2, plane_y: float) -> Dictionary` | `:88` | SubViewport-local ray to the selected story plane |
| `ray_plane_hit(origin, direction, plane_y) -> Dictionary` | `:98` | analytic intersection; no hit for parallel or behind |
| `zoom_by_at(factor, pos, plane_y) -> bool` | `:125` | wheel zoom that keeps the point under the cursor fixed |
| `pan_by_screen(delta: Vector2) -> bool` | `:148` | right-drag pan, content follows the cursor, 1:1 at the target |
| `frame_aabb(bounds: AABB) -> void` | `:159` | centre and fit a world box with a 12% margin |
| `frame_rect(rect: Rect2) -> void` | `:170` | frame a plan rectangle |
| `frame_points(points: PackedVector3Array) -> void` | `:178` | frame a draft's vertices |
| `top_view() / oblique_view() -> void` | `:188` / `:194` | near-plan 80° view; the default 3/4 (35° yaw, 26° pitch) |
| `set_orbit(target, yaw, pitch, distance) -> void` | `:201` | restore/set the orbit in one call |

The hit dictionary always has the same keys:
`{"hit": bool, "position": Vector3, "plane": Vector2, "distance": float, "normal": Vector3,
"plane_y": float, "reason": StringName}`. `reason` is `&""` on a hit and
`&"no_viewport" | &"invalid_ray" | &"parallel" | &"behind"` on a miss. `zoom_by_at()` measures
the anchor error after the dolly and shifts the target twice, so the story-plane point stays
under the cursor to under 2 mm in the tests.

`MAX_DISTANCE` is now **400 m** instead of 60 m: `frame_aabb()` must fit the largest supported
content — a 200 × 250 ft lot (61 × 76 m) with a 20-storey shell — which needs a ~150–250 m fit
distance. 400 m stays inside the Studio SubViewport's 500 m far plane. The wheel band widens with
it; nothing else in the studio depended on 60 m.

**`StudioViewInput` (new, Studio-only router).** It binds a host `Control`, the Studio
`SubViewport` and the `StudioCamera`. Ownership is fixed:

- left button → `tool_gesture(PRESS|DRAG|RELEASE, plane_hit, viewport_pos)`; the camera never moves;
- middle drag → orbit; right drag → pan; wheel → anchored zoom;
- `F` → `frame_requested` (the session supplies the bounds); `T` → top view; `O` → oblique view;
- `Esc` cancels a live capture only, otherwise it falls through to the studio's close.

**Mount contract.** Bind a `Control` with `mouse_filter = STOP` that covers the Studio view (the
`BuildingStudio` root, or a view-only Control above the SubViewport). The host itself is the view;
any other visible Control under the bound viewport is a panel and owns the pointer. Do **not**
bind the `SubViewportContainer` (it is `mouse_filter = IGNORE`): the hovered control would then be
the studio root and every press would look like a panel press. `gui_owns(hovered)` exposes the
same rule to the session's own hit testing.

Input enters through `handle_input(event) -> bool`, which converts window-space event positions
into host-local, then into SubViewport pixels (`host_to_viewport()`), so a stretched
`SubViewportContainer` still projects through the real camera. A session may instead call the
granular methods (`handle_pointer_button`, `handle_pointer_motion`, `handle_wheel`, `handle_key`)
with SubViewport-local positions. `set_listening(true)` also routes through `_unhandled_input`,
which is the path that guarantees the GUI is offered every event first.

GUI consumption before world actions: a press or wheel over a panel (`gui_owns()` of the hovered
control, `set_gui_blocked(true)`), outside the host rectangle, while a modal is open, or while the
router is inactive is refused and starts nothing.

A detached router claims nothing. `unbind()` drops a live capture, disconnects the host/window
signals, stops self-listening and gates every entry point on `is_bound()`; `bind()` resets the
listening flag, so a session that self-listens calls `set_listening(true)` after every bind.

Cancellation is idempotent and reported through
`capture_cancelled(reason, tool_capture)`: window focus loss (`Window.focus_exited`),
application focus loss (`NOTIFICATION_APPLICATION_FOCUS_OUT`), an exclusive `Window` that
**becomes visible while the router is bound** (a `node_added`/`visibility_changed` watcher, so a
dialog opened mid-stroke ends it at once), a press, wheel or key while such a Window is
already visible, `GameState.play_state == MODAL`, `set_modal_open(true)`, the host hiding,
`set_active(false)`, `Esc`, a second mouse button during a live stroke, `unbind()` and exit.
A release that arrives while a modal is up cancels a live tool stroke instead of committing it.

### Interface handoff to BC2.1 (no BuildingStudio edit required)

```gdscript
# mount once, after the Studio scene is in the tree
var router := StudioViewInput.new()
studio_view.add_child(router)                 # a Control, mouse_filter STOP, covering the view
router.bind(studio_view, studio_viewport, studio_camera)
router.set_story_plane_y(story_base_y)        # every pointer mapping uses this plane
router.set_listening(true)                    # or call router.handle_input(event) yourself

router.tool_gesture.connect(_on_tool_gesture) # (phase, plane_hit, viewport_pos)
router.frame_requested.connect(_on_frame)     # answer with router.frame_aabb(bounds)
router.view_changed.connect(_on_view_changed)
router.capture_cancelled.connect(_on_stroke_cancelled)

router.set_gui_blocked(panel_open)            # while a panel owns the pointer
router.set_modal_open(dialog_open)            # while a dialog is up (auto-detected too)
router.set_active(studio_open)                # false drops the capture and ignores input
```

`handle_input()` never calls `set_input_as_handled`; the caller marks the event handled when the
return value is true. This is deliberate: BC2.1 owns the Studio's input order.

Read-only helpers: `screen_to_plane(pos)` (an explicit point, GUI or not), `get_pointer_hit()`
(the gated hover: no hit with reason `&"no_pointer" | &"inactive" | &"modal" | &"outside" | &"gui"`),
`get_pointer_position()`, `has_pointer()`, `is_capturing()`, `get_capture()`, `host_to_viewport()`,
`viewport_to_host()`, `gui_owns(control)`. Direct view commands: `request_frame()`, `top_view()`,
`oblique_view()`, `frame_aabb()`, `frame_rect()`, `frame_points()`.

No new `InputMap` action exists. The router reads raw mouse buttons and keycodes only.

### Commands run (from the repo root)

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh res://systems/building_editor/StudioCamera.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/check.sh res://systems/building_editor/StudioViewInput.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/check.sh res://tests/test_bc13_camera.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/test.sh bc13_camera` | **0** | `test_bc13_camera.gd 214 assertions, 0 failures` (before the fix pass; **268** after it) |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 478 assertions, 0 failures` |
| `bash scripts/check.sh` (whole project) | **0** | `check: 257 scripts, 0 parse failures` |
| `bash scripts/test.sh` (whole suite) | **0** | `29362 assertions, 0 failures` at first run; **29561** on the final fix-pass run (the total moves as sibling lanes land) |
| `bash tests/acceptance/studio_placement_acceptance.sh` (windowed) | **0** | `43 checks, 0 failures`, three screenshots |

**Parallel-lane gate history (all resolved).** Earlier full runs of this wave failed on siblings
still writing: BC1.4's `building_creator_hud_host.gd` referenced a missing `BuildingCreatorHud`,
BC1.1/BC1.2 had three assertions failing, and BC1.5 first had a missing `_expanded()` at
`systems/zoning/BuildingLotPolicy.gd:218`, then a leaked `ParcelManager` that made six
`test_save.gd` assertions see seven parcels. Each lane finished in turn. The final run is clean:
`check: 257 scripts, 0 parse failures`, `tests: 29561 assertions, 0 failures` (the review measured
29363 on its tree; this lane adds 54 assertions and sibling lanes the rest), architecture
`478/0`, windowed acceptance 43/43. My lane's own gate stays:
`bash scripts/check.sh res://systems/building_editor/StudioCamera.gd && bash scripts/test.sh bc13_camera`
(exit 0, `test_bc13_camera.gd 268 assertions, 0 failures`).

### Visual check (windowed)

Ran `bash tests/acceptance/studio_placement_acceptance.sh` with the pinned engine through the
resolver after the camera changes: **43/43 checks passed** on the real window (Vulkan, RX 9060 XT).
The Studio opened, framed the two-storey gable shell, priced it, saved and placed three shells on a
slope, and undo restored the heightmap. Evidence: `shots/acceptance_studio.png`,
`shots/acceptance_places.png`, `shots/acceptance_undo.png`. In `acceptance_studio.png` the shell,
gable roof, 1 m grid, cost panel and hint are all drawn; the old camera framing is unchanged.

**NOT RUN:** the new router driving real mouse gestures in a window. It is not mounted by
`BuildingStudio` (this prompt forbids editing it), and BC2.1 is the first consumer. The integrator
check for BC2.1: open Build > Studio, then middle-drag to orbit, right-drag to pan, wheel in and out
over one wall corner and confirm the corner stays under the pointer, drag left and confirm the
camera does not move, press `F`/`T`/`O`, press `Esc` mid-stroke, press a side-panel button and
confirm no draft stroke starts, then Alt-Tab mid-stroke and confirm the stroke cancels rather than
commits. The headless tests cover the maths and the state machine, not the feel.

### Tests in `tests/test_bc13_camera.gd` (17 methods)

1. Ray to the selected story plane, hit on the camera's own ray, off-centre point, plane change.
2. No hit for parallel, behind-camera, zero-length and no-viewport rays; no-hit router states.
3. Pointer anchor stays on the story plane under zoom in, zoom out, a clamped wheel and the router.
4. Gesture ownership: left never orbits/pitches/zooms; middle orbits; right pans without rotating;
   a second button interrupts a live stroke with one `capture_cancelled`.
5. GUI consumption: `set_gui_blocked`, a press outside the host rectangle, no gesture from a
   refused press, and `gui_owns()` for a panel, the host and null (`test_the_host_side_panel_is_gui_not_world`).
6. Cancellation: application focus notification, window `focus_exited` wiring, `set_modal_open`,
   `GameState.MODAL`, `set_active(false)`, `Esc`, visible exclusive dialog, hidden host, idempotence.
7. Framing fits all eight AABB corners inside the SubViewport; top view keeps the heading at 80°;
   oblique restores 35°/26°; `F` and `request_frame()` each emit once; unowned keys pass through.
8. A detached router (`unbind()`) refuses press, wheel, motion, keys and events, requests no frame
   and stops self-listening.
9. The largest supported content — a 61 × 76 m lot with a 56 m (20-storey) shell — frames fully
   inside the SubViewport, which needs the 400 m cap.
10. Stretched host (640×360) over a 1280×720 SubViewport: centre maps to centre, hover and press
    hits equal the direct camera ray, an outside press is refused.
11. Old `BuildingStudio._gui_input` left-drag still orbits and the wheel still zooms; the district
    `camera_orbit`/`camera_pan_drag`/`camera_zoom_in` actions and `RTSCamera3D`'s view/zoom/frame
    surface are intact; an inactive router ignores the pointer.
12. Source scan: the router contains no `InputMap.`/`is_action_*` binding; the camera's old
    `orbit()`, `zoom_by()` and `set_cutaway()` are still declared.
13. Fix regression B1: an exclusive dialog that becomes visible during a live tool stroke ends it
    at once (the window watcher), the stale release emits nothing, a visible non-exclusive Window
    leaves the stroke alone, and a modal seen only at release cancels instead of committing
    (`test_an_auto_detected_modal_ends_a_live_stroke`).
14. Fix regression B2: the hover helper stops at the GUI (`set_gui_blocked`), the host edge, a modal
    (flagged or auto-detected) and an inactive router, each with its own miss reason
    (`test_hover_stops_at_the_gui`).
15. Fix regression B3: a freed host unbinds the router; `is_bound()` is false, the coordinate
    mapping falls back, and no entry point claims or errors (`test_a_freed_host_unbinds_the_router`).
16. Fix regression B5: `bind()` clears a stale GUI block, modal flag and inactive state, and the
    rebound router accepts a press (`test_bind_clears_the_previous_session_flags`).

The old-path test uses `RTSCamera3D.snap_to_target()` after `zoom_by()` and `frame_position()`
because that camera damps targets in `_process`; this is its documented test surface, not a change.

### Remaining work / known gaps

1. BC2.1 must mount the router on a `mouse_filter = STOP` view Control, set the story plane per
   selected story, answer `frame_requested` with the draft bounds, and forward
   `set_gui_blocked`/`set_modal_open` when it shows panels.
2. The router has no hover behaviour by design: DESIGN.md keeps hover and pointer motion local to
   the viewport controller. BC2.1 reads `get_pointer_hit()`/`screen_to_plane()` for its hover.
3. No bounds clamp on the Studio target. Repeated zoom-at-cursor or pan can walk the model out of
   view; `frame_aabb()` is the recovery, and clamping is the session's call (the district camera's
   clamp is different because the district must never be lost).
4. "Top view" is the existing rig's maximum pitch (80°), not an exact 90° plan, because `look_at`
   cannot use the pole. `TOP_VIEW_PITCH` documents this; `MAX_PITCH` was not changed.
5. Real OS focus loss, a real pointer over a panel, and the live gesture feel are not exercised
   headlessly. The notification path, the `Window.focus_exited` connection, the `gui_owns()` rule,
   `set_gui_blocked`, the exclusive-dialog scan and the dialog visibility watcher are tested.
6. The wheel band now reaches 400 m. The studio has no content beyond the largest lot preset, so
   this is a framing range, not a new navigation surface.

### Fix pass — 2026-12-09

The review's four findings are fixed in `StudioViewInput.gd` and covered by four new tests:

| Item | Fix | Test |
|---|---|---|
| B1 | A `node_added`/`visibility_changed` watcher cancels a live capture when an exclusive Window becomes visible (`:479`, `:532`, `:539`); a release while a modal is up cancels a live tool stroke instead of committing it (`:295-300`). A visible non-exclusive Window is ignored. | `test_an_auto_detected_modal_ends_a_live_stroke` `:661` |
| B2 | `get_pointer_hit()` is the gated hover helper: no hit for `no_pointer`, `unbound`, `inactive`, `modal`, `outside` or `gui` (`:232`), and the modal test is the same `_modal_now()` predicate (`:643`) that guards the input paths. | `test_hover_stops_at_the_gui` `:734` |
| B3 | `is_bound()` requires a live host, render target and camera; the coordinate mapping, the pointer guards and the public view commands use `is_instance_valid` (`:115`). | `test_a_freed_host_unbinds_the_router` `:793` |
| B5 | `bind()` clears `_gui_blocked`, `_modal_open` and restores `_active = true` (`:80-84`). | `test_bind_clears_the_previous_session_flags` `:828` |

Report corrections made against the review (R1–R5): architecture is **478** assertions; the suite
was **29363** at review time and is **29561** on the final fix-pass run (the number moves as sibling
lanes land); there are **17** test methods (**268** assertions), including
`test_the_host_side_panel_is_gui_not_world`; every `StudioCamera` line in the table above is the real
current line; and the cancellation paragraph now states exactly what happens — the watcher cancels
when an exclusive Window becomes visible, the press/wheel/key paths cover a dialog that was already
visible, and a release cancels only a live tool stroke.

Pre-fix evidence: with only the four fixes reverted (same final test file), `bash scripts/test.sh
bc13_camera` reported `263 assertions, 26 failures`, and all four new tests failed. The restored
file ran `268 assertions, 0 failures`.

Gate summary after the fix pass (repo root): `check: 257 scripts, 0 parse failures` (exit 0);
`tests: 29561 assertions, 0 failures` (exit 0); `test_architecture.gd 478 assertions, 0 failures`
(exit 0). The windowed acceptance check was not re-run by the fix pass (another lane owns the shared
window during the wave); the router is still not mounted by `BuildingStudio`, so the BC2.1
integrator checklist above is unchanged.
