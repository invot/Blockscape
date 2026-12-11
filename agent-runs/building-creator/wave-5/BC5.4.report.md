## BC5.4 — Compile buildings for district rendering (lane B, runtime bake)

**Verdict: PASS for the lane.** The runtime module compiles a resolved exterior into one
immutable `RuntimeAsset`: static groups keep one `ArrayMesh` surface per palette material,
compatible repeated components become `MultiMeshInstance3D` batches, roofs/details/site/massing
come straight from the BC4.2 assembly groups, and a legacy shell keeps the existing
`BuildingShellBuilder` path. Cache keys are canonical value hashes, so an equal blueprint that
went through a `.tres` reload reuses the same asset even though the old `get_signature()`
changes. 202 assertions pass and the full gate is green. The registry hookup is deliberately
left to the integrator.

---

### 1. Files

Created (all inside the grant):

- `systems/building_editor/features/runtime/runtime_value_key.gd` — canonical, order-independent
  value key and geometry key (FNV-1a 64, sorted dictionary keys, quantised floats)
- `systems/building_editor/features/runtime/runtime_batch.gd` — prototype + transforms +
  per-material triangle counts
- `systems/building_editor/features/runtime/runtime_asset.gd` — immutable compiled building,
  per-group meshes, body collision shape, stats
- `systems/building_editor/features/runtime/runtime_bake.gd` — the builder (split → batch → merge)
- `systems/building_editor/features/runtime/runtime_bake_cache.gd` — key reuse, revision memo,
  prune, invalidate
- `systems/building_editor/features/runtime/runtime_bake_instance.gd` — `Node3D` mount for one
  building (static groups, batches, LOD, collision, occluders)
- `systems/building_editor/features/runtime/runtime_bake_district.gd` — one MultiMesh per
  (design, group) and per (design, component batch) across every placed copy
- `systems/building_editor/features/runtime/runtime_occlusion.gd` — safe occluder boxes for
  convex, courtyard and concave plans, merged across floors
- `systems/building_editor/features/runtime/runtime_bench.gd` + `runtime_bench_main.gd` — the
  windowed measurement scene (the entry script only starts it, because a `-s` script is compiled
  before project autoloads exist)
- `.uid` sidecars for every file above (Godot generated them)
- `tests/test_bc54_runtime.gd` + `.uid`
- `agent-runs/building-creator/wave-5/BC5.4.unbaked.png`, `BC5.4.baked.png`,
  `BC5.4.report.md`, `BC5.4.done`

Edited: **none.** `ExteriorAssembly.gd`, `BuildingShellBuilder.gd`, `BuildingRegistry.gd`,
`data/**`, `ui/**`, the other lanes and `docs/CONTRACT-REQUESTS.md` were read, never written.

---

### 2. What the bake does

1. **Key.** `RuntimeBake.key_for()` hashes `blueprint.to_dict()` plus the selected
   variant/colorway, the caller's `material_params` and the bake options with `RuntimeValueKey`.
   That encoder sorts every dictionary key, types every scalar and quantises floats, so the key
   depends on the value, not on insertion order.
2. **Split.** The shell becomes one component per storey (slab with courtyard holes plus walls),
   the facade one component per opening panel (glass, frame, mullion strip, reveal, trim) and one
   component per open-wall run, and each solved detail placement one component. Panels are
   recentred into a prototype quad plus a placement transform; a non-parallelogram panel keeps
   its exact quad as a static component, so coverage never drops.
3. **Batch.** Components with the same geometry key (kind + palette material list + quantised
   vertices/normals/indices) form a `RuntimeBatch` when there are at least `min_batch` of them
   (default 2). The key contains the whole material list, so a brick storey and a timber storey
   of the same shape never share a group, while the glass panes of all four storeys do.
4. **Join.** The remaining components merge back into one `ArrayMesh` per group, one indexed
   surface per material, with per-corner normals and palette material identity.
