# BC6.2 — Stage eligible automatic building placements (lane Z, Wave 6)

**Verdict: PASS (lane scoped).** The district-owned growth runner is implemented and
mounted by `ParcelRoot`. It reads the persisted pool and the strict policy, composes
stable candidate requests, re-checks each lot immediately before placement, and calls
a late-bound Building placement facade. The lane's parse, scoped and architecture
gates pass. The shared full suite is red on two sibling test files at the time of
writing; those failures are recorded in §5 and are not BC6.2. The integrated windowed
growth check is **NOT RUN** because BC6.2 ships no default provider or facade; BC7.1
mounts them (exact check in §6).

- Lane: **Z · growth execution** · Wave 6 · base `d2200a8` (`creator-wave-6-start`)
- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Local first, pinned `Godot 4.8-beta3 (official c51ff06e8)`, a fresh `APPDATA` for
  every run, no git write, no worker agent.

## 1. Files

| Path | Change |
|---|---|
| `systems/zoning/DistrictBuildingGrowth.gd` | **new** — the district growth runner, public cycle API, daily clock listener, failure memory |
| `systems/zoning/ParcelRoot.gd` | **edited** — `growth` member, `_mount_growth()` in `_ready`, `teardown()` in `_exit_tree` |
| `tests/test_bc62_growth.gd` | **new** — 12 tests, 83 assertions, fake library provider and fake placement facade |
| `systems/zoning/DistrictBuildingGrowth.gd.uid` | generated sidecar for the new class |
| `tests/test_bc62_growth.gd.uid` | generated sidecar for the new test |
| `agent-runs/building-creator/wave-6/BC6.2.report.md` | this report |
| `agent-runs/building-creator/wave-6/BC6.2.done` | `PASS` |

No other lane's file was edited. `ParcelManager`, `DistrictBuildingGrowthPolicy`,
`DistrictBuildingPool`, `BuildingRegistry` and `PlaceBuildingCommand` are read-only.

## 2. What the runner does

`DistrictBuildingGrowth` is a `Node` owned by `ParcelRoot`:

```gdscript
func setup(parcel_manager: ParcelManager) -> void
func teardown() -> void
func run_cycle(force: bool = false) -> Dictionary
func get_last_summary() -> Dictionary
func is_ready() -> bool
func get_manager() -> ParcelManager
```

One cycle:

1. Reads the district's persisted pool and lots from `ParcelManager`.
2. Calls `DistrictBuildingGrowthPolicy.plan_for_district()` with the pool seed, the
   current per-lot revisions, the previous cycles' used designs, a limit of
   `MAX_PLACEMENTS_PER_CYCLE` (4), and the CR-010 road snapshot when a road network
   exists. The policy applies the strict rules: zone, setback, height, fit, site
   work and access (when roads are present).
3. Turns each `chosen` step into one request, in the policy's stable order:
   `index`, `parcel_id`, `parcel_revision`, `design_key`, `template_id`,
   `variant_id`, `colorway_id`, `family`, `rotation_deg`, `anchor`, `height_m`,
   `use_tag`, `footprint_area_m2`, `shell_polygons`, `site_polygon`,
   `site_polygons`, `apron_polygon`, `apron_depth_m`, `shell_cents`, `blueprint`,
   `strict`, `seed`, `signature`.
4. Re-checks the lot immediately before the facade call: it still exists, is not
   locked and has no protected building, has no building, and its revision equals
   the request's revision. A remembered failure with the same signature is skipped.
5. Calls `facade.place_growth(request)`. The facade owns the final geometry and
   registry check. After an `ok` result the runner re-reads the lot and requires
   `has_building(building_id)`; a facade that says ok without linking the building
   is an `unconfirmed` failure. A success records the design for the variation
   penalty and forgets the lot's failure; a refusal is remembered by signature.
6. Returns a summary with `status` (`planned` / `partial` / `idle` / `refused`),
   `reason`, `reason_text`, `day`, `seed`, `pool_size`, `resolved`, `vacant`,
   `planned`, `placed`, `failed`, `skipped`, `fallback`, `stale_entries`,
   `requests`, `results`, `steps`, `mutated` and `ok`.

The runner never calls `EconomyManager` or `CommandStack`, never emits a toast and
never changes the clock. Automatic growth therefore preserves the player treasury
and undo stack.

**Daily cadence.** `setup()` connects to `EventBus.hour_changed`. The handler runs
only at `GROWTH_HOUR` (06:00) and only when `GameClock.get_day_index()` differs from
the last run day. It creates no `Timer`, never calls `GameClock.advance()` and never
changes the speed. `teardown()` disconnects the signal and clears the runtime memory,
so no lifecycle work remains after the district leaves the tree.

