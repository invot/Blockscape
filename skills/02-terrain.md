# 02 — Terrain

Owner lane: **T**. Files: `systems/terrain/**`, `data/TerrainConfig.gd`.
Read `01-architecture-contracts.md` §5 first — `TerrainService` is a **frozen facade** other lanes call.

## 1. Data

| Item | Value |
|---|---|
| Heightmap | `Image`, `FORMAT_RF` (32-bit float, 1 channel) |
| Heightmap res | 513 × 513 over 400 m -> **0.78 m/px** (config 257 / 513 / 1025) |
| Mesh res | 256 × 256 quads over 400 m -> **1.56 m/quad**, 131 k tris |
| Chunks | 8 × 8, each 32 × 32 quads -> one `MeshInstance3D` per chunk |
| Height range | **-8.0 … 80.0 m** (negative = water bed; see ADR-006) |
| Water level | `0.0 m` |
| Splat map | `Image.FORMAT_RGBA8` 513², R=grass G=pavement B=dirt A=rock |

Memory: 513² × 4 B ≈ 1.05 MB height + 1.05 MB splat. Trivial. Mesh: 131 k tris is nothing; the
cost is **rebuilding**. Never rebuild the whole canvas per brush tick — rebuild dirty chunks only.

## 2. `TerrainCanvas`

```gdscript
class_name TerrainCanvas
extends Node3D

var config: TerrainConfig
var _heights: Image          # FORMAT_RF, 513x513
var _chunks: Array[MeshInstance3D]
var _dirty_chunks: Dictionary = {}

func get_height_at(x: float, z: float) -> float          # bilinear sample
func get_normal_at(x: float, z: float) -> Vector3        # central differences
func set_height_at(x: float, z: float, h: float) -> void
func get_span_height(rect: Rect2) -> Dictionary          # {"min": float, "max": float, "mean": float}
func mark_rect_dirty(rect: Rect2) -> void
func flush_dirty() -> void                               # called at most every 100 ms
```

- World→pixel: `px = (x + 200.0) / 400.0 * (res - 1)`. Snap to int, clamp to `[0, res-1]`.
- **Mesh build** (per chunk): read the heightmap with one extra ring of skirt vertices so chunk
  seams cannot crack; `SurfaceTool.begin(Mesh.PRIMITIVE_TRIANGLES)`; per vertex set
  `POSITION`, `NORMAL` (from `get_normal_at`), `UV` = plan position / 8.0 (world-space tiling),
  `UV2` = splat weights packed from the splat map. `generate_tangents()` after normals.
- **Winding**: with the quad's corners in ring order (x0,z0), (x0,z1), (x1,z1), (x1,z0), append
  `0,1,2, 2,3,0` (both triangles share the 0–2 diagonal; `2,3,1` would overlap the first triangle
  and leave a hole in every quad). Then verify one triangle per chunk with
  `Geom2D.faces_up(a, b, c)`; if false, swap `1` and `2` everywhere. Godot draws the front face when
  the vertices run **clockwise as seen by the viewer**, so "visible from above" means
  `Plane(a, b, c).normal.y > 0`, i.e. the right-hand `(b-a).cross(c-a).y` is **negative**. Never
  hand-roll the cross product; the sign is the trap. Encode this check as an assert in
  `flush_dirty()` — a flipped chunk is invisible from above and brutal to debug later.
- **Chunk culling**: `visibility_range_begin/end` per chunk by distance, and `cast_shadow` only for
  chunks within 120 m.

## 3. Brush (`TerrainBrush`)

Modes: `RAISE`, `LOWER`, `FLATTEN`, `SMOOTH`, `WATER`.

State per stroke: `center`, `radius_m` (2…40), `strength` (0…1), `falloff` (`smoothstep`),
`target_height` (captured on the first tick for `FLATTEN`/`WATER`).

```
for each pixel in the brush disc:
    d  = distance(pixel_world, center) / radius
    if d > 1: continue
    w  = 1.0 - smoothstep(0.0, 1.0, d)        # falloff LUT of 64 entries, not per-pixel pow
    dt = tick_seconds * strength * MAX_RATE    # MAX_RATE = 6.0 m/s at strength 1
    RAISE:   h = h + dt * w
    LOWER:   h = h - dt * w
    FLATTEN: h = lerp(h, target_height, clamp(dt * w / max(target_delta, 0.001), 0, 1))
    SMOOTH:  h = lerp(h, blur3x3(h), clamp(w * strength, 0, 1))
    WATER:   h = lerp(h, min(h, WATER_LEVEL - depth), w)
    h = clampf(h, -8.0, 80.0)
```

- **Determinism**: the brush is a pure function of (heightmap, stroke params, tick dt). No RNG.
  A headless test can replay a stroke and compare byte-identical heightmaps.
- **Undo**: `TerrainCommand` stores `rect: Rect2`, `before: PackedByteArray`
  (`Image.get_region(rect).get_data()`), `after: PackedByteArray`. Undo = `set_data` the before
  bytes into the region. This is exact, cheap (a 40 m brush at 0.78 m/px ≈ 100 KB) and dodges every
  "replay the delta" rounding bug.
- **One command per stroke**, not per tick: `ToolService.cancel()` discards the pending command and
  restores `before`.

## 4. Site preparation (`SitePrepCalculator`)

