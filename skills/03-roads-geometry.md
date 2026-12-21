# 03 — Roads, Splines & Mesh Geometry

Owner lane: **R**. Files: `systems/roads/**`, `data/RoadProfile.gd`, `data/RoadNode.gd`,
`data/RoadSegment.gd`. `RoadService` is a **frozen facade** (contract §5).

## 1. Graph model

```
RoadNode    id, position: Vector3, elevation: float, segment_ids: Array[StringName]
RoadSegment id, start_node_id, end_node_id, is_curve: bool,
            control_points: PackedVector3Array, profile: RoadProfile,
            lane_markings: int, speed_limit_kph: float
```

- A segment owns **exactly two** nodes. Junctions are nodes with ≥3 incident segments.
- Elevation is per node; a segment interpolates linearly along its length. No vertical curves in 0.1.
- Crossing a segment mid-span **splits** it into two and inserts a node. There is no "roads pass
  over each other" until bridges land in 0.4.

## 2. Arc-length sampling — use the engine, not a hand-rolled LUT

`Curve3D` already bakes by arc length. This was verified on 4.8-beta3: a 10 m curve reports
`get_baked_length() == 10.000` and `sample_baked(5.0)` sits at the midpoint.

```gdscript
func _build_curve(seg: RoadSegment) -> Curve3D:
	var c := Curve3D.new()
	c.bake_interval = 0.5                      # metres between baked samples
	c.add_point(seg.control_points[0])
	for i in range(1, seg.control_points.size()):
		c.add_point(seg.control_points[i])
	return c

# sample uniformly along the *arc*, not along t
var total := c.get_baked_length()
var count := int(ceil(total / SAMPLE_STEP_M)) + 1     # SAMPLE_STEP_M = 0.5
for i in count:
	var d := total * float(i) / float(count - 1)
	var xf := c.sample_baked_with_rotation(d)          # Transform3D: origin + basis
	var pos := xf.origin
	var tangent := -xf.basis.z.normalized()            # forward is -Z (verified, 4.8-beta3)
```

- Set `bake_interval` **before** adding points, or the bake is stale.
- `sample_baked_with_rotation` returns a basis whose **`z` points backwards** (Godot's forward axis
  is `-Z`), so the tangent is `-xf.basis.z`, not `xf.basis.z`. Verified on 4.8-beta3: a segment
  heading `+X` gives `basis.z = (-1,0,0)`, and `dir.dot(-basis.z) == 1.0` for three headings. Getting
  this sign wrong mirrors every cross-section (parking on the wrong side, curb risers inverted, `v`
  UVs reversed) and inverts the frontage tool's side detection — skill 04 §3 consumes this tangent.
- Do **not** sample at uniform `t`: the design doc is right about the texture stretching, and the
  fix is `sample_baked`, not a bespoke cumulative-chord table.
- Cache the sample array + baked length on the segment, invalidate on `road_network_changed`.

## 3. Cross-section extrusion

`RoadProfile.get_total_width()` = `sidewalk_l + lane_l_total + median_w + lane_r_total + sidewalk_r`,
where `lane_*_total = lane_count_* * lane_width`.

Build a lateral offset table, left to right, e.g. a 2-lane street with parking:

```
[-5.5 sidewalk][-4.5 curb][-3.5 park][-3.5 lane][0 crown][+3.5 lane][+4.5 curb][+5.5 sidewalk]
```

For each sample `i`:

1. `right = tangent.cross(Vector3.UP).normalized()`
2. for each lateral offset `o`: `v = pos + right * o`, with `v.y = ground_or_node_elev + curb_rise`
   (`sidewalk` +0.15 m, lane 0.0 m, median +0.20 m).
3. Emit a quad strip between consecutive offsets and consecutive samples.

Rules:

- **Winding**: build `0,1,2, 2,3,1`, then assert `Geom2D.faces_up(a, b, c)` on the first quad of each
  top surface; flip if not. Godot's front face is clockwise as seen by the viewer, so the right-hand
  `(b-a).cross(c-a).y` is **negative** for a face visible from above (skill 04 §2). Do this once per mesh, not per vertex.
- **UVs**: `u = (o - min_o) / total_width`, `v = accumulated_length / tile_length` (tile 8 m).
  Continuous `v` across segment joins is what stops the tiling seam in the mock's road texture.
