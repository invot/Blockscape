# BM6.2 (lane R): path contacts, linked edits, walking network

**Result.** Paths tell doors and fences exactly where they end and cross, the same while drawing, at commit and after undo. A path, its door and its gate are one stroke, one charge, one undo. Items 1 to 4 of the notes are done, item 5 except the torn paving on a dug cliff.

## What changed
| Item | Now |
|---|---|
| Contacts | `get_path_ends`, `get_path_crossings`, `get_path_surface_at` on `&"path_surfaces"` ([interface](BM6.2.interface.md), examples in section 2) |
| Commands | `RoadCommand`, `RemoveRoadCommand` are parts of a `LinkedEdit`; path tool, road tool and Bulldoze commit through `wrap()`. The path tool's price and refusal include doors and gates |
| 1 Garden paths | Joined to the sidewalk in the walking network; a path that leads nowhere is not taken as a start or end |
| 2 Community over paths | Same 18 lots with a brick, concrete or no path across the land (12 before) |
| 3 Refusals | Sidewalk to sidewalk: "Draw the path beside the street, not on it." A sidewalk far above or below the ground (way up steeper than 1 in 2): "The sidewalk is 1.5 m above the ground here, too steep to walk. Level the ground up to it, or draw a longer path." No steps are built |
| 4 Street or lot over a path | Paths no longer hold the ground; footbridges and streets still do |
| 5 Texts | "This door is right at the sidewalk. It needs no path.", "The sidewalk is right here. No path is needed."; cents shown when whole amounts look equal (158 and 158) |
| 5 Dirt, gravel | Heaped up to a raised sidewalk, 2 cm below its top |
| 5 Round street ends | On a slope the end follows the street from its middle on; no green gap, uphill or downhill. Applies to existing streets too, drawing only, nothing saved |
| Extra | A slanted path to a door was refused as "through a building"; fixed |

## Files
- Created: `systems/roads/build_mode/bm6_2_r/PathContacts.gd`, `tests/test_bm6_2_r.gd`, `BM6.2.evidence/` (pictures; probes `raised.gd`, `cliff.gd`, `cost.gd`).
- Edited: `systems/roads/`: `RoadCommand.gd`, `RemoveRoadCommand.gd`, `RoadTool.gd`, `RoadIntersectionBuilder.gd`, `RoadRoot.gd` (demolish line only; the user's lines untouched); `systems/roads/build_mode/bm5_1_r/`: `PathPlan`, `PathRibbons`, `PathRules`, `PathShape`, `PathTool`, `RoadRefresh`, `StreetHeights`; `systems/mobility/SidewalkGraph.gd`; `systems/community/WorldSnapshot.gd`; `systems/terrain/SiteGrading.gd` (`existing_roads()`), `systems/terrain/build_mode/bm5_2_t/PathRelief.gd`.
- Older test changed on purpose: `test_bm5_1_r.gd`, `test_a_street_is_crossed_between_its_sidewalks`: strokes with both ends on sidewalks now expect the refusal of item 3 (they were built before).
- Contract requests: none.

## Checks
| Command | Exit |
|---|---|
| `scripts/check.sh` | 0 (716 scripts) |
| `scripts/test.sh bm6_2_r`, `bm5_1_r`, `architecture` | 0, 0, 0 |
| `scripts/test.sh` (final code) | 0 (99130 assertions, 0 failures) |
| `scripts/test.sh` (earlier) | 1: one failure, private access in `PathContacts.gd`; fixed |

Prompt cases in `test_bm6_2_r.gd`: near miss, tangent, crossing, end at a door, two paths at one fence, queries in another order, cancelled and failed drafts. Disconnected route: walking network tests.

**Windowed** (scripted input, throwaway saves):
- Path through a fence to a house, wider, entrance locked, path moved, four undos: all checks pass with BM6.1's `walk.gd` and the real BM6.1 and BM6.3 (`path_fence_door.jpg`). The probe is theirs, the run is mine.
- `mix.gd` seeds 11 (40 steps) and 23 (70 steps): 0 faults, undo, redo and reload included.
- Pictures: `community_over_paths.jpg`, `loose_paths_at_raised_sidewalk.jpg`, `street_end_uphill_before_after.jpg`.
- Cost of one new plan while drawing among 35 lots, links included: about 0.5 ms (garden) and 1.1 ms (60 m path); worst single plan 7.4 ms.

NOT RUN: frame rate in a large district; the high sidewalk refusal and item 4 in the window (unit tests only); a real turning circle (`turnaround_m`) on a slope in the window (unit test only).

## Known gaps
| Gap | Where |
|---|---|
| **Visible people still do not walk on paths.** The crowd goes in straight lines and never asks the walking network; only route lengths do | `systems/sim/tier_b/CrowdProjection.gd`, sim lane |
| Paving on a dug cliff still tears (`left_cliff_paving.jpg`): each stone or slab takes one height at its middle and lies flat. Not contained in lane R | `assets/build-mode/paths/path_kit.gd`, lane A |
| A sidewalk that ends up high because the ground is dug **after** the path was laid still gets a steep ramp; only drawing refuses | `PathRibbons.gd` |
| Old footpaths of the road tool get several path ids when crossed | saved data, left alone |
| Section 0, row 1 of BM6.5's interface still lists my void `RoadService` calls; nobody uses them | BM6.5 |

The network revision keeps counting after a failed linked edit, on purpose: street shapes are cached by it.
