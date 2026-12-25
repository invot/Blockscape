# RB7.2 V — Measure queues and spillback

- Deterministic summaries report mean speed, total delay, worst queue, spillback, sorted queue rows and named cause (demand, capacity, junction preset). Same inputs give the same summary; higher demand scores higher. Authored junction records change measured delay (ring cuts it, short signal green share raises it).
- Checks: `tests/test_rb7_2_v.gd` 15/0. NOT RUN: per-lane microscopic queues and individual vehicle following.
