# 04 — Zoning & Parcels

Owner lane: **Z**. Files: `systems/zoning/**`, `data/ZoneParcel.gd`.

## 1. `ZoneParcel`

```gdscript
class_name ZoneParcel
extends Resource

enum Zone { RESIDENTIAL, COMMERCIAL, CIVIC, INDUSTRIAL, PARK }

@export var id: StringName
@export var polygon: PackedVector2Array        # (x, z) plan coordinates, metres
@export var zone: Zone = Zone.RESIDENTIAL
@export var subdivision_id: StringName = &""
@export var density: int = 0                    # 0 low, 1 medium, 2 high
@export var area_m2: float = 0.0                # cached, recomputed on set_polygon

func get_area() -> float
func get_centroid() -> Vector2
func distance_to_boundary(p: Vector2) -> float
```

Rules:

- `polygon` is stored **closed implicitly** (first point is not repeated).
- Vertices are snapped to `GridManager.grid_snap_increment` on insert, then deduped (a vertex within
  0.05 m of its neighbour is dropped).
- `area_m2` is cached; `polygon` is never mutated in place — assign a new array and call
  `recompute()`.

## 2. Polygon hygiene (`core/Geom2D.gd` — shared, provided in Wave 0)

Do not write your own triangulation or winding logic; four lanes need it and they must agree.

```gdscript
static func signed_area(poly: PackedVector2Array) -> float      # >0 = CCW in (x, z)
static func to_ccw(poly: PackedVector2Array) -> PackedVector2Array
static func is_simple(poly: PackedVector2Array) -> bool         # no self-intersection
static func triangulate(poly: PackedVector2Array) -> PackedInt32Array   # CCW input, may be empty
static func faces_up(a: Vector3, b: Vector3, c: Vector3) -> bool        # Godot front face toward +Y
static func ensure_upward(mesh_arrays: Array, indices: PackedInt32Array) -> void
```

- Godot's `Geometry2D.is_polygon_clockwise()` is a plain shoelace test (`signed_area < 0`), **not** a
  screen-space predicate — verified on 4.8-beta3: `(0,0),(0,1),(1,1),(1,0)` → `true` with shoelace
  `-1.0`; the reverse → `false` with `+1.0`. It is not wrong, but "clockwise" is ambiguous once we are
  in plan space `(x, z)` rather than screen space `(x, y)`. One definition wins: `Geom2D.signed_area()`.
- `triangulate()` returns `PackedInt32Array()` on failure. **Empty means invalid** — validate first
  with `is_simple()` and a minimum area check, then treat empty as a refused placement.
- **"Up" is Godot's front face, not the right-hand normal.** Godot draws a triangle's front when its
  vertices run clockwise as seen by the viewer, so its face normal is `Plane(a, b, c).normal`
  `== (c-a).cross(b-a)`. A triangle visible from above has `(b-a).cross(c-a).y < 0` — verified on
  4.8-beta3 against `PlaneMesh` and `SurfaceTool.generate_normals()`. A CCW plan polygon lifted to
  `(x, 0, z)` already faces up. Test with `Geom2D.faces_up()`; never re-derive the sign.
- `ensure_upward()` checks `faces_up()` per triangle; if the majority face down it reverses the
  index triplets once. Cheap insurance for every generated surface.

## 3. Creation modes (`ParcelTool`)

| Mode | Behaviour |
|---|---|
| `Marquee` | Drag a rect; clipped to district bounds; existing parcels subtracted |
| `Polygon` | Click vertices, `Enter`/double-click closes, `Backspace` removes the last vertex |
| `Frontage` | Click a road edge; parcel auto-generated from that edge with the tool's depth/width |
| `Erase` | Marquee that removes parcels (whole parcels, not partial cuts) |

All four produce **one command per completed shape**.

### Frontage fill (the one that has to feel good)

```gdscript
func build_frontage(edge: Dictionary, depth: float, setback: float, max_width: float) -> PackedVector2Array:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var t := (b - a).normalized()
	var n := Vector2(-t.y, t.x)                 # left normal in plan space
	var mid := (a + b) * 0.5
	# 1. depth is measured *away from the road*, on the side the cursor is on
	if n.dot(cursor_xz - mid) < 0.0:
		n = -n
	var o := a + n * setback
	var e := b + n * setback
	# 2. clamp width to max_width, centred on the clicked point
	var half := minf(a.distance_to(b), max_width) * 0.5
	var c := cursor_xz.lerp(mid, 0.5)
	...
	return PackedVector2Array([o, e, e + n * depth, o + n * depth])
```