- **Normals**: flat up on lanes, ±90° on curb faces. Generate with `SurfaceTool.generate_normals()`
  for the smooth lane surface, and set explicit normals on curb risers.
- Use `SurfaceTool` per material group (asphalt, sidewalk, markings) into one `ArrayMesh` with 3
  surfaces. Never one mesh per quad.

## 4. Junctions — 2D union, then extrude

This is the only part that can eat a week. Do it in plan space with `Geometry2D` (all verified):

```gdscript
# 1. footprint of each incident segment end, extended `fillet_r` past the node
var parts: Array[PackedVector2Array] = []
for seg in incident:
	parts.append(_end_rect_2d(seg, node, fillet_r))     # GDScript has no named arguments
# 2. a disc at the node so the middle is never a hole
parts.append(_circle_polygon(node_xz, max_width * 0.5, 24))
# 3. union everything
var merged := Geometry2D.merge_polygons(parts[0], parts[1])
for i in range(2, parts.size()):
	merged = Geometry2D.merge_polygons(merged_closed(merged), parts[i])
# 4. morphological closing = cheap fillets: grow then shrink
var smooth := Geometry2D.offset_polygon(closed(merged), fillet_r)
smooth = Geometry2D.offset_polygon(closed(smooth), -fillet_r)
# 5. triangulate the largest resulting polygon
var indices := Geometry2D.triangulate_polygon(smooth[0])
```

- `merge_polygons` returns an **array** of polygons (holes are separate entries) — take the one with
  the greatest absolute area for the pavement slab, and treat the rest as holes to cut with
  `clip_polygons`.
- `triangulate_polygon` returns an **empty** array on self-intersecting or degenerate input. Treat
  empty as "junction build failed", log with the node id, and fall back to the simple disc. Never
  crash a scenario load over one bad junction.
- The sidewalk ring at a junction = `offset_polygon(union, sidewalk_width)` minus `union`, via
  `clip_polygons`. Same code path as parcels.
- Street corners are rounded by `corner_returns()`: an arc of `CORNER_RADIUS_M` tangent to both
  curbs, shortened where needed so it ends before the apron edge, where the crosswalk starts.
- Extrude at `node.elevation`. If incident elevations differ by > 0.5 m, refuse the junction and
  emit `toast` — slope-limited junctions arrive with bridges in 0.4.

## 5. The acute-angle rule (get the vectors right)

The design doc's dot-product test is correct **only if both vectors point away from the node**.
Segment tangents point along travel, so one of them points *into* the node — using those rejects
straight continuations and accepts slivers, which is exactly backwards.

```gdscript
static func interior_angle_deg(node_pos: Vector3, a_pos: Vector3, b_pos: Vector3) -> float:
	var da := (a_pos - node_pos).normalized()      # away from node
	var db := (b_pos - node_pos).normalized()      # away from node
	return rad_to_deg(acos(clampf(da.dot(db), -1.0, 1.0)))

static func is_join_valid(node_pos: Vector3, a_pos: Vector3, b_pos: Vector3) -> bool:
	return interior_angle_deg(node_pos, a_pos, b_pos) >= 45.0
```

Test matrix (all must be encoded in `tests/test_road_math.gd`):

| Geometry | Interior angle | Expected |
|---|---|---|
| Dead-straight continuation | 180° | accept |
| Gentle curve | 150° | accept |
| Right-angle corner | 90° | accept |
| 45° corner | 45.0° | accept (boundary is inclusive) |
| 30° sliver | 30° | **reject** with `road_placement_invalid("Angle too acute (<45°)")` |
| Doubling back | 0° | **reject** |

Rejection must happen in the *tool* before any command is created, and the tool must show the reason
in the cursor tooltip — not only in the log.

## 6. Overlaps, splitting, and the broad phase

- Cell hash of 20 m over the district; each segment inserts its AABB. Pairwise narrow phase only
  within shared cells. A 400 m district is ≤ ~500 segments; O(n²) would be fine, the hash just keeps
  the interactive tick cheap.
- Narrow phase = 2D segment/segment intersection on the baked polyline, excluding shared endpoints.
- On hit: split both segments at the parameter, create one node, rebuild the 4 resulting segments,
  and emit **one** command (`SplitSegmentCommand`) so undo restores the original two.
