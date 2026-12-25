# RB9.2 R report - geometry at scale

- Fixture: 400-segment network: 20x20 nodes, 380 horizontal segments, 19 vertical links and 1 closing loop; includes bridges, parallel-parking profile segments and authored S curves.
- Measured LaneGraph rebuild over 5 runs on this machine: median 4.27 ms, p95 5.21 ms, 800 lane edges. Advisory target is 250 ms for a 400-segment district; this run is below it. Memory and draw-call profiling were NOT RUN at this gate; they were run in the release closure on main (below).
- Every lane-graph edge resolves to a real RoadSegment. Curved segment split at 62% keeps total length and keeps upstream samples on the same curve. Five added edits fully undone restore the captured graph exactly.
- Test: `bash scripts/test.sh rb9_2_r` 20/0.
- Gaps: zero-overlap pavement overlay for Continue beside, opening/closing Merge edge counts, site parking clipping, phase jumps, z-fighting and curbs were not separately measured in this wave; prior wave tests remain in the full suite.

## Release closure on main

- 400-segment profile (`release/evidence/profile/profile_profile_roads.log`, clean HEAD `5ce406a`): 3202 draw calls, 1,627,879 primitives, 4830 objects, 485.4 MB video memory (373.8 MB texture, 59.7 MB buffer), 339.2 MB static memory, peak 339.4 MB; overview frame p50 2.81 ms, p95 4.33 ms, max 5.78 ms (GPU p50 2.69 ms); LaneGraph rebuild median 4.76 ms, p95 5.56 ms, 802 edges; TrafficSim step median 1.727 ms, p95 1.937 ms over 60 steps. One advisory warning: mobility rebuild 19,260 us > 16,000 us budget at 401 segments.
- 24-house town profile (`profile_profile_town.log`): traffic local 42, through 371, parked 58; 1578 draw calls, 2,300,301 primitives, 484.9 MB video memory, 329.3 MB static memory; frame p50 3.69 ms at 1x and 3.82 ms at 3x (GPU p50 3.34 ms and 3.25 ms). Empty sandbox baseline: 536 draw calls, 429,823 primitives, 459.6 MB video memory, 282.9 MB static memory, peak 307.8 MB.
- Still open: full surface overlay review; the advisory mobility rebuild budget warning at 401 segments; one clean-tree profile run stopped early (exit 0, cut log) and passed on rerun.
