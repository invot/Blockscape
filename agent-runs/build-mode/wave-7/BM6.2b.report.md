# BM6.2b: people walk on the paths

**What the player sees.** People leave through the door, take the garden path through its gate to the sidewalk, follow sidewalks around corners and dead ends, and cross on the painted crossings or where a public path crosses. Those who meet keep to the right. They go around houses, closed fences and the fences between gardens. When a path is changed or erased they turn onto the new way from where they stand.

**How.** The trips still come from the simulation. Once a trip has reached its destination there (13 ticks without change), a worker thread finds the walk; until then the person waits or finishes the stretch he is on. The network people are drawn on is separate from the one the simulation measures with, whose points, connections and route lengths are unchanged (tested). Nothing is saved.

## Files
- New: `systems/roads/build_mode/bm6_2_r/WalkNet.gd` (network and walks), `WalkRoutes.gd` (notices changes, one worker job at a time), `tests/test_bm6_2b_r.gd`
- Changed: `CrowdProjection.gd` (follows a walk), `CrowdRenderer.gd` (two lines: reports a changed plan), `SidewalkGraph.gd` (two read-only getters)

## Decisions
- A house without a garden path: from the door straight over the lawn to the nearest sidewalk, then on sidewalks. Only where there is no way at all, or no street, the whole trip is a straight line as before.
- A house without a door is left through the middle of a wall.
- Trips under 20 m are walked straight if no wall, fence or street is between.
- People turn over a few ticks instead of at once.

## Measured
300 houses (29 garden paths, no fences), 1,200 people, real window, old and new crowd in turns, median of three runs. Runs used a scratch copy of the Wave 6 commit plus my files, because building files were being edited.

| | before | now |
|---|---|---|
| Crowd tick, first 1,500 ticks: p50 / p95 | 3.59 / 4.64 ms | 2.54 / 3.36 ms |
| Crowd tick, up to tick 4,000: p50 / p95 | 2.75 / 3.39 ms | 2.28 / 2.69 ms |
| Tick in the second after an edit: p50 / p95 | 12.87 / 15.96 ms | 13.28 / 24.31 ms |
| Walkers seen under a strange roof | 2,810 of 20,441 | 0 of 22,875 |
| Walkers seen on the road away from crossings | 3,794 | 0 |

- All walks follow the new network 18 ticks (0.9 s) after an edit. No step was longer than the walking pace.
- The game's own crowd at the highest speed: 105 people, about 8,800 looks, 0 faults. Paused: nobody moves when the camera moves or a path is erased.
- By mouse: fence, path through it, gate made; people pass 0.23 m from its middle; path erased under them: they go around the end of the fence.

## Open
- After an edit the crowd tick is slow, before this task too: people's ground heights are read again (12 to 25 ms in `_lod_pass`; finding the ways costs 0.1 to 1.2 ms of it). The first two or three ticks are now up to about 10 ms slower than before. Not fixed.
- Cars do not stop for people on crossings.
- At high game speed plans change before people arrive, as before: they turn around on the way.

## Checks
check.sh, bm6_2b_r, sim_tier_b, bm5_2_t, bm6_2_r, architecture, mobility, bm5_1_r: exit 0, no script errors. The mouse, pause and high-speed run was repeated on the shared tree with the final code. The 300-house runs came before the last small fix (all streets removed while people wait). No full suite. No contract change.

Evidence: `BM6.2b.evidence/` (`cost.txt`, `live.txt`, pictures, `probe/people.gd`).

## Repair round 1 (gate: D3, D2, D4)

**D3.** A door behind a porch or deck is reached at the foot of its steps. People walk from there over the steps and the floor to the door, at the height of the boards; rails are walls to them. The garden walk starts at the foot and passes the landing when the steps are at the side. Paths snap to the foot. Asked from BM7.1's `PlatformWays.rows`.
**D2.** Everything the automatic garden places stays off floors and steps, those of upper decks too. A mailbox that would stand there goes to the other side of the walk. On lots without a platform the same code runs as before. Where the steps moved the walk, plants near it can differ from before.
**D4.** A path that runs through a deck, or ends at its rail, is refused while drawing and says why. One drawn onto the steps is cut at their foot. An upper deck does not stop a path under it.

Changed: `PathDoors.gd`, `PathPlan.gd`, `WalkNet.gd`, `WalkRoutes.gd`, `CrowdRenderer.gd`, `LotGardens.gd`, `tests/test_bm6_2b_r.gd` (4 new tests; each fails with its part of the fix taken out). New: `systems/roads/build_mode/bm6_2_r/PathPorches.gd`.

| Repeated | gate | now |
|---|---|---|
| `world.gd 5 side`: people through the rail | 16 of 16 | 0; 15 down the steps, 15 through the door |
| the same: feet below the floor | all | 0 of 2,330 looks |
| `world.gd 5`: through the rail, feet below | 0, all below | 0, 0 of 1,461 looks |
| `world.gd 5`: path through the deck | built | refused with the reason |
| `people.gd live` | 0 faults | 0 faults |
| `people.gd cost`, tick p50 / p95 to 1,500 | 2.54 / 3.36 ms | 2.50 / 3.32 ms |
| the same to 4,000 | 2.28 / 2.69 ms | 2.29 / 2.70 ms |
| the same after an edit | 13.28 / 24.31 ms | 13.19 / 24.34 ms |

Costs are medians of three runs. With porches on 225 of the 300 houses (new, two runs): p50 3.48 and 2.83 ms to tick 1,500, 2.59 and 2.54 ms to 4,000; after an edit p95 about 29 ms. The Wave 6 crowd in the same runs: 4.55 and 3.89, 2.97 and 2.92 ms, p95 about 19 ms.

`world.gd` no longer loads because `PlatformSite._place` is now `place`. I left it alone and ran a copy with that one call changed, `BM6.2b.evidence/probe/gate_world.gd`, which also takes three pictures of the steps.

Open: a porch with rails and no way down is still walked through by people whose only door is behind it. A path that already lies under a deck stays until it is edited, then it is refused.

Checks on the final code: check.sh, bm6_2b_r, bm5_1_r, bm6_2_r, sim_tier_b, architecture: exit 0, no script errors. Earlier in this round also bm7_1_b, bm6_1_b, bm6_3_i, bm6_5_c, bm5_2_t, bm4_1_t, mobility: exit 0. No full suite. BM7.1 was still working on D1 (levelling the ground), so `world.gd` should be repeated once that is in.

Evidence: `repair_world.txt`, `repair_cost.txt`, `repair_*.jpg`.
