class_name SidewalkGraph
extends RefCounted
## AStar3D over the walkable curb lines of the road network (P3.3 item 1).
## Built from road cross-sections, never from the mesh: each drivable segment
## contributes one polyline per sidewalk, offset to the middle of its sidewalk band.
## Lane-less profiles (WALKWAY/BIKE) contribute a single centreline.
##
## Connectivity:
## - consecutive samples on one curb are edges (weight = straight-line distance);
## - curb ends that meet at the same road node are joined there, with no distance
##   limit. Records are keyed by the road-node id and by the side they sit on, so the
##   join does not depend on the cross-section width: a Street, an Avenue and a
##   Boulevard all connect (P3.3 fix B1 — a fixed 16 m radius left every Avenue and
##   Boulevard junction disconnected);
## - at a junction of three or more roads every pair of curb ends joins: the corners,
##   and the two sides of one segment, which is the crossing;
## - anywhere else only the same side of two different segments joins (left to left,
##   right to right), so a curb continues through a bend or a mid-span split and the
##   asphalt is never crossed there (crosswalks and signals are 0.2, docs/04 C18).
##
## Stable ids: a node's integer id comes from its key "<segment_id>|<tag>|<index>",
## and the key -> id table survives a rebuild. So a road edit that leaves an
## unchanged segment alone also leaves every one of its sidewalk node ids alone.
## A* point ids are ints; the public API speaks StringName ids through
## get_node_id_for_key() and the position map.
##
## Null-safe: no segments means an empty graph and every query answers its
## documented empty value, never an error.

## Arc-length spacing of the samples that become path nodes.
const SAMPLE_STEP_M := 4.0
## A segment shorter than this is skipped: its two curb endpoints would coincide.
const MIN_SEGMENT_LENGTH_M := 0.5
## Sidewalks narrower than this are decoration, not a path.
const MIN_SIDEWALK_M := 0.05
## Walkers stand on the sidewalk surface, which the mesh lifts by the curb rise.
const CURB_RISE_M := RoadProfile.CURB_RISE
## Three or more segments at one node is a junction: only there may the two sides
## of one street be joined, because that join is a crossing.
const JUNCTION_MIN_DEGREE := 3
const KEY_SEPARATOR := "|"
const TAG_LEFT := "L"
const TAG_RIGHT := "R"
const TAG_PATH := "P"

var _astar := AStar3D.new()
var _id_by_key: Dictionary = {} ## String -> int
var _key_by_id: Dictionary = {} ## int -> String
var _position_by_id: Dictionary = {} ## int -> Vector3
var _keys_by_segment: Dictionary = {} ## StringName -> PackedInt64Array
var _next_id := 1
var _edge_count := 0
var _revision := 0


## Rebuild the whole graph from the road graph. Idempotent and cheap; called on
## EventBus.road_network_changed. Untouched segments keep every node id.
func build(nodes: Array[RoadNode], segments: Array[RoadSegment]) -> void:
	# Reserve before inserting: A* grows its point and edge tables as it goes, and a
	# district-sized graph pays for that on every rebuild. The estimate is coarse on
	# purpose; under-reserving only means one more grow.
	_astar.reserve_space(maxi(segments.size(), 1) * 24)
	_astar.clear()
	_position_by_id.clear()
	_keys_by_segment.clear()
	_edge_count = 0
	var live: Dictionary = {}
	var endpoints: Dictionary = {} ## StringName road-node id -> Array[int] point ids
	for raw in segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null:
			continue
		var length := segment.get_length()
		if length < MIN_SEGMENT_LENGTH_M:
			continue
		var sides := _walkable_sides(segment.profile)
		if sides.is_empty():
			continue
		var count := maxi(2, int(ceil(length / SAMPLE_STEP_M)) + 1)
		for side_entry in sides:
			var tag: String = side_entry["tag"]
			var lateral := float(side_entry["offset"])
			var ids := PackedInt64Array()
			var previous_id := -1
			for i in count:
				var distance := length * float(i) / float(count - 1)
				var world := _curb_point(segment, distance, lateral)
				var key := "%s%s%s%s%d" % [String(segment.id), KEY_SEPARATOR, tag, KEY_SEPARATOR, i]
				var point_id := _ensure_id(key)
				live[key] = true
				_astar.add_point(point_id, world)
				_position_by_id[point_id] = world
				ids.append(point_id)
				if previous_id >= 0:
					_connect(previous_id, point_id)
				previous_id = point_id
			var bucket: PackedInt64Array = _keys_by_segment.get(segment.id, PackedInt64Array())
			bucket.append_array(ids)
			_keys_by_segment[segment.id] = bucket
			_record_endpoint(endpoints, segment.start_node_id, ids[0], segment.id, tag)
			_record_endpoint(endpoints, segment.end_node_id, ids[ids.size() - 1], segment.id, tag)
	for node_id in endpoints.keys():
		_join_endpoints(endpoints[node_id])
	_prune(live)
	_revision += 1


