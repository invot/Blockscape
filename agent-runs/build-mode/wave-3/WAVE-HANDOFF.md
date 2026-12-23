# Wave 3 handoff (BM3.5)

Baseline: tag `build-mode-wave-3-start`; the manager's opening gates passed. Earlier decisions stand.

## Interfaces
| Provider | File | Consumer |
|---|---|---|
| BM3.5 | [BM3.5.interface.md](BM3.5.interface.md): `primary_id`, one Apply, identity rules (settled) | BM3.1, BM3.4, BM3.2 |
| BM3.4 | [BM3.4.interface.md](BM3.4.interface.md): roles, fit, reasons (settled) | BM3.1, BM3.3 |
| BM3.2 | `BM3.2.interface.md`: snap thresholds, hysteresis | BM3.1 |
| BM3.1 | `BM3.1.interface.md`: manipulation state | BM3.3 |

## Decisions
1. A property is one lot, one occupied primary and any number of dependent accessories. A second home or business on the lot is refused.
2. A property of several parts is one `PropertyTransaction`. A single building keeps using `ApplyLotEditCommand`.
3. Fit is judged once for the whole property, before anything changes, with BM3.4's `evaluate_property`. The registry checks ownership only.
4. An accessory never counts as a home, shop or factory in scenarios or metrics.

## Extra paths (this wave only, besides MANAGER-NOTES.md)
| Task | Added path | Limit |
|---|---|---|
| BM3.1 | `systems/building_editor/BuildingPlacer.gd` | the "occupied" gate and property neighbours |
| BM3.1 | `systems/building_editor/StudioLotContext.gd` | `_first_building` returns the primary |
| BM3.1 | `systems/building_editor/build_mode/bm1_2_b/` | drafts that hold several parts; old drafts must still open |
| BM3.1 | older tests of your own files | only where this wave changes what they assert; list each in your report |
| BM3.2 | `PlaceBuildingTool.gd`, fourth item | `commit()` uses `BuildingProperty.command(request)` and `_refresh` its `quote`, once BM3.1 has published it, so moving a house takes its garage along |
| BM3.3 | `tests/test_ux22_catalog_settings.gd` | the Camera control count and the two pivot keys |
| BM3.4 | `systems/scenarios/ScenarioService.gd`, `systems/metrics/MetricsService.gd` | skip instances with a `primary_id` when counting buildings by use |

## Gate status
**PASS after repair round 1** ([BM3.5.report.md](BM3.5.report.md)). The three defects of the first run are repaired and checked in the window: a short Shift drag moved the wrong part (BM3.1), "As a twin" refused a side wing (BM3.1), a refusal stayed on the card (BM3.3). The full suite on the repaired tree and on the commit alone is the manager's run.

## For Wave 4
Contract is v10 (CR-094 and CR-097 done). Interfaces: the five `BM3.*.interface.md` files.

Rules to keep:
- Change, move, copy and demolish buildings only through `BuildingProperty`. A new kind of part follows the `property_part` protocol (`BM3.5.interface.md` section 2).
- Count homes, shops, workers and goals by primary buildings only: skip an instance that has a `primary_id`.
- Gardens and paths see several buildings on one lot. The entrance belongs to the primary.
- Undo and redo raise edit counters. Compare content, never counters.

| Open item | Owner | Path to grant |
|---|---|---|
| The info card covers props just right of and below it. Hide or shrink it while Shift is held or more than one thing is selected | BM4.4 | the card in `ui/` |
| At 150 % the settings drawer clips long cards, the older Camera ones too | BM4.4 | `ui/flyout/`, `ui/chrome/flyout_drawer.gd` |
| The readout can cover the lot; the pending cost in the top bar does not follow a held drag | BM4.4 | `ui/block_builder/`, `ui/build_mode/bm3_3_h/` |
| `TerrainProtection.build_mask` takes 2.2 s with 300 buildings and 36 streets | BM4.1; BM11.3 retests | none |
| Plants and gardens around a property with garage and shed; built lots stay bare | BM4.1 | `systems/zoning/LotGardens.gd`, `scenes/world/GardenKit.gd` |
| Foliage shader is outside BM4.2's scope | BM4.2 | `assets/models/quaternius/nature/` |

**The user's own road work** (tracker, 2026-12-23) stands uncommitted in this checkout and is not part of the wave: `data/RoadProfile.gd`, `systems/roads/RoadMeshBuilder.gd`, `RoadRoot.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader`, `tests/test_road_scale.gd`, `tests/acceptance/street_scale.gd`. It sets road and car scale, parking bays and lane paint. Do not edit, stage or revert it (rule 23). **Wave 5 builds on it.** `RoadTool.gd` is BM3.2's.

Later waves:

| Open item | Owner |
|---|---|
| A new building next to a street stalls two frames of about 1 s each in the 300-building district, before this wave too. Any height change there does it; `RoadRoot._on_terrain_edited` rebuilds every road, the likely cause. Older than the user's road work too | BM5.1 to look, BM11.2 retests |
| Drag in the 300-building district: 65 to 69 ms p95 | BM11.2 |
| Groups that contain a building cannot be copied as a group | BM6.x, and tell the user |
| Bulldozer picks by the ground, not the wall; pitched roofs are not part of the pick shape | BM6.3 |
| Moving a pair of wings on both sides of a house far behind it is refused with a reason; nothing changes | known limit, no owner |
| A closed courtyard's floor still counts in slab and price; garages have no garage door; the card shows no price while a detached building is drawn | next B task |
| Six road maps without mipmaps | BM5.3, `assets/generated/roads/*.png.import` |
| "Static variable" error at exit, `PreviewPipeline.gd:244` | manager to assign |
| Known gaps of imported shells | `BM2.2.report.md` |
