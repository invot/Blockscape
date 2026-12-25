# RB1.3 • contact and edge interface

Verified a4fca002 equals Wave 0 end. Coordinates in metres, right of +X is +Z.
The existing path_surfaces service surface_height_at(Vector2(x,z)) returns road, sidewalk and bridge tops, NAN outside. Existing get_ribbons(area) supplies path rows. R uses only raw TerrainService.get_height_at and canvas.get_grade_at as grade inputs. Do not use drawn/surface grade for inputs to roads. T must exclude bridge footprints using RoadService.get_segments() is_bridge. Ordinary roads use a legacy 0.06 m lift plus 0.03 m drape clearance. For raw flat grade zero, expect asphalt 0.09 m, ordinary sidewalk 0.24 m, crossings 0.09 m. Curb cuts filled by the driveway apron retain its own height. Shoulder support should reach within 0.02 m below asphalt at the outer road boundary. Never add sidewalk rise to bed grade. No new public dependency. R keeps road edge closure shallow.

Inspect live MeshInstance3D surface overrides for asphalt, sidewalk and junction using recipe_key metadata. RoadMeshBuilder UV2.x spans total width, UV2.y is uv_origin_m + station metres. Test actual top faces with upward normals and compare to TerrainService.get_surface_height_at.
