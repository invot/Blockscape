class_name StreetHeights
extends RefCounted
## How high streets, sidewalks and junctions stand (BM5.1), worked out the way their meshes
## are: the same samples, draped over the same ground. Each piece is worked out when somebody
## first asks about a place on it, and again only after something under it changed.

const CELL_M := 16.0
## A joint nearer than this to a junction follows its slab, at most this steeply.
const NEAR_SLAB_M := 14.0
const RAMP := 0.12

var _network: RoadNetwork
var _segments := {} ## id -> {rect, line, tops, bands, half}
var _nodes := {} ## id -> {rect, pavement, ring, y, reach, raise}; {} where nothing is lifted
var _places := {} ## Vector2i -> [segment ids, node ids]; which pieces may touch a cell
var _mapped := -1
var _curb_revision := -1
var _cuts := {}


func _init(network: RoadNetwork) -> void:
	_network = network


func get_network() -> RoadNetwork:
	return _network


## The ground or, when `rewired`, the network changed in these places. True when something
## that was known has to be worked out again.
func forget(areas: Array[Rect2], rewired: bool) -> bool:
	var known := _segments.size() + _nodes.size()
	for store: Dictionary in [_segments, _nodes]:
		for id: StringName in store.keys():
			var entry: Dictionary = store[id]
			if entry.is_empty():
				# Nothing stands here, whatever the ground does.
				if rewired:
					store.erase(id)
				continue
			for area in areas:
				if area.intersects(entry["rect"], true):
					store.erase(id)
					break
	# The raise of a junction lifts the streets that end there.
	for id: StringName in _segments.keys():
		var segment := _network.get_segment(id)
		if segment == null or not _nodes.has(segment.start_node_id) or not _nodes.has(segment.end_node_id):
			_segments.erase(id)
	return _segments.size() + _nodes.size() < known


## Changes with everything height_at() can answer on a street, or on a junction.
func print_of(id: StringName, junction: bool) -> int:
	return int((_node(id) if junction else _segment(id)).get("print", 0))


func forget_all() -> void:
	_segments.clear()
	_nodes.clear()
	_mapped = -1


## The top of a street, sidewalk, junction or road bridge; NAN where none lies.
func height_at(point: Vector2) -> float:
	if _network == null or _network.is_empty():
		return NAN
	_map()
	var near: Array = _places.get(Vector2i((point / CELL_M).floor()), [])
	if near.is_empty():
		return NAN
	var walk := NAN
	# Asphalt cuts every sidewalk away, so it is asked first.
	for id: StringName in near[1]:
		var node := _node(id)
		if node.is_empty() or not (node["rect"] as Rect2).has_point(point):
			continue
		if Geometry2D.is_point_in_polygon(point, node["pavement"]):
			return float(node["y"]) + RoadIntersectionBuilder.head_rise(node["head"], point) + RoadMeshBuilder.SURFACE_LIFT_M - RoadIntersectionBuilder.SLAB_SINK_M
		if Geometry2D.is_point_in_polygon(point, node["ring"]):
			walk = _higher(walk, float(node["y"]) + RoadIntersectionBuilder.head_rise(node["head"], point) + RoadMeshBuilder.SURFACE_LIFT_M + RoadProfile.CURB_RISE)
	for id: StringName in near[0]:
		var street := _segment(id)
		if street.is_empty() or not (street["rect"] as Rect2).has_point(point):
			continue
		var line: PackedVector2Array = street["line"]
		var i := _nearest(street, point)
		if i < 0 or not StreetZones.alongside(line, point):
			continue
		var along := line[i + 1] - line[i]
		var part := clampf((point - line[i]).dot(along) / maxf(along.length_squared(), 0.000001), 0.0, 1.0)
		var tops: PackedFloat32Array = street["tops"]
		var top := lerpf(tops[i], tops[i + 1], part)
		var lateral := along.normalized().cross(point - line[i])
		for band: Dictionary in street["bands"]:
			if lateral < float(band["a"]) - 0.001 or lateral > float(band["b"]) + 0.001:
				continue
			if int(band["surface"]) != RoadProfile.Surface.SIDEWALK:
				return top + float(band["lift"])
			var rise := float(band.lift)
			if band.kind in [&"sidewalk_l", &"sidewalk_r"]:
				var at: PackedFloat32Array = street.rises
				rise = RoadMeshBuilder.SURFACE_LIFT_M + lerpf(at[i], at[i + 1], part)
				if RoadService.get_network() == _network:
					var revision := RoadService.get_curb_revision()
					if revision != _curb_revision:
						_cuts.clear()
						_curb_revision = revision
					if not _cuts.has(id):
						_cuts[id] = RoadService.get_curb_cuts_for_segment(id)
					var station := float(street.start) + (i + part) * float(street.step)
					for cut: Dictionary in _cuts[id]:
						if int(cut.side) != (-1 if band.kind == &"sidewalk_l" else 1):
							continue
						if station >= cut.start_m and station <= cut.end_m:
							var t := inverse_lerp(float(band.a), float(band.b), lateral)
							rise = RoadMeshBuilder.SURFACE_LIFT_M + RoadProfile.CURB_RISE * (1.0 - t if cut.side < 0 else t)
			walk = _higher(walk, top + rise)
	return walk