# --- queries ----------------------------------------------------------------

func has_graph() -> bool:
	return not _position_by_id.is_empty()


func get_point_count() -> int:
	return _astar.get_point_count()


func get_edge_count() -> int:
	return _edge_count


func get_revision() -> int:
	return _revision


func is_empty() -> bool:
	return _position_by_id.is_empty()


func get_node_position(point_id: int) -> Vector3:
	var raw: Variant = _position_by_id.get(point_id)
	if raw == null:
		return Vector3.ZERO
	return raw


## The integer A* id for a stable key, or -1 when that key was never built.
func get_node_id_for_key(key: String) -> int:
	return int(_id_by_key.get(key, -1))


func get_key_for_node_id(point_id: int) -> String:
	return String(_key_by_id.get(point_id, ""))


## Every point id that belongs to one segment, in build order (left curb first,
## then right; a lane-less path has one curb). Empty for an unknown segment.
func get_segment_node_ids(segment_id: StringName) -> PackedInt64Array:
	var raw: Variant = _keys_by_segment.get(segment_id)
	if raw == null:
		return PackedInt64Array()
	var source: PackedInt64Array = raw
	return source.duplicate()


func get_node_ids() -> PackedInt64Array:
	return PackedInt64Array(_position_by_id.keys())


## Are two points joined by one A* edge? Used by the path-length test to prove the
## returned polyline is a chain of real graph edges, not a straight-line shortcut.
func are_connected(a_id: int, b_id: int) -> bool:
	if a_id < 0 or b_id < 0:
		return false
	if not _astar.has_point(a_id) or not _astar.has_point(b_id):
		return false
	return _astar.are_points_connected(a_id, b_id, true)


## Nearest graph point to a plan position, or -1 for an empty graph.
func nearest_node_id(xz: Vector2) -> int:
	var best_id := -1
	var best_distance := INF
	for raw_id in _position_by_id.keys():
		var point: Vector3 = _position_by_id[raw_id]
		var distance := xz.distance_squared_to(Vector2(point.x, point.z))
		if distance < best_distance:
			best_distance = distance
			best_id = int(raw_id)
	return best_id


## Ids of the shortest walk between the two nearest graph points. Empty when
## either point cannot be snapped or the two curbs are not connected.
func find_path_ids(from_xz: Vector2, to_xz: Vector2) -> PackedInt64Array:
	var from_id := nearest_node_id(from_xz)
	var to_id := nearest_node_id(to_xz)
	if from_id < 0 or to_id < 0:
		return PackedInt64Array()
	if from_id == to_id:
		return PackedInt64Array([from_id])
	return _astar.get_id_path(from_id, to_id)


## World-space polyline of the shortest walk. The ends are snapped to graph
## points, so the length is exactly the sum of the edge lengths the route uses.
## Empty PackedVector3Array when the points are not connected.
func find_path(from_xz: Vector2, to_xz: Vector2) -> PackedVector3Array:
	var ids := find_path_ids(from_xz, to_xz)
	if ids.is_empty():
		return PackedVector3Array()
	var out := PackedVector3Array()
	for raw_id in ids:
		out.append(get_node_position(int(raw_id)))
	return out


## Length of a polyline, metres. The same sum A* used as its edge weights.
static func polyline_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i].distance_to(points[i - 1])
	return total


# --- internals --------------------------------------------------------------

