# **Blockscape — Community & District Master-Planner Specification**

An exhaustive technical design document detailing the interactive polygon boundary author, circular-arc edge sculpting controls, multi-modal entry node routing, live-preview procedural road and lot subdivision engine, and Godot 4.8 GDScript architecture for *Blockscape*.

# **1\. Overview & Hierarchy Architecture**

## **1.1 Purpose & Design Goals**

The Community & District Master-Planner extends *Blockscape's* HUD planning tier to unify large-scale zoning with granular street-level construction. It replaces disjointed, individual lot-drawing and manual road segment placement with an interactive district synthesizer:

* **Tactile Boundaries:** Expressive perimeter boundary authoring via constrained circular-arc sculpting.  
* **Pre-Commit Iteration:** Real-time parametric simulation of road profiles, setbacks, density distributions, and parcel topologies with zero capital commitment.  
* **Non-Destructive Manual Overrides:** Algorithmic procedural defaults are preserved alongside sub-node manual repositioning; custom modifications are flagged (`is_manually_edited`) to resist procedural overwrites during global re-parcels.  
* **Strict Geometric Validity:** Guarantees that internal road networks conform to physics, road turning radii, and intersection angle minimums (\$\\ge 45^\\circ\$) prior to entity baking.

## **1.2 Non-Nested Two-Tier Spatial Hierarchy**

Spatial layout relies on a non-nested, two-tier topology bounded by the primary world grid (\$400\\text{ m} \\times 400\\text{ m}\$).

```
+=============================================================================+

| WORLD CANVAS (400m x 400m Grid)                                             |
|---|
|  +------------------------------+       +--------------------------------+  |
|  | COMMUNITY A: RESIDENTIAL     |       | COMMUNITY B: COMMERCIAL        |  |
|  |                              |  Snap |                                |  |
|  |   +-----------------------+  |<=====>|   +------------------------+   |  |
|  |   | Zone 1: R-SingleFam   |  | Edge  |   | Zone 1: Retail Strip   |   |  |
|  |   | - Front/Rear Setbacks |  |       |   | - Surface Parking Pods |   |  |
|  |   +-----------------------+  |       +--------------------------------+  |
|  |                              |                                           |
|  |   +-----------------------+  |       +--------------------------------+  |
|  |   | Zone 2: Pocket Park   |  |       | COMMUNITY C: CIVIC CAMPUS      |  |
|  |   | - Recreational Paths  |  |       | (Municipal School / Library)   |  |
|  |   +-----------------------+  |       +--------------------------------+  |
|  +------------------------------+                                           |
+=============================================================================+
```

* **Tier 1 — Community (`CommunityPlan`):** The primary root-level container. Communities are strictly coplanar and non-overlapping. When a player anchors a new Community boundary against an existing Community, the boundary automatically snaps to shared collinear edges and coincident vertices via `GridManager` spatial hashing. Communities maintain global contextual policies (architectural style guide, district-level taxation, utility connection agreements).  
* **Tier 2 — Custom Zones (`CustomZonePlan`):** Discrete land-use sub-parcels carved directly out of a parent Community’s interior polygon. Custom Zones cannot exist outside a Community. They automatically deduct area from the parent Community's residential subdivision grid and establish localized building archetype pools, specialized parking ratios, and zoning offsets.

# **2\. Interactive Polygon Authoring & Circular-Arc Edge Sculpting**

## **2.1 Polygon Drawing & Vertex Editing**

Boundary authoring uses an interactive vector canvas overlaid on the 3D terrain:

1. **Creation Loop:** The player activates the Polygon Drawing Tool, clicking on the terrain to instantiate sequential `VertexNode` entities. Snapping triggers conditionally when hovering near existing street nodes, district boundaries, or `GridManager` Cartesian increments (\$1\\text{ m}\$, \$5\\text{ m}\$, or \$10\\text{ m}\$). The perimeter closes when clicking directly on the origin vertex or double-clicking (which triggers auto-close raycasts to ensure non-self-intersection).  
2. **Topological Insertion:** Hovering across an existing edge renders a ghost node (`+`). Clicking commits an insertion, splitting `Edge(i, i+1)` into `Edge(i, new)` and `Edge(new, i+1)` without invalidating existing vertex index tracking.  
3. **Deletion & Healing:** Selecting an existing vertex and invoking deletion removes the target node and instantiates a direct line segment between the adjacent nodes, triggering an immediate polygon validity check (`Geometry2D.is_polygon_clockwise()` and `Geometry2D.triangulate_polygon()`).

## **2.2 Single-Handle Circular-Arc Edge Sculpting**

To preserve clean architectural geometry and eliminate unstable spline artifacts (such as S-bends, loops, or inflection points), *Blockscape* discards cubic Bezier tangents in favor of single-handle circular-arc edge sculpting.

```
                  V_apex (Handle Position)
                         *
                    . '  |  ' .
                . '      | h   ' .
            . '          |         ' .
        . '              |             ' .
  V_start *==============+================* V_end
          |<----- tL --->|<--- (1-t)L --->|
          |               L               |
```

Every polygon edge contains exactly one `CurveHandle` entity initialized at parameter \$t \= 0.5\$ along the baseline chord:

* **Longitudinal Translation (\$t\$-shift):** Dragging along the baseline chord shifts the arc's apex parameter \$t \\in \[0.15, 0.85\]\$. When \$t \= 0.5\$, the edge forms a symmetric circular arc. When \$t \\ne 0.5\$, the curve is generated as a bi-arc composition (two circular arcs sharing a common tangent at the apex) to maintain \$C^1\$ continuity from `V_start` to `V_end`.  
* **Perpendicular Bulge (\$h\$-shift):** Dragging orthogonal to the chord modulates the signed perpendicular distance \$h\$. Positive displacements bulge outward (convex relative to the polygon center); negative displacements bow inward (concave).

## **2.3 Strict Geometric Clamping**

Edge deformation enforces strict geometric clamping in real time to prevent self-intersections or pinched loops:

\$\$\\theta \= 2 \\arctan\\left(\\frac{2\|h\|}{L}\\right)\$\$

\$\$\\theta\_{\\text{max}} \= \\min\\left(\\frac{\\pi}{2},\\ \\alpha\_{\\text{start}},\\ \\alpha\_{\\text{end}}\\right)\$\$

\$\$\|h\_{\\text{max}}\| \= \\frac{L}{2} \\tan\\left(\\frac{\\theta\_{\\text{max}}}{2}\\right)\$\$

Where:

* \$L \= \|\\mathbf{V}*{\\text{end}} \- \\mathbf{V}*{\\text{start}}\|\$ is the total chord length.  
* \$\\alpha\_{\\text{start}}\$ and \$\\alpha\_{\\text{end}}\$ represent the interior corner angles formed with abutting polygon edges.  
* The system caps the maximum chord-to-tangent departure angle \$\\theta\$ to \$90^\\circ\$ (\$\\pi/2\\text{ rad}\$) while simultaneously preventing the arc tangent from rotating past adjacent neighbor edges (avoiding local boundary folds).  
* **Snap-to-Straight:** If \$\|h\| \< 0.25\\text{ m}\$, \$h\$ snaps to \$0.0\\text{ m}\$ (a perfectly straight chord).

# **3\. Multi-Modal Entry Points & Connection Routing**

## **3.1 Perimeter Entry Node Placement**

Once an outer polygon is closed, the player establishes connectivity by placing `EntryNode` entities along its perimeter edges.

```
       [ Road Entry 1 ]                [ Bike Path Entry ]
              |                                 :
+-------------*---------------------------------*-------------+
|             | <Primary Collector Spine>       :             |
|             v                                 :             |
|       +===========+                           :             |
|       |           |                           :             |
|       |           +---------------------------* [Ped Entry] |
|       |           |   <Pedestrian Link>                     |
|       +===========+                                         |
|             ^                                               |
|             | <Secondary Residential Loop>                  |
+-------------*-----------------------------------------------+
              |
       [ Road Entry 2 ]
```

