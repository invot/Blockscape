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
## A garden path ends at the outer edge of the sidewalk in a road node of its own, so that no
## street is split for it (BM5.1). There is no shared node to join it by: its end is tied to
## the curb line it touches, to the samples on both sides of it (BM6.2). A garden path that
## reaches no sidewalk is no place to start a walk from, see nearest_node_id().
##
## Stable ids: a node's integer id is allocated once per (curb line, sample index)
## and kept in `_ids_by_group` across rebuilds. So a road edit that leaves an
## unchanged segment alone also leaves every one of its sidewalk node ids alone.
## The public API speaks the string key "<segment_id>|<tag>|<index>" through
## get_node_id_for_key() / get_key_for_node_id(); the key string is formatted on
## demand, never per point during a build.
##
## Cost (FU4): a district-sized rebuild was 33 ms against a 16 ms frame budget, and
## ~21 ms of it was this build. The cost was not AStar3D (measured: 1.6 ms for 5,808
## points / 8,688 edges) but per-point bookkeeping: a formatted key String and a
## dictionary write per point (~5.3 ms), a prune pass that walked every key
## (~4.7 ms), and one curve sample per curb instead of one per cross-section
## (~2.5 ms wasted). This version keeps one transform per sample for both curbs,
## allocates ids through packed per-curb arrays, and prunes per curb line. The
## AStar3D points, their positions and their insertion order are unchanged, so
## every route is the same route (proved by tests/test_mobility.gd and the FU4
## before/after route dump).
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
## An end of a surfaced path this far off the outer edge of a sidewalk still touches it.
const GARDEN_GAP_M := 0.6
## Cells for finding those ends, larger than the step between two samples.
const GARDEN_CELL_M := 8.0
const TAG_LEFT := "L"
const TAG_RIGHT := "R"
const TAG_PATH := "P"
## A point's position in the build is kept as one int: "curb line ordinal << bits |
## sample index". 20 bits is 1,048,575 samples, i.e. a 4,000 km curb line at 4 m.
const SLOT_INDEX_BITS := 20
const SLOT_INDEX_MASK := (1 << SLOT_INDEX_BITS) - 1

var _astar := AStar3D.new()
## Curb line key "<segment_id>|<tag>" -> the stable point id of every sample index.
## This table survives a rebuild; that is what makes an id stable.
var _ids_by_group: Dictionary = {} ## String -> PackedInt64Array
## Point id -> row in the three parallel arrays below.
var _index_by_id: Dictionary = {} ## int -> int
var _positions := PackedVector3Array()
var _ids_by_index := PackedInt64Array()
## id -> (curb line ordinal << SLOT_INDEX_BITS) | sample index, built on the first
## get_key_for_node_id() call only: a diagnostic accessor must not cost the rebuild a
## shift and an append per point.
var _slot_by_id: Dictionary = {} ## int -> int
var _slot_map_ready := false
var _group_keys := PackedStringArray() ## curb line ordinal -> key, this build only
var _tags_by_segment: Dictionary = {} ## StringName -> PackedStringArray, this build only
var _loose: Dictionary = {} ## point ids of garden paths that lead to no sidewalk, this build
var _walk_lines: Array[Dictionary] = [] ## this build, see get_walk_lines()
var _walk_nodes: Dictionary = {}
var _next_id := 1
var _edge_count := 0
var _revision := 0


