# BM7.1 report (lane B): editable exterior platforms

Revision: working tree on `1778ae2` (main), nothing committed. **PASS** with the gaps listed at the end. The gate failed once (D1, D5, D6); see "Repair round 1", which replaces older statements below where they differ.

## Files created
- `systems/building_editor/build_mode/bm7_1_b/`: `Platforms.gd` (15 presets, properties, finishes), `PlatformLayout.gd` (layout on top of `DetailsSolver`),
  `PlatformMesher.gd`, `PlatformEdits.gd`, `PlatformHandles.gd`, `PlatformSite.gd` (ground, lot)
- `tests/test_bm7_1_b.gd`
- `agent-runs/build-mode/wave-7/BM7.1.{interface,progress,report}.md`, `BM7.1.evidence/` (pictures, logs, `probe/walk.gd`, `looks.gd`, `run.sh`)

## Files edited
- `systems/building_editor/blocks/`: `BlockPlan`, `BlockSession`, `BlockBuilder`, `BlockMeshBuilder`, `BlockLotSite`
- `systems/building_editor/`: `LiveLotQuote`, `ApplyLotEditCommand`; granted by BM7.4 section 8: `BuildingPlacer`, `PlaceBuildingCommand`, `RelocateBuildingCommand`, `BuildingMaterials`
- `systems/building_editor/features/details/details_mesh.gd` (`_add_part` is now public `add_part`)
- Earlier own-lane folders (rule 21): `bm2_2_b/StyledEntrances`, `bm2_2_b/StyledMesher`, `bm3_1_b/VolumeEdits`, `bm6_1_b/BuildingLinks`, `bm6_1_b/LinkWorld`, `bm6_1_b/WindowSets`
- `ExteriorAssembly.gd` was not needed.

## Tests added
`tests/test_bm7_1_b.gd`, 1087 assertions: every preset and action, freestanding and wall-hosted, ways down with no rail across, door kept free, uneven ground,
inside corner, missing support, blocked access, host deletion, house resized and moved, copy and mirror, handles, preview = applied = restored,
houses without platforms unchanged, place/relocate/edit/undo/redo on a slope, path to a porch door, lot fit, Studio copy, plants under a porch, hood under a balcony.

## Commands run
| command | result |
|---|---|
| `bash scripts/check.sh` | exit 0 |
| `bash scripts/test.sh bm7_1_b` | exit 0, 1087 assertions, 0 failures (the filter finds and runs the file) |
| `bash scripts/test.sh architecture` | exit 0, 1149, 0 |
| `bash scripts/test.sh` (second of two, final code) | exit 0, 104608, 0; only the known "Static variable" message at exit |
| `-- --dev` | started, ran 40 s with no script error, closed by my timeout (exit 124). Nothing was operated in it |
| `walk.gd b back`, `walk.gd c street` (window) | exit 0, every check passes |
| `looks.gd looks back` (window) | exit 0, 15 of 15 presets |
| BM6.5 `links.gd 3 40`, `life.gd 100`, `preview.gd 1200` (window) | 0 faults each. Run before the two last fixes (plants under a porch, hood under a balcony), not repeated |

## Visual check: windowed, what I saw
`walk.gd` runs the integrated check on a sloping lot, falling away behind the house (`b_*`) and towards the street (`c_*`).
- With synthetic mouse events: porch and deck drawn by dragging, balcony placed by a click, a depth dot pulled, one undo.
- Through session commands, not the mouse: finishes, wider house, the other opening, undo of these, apply.
- A second door was **added** beside the front door; an existing opening was not moved.
- Finishes stay separate, porch, deck and balcony follow the wider house, and the house is identical after saving and loading.
- On the falling side the deck stands on its lattice skirt, the steps reach the lawn and the rail is open there.
- Past the lot line the reason shows while dragging and Apply is refused; a shallower porch then fits (`c`).
- Looking found faults that are now fixed: ground forgotten after the first platform or an undo, "Storeys 0" in the readout, bushes growing through porch floors in the
  builder, the house's own hood coming up through a balcony, sideways boards on posts, no reason while dragging past the lot line.

Drag of the wraparound porch (1600 x 900): handler p50 17.8, p95 18.8 ms; to the picture p50 22.6, p95 25.7 ms (22.8 / 23.8 and 25.9 / 28.6 before tuning).
**This is still above 16.7 ms, so dragging the largest porch stays below 60 FPS.** Most of it is the mesh (10.3 ms, 4.0 ms without the porch).
One run each; I did not check that the machine was otherwise idle.

## Contract requests
None.

## Known gaps and open risks
- (Solved in repair round 1: lawn over floors.)
- Dragging a large porch is below 60 FPS, see above.
- In the test city the balance did not change on Apply (free funds), so the charge was checked only in the headless test.
- The city's garden walk still runs straight from the door (`LotGardens.gd`, another lane). Plants may stand between the posts of an upper deck.
- A recessed balcony on a pitched roof gives the house a gable on either side.
- A block copy of a Studio design brings decks, porches, balconies and awnings, not cornices or columns.
- Buildings that grow by themselves (`BuildingRoot`) do not fit their platforms to the ground again.

