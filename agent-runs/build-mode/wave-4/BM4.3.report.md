# BM4.3 report: ground cover around buildings (lane B)

Revision: `eba0a55` plus the uncommitted Wave 4 work of all lanes. Nothing committed.

## Files created
- `systems/building_editor/build_mode/bm4_3_b/GroundSink.gd`, `ShellGround.gd`, `GroundPlan.gd`, `StandingGround.gd`, `BuilderGround.gd`
- `tests/test_bm4_3_b.gd`
- `BM4.3.interface.md`, `BM4.3.evidence/` (pictures, `results.txt`, probe)

## Files edited
- `blocks/BlockBuilder.gd`: draft, detached buildings and the drag in progress lay their outlines on the ground cover; stage light set to the district's.
- `blocks/BlockMeshBuilder.gd`: `build_on_ground` also returns the pieces standing on the ground. Meshes are unchanged.
- `BuildingRoot.gd`, `BuildingStudio.gd`, `studio_grass.gdshader`
- `ApplyLotEditCommand.gd`: one granted line, see below.

## Wave 3 defect found and fixed
Redo of a one-sided extension put the house back half the extension away from where it stood (z 1.0 instead of 0.5). `KIND_REVISION` passed the instance's current transform instead of the target. Tests cover a revision that moves nothing, a one-sided extension, adding a garage, and house and garage reshaped in one step, each undone and redone twice.

## What it does
- On a real lot the district draws the plants and the builder only sends clearances, so nothing is planted twice.
- Foundations, porches, decks, steps and flower beds clear the ground; small plants stay against the plinth.
- A new front door gets its path worn into the lawn. If the door did not move, no path is sent.
- The free stage grows the same plants from the same `GroundCover` class.

Example: `set_clearance(&"builder:open", {"polygon": ..., "margin": 0.04, "fringe": 0.3})`, removed by `clear_clearance(&"builder:open")`.

## Commands
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | |
| `scripts/test.sh bm4_3_b` | 0 | 124 assertions, 0 failures |
| `scripts/test.sh bc51` / `bm3_1_b` / `bm3_5_c` | 0 | 404 / 819 / 122, 0 failures |
| `scripts/test.sh architecture` | 0 | 1045, 0 failures |
| `scripts/test.sh`, run 1 | **1** | 77481 assertions, 1 failure: `test_bm4_2_a` lupine mesh budget |
| `scripts/test.sh`, run 2 | **1** | 77741 assertions, 1 failure: `test_building_math` replacement; also a SCRIPT ERROR in `test_bm4_1_t._end` |
| `scripts/test.sh test_b` | 0 | 21976, 0 failures, no SCRIPT ERROR |

**No full suite has been green yet**, and both allowed runs are used, so there is no `.done`. Run 1: BM4.2's file was mid-edit; its filter passes now (1197, 0). Run 2: `test_building_math` passes alone, and BM4.1 changed the failing teardown while the suite was running. With that change every `test_b*` file passes in order, `test_building_math` included. That the broken teardown caused the failure is the likely reading, not proven. Open: one green full suite.

## Visual check (real window, real GroundCover)
Same cottage before, during a wall drag, after cancel, after Apply, after undo and redo; at grass height, at the foundation, at the door and from above.
- Plant buffers within 30 m are identical by hash after opening, cancel and undo; redo equals Apply. Terrain heights and revision do not change during the preview.
- Garden plants under an extension: 22 before, 0 during, all back after undoing the draft.
- No blades through walls or steps in the pictures. Sunlit lawn: district 99/123/78, stage 94/119/73 (RGB).
- Clock paused, frames 0.8 s apart: grass, flowers and garden trees move, walls do not. Judged from still frames, not live motion.
- District views at three distances (45, 130 and 260 on the probe's scale).

## Drag timing, ms, input to visible p95 (limit 50)
| | Wave 3 | on a lot | free stage |
|---|---|---|---|
| cottage 2 floors | about 17 | 27.6 | 18.2 |
| cottage 6 | 31.0 | 40.2 | 27.4 |
| victorian 6 | 35.6 | 39.4 | 28.8 |
| urban 6 | 34.9 | 42.8 | 28.4 |

Slower than Wave 3 on a lot but under the limit. An earlier run the same day, before BM4.1's new garden trees were seen, gave 21.7, 28.5, 32.7 and 34.4 on a lot. Siblings were working on the same machine, so the cause is not separated. Single slowest frame: 72 ms.

Stage lawn while orbiting, plants on against off: 3.8 to 4.2 against 3.2 ms per frame (p50), GPU 2.2 to 2.4 against 2.2 ms.

## Contract requests
None. Both requests to BM4.1 (lifted buildings, gardens making way) are delivered; the garden one is checked in the window, lifted buildings through the drag, cancel and undo comparison.

## Known gaps and risks
- NOT RUN: frame time of the Wave 0 scenes (BM4.5's gate), dusk (the game has one fixed sun), biomes other than meadow in a window.
- `BuildingStudio` was seen in a window: planted lawn, clear floor. Its grass looks paler than the district because that scene has its own light, which was left alone. Its live-lot mode is not wired to the clearances; the block builder replaced it.
- The preview clears the path to a moved door but pavers appear only on Apply.
- The stage sun has the district's height, colour and strength but always lights the front.
- After Apply, `LotGardens` lays the garden out again, so a tree can change kind (green to orange in the pictures).
- BM4.1 was still editing during these runs; repeat the probe `look` and `garden` once it is done.
- Full suite prints `!is_inside_tree()` 14 times from `BlockBuilder._mark_hidden/_facing`, code this task did not touch.
- The test process leaves 19 small resources at exit (`bm3_1_b` leaves 10); no nodes among them.