## One entry per walkable line on this profile: {tag, lateral offset in metres}.
## Left is the negative-lateral side of the segment's travel direction, matching
## RoadProfile.get_bands().
func _walkable_sides(profile: RoadProfile) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if profile.is_path():
		if profile.get_total_width() < MIN_SIDEWALK_M * 2.0:
			return out
		out.append({"tag": TAG_PATH, "offset": 0.0})
		return out
	var half := profile.get_total_width() * 0.5
	if profile.sidewalk_l > MIN_SIDEWALK_M:
		out.append({"tag": TAG_LEFT, "offset": -(half - profile.sidewalk_l * 0.5)})
	if profile.sidewalk_r > MIN_SIDEWALK_M:
		out.append({"tag": TAG_RIGHT, "offset": half - profile.sidewalk_r * 0.5})
	return out


## World point in the middle of one sidewalk band, lifted to the walking surface.
## One `sample_transform()` gives both the point and the tangent, so the curve is
## sampled once per node instead of twice (P3.3 fix B2: the sidewalk build is the
## remaining cost of a rebuild at district size).
func _curb_point(segment: RoadSegment, distance: float, lateral: float) -> Vector3:
	var sample := segment.sample_transform(distance)
	var tangent := -sample.basis.z
	if tangent.length_squared() <= 0.000001:
		tangent = Vector3.FORWARD
	tangent = tangent.normalized()
	var right := tangent.cross(Vector3.UP)
	if right.length_squared() <= 0.000001:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var world := sample.origin + right * lateral
	world.y += CURB_RISE_M
	return world


func _ensure_id(key: String) -> int:
	var existing: Variant = _id_by_key.get(key)
	if existing != null:
		return int(existing)
	var point_id := _next_id
	_next_id += 1
	_id_by_key[key] = point_id
	_key_by_id[point_id] = key
	return point_id


func _connect(a_id: int, b_id: int) -> void:
	if a_id == b_id:
		return
	if _astar.are_points_connected(a_id, b_id, true):
		return
	_astar.connect_points(a_id, b_id, true)
	_edge_count += 1


func _record_endpoint(
	endpoints: Dictionary, node_id: StringName, point_id: int, segment_id: StringName, tag: String
) -> void:
	if node_id.is_empty() or point_id < 0:
		return
	if not endpoints.has(node_id):
		endpoints[node_id] = []
	var bucket: Array = endpoints[node_id]
	bucket.append({"id": point_id, "segment": segment_id, "tag": tag})


## Join the curb ends that meet at one road node. This is the "connected at
## crossings" rule. Records are bucketed by the road-node id, so no distance test is
## needed and the widest profile joins exactly like the narrowest.
##
## At a junction of three or more segments every pair joins: different segments at
## the corners, and the two curbs of one segment, which is the crossing. Everywhere
## else only the same side of two different segments joins, so a curb line continues
## through a bend or a split and a mid-span node never becomes a place to wander
## across the asphalt. The distance test this replaces (<= 16 m) held only while the
## widest profile put its curbs inside that radius: at Avenue (17.6 m apart) the two
## sides of one road never joined, and at Boulevard (28.6 m) nothing joined at all
## (B1).
func _join_endpoints(records: Array) -> void:
	var segments: Dictionary = {}
	for record in records:
		segments[record["segment"]] = true
	var junction := segments.size() >= JUNCTION_MIN_DEGREE
	for a in records.size():
		for b in range(a + 1, records.size()):
			var first: Dictionary = records[a]
			var second: Dictionary = records[b]
			var id_a := int(first["id"])
			var id_b := int(second["id"])
			if id_a == id_b:
				continue
			if not junction:
				if first["segment"] == second["segment"]:
					continue
				if String(first["tag"]) != String(second["tag"]):
					continue
			_connect(id_a, id_b)


## Forget keys that no longer exist, so a deleted segment does not keep its ints
## reserved forever. Live keys keep their ids, which is the stability guarantee.
func _prune(live: Dictionary) -> void:
	var dead: Array = []
	for raw_key in _id_by_key.keys():
		if not live.has(raw_key):
			dead.append(raw_key)
	for raw_key in dead:
		var point_id := int(_id_by_key[raw_key])
		_id_by_key.erase(raw_key)
		_key_by_id.erase(point_id)
		_position_by_id.erase(point_id)
