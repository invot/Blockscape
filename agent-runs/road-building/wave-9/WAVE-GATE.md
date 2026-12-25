# Wave 9 gate (release)

- Start tag road-building-wave-9-start at 3a3d3e906b0fea7acc20e0d79ec5c401f1ba316f (Wave 8 end).
- Implementation commit: 36505ba (release regression tests and combined acceptance board).
- Parse: 762 scripts, 0 parse failures.
- Focused: rb9_1_c 78/0; rb9_2_r 20/0; rb9_3_v 27/0; rb9_4_i 26/0; rb9_5_h 32/0. Regression: rb8_1_c 10/0; rb8_2_cs 64/0; rb8_3_v 46/0; scenarios 314/0; ux33 93/0; playability_fixes 132/0; save 170/0.
- Architecture 1117/0. Contract 733/0 after CR-207.
- Full suite: 95,149 assertions, 0 failures, exit 0 (`build/w9-full.log`, `build/w9-full.exit`) at commit 36505ba code plus this report-only commit.
- Windowed board: exit 0, RB9 window failures [], 4 captures and windowed.txt in RB9.1.evidence.
- Known gaps: 3D car meshes, per-lane car-following and worker-thread trial runs are out of scope by Jared's instruction. Live mid-play save/load in the full world, clean export, real title-screen pointer click-through, full surface overlay review, per-display input replay, larger text/reduced motion and real user testing were NOT RUN.