## Rebuild the whole graph from the road graph. Idempotent and cheap; called on
## EventBus.road_network_changed. Untouched segments keep every node id.
func build(nodes: Array[RoadNode], segments: Array[RoadSegment]) -> void:
	# A* grows its point and edge tables as it goes and a district-sized graph pays
	# for that on every rebuild. The estimate is coarse on purpose; under-reserving
	# only means one more grow.
	_astar.clear()
	_astar.reserve_space(maxi(segments.size(), 1) * 24)
	_index_by_id.clear()
	_positions.clear()
	_ids_by_index.clear()
	_slot_by_id.clear()
	_slot_map_ready = false
	_group_keys.clear()
	_tags_by_segment.clear()
	_edge_count = 0
	_loose.clear()
	# New containers: whoever draws people may still read the last ones on a worker.
	_walk_lines = []
	_walk_nodes = {}
	for node in nodes:
		_walk_nodes[node.id] = Vector3(node.position.x, node.position.z, node.turnaround_m)
	var gardens: Array[RoadSegment] = []
	var curbs: Array[Dictionary] = [] ## {ids, points, reach} per sidewalk
	var live_counts: Dictionary = {} ## curb line key -> samples built this pass
	var group_ordinals: Dictionary = {} ## curb line key -> ordinal, this pass
	var endpoints: Dictionary = {} ## StringName road-node id -> Array[Dictionary]
	var sides_by_profile: Dictionary = {} ## int (profile instance) -> Array[Dictionary]
	var dense := 0
	for raw in segments:
		var segment: RoadSegment = raw
		if segment == null or segment.profile == null:
			continue
		var length := segment.get_length()
		if length < MIN_SEGMENT_LENGTH_M:
			continue
		var sides := _walkable_sides_cached(segment.profile, sides_by_profile)
		if sides.is_empty():
			continue
		var count := maxi(2, int(ceil(length / SAMPLE_STEP_M)) + 1)
		# One sample per cross-section, shared by both curbs: the two sides differ
		# only in their lateral offset, so one sample_baked_with_rotation() serves
		# both (FU4 — the build used to sample the same distance twice).
		var lateral_a := float(sides[0]["offset"])
		var lateral_b := lateral_a
		if sides.size() > 1:
			lateral_b = float(sides[1]["offset"])
		var first_points := PackedVector3Array()
		var second_points := PackedVector3Array()
		# The segment's own sample_transform() re-checks its length on every call. Here
		# the length is already known and the segment is longer than
		# MIN_SEGMENT_LENGTH_M, so the bake is sampled directly: the same value, one
		# engine call less per point (FU4).
		var curve := segment.get_curve()
		# A path with a surface has no curb: people walk on what is drawn there (BM5.1).
		var on_ground := segment.profile.is_surfaced() and not segment.is_bridge
		for i in count:
			var distance := length * float(i) / float(count - 1)
			var sample := curve.sample_baked_with_rotation(distance)
			var tangent := -sample.basis.z
			if tangent.length_squared() <= 0.000001:
				tangent = Vector3.FORWARD
			tangent = tangent.normalized()
			var right := tangent.cross(Vector3.UP)
			if right.length_squared() <= 0.000001:
				right = Vector3.RIGHT
			else:
				right = right.normalized()
			var first := sample.origin + right * lateral_a
			if on_ground:
				first.y = TerrainService.get_surface_height_at(first.x, first.z)
			else:
				first.y += CURB_RISE_M
			first_points.append(first)
			if sides.size() > 1:
				var second := sample.origin + right * lateral_b
				second.y += CURB_RISE_M
				second_points.append(second)
		var tags := PackedStringArray()
		for side_index in sides.size():
			var tag: String = sides[side_index]["tag"]
			tags.append(tag)
			var group_key := "%s%s%s" % [String(segment.id), KEY_SEPARATOR, tag]
			var ordinal := _group_ordinal(group_key, group_ordinals)
			var ids := _grow_group(group_key, count)
			var points := first_points if side_index == 0 else second_points
			var previous_id := -1
			for i in count:
				var point_id := int(ids[i])
				_astar.add_point(point_id, points[i])
				_index_by_id[point_id] = dense + i
				if previous_id >= 0:
					_connect(previous_id, point_id)
				previous_id = point_id
			_positions.append_array(points)
			_ids_by_index.append_array(ids)
			dense += count
			live_counts[group_key] = count
			_walk_lines.append({"points": points, "offset": lateral_a if side_index == 0 else lateral_b,
				"half": segment.get_total_width() * 0.5 if tag == TAG_PATH else float(sides[side_index]["width"]) * 0.5,
				"segment": segment.id, "tag": tag, "from": segment.start_node_id, "to": segment.end_node_id, "lot": segment.lot_id})
			if tag != TAG_PATH:
				curbs.append({"ids": ids, "points": points, "reach": float(sides[side_index]["width"]) * 0.5 + GARDEN_GAP_M})
			_record_endpoint(endpoints, segment.start_node_id, ids[0], segment.id, tag)
			_record_endpoint(endpoints, segment.end_node_id, ids[count - 1], segment.id, tag)
			_tags_by_segment[segment.id] = tags
		if on_ground:
			gardens.append(segment)
	for node_id in endpoints.keys():
		_join_endpoints(endpoints[node_id])
	_join_gardens(gardens, curbs, endpoints)
	_prune(live_counts)
	_revision += 1