5. **Keep.** `roofs`, `site` and `massing` are the assembly group meshes unchanged. `site` is
   marked detached, so a caller that moves the building moves the apron separately.
6. **Fallback.** A blueprint without an authoring record, or one whose assembly cannot resolve,
   uses `BuildingShellBuilder.build_mesh()`: the exact existing path, one group, no batches.
7. **Occlusion.** A floor is one box only when its slab is convex and has no hole. Every other
   plan (courtyard ring, concave L) is decomposed into horizontal bands, and every band is inset
   by the wall thickness, so a courtyard or notch stays open and no occluder face reaches the
   outer wall plane where the windows are. Floor boxes with the same footprint merge vertically:
   a solid tower pays one occluder, not one per storey.
8. **Collision.** One `ConcavePolygonShape3D` from exactly the rendered building triangles
   (static + every batch instance), **excluding detached groups**: the apron renders but is not
   part of the body. Every copy of the design shares the shape.

`material_params` is an identity axis: it separates assets with different material parameters
but does not itself change geometry. That is what "key reuse by … material parameters" asks for;
applying an alternative palette is a material step, not a geometry bake.

---

### 3. Interface handoffs (exact)

```gdscript
# RuntimeBake (static)
static func key_for(blueprint: BuildingBlueprint, options: Dictionary = {}) -> String
static func build(blueprint: BuildingBlueprint, options: Dictionary = {},
        assembly: Dictionary = {}, key: String = "") -> RuntimeAsset
static func variant_identity(blueprint: BuildingBlueprint) -> Dictionary
        # {template_id, variant_id, colorway_id}; empty for a non-template shell
static func bake_options(options: Dictionary) -> Dictionary

# RuntimeValueKey (static)
static func of(value: Variant) -> String
static func canonical_text(value: Variant) -> String
static func geometry(mesh: ArrayMesh, material_ids: Array[StringName]) -> String

# RuntimeAsset (RefCounted)
var key: String; var blueprint_id: StringName; var variant_id: StringName
var colorway_id: StringName; var mode: StringName            # &"baked" | &"legacy_fallback"
var fallback_reason: String; var groups: Dictionary          # StringName -> ArrayMesh
var group_order: Array[StringName]; var batches: Array[RuntimeBatch]
var detached_groups: Array[StringName]                       # [&"site"]
var occlusion: Dictionary                                    # {mode, reason, boxes: Array[AABB]}
var options: Dictionary; var generation: int
var triangle_count: int; var static_triangle_count: int; var batched_triangle_count: int
var material_ids: Array[StringName]; var material_triangles: Dictionary  # StringName -> int
func local_bounds(skip: StringName = &"") -> AABB
func get_group_mesh(group_id: StringName) -> ArrayMesh
func is_detached(group_id: StringName) -> bool
func batch_instances() -> int
func expanded_triangle_count() -> int
func build_collision_shape() -> ConcavePolygonShape3D
func collision_triangle_count() -> int
func stats() -> Dictionary

# RuntimeBatch (RefCounted)
var kind: StringName; var geometry_key: String; var mesh: ArrayMesh
var transforms: Array[Transform3D]; var material_ids: Array[StringName]
var material_triangles: Dictionary
func count() -> int
func triangles() -> int
func bounds() -> AABB
func primary_material() -> StringName

# RuntimeBakeCache (RefCounted)
var max_entries: int = 32
func key_for(blueprint: BuildingBlueprint, options: Dictionary = {}) -> String
func get_asset(blueprint: BuildingBlueprint, options: Dictionary = {},
        assembly: Dictionary = {}, revision: int = -1) -> RuntimeAsset
func invalidate_key(key: String) -> bool
func invalidate_blueprint(blueprint_id: StringName) -> int
func prune(blueprint_id: StringName, keep_key: String) -> int
func has_key(key: String) -> bool
func size() -> int
func clear() -> void
func stats() -> Dictionary      # entries, builds, hits, key_computations, modes, …

# RuntimeBakeInstance (Node3D)
func setup(asset: RuntimeAsset, blueprint: BuildingBlueprint = null,
        options: Dictionary = {}) -> void
func sync(cache: RuntimeBakeCache) -> bool
func get_asset() -> RuntimeAsset
func get_static_nodes() -> Array[MeshInstance3D]
func get_batch_nodes() -> Array[MultiMeshInstance3D]
func get_occluder_nodes() -> Array[OccluderInstance3D]
func get_far_nodes() -> Array[MeshInstance3D]
func get_collision_body() -> StaticBody3D
func get_collision_shape_node() -> CollisionShape3D
func get_site_root() -> Node3D
func stats() -> Dictionary

# RuntimeBakeDistrict (Node3D)
func setup(cache: RuntimeBakeCache = null, options: Dictionary = {}) -> void
func set_entries(entries: Array) -> void        # BuildingInstance, or {id, blueprint, transform, revision}
func rebuild() -> void
func get_multimesh_nodes() -> Array[MultiMeshInstance3D]
func get_body_nodes() -> Array[StaticBody3D]
func get_occluder_roots() -> Array[Node3D]
func get_assets() -> Array[RuntimeAsset]
func get_entry_count() -> int
func stats() -> Dictionary                      # also carries `rebuild_ms`

# RuntimeOcclusion (static)
static func plan(blueprint: BuildingBlueprint, views: Array[Dictionary], origin: Vector2,
        options: Dictionary = {}) -> Dictionary   # {mode, reason, boxes: Array[AABB]}
```

