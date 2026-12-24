# BM6.2b progress (people drawn on paths; grant: CrowdProjection.gd, CrowdRenderer.gd drawing only, SidewalkGraph.gd, tests/test_bm6_2b_r.gd; helpers go to my own systems/roads/build_mode/bm6_2_r/)
Design: Tier A untouched. A drawing-only walking net (own AStar2D, built on a worker from a SidewalkGraph snapshot): sidewalk corners, crossings at the zebra, round street ends, paths tied to the curb; closed where a standing fence or a house lies across a path. Legs house -> door -> net avoid houses/fences. CrowdProjection follows waypoints; asks when the Tier A plan has settled; straight line as today when there is no net/route. Reroute when graph, building or fence revision changes, from where the walker stands.
Baseline tick: 2.0 ms (BM5.2 report), probe wave-5/BM5.2.evidence/probe/crowd.gd (BM_OLD = old renderer source).
- [x] WalkNet.gd, WalkRoutes.gd, SidewalkGraph.get_walk_lines(), CrowdProjection, CrowdRenderer (one line), tests/test_bm6_2b_r.gd green (also sim_tier_b, bm5_2_t, bm6_2_r)
- [x] windowed `people.gd live` and `people.gd cost`; pictures in BM6.2b.evidence; check + bm6_2b_r, sim_tier_b, bm5_2_t, bm6_2_r, architecture, mobility, bm5_1_r exit 0
- [x] three timing runs, report, .done. Finished.

## Repair round 1 (D3, D2, D4)
Asked BM7.1 for `PlatformSite.ways(blueprint, transform)` (floors with height, closed rails, doors, access foot/top/way, gaps); adapter only in PathDoors.gd.
Design: PathDoors.of(): a door behind a platform has `at` = foot of the steps, `normal` = way out, `walk` = foot..door places. WalkNet: rails are walls, start legs go door -> top -> foot. CrowdRenderer: height from the floors, asked every tick only on legs that touch a platform. LotGardens: walk from the foot, platforms and steps blocked for plants. PathPlan: ends cut at the foot/edge, refused through a deck.
- [ ] PathDoors [ ] WalkNet/WalkRoutes [ ] CrowdRenderer [ ] LotGardens [ ] PathPlan [ ] tests [ ] world.gd 5, 5 side, people.gd [ ] gates, report, .done
[x] PathDoors, WalkNet/WalkRoutes, CrowdRenderer, LotGardens, PathPlan+PathPorches.gd (new), 4 tests at the end of test_bm6_2b_r.gd. BM7.1 published PlatformWays.rows / PlatformSite.ways.
Left: show the tests fail without the fix, world.gd 5 / 5 side, people.gd live + cost (median of 3), gates, report, .done.

Repair round 1 finished; see the report. Nothing left.