**Failure memory.** A refused request is remembered by its stable signature
(`lot | design | revision | anchor | rotation | seed`). The same request is not
retried until the lot revision, the design or the placement changes. A successful
placement forgets the lot's failure. The memory is capped at 128 lots.

## 3. Late-bound seams (BC7.1 handoff)

Both keys are additive `ServiceLocator` entries. The runner reads them at cycle
time, so a late registration is picked up on the next daily run.

### `&"building_library"` — approved library snapshot provider

```gdscript
func list_templates() -> Array[Dictionary]
func resolve_template(template_id: StringName, variant_id: StringName,
        colorway_id: StringName) -> Dictionary
```

`BlueprintLibrary` is the approved implementation. BC7.1 registers an adapter that
calls its static `list_templates()` and `resolve_template()`. A provider missing
either method is treated as absent; the runner returns idle `provider_missing`.

### `&"building_placement"` — Building placement facade

```gdscript
func place_growth(request: Dictionary) -> Dictionary
# -> {ok: bool, building_id: StringName, reason_code: StringName, reason: String}
```

The endpoint must:

- re-check the lot (exists, unlocked, vacant, same revision) and the request's
  geometry;
- create the `BuildingInstance` from `request["blueprint"]`, `anchor` and
  `rotation_deg` (the anchor is plan XZ; the rotation is degrees);
- add it to `BuildingRegistry` and call
  `ParcelManager.assign_building(parcel_id, building_id, false)` so the lot is
  occupied but **not** protected;
- return the new `building_id`;
- **not** charge the treasury and **not** push a `CommandStack` entry.

A missing facade returns idle `placement_missing`. A malformed result or an empty
building id is a `bad_result` failure.

### `ParcelRoot`

`ParcelRoot._ready()` creates the runner as a child and calls `setup(parcels)`.
`ParcelRoot._exit_tree()` calls `teardown()` and clears the member. The runner idles
until BC7.1 registers the two keys.

## 4. Tests

`tests/test_bc62_growth.gd` — 12 tests, 83 assertions:

| Test | What it proves |
|---|---|
| `test_a_cycle_places_on_vacant_lots_with_stable_requests` | Two equivalent districts compose identical request signatures and the facade sees the same order; the colorway pin uses the selected variant; the request carries the current revision and seed; treasury and undo are untouched |
| `test_occupied_protected_and_stale_lots_stay_unchanged` | The plan marks locked/occupied lots; the runner places only the first vacant lot; a lot touched during the cycle is skipped as `stale_target`; locked/occupied lots keep their state |
| `test_a_failing_candidate_does_not_repeat` | A refused request is remembered; the next cycle skips it as `repeat_failure` without calling the facade; a revision change allows one retry |
| `test_absent_services_and_empty_pool_are_readable_idle` | Missing provider, list-only provider, resolve-only provider, missing facade and empty pool each return a readable idle; no revision, treasury, undo or toast change |
| `test_daily_cadence_and_teardown` | No run before 06:00; one run at 06:00; no second run the same day; the next game day runs again; teardown stops all clock work |
| `test_missing_template_provider_on_load` | A load with no provider returns idle `provider_missing`, no requests, no mutation; `is_ready()` is false |
| `test_no_vacant_lots_is_a_readable_idle` | A locked district returns idle `no_vacant_lots`; the facade is never called |
| `test_a_refused_plan_is_readable` | A lot that cannot fit returns `refused` with a readable fit reason; the facade is never called |
| `test_requests_are_bounded_per_cycle` | Six vacant lots produce exactly `MAX_PLACEMENTS_PER_CYCLE` requests |
| `test_a_facade_that_does_not_assign_is_unconfirmed` | A facade that returns ok without linking the building is an `unconfirmed` failure; the lot stays vacant |
| `test_a_malformed_facade_result_is_a_failure` | A non-dictionary facade result is a `bad_result` failure |
| `test_parcel_root_mounts_the_growth_runner` | `ParcelRoot.tscn` mounts the runner, binds it to the district manager and leaves it idle without the BC7.1 keys |

The fakes are the BC7.1 seam: `FakeLibrary` implements `list_templates()` and
`resolve_template()`; `FakePlacement` implements `place_growth()` and can record,
refuse, touch a lot's revision or assign a building id. The tests use the real
`ParcelManager`, `DistrictBuildingPool`, `DistrictBuildingGrowthPolicy`,
`ZoneParcel`, `GameClock`, `EconomyManager` and `CommandStack`.

## 5. Commands and exits

All runs from `/d/projects/Blockscape-creator` with a fresh
`APPDATA=$(mktemp -d /tmp/bc62-*)`.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 350 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh bc62_growth` | `test_bc62_growth.gd 83 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 37180 assertions, 4 failures` · `FAILED` — sibling tests only (see below) | **1** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 620 assertions, 0 failures` · `OK` | **0** |
| windowed boot: `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 --quit-after 600` | exit 0; `Vulkan 1.4.359 - Forward+ - AMD Radeon RX 9060 XT`; 0 `SCRIPT ERROR` / `ERROR:` lines | **0** |

