# RB5.4 B — Entrances and site parking

- Entrances inside the lane interval on the chosen side block with the station in the reason and in `affected_sites`; entrances outside the interval or on the other side do not block.
- Shortening before an entrance frees the lane while keeping the remaining parking bay count honest; blocked plans commit nothing.
- Checks: `tests/test_rb5_4_b.gd` 12/0. GAP: entrance data is supplied through plan params; automatic driveway discovery from building entrances is NOT RUN.