Options (`RuntimeBake`):

| Key | Default | Meaning |
|---|---|---|
| `min_batch` | 2 | copies needed before a component becomes an instance group |
| `detail_cull` | 160.0 | `visibility_range_end` for facade/detail batches; `0` disables |
| `far_lod` | false | add one box impostor per design between `far_begin` and `far_end` |
| `far_begin` / `far_end` | 180 / 520 | impostor range |
| `occlusion` | `"safe_bands"` | `"box"`, `"safe_bands"` or `"none"` |
| `variant_id`, `colorway_id` | from the template stamp | forced variant identity for the key |
| `material_params` | `{}` | material identity; part of the key |
| mount only: `collision` | `"trimesh"` | `"trimesh"`, `"box"` or `"none"` |
| mount only: `collision_layer`, `occluders`, `collision_enabled` | 1, true, true | |

**Integration pointer (not done here):** `BuildingRegistry._create_display()` should mount a
`RuntimeBakeInstance` from `RuntimeBakeCache.get_asset(instance.blueprint, {}, {}, instance.revision)`
in place of the single `MeshInstance3D`, or the registry root should mount one
`RuntimeBakeDistrict` from `get_all()` and `rebuild()` on `building_placed`, `building_removed`
and `replace_blueprint`. The `revision` argument is what keeps a rebuild cheap: while it is
unchanged the canonical key is reused (measured: 43 ms warm rebuild for 64 towers). Omit it and
the key is hashed every time. `get_mesh_for()` stays as the ghost/preview path. No frozen
signature changes.

---

### 4. Measured result

Command (windowed, VSync off, isolated `APPDATA`, pinned engine through the resolver):

```bash
export APPDATA="$(cygpath -w "$(mktemp -d)")"
"$(bash scripts/godot.sh)" --path . -s res://systems/building_editor/features/runtime/runtime_bench.gd
```

Observed: exit 0, one `BC5.4_BENCH` JSON line, two screenshots written.

| Setting | Value |
|---|---|
| Engine | Godot 4.8-beta3 (official), `forward_plus` |
| CPU / GPU | AMD Ryzen 7 9700X · AMD Radeon RX 9060 XT, Vulkan 1.4.359 |
| Window | 1280 × 720, VSync disabled, `max_fps = 0` |
| Scene | 64 copies of one grounded 20-storey tower on a 300 m ring; 9,370 triangles per copy, 9 batches, 560 component instances |
| Camera | position (30, 210, 480) → target (0, 25, 0), fov 70; every copy in view |
| Samples | 24 warm-up frames + 180 measured frames per path |