# --- queries ----------------------------------------------------------------

func has_graph() -> bool:
	return not _ids_by_index.is_empty()


func get_point_count() -> int:
	return _astar.get_point_count()


func get_edge_count() -> int:
	return _edge_count


func get_revision() -> int:
	return _revision


func is_empty() -> bool:
	return _ids_by_index.is_empty()


func get_node_position(point_id: int) -> Vector3:
	var raw: Variant = _index_by_id.get(point_id)
	if raw == null:
		return Vector3.ZERO
	return _positions[int(raw)]


## What WalkNet draws people on (BM6.2b): one row per walkable line of this build, {points,
## offset and half width of the band, segment, tag, from, to, lot}. For reading only; a rebuild
## makes new rows and leaves the old ones as they are.
func get_walk_lines() -> Array[Dictionary]:
	return _walk_lines


## The road nodes of this build: id -> Vector3(x, z, radius of the turning head or 0).
func get_walk_nodes() -> Dictionary:
	return _walk_nodes


## The integer A* id for a stable key, or -1 when that key was never built.
## The key is parsed on demand, which is why a build never formats one.
func get_node_id_for_key(key: String) -> int:
	var split := key.rfind(KEY_SEPARATOR)
	if split <= 0:
		return -1
	var index_text := key.substr(split + 1)
	if not index_text.is_valid_int():
		return -1
	var raw: Variant = _ids_by_group.get(key.substr(0, split))
	if raw == null:
		return -1
	var ids: PackedInt64Array = raw
	var at := index_text.to_int()
	if at < 0 or at >= ids.size():
		return -1
	return int(ids[at])


func get_key_for_node_id(point_id: int) -> String:
	if not _index_by_id.has(point_id):
		return ""
	if not _slot_map_ready:
		_build_slot_map()
	var raw: Variant = _slot_by_id.get(point_id)
	if raw == null:
		return ""
	var slot := int(raw)
	var ordinal := slot >> SLOT_INDEX_BITS
	if ordinal < 0 or ordinal >= _group_keys.size():
		return ""
	return "%s%s%d" % [_group_keys[ordinal], KEY_SEPARATOR, slot & SLOT_INDEX_MASK]


## Every point id that belongs to one segment, in build order (left curb first,
## then right; a lane-less path has one curb). Empty for an unknown segment.
func get_segment_node_ids(segment_id: StringName) -> PackedInt64Array:
	var out := PackedInt64Array()
	var raw_tags: Variant = _tags_by_segment.get(segment_id)
	if raw_tags == null:
		return out
	var tags: PackedStringArray = raw_tags
	for tag in tags:
		var raw: Variant = _ids_by_group.get("%s%s%s" % [String(segment_id), KEY_SEPARATOR, tag])
		if raw == null:
			continue
		var ids: PackedInt64Array = raw
		out.append_array(ids)
	return out


func get_node_ids() -> PackedInt64Array:
	return _ids_by_index.duplicate()


## Are two points joined by one A* edge? Used by the path-length test to prove the
## returned polyline is a chain of real graph edges, not a straight-line shortcut.
func are_connected(a_id: int, b_id: int) -> bool:
	if a_id < 0 or b_id < 0:
		return false
	if not _index_by_id.has(a_id) or not _index_by_id.has(b_id):
		return false
	return _astar.are_points_connected(a_id, b_id, true)


## Nearest graph point to a plan position, or -1 for an empty graph. A garden path that leads
## nowhere is passed over: whoever stands there walks across the lawn to the next way out.
func nearest_node_id(xz: Vector2) -> int:
	var best_id := -1
	var best_distance := INF
	var any_loose := not _loose.is_empty()
	var count := _positions.size()
	for index in count:
		var point: Vector3 = _positions[index]
		var dx := xz.x - point.x
		var dz := xz.y - point.z
		var distance := dx * dx + dz * dz
		if distance < best_distance and not (any_loose and _loose.has(int(_ids_by_index[index]))):
			best_distance = distance
			best_id = int(_ids_by_index[index])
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

