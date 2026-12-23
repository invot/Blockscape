Interface (2nd version), handoff, PathSurfaces, focused tests and CR-099 done. Final gate not started.
On resume: extend tests/test_bm5_5_c.gd to the real provider (path ids, surfaces, private paths, walking height, set_paths), RoadRoot with a segment without profile, move CR-095/096/099 to Resolved, contract v12 (keys path_surfaces), window check, WAVE-HANDOFF "For Wave 6", report, .done.
10:05 Final gate started: full suite running, reading probes. Order: suite, abuse probe (own, wave-5/BM5.5.evidence/probe), saves, partial-vs-full, looks, 150 %, speed, contract v12, handoff, .done
- final gate: check.sh 0; full suite 1 running (full1.log); wrote BM5.5.evidence/probe/mix.gd (random mix, history and partial against full)
- DEFECT 1 (BM5.1, PathRibbons._update): replace a boardwalk crossed by a brick path with a weaker surface: the brick path keeps a hump of 0.3 m (rows of stronger paths are worked out against the old row, never again). Repro: mix.gd 3 46.
- full suite 1: only failures are 12 in test_vehicle_models, because someone made cars 10 % larger at 10:09 (VehicleModels, RoadTraffic, test) while it ran; filters vehicle_models, road_scale, traffic green afterwards. All 124 lines of the user's road patch are still in the tree.
- DEFECT 2 (BM5.1, PathPlan/_cut): a path started on the near sidewalk that crosses the street is shown as valid with a price and refused on release ("The road changed..."): 15 of 20 tries. Repro: meet.gd, _crossing_streets.
- DEFECT 3 (BM5.1, PathRibbons): after a house that stood on a garden path moves away, the path keeps the hole until a reload. Repro: meet.gd, _houses.
- Probes: mix.gd <seed> <steps> (random history; SAFE=1 leaves replace out: 350 steps, 0 faults), seven.gd (all surfaces by mouse), meet.gd (paths against everything). tests/test_bm5_5_c.gd extended, 997/0.
- DEFECT 2 confirmed by mouse: 12 of 18 strokes from a sidewalk across the street shown valid, refused on release (meet2.gd mouse).
- DEFECT 4 (BM5.1, PathRules.place): a straight two-point path runs through water (only its points are asked). meet2.gd water.
- DEFECT 5 (planner, older): a community drawn over paths joins its streets to the paths' nodes; layout and sidewalks are wrecked; old footpaths do the same. meet2.gd bare concrete | bare walkway | community.
- DEFECT 6 (BM5.1): where a surfaced path cuts a street on a slope the two street pieces differ by 9 to 14 mm: a green slit across the asphalt. meet2.gd slanted | steps.
- LOW: paving over a cliff dug by River/Lake tears (meet.gd, land.jpg).
- Saves OK: with paths (new process, twice, saved again), 16 kinds of damage, pre-wave save, copies of the player's 16 saves (keep.gd, oldsave.gd). UI OK: 96/96 at 100 and 150, all seven reachable (reach.gd 21/21). seven.gd alone: only defect 1. Wave 4 tree for comparisons: <scratch>/bm5-5/w4 (imported).
- Left: minimap picture against w4, looks/private path photos, speed, contract v12, handoff, second full suite, done file.
- Contract v12 written, CR-095/096/099 resolved. Speed run in background: <scratch>/bm5-5/speed.txt (ends with ALLDONE).
- Speed and load measured (faster than or equal to Wave 4). WAVE-HANDOFF.md written (FAIL, 5 faults for BM5.1). Left: check.sh (check2.log), full suite 2 (full2.log), report, BM5.5.done.
- Second full suite exit 0 (82643 assertions). Gate finished: FAIL, 5 faults for BM5.1 (WAVE-HANDOFF.md).
- Resumed for gate round 2 (after BM5.1 repair round 1).
- Round 2: wet 1800 strokes ok, cuts ok, lump = old + milder, walk looked at. Running <scratch>/bm5-5/r2/all.sh -> all.txt. Open: again.gd across 901 exited 1 early (engine error in StreetCircuit), investigate.
- Round 2: all probes 0 faults so far; mix 9101/9106 'lots' differences were the probe's (move without from_parcel_id), fixed, rerunning in r2/all3.txt. Then only report, handoff, .done.
- FINISHED, round 2: PASS. All pictures judged, report, handoff and .done written. Only the manager's full suite is left.