## NOT RUN
- Moving an existing opening in the window, and finishes, resize and opening by mouse in this probe (BM7.3 reports a mouse run of its panel).
- Speed compared with the state before this wave, and a frame rate check of a city with many porches.

## Repair round 1
**For BM6.2b:** `PlatformSite.ways()` and `PlatformWays.floor_at()`: foot of the steps, way to the door, floor height at a point.

**D1, lawn over floors: fixed.** The ground under a porch, deck or patio is levelled with a margin of 0.4 m or a little more (drawn squares are 1.56 m), only ever lowered.
- A cut of 0.35 m or more keeps the old lawn in place behind a low stone edge; the way from the steps stays open.
- It is part of "Site grading" in the quote (new item in the result: `platform_cents`), charged as quoted. Bringing old ground back is free.
- The builder shows it while dragging by swapping terrain meshes only; heightmap and saves stay untouched. The builder and the applied ground are equal to the bit.
- The old heights stay with the building (`blocks["attachment_cut"]`), so removing the platform, moving, bulldozing and undo give the exact old ground back.
- It refuses (`ground_cut`, blocking, with the reason) when the cut would pass the lot line or reach a street, a path or a neighbour. Allowed right at the edge: 4 cm along a lot line, 6 cm along a street
  (its skirt reaches 25 cm down), 1 cm beside paths and buildings. A path that ends within 2.5 m leads to the house and follows the ground.
- A standing building, also from an older save, changes only when its platforms or outline are changed. Repainting costs 0.

**D5: fixed.** The stair head stands beside a rooftop deck with a gap in the rail; in the deck's corner only when the roof has no other room. Roof boxes of the style that would stand on the deck are left out.
**D6: fixed.** The bands were on rail posts, not on roof posts. Rail posts, balusters and other upright boards now have the grain standing, whatever board the player picks (`r1_posts_and_roof.jpg`).

Found on the way: `RelocateBuildingCommand` levelled the old place instead of the new one. Fixed; only tests use that class.

New files: `bm7_1_b/PlatformWays.gd`, `PlatformGrade.gd`, `PlatformGroundBack.gd`, `PlatformEarth.gd`, `bank_lawn.gdshader`. Also edited: `bm2_2_b/StyledRoofs.gd`, `bm3_1_b/BuildingProperty.gd`. `BuildingSitePrep.gd` was not needed.

| command  | result |
|---|---|
| `check.sh`; tests `bm7_1_b`, `bm7_4_c`, `architecture` | exit 0 each |
| tests bm2_2, bm3_, bm4_3, bm6_1, bm6_2, bm6_3, bm7_, building_, block_, cp33, lot_edit, growth, terrain, ux14 | exit 0 each |
| `bm7_1_b` with the levelling switched off for one run | fails (30 or more failures), so the tests notice D1 |
| `burial.gd 100 0.02`, `0.05`, `-0.03` | 33 of 36 platforms free of lawn, 0 %. The other 3 are refused at the lot line on the street side: patio at 2 and 5 %, stepped deck at 5 % |
| `exercise.gd 100 0.08` | 4 faults, all in its door step (it looks for controls that are elsewhere, as BM7.4 noted); paid 5,782,022 as quoted, undone and redone to the cent, saved and loaded |
| `opening.gd` (the replacement for that step) | 0 faults |
| `cases.gd 100 -0.03` | 1 fault: "wing deleted". The probe's click hits the porch in front of the wing, so Delete removes the porch. Refusals, move, undo and copy pass |
| `price.gd costs` / `make` with Wave 6, then `read` | 427 prices equal; 21 of 21 old houses unchanged, free to apply again |
| `links.gd 3 40`, `life.gd 100` | 0 faults each |

Dragging a wraparound porch (12 x 8 m house, city, machine not checked for other load): handler about 23 ms on flat ground, about 30 ms on a 5 to 12 % slope, single moves up to 50 ms. **Below 60 FPS, and slower on slopes than before the repair.** Mostly the mesh and solving the porch.
Everything above ran on the final code except `price.gd` and `opening.gd`, which ran before the last speed changes in `PlatformGrade.gd`.

Not solved, or not done:
- A patio or stepped deck close to the street can still be refused on a slope that rises to the street; the message says to raise, shrink or move it.
- When a new building replaces an old one, the old one's cut stays in the ground.
- Buildings placed in the same edit beside the cut are not seen as neighbours. Self-growing buildings still do not fit platforms to the ground.
- No third full test suite (the two allowed were used in round 1).
- While I checked the tests without the fix (about 22:34, under a minute) another test run was active on this tree; if it failed in `bm7_1_b`, run it again.
