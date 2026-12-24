## BM8.3 — Assets: climbing species and lattice materials

Revision: `304048b` plus the uncommitted Wave 8 tree. Nothing downloaded; all geometry is built in code.

- Files created: `assets/build-mode/climbers/` (`climber_library.gd`, `climber_shapes.gd`, `climber.gdshader`, `lattice_finishes.gd`, `textures/lattice_grain*.png`, sidecars), `assets/build_mode/bm8_3_a/` (`render_climbers.gd`, `generate_lattice.gd`), `tests/test_bm8_3_a.gd`
- Files edited: `assets/CREDITS.md`; clover and lupine (rule 21): `assets/build_mode/bm4_2_a/generate_vegetation.gd`, `pack_plants.gd`, `assets/build-mode/vegetation/meshes/` (`clover_a_lod0`, `clover_b_lod0`, `lupine_a_lod0`)
- Interface and examples: `BM8.3.interface.md` (species, parts, frames, triangles, lattice keys)

### Result
- Six species (ivy, clematis, climbing rose, wisteria, honeysuckle, grapevine): stem, leaf cluster (3 stages), flower cluster (bud/open), hanging section; 2 levels of detail; bloom colours, four seasons, anchored wind weights, growth metadata.
- Ten lattice finishes (3 timber, 4 paint, 3 metal); grain maps are VRAM compressed with mipmaps.
- Clover near: 76 -> 60 triangles (meets BM4.1's 60). Lupine near: 842 -> 482 (wished 200 NOT met: thinner meshes broke the stems or bloated the heads). BM4.2's defaults and budgets unchanged.

### Commands and exit codes
- `scripts/check.sh`: 0 (an earlier run exited 1 on siblings' half-written `FenceField.gd` and `ClimberGrowth.gd`; passed on rerun)
- `scripts/test.sh bm8_3_a`: 0, 1411 assertions
- `scripts/test.sh bm4_2_a`: 0, 1218 assertions
- `scripts/test.sh architecture`: 0, 1172 assertions
- `scripts/test.sh assets_credits`: 0, 27 assertions
- `scripts/test.sh` (full): **1**, 207 failures in `test_bm4_1_t`, `test_landscape`, `test_playability_fixes`, `test_terrain_math`, all from `TerrainTool.gd` while BM8.2 was editing it. Rerun of those four later: three exit 0; `test_bm4_1_t` exit 1 with 1 failure (BM8.2's). No failure in a BM8.3 file
- `scripts/test.sh bm8_3_a` after the shader fix: 0, 1411 assertions
- `"$(bash scripts/godot.sh)" --path . -- --dev`: NOT RUN (see below)

### Visual check (windowed, scripted viewer, `BM8.3.evidence/`)
Every species on a lattice and on brick, sparse and mature, close, autumn and far level. Observed: six distinct silhouettes, leaves face outward, stems chain without gaps, far level keeps outline and colour. The viewer places pieces itself on flat panels; it is not the game's growth.

NOT RUN: the in-game combined check (vine on a porch trellis, ivy on a wall, extend, move window, prune, resize, undo, reload) — it needs BM8.1/8.2/8.4/8.5 integrated and belongs to the BM8.5 gate. Wind motion in the running game and frame cost with many plants were not observed or measured.

### White glow in the district (found by BM8.2, fixed)
My viewer (no glow) did not show it. `climber.gdshader` now clamps the interpolated vertex colour before `pow()` (and the bloom shade). District probe (`BM8.3.evidence/probe/glow.gd`, real window): white sample pixels near 18 / 21 with climbers, 17 / 21 with them hidden; middle 0 / 4 and 0 / 4. What is left is the white picket fence. No other `pow`, `sqrt`, `normalize` or division on uncontrolled values in my shader; lattice finishes use `StandardMaterial3D`.

### Contract requests
None.

### Open risks / for others
- B: `cl_` keys need `BuildingMaterials` dispatch or `Lattice.materials_for()`, as `bx_` keys do.
- T: draw `hang` upright; skip parts where `Climbers.shows()` is false. At level 0 a leaf cluster is up to 169 triangles, so keep the 25 m switch.
- Nothing calls the season yet; `material()` takes it and defaults to summer.
- Rose flower at level 1 is 69 triangles (first publication said 48; interface updated).