The full suite is red on two sibling test files, not BC6.2:
`test_bc41_tools.gd::test_the_snapshot_catalog_merges_every_usable_descriptor`
and `test_bc64_creator_integration.gd::test_a_failed_apply_changes_no_observable_city_state`
/ `test_a_building_move_and_a_parcel_edit_stay_independent`. The first run showed
9 failures, the retry 4, and the failing set moved between runs, so the sibling
lane is still editing. The BC6.2 file passes 83/0 in the same run. The integrator
must re-run the full gate after the siblings settle.

## 6. Visual check

**Windowed boot — observed.** The game starts from `scenes/Main.tscn`, installs the
lane roots (including `ParcelRoot`), and the growth runner is mounted. The log shows
Vulkan 1.4.359 Forward+ on the AMD Radeon RX 9060 XT and no script errors. The runner
idles because BC6.2 registers no provider or facade; this is the intended Wave 6
state.

**Windowed growth placement — NOT RUN.** Reason: BC6.2 ships no default library
provider or placement endpoint; BC7.1 mounts them. Exact check for the integrator:

1. Register the real `BlueprintLibrary` adapter under `&"building_library"` and the
   real placement endpoint under `&"building_placement"`.
2. Start a district with one vacant Residential or Commercial lot and a non-empty
   pool that pins a shipped template.
3. Set the clock to 3× and advance to 06:00.
4. Observe one building appear on the vacant lot; confirm the treasury balance and
   the undo count are unchanged.
5. Save and reload; confirm the building, its lot association and the pool survive.
6. Repeat with a locked lot and an occupied lot; confirm neither changes.

## 7. Contract requests / proposed exceptions

**None written to `docs/CONTRACT-REQUESTS.md`** — the integrator is the sole writer
during the wave. No frozen signature was changed. The two `ServiceLocator` keys are
additive; the contract §9 table does not list them yet. Proposed entry for the
integrator:

```markdown
### CR-XXX — growth seams for BC6.2 / BC7.1
- Requested by: lane Z (BC6.2)
- Why: automatic growth must read library snapshots and invoke placement without
  importing lane B; BC7.1 mounts the defaults.
- Proposed signature: ServiceLocator keys &"building_library" (list_templates,
  resolve_template) and &"building_placement" (place_growth(request) -> Dictionary).
- Fallback used meanwhile: the runner idles with provider_missing /
  placement_missing and mutates nothing.
- Blocks: BC7.1 default registration and the integrated windowed growth check.
```

## 8. Known gaps

- **No default provider or facade.** BC7.1 must register both. Until then the runner
  idles with a readable summary and no city mutation.
- **Runtime-only cadence and failure memory.** The last run day and the failure
  memory are not saved. A save/load can run once more on the load day and can retry a
  failed candidate. Persisting them needs a new save key, which BC6.4 owns.
- **Access checks need a road network.** The runner passes the CR-010 road snapshot
  only when `RoadService` is ready. With no roads the policy skips access; the
  placement facade still re-checks the actual site.
- **Neighbour check is delegated.** The runner does not pass a neighbour snapshot;
  the placement facade's registry overlap check is the authority.
- **Side-access options are not supplied.** The library rows do not carry
  `side_access` / `turning_depth_m`, so the 7.5 m apron rule is not exercised by the
  default library path. BC6.1/BC6.3 can add them through `candidate_options`.
- **Scan cost is bounded by content, not time.** Placements are capped at 4 per day;
  the policy still scans the district's lots and the pool's candidates (pool max 256
  entries, 24 combinations per entry). A very large district can make the 06:00 run
  longer than a frame.
- **Shared full gate is red on sibling tests.** At the time of writing,
  `test_bc41_tools.gd` and `test_bc64_creator_integration.gd` fail in the full
  suite; the BC6.2 file passes 83/0. The failures moved between two runs, so the
  sibling lane is still editing. The integrator must re-run the full gate.
- **Windowed placement is not run.** The integrated BC7.1 check in §6 covers it.

## 9. Lane discipline

Only the grant files, their generated UID sidecars, this report and the `.done`
marker were written. `ParcelManager.gd`, `DistrictBuildingGrowthPolicy.gd`,
`DistrictBuildingPool.gd`, `BuildingRegistry.gd`, `PlaceBuildingCommand.gd`,
`docs/CONTRACT-REQUESTS.md` and every sibling lane are untouched. No git operation
was run. No worker agent was spawned; one read-only audit reviewed the result.
