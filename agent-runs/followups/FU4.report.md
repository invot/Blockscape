# FU4 — Lane V: mobility performance — report

Lane V. Wrote only `systems/mobility/**` and `tests/test_mobility.gd`, plus this report and the
done file. `docs/CONTRACT-REQUESTS.md` untouched, per the run's override.

## Item 1 — the whole rebuild under 16 ms — **FIXED**

### Measured on the acceptance path

`tests/test_mobility.gd` → `test_a_twelve_by_twelve_grid_with_twenty_trips_measures_the_rebuild`
(264 segments, 5,808 sidewalk points, 8,688 sidewalk edges, 528 lane edges, 20 routed trips),
headless 4.8-beta3, three parts timed separately and summed, five consecutive runs while five other
fix agents shared the CPU:

```
rebuild=13633  sidewalk=8512  lanes=2272  traffic=2849
rebuild=14577  sidewalk=9092  lanes=2308  traffic=3177
rebuild=14183  sidewalk=8796  lanes=2286  traffic=3101
rebuild=14170  sidewalk=9030  lanes=2324  traffic=2816
rebuild=14293  sidewalk=8838  lanes=2339  traffic=3116
```

**13.6–14.6 ms, every run under the 16 ms budget**, and the test's `PERF … > 16000 us` warning does
not fire. (Measured with one temporary `print` in the test, since removed.)

| Part | Wave-3 report | This machine, before | After (5 runs) |
|---|---|---|---|
| `SidewalkGraph.build()` | 20.8 ms | 28.5 ms (cold test run) / 21.9 warm | **8.5–9.1 ms** |
| `LaneGraph.build()` | 1.8 ms | 3.1 ms | **2.2–2.3 ms** |
| `TrafficSim.setup()`, 20 trips | 10.7 ms | 12.7 ms (of which `find_route` 11.2) | **2.8–3.2 ms** |
| **Whole rebuild** | **33.2 ms** | **44.4 ms** | **13.6–14.6 ms** |

An earlier revision of this fix measured 16.0–17.5 ms in three of eight runs under the same load; the
last pass (lazy key map, `append_array` of a whole curb line, inline heap swaps, dead field removal)
took the 1–2 ms that made the budget reliable. That revision did not claim the budget.

### Where the 20.8 ms actually went (measured, not assumed)

Temporary timers and three micro-probes (all deleted) showed the premise in the prompt was wrong:
`AStar3D.add_point` + `connect_points` for 5,808 points and 5,280 edges costs **1.6–2.1 ms**, not
20 ms. The cost was bookkeeping around it, per 12×12 district:

- **5.3 ms** — one formatted key `String` (`"seg|L|7"`) plus two dictionary writes per point;
- **4.7 ms** — `_prune()` iterating all 5,808 keys on every build;
- **2.5 ms** — the same curve distance sampled twice, once per curb;
- ~1.6 ms — `AStar3D` insertion; ~1.3 ms — junction joins; ~0.7 ms — the position map;
- ~0.7 ms — endpoint records as 1,056 `Dictionary` allocations.

### Changes, `systems/mobility/SidewalkGraph.gd`

- `:84` `build()` — one `sample_baked_with_rotation()` per cross-section shared by both curbs, and
  the segment's own `sample_transform()` replaced by the direct bake sample: same value, one engine
  call less per point. Positions and ids of a whole curb line go in with `append_array`, not one
  append per point.
- `:356` `_grow_group()` — node id stability lives in packed per-curb id arrays (`_ids_by_group`)
  instead of a string-keyed id table; the array is cut to the built sample count. A key is formatted
  only when asked for (`get_node_id_for_key()` `:207`, `get_key_for_node_id()` `:224`, whose id →
  slot map is built on the first such call, `:374`, not per point).
- `:475` `_prune()` — walks one entry per curb line (a few hundred) instead of one per point, and
  drops the samples a shortened segment no longer has.
- `:401` `_connect()` — the `are_points_connected()` guard is gone: every pair is offered exactly
  once (two consecutive samples, or two curb ends of one road node), so it was 8,700 engine calls per
  build for a duplicate that cannot occur.
- `:410` `_record_endpoint()` / `:443` `_join_endpoints()` — three parallel arrays per road node
  instead of a `Dictionary` per endpoint.
- `:271` `nearest_node_id()` — iterates packed position arrays.

### Changes, `systems/mobility/LaneGraph.gd`

The rebuild could not reach 16 ms with the 20.8 ms graph build alone: re-routing 20 trips cost
11–12.7 ms of the same rebuild, so the search is in scope.

- `:91` `build()` — fills packed index tables beside the dictionaries and precomputes each edge's
  reverse index and each node's junction flag.
- `:304` `find_route()` — searches those tables, so a relaxation is an int index and an array read
  instead of a rebound `StringName` and a dictionary probe; `:453` `EdgeHeap` is the B2 heap with an
  int payload and inlined swaps (the call per sift step was measurable).
- `:274` `reverse_key()` — reads the computed link instead of formatting `"<segment>|<−direction>"`
  for every neighbour of every A* pop.
- Dead fields from the first revision (`_edge_from_idx`, `_profile_ids`, `_node_ids`) deleted; the
  reverse link is built while the two directions of a segment are added back to back.

### Proof the routes did not change

