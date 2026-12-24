# RB1.2 • Surface pages

Focused import check passed for 71 keys (556 assertions). See assets/road_building/surface_table.gd for exact source, viewBox, four source ports, SHA-256, nominal x repeat in metres. Godot usage

```gdscript
const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")
var page := Recipes.resolve("straight")
var albedo: Texture2D = page.texture
```

resolve(key: String) returns a fresh Dictionary with key, texture, source, left/right/top/bottom strings, fixed_edge, repeat_m (0.0 means once), mask (alpha), transform (rotate only), color_space, view_box, sha256, fallback, components. Unknown keys resolve to asphalt with component choices. keys() lists known keys. Use source_color, linear mipmapped anisotropic filtering, clamp y, repeat x only for periodic pages. Keep each page in its own texture. No atlas UV adjustment. Alpha borders extruded. Zoom uses mip chain on same asset. No source directory lookups. Local use only pending licence clearance.

* UV x along, y across. one_way is the parking-free 44-unit variant. asphalt plain, blank white edges, straight white edges and double yellow, dashed yellow center with white edges, shared_path, shared_blank, shared_dashed, sidewalk, sidewalk_wide, bike, site_path. curbside opaque white edges, dividers at 56/220 and 166/220, override repeat to 2 bay lengths.
* Single add_left/right, end_left/right, add_second_left/right, end_second_left/right, conversion_left/right, add_two_way_right, end_two_way_right. Source alpha covers the actual taper. Draw on full source envelope or sample the covered y interval on a varying ribbon. No second taper.
* four_way and roundabout split from four_way_walk and roundabout_walk. For arbitrary unions clip asphalt, sidewalk and paint to geometry. crossing transparent transverse bars (x along traffic), driveway and driveway_one_way opaque variants. stop, paint_white, paint_yellow solid sampled paint. dash_white and dash_yellow have 4 cycles, 40% duty.
* aisle, hatch, stall_{90,45_left,45_right}_{standard,ev,accessible,accessible_ev}. Stalls open toward +v. Rotate only. Accessible includes hatch. 90 spans full UV. Angled pages shift 66 source units right (left variant) or left (right variant) from head to mouth. Footprint width 48 for standard/EV or 82 for accessible. Total page width 114 or 148. Clip accordingly. infill_{left,right}_{start,end}, mixed_90 and mixed_45_left/right for matching layouts only. site_corner, site_cross, site_end, site_t retain paving without lawn.

* Transparent arrow_straight, arrow_left, arrow_right, arrow_straight_left, arrow_straight_right, arrow_left_right, arrow_all, arrow_uturn and arrow_merge face +u. Merge points left. Rotate only. [Sample pages](RB1.2.evidence/pages.png) show green background through the alpha cuts.
* Remaining inventory entries retain Wave 0 categories. Nonmatching lot assemblies, ornamental alternates, unsupplied mirrored variants and geometry-specific full junctions are unsupported as direct keys. Use the actual footprint and separate SVG-derived components. Trees, vehicles and rail are outside this catalogue.
* Rebuild offline with Node and sharp on NODE_PATH (librsvg 2.63.2), using scratch APPDATA, then reimport. No renderer dependencies enter the game.

```bash
g="$(bash scripts/godot.sh)"
"$g" --headless --path . -s assets/road_building/offline/bake_surfaces.gd -- "$SVG_ROOT/Standalone"
"$g" --headless --path . --import
bash scripts/test.sh rb1_2_a
```
