## BC7.1 — Integrator: ship the complete creator: report

- Workspace: `D:/projects/Blockscape` (Git Bash `/d/projects/Blockscape`), branch `main`.
- Observed HEAD: `522ffe6` (`begin bc71`). The requested baseline `6a88c78` is its parent. This run
  did not create a branch, stage, commit, push or tag.
- The checkout changed concurrently during validation. `522ffe6` contains the BC7.1 implementation;
  after it, files outside this task changed (`scenes/Main.gd`, `ui/HUDRoot.gd`,
  `systems/scenarios/ScenarioService.gd`, title-screen files and others). Those changes are not
  part of this report and were not edited by this run.
- Status: **FAIL.** The production seams are implemented and the focused headless gate passes, but
  the four-scenario windowed release is not complete and the final integrated full suite is red.

### 1. Files

In `522ffe6` (implementation), all inside the BC7.1 grant:

| Path | Change |
|---|---|
| `systems/building_editor/BuildingRoot.gd` | +331 lines: `GrowthLibraryProvider`, service registration, `place_growth` facade and strict checks |
| `systems/building_editor/BuildingRegistry.gd` | +83/−13: mounted `RuntimeBakeDistrict`, lifecycle, bulk-load and `get_bake_district()` |
| `tests/test_bc71_release.gd` | new 408-line release seam suite |
| `tests/test_bc71_release.gd.uid` | generated sidecar |

Uncommitted fixes made in this run:

- `systems/building_editor/BuildingRoot.gd`: insert growth silently through `registry.restore()`,
  emit `building_placed` only after the lot association settles, and refuse a request that names a
  template/variant/colorway when the resolved blueprint has no matching identity.
- `tests/test_bc71_release.gd`: free the manual-test registry (removes the focused leak) and assert
  that a failed reciprocal association announces no placement.

Diagnostics are under ignored `shots/bc71/`. No production file outside the grant was edited.

### 2. What is implemented

- The growth library provider lists and resolves through the same `BlueprintLibrary` rows the
  Templates tab uses. It is registered as `building_library`; `BuildingRoot` is `building_placement`.
- `place_growth(request)` resolves the live `parcels` and `buildings` services on every call. It
  checks the target, protection, occupancy, lot revision, blueprint validity, exact template /
  variant / colorway identity, finite `placement_transform`, shell outline, live road
  revision/signature and the strict `BuildingLotPolicy.evaluate_for_growth` verdict.
- It copies the resolver blueprint, keeps the request transform and seed, sets `instance.parcel_id`,
  inserts, assigns the reciprocal lot association with `protect=false`, verifies both sides and
  detaches a partial insert. Growth charges no money, adds no undo entry, sets no manual lock and
  emits no toast.
- `BuildingRegistry.setup()` mounts a `RuntimeBakeDistrict` child with collision off and occluders
  on. Normal views use the bake; `get_mesh_for()` remains the ghost/test fallback. `shutdown()` and
  `_exit_tree()` free the bake.

### 3. Headless gates (real output)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 363 scripts, 0 parse failures`; `check.sh: OK` | 0 |
| `bash scripts/test.sh bc71_release` | `65 assertions, 0 failures`; `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `38,479 assertions, 20 failures`; `test.sh: FAILED` | 1 |
| `bash scripts/test.sh architecture` | `636 assertions, 0 failures`; `test.sh: OK` | 0 |

The 20 final full-suite failures are all outside BC7.1:

- `test_bc52_curb.gd` (2): road root rebuild/render.
- `test_contract.gd` (2): `GameState` mode names and cycle.
- `test_hud_binding.gd` (9): live road-profile library.
- `test_p61_systems.gd` (5): `GameState` mode cycle.
- `test_road_math.gd` (2): scene road facade wiring.

They appeared after the concurrent `GameState` / road / HUD edits. Before those edits, the same
checkout passed the full suite (`38,536` assertions clean APPDATA; `38,539` after the title-screen
edits). The focused BC7.1 suite and architecture check are green on the final tree.

Full-suite history from the default user directory: one run failed 7 assertions in
`test_bc61_workflows.gd` because stale test `.tres` files in `user://blueprints` changed the
template reload result. A unique `APPDATA` run passed. This is test isolation, not a production
regression. Logs: `shots/bc71/full-suite-final.log`, `shots/bc71/full-suite-clean.log`.

### 4. Windowed release evidence

Renderer on every run: `Vulkan 1.4.359 - Forward+`, AMD Radeon RX 9060 XT, window 1280×720.
Each run used a fresh Windows `APPDATA`.