Each `EntryNode` encapsulates:

* **Mode Type:** `Road` (Vehicular), `BikePath` (Dedicated 3m aggregate corridor), or `PedestrianPath` (Walkable 1.8m trail).  
* **Perimeter Anchoring:** Defined as an immutable offset \$t\_{\\text{entry}} \\in \[0.0, 1.0\]\$ along edge \$E\_k\$.  
* **Network Binding:** Raycasts into the global `RoadNetwork` to link with existing exterior street nodes, instantiating T-intersections, 4-way crossings, or curb-cut transitions.

## **3.2 Automated Internal Routing Algorithms**

```
                          [Entry Node Count]
                                  |
            +---------------------+---------------------+
            | (Vehicular)                               | (Pedestrian / Bike)
     +------+------+                             +------+------+
     |             |                             |             |
  Count = 1    Count >= 2                     Count = 1    Count >= 2
     |             |                             |             |
     v             v                             v             v
[Tree/Cul-de-sac] [MST Collector Spine]   [Shortest-Path] [Continuous Loop]
     |             |                      [To Nearest     [Greenway Spine]
     +------+------+                      [Internal Walk]      |
            |                                                  v
            v                                            [Spur Connects]
  [Secondary Loops & Lots]                               [To Local Road]
```

* **Vehicular Multi-Entry (\$\\ge 2\$ Nodes):** The engine constructs a minimum spanning tree (MST) across entry vectors using a modified A\* pathfinder biased away from zone perimeter boundaries by a clearance margin of \$D\_{\\text{setback}} \+ D\_{\\text{lot\_depth}}\$. The primary path is smoothed and elevated to a Collector street profile. Secondary residential streets then branch outward at orthogonal (\$90^\\circ\$) or oblique (\$\\ge 60^\\circ\$) angles to fill internal pockets.  
* **Vehicular Single-Entry (\$1\$ Node):** The system generates an inward trunk line extending toward the centroid of the district, terminating in either an expansive looped avenue or a cul-de-sac bulb (\$R\_{\\text{bulb}} \\ge 12.5\\text{ m}\$) depending on whether the district's footprint area exceeds \$15,000\\text{ m}^2\$.  
* **Pedestrian & Bike Connectivity:**  
  * **Single Entry:** Executes a Voronoi-graph trace to find the shortest collision-free path connecting the perimeter node directly to the nearest internal street sidewalk.  
  * **Multiple Entries:** Synthesizes an uninterrupted recreational greenway running through designated park zones or aligned with the rear lot line boundaries, dropping spur connections to road sidewalks every \$60\\text{ m}\$ to \$100\\text{ m}\$.

# **4\. Live-Preview Procedural Generator & Pre-Commit Editing**

## **4.1 Real-Time Live Preview Architecture**

The procedural generator runs on an asynchronous background thread, refreshing an in-memory preview pipeline in response to user inputs:

```
[UI Inspector Changes]       [Boundary Manipulation]
        |                               |
        +---------------+---------------+
                        v
         [Dirty Flag Raised: DIRTY_ALL]
                        |
                        v
    [Async Worker Thread: ThreadPool Execution]
      1. Boundary Normalization & Clipping
      2. Spine & Road Network Synthesis
      3. Interior Block Extraction (Polygon Offset)
      4. Lot Boundary Slicing (Frontage Subdivision)
                        |
                        v
    [Main Thread Sync: Rendering Pipe]
      - ImmediateMesh Translucent Overlays
      - Dynamic Billboard HUD: Total Cost & Parcel Count
```

* **Cost Calculation Pill:** A dynamic HUD element tracks road length, intersection counts, grading volume, and utility trenching. Cost updates reactively:

\$\$C\_{\\text{total}} \= \\sum\_{r \\in \\text{Roads}} L\_r \\cdot \\text{Cost}(r) \+ \\sum\_{p \\in \\text{Paths}} L\_p \\cdot \\text{Cost}(p) \+ \\sum\_{l \\in \\text{Lots}} \\text{BaseLotCost} \+ \\text{GradingVolume} \\cdot C\_{\\text{earthwork}}\$\$

## **4.2 Sculpting Internal Roads Pre-Commit**

All procedurally spawned internal roads instantiate standard interactive road nodes before final authorization:

* **Node Translation:** Players can select any internal intersection or spline node and drag it across the 2D plane. Adjacent lot boundaries dynamically re-slice around the updated street centerlines.  
* **Intersection Angle Guard:** If a manual translation forces an intersection angle below \$45^\\circ\$, the affected road node highlights amber, and the solver projects the position back to the nearest boundary that maintains a \$45^\\circ\$ clearance envelope.

```
       Invalid: Angle < 45°                  Enforced Clamp: Angle >= 45°
           \                                       |
            \                                      |
             \                                     \
              \  < 45°                              \  >= 45°
  =============*=============           =============*=============
```

* **Node Insertion / Deletion:** Deleting an internal road spur causes abutting lot parcels to fuse into larger contiguous parcels or recalculate frontage against the nearest surviving street segment.

## **4.3 Manual Lot Slicing & Custom Zone Insets**

* **Frontage Line Dragging:** Players can select any dividing boundary between two lots. Dragging the line shifts the shared boundary along the road frontage chord in increments of \$0.5\\text{ m}\$, dynamically adjusting the widths of both adjacent parcels while updating their side setback planes.  
* **Merge & Split Operations:** Selecting two adjacent lots exposes a context menu to fuse them into an oversized corner parcel. Selecting an oversized parcel (\$W\_{\\text{frontage}} \\ge 2 \\times W\_{\\text{target}}\$) allows a one-click balanced split.  
* **Carving Custom Zones:** Drawing an interior polygon inside an active subdivision carves out a new `CustomZonePlan`. The engine executes a 2D boolean difference (`Geometry2D.clip_polygons()`), pushing residential lot lines back to satisfy the new zone's exterior boundary buffer.

## **4.4 Committing the Master Plan**

Clicking **Commit Master-Plan** converts the transient preview into permanent game-state records via `CreateCommunityCommand`:

1. **Economic Deduction:** Queries `EconomyManager.can_afford(C_total)`; aborts if funds are insufficient. Deducts balance atomically upon execution.  
2. **Road Network Baking:** Converts transient `RoadSegment` representations into physics-enabled structural road actors in `RoadNetwork`, updating global navigation meshes.  
3. **Parcel Registration:** Registers all generated `SubdivisionLot` and `ZoneParcel` entities with `ParcelManager`, establishing legal lot identifiers, boundary arrays, utility links, and tax liabilities.  
4. **Command Pipeline:** Pushes the command instance to `UndoRedoManager`. Undoing the command unregisters parcels, removes baked road actors, and refunds the committed infrastructure capital.

# **5\. Custom Zones Catalog & Parameter Matrix**

