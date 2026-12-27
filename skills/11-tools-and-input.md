# 11 — Tools, Input & Placement Interaction

Owner lane: **I** (Wave 2), but every authoring lane ships a `ToolBase` subclass in Wave 1.

## 1. Where input actually arrives

The world is inside a `SubViewport` (contract §10), so:

| Thing | Use | Do **not** use |
|---|---|---|
| Mouse position in the world | `WorldViewport.get_mouse_position()` | `get_viewport().get_mouse_position()` |
| Camera ray | `camera.project_ray_origin(pos)` / `project_ray_normal(pos)` | manual FOV maths |
| Ground hit | `TerrainService.raycast_ground(origin, dir)` | physics raycast (terrain may be a mesh-free heightmap) |
| Pointer events | `_unhandled_input` **inside** the SubViewport tree | `Main._unhandled_input` (never sees them) |

`InteractionController` is a child of `World` inside `WorldViewport`. The `SubViewportContainer`
forwards events to it; HUD panels above (in a `CanvasLayer`) consume theirs first, so clicking a
button does not also place a road.

> Spike check (P0.3): confirm that a `Control` with `mouse_filter = STOP` in the HUD actually starves
> the container, and that `mouse_filter = IGNORE` on `HUDRoot` leaves world clicks intact.

## 2. Camera (`RTSCamera3D`)

| Input | Action |
|---|---|
| `WASD` / arrows | pan on the XZ plane, speed scaled by zoom (slow when close) |
| Mouse at screen edge | edge scroll (toggleable in settings) |
| `Q` / `E` | rotate yaw 45° steps, smoothed |
| Middle-drag | orbit (yaw + pitch, pitch clamped 25°…80°) |
| Wheel | zoom at the pointer, **clamped 10 m … 350 m elevation** (`controls/zoom_to_cursor`, default on; `controls/orbit_cursor`, default off) |
| `F` | frame the selection |
| `Home` | frame the working area: the area a build surface set, else the open plan, else all lots, else the district |
| Right-drag | pan (alternative to WASD); the grabbed ground stays under the pointer |

The Block Builder uses the same table and reads the same settings. Its middle button orbits and
its right button pans; a right press of 6 px or less is a click in both.

- Motion is critically damped (`lerp` with `1 - exp(-k * dt)`), never raw increments — the mock's
  smooth feel comes from damping, and raw `position +=` reads as jittery at 60 fps.
- Clamp the camera's XZ to the district bounds + 40 m so the player can never lose the block.
- Never let the camera go below the terrain: `y = max(y, TerrainService.get_height_at(x, z) + 3.0)`.

## 3. Pointer pipeline (one per frame, in this order)

```
1. read pointer + modifiers
2. if GUI is hovered        -> clear the preview, return
3. ground_hit = TerrainService.raycast_ground(...)
4. active_tool.handle_pointer(event, ground_hit)   # tool may consume
5. else SelectionService.set_hover(pick(ground_hit))   # idle hover
```

`pick()` order: building instance -> parcel -> road segment -> terrain. All three are analytic
(registered AABBs / polygons / polyline distance), no physics bodies.

- **Throttle hover picking to 30 Hz.** Hover changes emit `hover_changed`, which repaints an
  inspector; doing that at 144 Hz is a measurable cost for zero benefit.
- Click semantics: `LMB` = tool primary, `RMB` = `ToolService.cancel()` then deactivate, `Esc` =
  the cascade in §8, `MMB` = camera orbit.
- **A held gesture is cancelled, never committed, by focus loss, a modal, a mode change or a lost
  release (CR-092).** Use `cancel_gesture(reason)` and `has_held_gesture()` on `InteractionController`
  and `BlockBuilder`. The late release is swallowed. Click-move-click drafts keep their points.
  Synthetic drags in tests must set `button_mask`.

## 4. `InteractionController` responsibilities

