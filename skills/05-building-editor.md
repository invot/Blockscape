# 05 — Building Editor, Roofs, Blueprints & Placement

Owner lane: **B**. Files: `systems/building_editor/**`, `data/WallSegment.gd`, `data/FloorData.gd`,
`data/BuildingBlueprint.gd`, `data/BuildingInstance.gd`.

## 1. Authoring model

Exterior shells only — no furniture, no interiors, no room detection. A blueprint is:

```
BuildingBlueprint
├─ id, name, save_version, style_id
├─ floors: Array[FloorData]
│   └─ FloorData: floor_index, ceiling_height, walls: Array[WallSegment], slab_polygon: PackedVector2Array
├─ roof_type: FLAT | GABLE | HIP | MANSARD | PARAPET
├─ facade_material_id: StringName
└─ props: Array[Dictionary]          # awnings, HVAC, signage: {prop_id, xform}
```

```gdscript
class_name WallSegment
extends Resource
enum Kind { STRAIGHT, DIAGONAL, ARC }
@export var start_pt: Vector2          # 0.25 m structural grid
@export var end_pt: Vector2
@export var kind: Kind = Kind.STRAIGHT
@export var height: float = 3.2
@export var thickness: float = 0.2
@export var material_id: StringName
@export var openings: Array[Dictionary]   # {kind:"door"|"window", t: 0..1, width, height, sill}
```

- The **structural grid is 0.25 m**. Walls snap to it; 45° segments emerge naturally (a 2:2 grid
  move), so there is no special "diagonal mode" in the data model — `kind` is presentation only.
- `ARC`: store the chord plus `arc_bulge` (sagitta/chord); tessellate into `ARC_SEGMENTS = 8`
  sub-segments at mesh time and keep the analytic form for cost so a curve is not "free" because it
  was tessellated coarsely.
- `openings` are parametric (`t` along the wall) so moving a wall drags its windows with it. Doors
  and windows are holes: build the wall as a grid of quads around each opening (4 quads per opening
  on a flat wall), not with CSG.

## 2. Floors, slabs, and what "closed" means

- A floor is a set of walls. The slab polygon is derived: walk the wall graph's outer boundary.
  If the graph has dangling wall ends, the boundary is not closeable -> **the floor has no slab**,
  which is legal while editing and blocks commit with "Close the outer walls" when placing.