- Jackknife guard: refuse a split within 2 m of an existing node (it produces unusable stubs).

## 7. Placement tool (`RoadTool`)

`get_option_specs()` must expose exactly these. The last two groups are what P1.2 §5b/5c build; if
this table and the prompt ever disagree, **this table wins**, so keep it complete.

| id | kind | values |
|---|---|---|
| `mode` | SELECT | `Straight`, `Curve` |
| `snap` | TOGGLE | world grid on/off |
| `angle_step` | SELECT | `45`, `90`, `Free` |
| `elevation_step` | STEPPER | -2…+2 in 0.5 m (bridge groundwork; inert until 0.4) |
| `profile` | SELECT | ids of `RoadProfile` resources, including the `WALKWAY` and `BIKE` kinds |
| `lane_fwd` / `lane_back` | STEPPER | 1…3 lanes each |
| `lane_width` | SLIDER | 2.8…4.0 m |
| `sidewalk_l` / `sidewalk_r` | SLIDER | 0…6 m |
| `parking_l` / `parking_r` | SELECT | `None`, `Parallel`, `Angled` |
| `median_type` | SELECT | `None`, `Painted`, `Raised`, `Planted` |
| `median_width` | SLIDER | 0…6 m (disabled unless a median is selected) |
| `save_profile` | BUTTON | persists the current draft as a `RoadProfile` under `user://profiles/` |

The cross-section options rebuild the draft profile live and re-price the preview. `WALKWAY` and
`BIKE` profiles are lane-less ribbons (sidewalk-width, no markings, no parking) on the same network;
crosswalks, signals and stop signs are 0.2 (docs/04 C18).

- `Straight`: click → click. Preview a dashed centreline + cross-section outline.
- `Curve`: click start, drag to size the tangent, click to set the far end; generate cubic Bezier
  with control points at 1/3 and 2/3 of the chord pushed along the drag normal.
- Live cost: `length_m * profile.cost_per_meter` -> `get_cost_preview()`.
- `Esc` cancels the pending segment, does not deactivate the tool.
- Snapping: snap **positions** to `GridManager.snap_position()`, and snap to an existing node within
  3 m before falling back to the grid. Node snapping is what keeps the network watertight.

## 8. Performance budget

| Operation | Budget |
|---|---|
| Rebuild one 60 m segment (3 materials) | < 4 ms |
| Rebuild one junction | < 2 ms |
| Full network rebuild, 400 segments | < 250 ms (off-thread ok) |
| Interactive preview update | every frame, no allocation (reuse the `SurfaceTool`) |

## 9. Tests (`tests/test_road_math.gd`)

1. `sample_baked` arc-length uniformity: 100 samples over a 90° curve, chord lengths within ±2 %.
2. **Tangent orientation** (mandatory sign test): a `(0,0,0) → (10,0,0)` segment must give
   `basis.z ≈ (-1,0,0)` and a derived `tangent ≈ (1,0,0)`; likewise `(0,0,0) → (0,0,10)` gives
   `tangent ≈ (0,0,1)`. This single assertion prevents every mirrored mesh in the lane.
3. Tangent orthogonality: `tangent.dot(UP) ≈ 0` on flat segments.
4. Cross-section total width equals the sum of its parts for 6 profile permutations.
5. Winding: the first quad of every generated top surface passes `Geom2D.faces_up()`.
6. The full acute-angle matrix in §5.
7. Junction union on a 3-way 90° meet produces 1 polygon with area ≥ `w²`; on a 5-way meet it does
   not return an empty triangulation.
8. Split: splitting one segment yields 2 nodes and 2 segments whose lengths sum to the original ± 0.01.
9. Rebuilding a segment twice is idempotent (same vertex count, same AABB).

## 10. Verify

```bash
scripts/check.sh res://systems/roads/RoadMeshBuilder.gd
scripts/test.sh road_math
```

Windowed: lay a 90° corner, a 135° fork and a 45° sliver; confirm the first two produce clean curbs
and the third refuses with a visible reason. Zoom to the junction and check for z-fighting between
the junction slab and the incident segment ends (fix by sinking the slab 5 mm, not by disabling
depth test).