| Zone Category | Primary Parameters | Allowed Range / Types | Setback Buffer Profiles | Parking & Access Configurations |
| :---- | :---- | :---- | :---- | :---- |
| **Residential Subdivision** | Target Lot WidthTarget Lot DepthStreet Pattern PresetGarage Orientation | \$30\\text{ to }120\\text{ ft}\\ (9.1\\text{ to }36.5\\text{ m})\$\$50\\text{ to }200\\text{ ft}\\ (15.2\\text{ to }60.9\\text{ m})\$Grid, Curvilinear, Cul-de-Sac, MixedFront-Load, Rear-Alley, Side-Turn | Front: \$20\\text{ to }30\\text{ ft}\$Sides: \$5\\text{ to }10\\text{ ft}\$Rear: \$15\\text{ to }25\\text{ ft}\$ | On-street curb parking, standard residential private garages, rear lane access easements. |
| **Commercial Shopping Center** | Commercial TypologyAnchor PlacementDrive-Through WindowsLoading Bays | Neighborhood Strip, Big-Box Center, Lifestyle PlazaCorner-Flanked, Center Anchor, Outparcel PadsPermitted (Max 2\) or ProhibitedRear-Loaded Dedicated Screened Bays | Front: \$35\\text{ to }50\\text{ ft}\$Sides: \$15\\text{ to }25\\text{ ft}\$Rear: \$30\\text{ to }40\\text{ ft}\$ | Perimeter Surface Lot, Central Parking Court, Rear Service Access Alley. |
| **Park & Shared Green Space** | Trail DensityPerimeter SidewalkCanopy DensityAnchor Amenities | Low, Moderate, High Loop DensitiesEnforced True/False (\$1.8\\text{ m}\$ Aggregate/Concrete)\$10%\\text{ to }85%\$ Forestation CoverPlayground, Pool, Tennis Court, Gazebo | Boundary Buffer: \$10\\text{ to }20\\text{ ft}\$Zero interior setbacks for path networks | Direct pedestrian and bicycle trail connectors; zero mandatory vehicular parking stalls. |
| **Civic & Institutional** | Institutional TypologyDrop-off LoopsRequired Parking RatioExpansion Buffer | Primary School, Place of Worship, Community CenterDedicated Bus Loop, Parent Drop-off Lane, None\$2.5\\text{ to }6.0\\text{ stalls per }100\\text{ m}^2\\text{ GFA}\$\$15%\\text{ to }30%\$ Reserved Pad Footprint | Front: \$40\\text{ to }60\\text{ ft}\$Sides: \$25\\text{ to }35\\text{ ft}\$Rear: \$30\\text{ to }40\\text{ ft}\$ | Integrated passenger drop-off loop, dedicated bus staging, surface parking lots. |

# **6\. Technical Data Model & Geometry Algorithms (Godot 4.8)**

## **6.1 Core Data Models (`res://data/community/`)**

```
# File: res://data/community/community_edge.gd
@tool
class_name CommunityEdge
extends Resource

@export var start_vertex: Vector2
@export var end_vertex: Vector2
@export_range(0.15, 0.85, 0.01) var curve_t: float = 0.5
@export var bulge_offset: float = 0.0 # Signed perpendicular distance in meters

func get_length() -> float:
	return start_vertex.distance_to(end_vertex)

func get_chord_direction() -> Vector2:
	return (end_vertex - start_vertex).normalized()

func get_chord_normal() -> Vector2:
	var dir := get_chord_direction()
	return Vector2(-dir.y, dir.x)

func sample_point(sample_t: float) -> Vector2:
	if absf(bulge_offset) < 0.001:
		return start_vertex.lerp(end_vertex, sample_t)
	
	# Evaluate bi-arc or symmetric circular arc interpolation
	var chord_len := get_length()
	var normal := get_chord_normal()
	var apex_chord_pt := start_vertex.lerp(end_vertex, curve_t)
	var apex := apex_chord_pt + (normal * bulge_offset)
	
	# Quadratic Bezier fit as an analytical approximation of circular arc
	var control_pt := (apex - (1.0 - curve_t) * (1.0 - curve_t) * start_vertex - curve_t * curve_t * end_vertex) / (2.0 * (1.0 - curve_t) * curve_t)
	var one_minus_t := 1.0 - sample_t
	return (one_minus_t * one_minus_t * start_vertex) + (2.0 * one_minus_t * sample_t * control_pt) + (sample_t * sample_t * end_vertex)
```

```
# File: res://data/community/entry_node.gd
@tool
class_name EntryNode
extends Resource

enum Mode { ROAD = 0, BIKE_PATH = 1, PEDESTRIAN_PATH = 2 }

@export var id: String = ""
@export var edge_index: int = 0
@export_range(0.0, 1.0) var t_along_edge: float = 0.5
@export var world_pos: Vector3 = Vector3.ZERO
@export var mode: Mode = Mode.ROAD
@export var external_road_node_id: String = ""
```