- Upper floors inherit the slab of floor 0 unless the user edits them (simple, and it is what the
  mock's "Floor Level Navigator" implies).
- `ceiling_height` per floor (2.6 … 6.0 m), `FloorData.slab_polygon` cached.

## 3. Roofs — and the honest scope cut

| Type | Any polygon? | Method |
|---|---|---|
| `FLAT` | yes | slab at top, 0.3 m fascia |
| `PARAPET` | yes | flat + outline extruded 0.5–1.2 m, 0.15 m cap |
| `GABLE` | **convex only** | ridge along the longest AABB axis, two slopes |
| `HIP` | **convex only** | inset the footprint by `r` at the ridge height, ring of 4 slopes |
| `MANSARD` | **convex only** | two-stage hip (steep 70°, shallow 20°) |

Convexity test: every cross product of consecutive edges has the same sign. If the footprint is
concave and the user picks gable/hip, emit one toast and fall back to `FLAT` **without blocking the
commit** — silently producing garbage geometry is the failure mode to avoid, and refusing the whole
building over a roof is worse.

- Overhang: 0.4 m default, clamped so the roof does not overhang a neighbouring parcel.
- Roof area for costing = projected horizontal area × slope factor (`1 / cos(pitch)`).

## 4. Costing (`data/BuildingCosts.gd`, all **int cents**)

```gdscript
class_name BuildingCosts
extends RefCounted

const WALL_PER_M2 := 18500          # $185 / m² of wall face
const SLAB_PER_M2 := 12000          # $120 / m²
const ROOF_PER_M2 := {"FLAT": 9000, "GABLE": 14000, "HIP": 15500, "MANSARD": 19000, "PARAPET": 11000}
const OPENING_DOOR := 45000         # $450 each
const OPENING_WINDOW := 28000
const FACADE_MULT := {"brick": 1.15, "concrete": 1.0, "render": 0.95, "timber": 1.05}
```

`BuildingBlueprint.calculate_base_cost()` must be a **pure function of the blueprint** — no
terrain, no economy, no scene tree — because three different places price the same building (studio
HUD, placement ghost, command). If it is not pure, those three will disagree and a player will see
a price change on commit.

```
base = Σ walls (length * height * WALL_PER_M2)
     + Σ slabs (area * SLAB_PER_M2)
     + roof area * ROOF_PER_M2[type]
     + Σ openings
     + Σ props
     + storeys * FOUNDATION_PER_M2 * footprint_area
base *= FACADE_MULT[material]
```

Round once, at the end, to the nearest 100 cents. Test the arithmetic against a hand-computed
15 × 10 m single-storey brick box with 2 doors and 8 windows.

## 5. Blueprint library (`BlueprintLibrary`)

- Stored as `.tres` under `user://blueprints/` (player-authored), each with `save_version`.
- Save: `ResourceSaver.save(bp, "user://blueprints/%s.tres" % bp.id)`.
- Load: `ResourceLoader.load(path)`, then `migrate(from_version)` if needed.
- The stock library ships in `assets/blueprints/*.tres` (read-only) and is copied into `user://` on
  first save-to-library so shipping presets never get overwritten.
- **JSON export** (sharing) is a separate `to_json()`/`from_json()` pair. Every int is `int()`-cast
  on import because `JSON.parse_string` returns floats (see skill 00 §2), and every field is
  range-checked; a malformed blueprint must be refused, not half-loaded.

## 6. Placement (`BuildingPlacer` + `PlaceBuildingTool`)

Pipeline, in order, every time the pointer moves:

1. `TerrainService.raycast_ground()` -> footprint anchor.
2. Snap: world grid (`GridManager.snap_position`) or freeform per tool option.
3. Rotation: drag to rotate, `R` = +45°, `,`/`.` = ±15° precision.
4. **Validity**: inside district, no overlapping `BuildingInstance`, no road overlap, slope under the
   footprint < 25 % (else "Site too steep"), parcel zone allows the use (Residential lot cannot take
   an industrial shell).
5. **Cost**: `base + grading_fee + demolition_surcharge` from `SitePrepCalculator` using the
   *rotated* footprint.
6. Ghost material: valid = tint `#3d72c4` alpha 0.42, invalid = `#d1495b` alpha 0.42, both with a
   fresnel rim so the silhouette reads against any background.

`PlaceBuildingCommand.execute()`:

```
if not EconomyManager.can_afford(total): emit insufficient_funds; return false
EconomyManager.deduct(total, "Place %s" % bp.name)
TerrainCanvas.apply_grading(footprint, target_y)          # flatten under the slab
registry.add(instance)                                     # BuildingInstance: bp_id, xform, seed
EventBus.building_placed.emit(instance.id)                 # metrics/save listen
return true
```

`undo()` reverses in the opposite order and refunds the *exact* recorded amount (`cost_cents`), never
a recomputed one — recomputation after an undo of the grading would drift.

## 7. Studio (isolated viewport)

- `BuildingStudio.tscn`: own `SubViewport` with a 3/4 orbit camera, a 20 × 20 m ground grid, neutral
  HDRI-less lighting (three-point), and **no terrain, no city**.
- Entering the studio pauses the clock (not the game), hides the district HUD, shows the studio HUD
  (cost counter, floor navigator, cutaway toggle, asset drawers).
- Exit paths: "Save Blueprint to Library" (keeps the studio open), "Save & Place in Block" (closes
  the studio and hands the blueprint to `PlaceBuildingTool`), `Esc` (discard with confirm if dirty).
- Cutaway = a `Camera3D` near-plane offset (`near = floor_y + 0.1`), not a shader. Cheap and exact.

## 8. Walls -> mesh

`WallMeshBuilder.build(floor: FloorData) -> ArrayMesh`:

- For each wall: a box from `start` to `end`, `thickness` wide, `height` tall, with a wall cap.
- Openings: split the wall face into a 3 × 3 grid of quads around each opening (skipping the middle
  cell) — no CSG, no boolean geometry, deterministic vertex count.
- One surface per material (`brick`, `concrete`, `glass`, `trim`).
- `SurfaceTool` + `index()`; call `optimize_indices_for_cache()` at the end.
- Normals: axis-aligned faces get explicit normals; the cap gets `UP`. Never `generate_normals()`
  on a closed box (it smooths the corners).

## 9. Tests (`tests/test_building_math.gd`)

1. Hand-computed cost of the 15 × 10 brick box matches to the cent.
2. `calculate_base_cost()` purity: calling it twice returns identical values and mutates nothing.
3. Opening splitting: a 6 m wall with one 1.2 m window yields the expected quad count and no
   overlapping vertices.
4. Wall snapping: two walls sharing an endpoint stay welded after dragging one within 0.12 m.
5. Roof: gable on a 10 × 20 rectangle -> ridge along the 20 m axis, two slopes, exact area.
6. Concave footprint + gable -> falls back to flat and emits exactly one toast.
7. JSON round-trip of a blueprint preserves ints (the float trap) and refuses a corrupt file.
8. `PlaceBuildingCommand` undo restores treasury to the cent and removes the instance.

## 10. Verify

```bash
scripts/check.sh res://systems/building_editor/BuildingStudio.gd
scripts/test.sh building_math
```

Windowed: build a two-storey box with a gable roof, save it, place three copies on a slope, confirm
the grading surcharge differs per site and that undo removes the last one cleanly.
