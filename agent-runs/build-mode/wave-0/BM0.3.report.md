## BM0.3 — T · Terrain: ground, cover and surface audit (read only)

Revision: HEAD `87e35f9`, shared dirty tree. Vehicle files, then `TerrainDrape.gd` and its test, were being edited by others; none is relied on here. Someone else committed `020cae3` ("update bridges and cars") after the measurements; it includes my probe and logs and changes none of the files cited below. No source, test, content or settings file changed by me.

### Commands (Git Bash, 16:26–16:34)

| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh contract` | 0 |
| `bash scripts/test.sh landscape` | 0 |
| `bash scripts/test.sh terrain` | 0 |
| `bash scripts/test.sh` (66557 assertions, 0 failures) | 0 |
| `bash scripts/test.sh architecture` | 0 |
| probe headless / probe `-- --render` | 0 / 0 |
| `godot --path . -- --dev` | **NOT RUN** |

Evidence in `BM0.3.evidence/`: `probe.gd`, `probe_body.gd`, `probe-headless.log`, `probe-render.log`, suite logs, `exits.txt`, six PNGs.

**Windowed check (open district, edit template and house, cancel, apply, undo, reload): NOT RUN**, left to BM0.1 per run rules §8. No district, treasury or existing on-screen defect is recorded. The PNGs come from a bare probe scene (no HUD, sky or buildings).

### 1. What holds the ground today

| Item | Fact | Where |
|---|---|---|
| Heights | float32, 513², 0.78 m/px on a 400 m district; bilinear `get_height_at` | `TerrainCanvas.gd:216` |
| Drawn mesh | 1.56 m quads, two flat triangles, 50 m chunks, ≤4 rebuilt per frame | `TerrainMeshBuilder.gd:30-141`, `TerrainCanvas.gd:454` |
| Larger districts | >400 m uses 1025/512/16; at 1600 m that is 1.56 m/px, 3.1 m quads | `TerrainRoot.gd:28-31` |
| Gap, drawn vs `get_height_at` | generated landscape: p50 2 mm, p95 8 mm, **max 22 mm** (20 000 points) | probe |
| Cover map | RGBA8 at heightmap resolution: sand, paving, trail; alpha = plant mix + density | `TerrainCanvas.gd:42-43`, `TerrainBrush.gd:21` |
| Splat map | saved and fed to the shader but never written after init | `TerrainCanvas.gd:54-56` |
| Terrain shader | procedural grass/dirt/rock by slope; cover map paints sand, stone, trail colour. No displacement, no wind | `terrain_surface.gdshader` |
| Builder lawn | separate flat 600 m plane at y=-0.02 with its own palette; not the district ground | `studio_grass.gdshader`, `BlockBuilder.gd:239-248`, `BuildingStudio.gd:3299-3311` |
| Lot entrance paths | **a fourth path surface**: cosmetic stone boxes, top about +9 cm, follow no `RoadProfile` | `LotGardens.gd` `_entrances`, `GardenKit.gd:34-35` |
| Road/path bands | paths are one band, lift `CURB_RISE` 0.15 m + `SURFACE_LIFT_M` 0.06 m; materials are only asphalt, sidewalk, markings | `RoadProfile.gd:33,154-157`, `RoadMeshBuilder.gd:17,429` |
| Path draping | flat cross-section at the **highest** ground under width + 0.3 m, then +0.03 | `RoadMeshBuilder.gd:333-365` |
| Path grading | hand-drawn paths do not grade; walk/bike classes are ungraded | `RoadCommand.gd:129`, `SiteGrading.gd` `UNGRADED_CLASSES` |

**Height revisions.** The canvas revision bumps per region write (`TerrainCanvas.gd:626`); `TerrainService` keeps its own counter and emits `terrain_edited` at most once a frame (`TerrainService.gd` `_on_heights_changed`, `_process`). **Cover edits bump neither**; only `cover_changed` fires (`TerrainCanvas.gd:513`). Roads rebuild on `terrain_edited` when the rect touches one (`RoadRoot.gd:175`).

**Protection mask.** One binary mask serves both the brush and planting (`TerrainProtection.gd:19`, `TerrainTool.gd` `begin_stroke`, `LandscapePlants.gd` `_process`). It covers road/path capsules (half width + one pixel), building footprints and **the whole polygon of any lot with a building**, so `LandscapePlants` puts nothing on built lots; `LotGardens` fills them instead.

**Batching.** 48 m tiles, 4 m cells, seeded by position; one `MultiMesh` per species per tile; detail to 210 m; only trees have a far mesh (`LandscapePlants.gd:6-12,306-328`). Any road or building change dirties **every** tile, 6 rebuilt per frame (`:64-67,118`). Plant origin only is tested against the mask, so canopies can overhang.

**Undo.** One stroke = one `TerrainCommand` holding height and cover bytes (`TerrainTool.gd` `commit`, `TerrainCommand.gd`). Plants are derived, never saved. Cover saves as `landscape_cover`; a missing key loads blank (`TerrainCanvas.gd` `load_state`), so a new optional layer can follow the same pattern.

**Wind.** Only `foliage.gdshader:21` (a `TIME` sine on tinted foliage). Trunks, flowers without a tint, gardens and builder lawn are still. No shared wind source. `lawn_height` in `ui/config/config_schemas.gd:177` has no consumer found.

### 2. Downhill cross-section (natural slope 10 %, at (142.5, -125.3))

Path 3.2 m along the contour, so the section falls with the slope. Metres.

| offset | ground (data) | ground (drawn) | walkway today | walker feet | dirt -4.5 cm | gravel +1 cm | paving +4 cm |
|---|---|---|---|---|---|---|---|
| -1.6 | 2.596 | 2.591 | 2.867 | 2.596 | 2.551 | 2.606 | 2.636 |
| -0.8 | 2.517 | 2.513 | 2.867 | 2.517 | 2.472 | 2.527 | 2.557 |
| 0.0 | 2.438 | 2.436 | 2.867 | 2.438 | 2.393 | 2.448 | 2.478 |
| +0.8 | 2.365 | 2.368 | 2.867 | 2.365 | 2.320 | 2.375 | 2.405 |
| +1.6 | 2.296 | 2.295 | 2.867 | 2.296 | 2.251 | 2.306 | 2.336 |

Path running straight downhill: the walkway top is 29 cm above centre ground. The dirt, gravel and paving columns are targets (plan offsets from original local ground); none exists yet. "Walkway today" is computed with the real `RoadMeshBuilder.drape` plus lifts.

### 3. Where visuals and pedestrian height disagree

1. Walkers are placed at terrain height (`CrowdRenderer.gd:281,340,375`) while a path surface sits 29–43 cm higher here (60 cm at the downhill edge). From code and probe; not observed on screen.
2. `SidewalkGraph.gd:139-145` computes a third height (node-to-node line + 0.15, no drape, no 0.06). The crowd renderer does not use it.
3. Drawn ground differs from `get_height_at` by up to 22 mm, more than the whole gravel offset. A thin ribbon sampled from data would poke through or float.
4. Walker ground height refreshes only every `GROUND_INTERVAL_TICKS`.

### 4. Can the terrain hold a dip? Not for narrow paths

4.5 cm carved into the heightmap, 40 lattice positions, two headings. Depth at centre as a share of target:

| path width | drawn mean | drawn worst | data mean | spill past edge |
|---|---|---|---|---|
| 0.6 m | 0.34–0.44 | **0** | 0.61 | up to 1.35 m |
| 1.0 m | 0.53–0.67 | **0** | 0.86 | up to 1.35 m |
| 1.6 m | 0.76–0.91 | 0.53 | 1.00 | up to 1.35 m |
| 2.4 m | 0.94–1.00 | 0.78 | 1.00 | up to 1.35 m |
| 3.2 m | 1.00 | 1.00 | 1.00 | up to 1.35 m |

Writing the heightmap also risks cumulative sinking on replace, and the brush mask already locks ground under paths.

### 5. Proposed reversible surface treatment (BM5.1 / BM5.2)

- **Never write path offsets into the heightmap.** Derive them from the path ribbons; rebuild = base + current ribbons, so replace/delete/undo cannot accumulate.
- Where a dirt ribbon crosses quads, `TerrainMeshBuilder` subdivides those quads (8×8, about 0.2 m) and adds `offset(distance to centreline)` with a feather. Base height inside them is the **drawn triangle**, and the offset is zero on the outer ring, so coarse neighbours meet without cracks. Where paths overlap, take one value by priority or strongest coverage, never a sum.
- Gravel, brick, concrete, flagstone sit above ground: R's ribbon samples the drawn height and adds its offset, with a skirt down to ground. No terrain refinement needed. No "highest point across width" drape for path kinds.
- **Too coarse or over budget** (refinement refused): keep base ground, draw the dirt ribbon at +5 mm with a darkened centre and feathered edge, and report it as visual-only so walkers use the same value. Refinement works on 3.1 m quads too; only cost grows.
- Rough cost: 100 m of 1 m path touches about 200 quads, about 25 k triangles. Estimate, not measured.

Interface example (proposal, fixtures can use it now):

```gdscript
# R provides: ServiceLocator &"path_surfaces"   (T consumes; null = no paths)
signal surfaces_changed(rect: Rect2)
func get_surface_ribbons(rect: Rect2) -> Array[Dictionary]
# {id: StringName, points: PackedVector2Array, half_widths: PackedFloat32Array,
#  material: &"dirt", offset_m: -0.045, feather_m: 0.25, priority: 0}
# T provides on TerrainService (additive)
func get_drawn_height_at(x: float, z: float) -> float    # triangle actually rendered
func get_surface_height_at(x: float, z: float) -> float  # drawn + path offset
```

### 6. Removal scenario (probe, passes)

| Step | Result |
|---|---|
| 1 paint wildflowers 96×96 m | 4475 instances (grass 2378, daisy 1357, lupine 602, rose 138) |
| 2–3 draw a 1.0 m path through it | 92 hidden; nearest plant 1.18 m from centreline (bare corridor about 2.4 m) |
| 4 undo the path | planting **identical** to step 1 (every transform) |
| 5 clear cover | 0 instances |
| 6 restore cover bytes | **identical** to step 1 |

Buildings and lots were not exercised in the probe.

### 7. Vegetation cost baseline

Conditions: RX 9060 XT, Forward+, 1440×900, vsync off, generated 400 m landscape, seed 20261, bare scene. Other sessions were working on the machine.

| Fixture (CPU, headless) | instances | MultiMesh nodes | full replant total / worst frame |
|---|---|---|---|
| outskirts ring only | 1083 ring | 233 | first build 5 ms |
| meadow 80×80 | 3099 | 265 | 15 / 15 ms |
| woodland 80×80 | 1598 | 329 | 8 / 8 ms |
| woodland 384×384 | 36837 | 1769 | 183 ms over 11 frames / 17 ms |

| Rendered | view | draw calls | primitives | frame p50 / p95 ms |
|---|---|---|---|---|
| bare | grass / district | 98 / 144 | 0.24 M / 0.43 M | 1.25/1.38 · 1.85/2.12 |
| meadow 80×80 | grass / district | 211 / 144 | 7.5 M / 0.43 M | 3.29/3.59 · 1.89/2.17 |
| woodland 384×384 | grass / district | 839 / 491 | **48.4 M** / 7.5 M | 16.32/16.82 · 4.49/5.27 |

- Live woodland drag (radius 22): plant rebuild p50 1.5 ms, p95 3.1 ms.
- **`TerrainProtection.build_mask` with 20 straight 300 m paths: 406 ms** (headless). It runs synchronously on the first replant after a road or building change and on every brush press. More paths will make this worse.
- Meadow draws nothing extra at the district view (plants stop at 210 m), which BM4.1 "read at different distances" must address.
- Near triangles per instance: oak 6265, maple 5648, fir 3648, rose 1368, daisy 755, grass 155.

**BM0.1 should retake**, on a quiet machine inside `Main`: all frame times and CPU ms. Counts, triangles and instance numbers are deterministic. Not recorded: peak memory, input latency, the plan's seven-scene matrix.

### 8. Ownership proposal

| Concern | Owner | Files |
|---|---|---|
| Base heights, cover, ground offset, undo | T | `TerrainCanvas`, `TerrainMeshBuilder`, `TerrainService`, `TerrainCommand` |
| Path centreline, width, material id, ribbon and edge mesh | R | `RoadProfile`, `RoadSegment`, `RoadMeshBuilder`, `RoadRoot` |
| Planting clearance and soft fringe | T, from R's ribbons | `TerrainProtection` (split brush lock from float plant coverage), `LandscapePlants` |
| Wind source / mesh weights / application | C (BM4.5) / A (BM4.2) / T and B | |
| Builder lawn | B (BM4.3) | `studio_grass.gdshader`, `BlockBuilder`, `BuildingStudio` |

### 9. For BM0.1: decisions and requests (I did not edit the contract log)

| Need | Caller | Fallback | Blocks |
|---|---|---|---|
| Additive `TerrainService.get_drawn_height_at` / `get_surface_height_at` | R ribbons, crowd, placement | `get_height_at` | BM5.1, BM5.2 |
| `&"path_surfaces"` ribbon provider and `surfaces_changed` | T | fixture ribbons | BM5.2 |
| **No BM prompt owns `systems/sim/tier_b/CrowdRenderer.gd`** (BM11.5 writes `systems/mobility` only) | walkers on dips and raised paving | walkers stay at terrain height | path acceptance |
| **No BM prompt owns `LotGardens.gd` / `scenes/world/GardenKit.gd`** | lot paths and gardens beside new paths | left as they are | BM4.1, BM5.x |
| BM4.2 scope omits `assets/models/quaternius/nature/` (`foliage.gdshader`, `nature_mesh.gd`) | wind on existing planting | only new meshes sway | BM4.x |
| BM4.1 "ordinary lawns" needs the whole-lot mask relaxed to footprint + paths | T | built lots stay bare of T planting | BM4.1, BM4.3 |

### 10. Coverage gaps and risks

No tests exist for: drawn-vs-data height, plant clearance distance, path cross-section on a slope, walker height on a path, `build_mask` time, whole-lot masking, planting restored after path undo (probe only). Cover edits having no revision will trip any cache keyed on `TerrainService.get_revision`.
