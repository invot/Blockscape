# BM6.3b: fences and platforms, damaged fence rows

Revision: `1778ae2` plus the uncommitted Wave 7 tree. No commits made.

## What changed
1. **A new fence no longer goes through a deck, porch or balcony steps.** The preview turns red with the reason ("The raised deck is in the way. End the fence at its edge." / "The steps of the raised deck are in the way. End the fence beside them."); releasing builds and charges nothing. A fence may meet the edge (up to 0.1 m in) or run along it, and its end snaps to the edge. Ramps count as steps. A floor higher than the top of the fence does not block, so a fence still passes under a balcony. Saved fences are not checked and stay.
2. **A fence row whose line has text, an empty value or a list in it** is skipped alone; the later fences load.

Files:
- `D:/projects/Blockscape/systems/interaction/build_mode/bm6_3_i/FencePlatforms.gd` (new; reads BM7.1's `PlatformSite.outlines()` and `has_any()`, `BlockPlan.platforms()`)
- `D:/projects/Blockscape/systems/interaction/build_mode/bm6_3_i/FenceTool.gd` (`refusal()`, `_snapped()`, `_drop()`)
- `D:/projects/Blockscape/systems/interaction/build_mode/bm6_3_i/FenceField.gd` (`load_state()`)
- `D:/projects/Blockscape/tests/test_bm6_3_i.gd` (5 new tests; none loosened)

## Checks (scratch APPDATA)
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | 736 scripts, 0 parse failures |
| `scripts/test.sh bm6_3_i` | 0 | 414 assertions, 0 failures |
| `scripts/test.sh architecture` | 0 | 1155, 0 |
| `scripts/test.sh interaction` | 0 | 334, 0 |
| `probe/run.sh <out> deck.gd` (real window, synthetic mouse) | 0 | all checks pass |

No SCRIPT ERROR in the final logs. In a scratch copy (deleted) `bm6_3_i` fails without the refusal (27 failures) and without the line check (16 failures). The full suite was not run.

Cost of the check beside a house with a deck: median 0.21 ms, at most 0.43 ms a move.

Evidence, in `BM6.3b.evidence/`: `through_deck.jpg`, `through_steps.jpg`, `to_the_edge.jpg`, `at_the_edge.jpg`, `deck_window.txt`, `probe/`.

## Open
- The path half of D4 is lane R's.
- Only drawing is checked. A deck added later over an existing fence is not refused, and raising a fence under a balcony is not checked.
- The posts of a high balcony or upper deck do not stop a fence that passes under it.
- A patio counts as a deck: a fence across it is refused.
- The automatic garden fence (`systems/zoning/LotGardens.gd`) was not looked at.
