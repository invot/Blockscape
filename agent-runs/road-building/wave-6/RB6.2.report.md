# RB6.2 R — Rebuild the junction without redrawing arms

- Arms expose stable segment IDs, bearings, widths, sidewalks and lane IDs; movements join arm IDs; crossings join perpendicular arm pairs. T has 6 movements and 2 crossings; four-way has 12 and 4. Moving an arm endpoint updates its bearing and keeps manual movement keys. Ring conversion keeps the same arms/turns, costs more, clears phases and clamps radius to 18 m.
- Checks: `tests/test_rb6_2_r.gd` 31/0. NOT RUN: automatic road mesh redraw for ring island (visual builder).