```
# File: res://data/community/subdivision_lot.gd
@tool
class_name SubdivisionLot
extends Resource

@export var id: String = ""
@export var zone_type: int = 0
@export var polygon_2d: PackedVector2Array = PackedVector2Array()
@export var frontage_edge_index: int = 0
@export var street_segment_id: String = ""
@export var setbacks: Vector3 = Vector3(6.0, 1.5, 6.0) # x=front, y=side, z=rear
@export var is_manually_edited: bool = false
@export var assigned_building_id: String = ""
```

```
# File: res://data/community/community_plan.gd
@tool
class_name CommunityPlan
extends Resource

@export var id: String = ""
@export var name: String = "New Community"
@export var edges: Array[CommunityEdge] = []
@export var entry_nodes: Array[EntryNode] = []
@export var custom_zones: Array[Resource] = []
@export var internal_roads: Array[Resource] = []
@export var internal_paths: Array[Resource] = []
@export var generated_lots: Array[SubdivisionLot] = []
@export var is_committed: bool = false

func compute_boundary_polygon(subdivisions_per_edge: int = 16) -> PackedVector2Array:
	var boundary := PackedVector2Array()
	for edge in edges:
		if absf(edge.bulge_offset) < 0.001:
			boundary.append(edge.start_vertex)
		else:
			for i in range(subdivisions_per_edge):
				var t := float(i) / float(subdivisions_per_edge)
				boundary.append(edge.sample_point(t))
	return boundary
```

## **6.2 Circular-Arc Clamping Math & Verification**

```
# File: res://data/community/curve_math_solver.gd
class_name CurveMathSolver
extends RefCounted

const HALF_PI: float = 1.57079632679

## Calculates the maximum permissible perpendicular bulge displacement (h_max)
## without exceeding a 90-degree departure angle or overlapping adjacent boundary edges.
static func clamp_edge_bulge(
	start_pt: Vector2,
	end_pt: Vector2,
	prev_edge_dir: Vector2,
	next_edge_dir: Vector2,
	requested_h: float
) -> float:
	var chord_vec := end_pt - start_pt
	var chord_len := chord_vec.length()
	if chord_len < 0.001:
		return 0.0

	var chord_dir := chord_vec / chord_len
	var sign_h := signf(requested_h)
	var abs_h := absf(requested_h)

	# Compute corner angles between the chord and its neighboring edges
	var corner_angle_start := absf(chord_dir.angle_to(-prev_edge_dir))
	var corner_angle_end := absf((-chord_dir).angle_to(next_edge_dir))

	# The tangent departure angle theta must not exceed 90 degrees or adjacent corner angles
	var theta_limit := minf(HALF_PI, minf(corner_angle_start, corner_angle_end))

	# Compute h_max: h = (L / 2) * tan(theta / 2)
	var max_permitted_h := (chord_len * 0.5) * tan(theta_limit * 0.5)
	var final_abs_h := minf(abs_h, max_permitted_h)

	# Apply a 0.25m snap-to-straight threshold
	if final_abs_h < 0.25:
		return 0.0

	return final_abs_h * sign_h
```

## **6.3 Straight-Skeleton / OBB Lot Partitioning Algorithm**

