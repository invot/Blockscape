# BC5 pool/runtime assets — independent review

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `3e6a2e8f922183325fa8aaa3726c0b43cd691c35`
- Scope: BC5.3 (district pool and growth policy), BC5.4 (runtime bake), BC5.5 (three shipped templates and finish materials), and the seam between them.
- Method: a read-only probe that loads the shipped `.tres` files, builds lots in memory, plans through `DistrictBuildingGrowthPolicy`, bakes through `RuntimeBake`, mounts a real `RuntimeBakeDistrict` in a window, and measures frames. No production or test file was edited. No nested agents were used. No Git write operation was used; only `git rev-parse` and `git status --porcelain` were read.

## Verdict

**Runtime bake: PASS. Content in isolation: PASS. Catalog/pool integration: FAIL.**

Six failed assertions in 75, with **0 `SCRIPT ERROR` lines**. Four distinct findings; three of them affect Wave 6 / district readiness:

1. The three shipped templates are **not reachable by any catalog or stock id**: `resolve_template` fails for all three, `load_blueprint("stock_terrace_porch")` is null, `list_templates()` has 0 rows, and a real-id pool plan is idle `all_ids_stale`.
2. A **colorway pin is not variant-scoped** on the supplied-candidate path: it allows every variant of the template that carries that colorway, not only the template's selected variant. Measured: `cw_store_metal` allowed both `var_store_render` and `var_store_brick_custom`, against the documented scope in `DistrictBuildingPool.gd` line 8.
3. The mixed-use tower's **floor-0 footprint is not its rendered body**: the plaza platform extends 9.1 m past the 24 × 20 m slab. The strict growth plan accepted a tower on a 40 × 36 m lot with the baked body **1.10 m outside the lot**.
4. The tower's `use_tag = mixed_use` is **not allowed by any zoned lot** in `ParcelManager.ZONE_USES`; it only grew on unzoned ground (`zone = -1`). The 20-storey mixed-use tower cannot appear on a Residential, Commercial, Civic, Industrial or Park parcel.

A performance note (not a failure): the baked district used **144 draw calls vs 61 unbaked** for 9 buildings with all details on, because the shipped tower splits into 50 batches. The fixed per-design node cost wins at around 20+ copies; at small counts the existing path has fewer calls. Frame time stayed under 0.8 ms and 60 FPS was reached with large headroom.

## Commands and exits

All Godot runs used the pinned engine from `scripts/godot.sh` (Godot 4.8-beta3 official `c51ff06e8`) and a **fresh isolated `APPDATA`** per run.

```bash
cd /d/projects/Blockscape-creator

# Full windowed review (1600 x 900, VSync off, Forward+)
export APPDATA="$(cygpath -w "$(mktemp -d)")"
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  -s res://shots/bc5_review_boot.gd -- \
  "$(cygpath -w /tmp/bc5-review/bc5_window.png)" full
# exit 1 — 75 checks, 6 failed assertions, 32 observations, 0 SCRIPT ERROR
# capture: /tmp/bc5-review/bc5_window.png (also shots/bc5_review_window.png, 1600 x 900)

# Headless plan-only (cross-process determinism)
export APPDATA="$(cygpath -w "$(mktemp -d)")"
"$(bash scripts/godot.sh)" --headless --path . \
  -s res://shots/bc5_review_boot.gd -- "" plan-only
# exit 0 — 24 checks, 0 failures, plan signature 826f3d43...f6a93d

# Shipped gates, same tree
bash scripts/check.sh                       # 0 — check: 337 scripts, 0 parse failures
bash scripts/test.sh bc53_growth_policy     # 0 — 134 assertions, 0 failures
bash scripts/test.sh bc54_runtime           # 0 — 202 assertions, 0 failures
bash scripts/test.sh bc55_assets            # 0 — 572 assertions, 0 failures
```

The probe harness is in the gitignored `shots/` folder (`bc5_review_boot.gd` loads `bc5_review_body.gd` after autoloads exist; an external `-s` script compiles before autoloads and cannot resolve `ServiceLocator`/`EventBus`). Copies of the final harness and the full log are in `/tmp/bc5-review/`. The only repo writes are this report, the `.done` marker, and gitignored `shots/` captures.