```gdscript
class_name InteractionController
extends Node

func _unhandled_input(event: InputEvent) -> void
func pick(ground_hit: Dictionary) -> Object        # inspectable or null
func get_marquee_world_polygon(screen_rect: Rect2) -> PackedVector2Array
```

- Owns the marquee visual (`Control` overlay, drawn in HUD space, not 3D).
- Owns the drag-state machine: `IDLE -> ARMED -> DRAGGING -> COMMITTED/CANCELLED`. Every tool uses
  it through `ToolBase`; no tool implements its own mouse capture.
- Emits `EventBus.toast` for refusals — the *reason* string comes from the tool, not from here.

## 5. Screen rect -> world polygon (perspective trap)

A screen rectangle is **not** a world rectangle under a perspective camera. Convert the four corners
individually:

```gdscript
func get_marquee_world_polygon(screen_rect: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var corners := [screen_rect.position, Vector2(screen_rect.end.x, screen_rect.position.y),
					screen_rect.end, Vector2(screen_rect.position.x, screen_rect.end.y)]
	for c in corners:
		var o := camera.project_ray_origin(c)
		var d := camera.project_ray_normal(c)
		if absf(d.y) < 0.0001:
			continue
		var t := -o.y / d.y                     # intersect the Y = 0 plane
		if t < 0.0:
			continue
		out.append(Vector2(o.x + d.x * t, o.z + d.z * t))
	return out            # a quad, in plan coordinates
```

- Quad, not rect: pass the polygon to `ParcelManager.parcels_intersecting_polygon()` and then
  exact-test each candidate with `Geometry2D.is_point_in_polygon`.
- A corner behind the camera produces no hit — fall back to the camera's ground footprint rather
  than producing a runaway polygon.

## 6. Ghost preview

One shared `GhostPreview` node (a `MeshInstance3D`), reused by every tool — not one per tool.

- Shader: `render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled`;
  `ALBEDO = tint.rgb; ALPHA = tint.a * (0.55 + 0.45 * fresnel)` where
  `fresnel = 1 - clamp(dot(NORMAL, VIEW), 0, 1)`.
- Valid `#3d72c4` @ 0.42, invalid `#d1495b` @ 0.42 — the same two colours the HUD uses for
  good/bad, so the player reads them without a legend.
- The ghost renders on top (`depth_draw_never` + `no_depth_test` is too aggressive — it draws
  through buildings; prefer `depth_draw_never` with depth test **on**).
- Footprint outline: a second surface with `PRIMITIVE_LINES`, 0.06 m above ground.

## 7. Cost preview

`ToolBase.get_cost_preview()` returns:

```gdscript
{
	"items": [
		{"label": "Base structure", "cents": -1250000},
		{"label": "Terrain grading", "cents": -84000},
		{"label": "Demolition", "cents": 0},
	],
	"total_cents": -1334000,
	"affordable": true,
}
```

The cursor tooltip renders the rows plus a total; `affordable == false` tints the total red and the
commit refuses with `insufficient_funds`. The tooltip must show the **same numbers** the command
will charge — computed by the same function, not a parallel one.

## 8. Key map (frozen)

| Key | Action |
|---|---|
| `1` | Terrain (internal `landscape`): ground, open-land roads, plants, fences |
| `2` | Build mode |
| `3` | Community mode |
| `4` | Settings |
| `Tab` | cycle modes in `GameState.MODE_ORDER`: Terrain, Build, Community, Settings |
| `B` | Build mode |
| `P` | **Community mode only**: open the Community Planner (`&"community_planner"`). Handled inside `CommunityRoot`, like `ParcelRoot`'s `L`, so `project.godot` binds no `P`. The road tool keeps `P` while it is active (below) |
| `Esc` | one rung per press: held gesture -> open tool draft -> tool -> popover -> selection -> game menu. Block Builder: shelf -> held gesture -> shape tool -> selection -> close |
| `Ctrl+Z` / `Ctrl+Shift+Z` | undo / redo; repeat while held. Other shortcuts ignore key repeat |
| `Del` | demolish selection (with confirm) |
| `G` | toggle world grid snap |
| `R` / `,` / `.` | rotate +45° / -15° / +15° |
| `Space` | pause / resume |
| `F` | frame selection |
| `Home` | frame working area; in the Block Builder, the building |
| `F9` | open / close the View panel (`ui/build_mode/bm10_4_h/photo_mode.gd`, CR-105); while a gesture is held it asks to finish it first |
| `F12` | picture without the interface, a new PNG in `user://screenshots`. The View panel answers it before the old developer shot |

