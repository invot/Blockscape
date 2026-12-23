## BM1.3 — District camera and pointer capture: report

**Revision:** `69cb682` (tag `build-mode-wave-1-start`) plus the siblings' in-flight files. Nothing committed.

- **Files created:** `systems/interaction/build_mode/bm1_3_i/{CameraPivot,FrameTarget,GestureRollback}.gd`, `tests/test_bm1_3_i.gd` (each with its `.uid`), `BM1.3.interface.md`, `BM1.3.evidence/{probe.gd,probe.log,home_plan.jpg}`
- **Files edited:** `InteractionController.gd`, `RTSCamera3D.gd`, `CommunityRoot.gd` (`Del` only, granted by the Wave 0 handoff)
- **Tests added:** `tests/test_bm1_3_i.gd`, discovered by the filter, 184 assertions passing

### What changed
| Finding | Result |
|---|---|
| BM0.4 1, 2 (CR-092) | Focus loss, a modal, a mode change or a full-screen editor rolls the held gesture back and commits nothing. The late release is swallowed |
| BM0.4 3 | A stale pan can no longer eat a tool's release |
| BM0.4 6 | `F` frames buildings, lots, roads and props; before, it framed the whole district |
| `Home` | Frames the area set by a build surface, else the open plan, else all lots, else the district |
| BM0.4 8 | Planner `Del` and `Backspace` never reach the district demolish |
| Pivots | Wheel zooms at the cursor, orbit turns about the centre. Both switch through `controls/zoom_to_cursor` and `controls/orbit_cursor` |
| Pan | The grabbed ground stays under the pointer at 100 % pan speed. Before, it was a fixed distance per pixel |
| `Esc` | Ends only the held gesture first, then the tool |

Behaviour change: a modal opening mid-stroke used to commit the stroke on release. It now cancels, as CR-092 asks.

### Commands
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 (605 scripts) |
| `bash scripts/test.sh bm1_3_i` | 0 (184 assertions) |
| `bash scripts/test.sh ux12_input`, `interaction` | 0, 0 |
| `bash scripts/test.sh` (first run) | 1: 8 failures. One was mine (`test_ux12_input`, fixed). Seven were in `test_bm1_4_h` and the minimap test in `test_hud_binding` while BM1.4 was editing |
| `bash scripts/test.sh` (second run) | 0 (67190 assertions) |
| `bash scripts/test.sh architecture` | 0 |
| `godot --path . -s .../probe.gd` (windowed, 1600×900) | 0, no failed checks |

### Windowed evidence (`probe.log`, scripted input into the real `Main.tscn`)
- UI scale 1.0 and 1.5; wheel in, wheel out and right pan at 30, 100 and 220 m: the ground point was at most 0.007 px from the pointer.
- A terrain stroke released on a HUD button committed exactly one step.
- A terrain stroke that lost focus restored the ground and left no undo step.
- Middle, right and left drags all ended on focus loss.
- Planner rectangle with focus lost, both before and after moving: the plan stayed empty, and the next drag worked.
- `Home` centred the open plan (`home_plan.jpg`).

### NOT RUN
- A real Alt-Tab. The probe sends the engine's focus-out notification; nobody is at the computer. BM1.1 should watch this at the final gate if it can.
- `godot --path . -- --dev` by hand, and the combined lot, Apply, charge, undo and restart check: BM1.1 owns the window.

### Interface and contract requests
Examples are in `BM1.3.interface.md`. New contract requests: none. CR-092 is implemented with two additions, `has_held_gesture()` and the `gesture_cancelled` signal.

### Known gaps
- **`Shift` releasing the snap during a drag** is in the gesture table but lives in each tool. The planner already does it. The lot, prop, road and building tools do not; their files are outside this grant, so it needs an owner.
- **Bulldoze drag:** items removed before focus was lost stay removed, as one undo step. `DemolishTool` removes as it goes and is outside this grant.
- **Rotating a building before placing it:** cancelling keeps the turned angle. Nothing is placed.
- At the district edge the pan limit wins, so the point under the cursor slides.
- The two pivot settings have no switch in Settings yet.