Environment observed in the log:

| | |
|---|---|
| Engine | `4.8-beta3 (official)`, `forward_plus` |
| GPU / API | AMD Radeon RX 9060 XT, Vulkan `1.4.359` |
| Window | 1600 × 900, VSync disabled, `max_fps = 0` |
| Scene | 4 terrace houses, 3 storefronts, 2 towers; custom probe ground/sun/camera, not the game UI |

## 1. Shipped templates and finishes

Loaded with `ResourceLoader.load(..., CACHE_MODE_IGNORE)` and checked through `validate()` and `TemplateSchema.validate()`:

| Template | Blueprint id | Template id | Storeys | Height | Base | Variants / colorways | Use |
|---|---|---|---|---|---|---|---|
| Terrace Porch House | `stock_terrace_porch` | `tmpl_terrace_porch` | 2 | 5.90 m | 9 × 12 m | 2 / 3 | residential |
| Corner Store and Drive-Through | `stock_corner_storefront` | `tmpl_corner_storefront` | 2 | 7.60 m | 16 × 14 m, upper 16 × 10 m | 2 / 3 | commercial |
| High Street Mixed-Use Tower | `stock_highstreet_tower` | `tmpl_highstreet_tower` | 20 | 68.20 m | 24 × 20 → 16 × 14 → 12 × 10 → 8 × 8 m | 3 / 3 | mixed_use |

- All three validate and carry `metadata/origin = blockscape_original` and the template record (`valid = true`). Hashes are recorded in the probe log; for example the tower is `1e6fa1c6bb3e134e0a82a066abea55a984584b045471ad89586cd76c1a0481a1`.
- Six finish `.tres` files under `assets/materials/building_creator/` load as `StandardMaterial3D`. All carry `finish_id`, `style_id`, `slot` and `origin`. Five have albedo + normal + roughness maps (256 × 256 local PNGs); `trim_painted.tres` has no maps and is a colour-only material.
- `trim_painted.tres` uses `metadata/finish_id = "stucco_fine"`, which is already the id of the code's fine-stucco façade finish (`facade_catalog.gd:399`). The ids are unique *inside the folder*, but a finish picker keyed on `finish_id` would collide with the stucco finish. This is a wiring ambiguity, not a defect in an unwired asset.
- No third-party source or copied bitmap was found; all three templates and all six finishes declare project-original metadata.

## 2. Resource reopen and deep copy

| Check | Result |
|---|---|
| Save → load each template (`user://bc5review_<pid>/`) | save `OK`, reload validates, `to_dict()` equal for all three |
| Canonical `RuntimeBake.key_for()` before/after reopen | equal for all three (`rt1:v1:…`) |
| Old `get_signature()` before/after reopen | equal in this run for all three; this run does not reproduce the instability the BC5.4 report described, but the canonical key is still the stronger contract |
| `duplicate_blueprint()` then edit name, wall height and `authoring.template.selected.variant_id` | original `to_dict()` byte-for-byte unchanged for all three; copy differs |
| `pool.get_entries()` then mutate an entry | pool unchanged; `duplicate_pool()` independent (`seed` edit did not reach the source) |

## 3. Catalog and stocked-id readiness — FAIL

Measured with the real public surface, no mocks:

```
BlueprintLibrary.resolve_template(&"tmpl_terrace_porch")        -> ok = false
BlueprintLibrary.resolve_template(&"tmpl_corner_storefront")    -> ok = false
BlueprintLibrary.resolve_template(&"tmpl_highstreet_tower")     -> ok = false
BlueprintLibrary.load_blueprint(&"stock_terrace_porch")         -> null
BlueprintLibrary.list_templates()                               -> 0 rows
pool plan with library + BlueprintLibrary resolver              -> status idle, idle_reason all_ids_stale, stale = 3
```

