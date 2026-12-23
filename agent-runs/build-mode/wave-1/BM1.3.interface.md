# BM1.3 interface (lane I): gestures, camera pivots, framing

Settled. Additive to CR-092. Reach the controller with `ServiceLocator.get_service(&"interaction")`, null-safe.

## 1. Cancelling a held gesture (CR-092)
```gdscript
InteractionController.cancel_gesture(reason: StringName) -> void   # &"focus_lost" &"modal" &"mode" &"escape" &"blocked"
InteractionController.has_held_gesture() -> bool   # a pointer button is down on the map (tool, pan, right press, orbit)
signal InteractionController.gesture_cancelled(reason: StringName)
RTSCamera3D.release_capture() -> void              # ends orbit and drag pan; keeps the view where it is
RTSCamera3D.is_capturing() -> bool
```
- The controller and camera call these themselves on: application or window focus loss, `PlayState.MODAL`, mode change, and a full-screen surface setting `gui_disable_input` on the world viewport (opening Build). Nobody has to call them for those cases.
- No held button: `cancel_gesture` does nothing. Click-move-click drafts (roads, lot corners) survive, even when the button is held on a later click.
- Held: the stroke rolls back, nothing is committed, and the late release is swallowed until the next press.
- Backstop: a motion event whose `button_mask` lacks the held button cancels as `&"focus_lost"`. It arms only after an event has shown that button in its mask, so synthetic events with mask 0 behave as before.
- **BM1.2:** mirror this in `BlockBuilder.cancel_gesture(reason)`, same reasons, same rules.
- **BM1.4:** `Esc` during a held gesture ends only that gesture, then tool, then selection, then `open_game_menu`. A popover may claim Esc when `has_held_gesture()` is false and no tool is active. HUD undo guard: also check `has_held_gesture()`.

## 2. Gestures (district = builder)
| Input | Effect |
|---|---|
| Middle drag | orbit, 0.25 degrees per pixel, both axes; starts at once. Drag right: yaw decreases. Drag down: pitch increases (25 to 80). `controls/invert_orbit` negates both |
| Right drag past 6 px | pan. At or under 6 px on release it is a click |
| Left drag past 4 px, no tool | pan |
| Wheel | one notch multiplies elevation by 0.88 in, 1.14 out (exponent = `zoom_speed_scale`) |
| `F` / `Home` | frame selection / frame working area |
| `Q` `E` | 45 degree steps about the centre |

Pan holds the grabbed ground point under the pointer when `pan_speed_scale` is 1; the scale multiplies the movement. Pixels are world-viewport pixels, so UI scale does not change the anchoring.

```gdscript
RTSCamera3D.drag_pan_at(from: Vector2, to: Vector2) -> void   # anchored pan between two pixels
RTSCamera3D.end_drag() -> void                                # call on release
RTSCamera3D.drag_pan(relative: Vector2) -> void               # unchanged, approximate
```

## 3. Pivots
```gdscript
RTSCamera3D.zoom_to_cursor: bool = true    # setting key &"controls/zoom_to_cursor" (bool)
RTSCamera3D.orbit_cursor: bool = false     # setting key &"controls/orbit_cursor" (bool)
RTSCamera3D.zoom_by_at(factor: float, screen: Vector2) -> void   # honours zoom_to_cursor
RTSCamera3D.zoom_by(factor: float) -> void                       # always the centre, unchanged
```
- Cursor pivot: the ground point under the pointer stays under it, during damping too. Over the sky the centre is used. At the district edge the focus clamp wins and the point slides.
- Centre pivot: the focus point stays in the middle of the view.
- Orbit takes its cursor pivot once, when the middle button goes down.
- **BM1.4:** the camera listens to `EventBus.setting_changed` for both keys. No UI is required in Wave 1; the defaults apply when the keys do not exist.
- **BM1.2:** match the defaults (zoom at cursor, orbit at centre).

## 4. Framing
```gdscript
RTSCamera3D.frame(target: Object) -> void      # building, lot, road, prop, Node3D; null = whole district
RTSCamera3D.frame_working_area() -> void       # Home
RTSCamera3D.set_working_area(area: Rect2) -> void   # x/z metres; Rect2() clears it
```
`Home` frames, in order: the area set by `set_working_area`, the plan open in the planner, all lots together, the whole district.

## 5. Planner Del
With the planner open in Community mode, `Del` and `Backspace` never reach the district demolish.
