# BM3.2 interface (lane I): snapping, handle picking, group selection

Sections 1 to 3 are for BM3.1 and settled. Section 4 is for BM3.3. All classes are global (`class_name`), pure and headless; files in `systems/interaction/build_mode/bm3_2_i/`.
Lane I does **not** read builder events. BM3.1 calls these from `BlockBuilder`.

## 1. Snap thresholds (`ScreenSnap`)
| Constant | Value | Meaning |
|---|---:|---|
| `ACQUIRE_PX` | 8 | a guide pulls from this distance |
| `RELEASE_PX` | 14 | a guide that holds lets go beyond this |
| `SWITCH_PX` | 4 | another guide takes over only when this much nearer (at most half the gap between the two, so both stay reachable) |
| `RESUME_PX` | 14 | after `Shift` goes up, an axis stays free until the pointer carried it this far |
| `MAX_PULL_M` | 1.5 | no guide pulls further, whatever the zoom |

Rules: guide beats grid, grid beats raw. `Shift` frees both. Letting go of `Shift` moves nothing; a mouse release right after commits exactly what is on screen. Each axis resumes on its own, so a gap set with `Shift` survives a slide along the other axis. The grid has hysteresis too.

```gdscript
var snap := ScreenSnap.new()      # one per drag, or reset() on press and on cancel
snap.free_step = 0.25             # builder: walls live on the quarter metre, so Shift gives 0.25, not raw

# every motion AND the release event; pointer in camera viewport pixels (your `_mouse * _stretch()`)
snap.update(pointer, event.shift_pressed)

# a. a moving part against its neighbours
var px := Vector2(ScreenSnap.metres_per_pixel(camera, at_world, Vector3.RIGHT),
	ScreenSnap.metres_per_pixel(camera, at_world, Vector3.BACK))
var out := snap.solve_rect(raw_rect, other_rects, px, 0.5)
out["rect"]     # Rect2, snapped
out["guides"]   # Array[PackedVector2Array], one two-point plan line per held axis: draw it thin

# b. one value: a wall, a height, an overhang
var r := snap.solve(&"wall", raw, guides, m_per_px, 0.5)   # guides: Array[Dictionary] {"at": float, ...}
r["value"]; r["source"]   # &"guide", &"grid", &"free"
r["guide"]                # your own dictionary back, {} without a guide
```
- `raw` is the unsnapped value from the press. Never feed a snapped value back in.
- Keep the axis name the same through a drag. Pass only guides on your lattice (0.25 m), else a plan value would leave it.
- `SnapGuides.candidates(moving, others, axis, centre_first := false)` gives the guides for one edge pair by hand; `REACH_M` 30. `centre_first` is for things placed by their centre (props).
- Pointer over a panel: stop updating and keep the last preview. A release there commits that preview. On return, feed the real pointer; there is no stored state to clear.

## 2. Handles before faces (`HandlePick`)
| Constant | Value | Meaning |
|---|---:|---|
| `REACH_PX` | 18 | a visible handle (your `HANDLE_PX`) |
| `KEEP_PX` | 24 | the hovered handle stays hovered |
| `HIDDEN_REACH_PX` | 9 | a handle behind the model, and only when no face is under the pointer |
| `CROWD_SHARE`, `MIN_REACH_PX` | 0.45, 6 | zoomed out, reach shrinks with the distance to the next handle, so the body stays grabbable |

```gdscript
var handles: Array[Dictionary] = [{"key": &"side_0", "screen": Vector2, "depth": float, "hidden": bool}, ...]
var i := HandlePick.pick(pointer, handles, over_face, held_key)   # index or -1
HandlePick.is_hidden(camera.global_position, handle_world, boxes) # boxes: Array[AABB] of the masses, in the same space
```
Order: visible handle, face, hidden handle. Draw a hidden handle dimmed, or not at all. Same call for hover and press, so the lit handle is the one that is grabbed.

## 3. Gestures reserved by the district (no builder clash)
`Shift` during a drag releases the snap everywhere. `Ctrl`+drag copies. Middle, right and wheel stay with the camera at all times, whatever modifier is down.

## 4. District group selection (for BM3.3, optional)
Reach it with `ServiceLocator.get_service(&"interaction")`, null-safe.
```gdscript
signal group_changed(count: int)
get_group() -> Array[Object]     # BuildingInstance / PropHandle; empty below two members
clear_group() -> void
```
| Gesture (no tool, or Select) | Effect |
|---|---|
| `Shift`+click | add or remove a building or prop |
| `Shift`+drag | rectangle: add every building and prop whose centre is inside |
| `Ctrl`+drag on a prop, or on a group of props | copy; one undo step, one charge |
| `Ctrl`+drag on a building | copy to the lot (or free spot) under the pointer, through the normal placement quote; a house takes its garage along |
| `Del` | removes the whole group as one undo step |

`SelectionService.get_selected()` stays the last picked member, so the inspector needs no change.

## 5. Tools: `ground_hit["snap_free"]`
`InteractionController` adds `snap_free: true` to the `ground_hit` it hands a tool while the snap is released. Absent means snap as usual. Read by the lot, prop, road and building tools. In the road tool's Curve shape `Shift` still bends, and does not free the end point.
