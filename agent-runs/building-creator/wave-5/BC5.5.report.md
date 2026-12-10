# BC5.5 — Original starter templates and finish materials: report

Lane A, branch `codex/building-creator`, Wave 4 checkpoint base `3e6a2e8`. No commits, tags or
edits to `docs/CONTRACT-REQUESTS.md`. Sibling lane files were left intact.

- Files created:
  - `assets/blueprints/creator/stock_terrace_porch.tres` (`tmpl_terrace_porch`)
  - `assets/blueprints/creator/stock_corner_storefront.tres` (`tmpl_corner_storefront`)
  - `assets/blueprints/creator/stock_highstreet_tower.tres` (`tmpl_highstreet_tower`)
  - `assets/materials/building_creator/finish_masonry_brick.tres`
  - `assets/materials/building_creator/finish_siding_lap.tres`
  - `assets/materials/building_creator/finish_concrete_panel.tres`
  - `assets/materials/building_creator/finish_metal_corrugated.tres`
  - `assets/materials/building_creator/finish_curtain_glass_tinted.tres`
  - `assets/materials/building_creator/trim_painted.tres`
  - `assets/materials/building_creator/textures/{brick,siding,panel}_{albedo,normal,roughness}.png`
    with their Godot `.import` sidecars (nine textures, 256 × 256, tileable)
  - `tests/test_bc55_assets.gd` and its `.gd.uid` sidecar
- Files edited: `assets/CREDITS.md` (two folder rows for the two new folders)
- Tests added: `tests/test_bc55_assets.gd`, 9 cases, 572 assertions, all passing:
  explicit load; every variant through public assembly; stable style references; colorway
  remapping; shared/custom elevation examples; Resource round trip; PBR finish assets;
  credits/provenance; three sizes and first-release features.
- Commands run (repo root, real exits):
  - `bash scripts/check.sh` → **0** — `check: 337 scripts, 0 parse failures`
  - `bash scripts/test.sh bc55_assets` → **0** — `572 assertions, 0 failures`, no `SCRIPT ERROR`
  - `bash scripts/test.sh` → **0** — `36,144 assertions, 0 failures` (second attempt, see below)
  - `bash scripts/test.sh architecture` → **0** — `606 assertions, 0 failures`
  - windowed movie capture (below) → **0**, 160 frames written, no script errors
- Contract requests: **none**. No frozen signature changed.
- Known gaps: see Remaining work (folder scanning, finish wiring, UI mounting).

## Content catalog (measured)

All numbers come from the shipped `.tres` files through `BlueprintLibrary.resolve_variant` and
`ExteriorAssembly.assemble`. Money is integer cents.

| Template | Storeys | Size | Height / area | Variants | Colorways | Shared quote |
|---|---|---|---|---|---|---|
| Terrace Porch House | 2 | 9 × 12 m | 5.9 m / 108 m² | 2 | 3 (`cw_terrace_cream`, `cw_terrace_sage`, `cw_terrace_slate`) | 14,049,197 |
| Corner Storefront & Drive-Through | 2 | 16 × 14 m, upper 16 × 10 m | 7.6 m / 224 m² | 2 | 3 (`cw_store_render`, `cw_store_metal`, `cw_store_brick`) | 24,288,269 |
| High Street Mixed-Use Tower | 20 | 24 × 20 → 16 × 14 → 12 × 10 → 8 × 8 m | 68.2 m / 480 m² | 3 | 3 (`cw_tower_slate`, `cw_tower_brick`, `cw_tower_chalk`) | 245,242,304 |

Variant probes (layout, roof, windows, details, cents, shell triangles):

- `var_terrace_brick`: shared, GABLE, 11 windows, 2 details, 14,049,197, 2,044 tris. Reference variant.
- `var_terrace_timber`: shared, HIP, 11 windows, 1 detail, 14,098,397, 1,612 tris.
- `var_store_render`: shared, PARAPET, 8 windows, 1 detail, 24,288,269, 720 tris. Reference variant.
- `var_store_brick_custom`: custom elevation (upper floor stripped), 4 windows, 24,176,365, 512 tris.
- `var_tower_curtain`: shared, PARAPET, 62 windows, 1 detail, 245,242,304, 4,724 tris. Reference variant.
- `var_tower_brick_custom`: custom elevation dropping four crown storeys (12 windows), 50 windows,
  2 details, 245,856,484, 4,660 tris.
- `var_tower_precast`: shared, FLAT, 62 windows, 244,282,304, 4,700 tris.

First-release features in the content: porch (4.2 × 1.8 m, 0.4 m lift, stair, balusters) and upper
balcony; two glazed shopfronts, awning and a `drive_through` site lane (portal 3.2 m) on the store;
stepped massing, an eight-storey linked typical stack, balcony, a split-level plaza pad
(`level_tower_plaza`, 0.4 m lift with skirt and stair access) and a driveway on the tower.

## Interface handoffs

- Assets load by explicit path with `ResourceLoader.load` as `BuildingBlueprint`; each carries the
  `TemplateSchema` record at `authoring["template"]` (`valid = true`, `blocking = false`) and the
  metadata `origin = "blockscape_original"`.