Then: `clip to district bounds` -> `subtract existing parcels` -> `subtract road cross-sections`
(a parcel must not sit on the asphalt) -> `keep the largest remaining piece` -> `validate`.

- Setback comes from the profile's sidewalk width, plus the tool's extra setback slider.
- A parcel with a resulting area < 20 m² is refused with a toast ("Lot too small").
- Depth is measured from the **curb**, not the centreline.

### Marquee / Erase UX

- Live preview outline; invalid state (touching nothing, < 20 m²) tints red and refuses on release.
- Erase previews which parcels are affected and their total area in the tooltip.

## 4. Registry (`ParcelManager`)

```gdscript
class_name ParcelManager
extends Node

signal parcel_added(parcel_id: StringName)
signal parcel_removed(parcel_id: StringName)

func get_parcels() -> Array[ZoneParcel]
func get_parcel(id: StringName) -> ZoneParcel
func parcel_at(world_xz: Vector2) -> ZoneParcel            # uniform 10 m index
func parcels_in_rect(rect: Rect2) -> Array[ZoneParcel]
func add_parcel(p: ZoneParcel) -> bool
func remove_parcel(id: StringName) -> bool
func get_zone_at(world_xz: Vector2) -> int                  # -1 if none
```

- Registered as `ServiceLocator.register(&"parcels", self)` in `_ready()`.
- Uniform grid index (10 m cells) for `parcel_at`; rebuild the index lazily on a dirty flag so a
  500-parcel city queries in O(1) during placement preview.
- **Must work with zero roads.** `RoadService` is an empty stub in Wave 0/1 for this lane's tests;
  encode that in `test_zoning.gd` so the frontage tool degrades instead of crashing.

## 5. Overlay rendering (`ZoneOverlayMesh`)

- One `ArrayMesh` for **all** parcels, at `terrain_height + 0.06 m`, rebuilt on any parcel change
  (debounced 150 ms). 500 parcels ≈ 2 k triangles. Never one node per parcel.
- Per-vertex `COLOR` carries the zone colour; one material, `vertex_color_use_as_albedo = true`.
- `zone_fill.gdshader` (spatial): `render_mode blend_mix, unshaded, cull_disabled, depth_draw_never`;
  diagonal hatch from `UV` at 8 px, alpha 0.16 base / 0.42 when the parcel is hovered or selected
  (uniform `highlight_ids` as an `ImageTexture` lookup is overkill — pass a `PackedInt32Array` of
  ids via `set_instance_shader_parameter` only if it becomes a bottleneck; per-vertex `COLOR.a`
  is enough for 0.1).
- Draw order: beneath roads, above terrain. Set `render_priority` on the material, don't fight it
  with offsets in depth space.
- Selected parcel gets a 2 px outline: build it as a line strip in the same mesh (a second surface
  with `PRIMITIVE_LINES`) rather than a separate `ImmediateMesh`.

## 6. Commands

`ZoneCommand` (create / delete) and `RezoneCommand` (change `zone`/`density` in place).

- `execute()` deducts `ZONING_FEE_CENTS_PER_M2 * area` (skip for `PARK`), registers the parcel,
  emits `parcel_changed`, marks the overlay dirty.
- `undo()` restores the previous polygon/zone verbatim (store the whole `ZoneParcel` snapshot — they
  are small) and refunds.
- Erase stores the removed parcels + their index so undo restores ids (ids matter: buildings and
  inspections reference them).

## 7. Tests (`tests/test_zoning.gd`)

1. `signed_area` of a CCW square is positive; `to_ccw` is idempotent.
2. `is_simple` rejects a bow-tie and accepts a concave "L".
3. `triangulate` of a concave L yields `3 * (n - 2)` indices and every triangle faces up.
4. Frontage fill: a 30 m edge, depth 25, setback 4 -> resulting area ≈ `30 * 25` minus clips (± 3 %).
5. Frontage fill on the **right** side of a road produces a polygon on the right (sign of the
   centroid offset relative to the tangent).
6. Zero-road case: frontage tool returns `false` and emits one toast, no error spam.
7. Overlap: two overlapping marquees -> the second is clipped, total area equals the union.
8. `parcel_at` on a 3 × 3 grid of parcels returns the expected id for 200 random points (index
   consistency with `Geometry2D.is_point_in_polygon`).
9. Undo of a create removes the parcel and refunds exactly `ZONING_FEE_CENTS_PER_M2 * area`.

## 8. Verify

```bash
scripts/check.sh res://systems/zoning/ParcelManager.gd
scripts/test.sh zoning
```

Windowed: draw an L-shaped parcel, confirm the fill is visible from above and from a 30° camera
angle, hover it (highlight), undo, redo, then reload the scene and confirm the parcel is gone.