Cause: `BlueprintLibrary.STOCK_DIR` is `res://assets/blueprints` and `list_stock()` scans only the top level; the three files are in `res://assets/blueprints/creator/`. `TemplateLibrary._find_blueprint()` therefore cannot reach either the blueprint id or the template id. `resolve_variant()` on a blueprint already in hand works, which is why BC5.5's focused suite is green.

The catalog is not merely missing the three new rows: it has **zero** template rows, so the Wave 6 templates list and any real-id pool pin are not usable yet. BC5.5 recorded this as deferred integration; this review confirms it from the runtime side.

## 4. Growth policy — PASS on synthetic fixtures, FAIL on the shipped tower

Fixture: 7 lots in one `ParcelManager` — 4 vacant (two residential 30 × 22, one commercial 28 × 24, one unzoned 40 × 36), one locked, one protected-but-unlocked, one occupied-without-protection. No roads or neighbours; `setback_m = 0`.

Measured plan:

```
lot_house      chosen    tmpl_terrace_porch:var_terrace_brick:cw_terrace_cream       90°
lot_store      chosen    tmpl_corner_storefront:var_store_render:cw_store_render      0°
lot_extra      chosen    tmpl_terrace_porch:var_terrace_brick:cw_terrace_cream       90°
lot_tower      chosen    tmpl_highstreet_tower:var_tower_curtain:cw_tower_slate      0°
lot_locked     protected
lot_protected  protected
lot_occupied   occupied
status planned, chosen 4, vacant 4, fallback repeat_designs
```

| Acceptance check | Observed |
|---|---|
| Repeat seed reproduces identical rank | identical `steps` signature `826f3d43bd730bd50569f8fc0d67ca7576cc78fd3b8e221cfbf23ff77ef6a93d` in three separate processes (twice headless, once windowed) |
| Candidate input order does not matter | reversed candidate array gives the identical signature |
| Another seed is repeatable | two runs with `seed + 1` equal; signature differs from the first seed |
| Template-wide pin | 6 of 6 store variant/colorway combinations allowed |
| Variant pin | 3 of 3 colorways of `var_store_brick_custom`; the other variant excluded |
| Colorway pin | **2 rows allowed** — `var_store_render:cw_store_metal` **and** `var_store_brick_custom:cw_store_metal`; the documented rule is the selected variant only (see finding F2) |
| Protected and occupied lots | locked → `protected`, protected-with-cleared-flag → `protected`, occupied → `occupied`; plan changed no parcel revision and kept every manual association |
| Strict zone with acknowledgements | commercial lot + residential shell → `refused`, code `zone_mismatch`; acknowledgement forwarding does not help (the policy never forwards it) |
| 7.5 m side access | a `turning_depth_m = 4.0` request clamps to 7.5; a 20 × 18 m lot with the 16 × 14 m store → `refused`, `turning_clearance`, empty apron; a 24 × 22 m lot → `chosen`, measured apron depth 10.0 m, apron/site area 22.5 m² = 3 × 7.5 |
| Nearby-design penalty | the used design carries penalty 3 and the neighbour plan chooses the other variant |
| Singleton / sparse pool | 3 lots, 1 design → all 3 placed, `repeat_designs` (BC5.3 report); this probe's 3 designs / 4 lots also reports `repeat_designs`, correctly |
| Real library facade | idle `all_ids_stale` with 3 stale entries (finding F1) |

`plan_time_ms = 4.55` for 7 lots × 3 shipped designs, measured in the windowed process.

### F2 — colorway pin is not variant-scoped

`DistrictBuildingPool.entry_allows()` treats an empty variant as a wildcard for every scope (lines 167–169), while the class contract (line 8) and the BC5.3 handoff say a colorway pin means “the template's selected variant”. The library path masks this because `_entry_requests()` substitutes `selected.variant_id`; the supplied-candidate path (`allowed_candidates()`, used by previews and by `plan()` with `context.candidates`) does not. A colorway pin can therefore select a different variant that shares the colorway.

Exact probe output:

```
pin_colorway_selected_variant: ["tmpl_corner_storefront:var_store_render:cw_store_metal",
                                "tmpl_corner_storefront:var_store_brick_custom:cw_store_metal"]
```

