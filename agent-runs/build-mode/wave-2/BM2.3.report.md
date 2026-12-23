## BM2.3 - Ten architectural material families: report

Revision: `86f7980` plus the uncommitted Wave 2 tree.

- Files created: `assets/build-mode/styles/` (`style_manifest.gd`, `roof_finish.gdshader`, 14 albedo/normal/mask sets, 3 masks for the reused brick, siding and panel maps, 62 materials, 10 previews of 192 px, about 1.6 MB), `assets/build_mode/bm2_3_a/` (`generate_styles.gd`, `render_styles.gd`), `tests/test_bm2_3_a.gd`, `BM2.3.interface.md`, `BM2.3.evidence/`.
- Files edited: `assets/CREDITS.md` (two rows). Nothing downloaded; all original, CC0.
- Interface: see `BM2.3.interface.md`. `preload("res://assets/build-mode/styles/style_manifest.gd")`, then `Styles.material(id) -> Material` with `Styles.material_fallback(id)`. BM2.2 (`BuildingMaterials.surface`) and BM2.4 (`style_panel.gd`) preload it.
- Reuse: the Building Creator brick, lap siding and panel maps.

### Commands (Git Bash, private APPDATA)
| Command | Exit |
|---|---|
| `scripts/check.sh` (last run, 620 scripts) | 0 |
| `scripts/test.sh bm2_3_a` (1050 assertions) | 0 |
| `scripts/test.sh architecture` (983) | 0 |
| `scripts/test.sh assets_credits` (27) | 0 |
| `scripts/test.sh bm2_1_c` (225) | 0 |
| `scripts/test.sh` (full, second of two) | 1 |

The last full run (68609 assertions, 9 failures) was taken while siblings were mid-edit: 6 architecture (BM2.2 private access), 1 credits (BM2.4 padlock SVG, since removed), 2 `bm2_1_c`. All three files pass on rerun. No third full run was made (rule 17), so **a green full suite on the combined tree has not been observed**; it is BM2.1's final gate.

While iterating, `check.sh` also failed for some minutes on BM2.2's files in flight.

### Visual check
Scripted windowed render with the Block Builder's sun, ambient and tonemap (`render_styles.gd`), own window closed by the script.
- `house_near`, `house_shade`, `roof_hip`, `house_far`: the ten families read apart by wall, roof and texture, sunlit and shaded; roof courses stay level on gable and hip faces; no visible seams.
- `cube_shade`: all ten differ. Cottage and civic are the closest in full shade (warm grain against cool blocks).
- These are renders of my own test models, not of `BlockMeshBuilder` buildings.
- NOT RUN: the in-game windowed check (draw, customise, resize, save, reload). RUN-RULES 8 gives it to the integrator.

### Contract requests
None.

### Open risks
- The reused brick, siding and panel maps import without mipmaps (their `.import` files are outside this task), so they may shimmer when far away. My 14 sets have mipmaps and VRAM compression.
- Pitched-roof materials are `ShaderMaterial`; code that casts a style material to `StandardMaterial3D` will get null.
- Flat trim, frame and accent materials have no texture or mask.

## Gate finding: shimmer in the reused maps (BM2.1 "Final gate", item 5)

This closes the first open risk above.
- Fixed: `mipmaps/generate=true` in the nine granted `.import` files (brick, siding, panel: albedo, normal, roughness), then reimported. Compression is unchanged. The samplers already use mipmaps (`texture_filter` in my materials, `BuildingMaterials` and the `finish_*.tres` default; the roof shader).
- Close range: `mipmaps_close.png` (each pair without, then with mipmaps) covers my brick, lap and panel materials, two `BuildingMaterials` ids and the `finish_*` materials, head on; a glancing view was looked at too. Nothing looks worse. I did not repeat the gate's flicker measurement.
- Other maps of the ten families: all have mipmaps. Outside my families and grant, the six road maps in `assets/generated/roads/*.png.import` also say `mipmaps/generate=false`; not measured.
- Test: `test_every_tiling_map_is_drawn_with_mipmaps`.
- Exit codes: check 0, `bm2_3_a` 0 (1123), `architecture` 0 (983), `assets_credits` 0 (27). No full suite.
