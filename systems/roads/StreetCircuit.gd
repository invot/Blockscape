extends RefCounted
## Cosmetic right-hand circulation. Each street contributes one directed lane
## per side. At each junction the previous arm in clockwise order is the nearest
## right turn. This is a permutation: no merges, queues or competing turns.
## The result is a set of closed circuits, independent of the mobility graph.

const SAMPLE_M := 3.0
const MIN_LENGTH := 12.0

class Arm:
	var street: RoadSegment
	var start: StringName
	var opposite: Arm
	var following: Arm
	var heading: float
	var trim: float
	var offset: float
	var used := false

	func _init(segment: RoadSegment, node: StringName, lane: float) -> void:
		street = segment
		start = node
		offset = lane
		var outward := segment.sample_tangent(0.0) if node == segment.start_node_id else -segment.sample_tangent(segment.get_length())
		heading = atan2(outward.z, outward.x)


## Keep only the centre-most travel lane in either direction. A single row
## of parked cars can move both lane centres off the road's geometric centre.
static func build(network: RoadNetwork, through: Dictionary, raises: Dictionary) -> Array[Curve3D]:
	var arms := {}
	var excluded := {}
	for segment: RoadSegment in through:
		for id in [segment.start_node_id, segment.end_node_id]:
			excluded[id] = segment.get_total_width() * 0.5
	for segment in network.get_segments():
		var profile := segment.profile
		if profile == null or profile.kind != RoadProfile.Kind.STREET or segment.get_length() < MIN_LENGTH:
			continue
		# A severed edge avenue no longer has a route beyond the district.
		if segment in through:
			continue
		var fwd := 0.0
		var back := 0.0
		for band in profile.get_bands():
			if band.kind == &"lanes_fwd":
				fwd = float(band.a) + 0.5 * profile.lane_width
			elif band.kind == &"lanes_back":
				back = -float(band.b) + 0.5 * profile.lane_width
		var first := Arm.new(segment, segment.start_node_id, fwd)
		var last := Arm.new(segment, segment.end_node_id, back)
		first.opposite = last
		last.opposite = first
		for arm in [first, last]:
			if not arms.has(arm.start):
				arms[arm.start] = []
			arms[arm.start].append(arm)
	for id in arms:
		var exits: Array = arms[id]
		exits.sort_custom(func(a: Arm, b: Arm) -> bool: return a.heading < b.heading)
		for i in exits.size():
			var arm: Arm = exits[i]
			arm.opposite.following = exits[i - 1]
			# End a local loop before it enters the live through carriageway.
			var setback := float(excluded.get(id, 0.0))
			arm.trim = minf(arm.street.get_length() * 0.45, 5.0 if exits.size() > 1 else 1.0 + setback + (3.0 if setback > 0.0 else 0.0))

	var paths: Array[Curve3D] = []
	for id in arms:
		for entry in arms[id]:
			var current: Arm = entry
			if current.used:
				continue
			var curve := Curve3D.new()
			curve.bake_interval = 0.7
			while not current.used:
				current.used = true
				_append_lane(curve, current, raises)
				current = current.following
			_round_turn(curve, curve.get_point_position(0), curve.get_point_position(1))
			if curve.get_baked_length() >= 24.0:
				paths.append(curve)
	# Arm references form cycles. Break them before releasing the temporary map.
	for id in arms:
		for arm in arms[id]:
			arm.following = null
			arm.opposite = null
	return paths


static func _append_lane(curve: Curve3D, arm: Arm, raises: Dictionary) -> void:
	var segment := arm.street
	var forward := arm.start == segment.start_node_id
	var length := segment.get_length()
	var spans := maxi(1, ceili((length - arm.trim - arm.opposite.trim) / SAMPLE_M))
	var previous := Vector3.ZERO
	for i in spans + 1:
		var t := float(i) / float(spans)
		var d := lerpf(arm.trim, length - arm.opposite.trim, t)
		if not forward:
			d = length - d
		var p := segment.sample_point(d)
		var tangent := segment.sample_tangent(d) * (1.0 if forward else -1.0)
		var right := tangent.cross(Vector3.UP).normalized()
		p.y += lerpf(float(raises.get(arm.start, 0.0)), float(raises.get(arm.opposite.start, 0.0)), t)
		if TerrainService.is_ready():
			for side in [-0.5, 0.0, 0.5]:
				var probe: Vector3 = p + right * side * segment.get_total_width()
				p.y = maxf(p.y, TerrainService.get_height_at(probe.x, probe.z) + RoadMeshBuilder.DRAPE_CLEARANCE_M)
		p += right * arm.offset + Vector3.UP * RoadMeshBuilder.SURFACE_LIFT_M
		if i == 0:
			previous = p
			continue
		if i == 1:
			if curve.point_count == 0:
				curve.add_point(previous)
			else:
				_round_turn(curve, previous, p)
		curve.add_point(p)


static func _round_turn(curve: Curve3D, end: Vector3, next: Vector3) -> void:
	var i := curve.point_count - 1
	var start := curve.get_point_position(i)
	var incoming := (start - curve.get_point_position(i - 1)).normalized()
	var outgoing := (next - end).normalized()
	# Tangent handles make a half-circle at a dead end and a gentler
	# transition for right turns and bends.
	var reach := start.distance_to(end) * (0.66 if incoming.dot(outgoing) < -0.95 else 0.43)
	curve.set_point_out(i, incoming * reach)
	curve.add_point(end, -outgoing * reach)
