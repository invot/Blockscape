# RB4.3 V report — Route one-way branches and merges

Revision: Wave 4 `codex/road-building`. Status: PASS for graph reachability/capacity; traffic-simulation and walking integration gaps listed.

Files: `systems/mobility/LaneGraph.gd`, `tests/test_rb4_3_v.gd`.

Commands: `rb4_3_v` 41 assertions 0 failures exit 0; `interaction` 334/0; architecture 1107/0; contract 718/0.

Covered: forward-only profile has only the forward edge; wrong-way `find_route` is empty; legacy two-way keeps both edges; Continue beside yields two distinct lane IDs and a route from branch to continue lane with full capacities; Merge creates exactly one successor link to the receiving lane; short pocket reduces only the merge lane capacity and has one usable movement while host/through lanes keep full capacity; U-turn rule at a three-way and dead end is unchanged before/after lane rows; ordinary two-way routes both ways.

NOT RUN / gaps: `TrafficSim` does not yet consume lane links or pocket capacity; SidewalkGraph contiguity around the new curb was not asserted in this lane; explicit shared-throat movement restrictions beyond lane links not modeled.
