# BM5.3 report: path materials and scatter

Revision: a0b3866 plus the wave's uncommitted files. Nothing committed. Nothing downloaded.

## Delivered
- `assets/build-mode/paths/`: `path_finishes.gd` (looks only; ids, offsets and cross profile read from `PathSurfaces`), `path_kit.gd` (slabs, soldier course and kerb row, cut flags, stepping stones, boards with stringers and posts, pebbles), `path_surface.gdshader` (ragged grain edge, joints), 11 maps, 9 materials.
- `assets/build_mode/bm5_3_a/`: `generate_paths.gd`, `render_paths.gd`, `measure_shimmer.gd`.
- `tests/test_bm5_3_a.gd`; two rows in `assets/CREDITS.md`.
- Six `assets/generated/roads/*.png.import`: mipmaps on.
- Interface with examples and map tiles: `BM5.3.interface.md`.

## Shimmer (mean change per pixel per 2 cm of camera travel, of 255; 1280 x 720, no MSAA)
| View | Before | After |
|---|---:|---:|
| eye level | 1.797 | 0.979 |
| district | 0.192 | 0.010 |

The road shader's second, blurred asphalt sample (`bias 2.0`) had no mipmaps to read before; it does now.

## Gates
| Command | Exit | Result |
|---|---:|---|
| `scripts/check.sh` | 0 | |
| `scripts/test.sh bm5_3_a` | 0 | 1066 assertions, 0 failures, no SCRIPT ERROR |
| `scripts/test.sh architecture` | 1 | 4 failures, none in my files (below) |
| `scripts/test.sh` | 1 | 79808 assertions, 5 failures: the 4 above and `test_hud_binding` "flyout content preloads nothing" (`ui/flyout/flyout_content.gd`, H) |

Architecture failures, "private member" rule, for their owners: `bm5_1_r/StreetHeights.gd` (StreetZones, R), `bm5_2_t/PathRelief.gd` (ProtectionMap, T), `bm5_2_t/ReliefMesh.gd` (TerrainMeshBuilder, T), `ui/minimap/mini_map_snapshot.gd` (H).

## Observed in windows (scripted, throwaway APPDATA)
- Standalone lawn, flat and 12 % slope, straight and bend, direct and low sun: `standalone_eye.jpg`, `standalone_grazing.jpg`.
- Real district beside its lawns, streets and today's footpath: `builder.jpg`, `eye_loose.jpg`, `district_finishes.jpg`. Dirt and gravel there are drawn by T's ground with my maps, fed by a fixture ribbon service (`probe/real.gd`); R's service was not registered yet.
- Seen: gravel thins into the grass with single stones outside, no border and no rectangle; dirt has a ragged grass-tinted edge; stepping stones have grass between; paving shows its side. No z-fighting or floating in these pictures.

## NOT RUN (BM5.5's final gate)
- Drawing with R's tool, crossing, widening, replacing, erasing, undo and reload in the window. Cutting at a crossing and staying put after a split are tested headless only.
- Stair connections; `level_y` and `tuck_*` in a window; bumpy painted ground in the real district.
- Frame time with many paths.

## Edges drawn
Listed in the interface, section 4. `dirt` `clean` only drops my pebbles: keep it only if T draws a clean ground edge.

## Open risks
- A bend tighter than the path's half width folds the inner side of a slab or board run.
- Building is GDScript: up to 350 ms per 100 m (brick). R should cache by row `revision`.
- With one constant seed, flags, stepping stones and pebbles stay put through splits; boards, kerb rows and posts follow each piece's own length.

## Contract requests
None.
