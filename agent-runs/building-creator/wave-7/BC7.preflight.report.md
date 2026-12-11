# BC7 preflight — execution sheet

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator`
- Status: **PREFLIGHT COMPLETE** (read-only). BC7.1 implementation has not started; Wave 7 begins after the Wave 6 checkpoint.
- Sources: `docs/building-creator/prompts/BC7.1.prompt.txt`, `docs/building-creator/DESIGN.md` Release scenarios 1–4, `agent-runs/building-creator/wave-6/BC6.2.fix.report.md`.
- Local-first triage: Bionic `qwen4-35b-a3b` at `127.0.0.1:1235` named three risks: baked city visuals unshipped, live quote/gate revision mismatch, and live variant loss. The first prompt returned no content; the second short prompt returned 721 characters. File inspection confirmed all three. No Claude or Codex call.

## 1. Entry and readiness map

| Need | Exact entry | State |
|---|---|---|
| Normal start | `project.godot:10` → `res://scenes/Main.tscn`. No `*menu*.tscn` exists. Build/Community are HUD modes: `ui/chrome/mode_switcher_module.gd:3,58,64`; Build's Studio tile is `ui/flyout/flyout_content.gd:114`; the inspector's live action is `ui/inspector/inspector_card.gd:30`. | **Working** for Main → HUD. A separate menu scene is **absent**; if required, it is a new path outside the BC7.1 grant. |
| Lane roots | `scenes/Main.gd:15-31`: Terrain, Road, Parcel, Building, Interaction, Sim, Utility, Metrics, Mobility, Scenario, Economy. `_ready` `:43`; `_install_lane_roots` `:95`. | **Working.** Order is presentation, not dependency. |
| Roads ready | `systems/roads/RoadRoot.gd:64-67` builds the graph and calls `RoadService.set_network(network)`; `RoadRoot.gd:101` clears it. `RoadService.gd:64` `is_ready`, `:91` `query_edges_in_rect`, `:106` `get_revision`. | **Working.** RoadRoot is before ParcelRoot, so growth planning sees the road snapshot. |
| Parcels + pool ready | `systems/zoning/ParcelManager.gd:55-58` registers `&"parcels"` and the save provider; `:389` `get_building_pool`, `:400` `get_growth_seed`, `:414` `save_state`, `:307` `assign_building`. `ParcelRoot.gd:55-80` `_ready`; `:150` `_mount_growth`. | **Working** for pool data and the runner mount. **Gap:** no `&"building_library"` or `&"building_placement"` registration. |
| Growth runner | `DistrictBuildingGrowth.gd:43-44` service keys; `:104` `is_ready`; `:120` `placement_transform_for`; `:173` `_run_cycle`; `:289` `_execute_request`; `:304` `road_stale`; `:514` roads match. | **Working headless: 142 assertions, 0 failures.** It idles in production until BC7.1 registers both seams. |
| Building registry | `systems/building_editor/BuildingRoot.gd:28-34` creates `BuildingRegistry`; `:45-95` action routing; `:98` `open_studio`; `:142` `open_live_lot`. `BuildingRegistry.gd:245` `get_mesh_for`; `:312` `_insert`; `:341` `_create_display`. | **Working** for Studio meshes and save/load. **Gap:** no baked city mount. |
| Readiness order | Main installs ParcelRoot before BuildingRoot. `ParcelRoot._ready` runs before `BuildingRoot._ready` registers `&"buildings"`. | **Integration risk:** the growth facade must resolve `&"buildings"` lazily inside `place_growth`, or register after BuildingRoot. A cached null registry would fail the first cycle. |
| Save order | `core/save/SaveSchema.gd:13-17`: terrain, roads, parcels, buildings. `core/SaveService.gd:240-300` applies in that order. | **Working.** Parcels restore associations before buildings restore instances. |

## 2. BC6.2 handoff to use

### Placement frame

