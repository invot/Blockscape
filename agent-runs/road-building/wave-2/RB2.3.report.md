## RB2.3 — Terrain: landform, water and grade · PASS

- Base b249050b8ef66f0b028868e2f2f8ef4e196c7d1f, confirmed Wave 1 end. Maximum effort throughout, no exceptions. Two local Bionic prompts returned empty content. Multi-file rendering and picking integration under CR-200.
- Created `systems/terrain/RoadPlanMap.gd`, `systems/terrain/shaders/road_plan.gdshader`, `tests/test_rb2_3_t.gd` and UID sidecars, `wave-2/{RB2.3.interface.md,this report,RB2.3.done}`.
- Edited `systems/terrain/{TerrainCanvas,TerrainRoot,TerrainService}.gd`. No frozen signature changed. Contract CR-200 approved `TerrainService.road_plan_sample(point)`; additive contract v13.
- Final integration verified the combined gate: `bash scripts/check.sh` 711 scripts exit 0; `bash scripts/test.sh rb2_3_t` exit 0 with 44 assertions; `bash scripts/test.sh terrain_math` exit 0 with 190 assertions; architecture and contract exit 0. Windowed RB2 board exit 0 with `RB2 window failures []` after the terrain map was used through grade, inspect and return.

### What was built

- `RoadPlanMap` is a depth-tested map material on the existing terrain triangles (no second mesh or screen overlay): muted height bands, zoom-dependent minor/major contours, the actual waterline, independent grade shading, world-space major contour labels from real terrain crossings, and cover/water suppression only while overhead with restoration of each layer's previous state. It listens to `ToolService.road_plan_changed` and re-attaches its material after terrain mesh rebuilds.
- `TerrainCanvas.plan_sample()` returns cached `height_m`, steepest `grade_percent` on the drawn triangle, `water_level_m`, `label`, `revision`, `cover_revision` and `relief_revision`, isolated from caller mutation and invalidated by height, cover and relief edits. `TerrainService.road_plan_sample(point)` forwards it and returns `{}` outside the district or without a canvas. Plan ground rays in `raycast_ground()` use the drawn surface while overhead.

### Tests

`tests/test_rb2_3_t.gd` (44 assertions): level plane (0 grade, no isolines); ramp/shoreline crossings at expected x/height, 10% even at the map edge, major labels at actual height, zoom-dependent contour interval; saddle diagonal heights and face gradients on the drawn triangle; plan ray matches visible triangle; cover paint changes `cover_revision` only and preserves height revision/label; cache isolation; terrain edit invalidates height but not paint; outside and missing canvas return `{}`; material round trip (same mesh carries contours, plants hidden, grade toggle independent, inspect restores original surface and previously hidden water stays hidden, rebuilt terrain is re-covered by the map).

### Limitations

- Contour labels are sparse (≤14, require a visible major line). Visual confirmation of contour visibility, grade overlay, cover return and bridge deck depth rests on the combined RB2 board captures (`RB2.1.evidence/{plan,grade,inspect,exit}.png`); lane T did not run a separate terrain screenshot.