Three runs, same machine and scene:

| Path | Avg frame | Draw calls (engine monitor) | Objects | FPS |
|---|---|---|---|---|
| Existing unbaked view (one mesh per copy, 64 `MeshInstance3D`) | 0.616 – 0.636 ms | 24 | 384 | 1573 – 1624 |
| Baked district, no distance culling | 0.649 – 0.658 ms | 13 | 13 | 1519 – 1540 |
| Baked district, detail LOD at 200 m | 0.571 – 0.595 ms | 4 | 4 | 1679 – 1750 |

**60 FPS:** reached on all three paths, with large headroom (the slowest is ~1519 FPS).
At this weight the frame time is GPU-light and the baked path is within ~5 % of the unbaked one
— the stable difference is in objects (384 → 13 → 4) and reported draw calls (24 → 13 → 4), and
the LOD path is clearly the fastest. The engine's draw-call monitor does not equal
objects × surfaces (384 objects report 24 calls), so the district's own estimate is also
recorded: 11 draw-producing nodes (2 static surfaces + 9 batches) for all 64 buildings and
599,680 triangles; 64 collision bodies and 64 occluder roots exist (physics/occlusion are not in
the frame-time number).

District stats from the same run: `buildings 64 · designs 1 · group_nodes 1 · batch_nodes 9 ·
batch_instances 35840 · triangles 599680 · collision_bodies 64 · occluder_roots 64`.

**Rebuild cost:** cold 222 – 248 ms (includes the first bake of the design), warm
**43 – 45 ms** for 64 buildings / 35,840 instances. The whole bench computes 2 canonical keys
(`cache: builds 1 · hits 128 · key_computations 2`), because the district resolves each entry
once and reuses the key while the revision is unchanged.

Reload probe from the same run: `old_signature_equal: false`, `canonical_key_equal: true` for the
same tower value after a dictionary reorder. This is exactly the integrator's observation, now
covered by `test_value_key_is_order_independent_and_survives_a_reload` (scrambled dictionary and
a real `.tres` save/load).

---

### 5. Acceptance evidence (tests)

`tests/test_bc54_runtime.gd`, 16 methods, **202 assertions, 0 failures**:

| Acceptance clause | Test |
|---|---|
| compatible repeated components share an instance group and differ in transforms | `test_repeated_components_share_an_instance_group` — identical storeys → one shell batch with 4 distinct transforms 3 m apart; 8 glass panes → one batch of 8 |
| repeated rails share a group | `test_repeated_rails_share_an_instance_group` — 4 linked storeys → one details batch of 4 |
| separate finishes never share a group incorrectly | `test_separate_finishes_never_share_a_batch` — two brick and two timber storeys → two groups, neither carries the other finish; the glass batch still holds all four |
| recompilation after edit invalidates output | `test_recompile_after_edit_invalidates_output` — new key, new generation, new material set, old key pruned and unreachable; `RuntimeBakeInstance.sync()` rebuilds once and then no-ops |
| baked extents and visible material choices match preview | `test_baked_extents_and_materials_match_the_preview` — bounds within 0.02 m and per-material triangle counts and surface areas equal to `ExteriorAssembly.assemble()` |
| static grouping by material | `test_static_surfaces_group_by_material` — one surface per material in every group, the painted storey carries `timber` |
| collision equals render coverage | `test_collision_covers_exactly_the_rendered_triangles` — faces / 3 == expanded triangles, one-sided, built once |
| the detached apron is not part of the body | `test_collision_excludes_the_detached_site` — the rendered bounds reach past the shell, the collision bounds stop at it, collision == body triangles |
| legacy fallback | `test_legacy_shell_keeps_the_existing_path` — mode `legacy_fallback`, no batches, same triangles and bounds as `BuildingShellBuilder`, exact collision |
| safe occlusion | `test_occlusion_keeps_courtyards_and_windows_safe` — no box intersects the courtyard, every box is inside the shell outline and at least 0.2 m from the outer wall plane; a 4-storey tower merges to one box; `occlusion: "none"` is honoured |
| safe occlusion on a concave plan | `test_occlusion_never_covers_a_concave_notch` — an L-shaped, hole-free slab gets band occluders and none crosses the missing quadrant |
| mount, LOD and collision nodes | `test_instance_mounts_batches_lod_and_collision` — one MultiMesh per batch, every instance mounted, shell never distance-culls, far impostor appears only with `far_lod` and uses `far_begin`/`far_end` |
| district sharing | `test_district_shares_one_multimesh_per_component` — 5 copies, 1 design, 1 bake, one instance group per component holding 5 sets, one key computation, fewer draws than 5 separate mounts, collision and occluders per copy |
| revision-keyed reuse | `test_cache_rehashes_only_when_the_revision_changes` — an unchanged revision reuses asset and key; a new revision rehashes but still reuses the asset; different bake options build a second asset; no revision hashes every time |
| editor data untouched | `test_bake_does_not_mutate_editor_data` — the blueprint value and the draft are byte-for-byte unchanged |
| canonical key | `test_value_key_is_order_independent_and_survives_a_reload` — reordered dictionary and `.tres` reload keep the key; material parameters and the selected variant change it |