`request.placement_transform: Transform3D` is authoritative. The request also carries `placement_origin`, `placement_yaw_deg`, `placement_anchor_kind`, `floor_centroid` and `body_envelope_centroid`; the old `anchor`, `rotation_deg` and `shell_polygons` stay.

```gdscript
basis = Basis(Vector3.UP, deg_to_rad(-rotation_deg))
origin = anchor + basis * (floor_centroid - body_envelope_centroid)
```

Do not compose `anchor` plus `Basis(UP, +rotation_deg)`. The old convention left the real tower 3.283 m off plan and 9 of 12 body-envelope points outside; the 90° terrace had 8 outside. The current test suite proves 0 outside for both, and the negative control proves the old convention still fails (`tests/test_bc62_growth.gd`, 142/0).

### Road guard

Every request carries `road_revision` and `road_signature`. `_roads_match()` re-queries the live edges before every queued placement; a mismatch returns a `road_stale` skip with no facade call and a vacant lot. A prior candidate that drops or edits roads makes the remaining requests skip cleanly. The BC7.1 facade must still re-query roads and re-run the strict policy before `registry.add` / `assign_building`.

### Bidirectional association

- `BuildingInstance.parcel_id` is a saved field: `data/BuildingInstance.gd:17`, `:108-145` (`to_dict`/`from_dict`).
- The lot side is saved in `ParcelManager.save_state` (`:414-450`): `building_ids`, `protected_building_ids`, `locked`.
- The manual path already writes both: `ApplyLotEditCommand._apply_parcel` (`:660-668`) sets `instance.parcel_id` and calls `assign_building(..., true)`.
- The growth facade must set `instance.parcel_id = request.parcel_id`, add the instance, and call `assign_building(parcel_id, instance.id, false)`. The lot side alone is not enough; the save must restore both sides.
- The `BuildingRegistry` save section stores the instances (`:264-280`); `BuildingInstance` stores the blueprint and transform.

## 3. Runtime-bake lifecycle

| Existing callback | Exact entry | Use |
|---|---|---|
| District setup | `runtime_bake_district.gd:39` `setup(cache, options)` | Create once in `BuildingRoot._ready` after `registry.setup`. |
| District entries | `runtime_bake_district.gd:49` `set_entries(entries)` | Pass `registry.get_all()` (it accepts `BuildingInstance` rows). |
| District rebuild | `runtime_bake_district.gd:58` `rebuild()` | Call after a batch of changes or a load. |
| District outputs | `:80` `get_multimesh_nodes`, `:108` `get_assets` | Verify the city mount and draw-call counts. |
| Instance setup / sync | `runtime_bake_instance.gd:40` `setup`, `:56` `sync(cache)`, `:70` `get_asset` | Use for a per-building mount when the district mount is too large. |
| Cache | `runtime_bake_cache.gd:40` `get_asset(blueprint, options, assembly, revision)` | The one bake entry point. |

The district file says the registry hookup is deliberately absent (`runtime_bake_district.gd:14-17`): the integrator hands it the registry's instances. That is the BC7.1 job.

**Current production gap:** `BuildingRegistry.get_mesh_for` (`:245`) calls `BuildingShellBuilder.build_mesh`, and `_create_display` (`:341`) attaches one `MeshInstance3D` per building. `RuntimeBakeDistrict.new` and `RuntimeBakeInstance.new` appear only in `tests/test_bc54_runtime.gd` and `systems/building_editor/features/runtime/runtime_bench_main.gd`; no production root mounts them. The city therefore draws studio meshes, and draw calls scale with building count.

**Hook points inside the granted registry:** `_insert` (`:312`), `_erase` (`:87`), `replace_blueprint` (`:109`), `move` (`:140`), `load_state` (`:283`). Refresh the bake district after each. Keep `get_mesh_for` for `BuildingGhost.gd:73` and the Studio preview; do not remove the studio mesh cache.

## 4. Four release cases

