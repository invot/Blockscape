# RB4.4 I report — Make outside grips easy to hit

Revision: Wave 4 `codex/road-building`. Status: PASS for the pure input/handle model; live controller wiring is NOT DONE.

Files: `systems/interaction/RoadLaneInput.gd`, `tests/test_rb4_4_i.gd`.

Commands: `rb4_4_i` 73 assertions 0 failures exit 0; `interaction` 334/0; architecture 1107/0; contract 718/0.

Covered: both sides at both nodes and a hollow mid-road station (6 handles); unique stable IDs sorted; screen positions from the projection; 32 logical px hit slop (31.8 hits, 32.2 misses), opposite-side lock, equal-distance ties choose the smaller stable ID, unavailable handles excluded; signed displacement relative to the curved host normal (right/left signs, travel direction neutral); hysteresis 24 px out / 12 px back and explicit click-only mode locks; separate arrival choice Continue beside/Merge into lane; flip side keeps lock; zoom re-projection keeps handle/side/capture; focus loss and cancel clear capture; release keeps mode.

NOT RUN / gaps: not wired into `InteractionController` pointer dispatch, so real mouse drag/click, OS focus loss, live zoom and pointer capture in the running game are NOT RUN. The module is tested directly.
