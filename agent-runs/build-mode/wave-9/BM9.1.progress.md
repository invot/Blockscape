# BM9.1 progress
## Grants
`BuildingRegistry.gd`, only the hook beside `_sync_plants()` (manager). Conditions: nothing runs while no building changed; an edit rebuilds
only the chunks it touches; the edited building is hidden from the batches; move, bulldoze, undo, load leave nothing behind; shadows, colours, picking right.
Measure 300 decorated houses against undecorated (draws, p50, p95, load time; median of 3).
Siblings: BM9.2 afc3211a1ca4708d9, BM9.3 ab05d7df2333e2da4, BM9.4 acd105be12f894222 (path grants only from the manager).
## Design (storage exactly as BM9.4: `detail_rules`, `details`, `detail_cents`; nothing in `overrides`)
- `bm9_1_b/`: DetailCatalog (adapter to BM9.2), DetailLayout (slots, poses, collisions, `BlockPlan.details()`), DetailEdits (actions, HUD rows), DetailField (drawing).
- One 3D box test for everything: doorways, openings, stairs, posts, trellises, roots, parts, other details. Own rows first, then rows with a slot, then automatic ones.
- `details()` never asks `surfaces()` or `plants()`; `surfaces()` cuts the details out of the walls.
- With `detail_rules` the old hard-drawn lamps, pots, boxes, shutters are left out (StyledMesher, StyledEntrances, BlockMeshBuilder, WallMarks margins).
- A window box or shutter with a row holds its bay's opening through Shuffle.
## State: finished
Model, session, view, district batches, G1, tests, measurement, windowed check and report are done. See `BM9.1.report.md`.
## Repair round 1 of 2 (finished, see the report)
Gate defects D1 (lot line, sidewalk), D2 (garden paths), D3 (ground beside a porch), D4 (climbers), D5 (garden plants). Plan:
- `bm9_1_b/Surroundings.gd`: what is round a building in plan metres (lot, paths, sidewalks, garden plants); `BlockPlan.look_round()`, never saved.
- Layout: automatic items keep off all of it (next spot, else left out); the player's stay and get a problem text; refused while placing.
- `DetailField`: solves again only buildings whose surroundings changed, on `surfaces_changed`, `parcel_changed` and a garden signal.
- Quote: `PlatformSite.lot_issues` also covers the player's items.
- D4: leaves are an obstacle for automatic items; only the player's items clear leaves.