| Case | Reusable fixture or proof | Existing working pieces | Integration gaps | First falsifying observation | Overlap / contract request |
|---|---|---|---|---|---|
| **1. First build** (blank Studio, L shell, standalone wall, window resize, roof/finish, undo/redo, save, reload, place) | `tests/test_bc42_assembly.gd`; `tests/test_bc61_workflows.gd` Studio paths; `agent-runs/building-creator/wave-6/BC6.1.live-lot.png` and `BC6.1.after-apply.png` for the live visual. | Studio session, assembly, templates, save/load, Build > Studio tile. | No separate menu; the current start is `Main.tscn` → HUD Build. No windowed run in this preflight. | The Build > Studio tile opens no blank Studio, or save/reload loses the L shell, window, roof or finish, or Place differs from the preview. | Studio/UI files are outside the BC7.1 grant. A menu scene would be a new path: contract request or NOT RUN. |
| **2. Complex build** (20-story stepped mixed-use tower, linked floors, curved storefront, split podium, balcony/skybridge, parking; Studio vs baked city; picking) | `tests/fixtures/building_creator/linked_tower_v2.tres`; `BC64Fixtures.linked_tower()`; `tests/test_bc64_creator_integration.gd:740`; `tests/test_bc54_runtime.gd`; `runtime_bench_main.gd`. | 20-story fixture, assembly, bake classes and bake tests, Studio preview. | No production `RuntimeBakeDistrict` mount; city uses `BuildingShellBuilder`; no draw-call/frame-time capture. | The city has no `RuntimeBakeDistrict`/`MultiMeshInstance3D` groups, draw calls scale with copies, the Studio and city silhouettes differ, or picking misses at the ground/middle/top story. | `BuildingRegistry.gd` and `BuildingRoot.gd` are in the BC7.1 grant; internal edit, no contract request. Keep the ghost path separate. |
| **3. Live buildings and lots** (occupied sloped lot, resize building and parcel, live quote, apply/undo/redo once, cancel, obstructed move, stale quote, unaffordable) | `tests/test_bc61_workflows.gd` live stale-quote path; `dev/live_lot_probe.gd`; `dev/bc6_growth_compat_probe.gd`; `tests/test_bc64_creator_integration.gd` G1; `ApplyLotEditCommand` tests; `BC6.1.live-lot.occupied.png`. | `StudioLotContext`, `LiveLotQuote`, `ApplyLotEditCommand`, quote/undo, manual association, save/load. | Review F2: `StudioLotContext` sends the lot revision (`:267`) but `BuildingPlacer.gate_footprint` compares the manager revision (`:385`, `:444`). Review F3: `_connect_session` (`:139`) observes only session signals. F5: `LiveLotQuote` omits authored site work (`:229`). F7: live blueprint authoring identity missing (`BuildingStudio._adopt_template_result`, `:574`). | A two-lot city shows `quote.stale = true` or `can_apply = false` before any edit (F2). Or `can_apply` stays true after an external `parcel_changed` (F3). Or Apply changes the treasury before confirmation, or undo loses the lock/identity/grading. | `BuildingPlacer.gd`, `StudioLotContext.gd`, `LiveLotQuote.gd` are lane B and **not in the BC7.1 grant**. F2/F3/F5 need a contract request or one-file exception. |
| **4. Templates and growth** (shared/custom variants, two colorways, switch, place exact variant, save/reload, identical seed growth, manual locks) | `tests/test_bc43_templates.gd`; `tests/test_bc53_growth_policy.gd`; `tests/test_bc62_growth.gd` (142/0); `agent-runs/building-creator/wave-6/BC6.3.pool.png`; the growth-compatibility review probe. | Templates, pool and seed, strict policy, growth runner, transform and road guard, manual protection. | No production provider/facade registration; `ParcelRoot` mounts before `BuildingRoot`'s registry; F7 live variant identity; the same-seed proof is headless, not windowed. | Growth returns `provider_missing` or `placement_missing`; a locked/manually protected lot receives growth; the same seed and pool produce a different request order; a saved variant/colorway cannot resolve after reload. | `ParcelRoot.gd` is in the BC7.1 grant (lane Z overlap, resolved by the grant). F7 needs a `BuildingStudio.gd`/`StudioLotContext.gd` exception or contract request. |