## The piece of the line nearest to a point on the street, -1 for a point beside it. Only the
## stretch near the point's cell is looked at: crowds ask for hundreds of heights a tick.
static func _nearest(street: Dictionary, point: Vector2) -> int:
	var line: PackedVector2Array = street["line"]
	var parts: Dictionary = street["parts"]
	var cell := Vector2i((point / CELL_M).floor())
	if not parts.has(cell):
		var here := Rect2(Vector2(cell) * CELL_M, Vector2.ONE * CELL_M).grow(float(street["half"]) + 0.1)
		var first := -1
		var last := -2
		for i in line.size() - 1:
			if Rect2(line[i], Vector2.ZERO).expand(line[i + 1]).intersects(here, true):
				if first < 0:
					first = i
				last = i
		parts[cell] = Vector2i(first, last)
	var part: Vector2i = parts[cell]
	var best := -1
	var least := float(street["half"]) + 0.001
	for i in range(part.x, part.y + 1):
		var away := point.distance_to(Geometry2D.get_closest_point_to_segment(point, line[i], line[i + 1]))
		if away < least or best < 0 and away <= least:
			least = away
			best = i
	return best


static func _higher(a: float, b: float) -> float:
	return b if is_nan(a) else maxf(a, b)


## Which pieces may touch which cell. Depends on the network alone.
func _map() -> void:
	if _mapped == _network.get_revision():
		return
	_mapped = _network.get_revision()
	_places.clear()
	for segment in _network.get_segments():
		if segment.profile == null or segment.profile.is_path() or segment.control_points.size() < 2:
			continue
		var line := PathShape.flat(segment.control_points)
		for i in line.size() - 1:
			_enter(Rect2(line[i], Vector2.ZERO).expand(line[i + 1]).grow(segment.get_total_width() * 0.5 + 0.1), segment.id, 0)
	for node in _network.get_nodes():
		var incident := StreetZones.arms(_network, node)
		if not incident.is_empty() and RoadIntersectionBuilder.needs_slab(node, incident):
			_enter(Rect2(node.get_position_2d(), Vector2.ZERO).grow(RoadIntersectionBuilder.MAX_APRON_REACH_M + 8.0), node.id, 1)


