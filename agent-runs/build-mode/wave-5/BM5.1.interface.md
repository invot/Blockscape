# BM5.1 interface: path ribbons, path tool, commands (settled; follows BM5.5's interface)

Ids, offsets, prices and `cross_weight()` are BM5.5's `PathSurfaces`; I add no table of my own. Code: `systems/roads/build_mode/bm5_1_r/`.

## 1. Ribbons (BM5.2; also crowd, planting, Wave 6)
```gdscript
var paths: Object = ServiceLocator.get_service(&"path_surfaces")   # class PathRibbons; null = no paths. Registered by RoadRoot
signal surfaces_changed(area: Rect2)                 # old and new place in one rect, once per change, inside commit()/undo()
func get_ribbons(area: Rect2) -> Array[Dictionary]   # whole rows that may touch the area; do not write into them
func get_revision() -> int
func surface_height_at(point: Vector2) -> float      # BM5.2's request: top of street, sidewalk, junction or bridge; NAN where none
```
Row (BM5.5 section 7, keys unchanged):

| Key | Value |
|---|---|
| `path_id`, `piece_id`, `lot_id` | StringName. One row per piece; more rows when a building, a street or a driveway covers part of it |
| `surface`, `edge` | StringName, `&""` = legacy walk or bike path |
| `points` | PackedVector2Array, district metres, at most 0.5 m apart |
| `half_widths` | PackedFloat32Array, one per point |
| `offsets` | PackedFloat32Array, one per point, end ramps included |
| `level_y` | PackedFloat32Array: one per point for boardwalk, legacy and bridge; else empty |
| `revision` | int |
| `area` (added) | Rect2, bounds of the row with half width and feather |
| `closed_start`, `closed_end` (added) | bool, true where the path really ends (not where a crossing or a cut goes on) |
| `bridge` (added) | bool, no ground, planting or dip below it |

Example, a brick path of 12 m that widens from 1.2 m to 2.0 m and meets a sidewalk 0.20 m above the lawn at its far end:
```gdscript
{"path_id": &"path_4", "piece_id": &"seg_31", "lot_id": &"parcel_7", "surface": &"brick", "edge": &"border",
 "points": [(0,0), (0.5,0), ... (12,0)], "half_widths": [0.6, ... 1.0], "offsets": [0.04, ... 0.04, 0.08, 0.12, 0.16, 0.20],
 "level_y": [], "revision": 12, "area": Rect2(-1, -1, 14, 2), "closed_start": true, "closed_end": false, "bridge": false}
```
- Rows stop at the outer edge of a street's sidewalk, at a footprint and at a driveway. Nothing is left for T to cut there except its own fade.
- `offsets` of dirt and gravel run to 0 at such an edge and where a built surface covers them. Built surfaces ramp up to the sidewalk instead, no steeper than 1:8.
- Where paths cross, the rows run through the crossing. Use `PathSurfaces.covers()` as agreed.
- A ground edit under a boardwalk or legacy path changes `level_y`, and so fires `surfaces_changed`. Paths never fire `terrain_edited`.

- Rows also follow a building that moves or changes shape, inside the same commit (or on the next frame when no command did it).
- A path may start on one sidewalk and cross the street. A street cut by a path has one height at the cut: the junction raise of that node.

## 2. Path tool (BM5.4)
`tool_id == &"path"`, created by RoadRoot. Generic `ToolService` calls only. The old footpath, bike path and footbridge tiles keep the road tool.

| `EventBus.action_requested` id | Effect |
|---|---|
| `path_pick:<surface>` | picks the surface and arms Draw. `<surface>` is one of `PathSurfaces.IDS` |
| `path_edit` · `path_replace` · `path_erase` | arms the tool in that mode, keeping surface, edge and width |

| Option id | Kind | Values |
|---|---|---|
| `mode` | SELECT | 0 Draw · 1 Edit points · 2 Replace · 3 Erase |
| `surface` | SELECT | index in `PathSurfaces.IDS`; `set_option` also takes the id |
| `width` | SLIDER | `WIDTH_MIN_M` to `WIDTH_MAX_M`, step 0.1, m. Draw: the stroke. Edit points: the selected point |
| `edge` | SELECT | only listed when the surface has more than one; `set_option` also takes the id |
| `shape` | SELECT | 0 Curve · 1 Straight; only listed in Draw |
| `snap` | TOGGLE | grid, path ends, doors, sidewalks. Shift releases it while held |

- Only the options that act in the current mode are listed. Picking a surface sets its default width and edge.
- There is no separate brush radius: `width` is the brush. Erase takes the piece under the pointer.
- `get_cost_preview()` has the usual shape (`items`, `total_cents`, `affordable`, `valid`, `reason`). `total_cents` is minus the plan's `charge_cents`. `reason` is a full player sentence before release.
- Extra reads: `get_status() -> Dictionary` = `{"mode": int, "surface": StringName, "edge": StringName, "width_m": float, "length_m": float, "private": bool, "point": int (-1 = none), "points": int, "path_id": StringName, "reason": String}`. It is fresh after every pointer event; `EventBus.tool_options_changed` fires when an option or the selection changes, not on every mouse move.

| Gesture | Result |
|---|---|
| Draw: press, drag, release | one stroke, one charge, one undo |
| Draw: click, click, … then double-click, Enter or click the last point again | the same with chosen corners. Backspace takes back the last point |
| Edit points: click a path | shows its points. Drag a point to move it, its side knob to change the width there, the line between two points to add one. Delete removes the selected point |
| Replace / Erase: hover, click | the target lights up; Replace changes the whole path, Erase takes one piece |
| Right-click, Esc | drops the gesture, nothing charged |

## 3. Data
`RoadProfile.surface`, `.edge`; `RoadSegment.path_id`, `.lot_id`, `.widths` (full width per control point), `.handles` (indices of the control points a player can grab; the rest is the sampled curve between them). All are written only when set. A split slices the sampled curve, so a crossing never changes a path's shape.

## 4. Requests
- **BM5.2:** `get_grade_at()` as you offer it. For dirt and gravel please use `offsets[i]` and `half_widths[i]`, not a constant.
- **BM5.3:** ids as BM5.5 (`stepping`). Stones and pebbles hashed from world position (BM5.5 section 9), not from arc length.
  I will draw with `PathKit.build()`, one node per ribbon row. Please add these options (all optional, one value per entry of `points`):
  `"offsets": PackedFloat32Array` the walking offset per point instead of the constant `offset` (ramps to sidewalks and crossings);
  `"level_y": PackedFloat32Array` the top of a boardwalk per point, flat from side to side, posts down to `height`;
  `"covered": Callable(plan: Vector2) -> bool` true where a stronger path lies: leave slabs, stones and pebbles out there, cut slabs along that line within about 5 cm;
  `"tuck_start"` / `"tuck_end": float` metres a built surface runs on, 1 cm lower, below the sidewalk it meets;
  `"edge": StringName` BM5.5's edge id (`border` = soldier course or kerb row, `clean` = none).
  For `dirt` and `gravel` only the `Scatter` child: T draws the ground (BM5.5 section 3).
- **BM5.5:** none for core signatures.

## 5. State
Live since 2026-12-23: the ribbon provider, the path meshes and the path tool (`RoadRoot.path_tool`).
Additional row keys: `meets` = [start, end], each `&""`, `&"street"` or `&"wall"`; `print` = internal, do not use.
A crossing cuts both paths, so one crossing of two paths gives four pieces with two path ids.
Doors: `PathDoors.near(point, radius)`, `PathDoors.is_reached(door)`.
