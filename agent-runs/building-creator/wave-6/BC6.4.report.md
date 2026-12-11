## BC6.4 — QA: cross-system tests: report

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`), branch
  `codex/building-creator`, baseline `d2200a8` (`creator-wave-6-start`). No commit, tag, push,
  checkout or reset was run; the original checkout was never opened. Every run used its own
  `APPDATA`/`LOCALAPPDATA` under `/tmp/bc64_appdata_*` (Windows path via `cygpath -w`).
- Status: implementation complete and deterministic. All four headless gates exit 0 on the final
  tree (`check.sh`, the lane suite, the full suite, `architecture`), and a windowed run of the
  lane suite exits 0. A transient BC6.1 catalog mismatch (G2 in §6) was red earlier in the run and
  cleared before the final pass; it is recorded because the brief asks for gate history, not
  because anything is outstanding.

### 1. Files

Created, all inside the grant (Godot `.uid` sidecars included):

| File | Size | What it is |
|---|---|---|
| `tests/test_bc64_creator_integration.gd` | 1,310 lines | The suite: 13 tests, 274 assertions |
| `tests/fixtures/building_creator/bc64_fixtures.gd` | 383 lines | Versioned fixture module and `FixtureTerrain` |
| `tests/fixtures/building_creator/legacy_shell_v1.tres` | 2.8 KB | Wave 1 shell: `save_version 1`, no `authoring` |
| `tests/fixtures/building_creator/linked_tower_v2.tres` | 5.5 KB | BC4.2 tower: `save_version 2`, 4 linked storeys |
| `tests/fixtures/building_creator/_generate_fixtures.gd` | 21 lines | One-shot asset writer; the suite only loads the `.tres` |
| `*.gd.uid` ×3 | 20 B each | Engine sidecars for the three new scripts |

Edited: **none**. Every modified or untracked project path in `git status` belongs to the BC6.1 /
BC6.3 lanes (`systems/building_editor/BuildingStudio.gd`, `BlueprintLibrary.gd`, `BuildingRoot.gd`,
`PlaceBuildingTool.gd`, `StudioLotContext.gd`, `ui/building_creator/**`, `test_bc61_workflows.gd`,
`test_bc62_growth.gd`, `test_bc63_hud_workflows.gd`). The `*.import` entries are LF→CRLF rewrites
from the engine's import pass, not content changes.

### 2. Fixtures

- `FIXTURE_VERSION = 1` on every terrain, parcel, curb and variant row; a loader refuses a
  version it does not know instead of silently changing a scenario.
- **Terrain**: linear east-west gradient `0.06`. `FixtureTerrain` keeps every graded pad (a later
  pad over the same ground wins) and returns an undo token, so a second site's grading is not
  mistaken for new earthworks on the first. `content_snapshot()` reports the pads; `call_snapshot()`
  reports the call counts, so a rollback can be proven without pretending the ground was untouched.
- **Four parcels** (`LOT_SIZE = 34`; the protected one is 30): slope `(-17,-17)`, free `(40,40)`,
  east `(90,-17)`, protected `(-80,-20)`. The protected lot already holds `bld_fixture_legacy` as a
  manual placement, so growth, save/load and undo all start from a non-empty protected city.
- **Street and curbs**: one 140 m `street` profile along `z = 25`. Every lot is inside the 30 m
  access distance, no footprint sits in the road band, and a lot-boundary edit keeps a gap to the
  curb. Two non-overlapping cuts at `s = 20` and `s = 55` prove a delta undo removes only its own.
- **Legacy asset** (`legacy_shell_v1.tres`): 2 storeys, 10 × 8 m, 6.4 m, 4 walls per floor, 1 door,
  6 windows, 80 m², `save_version 1`, `authoring` empty. It prices, places and reopens unchanged.
- **Linked tower** (`linked_tower_v2.tres`): 4 storeys, 12 × 8 m, 11.2 m, 96 m², `save_version 2`,
  one `stack_id` on all four authoring rows (`story_1`, the lowest). Its draft is kept in the
  fixture module so the asset and the source data cannot drift.
- **Variants**: three variants (flat/brick, gable/render, hip/timber) on a shared layout and two
  colorways (slate, sandstone) that remap named material slots.

### 3. What the 13 tests pin

| Test | Regression it detects |
|---|---|
| `test_a_sloped_terrain_charges_exact_cents_and_undo_refunds_them_exactly` | float money or rounding: charge is `int` cents, exactly construction + site work; undo refunds the exact cents; redo charges the saved amount |
| `test_a_cheaper_revision_never_produces_a_negative_refund` | a "refund" for a cheaper shell: construction 0, no negative quote line, treasury unchanged, undo restores the dear shell |
| `test_a_protected_parcel_blocks_growth_and_survives_save_and_load` | growth on a manual/protected lot, or a save that loses protection and the building association |
| `test_the_legacy_fixture_asset_keeps_its_wave_one_shape` | an asset upgraded in place: version 1, no authoring, 2 × 10 × 8, 6 windows, same price after `from_dict`, template capture refused |
| `test_the_linked_tower_fixture_applies_as_one_shell_and_undoes` | a linked stack losing storeys or stack ids through apply/undo/redo; two undo entries instead of one |
| `test_a_curb_connection_is_priced_in_the_lot_transaction_and_undoes_as_a_delta` | a curb priced twice or a revert that removes the neighbour's cut |
| `test_a_failed_apply_changes_no_observable_city_state` | a half-applied failure: content, saved sections, history, events and toasts unchanged; the pad was cut and restored; a clean retry commits |
| `test_a_noop_revision_is_refused_without_history_or_mutation` | a no-op pushing an undo entry |
| `test_a_stale_quote_is_refused_before_any_mutation` | a stale quote applying at the old price |
| `test_a_building_move_and_a_parcel_edit_stay_independent` | a move on one lot disturbing a shell on another; a boundary-only revision charging construction |
| `test_corrupt_authoring_payloads_are_refused_whole` | a malformed row half-loading, or a corrupt record browsing as a template |
| `test_variants_are_isolated_and_the_resolved_selection_survives_save_load` | `resolve()` returning a shared Resource: mutating variant A must not change B or the library; the selected template/variant/colorway survives a slot |
| `test_the_same_inputs_replay_identically_through_a_full_undo_redo_round_trip` | non-determinism: two runs from the same baseline produce identical content **and** identical per-step states through apply → undo → redo |

Determinism: four consecutive green runs produced the same `274 assertions, 0 failures`; the
replay test compares two independently built cities, not one run twice.

### 4. Gates (real output)

Run pattern for every command (unique directory per run):

```bash
cd /d/projects/Blockscape-creator
RUN_APPDATA="$(cygpath -w /tmp/bc64_appdata_<n>)"; mkdir -p /tmp/bc64_appdata_<n>
export APPDATA="$RUN_APPDATA"; export LOCALAPPDATA="$RUN_APPDATA"
```

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 352 scripts, 0 parse failures` · `check.sh: OK (project parse)` | **0** |
| `bash scripts/test.sh bc64_creator_integration` | `test_bc64_creator_integration.gd  274 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh` | `tests: 37389 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd  623 assertions, 0 failures` · `test.sh: OK` | **0** |
| Windowed lane run (see §5) | `274 assertions, 0 failures` | **0** |

Transient shared-gate history, recorded per the brief: while BC6.1 was mid-write, `check.sh`
reported `PARSE FAIL` on `systems/building_editor/BuildingStudio.gd` and
`ui/building_creator/dev/live_lot_probe.gd`, the full suite failed 7 assertions in
`test_bc61_workflows.gd`, and it later failed G2 in `test_bc41_tools.gd`. I did not touch any of
those files; I retried after the lane settled and each cleared. The final run of every gate is
recorded above.

### 5. Windowed check

- **Lane suite with the renderer on** (engine resolver, no `--headless`):
  `"$(bash scripts/godot.sh)" --path . -s res://tests/run_tests.gd -- bc64_creator_integration`
  → `274 assertions, 0 failures`, exit 0. The cross-system flow therefore runs with a real window
  and renderer, not only headless.
- **UI check: NOT RUN for this lane.** BC6.4 writes no UI and the integrated Studio is BC6.1's live
  surface. Exact integrator check: open `scenes/Main.tscn`, enter the Building Creator, Templates
  tab, choose "Render gable", place it on an empty lot, confirm the quote row and one Undo; then
  attempt the protected lot and confirm the district growth plan skips it. Record the observed
  result at integration.

### 6. New findings

**BC6.4-G1 — a rolled-back apply bumps `BuildingInstance.revision`.** Owner: lane B (BC5.1).
The first run of `test_a_failed_apply_changes_no_observable_city_state` reported exactly three
differing fields, all monotonic counters: `buildings[1].revision`,
`buildings_section.instances[1].revision`, `buildings_section.revision`. Cause:
`ApplyLotEditCommand` reverts the shell through `BuildingRegistry.replace_blueprint()`, which
increments `revision` on both the swap and the revert. Content is identical, but a retry carrying
`expected_building_revision` is told its quote is stale, and a cache keyed on the revision
invalidates. The suite excludes the counter from the "no mutation" field set and asserts
`after >= before`, so a fix cannot lower it. Reproducer: commit a revision with
`fault_injection = FAULT_PARCEL` and read `.revision` before and after — the reproducer is the
test itself.

**BC6.4-G2 — the stock template scan breaks `test_bc41_tools` (observed, now cleared).** Owner:
BC6.1 (catalog merge) plus the BC4.1 test. `systems/building_editor/BuildingStudio.gd:1414-1419` merges
`template_rows() + library_rows()` into the **base** catalog's `templates` tab, which is 21 rows at
baseline; `tests/test_bc41_tools.gd:401` still assumes only `structure` has base rows
(`base = 5`, else 0). Failure:
`templates carries the base rows plus every feature row: got 21, want 0`.
Reproducer when it was red: `bash scripts/test.sh bc41_tools` → `349 assertions, 1 failures`,
exit 1. Fix: count `CreatorCatalog.normalize(catalog[tab]).size()` as the base, or publish the
template rows through `feature_catalog` only. This was the missing-stock-scan handoff to BC6.1;
the final full run is green (`37389 assertions, 0 failures`), so the base count now matches.

Observation, not a failure: with no road network `RoadService.save_state()` returns `{}`, so the
save omits `roads`; on load `SaveService` warns `section 'roads' is absent from this save; clearing`
and `provider 'roads' did not clear (2)` because `RoadService.load_state` returns `ERR_UNAVAILABLE`
without a network. No assertion fails and save/load still restores the design. Recorded because
BC6.1's live-lot save path will meet the same warning.

### 7. Interface handoffs exercised

All frozen; the suite calls them as shipped in Waves 1–5:

- `LiveLotQuote.compute(request)` with `kind` (`new` / `revision`), `expected_building_revision`,
  `expected_parcel_revision`, `roads`, `site_plan`, `boundary`; reads `ok`, `can_apply`, `reason`,
  `charge_cents`, `construction_cents`, `site_cents`, `grading_cents`, `site_delta_cents`,
  `retained_cents`, `items`, `revision`.
- `ApplyLotEditCommand.prepare()` / `get_quote()` / `get_building_id()` / `cost_cents` /
  `fault_injection = FAULT_PARCEL`; a refused commit returns `false` and publishes nothing.
- `BuildingRegistry.add()` / `get_instance()` / `replace_blueprint()` / `save_state()` /
  `load_state()`; `BuildingInstance.parcel_id` and `revision`.
- `ParcelManager.add_parcel()` / `assign_building()` / `release_building()` / `is_locked()` /
  `save_state()` / `load_state()`; `parcel_changed` counted, never emitted by a failed apply.
- `DistrictBuildingGrowthPolicy.plan()` and `REASON_PROTECTED`.
- `TemplateLibrary.capture()` / `save()` / `add_variant()` / `add_colorway()` / `summary()` /
  `resolve()` / `resolve_blueprint()` / `row_for()`; `VariantResolver.resolve()`.
- `SaveService.save_slot()` / `load_slot()` on an isolated slot id; parcels and buildings restore,
  the absent `roads` section is the only warning.
- `RoadService.set_network()` / `get_curb_plan_count()` / `has_curb_plan()` / `clear_curb_plans()`
  through the BC5.1 `site_plan` protocol (`CurbSitePlanAdapter`, `is_ready` / `get_quote` /
  `apply` / `revert`).

### 8. Contract requests

None. No frozen name, parameter or return type changed. The suite adds no production API: fixtures
are `Resource` assets and a `RefCounted` module, money stays `int` cents, and persistence goes
through the existing `SaveService` providers.

### 9. Known gaps

- G1 above: the counter bump is pinned as a known gap, not hidden.
- `FixtureTerrain` is a facade double with a linear slope, not `TerrainService`; it satisfies the
  same four calls `LiveLotQuote.terrain_ready()` needs. A future terrain change must keep that
  facade.
- The curb adapter is a test double for BC5.2's site plan; the real `RoadService` plan registry is
  asserted (count and ids), the real adapter is not.
- No pointer-driven UI flow and no pre-Wave-4 **slot** migration: the legacy coverage is a
  `save_version 1` blueprint asset plus an old instance row with `parcel_id`/`revision` absent.

### 10. Remaining work

- **Lane B**: consider G1 — restore the saved revision on a rollback, or give
  `replace_blueprint()` a `bump_revision` flag the revert can turn off. No BC6.4 test blocks on it.
- **Integrator**: run the §5 windowed smoke through the real UI as part of the wave's integrated
  windowed check. Nothing in BC6.4 is waiting on another lane.

### 11. Verdict

**PASS.** All four headless gates exit 0 on the final tree (check 352 scripts; lane suite 274/0;
full suite 37,389/0; architecture 623/0), the lane suite also passes windowed, and the suite is
deterministic over repeated runs.