func _enter(area: Rect2, id: StringName, kind: int) -> void:
	var first := Vector2i((area.position / CELL_M).floor())
	var last := Vector2i((area.end / CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var key := Vector2i(x, z)
			if not _places.has(key):
				_places[key] = [[] as Array[StringName], [] as Array[StringName]]
			var list: Array[StringName] = _places[key][kind]
			if not list.has(id):
				list.append(id)


## The slab of a junction, {} for a node without one.
func _node(id: StringName) -> Dictionary:
	if _nodes.has(id):
		return _nodes[id]
	var out := {}
	var node := _network.get_road_node(id)
	var incident := StreetZones.arms(_network, node) if node != null else ([] as Array[RoadSegment])
	if not incident.is_empty() and RoadIntersectionBuilder.needs_slab(node, incident) \
			and not (incident.size() == 1 and RoadRoot.approach_direction(incident[0], node.position) != Vector3.ZERO):
		var shape := StreetZones.junction(node, incident)
		var pavement: PackedVector2Array = shape["pavement"]
		if pavement.size() >= 3:
			var y := node.position.y
			var head := {}
			var ground := RoadRoot.ground_sampler()
			if ground.is_valid():
				y = float(RoadIntersectionBuilder.surface_height(pavement, shape["sidewalk"], y, ground)["y"])
				head = RoadIntersectionBuilder.head_profile(node, incident, y, ground)
			out = {"head": head, "rect": StreetZones.bounds(shape["outline"]).grow(0.1), "pavement": pavement, "ring": shape["outline"],
				"y": y, "raise": maxf(y - node.position.y, 0.0), "reach": RoadIntersectionBuilder.apron_reach(node, incident),
				"print": hash([y, head])}
	elif is_joint(node, incident):
		var raise := joint_raise(node, incident, func(far: StringName) -> float: return _trim(_slab(far)), _network)
		var rect := Rect2(node.get_position_2d(), Vector2.ZERO)
		for arm in incident:
			rect = rect.merge(StreetZones.bounds(PathShape.flat(arm.control_points)).grow(arm.get_total_width() * 0.5))
			rect = rect.merge(_slab(arm.get_other_node_id(node.id)).get("rect", rect))
		out = {"rect": rect.grow(1.0), "pavement": PackedVector2Array(), "ring": PackedVector2Array(),
			"y": node.position.y + raise, "head": {}, "raise": raise, "reach": 0.0, "print": hash(raise)}
	_nodes[id] = out
	return out


## Whether a segment counts at joints and junctions; a path with a surface does not.
static func is_street(segment: RoadSegment) -> bool:
	return segment.profile == null or not segment.profile.is_surfaced()


## The same, but {} at a joint: two joints in a row must not ask each other.
func _slab(id: StringName) -> Dictionary:
	var node := _network.get_road_node(id)
	return {} if is_joint(node, StreetZones.arms(_network, node)) else _node(id)


## Where a street goes on in a second piece with no slab between them, such as where a path
## crosses it.
static func is_joint(node: RoadNode, arms: Array[RoadSegment]) -> bool:
	return arms.size() == 2 and arms.all(func(arm: RoadSegment) -> bool: return arm.profile != null and not arm.is_bridge) \
		and not RoadIntersectionBuilder.needs_slab(node, arms)


## How far both pieces have to be lifted at a joint to end at one height. Each is draped over
## the ground of its own samples alone, so on a slope they would end centimetres apart.
## `trim_of`: Callable(node id) -> how far a street is cut back there.
static func joint_raise(node: RoadNode, arms: Array[RoadSegment], trim_of: Callable, network: RoadNetwork = null) -> float:
	var ground := RoadRoot.ground_sampler()
	var top := node.position.y
	if not ground.is_valid():
		return 0.0
	for arm in arms:
		var first := arm.start_node_id == node.id
		var full := arm.get_length()
		var length := full
		if not arm.profile.is_path():
			length -= float(trim_of.call(arm.get_other_node_id(node.id)))
			# Close to a junction the slab may stand far above this place, or even cover it: the
			# joint then lies at most a gentle ramp below, never a step (BM11.8).
			if length < NEAR_SLAB_M:
				top = maxf(top, _slab_top(network if network != null else RoadService.get_network(), arm.get_other_node_id(node.id), ground) \
					- maxf(length, 0.0) * RAMP)
		if length <= RoadMeshBuilder.MIN_TRIMMED_LENGTH_M:
			continue
		var step := length / maxi(1, ceili(length / RoadMeshBuilder.SAMPLE_STEP_M))
		var positions := PackedVector3Array()
		var rights := PackedVector3Array()
		for at: float in ([0.0, step] if first else [full, full - step]):
			positions.append(arm.sample_point(at))
			var right := arm.sample_tangent(at).cross(Vector3.UP)
			rights.append(right.normalized() if right.length_squared() > 0.000001 else Vector3.RIGHT)
		RoadMeshBuilder.drape(positions, rights, arm.get_total_width(), ground)
		top = maxf(top, positions[0].y)
	return top - node.position.y


## The height of the slab at a node, -INF where there is none.
static func _slab_top(network: RoadNetwork, id: StringName, ground: Callable) -> float:
	var node := network.get_road_node(id) if network != null else null
	if node == null:
		return -INF
	var arms := StreetZones.arms(network, node)
	if arms.size() < 2 or not RoadIntersectionBuilder.needs_slab(node, arms):
		return -INF
	var shape := StreetZones.junction(node, arms)
	if (shape["pavement"] as PackedVector2Array).size() < 3:
		return -INF
	return float(RoadIntersectionBuilder.surface_height(shape["pavement"], shape["sidewalk"], node.position.y, ground)["y"])


## How far the ends of the streets at a node are lifted to clear the ground there.
func raise_at(node_id: StringName) -> float:
	return float(_node(node_id).get("raise", 0.0))


func _segment(id: StringName) -> Dictionary:
	if _segments.has(id):
		return _segments[id]
	var out := {}
	var segment := _network.get_segment(id)
	if segment != null and segment.profile != null:
		var start := _node(segment.start_node_id)
		var end := _node(segment.end_node_id)
		out = _tops(_network, segment, _trim(start), _trim(end), float(start.get("raise", 0.0)), float(end.get("raise", 0.0)))
	_segments[id] = out
	return out


static func _trim(node: Dictionary) -> float:
	return maxf(float(node.get("reach", 0.0)) - RoadRoot.APRON_OVERLAP_M, 0.0)


## The centre line of a road and its height, sample by sample as RoadMeshBuilder lays them.
## `tops` holds the line without the lift of a band; `bands` carry that, SURFACE_LIFT_M
## included; `parts` is for _nearest(). {} when the junctions at its ends pave all of it.
static func tops_of(segment: RoadSegment, trim_start := 0.0, trim_end := 0.0, raise_start := 0.0, raise_end := 0.0) -> Dictionary:
	return _tops(null, segment, trim_start, trim_end, raise_start, raise_end)


static func _tops(network: RoadNetwork, segment: RoadSegment, trim_start: float, trim_end: float,
		raise_start: float, raise_end: float) -> Dictionary:
	var length := segment.get_length() - trim_start - trim_end
	if length <= RoadMeshBuilder.MIN_TRIMMED_LENGTH_M:
		return {}
	var count := maxi(2, ceili(length / RoadMeshBuilder.SAMPLE_STEP_M) + 1)
	var positions := PackedVector3Array()
	var rights := PackedVector3Array()
	for i in count:
		var part := float(i) / (count - 1)
		var at := trim_start + length * part
		positions.append(segment.sample_point(at) + Vector3.UP * lerpf(raise_start, raise_end, part))
		var right := segment.sample_tangent(at).cross(Vector3.UP)
		rights.append(right.normalized() if right.length_squared() > 0.000001 else Vector3.RIGHT)
	RoadMeshBuilder.smooth_frames(segment, positions, rights)
	var rises := PackedFloat32Array()
	var step := length / (count - 1)
	if network != null:
		var crosses := RoadMeshBuilder.junction_samples(network, segment, trim_start, trim_end, rights)
		for i in count:
			rises.append(RoadMeshBuilder.walk_rise(crosses, segment.uv_origin_m + trim_start + step * i))
	var total := segment.get_total_width()
	var ground := RoadRoot.ground_sampler()
	var floors := PackedFloat32Array()
	if ground.is_valid():
		RoadMeshBuilder.drape(positions, rights, total, ground, floors)
	RoadMeshBuilder.SlabJoin.ease_ends(network, segment, positions, step, [trim_start, trim_end], [raise_start, raise_end], floors)
	var line := PathShape.flat(positions)
	var tops := PackedFloat32Array()
	for position in positions:
		tops.append(position.y)
	var bands: Array[Dictionary] = []
	for band in segment.profile.get_bands():
		bands.append({"kind": band.kind, "a": band["a"], "b": band["b"], "surface": band["surface"],
			"lift": float(band["lift"]) + RoadMeshBuilder.SURFACE_LIFT_M})
	return {"rect": StreetZones.bounds(line).grow(total * 0.5 + 0.1), "line": line, "tops": tops, "bands": bands, "half": total * 0.5, "parts": {},
		"rises": rises, "start": trim_start, "step": step, "print": hash([tops, rises, segment.profile.signature()])}
