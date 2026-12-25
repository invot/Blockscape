# RB9.2 R report - geometry at scale

- Fixture: 400-segment network: 20x20 nodes, 380 horizontal segments, 19 vertical links and 1 closing loop; includes bridges, parallel-parking profile segments and authored S curves.
- Measured LaneGraph rebuild over 5 runs on this machine: median 4.27 ms, p95 5.21 ms, 800 lane edges. Advisory target is 250 ms for a 400-segment district; this run is below it. Memory and draw-call profiling were NOT RUN.
- Every lane-graph edge resolves to a real RoadSegment. Curved segment split at 62% keeps total length and keeps upstream samples on the same curve. Five added edits fully undone restore the captured graph exactly.
- Test: `bash scripts/test.sh rb9_2_r` 20/0.
- Gaps: zero-overlap pavement overlay for Continue beside, opening/closing Merge edge counts, site parking clipping, phase jumps, z-fighting and curbs were not separately measured in this wave; prior wave tests remain in the full suite.