- Variants resolve through the frozen `BlueprintLibrary.resolve_variant(blueprint, StringName(id))`,
  returning `{ok, blueprint, reason}`. Passing an empty colorway id keeps the stored selection, so
  a resolved façade can differ from the variant's own façade through the colorway's `wall_field`.
- Rendering uses `ExteriorAssembly.snapshot_from_blueprint` + `assemble`, then the returned
  `groups.items[].mesh` (`ArrayMesh`). Every variant yields 6 groups and
  `estimated_cents == blueprint.calculate_base_cost()`.
- Finishes are `StandardMaterial3D` resources with albedo, normal and roughness maps and metadata
  `finish_id`, `style_id`, `slot` (`wall_field` / `trim` / `glass`), `uv_per_m`,
  `origin = "blockscape_original"`. They are standalone examples and are **not** yet wired into
  `BuildingMaterials`; the templates use the existing façade style ids.

## Visual check

Windowed, through `scripts/godot.sh`, with an isolated `APPDATA` in the system temp folder:

```bash
export APPDATA="$(cygpath -w /tmp/bc55/appdata_window)"
GODOT="$(bash scripts/godot.sh)"
"$GODOT" --path . --write-movie "$(cygpath -w /tmp/bc55/shot.png)" --quit-after 160 \
  -s "$(cygpath -w /tmp/bc55/bootstrap_window.gd)" -- \
  "$(cygpath -w /tmp/bc55/preview.gd)" "$(cygpath -w /tmp/bc55/bc55_window.png)"
```

The bootstrap compiles a temp preview body after autoloads exist (a direct `-s` script cannot see
them). The body resolves the three loaded templates, assembles each, draws the six group meshes
per template with a sun, ground plane and four cameras, and switches cameras every 30 frames.
Captures were reviewed during the run but are not committed because the write grant names only
the report and marker.

Environment seen in the log: `Godot Engine v4.8.beta3.official.c51ff06e8`, `Vulkan 1.4.359`,
`Forward+`, device `AMD Radeon RX 9060 XT`, Movie Maker 1600 × 900 at 60 FPS, exit 0, zero
`SCRIPT ERROR` lines.

Observed at play distance:

- Overview: all three fit one frame with a clear size read — house at 5.9 m, store at 7.6 m,
  tower at 68.2 m. The tower's four stepped volumes and crown read as one silhouette; the house
  shows its porch and stair; the store shows its awning and drive apron.
- House close: brick shell, gable roof, porch deck on posts with railing, stair and a
  balcony above.
- Store close: two tall glazed shopfronts and a door, the awning canopy, the upper storey set
  back over the shop roof, the parapet cap and the drive apron.
- Tower close: full 20 storeys with the linked stack, window grid, ground-floor market
  storefronts, plaza pad, driveway and crown portal frame.

No copied proprietary UI or art: all geometry comes from Godot-native builders through
`ExteriorAssembly`, and every texture is drawn procedurally by a GDScript generator in this
project. There is no ComfyUI or third-party bitmap input. Attribution is recorded in
`assets/CREDITS.md` as CC0-1.0 project-generated content, marked original and with no
third-party sources.

## Remaining work

- **Folder scanning (deferred by the brief).** `BlueprintLibrary.list_stock()` / `list_all()` scan
  only `res://assets/blueprints`, so `resolve_template("tmpl_...")` refuses these files and the
  catalog does not list them yet. Tests use explicit paths plus `resolve_variant`, which is
  sufficient for this lane. Integration must add `assets/blueprints/creator/` to the scan (or
  register the files) before the templates appear in the catalog and the Wave 6 templates UI.
- **Finish wiring.** Map the `finish_id` / `style_id` / `slot` metadata onto façade style slots in
  `BuildingMaterials` when the UI mounts the finish picker.
- **Integrated windowed check.** Wave completion requires the integrated windowed check; this lane
  checked its own assets in isolation. The Wave 6 catalog entry is the natural integrated check.
- **Capture harness.** The preview body lives in the system temp folder, not the repo, per the
  write grant.

## Proposed integration change (not a contract request)

Folder scanning is explicitly deferred to integration, so this is not a `CR` and was not written
to the shared ledger:

- Callers: Wave 6 templates UI; BC5.3 district pool.
- Proposed signature: `func register_stock_paths(paths: PackedStringArray) -> int` on
  `BlueprintLibrary` (adds paths to the stock scan and returns the count).
- Fallback used meanwhile: explicit `ResourceLoader.load` plus `resolve_variant`.
- Blocks: catalog listing only; loading, resolving and rendering are unaffected.

## Parallel-lane interference

The first full-suite run exited **1** on `tests/test_bc54_runtime.gd` (untracked, edited by the
parallel BC5.4 lane at that moment): `check_gt()` not found and an old `_group_triangles()`
signature. That file was outside this grant. After that lane updated it, the retry passed with
36,144 assertions and exit 0. The first full run also exposed a real defect in this lane's test:
the authoring block rect is an `Array`, and the cast to `Rect2` aborted the stepped-width
assertions silently. `_rect_from` now decodes both forms; the suite grew from 566 to 572
assertions and reports zero `SCRIPT ERROR` lines.

## Acceptance

Three sizes are recognizable at play distance and show the first-release features (observed in
the windowed run above). Headless gates: parse 0, focused 0, full 0, architecture 0.
