# BM6.2 interface: path contacts (2nd version; the calls and rows are those of BM6.5.interface.md section 3)

The first version (calls on `RoadService`, a signal) is **void**. Status: settled and in the tree, `tests/test_bm6_2_r.gd`.
Code: `PathRibbons.gd` (service `&"path_surfaces"`), `systems/roads/build_mode/bm6_2_r/PathContacts.gd`.

## 1. Calls on `&"path_surfaces"`
```gdscript
func get_path_ends(change: Dictionary) -> Array[Dictionary]
func get_path_crossings(change: Dictionary, line: PackedVector2Array) -> Array[Dictionary]
func get_path_surface_at(point: Vector2) -> Dictionary        # Wave 10, {} off the paths
```
`change`: `{"area": rect}` for what is built, or a command's `get_link_change()`. Copy it with `duplicate()` and widen `area` if you like, but pass on the other keys. They are right at every moment: while drawing, inside a commit before anybody is told, and after it.

## 2. Extra keys in the rows
| Key | In | Meaning |
|---|---|---|
| `path_id`, `edge` | both | as in the ribbons |
| `piece_id` | both | for lookups only, never store it: a crossing replaces it |
| `kind` | ends | `&"wall"`: stops at a house · `&"open"`: on the lawn |
| `building_id` | ends | the house for `wall`, else `&""` |
| `cut` | ends | only with `change["cuts"] = true`: true where a house stands across the **middle** of a path. Left out by default |
| `angle_deg` | crossings | 90 = straight across. A path almost along your line has a very long interval |

- A crossing row has port `start` or `end` when the path **stops** at your line (up to 0.3 m before or beyond it), also at a sidewalk. `tangent` then points out of the path; for `cross` it runs from start to end.
- A path that only touches the line with its side, or runs along it, gives **no** row. Neither does a near miss.
- `at_m` is the middle of the interval. Intervals of two paths may overlap: `LinkRules.merge_wanted`.
- An end at a wall stays an end when a second path joins it there: both are named.
- A path whose middle piece was erased has two starts and two ends under one source: match by place.
- Heights of the path being drawn count the paths that cover it. The paths it covers itself still show their old height at that crossing (up to a few cm).

```gdscript
# brick, 1.6 m, from (0,5) to the door at (0,16); fence line (-5,10)..(5,10)
{"source": "path:path_4", "port": &"end", "point": Vector3(0, 0.04, 16), "tangent": Vector2(0, 1), "width_m": 1.6, "surface": &"brick", "edge": &"border",
 "lot_id": &"parcel_7", "path_id": &"path_4", "piece_id": &"seg_31", "kind": &"wall", "building_id": &"building_9", "cut": false}
{"source": "path:path_4", "port": &"cross", "point": Vector3(0, 0.04, 10), "tangent": Vector2(0, 1), "width_m": 1.6, "at_m": 5.0, "from_m": 4.2, "to_m": 5.8,
 "surface": &"brick", "edge": &"border", "lot_id": &"parcel_7", "path_id": &"path_4", "piece_id": &"seg_31", "angle_deg": 90.0}
```

## 3. Commands (BM6.5)
`RoadCommand` and `RemoveRoadCommand`: `property_part`, `publish_applied()`, `publish_reverted()`, `get_link_change()`. The change names only the paths the edit touches and covers the old and the new place; `{}` for streets. Paths that are merely cut by a new crossing are not named. Path tool, road tool (old footpaths) and Bulldoze commit through `LinkedEdit.wrap()`.
The road network's revision keeps counting after a rollback; it is a cache key for street shapes and must never repeat. Graph, ids and money do go back.

## 4. While drawing (BM6.4)
`PathTool.get_link_preview() -> Dictionary` = `LinkedEdit.preview()` of what a release would do now, `{}` without an accepted stroke. Worked out once per plan. The tool: `ToolService.get_active_tool()` with `tool_id == &"path"`. Its price in `get_cost_preview()` contains the links as an item "Doors and gates"; a blocking issue is the `reason`.

## 5. Surface and changed region (Wave 10)
`get_path_surface_at(point)` = `{"path_id", "piece_id", "lot_id", "surface", "edge", "height_m", "lateral_m", "half_width_m", "tangent"}` of the path on top there. Looks: lane A's path assets by `surface`. Region: the signal `surfaces_changed(area)` of the same service.
