# Wave 8 handoff (BM8.5)

**Gate: PASS** (2026-12-24). Nothing found blocks Wave 9. Two items are worth a small repair now: G1 and G2 below. The manager's full suite is not part of this gate: `MANAGER-SUITES.done` holds only a time, no result. Contract is v15 (CR-103). Checks, numbers and what was not run: [BM8.5.report.md](BM8.5.report.md). Earlier decisions stand.

| Provider | File | Consumer |
|---|---|---|
| BM8.5 | [BM8.5.interface.md](BM8.5.interface.md): plant rows, hosts, statuses, price, save section | all |
| BM8.1 | [BM8.1.interface.md](BM8.1.interface.md): growth surfaces, trellises, session actions | BM8.2, BM8.4 |
| BM8.2 | [BM8.2.interface.md](BM8.2.interface.md): drawing, `climber_view`, climber tool, beds | BM8.1, BM8.4 |
| BM8.3 | [BM8.3.interface.md](BM8.3.interface.md): species, leaf parts, lattice finishes | BM8.1, BM8.2 |

## Decisions
1. A plant is a saved wish: host, seed, species, look, cuts. Place and shape are worked out from the support every time and never saved.
2. Plants on a building live in its block plan; plants on a player's fence live in the save section `climbers`.
3. A missing support never deletes a plant: not drawn, free, reported, back when the support is back. This includes a wall that a copied part covers.
4. A root steps aside at most 2 m. A new fence takes a plant within 0.35 m that faces the same way.
5. $45 for each growing plant, no recurring cost. Removing a plant refunds nothing.

## For Wave 9
Rules to keep:
- Ask `BlockPlan.surfaces()` for walls, trellises, posts and pergolas, and `ClimberRules.locate()` for a plant's place. Never read it from the mesh.
- A new kind of support needs a row with the same fields as in BM8.1's interface; `clear` must hold everything a plant may not cover.
- `GroundCover.stands_on()` leaves out the district's paths. To test for a path, measure against `RoadSegment.get_plan_polyline()`.
- A closed builder keeps its last model, plants included, in its own hidden view. Count city plants below `%World`.
- Compare old saves with numbers rounded: a text copy of a float differs in the last digits.

| Open item | Severity | Owner | Path to grant |
|---|---|---|---|
| **G1 (rest of D9):** a saved design with a porch still opens past the lot line on lots with an inward bend (beside a turning circle), although there is room behind. 3 of 30 lots with a 2.4 m porch, 4 of 30 with 3.6 m. The game says so and the player can drag the house back. Cause: `inside_lot()` treats every edge of the lot as a straight limit, which only holds for lots without inward corners | minor | BM8.1 | `systems/building_editor/build_mode/bm7_1_b/PlatformSite.gd` |
| **G2:** at the default 60 % coverage and density every plant fills only the lower half of a trellis. Better: 80 % and 80 % | minor, looks | BM8.5, needs the manager's word | `core/build_mode/bm8_5_c/ClimberRules.gd` (`SETTINGS`) |
| `surfaces()` costs 26 ms for a building of 12 parts and 12 ms for 40 x 40 m with 12 floors, on every preview of a planted building | minor | BM11.2 | `GrowthSurfaces.gd`, `WallMarks.gd` |
| 300 fences cost 1,600 draws; the district view was already below 60 FPS | known | BM11.2 | `FenceField.gd` |
| Loading 300 houses takes 14 s, 15 s with 600 plants | known | BM11.2 | `SaveService` providers |
| A lupine near the camera has about 482 triangles (200 wished); seasons are never called; wind not looked at | minor | next A or T task | `assets/build-mode/`, `ClimberView.gd` |
| At 150 % in 1280x720 the plant drawer shows two tiles; no "Show" for links in the builder | minor | next H task | `ui/flyout/`, `ui/build_mode/` |
| Open items of Wave 7 not named here, D8 excepted (fixed) | | as in its handoff | |

**The user's own files, not part of the wave** (none is staged): `data/RoadProfile.gd`, `systems/roads/RoadMeshBuilder.gd`, `RoadRoot.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`, `tests/test_vehicle_models.gd`, `tests/test_ux13_notices.gd`, `ui/chrome/toast_card.gd`, `docs/road-building/`. Leave them out of the wave's commit.