## 5. Integration edits, overlap and contract requests

| # | Edit or gap | Files | Lane | BC7.1 grant | Action |
|---|---|---|---|---|---|
| G1 | Register the library provider and placement facade; mount the real growth endpoint | `systems/zoning/ParcelRoot.gd` | Z (BC6.2) | **In grant** | No contract request. Resolve `&"buildings"` lazily in the facade; unregister both keys in `_exit_tree`. |
| G2 | Mount `RuntimeBakeDistrict` and refresh it on registry mutations | `BuildingRegistry.gd`, `BuildingRoot.gd` | B | **In grant** | No contract request. Keep `get_mesh_for` for the ghost and Studio. |
| G3 | Fix the multi-lot quote: use the lot revision, not the manager revision | `systems/building_editor/BuildingPlacer.gd` (`:385`, `:444`) | B | **Not in grant** | Contract request or one-file exception. Use `get_parcel_revision(lot.id)` for `result["parcel_revision"]` and the stale compare; add a two-lot test. This is a release-case-3 blocker. |
| G4 | Observe external lot/building changes while a live quote is open | `systems/building_editor/StudioLotContext.gd` (`:139`) | B | **Not in grant** | Contract request or one-file exception. Connect `EventBus.parcel_changed`, `building_placed`, `building_removed`; restage and publish a review state. |
| G5 | Include the blueprint's authored site work in the live quote | `systems/building_editor/LiveLotQuote.gd` (`:229`) | B | **Not in grant** | Contract request or one-file exception; route to the live-quote owner. |
| G6 | Preserve the exact live variant/colorway identity on save | `BuildingStudio.gd` (`:574`), `StudioLotContext.gd` | B | **Not in grant** | Contract request or one-file exception. Stamp `authoring["template"]` when a template is opened/selected; verify save/reload resolves the exact variant. |
| G7 | Run the "normal menu" path | New menu scene | Integrator/UI | Not in grant | The current start is `Main.tscn` + HUD Build/Community; no separate menu exists. A new scene is a contract request or the windowed path is NOT RUN with that reason. |
| G8 | Shared full-suite failure | `tests/test_contract_requests.gd` on sibling reports | Shared | n/a | Not a BC7.1 code gap. The integrator re-runs the full gate after the sibling reports are fixed. |
| G9 | Windowed release gate | The four cases above | BC7.1 | n/a | This preflight did not run windowed Godot. BC7.1 must run the four cases after its Wave 6 checkpoint. |

## 6. Local-first triage note

Bionic `qwen4-35b-a3b` (`127.0.0.1:1235`) returned three risk statements:

1. Baked city visuals are test/bench classes; the registry still draws studio meshes.
2. The live quote tracks the lot revision, while the gate compares the manager revision; a two-lot quote can be stale.
3. A live session blueprint can lose its template variant/colorway on save.

The first short prompt produced no content (the model spent its budget on reasoning); the second short prompt returned 721 characters. File inspection confirmed all three. The exact paths are in §2–§5. No frontier model was called.

## 7. Boundaries

- Only `BC7.preflight.report.md` and `BC7.preflight.done` were written.
- No windowed Godot was run.
- No game, test, contract or `.godot` file was changed.
- No Git operation, no subtask, no nested agent.
- `D:/projects/Blockscape` (the separate Claude UI checkout) was not touched.
- This is a preflight, not the BC7.1 gate. BC7.1 must run `check.sh`, `test.sh bc71_release`, `test.sh`, `test.sh architecture` and the four windowed cases after the Wave 6 checkpoint.
