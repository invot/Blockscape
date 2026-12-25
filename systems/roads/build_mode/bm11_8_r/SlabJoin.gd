extends RefCounted
## Where a street meets a junction (BM11.8). The slab of a junction is level, a street climbs
## and falls with the ground, so on a slope the two used to end up to half a metre apart, and
## the ground that is raised under both showed in between. Now the street leaves the slab at the
## height of the slab and eases into its own line over the next metres.
##
## RoadMeshBuilder (what is drawn) and StreetHeights (where cars and feet stand) both use it.

## The first metres stay level with the slab. The ground is raised in squares of about 1.6 m, and
## beside a street that falls away at once the squares of the junction would stand above it.
const LEVEL_M := 2.75
## Length of the change for a metre between slab and street; it grows with the root, so that the
## bend stays as gentle and the squares of the ground, which are flat, stay below it.
const RUN_AT_1_M := 24.0
const RUN_MIN_M := 4.0
const RUN_MAX_M := 20.0


## Moves `positions`, the samples of the built stretch, before anything else is made from them.
## `floors` holds the least height over the ground at each sample; empty without terrain.
static func ease_ends(network: RoadNetwork, segment: RoadSegment, positions: PackedVector3Array,
		step: float, trims: Array, raises: Array, floors: PackedFloat32Array) -> void:
	if network == null or segment.profile.is_path():
		return
	var last := positions.size() - 1
	for end in 2:
		if float(trims[end]) <= 0.0:
			continue
		var node := network.get_road_node(segment.start_node_id if end == 0 else segment.end_node_id)
		# The round head of a dead end follows its street instead (head_profile).
		if node == null or StreetZones.arms(network, node).size() < 2:
			continue
		var top := node.position.y + float(raises[end])
		var edge := 0 if end == 0 else last
		var apart := absf(positions[edge].y - top)
		if apart < 0.001:
			continue
		var half := last * step * 0.5
		var level := minf(LEVEL_M, half * 0.3)
		var run := minf(level + clampf(sqrt(apart) * RUN_AT_1_M, RUN_MIN_M, RUN_MAX_M), half)
		for k in last + 1:
			var away := k * step
			if away >= run and k > 0:
				break
			var i := edge + k if end == 0 else edge - k
			var y := lerpf(top, positions[i].y, smoothstep(level, run, away))
			if k > 0 and not floors.is_empty():
				y = maxf(y, floors[i])
			positions[i].y = y


## Leaves the height of the street with its mesh, for the driveways that end in it.
static func keep_line(mesh: ArrayMesh, positions: PackedVector3Array, start: float, step: float) -> void:
	var tops := PackedFloat32Array()
	for position in positions:
		tops.append(position.y)
	mesh.set_meta(&"street_line", {"start": start, "step": step, "tops": tops})


## The ramp of a driveway set on the height `street` was built at. On a slope the plain centre
## line differs from it by the drape and by the lift of the junctions.
static func on_street(apron: ArrayMesh, street: ArrayMesh, plan: Dictionary) -> ArrayMesh:
	if apron.get_surface_count() == 0 or not street.has_meta(&"street_line"):
		return apron
	var line: Dictionary = street.get_meta(&"street_line")
	var tops: PackedFloat32Array = line.tops
	var arrays := apron.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var across: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var along: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var low := Vector3.UP * RoadMeshBuilder.SURFACE_LIFT_M
	var high := Vector3.UP * (RoadMeshBuilder.SURFACE_LIFT_M + RoadProfile.CURB_RISE)
	var walls := points.size() - 6 # two side walls come last: foot, kerb, outer edge; no station
	for i in points.size():
		var station := along[i].y
		if i >= walls:
			station = float(plan.cut_start_m if i < walls + 3 else plan.cut_end_m)
		var at := clampf((station - float(line.start)) / float(line.step), 0.0, tops.size() - 1.0)
		var k := mini(int(at), tops.size() - 2)
		var top := Vector3(0.0, lerpf(tops[k], tops[k + 1], at - k), 0.0)
		if i >= walls and (i - walls) % 3 == 1:
			points[i].y = (top + low + Vector3.UP * RoadProfile.CURB_RISE).y
		else:
			points[i].y = (top + (high if across[i].x > 0.5 else low)).y
	arrays[Mesh.ARRAY_VERTEX] = points
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_name(0, apron.surface_get_name(0))
	return out