## _walkable_sides() behind a per-profile cache: a district shares a few profiles
## across hundreds of segments, and the width maths is the same for each.
func _walkable_sides_cached(profile: RoadProfile, cache: Dictionary) -> Array[Dictionary]:
	var key := profile.get_instance_id()
	var raw: Variant = cache.get(key)
	if raw != null:
		var cached: Array[Dictionary] = raw
		return cached
	var sides := _walkable_sides(profile)
	cache[key] = sides
	return sides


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
		out.append({"tag": TAG_LEFT, "offset": -(half - profile.sidewalk_l * 0.5), "width": profile.sidewalk_l})
	if profile.sidewalk_r > MIN_SIDEWALK_M:
		out.append({"tag": TAG_RIGHT, "offset": half - profile.sidewalk_r * 0.5, "width": profile.sidewalk_r})
	return out


## The stable ids of one curb line, cut or grown to `count` samples. An id is
## allocated once per (curb line, sample index) and reused by every later build — the
## same guarantee the old key -> id table gave, at one array append per point instead
## of a formatted String plus two dictionary writes.
func _grow_group(group_key: String, count: int) -> PackedInt64Array:
	var raw: Variant = _ids_by_group.get(group_key)
	var ids := PackedInt64Array()
	if raw != null:
		ids = raw
	if ids.size() == count:
		return ids
	ids = ids.duplicate()
	if ids.size() > count:
		ids.resize(count)
	while ids.size() < count:
		ids.append(_next_id)
		_next_id += 1
	_ids_by_group[group_key] = ids
	return ids


## Point id -> packed (curb line, sample index). Built on demand, once per build.
func _build_slot_map() -> void:
	_slot_by_id.clear()
	for ordinal in _group_keys.size():
		var raw: Variant = _ids_by_group.get(_group_keys[ordinal])
		if raw == null:
			continue
		var ids: PackedInt64Array = raw
		for i in ids.size():
			_slot_by_id[int(ids[i])] = (ordinal << SLOT_INDEX_BITS) | i
	_slot_map_ready = true


func _group_ordinal(group_key: String, cache: Dictionary) -> int:
	var raw: Variant = cache.get(group_key)
	if raw != null:
		return int(raw)
	var ordinal := _group_keys.size()
	_group_keys.append(group_key)
	cache[group_key] = ordinal
	return ordinal


## Add one A* edge. There is no are_points_connected() guard: every pair is offered
## exactly once, either two consecutive samples of one curb or two curb ends of one
## road node, so the guard was 8,700 engine calls per district build to reject a
## duplicate that cannot occur (FU4). A duplicate edge would double a neighbour in
## A*, so the route tests fail loudly if that assumption is ever wrong.
func _connect(a_id: int, b_id: int) -> void:
	if a_id == b_id:
		return
	_astar.connect_points(a_id, b_id, true)
	_edge_count += 1


## One endpoint record, as three parallel arrays rather than a Dictionary per record
## (a district has four per segment, and the allocation showed up in the build — FU4).
func _record_endpoint(
	endpoints: Dictionary, node_id: StringName, point_id: int, segment_id: StringName, tag: String
) -> void:
	if node_id.is_empty() or point_id < 0:
		return
	var entry: Array = endpoints.get(node_id, [])
	if entry.is_empty():
		var segment_list: Array[StringName] = []
		entry = [PackedInt64Array(), segment_list, PackedStringArray()]
		endpoints[node_id] = entry
	var ids: PackedInt64Array = entry[0]
	ids.append(point_id)
	entry[0] = ids
	var segments: Array[StringName] = entry[1]
	segments.append(segment_id)
	entry[1] = segments
	var tags: PackedStringArray = entry[2]
	tags.append(tag)
	entry[2] = tags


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
func _join_endpoints(entry: Array) -> void:
	if entry.is_empty():
		return
	var ids: PackedInt64Array = entry[0]
	var segment_of: Array[StringName] = entry[1]
	var tag_of: PackedStringArray = entry[2]
	var count := ids.size()
	var distinct: Dictionary = {}
	for segment_id in segment_of:
		distinct[segment_id] = true
	var junction := distinct.size() >= JUNCTION_MIN_DEGREE
	for a in count:
		var id_a := int(ids[a])
		var segment_a: StringName = segment_of[a]
		var tag_a := tag_of[a]
		for b in range(a + 1, count):
			var id_b := int(ids[b])
			if id_a == id_b:
				continue
			if not junction:
				if segment_a == segment_of[b]:
					continue
				if tag_a != tag_of[b]:
					continue
			_connect(id_a, id_b)


