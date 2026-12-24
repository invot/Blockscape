# BM7.2 report (lane A): outdoor finishes, component kit, paving on cliffs

Revision: working tree on `1778ae2` (main), nothing committed. **PASS** (own acceptance and headless gates).

## Files
- `assets/build-mode/exteriors/`: `exterior_finishes.gd` (19 `bx_` finishes, 10 components, key = `id[:turn][:rrggbb]`),
  `exterior_kit.gd` (7 infills, 3 skirts, 4 posts, 3 brackets, cap rail), `finish.gdshader`, `materials/`, `textures/` (mipmaps, VRAM compressed).
- `assets/build_mode/bm7_2_a/`: texture and material generator, contact-sheet renderer.
- `assets/build-mode/paths/path_kit.gd` (granted): where the ground is steeper than 0.6 m/m (plus 0.5 m either side) a built surface is
  laid as one plain, finely cut ribbon; flags, stones, bricks, boards and kerbs are cut square where it begins. Level decks are not touched.
- `tests/test_bm7_2_a.gd`, `assets/CREDITS.md`. No downloads.

Interface and examples: `BM7.2.interface.md` (unchanged names; `DetailSurfaceSet` has no `material_ids()`, noted there).
BM7.3 already consumes `Finishes` (`ui/build_mode/bm7_3_h/finish_rows.gd`); BM7.1's interface names the same component ids.

## Commands (after the second cliff fix)
| command | result |
|---|---|
| `bash scripts/check.sh` | exit 0 |
| `bash scripts/test.sh bm7_2_a` | exit 0, 380 assertions, 0 failures (the cliff test samples lip to foot: no gap, no ground showing through) |
| `bash scripts/test.sh bm5_3_a` | exit 0, 1066, 0 |
| `bash scripts/test.sh architecture` | exit 1, 1149, 3 failures, all BM7.1's in-flight `bm7_1_b/Platform{Edits,Handles,Mesher}.gd` (private access). 0 failures before those files existed |
| `evidence/probe/run.sh <scratch> river.gd` (window) | River and Lake dug by pointer, all checks pass (`game_river.txt`) |
| `bash scripts/test.sh` | run once before the cliff fixes: only my credit rows failed, since fixed. Not repeated |

The window run used a scratch export of `HEAD` plus this `path_kit.gd`, because BM7.1's files did not parse then.

## Observed (`BM7.2.evidence/`)
- `finishes.png`, `parts.png`, `tints.png`: boards level on floors and walls, upright on posts and skirts; glass and lattice see-through;
  mortar and cream stripes keep their colour under a tint. A missing finish gives a flat colour (tested).
- `cliff_before.png` / `cliff_after.png` (3 m drop): lip and foot closed for all five built surfaces.
- `game_cliff.jpg`, `game_feet.jpg`: about 4 m plateau cut by the River and Lake tools, seven surfaces, from above and 1.6 m up.
  No gap or ground wedge at lip or foot.
- Flat and sloping ground up to 0.43 m/m: vertex arrays of all seven surfaces identical before and after (56 cases).

## Seen, not mine or by design
- Paths stop where the path tool finds water, so on the banks above the water they end partway down the face.
- The level boardwalk deck over the Lake plateau dips into the ground and shows only in stubs (lane R's deck line; my change does not touch it).
- The face is plain material: a brick path's face has no brick joints, stepping stones become one stone strip.

## NOT RUN
- The integrated porch, deck, stairs and balcony check on a slope (needs BM7.1/BM7.3; BM7.4's final gate).

## Open
- B: `BuildingMaterials` must resolve `bx_` keys (granted to BM7.1).
- During this work `path_kit.gd` did not parse for some minutes (about 17:46 to 17:50); siblings' runs from then are void.
- Contract requests: none.