This is a contract-level predicate, not a rendering issue. Fix by carrying the selected variant into the membership rule (or by expanding colorway pins through the library row in `allowed_candidates()`), and add the two-variant-same-colorway test.

### F3 — the tower's plan footprint is smaller than its body

The shipped tower has a `level_tower_plaza` platform block on `story_01` at `rect [13.0, -6.0, 8.0, 8.0]` (`stock_highstreet_tower.tres:1158,1169`). It is rendered in the bake's `massing` group, not the detached site group:

```
shared_kind:massing  AABB P(12.9, 0.0, -6.1) S(8.2, 0.4, 8.2)
shared_kind:shell    AABB P(-12.125, -0.25, -10.125) S(24.25, 68.45, 20.25)
```

`BuildingBlueprint.compute_footprint_polygon()` returns floor 0's slab only (24 × 20 = 480 m²; `data/BuildingBlueprint.gd:85`), and both growth candidate paths use it (`DistrictBuildingGrowthPolicy.gd:172` and `:991`). The bake body is 33.325 m wide, i.e. 9.1 m beyond the slab.

The shared plan→bake fixture at `lot_tower` (40 × 36 m, unzoned) chose the tower at anchor `(20, 68)`. Measured in the same process:

```
step:  design tmpl_highstreet_tower:var_tower_curtain:cw_tower_slate
       area 480.00 m², shell_cents 245,242,304 == blueprint.calculate_base_cost()
       shell polygon bounds P(8, 58) S(24, 20) — exactly the rotated/translated floor-0 footprint
bake:  body bounds (site excluded) P(7.775, -0.25, 57.775) S(33.325, 69.37, 20.45)
lot:   P(0, 50) S(40, 36)
       -> body max x = 41.10 m > lot max x = 40.00 m; 1.10 m outside the lot
```

The strict policy accepted the step because it evaluates the floor-0 shell polygon and, here, an empty site polygon. The rendered plaza platform and the site driveway (`site` AABB x 14..18, also outside the floor-0 slab) are not part of that test. This contradicts “strict growth never accepts a building that does not fit” for the shipped content.