## Tie the ends of the surfaced paths to the sidewalks they touch, then find the garden paths
## that lead to none. Without such paths this costs nothing.
func _join_gardens(paths: Array[RoadSegment], curbs: Array[Dictionary], endpoints: Dictionary) -> void:
	if paths.is_empty():
		return
	var tips: Array[Dictionary] = [] ## {id, at, path, distance, a, b}
	var cells: Dictionary = {} ## Vector2i -> Array[Dictionary]
	for segment in paths:
		for first: bool in [true, false]:
			var entry: Array = endpoints.get(segment.start_node_id if first else segment.end_node_id, [])
			# On a street node the ordinary rule has joined it already.
			if entry.is_empty() or (entry[2] as PackedStringArray).has(TAG_LEFT) or (entry[2] as PackedStringArray).has(TAG_RIGHT):
				continue
			var ids: PackedInt64Array = _ids_by_group["%s%s%s" % [String(segment.id), KEY_SEPARATOR, TAG_PATH]]
			var id := int(ids[0 if first else ids.size() - 1])
			var spot := get_node_position(id)
			var tip := {"id": id, "at": Vector2(spot.x, spot.z), "path": segment.id, "distance": INF, "a": -1, "b": -1}
			tips.append(tip)
			var cell := Vector2i(floori(spot.x / GARDEN_CELL_M), floori(spot.z / GARDEN_CELL_M))
			for x in range(-1, 2):
				for z in range(-1, 2):
					var near: Array = cells.get_or_add(cell + Vector2i(x, z), [])
					near.append(tip)
	if not cells.is_empty():
		for curb in curbs:
			var points: PackedVector3Array = curb["points"]
			for i in points.size() - 1:
				var from := points[i]
				var near: Variant = cells.get(Vector2i(floori(from.x / GARDEN_CELL_M), floori(from.z / GARDEN_CELL_M)))
				if near == null:
					continue
				var a := Vector2(from.x, from.z)
				var b := Vector2(points[i + 1].x, points[i + 1].z)
				for tip: Dictionary in near:
					var at: Vector2 = tip["at"]
					var distance := at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))
					if distance <= float(curb["reach"]) and distance < float(tip["distance"]):
						tip["distance"] = distance
						tip["a"] = int(curb["ids"][i])
						tip["b"] = int(curb["ids"][i + 1])
	var open: Array[StringName] = [] ## paths to walk on from, starting at the sidewalks
	for tip in tips:
		if int(tip["a"]) >= 0:
			_connect(int(tip["id"]), int(tip["a"]))
			_connect(int(tip["id"]), int(tip["b"]))
			open.append(tip["path"])
	_find_loose(paths, open, endpoints)


## Garden paths from which no walk leads to a sidewalk or a public path.
func _find_loose(paths: Array[RoadSegment], open: Array[StringName], endpoints: Dictionary) -> void:
	var by_id: Dictionary = {}
	for segment in paths:
		if segment.is_private():
			by_id[segment.id] = segment
	for id: StringName in by_id:
		for node_id: StringName in [by_id[id].start_node_id, by_id[id].end_node_id]:
			if (endpoints[node_id][1] as Array[StringName]).any(func(other: StringName) -> bool: return not by_id.has(other)):
				open.append(id)
	var reached: Dictionary = {}
	while not open.is_empty():
		var id: StringName = open.pop_back()
		if reached.has(id) or not by_id.has(id):
			continue
		reached[id] = true
		for node_id: StringName in [by_id[id].start_node_id, by_id[id].end_node_id]:
			open.append_array(endpoints[node_id][1] as Array[StringName])
	for id: StringName in by_id:
		if not reached.has(id):
			for point_id in get_segment_node_ids(id):
				_loose[int(point_id)] = true


## Forget curb lines that no longer exist, so a deleted segment does not keep its
## ints reserved forever, and drop the samples a shortened segment no longer has.
## Live ids keep their numbers, which is the stability guarantee. This walks one
## entry per curb line (a few hundred), not one per point (FU4: that walk was
## 4.7 ms of the 21 ms build).
func _prune(live_counts: Dictionary) -> void:
	for raw_key in _ids_by_group.keys():
		var group_key := String(raw_key)
		var live := int(live_counts.get(group_key, 0))
		if live <= 0:
			_ids_by_group.erase(group_key)
			continue
		var ids: PackedInt64Array = _ids_by_group[group_key]
		if ids.size() > live:
			_ids_by_group[group_key] = ids.slice(0, live)
