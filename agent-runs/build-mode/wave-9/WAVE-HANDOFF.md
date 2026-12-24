# Wave 9 handoff (BM9.4)

**Gate, round 2: PASS** (2026-12-24, with minor defects open). D1 and D2, which blocked round 1, are fixed; so are D3 and D4. Nothing left blocks. Contract is v16 (CR-104, with `lot_gardens` added). `MANAGER-SUITES.done` holds only a time, so the full suite's result is not part of this gate. Numbers and what was not run: [BM9.4.report.md](BM9.4.report.md).

## Repaired since round 1 (BM9.1)
| Defect | Now |
|---|---|
| D1: details on the sidewalk or past the lot | gone, measured on what is drawn; plates flat on a wall may pass the line by up to 5 cm. The player's own item is refused there, and it blocks a drag or a move with "The bench reaches 1.4 m past the lot line." |
| D2: details on a garden path | automatic ones step aside, and come back on undo and when the path is bulldozed. The player's own stay, with a notice |
| D3: floating beside a porch | on the lawn at 8 % and 12 % |
| D4: details thinned ivy | 7,772 leaf clusters at 0, 50 and 100 % |

## Not blocking
| Item | Severity | Owner | Path to grant |
|---|---|---|---|
| **D6, new with the repair:** a design with an item this build lacks gives a script error when it is put on a lot. `OwnDetails.outlines()` calls `Catalog.stands({})`, which reads `about["mount"]`. The building is still built, at its price, but its own items are then not used to find a place inside the lot. One line, `about.get("mount")`, should do; worth doing before the commit | minor | BM9.1 | `bm9_1_b/DetailCatalog.gd` |
| **D5, improved, not gone:** rose leaves reach into about 10 of 412 items, by up to 0.36 m. `ROOM` is 0.38 m for a rose; the drawn bush is wider | minor | BM9.1 or next T task | `systems/zoning/LotGardens.gd` |
| A chair can stand without its table where the table no longer fits | cosmetic | BM9.1 | `bm9_1_b/DetailLayout.gd` |
| While a house is dragged in the builder the readout still says "Fits this lot."; the reason comes on release | minor | BM11 | `BlockBuilder.gd` |
| The notice about details on a path stays on screen after the path is gone | cosmetic | next H task | `ui/chrome/` |
| The relocation ghost and the pictures of designs (Templates, My designs) show no details | minor | BM11 | `BuildingGhost.gd`, `BlockSession.gd` |
| After the first load details fill in over 6 to 9 s for 300 houses, nearest first | minor | BM11.2 | `DetailField.gd` |
| "Item not available ... item not available" twice in one row of the list | cosmetic | next H task | `ui/build_mode/bm9_3_h/` |
| "Show" for links, two-tile plant drawer at 150 % | minor | next H task | `ui/flyout/`, `ui/build_mode/` |
| Loading 300 houses takes 12 to 13 s; open items of Wave 8 not named here | known | as in its handoff | |

## Decisions
1. Automatic details are never saved. Only the player's rows are, under `details`; the rules under `detail_rules`; what was paid under `detail_cents`.
2. Automatic, locked and detached details are free. Only added or copied items cost, once. Removing one refunds nothing.
3. A row names a slot of the building's shape, not a position. When its slot is covered, by a mirrored part for instance, the row rests and comes back with the slot.
4. A missing library item keeps its row and price and does not block Apply.
5. New climbers grow at 80 % / 80 % (`gen` 2); those planted before keep 60 % / 60 %.

## For Wave 10
- For what stands at a building in the city ask the service `building_details`, `get_details(building_id)`. `BlockPlan.details()` alone answers for open land; call `look_round()` first when the building has a place. Never write an automatic item into the plan.
- `PathRibbons.get_path_surface_at()` gives the surface and height for steps, sound and dust.
- Something new that takes room on the ground must be checked against details as well as plants, paths and doors.
- Style ids are those of `BlockStyles.FORMS` (`brick`, `urban`). An unknown id silently gives the plain look.
- Count city details with `registry._details.count()`; wait until the field no longer processes.

**The user's own files, not part of the wave:** `data/RoadProfile.gd`, `systems/roads/RoadMeshBuilder.gd`, `RoadRoot.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`, `tests/test_vehicle_models.gd`, `tests/test_ux13_notices.gd`, `ui/chrome/toast_card.gd`, `docs/road-building/`. Leave them out of the wave's commit.