- **Sidewalk graph.** The pre-FU4 `SidewalkGraph` was loaded from
  `git show HEAD:systems/mobility/SidewalkGraph.gd` as a second class and run beside the new one on
  nine fixtures: 12×12 and 6×6 street grids, a 12×12 boulevard grid, the 3-way junction, and the
  4-way and mid-span-split fixtures of every `RoadProfileLibrary.builtin_profiles()` entry. Per
  fixture: same point count, same edge count, the whole key → position map bit-identical, and the
  route keys of every ordered segment pair identical. Result `EQUIV checks=1312 diffs=0`. The final
  code was then re-dumped against the byte-for-byte pre-change route dump of the three grids
  (1,181 route lines): `diff` reported one hunk, a 65-line deletion of the old run's own crash
  message, and **no changed or added line**.
- **Lane graph.** The pre-FU4 key-based search and its heap were re-implemented verbatim against the
  public API and compared with `find_route()` on 1,190 origin/destination pairs, plus `reverse_key()`
  against the old formatted formula: `ROUTES compared=1190 mismatches=0`.

Both probes were temporary and are deleted; their guarantees now sit in the tests below.

## Item 2 — the 60-segment budget test — **FIXED**

`tests/test_mobility.gd:626` `test_a_connected_sixty_segment_grid_rebuilds_inside_the_frame_budget`
keeps its name and now asserts. Constants at `:613` and `:619`:

- `FRAME_BUDGET_USEC = 16_000` — the wave's ceiling for one whole rebuild;
- `CI_MARGIN = 2` — the assertion is `elapsed <= 32 ms`, documented in the test as the margin a
  shared CI machine needs; the bare budget still `push_warning`s, so a run that misses the frame but
  passes the gate is visible in the log;
- the timing is the median of three runs after one warm-up pass, because the first pass of a fresh
  network also bakes each segment's `Curve3D` (4.1 ms for 264 segments, road lane's job at author
  time), which is load-time work, not a rebuild a frame pays.

Measured: `all=[2406, 2419, 2576]`, median **2.4 ms** — 6.6× under the budget, 13× under the
assertion. The fixture is too small to catch a return of the old per-point cost on its own (the old
build of a 60-segment grid was ~8 ms), so the district test and the new guards below carry that.

New guards: `:782` / `:785` pin the district's 5,808 points and 8,688 edges (a duplicate A* edge —
what the removed `_connect()` guard used to filter — raises the edge count), `:670` proves a rebuild
keeps ids, edges and routes, `:709` every reverse key still equals the formatted key, `:726` a lane
route survives a rebuild, and `:688`–`:700` cover segment growth and shortening.

## Gates (real output, this checkout, final run)

```
$ bash scripts/check.sh
check: 241 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK_EXIT=0

$ bash scripts/test.sh
tests: 27732 assertions, 0 failures
test.sh: OK
TEST_EXIT=0
```

`bash scripts/test.sh mobility`: `326 assertions, 0 failures`, exit 0 (was 190; 136 new assertions),
green in eight consecutive runs.

## Proposed CRs

None. No frozen signature changed: `MobilityService`'s contract §5c methods are untouched, and
`SidewalkGraph`/`LaneGraph` keep every public name and signature. `reverse_key()` now returns `&""`
for an edge whose reverse was never built, which is what its doc always promised.

## Known gaps

1. **Windowed check NOT RUN.** No windowed session: the overlay pixels and the colour ramp are
   covered headlessly, which is not the same as seeing them (unchanged from P3.3; this fix touches
   no pixels).
2. **Timing is wall clock on a shared CPU.** Contract §08 §7 says such a budget is advisory; item 2
   of this prompt overrides that for the 60-segment test, and the district test is still advisory
   (warn, never fail). The district number is 13.6–14.6 ms with five other agents running; it was
   16.0–17.5 ms before the last pass, so the margin is real but not large.
3. **`LaneGraph` now keeps the dictionary edge graph beside the packed search tables.** The search
   needs the packed form and the public API needs the dictionaries; both writers (`build()` and
   `_index_edge()`) must stay in step. The route, reverse-key and volume tests catch a drift, but a
   future field added to one side will not fail to compile.
4. **`TrafficSim.setup()` re-routes every trip on a rebuild.** Correct (the graph may have changed
   anything) but O(trips × search); 20 trips now cost 2.4 ms, so a district with 500 trips would need
   incremental re-routing. Out of scope for FU4.
5. **The lane search has no permanent reference router.** Its routes are proven identical against
   the pre-FU4 search on 1,190 pairs, but the suite locks reverse-key agreement and route stability,
   not every route.

## Files

- Written: `systems/mobility/SidewalkGraph.gd`, `systems/mobility/LaneGraph.gd`,
  `tests/test_mobility.gd`, this report, the done file.
- Read only: `systems/mobility/TrafficSim.gd`, `MobilityRoot.gd`, `MobilityService.gd`,
  `TrafficOverlayProvider.gd`, `data/RoadSegment.gd`, `skills/08`, `skills/01`, `skills/10`.
- Temporary probes (`_perf_probe*.gd`, `_route_dump.gd`, `_route_diff.gd`, `_old_vs_new.gd`,
  `_old_sidewalk.gd`, `_dump_check.gd`) created for the measurements above and deleted.