### Review fixes

An independent review of this lane found three real defects and three smaller ones. Fixed here:

- **Detached site in collision** — `build_collision_shape()` now skips `detached_groups`; the
  apron renders but the body stops at the shell.
- **Concave, hole-free plan became one box** — a slab is boxed only when it is convex and
  hole-free; anything else uses bands, so a notch is never covered.
- **Key recomputed per lookup** — the district resolves each entry once, `build()` accepts a
  key, and the cache reuses it while the caller's `revision` and bake options are unchanged.
  Warm rebuild for 64 towers: 43 ms (the review measured ~829 ms for 16 towers before the fix).
- **One occluder node per floor** — floors with the same footprint merge vertically: a 4-storey
  tower is one box, one node.
- **Dead members and the old-signature cost removed** — `GROUP_ORDER`, `material_token()`,
  `has_batches()`, `batch_count()`, `get_key()`, `boxes_contain_point()`, `VERSION`,
  `FLOAT_DIGITS`, `FORMAT_VERSION` and `source_signature` are gone; `build()` no longer calls
  `get_signature()`.
- **Tautological assertion removed** — the reload test now asserts equal values and equal keys,
  not `a == b or a != b`.

---

### 6. Gates (real output)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 337 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc54_runtime` | `test_bc54_runtime.gd 202 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `test_bc54_runtime.gd 202 assertions, 0 failures` · `tests: 36144 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 606 assertions, 0 failures` · `test.sh: OK` | 0 |
| windowed bench (above, 3 runs) | `BC5.4_BENCH {...}` printed, two PNGs written | 0 |

The full suite includes the sibling lanes' `test_bc51_transactions.gd` (192), `test_bc52_curb.gd`
(395) and `test_bc53_growth_policy.gd`; the one `SCRIPT ERROR` in the log is a caught,
non-failing assignment inside `test_bc53_growth_policy.gd:60`, not in this lane.

---

### 7. Visual check

Windowed, `runtime_bench_main.gd`: `BC5.4.unbaked.png` and `BC5.4.baked.png`.
The two frames are visually identical — same 64 towers, same brick walls, same window grid, same
roof/trim colours, same silhouette — which is the visible counterpart of the extents/material
assertions. No z-fighting or missing faces was seen at this distance.

**Integrated windowed check: NOT RUN.** There is no baked building in the game scene yet because
the registry hookup is the integrator's (section 3). Exact check for the integrator:

```bash
"$(bash scripts/godot.sh)" --path . -- --dev
# place >1 building of one design, confirm the district draws, then edit one and confirm the
# new bake replaces it; window and courtyard shells must keep their openings and open courtyard.
```

---

### 8. Proposed exceptions (skills/01 §11)

No frozen signature is changed. Three items are recorded for the integrator:

| ID | Caller | Proposed change | Fallback used now | Blocker |
|---|---|---|---|---|
| B1 | `BuildingRegistry._create_display()` | mount `RuntimeBakeInstance` / `RuntimeBakeDistrict` from the registry's instances (no signature change) | the existing one-mesh `MeshInstance3D` path is untouched and still compiles | `systems/building_editor/BuildingRegistry.gd` is outside this grant |
| B2 | anyone hashing a blueprint for a cache | keep using `RuntimeBake.key_for()`; do not add a new use of `BuildingBlueprint.get_signature()` | canonical key, proven equal across a `.tres` reload | the old signature is intentionally left alone in this lane |
| B3 | `ExteriorAssembly` and `RuntimeBake` | one public facade-panel source (openings, mullion strips, open-wall runs) that both the preview and the bake call, replacing the ~150 lines the bake still duplicates | the bake's copies, held equal by `test_baked_extents_and_materials_match_the_preview` and the per-material area checks | `systems/building_editor/ExteriorAssembly.gd` is outside this grant |

`docs/CONTRACT-REQUESTS.md` was not edited (integrator-owned). B1–B3 are proposals, not blockers
for this lane. Every other call is to an existing public function (`ExteriorAssembly.assemble/
snapshot_from_blueprint/authoring_story_views/snapshot_from_authoring/append_slab_with_holes`,
`FacadeModule.evaluate`, `FacadeCatalog`, `FacadeRuns`, `ExteriorDetails`, `WallMeshBuilder`,
`MassingPlan/Curve`, `BuildingMaterials`, `BuildingShellBuilder`, `MeshSurfaceSet`).

---

### 9. Known gaps / remaining work

- **Registry hookup** is not done (section 3). Until it is, districts keep the unbaked path.
- **Duplicated facade glue** (B3): the bake re-derives panel and run components with copied
  assembly rules. The equivalence tests catch drift, but one shared helper would remove the
  duplication.
- **Draw-call monitor**: the engine reports 24 calls for a frame with 384 rendered objects, so it
  is coarser than objects × surfaces. The report states both numbers; a heavier, multi-design
  district would make the comparison sharper than this 64-copy, one-design fixture.
- **No per-copy frustum culling** in the district: one node per (design, group) or (design,
  component). The measured trade is fewer draws and objects for the loss of per-building culling.
  With every copy in view (the bench camera) this is the intended mode; a very large district may
  want per-tile district nodes; that is a follow-up, not a defect.
- **Occlusion win is not measured.** `BoxOccluder3D` volumes are created and asserted safe, but no
  baked occluder texture is produced (that is an editor bake) and no occlusion-off comparison is
  recorded.
- **Far LOD** is a single box impostor per design; ranges are tested, its look at 180 m+ is not
  reviewed visually.
- **`material_params` is an identity axis only** (section 2); applying an alternative palette is
  a material step for the integrator.
- **Roof pieces and site items are not batched**; they stay one assembly group per design. Only
  shell storeys, opening panels, open-wall runs and detail placements are component-split.
- **Curved-wall fixture**: the curve path is exercised by the assembly and the facade module, not
  by a dedicated BC5.4 curve bake fixture (the same gap BC4.2 recorded).
- **Windowed bench is a custom scene** (`runtime_bench.gd`), not `Main.tscn`; the integrated
  windowed check remains the wave gate.

---

### 10. Report paths

- `agent-runs/building-creator/wave-5/BC5.4.report.md` (this file)
- `agent-runs/building-creator/wave-5/BC5.4.done` — one line, `PASS`
- `agent-runs/building-creator/wave-5/BC5.4.unbaked.png`, `BC5.4.baked.png`
