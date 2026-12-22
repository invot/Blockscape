## BM0.4 — I · Gesture and camera ownership audit: report

Read-only audit. Nothing under source, tests, content or settings changed.

### Revision
- Start: `a63254583100c576fe96177c4c07e0520e2fd810` plus a large dirty tree.
- End: `87e35f92fd9c5235cb39195a7c06824b59fe52d9` ("bugfixes and improvements"), committed by someone else during the audit. It took in the dirty files relied on here (`ui/HUDRoot.gd`, `ui/community/community_planner_hud.gd`, `systems/interaction/props/PropField.gd`). Line numbers were read in this window; `InteractionController`, `RTSCamera3D` and the builder files were never dirty.
- Dirty at the end: `assets/CREDITS.md`, `scenes/world/TitleDistrict.gd`, `systems/roads/{RoadTraffic.gd,VehicleModels.gd,vehicle_lamps.gdshader,vehicle_paint.gdshader}`, `tests/{test_vehicle_models.gd,acceptance/vehicle_lights.gd}` (other work; none relied on).

### Files
Created only: this report, `BM0.4.done`, `BM0.4.evidence/{probe_capture.gd,probe_keys.gd,*.log,exits.txt}`. Tests added: none.

### Commands
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh contract` | 0 |
| `bash scripts/test.sh` | 0 |
| `bash scripts/test.sh architecture` | 0 |
| `godot --headless -s .../probe_capture.gd` | 0 |
| `godot --headless -s .../probe_keys.gd` | 0 |
| `godot --path . -- --dev` (windowed) | NOT RUN: RUN-RULES §8 leaves the real window to the integrator |

Probe limits: headless, synthetic `push_input` into the real `Main.tscn`; focus loss is the engine focus-out notification, not a real Alt-Tab. C should confirm findings 1–3 in the window.

### Who receives an event
1. Root viewport `_input`: `BlockBuilder` (all keys, :1266), `BuildingStudio` Esc (:2703), `building_pool_host` Esc (:187), minimap release (:103).
2. `SubViewportContainer` GUI and HUD controls. A focused `LineEdit` keeps its keys (probe K1).
3. World `_unhandled_input`, last child first: `CommunityRoot` → Economy/Scenario/Mobility/Metrics/Agent → `InteractionController` → `InteractionRoot` → `BuildingRoot` → Parcel/Road/Terrain roots (stand down when service `interaction` exists) → `RTSCamera3D`.
4. Root `_unhandled_input`: `ModalHost`, `HUDRoot`, planner and creator HUDs, `ScenarioHud`. They only see what the world left unconsumed (probe K3).

### Trace 1 — district drag released over the HUD (probe A1)
| Event | Received by | Result |
|---|---|---|
| LMB press on map | container → `InteractionController:137,191` | ARMED, `_left_held`, terrain tool armed |
| motion on map | controller `:262-272` | DRAGGING at 4 px, tool strokes |
| motion over HUD button | container (holds mouse focus) → controller `:113-124` | ignored, preview cleared, stroke stays |
| LMB release over HUD | same → `:116-119,185` | released at last map point; COMMITTED; one undo entry |

Camera never acts on LMB. The HUD button does not fire. Owner is clear, nothing duplicated. No-tool pan (A2), middle orbit and right pan released over HUD also end cleanly (A3). Press on HUD then release on map does nothing in the world (C, run from a reset state).

Builder, release at a top-edge point of its canvas (probe D3): the drag keeps following and commits there (cells 25→125, undoable). The district finishes at the last map point instead. Not checked: a real toolbar under that point.

### Trace 2 — drag cancelled by focus loss (probes B, D, F): it is not cancelled
| Live gesture | After focus-out | Then, with no button held | Late release | Owner that should act |
|---|---|---|---|---|
| Terrain stroke | DRAGGING, armed | stays armed | never arrives | I, `InteractionController` |
| No-tool LMB pan | `_pan_armed/_panning` true | **map follows the bare mouse** | never arrives | I, controller |
| Middle orbit | `_orbiting` true | **view rotates with bare mouse** | never arrives | I, `RTSCamera3D:94-139` |
| Right pan | `_right_pressed/_panning` true | **map follows bare mouse** | never arrives | I, controller `:146-162` |
| Builder build/box drag | `_drag` kept | preview keeps extending | never arrives; next click discards it | B, `BlockBuilder:586-606,723` |
| Studio viewport drag | cancelled (`StudioViewInput:461-471`, `test_bc13_camera:306`) | — | rejected as stale | covered |

Only Studio's router handles focus loss. `InteractionController`, `RTSCamera3D` and `BlockBuilder` have no focus handling, and none checks `button_mask` on motion.

### Findings (ranked)
1. **Focus loss latches every district gesture** (table above).
2. **A modal opening mid-drag drops the release** (probe E): middle orbit stays `_orbiting` (`RTSCamera3D:92` returns first); right pan stays `_right_pressed/_panning` (`InteractionController:97-102` handles only the left release).
3. **A stale pan flag eats a tool's release** (probe F): pan, focus loss, arm a tool, click: the release returns early at `:213-219`, the tool stays armed with no button held, a second click commits. `_on_ui_mode_changed` (`:371-381`) does not clear `_pan_armed` or `_left_held`.
4. **Builder mouse mapping is the reverse of district and Studio**: builder right-drag orbits and middle pans (`BlockBuilder:618-627,726-737`); district/Studio middle orbits and right pans (`project.godot` actions, `StudioViewInput:49-51`). The plan's row "Middle drag, right drag, wheel: orbit, pan, zoom" matches the latter.
5. **History repeat differs**: builder `Ctrl+Z/Y/S/D` repeat on key hold because the Ctrl branch precedes the echo check (`BlockBuilder:1277-1292`), so held `Ctrl+D` keeps duplicating and `Ctrl+S` keeps saving. District (`HUDRoot:276-283`), planner and creator HUD never repeat. The plan asks for held undo/redo (Wave 1).
6. **`F` cannot frame a selection** (code read): `RTSCamera3D:274-278` only frames a `Node3D`; `BuildingInstance`, `ZoneParcel`, `PropHandle` and road targets are Resources, so it frames the whole district.
7. **World beats HUD for Esc** (order seen in K3, popover case code read): with a tool active, controller `_escape` consumes Esc before `HUDRoot:247`, so an open grid popover stays and the tool is put away.
8. **Planner `Del` can fall through** (code read): `CommunityRoot:410-418` consumes only if the session handles the key; otherwise the global `demolish` acts on the district selection, contrary to CONTROLS.md "planner-local".
9. **Minimap drag has no focus-loss release** (code read, `mini_map_view.gd:100-108,402-421`).

Checked and fine: text fields keep Q E F G B 2 Space Del (K1); builder blocks the district viewport and camera, so WASD does not leak (`BuildingRoot:832-843`, `BlockBuilder:288`); right click vs right drag works.

### Press / threshold / capture / release / cancel / focus loss
| Surface | Press | Drag threshold | Capture | Release | Cancel | Focus loss |
|---|---|---|---|---|---|---|
| Map, tool | arm + tool | 4 px (place building 6 px horizontal; lots 4 px; road 2 m) | GUI mouse focus + `_left_held` | tool commits; over HUD at last map point | Esc, right click | none |
| Map, no tool | select, arm pan | 4 px | `_pan_armed` | pan ends | Esc does not clear the pan | none |
| Map camera | right candidate / middle orbit | 6 px / 0 | flags | ends | — | none |
| Builder | per tool | 7 px | `_drag` | commits one step | Esc (`:1241`) | none |
| Studio | tool/orbit/pan capture | 0 | `_capture` | commits | Esc, modal, hide | cancels |
| Studio live (district view) | `_live_pressed` | 0 | GUI focus | commits | Esc (`:2709`) | none (code read) |
| Text field | focus | — | keeps keys | Enter submits | Esc | planner name commits on focus exit |
| HUD control | control only | — | control | control | — | — |
| Planner | via controller into the module | handle radii in px; streets/area 0.4 m | tool armed | module commits | session cascade, right click | none |

### Binding routing table (current vs skills/11 vs CONTROLS.md)
| Input | District | Builder | Studio | Planner | Conflict / note |
|---|---|---|---|---|---|
| LMB / drag | tool, or select + pan | add / drag shape | draw | place, move | ok |
| Right click | cancel stroke, else put tool away | remove block | — | cancel / context menu | builder meaning differs; keep |
| Right drag | pan | **orbit** | pan | pan | finding 4 |
| Middle drag | orbit | **pan** | orbit | orbit | finding 4 |
| Wheel | zoom | zoom | zoom | zoom | `[ ]` brush width in planner |
| Shift | road curve (hold) | Shift+LMB remove | paint touching faces | suspend snap | plan wants Shift = release snap |
| Ctrl | — | suppresses camera move | — | angle lock / square | ok |
| Ctrl+D | pans (D) | duplicate part | — | — | D also pans; repeats in builder |
| Enter | active tool commits | Build here / Apply | — | finish / review / commit | ok; scoped by surface |
| Esc | cancel → tool → selection → menu | drag → tool → selection → close | cancel drag → close | gesture → step → discard → close | CONTROLS says builder Esc just closes: stale |
| Ctrl+Z / Shift+Z / Y | district stack (`HUDRoot`), blocked mid-stroke | draft, repeats | draft | planner | no echo except builder |
| Del / Backspace | demolish (Del) | remove part | delete selection | step item, else finding 8 | ok otherwise |
| Q / E | 45° step | continuous turn | — | 45° step | CONTROLS "zoom / turn" fine |
| F | frame (finding 6) | frame (also Home) | frame | frame | no Home in district; plan wants Home = frame working area |
| T / O / G | G grid | T templates, G garden, O tower | T top, O 3/4 | — | per-surface |

Doc drift: CONTROLS.md lists builder `B C V G` = Build, Paint, Details, Garden; code has `V` select, `B` box, `L`, `U`, `O` tower, `G` garden, no `C` (`BlockBuilder:1302-1336`), and omits `Ctrl+D`, `Del`. skills/11 §8 still says `1`=Build, `2`=Community, `3`=Terrain; `project.godot` and CONTROLS.md say `1`=Terrain, `2`=Build, `3`=Community (skills file is stale). `L` (lot tool, `ParcelRoot:248`) is unreachable while the interaction service exists.

### Proposed compatible bindings (proposal only)
1. Change no `project.godot` action.
2. Builder and Studio-live adopt district camera buttons: middle orbits, right drag pans. Keep right **click** = remove. (B; CONTROLS.md update by C.) If C prefers to keep right-drag orbit for existing players, make it a setting.
3. Builder: undo/redo may repeat on hold (matches the plan); `Ctrl+D` and `Ctrl+S` must ignore echo. District and planner add echo for undo/redo in Wave 1 (H owns `HUDRoot`).
4. `Home` = frame working area in district (currently unbound); `F` = frame selection.
5. Shift-hold releases snapping only during a drag; Shift+click remove and road curve keep their meaning.
6. Ctrl-drag section duplicate (plan) is free in the builder; keep `Ctrl+D`.

### Interface examples for consumers
Lane I internal, no frozen signature touched:
```gdscript
# InteractionController (I). reason: &"focus_lost" | &"modal" | &"mode" | &"escape"
func cancel_gesture(reason: StringName) -> void
# RTSCamera3D (I): drop _orbiting/_dragging
func release_capture() -> void
```
Rules for C and B:
- Triggers: `NOTIFICATION_APPLICATION_FOCUS_OUT`, window `focus_exited`, modal open; as a backstop, motion whose `button_mask` lacks the captured button ends the capture (test helpers send mask 0 today and would need the mask).
- Roll back the drag, do not commit it, matching Studio.
- Cancel a tool only when a button is held (`_left_held`). A click-move-click road or a lot polygon draft must survive Alt-Tab: `ParcelTool.cancel()` drops all its corners and `is_armed()` is true for a mere draft.
- B: `BlockBuilder` clears `_drag`, calls `_clear_preview()`, and `session.end_stroke()` for a paint stroke (painted cells stay, one undo step).

Owners: findings 1–3, 6 → I (BM1.3); 4, 5, builder half of 1 → B (BM1.2); 7, district echo → H (BM1.4), with I for Esc ordering; 8 → P/I; docs → C.

### Coverage gaps for implementation waves
No test for: district release over a HUD control (no test references `_release_at_last_map_point` or `_left_held`); focus loss or modal mid-gesture outside Studio; stale pan then tool; builder pointer drag, release or key echo; Esc ordering between world and HUD; planner `Del` fall-through; `F` on a selected Resource. The probes here are starting fixtures.

### Contract requests
None. No §11 signature needs to change.

### Open risks
- Real OS focus loss on Windows not observed; headless notification only.
- Real-window `gui_get_hovered_control` during a held button may differ from headless.
- Integrated windowed check (open district, edit, apply, undo, reload, treasury, frame times): NOT RUN by this lane.
