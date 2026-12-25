# RB4.2 R report — Model tapers, exits and rejoining

Revision: Wave 4 `codex/road-building`. Status: PASS for the pure model and checked acceptance; geometry-render and asset gaps listed.

Files: `data/RoadProfile.gd` (`one_way` additive field, sanitise/signature/dict round-trip), `data/RoadSegment.gd` (`lane_edits` additive rows), `systems/roads/RoadLaneEdit.gd`, `systems/roads/LaneEditCommand.gd`, `systems/roads/RoadNetwork.gd` (save/load only when non-empty; split remap), `tests/test_rb4_2_r.gd`.

Commands: `check.sh` exit 0; `rb4_2_r` 238 assertions 0 failures exit 0; `road_math` 1043/0; `save` 170/0; architecture 1107/0; contract 718/0.

Covered: legacy two-way defaults and save rows unchanged; forward-only and backward-only profiles round-trip; 120 m fixture entry 20..37 (taper 17), full to end fill; cost is positive exact integer cents; branch at 62 m keeps the approach parallel at offset 3.4 m, split point is the exact offset point, split tangent matches host, first outgoing sample equals split point with tangent continuity; changing destination end (96 to 84) pins every earlier approach sample; Merge narrows only the added strip from 3.4 to 0 after a parallel run and returns one target successor; both sides sit at ±3.4 m with centres half the sum of widths apart (zero interior overlap); insufficient room (branch 62 to end 75) rejects with `Needs 9 m more before the road end to merge.` while keeping split 62, side and mode; curved-host offset and tangent follow the curve; apply/split/reload preserve and remap intervals.

NOT RUN / gaps: side-specific SVG transition/end pieces and shared-throat paint are not baked into the 3D mesh; parking conversion, unequal-width profiles, grade-separated crossings and physical coverage verification are not implemented; tight-bend rejection and mirror fixtures not fully covered beyond the curved-host test; appearance is unverified in 3D.