`F12` and `H` are refused while a drag is held (`has_held_gesture()`).

Roads **Move** (BM11.6): drag a node, or click, move, click. `Esc` / right click drops it. `RoadAngles.chosen` (45, 90, Free) serves the
Roads tool and the planner's Streets step; `Shift` frees it. A moved node is a draft row until Apply. In the planner a held node keeps
`is_gesture_open()` true without a button down.

Bulldozer (BM11.7): one kind at a time or everything (`DemolishTool` option `what`, last value `communities`). `get_removal_targets()` is
both what is marked and what goes. A community goes on the second click: a planned community, or a zoned area of the Zone community tool
(CR-213: under `communities` only, after a planned community; the Zone community tool's own rule keeps it while lots lie inside). The
planner's access point has its own card with Delete (`Del`).

While the View panel is open it takes every key: `H` hides the interface, `F` / `Home` frame, `1`-`5` go to a
saved view, `Ctrl+1`-`Ctrl+5` save one, `Esc` closes. Held camera keys keep working.

`Ctrl+Z` is disabled while a stroke is live (`ToolService.get_active_tool()` has an armed drag, or
`has_held_gesture()`) — undoing mid-stroke corrupts the command's before/after snapshot.

Closing the Block Builder keeps its work as a draft (`&"build_drafts"`, CR-091). It never commits.

`P` has two meanings that never meet. `RoadTool.KEY_PROFILE` cycles the road profile, but only
through `RoadRoot._unhandled_input()`, which requires the road tool to be active **and**
`GameState.is_authoring_mode()`. Since HUD v2 that covers Build, Community and Terrain, so the two
meanings are separated by the **tool**, not the mode: `CommunityRoot` leaves `P` alone when
`ToolService.get_active_tool().tool_id == &"road"` and opens the planner otherwise. Any mode change
also drops the active tool when the new mode is not an authoring mode
(`InteractionController._on_ui_mode_changed()`, and the same gate in `RoadRoot`'s no-controller
fallback). No InputMap action binds `P`.

## 9. Tools this pack builds

| Tool | Lane | `tool_id` |
|---|---|---|
| Road | R | `&"road"` |
| Terrain sculpt | T | `&"terrain_brush"` |
| Parcel | Z | `&"parcel"` |
| Building place | B | `&"building_place"` |
| Eyedropper | I | `&"eyedropper"` |
| Demolish | I | `&"demolish"` |
| Paint/material | I (0.4) | `&"paint"` |
| Select/inspect | I | `&"select"` |
| Community planner | P | `&"community_planner"` |

## 10. Tests (`tests/test_interaction.gd`)

1. Drag state machine: `ARMED -> DRAGGING -> COMMITTED` and `ARMED -> CANCELLED` on `Esc`.
2. `Ctrl+Z` during `DRAGGING` is a no-op.
3. Marquee: a 200 × 120 screen rect maps to a 4-gon whose points lie on `Y = 0`, and a corner behind
   the camera is dropped rather than exploding to `1e9`.
4. `pick()` priority: a building AABB over a parcel over terrain returns the building.
5. Tooltip numbers equal the command's charge for the same configuration (same function, one assert).

## 11. Verify

```bash
scripts/check.sh res://systems/interaction/InteractionController.gd
scripts/test.sh interaction
```

Windowed: place a road, a parcel and a building; click each and confirm the correct inspector opens;
press `Esc` mid-drag and confirm nothing is left half-created; press `Ctrl+Z` three times and
confirm each undo removes exactly one thing.