- **Scenario 1 (first build).** `studio_placement_acceptance` passes **43/0** at 1280×720. The
  legacy and pointer acceptances fail at 1280×720 because they use fixed pixel positions calibrated
  for 1600×900: legacy **39 checks, 7 failures**, pointer **41 checks, 9 failures**. At 1600×900 the
  same scripts passed 39/0 and 41/0 earlier. Logs: `shots/bc71/{legacy,placement,pointer}-1280.log`.
- **BC7.1 probe.** `shots/bc71/bc71_probe.gd` starts real `Main.tscn`, enters Build, opens Studio,
  creates lots and a street, runs real growth and live-lot edits, saves and reloads. Result:
  **57 checks, 0 failures**. Log: `shots/bc71/probe-final.log`.
- **Scenario 2 (complex build).** Only partial. The probe builds a stepped 20-storey shell, opens
  its Studio preview, saves/reloads and checks the bake. Screenshots:
  `shots/bc71/02-city-20-storey.png`, `03-studio-20-storey.png`. It does **not** contain linked
  middle floors plus a detached layer, curved storefront glazing, split-level podium with stairs,
  balcony/skybridge, site parking/loading, or isolation/picking at three storeys. The isolated BC3.5
  massing harness does show 20 stories, 2 curves, 2 split levels, 1 detached layer and 2 access
  anchors (`shots/bc71/massing-preview00000005.png`), but it is not the city building or a
  city-versus-Studio comparison.
- **Scenario 3 (live buildings and lots).** The probe opens a live lot, stages the exact storefront
  variant/colorway, applies once, checks the exact charge, undoes and redoes the charge and building
  identity, and cancels a second edit. `shots/bc71/06-live-lot-applied.png`. It does not cover a
  sloped occupied lot, parcel-line resize, setback override, obstructed move, stale quote or
  unaffordable apply in the window.
- **Scenario 4 (templates and growth).** The probe runs strict growth on a real pool, checks the
  lot and reciprocal association, no manual lock/undo/toast, places a specific variant/colorway
  manually and survives save/load with its template, variant, colorway and pool.
  `shots/bc71/04-strict-growth.png`, `05-manual-variant-reload.png`. It does not compare identical
  seeds or prove manual-lock filtering, two colorways or shared/custom openings in the window.

Performance observations from the probe, at 1280×720:

| View | Draw calls | Process time |
|---|---:|---:|
| 20-storey city | 283 | 3.25 ms |
| strict-growth city | 356 | 2138 ms |
| live-lot city | 368 | 2071 ms |

The long process samples include save/load and screenshot stalls; they are not frame-time
benchmarks. FPS samples are not usable evidence for the same reason.

### 5. Lifetimes and teardown

- Focused `bc71_release`: **0 leaked objects** after the manual-test registry fix.
- Windowed probe: no leaked-object warning at exit.
- Full suite: still reports `3 RIDs of type "CanvasItem"` and `6 ObjectDB instances` at exit. The
  focused BC7.1 path is clean; these full-suite leaks remain unresolved.

### 6. Interface handoffs

- `GrowthLibraryProvider.list_templates()` / `resolve_template()` over the existing library.
- `BuildingRoot.place_growth(request) -> Dictionary` with `ok`, `building_id`, `parcel_id`,
  `variant_id`, `colorway_id`, `reason_code`, `reason`.
- `DistrictBuildingGrowth` runner keys `building_library` and `building_placement`.
- `BuildingRegistry.get_bake_district()`, `RuntimeBakeDistrict.set_entries()`, `stats()`.
- `ParcelManager.assign_building(..., false)` and `ZoneParcel` reciprocal records.
- `SaveService` / `BlueprintLibrary.resolve_template` unchanged.

### 7. Contract requests

None. No frozen public signature changed. Scenario 1 needs its acceptance input coordinates made
viewport-relative, but `tests/acceptance/studio_legacy_acceptance.gd` and
`studio_pointer_acceptance.gd` are outside the BC7.1 grant; route that fix to their owner (BC2.1)
before accepting at 1280×720.

### 8. Remaining work

1. Fix the final tree's 20 full-suite failures from the concurrent `GameState` / road / HUD edits;
   rerun the full suite after they settle.
2. Make the scenario 1 legacy and pointer acceptances viewport-relative and rerun them at
   1280×720.
3. Build one fully authored 20-storey complex building in the city and compare the same design in
   Studio and baked city views; cover isolation and picking.
4. Finish the scenario 3 sloped-lot, boundary, override, obstructed, stale and unaffordable windowed
   checks.
5. Finish scenario 4's two colorways, shared/custom openings, identical-seed growth and manual-lock
   filtering windowed checks.
6. Resolve or record the full-suite RID/ObjectDB leaks.

### 9. Verdict

**FAIL.** Core implementation and focused gates are credible, but the final integrated tree is red
and the four-scenario windowed release is incomplete.