```
# File: res://data/community/lot_subdivision_engine.gd
class_name LotSubdivisionEngine
extends RefCounted

## Subdivides an interior parcel polygon along a street frontage path into uniform lots.
static func generate_lots_along_frontage(
	block_polygon: PackedVector2Array,
	frontage_start: Vector2,
	frontage_end: Vector2,
	target_width: float,
	target_depth: float,
	setbacks: Vector3
) -> Array[SubdivisionLot]:
	var result_lots: Array[SubdivisionLot] = []
	var frontage_vector := frontage_end - frontage_start
	var total_frontage := frontage_vector.length()
	
	if total_frontage < target_width or block_polygon.size() < 3:
		return result_lots

	var frontage_dir := frontage_vector.normalized()
	var depth_normal := Vector2(-frontage_dir.y, frontage_dir.x) # Inward orthogonal normal

	# Determine whole number of lots and distribute remainder frontage evenly
	var lot_count := int(floor(total_frontage / target_width))
	var actual_lot_width := total_frontage / float(lot_count)

	# Inward offset clipping polygon representing depth bound
	var depth_boundary := PackedVector2Array([
		frontage_start,
		frontage_end,
		frontage_end + (depth_normal * target_depth),
		frontage_start + (depth_normal * target_depth)
	])
	
	var clipped_block := Geometry2D.intersect_polygons(block_polygon, depth_boundary)
	if clipped_block.is_empty():
		return result_lots

	# Slice the clipped block along frontage intervals
	for i in range(lot_count):
		var slice_t_start := float(i) * actual_lot_width
		var slice_t_end := float(i + 1) * actual_lot_width
		
		var p0 := frontage_start + (frontage_dir * slice_t_start)
		var p1 := frontage_start + (frontage_dir * slice_t_end)
		var p2 := p1 + (depth_normal * (target_depth * 1.5))
		var p3 := p0 + (depth_normal * (target_depth * 1.5))
		
		var lot_slicer := PackedVector2Array([p0, p1, p2, p3])
		
		for sub_poly in clipped_block:
			var lot_intersection := Geometry2D.intersect_polygons(sub_poly, lot_slicer)
			for lot_shape in lot_intersection:
				if Geometry2D.contour_area(lot_shape) < (target_width * target_depth * 0.4):
					continue # Discard slivers and micro-polygons
				
				var new_lot := SubdivisionLot.new()
				new_lot.id = UUID.v4()
				new_lot.polygon_2d = lot_shape
				new_lot.frontage_edge_index = 0
				new_lot.setbacks = setbacks
				new_lot.is_manually_edited = false
				result_lots.append(new_lot)

	return result_lots
```

## **6.4 Spatial Validation Pipeline**

Before a master plan is committed, its geometry passes through four validation gates:

```
[CommunityPlan Instance]
           |
           v
  +------------------+
  | Gate 1: Topology | --> Fails if self-intersecting or area < 2,500 m²
  +------------------+
           | Passes
           v
  +------------------+
  | Gate 2: Access   | --> Fails if Road Entry count == 0
  +------------------+
           | Passes
           v
  +------------------+
  | Gate 3: Angles   | --> Clamps all street intersections to >= 45°
  +------------------+
           | Passes
           v
  +------------------+
  | Gate 4: Parcels  | --> Prunes slivers with area < (target_width * target_depth * 0.4)
  +------------------+
           | Passes
           v
[Valid Plan: Ready for Commit & Entity Baking]
```

1. **Gate 1: Boundary Topology:** Evaluates `Geometry2D.is_polygon_clockwise(boundary)` to enforce winding order, verifies that edge-intersection tests yield zero self-crossings, and ensures total district area satisfies \$A\_{\\text{district}} \\ge 2,500\\text{ m}^2\$.  
2. **Gate 2: Multi-Modal Access:** Asserts that `entry_nodes.size() >= 1`. If no vehicular road connection is declared, generation halts and prompts the user with an on-screen warning.  
3. **Gate 3: Intersection Angles:** Sweeps internal road intersection graphs. Any interior incident angle between two intersecting centerlines falling below \$45^\\circ\$ is clamped to the minimum allowable envelope (\$45^\\circ\$).  
4. **Gate 4: Parcel Slicing Quality:** Evaluates parcel aspect ratios. Sliver polygons with total surface area \$A\_{\\text{lot}} \< (W\_{\\text{target}} \\times D\_{\\text{target}} \\times 0.4)\$ are merged into abutting lots to eliminate unbuildable slivers.