```gdscript
static func grading_volume(heights: PackedFloat32Array, footprint: PackedVector2Array, target_y: float, cell_area: float) -> Dictionary
	# -> {"cut_m3": float, "fill_m3": float, "net_m3": float}
static func grading_fee_cents(volume: Dictionary) -> int
static func demolition_surcharge_cents(footprint: PackedVector2Array, blockers: Array[Dictionary]) -> int
```

- Sample the heightmap on a **0.5 m lattice clipped to the footprint's AABB**, keep samples whose
  `Vector2` is inside the polygon (`Geometry2D.is_point_in_polygon`). `cut += max(h - target_y, 0) *
  cell_area`, `fill += max(target_y - h, 0) * cell_area`.
- `target_y` = **planar mean** of the samples (the design doc's rule), rounded to 0.05 m.
- Fee: `GRADING_RATE_CENTS_PER_M3 = 1200` (=$12/m³) + `DEMOLITION_PER_M2 = 4500` ($45/m²) for
  overlapping structures. Constants live in `data/TerrainConfig.gd` so the UI preview and the
  command charge the same number.
- Validate the analytic cases in tests: flat ground -> 0 volume; a 1 m cut over a 10 × 10 m
  footprint -> 100 m³ (allow ±2 % for boundary sampling).

## 4b. Construction grading (`SiteGrading`)

Community commits and revisions, `RoadCommand` and `ZoneCommand` lot creation grade the ground
through `SiteGrading.apply_to_terrain(site)` and keep the returned token for `undo()`/`redo()`.
Build a site with `community_site()`, `road_site()` or `lot_site()`. Rules: grade before the road
enters the network (or list its ids in `own_segments`); a road's stored heights must be re-read from
the graded ground; water, existing roads and other lots are held; earthworks are not billed.
Tests: `tests/test_cp_site_grading.gd`.

## 5. Water (`WaterPlane`)

Single 400 × 400 quad at `y = 0.0`, subdivided 64 × 64 for vertex ripples. Depth-faded shader:

```glsl
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 shallow_color : source_color = vec4(0.16, 0.48, 0.52, 0.55);
uniform vec4 deep_color    : source_color = vec4(0.04, 0.13, 0.22, 0.92);
uniform float depth_scale = 2.0;
uniform float foam_width  = 0.35;

float linear_depth(float d, mat4 inv_proj) {
	vec4 view = inv_proj * vec4(vec3(d), 1.0);
	return -(view.z / view.w);
}

void fragment() {
	float scene_z = linear_depth(texture(depth_tex, SCREEN_UV).r, INV_PROJECTION_MATRIX);
	float frag_z  = -VERTEX.z;
	float depth_m = max(scene_z - frag_z, 0.0);
	float t = clamp(depth_m / depth_scale, 0.0, 1.0);
	ALBEDO    = mix(shallow_color.rgb, deep_color.rgb, t);
	float foam = 1.0 - smoothstep(0.0, foam_width, depth_m);
	ALBEDO    = mix(ALBEDO, vec3(0.95), foam * 0.6);
	ALPHA     = mix(shallow_color.a, deep_color.a, t);
	ROUGHNESS = mix(0.05, 0.25, t);
}
```

- Render on a dedicated `VisualInstance3D` layer so the minimap camera and the glass blur can skip it.
- Water does not collide; selection raycasts hit terrain, and `TerrainService.raycast_ground` returns
  `hit = true` for submerged ground with `normal = UP`.

## 6. Terrain surface material

`terrain_surface.gdshader` (spatial, triplanar-ish):

- `ALBEDO` = blend of 4 world-space-tiled textures (grass, asphalt, dirt, rock) using `UV2` weights,
  weighted also by slope (`NORMAL.y`): rock above 35°, dirt on 20–35°.
- Height-tinted: darker in water beds (below 0 m) so submerged terrain reads as murky.
- `ROUGHNESS = 0.9` everywhere; keep it matte so the SSAO and shadows read.
- No vertex-color painting in 0.1. A paint tool is a 0.4 stretch goal.

## 7. Performance budget

| Operation | Budget |
|---|---|
| One brush tick (40 m radius, 513² map) | < 3 ms |
| Dirty chunk rebuild (32 × 32 quads) | < 2 ms |
| `flush_dirty()` per frame | ≤ 4 chunks |
| Full rebuild (scenario load) | < 400 ms, run on `WorkerThreadPool` |
| Water plane vertex update | 30 Hz, on a 4k-vertex mesh |

## 8. Tests (`tests/test_terrain_math.gd`)

1. Heightmap world↔pixel round-trip within one pixel for 1 000 random points.
2. `set_height_at` clamps at -8 and 80.
3. A raise stroke for N ticks produces a monotonic cone whose peak ≈ `N * dt * strength * MAX_RATE`.
4. Stroke replay is byte-identical (determinism).
5. `TerrainCommand` undo restores the heightmap byte-for-byte.
6. Grading volume: flat = 0, known box cut = analytic ± 2 %.
7. Chunk winding: every chunk's first triangle passes `Geom2D.faces_up()` (Godot front face toward +Y).
8. `get_height_at` at a chunk border agrees with the neighbouring chunk's mesh vertex (no seam cracks).

## 9. Verify

```bash
scripts/check.sh res://systems/terrain/TerrainCanvas.gd
scripts/test.sh terrain
```

Windowed: raise a hill, orbit to a grazing angle, confirm no seam cracks or flipped faces, then
`Ctrl+Z` and confirm the surface returns exactly (not approximately).
