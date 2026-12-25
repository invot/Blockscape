# Road, path and contact inventory at cae99c19

Source names below are under systems/roads unless a different owner is named. The [proposed records](../RB0.3.interface.md) have no runtime effect.

## From input to the graph

| Producer | What reaches the district |
| --- | --- |
| data/RoadProfile and RoadProfileLibrary | Lane counts and widths, parking, median, bike and sidewalk bands determine total width, lateral paint offsets and integer cost. Street direction counts clamp to at least one each way. A forward count of two alone still leaves a reverse lane. |
| data/RoadSegment | Oriented node IDs, profile, control points, bridge and path data. Sample by distance along the segment. Right is tangent crossed with up, so travel toward +X puts right at +Z. |
| RoadTool and RoadPreview | Snap and validate placement, show draft lines and frame using profile width. The ghost has its own geometry. RoadNetwork.plan_placement checks the join and returns the quote. Ordinary joins admit 45 degrees and reject the shallower (30,29) test vector against east. A 19 m profile exceeds the 16.8 m build limit. |
| RoadCommand, SplitSegmentCommand and RemoveRoadCommand | RoadCommand checks clearance and affordability, captures curb state and surrounds apply_plan with snapshots for undo and replay. RoadNetwork owns graph mutation, split station carry and persistence. Splitting and removal can change neighboring junctions as well as the selected strip. |
| Community GridPattern → StreetGraph → RoadBatchPlanner | profile_table gives half widths of 7.8 m for street and 2.8 m for alley. Planning preserves IDs and the live graph. Applying maps community keys to segment IDs. Revert and reapply recover the captured state. ScenarioService also calls network.plan_placement. Generated, scenario and restored streets reach the same RoadRoot. |

## Geometry and paint owners

* RoadRoot combines RoadIntersectionBuilder.needs_slab, plan and build with per-end trim_at. The builder computes apron reach, carriageway and curb returns. The junction uses asphalt without dividers. RoadRoot.crosswalk_bands sets instance intervals at trimmed ends with at least three street arms and enough remaining length.
* RoadMeshBuilder samples at 0.5 m, drapes across the width, emits asphalt, sidewalk tops, risers, skirts and separate solid marking bands. DrivewayCurbPlan modifies the cut regions. RoadRoot also builds outside extensions. BridgeStructure supplies bridge geometry and wood styles use bridge_planks.gdshader on the walk. Check the distant representation too, since surface visibility can differ.
* RoadRoot binds profile width and up to eight divider offsets. road_surface.gdshader converts UV2.x to lateral metres and UV2.y to a 6 m dash cycle with 55% fill. Zebra bands suppress dashes. road_markings.gdshader cuts solid paint at crossings. Replacing just the asphalt would leave separate solid paint. RoadAsphaltMask and RoadMaskStore describe coverage for other consumers.
* RoadTraffic places parked models in parking bands and skips driveway cuts. Off-street stalls come from building_editor/features/site/SitePreview, also used by ExteriorAssembly. The [six pale pads](../RB0.1.evidence/parking.jpg) are separate from curbside vehicles.
* In build_mode/bm5_1_r, PathTool, PathShape, PathRules and PathPlan handle authored paths. PathPreview draws the draft. PathDoors and PathCurbs connect entrances and edges. PathRibbons supplies sampled rows. PathMeshes builds PathKit instances for surfaced paths, leaving dirt and gravel ground treatment to terrain and adding loose stones. Its sidewalk tuck is 6 cm and same-finish overlap separation is 3 mm. Preserve path finish and access independently. RoadRefresh tracks rebuilds.

## Reproducible measurements

Run the three cases in tests/test_rb0_3_r.gd with the shared district.

* Custom profile with two forward lanes, one reverse, 3 m lanes, right parking and 1.5 m walks gives 14.4 m overall, 3,648 cents/m and one divider at +0.3 m. The 60 m split at 23 m yields 23 + 37 m. Trimming the second piece by 2 and 1 m yields UV2.y 25 through 59 m.
* Clipping a generated row from x=10 to 80 produces a 15.6 m street quoted at 285,040 cents. The test checks renderable surfaces and exact replay. The independent disk reload retains the bridge, 3.2 m legacy walk and empty finish. Closing the loop through the original junction preserves directed baked points after reload.
* At x=−32, the sidewalk at z=6.8 stands 15 cm above the lane at z=1.7. The legacy walk midpoint matches the sidewalk level. A separate clean brick path at z=48 has a 4 cm offset above its own grade. These use different reference levels. They do not measure a seam error.
* Feet use TerrainService, TerrainCanvas and PathRelief with PathRibbons and StreetHeights for street tops and joints. StreetCircuit takes the higher of the raised center and three terrain probes with 3 cm clearance, then adds 6 cm lift. RoadTraffic._road_height takes the maximum first and then adds both amounts. With a controlling center height and identical input, those formulas differ by 3 cm. The mesh probes more densely across the road. Tire and foot agreement on uneven terrain is therefore unproven. See [traffic evidence](../RB0.4.evidence/traffic.md) for demand.