The bake is correct: it renders what the blueprint resolves. The defect is the footprint/envelope contract between BC5.3 and BC5.5. Fix by giving the policy a rendered-body envelope (union of floor slabs, level/platform massing and attachments, or the bake's `local_bounds(&"site")` projected to XZ) and by checking site items against the lot; then add a tower fixture whose lot fits only the 24 × 20 slab and assert refusal.

### F4 — `mixed_use` is not allowed by any zone

`ParcelManager.ZONE_USES` has residential, commercial, civic, industrial and park rows; none contains `mixed_use`. Measured: `zone_allows_use(RESIDENTIAL, mixed_use) = false`, `zone_allows_use(COMMERCIAL, mixed_use) = false`. The tower placed only because the fixture's `lot_tower` was unzoned (`-1`), which the table deliberately treats as permissive. A high-street mixed-use tower that cannot grow on any zoned high street is a content/zone-table mismatch; decide whether `mixed_use` belongs in commercial (and possibly residential/civic) or whether the content should use an allowed tag.

## 5. Runtime bake — PASS

All 7 shipped variants were resolved through `BlueprintLibrary.resolve_variant`, assembled through `ExteriorAssembly`, and baked. Preview and bake were compared in the same process.

| Design / variant | Groups | Batches | Instances | Triangles | Collision / body triangles | Bake ms |
|---|---|---|---:|---:|---|---:|
| Terrace, `var_terrace_brick` | shell, facade, details, roofs | 22 | 153 | 2,044 | 2,044 / 2,044 | 123.1 |
| Terrace, `var_terrace_timber` | 4 groups | 22 | 153 | 1,612 | 1,612 / 1,612 | 114.8 |
| Store, `var_store_render` | + site | 36 | 131 | 720 | 698 / 698 (site 22) | 84.0 |
| Store, `var_store_brick_custom` | + site | 23 | 79 | 512 | 490 / 490 (site 22) | 53.9 |
| Tower, `var_tower_curtain` | + site, massing | 50 | 851 | 4,724 | 4,722 / 4,722 (site 2) | 431.0 |
| Tower, `var_tower_brick_custom` | + site, massing | 47 | 694 | 4,660 | 4,658 / 4,658 (site 2) | 379.4 |
| Tower, `var_tower_precast` | + site, massing | 50 | 851 | 4,700 | 4,698 / 4,698 (site 2) | 426.4 |

- **Bounds:** total bounds delta `0.0000` and per-kind shell/facade/details size delta `0.0000` for every variant. The transformed batch instances land exactly where the preview geometry is.
- **Material identity:** per-material triangle counts equal to `ExteriorAssembly` for every variant; no diff rows were printed.
- **Collision:** one concave shape covers exactly the rendered body triangles, excluding the detached `site` group, in every variant.
- **Fallback:** not exercised by the shipped authored templates; the BC5.4 suite covers the legacy path (202 assertions, 0 failures).
- Bake time is 54–123 ms for the small designs and 379–431 ms for the 20-storey tower, measured in the windowed process.

## 6. Cache — PASS

| Check | Observed |
|---|---|
| Equivalent reload | the same value saved and reloaded as a `.tres` hits the same asset object; cache size 1 → 1; key equal |
| Edit invalidates output | a 0.35 m opening-width edit gives a new key, generation 9 → 10 and a different asset; triangle count stays 4,724 because the quad count is unchanged, which is expected |
| Old key unreachable | `prune(id, new_key)` removed 1 entry; `has_key(old)` false |
| Mounted instance | `RuntimeBakeInstance.sync()` returned false on the first and second call after mount — no rebuild |
| Options are part of the key | `min_batch = 3` gives a different key |

## 7. Measured runtime

22 buildings / 3 designs, then 9 buildings / 3 designs, same windowed process, VSync off:

| Path | Objects | Draw calls (engine monitor) | Avg frame | FPS |
|---|---:|---:|---:|---:|
| Existing unbaked view (one `MeshInstance3D` per assembly group per copy) | 110 | 61 | 0.777 ms | 1,287 |
| Baked district, all details (`detail_cull = 0`) | 144 | 144 | 0.745 ms | 1,342 |
| Baked district, default cull (`detail_cull = 160`) at the 230 m camera | 22 | 22 | 0.732 ms | 1,366 |

- 9-building district: 9 buildings, 3 designs, 15 group nodes, 108 batch nodes, 2,707 batch instances, 19,784 triangles, 9 collision bodies, 9 occluder roots. Cold build 1,058.2 ms (includes assembly + bake of three designs); warm rebuild 5.3 ms. Cache: 3 builds, 15 hits, 3 key computations.
- 22-building run: 7,378 batch instances, 50,456 triangles, 123 MultiMesh nodes, 22 collision bodies, 22 occluder roots; cold 1,043.8 ms, warm 10.8 ms.
- **60 FPS: reached on both baked paths with large headroom** (worst average 0.75 ms).
- **Draw-call note:** the fixed per-design cost is 22/36/50 batches plus 4–6 groups. For 9 buildings, all details visible, the baked district submits 144 calls against 61 unbaked. At 22 copies the district is still 123 nodes against 132 unbaked nodes (the 9-building default-cull run reported 22 calls; the 22-building default-cull run reported 34 against 42 unbaked). The BC5.4 “fewer objects and calls” result is real for its 64-copy single-design fixture, but it is copy-count dependent: the shipped three-design set needs roughly 20+ copies before the batched path wins on calls. This is a performance trade, not a 60 FPS failure.
- The default 160 m `detail_cull` hides every facade/details batch at 230 m; the visual capture was taken with `detail_cull = 0` so the façades are visible. Any comparison of culled draw calls against an unbaked view that draws everything is not like-for-like.

## 8. Windowed visual check — RUN

Command and capture are in the command table. The final frame is `shots/bc5_review_window.png` (gitignored; 1600 × 900, Forward+, RX 9060 XT).

Observed from the front (−z) side at ~230 m:

- Two towers on the left: all 20 storeys, window grids, stepped upper massing, parapet caps and the plaza/driveway aprons at the base.
- Three storefronts in the middle: glazed shopfront bands, upper-floor window rows and parapet caps.
- Four terrace houses on the right: brick walls, gable roofs, door and window openings visible.
- The three sizes read at play distance. No missing faces or z-fighting were visible at this distance. A first rear view showed the tower's blank party wall, so one frame is not a full visual audit.

Not reviewed: close-ups of the porch railings/stair, the drive-through portal, the tower crown, or the game HUD. The probe scene is custom; the integrated placement/registry/UIScene is not mounted because the BC5.4 registry hookup is still an integrator task.

## 9. Acceptance matrix

| Requirement | Result |
|---|---|
| Original form / finish | PASS — 3 valid templates, 6 valid finish assets, project-original metadata |
| Resource reopen | PASS — value and canonical key equal for all three |
| Deep copy | PASS — original unchanged; pool entries/copies independent |
| Deterministic seeded ranking | PASS — identical signature in three processes; input order ignored |
| Allowed template pin | PASS |
| Allowed variant pin | PASS |
| Allowed colorway pin | **FAIL** — allows every variant sharing the colorway (F2) |
| Protected lots | PASS — locked/protected/occupied untouched, revision unchanged |
| Strict rejection below 7.5 m | PASS — 4 m clamped to 7.5, 20 × 18 refused `turning_clearance`, 24 × 22 chosen with a 7.5 m apron |
| Readiness of stocked IDs | **FAIL** — resolve/load/list all miss the three templates (F1) |
| Rendering vs preview | PASS — bounds and per-material triangles equal for all 7 variants |
| Collision vs render | PASS — exact body coverage, site detached, all 7 variants |
| Transformed bounds | PASS for the bake; **FAIL for the plan footprint** of the tower (F3) |
| Cache key after edit | PASS — new key, new generation, old key pruned |
| Cache key after equivalent reload | PASS — same key, same asset object |
| Real measured runtime | PASS — 60 FPS reached; draw-call trade recorded |

## 10. Limits and remaining work

- No production or test file was edited. The shipped gates were only run as a baseline; they pass, and they do not cover the integration defects above.
- The probe used a custom scene, not `Main.tscn`; no registry hookup means there is still no baked building in the real game view.
- The district had no roads, neighbours or driveways. `plan()` correctly skips access checks when no road snapshot is supplied; road-aware access is BC6.2/BC5.2 territory and was not reviewed.
- Only the three shipped templates and their 7 variants were baked. The curve-wall and legacy-shell paths are covered by the BC5.4 suite, not re-reviewed here.
- The pool save row was not re-tested end to end; BC5.3's suite covers save → load → save, and this review confirmed deep copy and deterministic planning.
- `assets/CREDITS.md`, `data/BuildingInstance.gd` and several `*.import` files were already modified in the checkout before this review. The review added no tracked change; only this report, the `.done` marker and gitignored `shots/` files were written.

## 11. Recommended fixes (not applied)

1. **Register the creator folder** in `BlueprintLibrary.list_stock()` / `list_all()` (or add the proposed `register_stock_paths()`), then re-run `resolve_template`, `load_blueprint` and a real-id pool plan. This is the Wave 6 unblocker.
2. **Scope colorway pins to the selected variant** in the supplied-candidate path, with a test using two variants that share a colorway.
3. **Publish a rendered-body footprint** for growth (floor slabs + level/massing blocks + attachments, or the bake's XZ body bounds) and use it for placement, setback, clearance and lot containment; add a `stock_highstreet_tower` lot-fit fixture.
4. **Decide `mixed_use`**: add it to the intended zone rows or change the tower's tag; add a zoned-lot test.
5. Optional: make the district's batch count a measured budget per design and consider merging small/unique panels when the copy count is low; record the draw-call crossover (about 20 copies for this content).
6. Minor: give `trim_painted.tres` its own `finish_id` if the finish picker keys on that id.
