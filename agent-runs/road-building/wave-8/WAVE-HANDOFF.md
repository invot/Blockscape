# Wave 8 handoff to Wave 9

- Wave 8 end commit and tag: road-building-wave-8-end (see git rev-parse). Start tag road-building-wave-8-start at 6a6b594c064bac70559e17865bd15ed45f186f84.
- Gate: 756 scripts 0 parse; focused rb8 10/0, 64/0, 46/0, scenarios 314/0, ux33 93/0, playability 132/0, save 170/0; architecture 1117/0; contract 730/0; full 94,963/0; RB8 windowed board exit 0.
- Wave 9 entry: tests/test_rb9_1_c.gd, test_rb9_2_r.gd, test_rb9_3_v.gd, test_rb9_4_i.gd, test_rb9_5_h.gd and tests/acceptance/road_building/rb9/board.gd exist and pass focused runs; board exit 0 with RB9.1.evidence.
- Known gaps: 3D car meshes, per-lane car-following, worker-thread trials (out of scope); live mid-play save windowed; some anti-cheat traces not separate; title-screen/real pointer click-through not run.
