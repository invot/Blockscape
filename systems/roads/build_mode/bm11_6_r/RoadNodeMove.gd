class_name RoadNodeMove
extends RefCounted
## Moving a node that several roads share, or the end of a curved road (BM11.6). The roads keep
## their ids and follow the node: straight ones stay straight, curves keep their shape.
## The loose end of a straight road is still RoadNetwork.plan_placement()'s, because it may
## join other roads.
##
## plan() is the one answer for the picture, the price and the command.

## A community's lots start this close to their street.
const COMMUNITY_REACH_M := 1.0
const KEPT: Array[String] = ["id", "start_node_id", "end_node_id", "is_curve", "profile", "path_id", "lot_id", "widths", "handles",
	"lane_markings", "speed_limit_kph", "curve_version", "curve_corners", "lane_edits"]
const TEXT_BRIDGE := "A bridge ends here. Bulldoze the bridge first, then move the road."
const TEXT_PATH := "Paths have their own tool. Pick Paths to change this one."
const TEXT_PATH_JOINS := "A path joins the road here. Erase the path first, then move the road."
const TEXT_DRIVEWAYS := "This road has driveways. Disconnect them before moving the road."
const TEXT_COMMUNITY := "This street belongs to a community. Revise the community to edit it."
const TEXT_LANES := "This would cut off an added lane. Keep the road longer."
const TEXT_CROSSES := "This would run into another road. Stop short of it, or draw a new road there."

var network: RoadNetwork = null
var node_id: StringName = &""
var revision := -1

var _segments: Array[RoadSegment] = []
var _far: Array[RoadNode] = []
var _origin := Vector3.ZERO
var _old_cents := 0
## A copy of the graph in which the roads already follow, for the frontage rule.
var _after: RoadNetwork = null
## The roads some building needs; only these are asked about while the node moves.
var _needed: Array[RoadSegment] = []


## Why this node can't move; empty when it can. `owners` names the built road a piece of a road
## plan was cut from; `live` says that the graph is the district's, or a plan for it.
static func locked(graph: RoadNetwork, node: RoadNode, live: bool, owners := {}) -> String:
	var loose := is_loose(graph, node)
	for id in node.segment_ids:
		var segment := graph.get_segment(id)
		if segment == null or segment.profile == null:
			continue
		if segment.is_bridge:
			return TEXT_BRIDGE
		if segment.profile.is_path() and not loose:
			return TEXT_PATH if node.segment_ids.size() == 1 else TEXT_PATH_JOINS
	for id in node.segment_ids:
		if live and not RoadService.get_curb_cuts_for_segment(owners.get(id, id)).is_empty():
			return TEXT_DRIVEWAYS
		if live and _serves_community(graph.get_segment(id)):
			return TEXT_COMMUNITY
	return ""


static func _serves_community(road: RoadSegment) -> bool:
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if road == null or parcels == null:
		return false
	for piece in outlines(road, COMMUNITY_REACH_M):
		for lot in parcels.parcels_intersecting_polygon(piece):
			if lot.is_community_lot():
				return true
	return false


## The ground a road covers, `more` metres wider to each side.
static func outlines(road: RoadSegment, more := 0.0, ends := Geometry2D.END_BUTT) -> Array[PackedVector2Array]:
	var line := Geom2D.resample_polyline(road.get_plan_polyline(), 2.0)
	return Geometry2D.offset_polyline(line, road.get_total_width() * 0.5 + more, Geometry2D.JOIN_ROUND, ends).filter(
		func(piece: PackedVector2Array) -> bool: return not Geometry2D.is_polygon_clockwise(piece))


## True when plan_placement() moves this node: one straight road ends here.
static func is_loose(graph: RoadNetwork, node: RoadNode) -> bool:
	if node.segment_ids.size() != 1:
		return false
	var road := graph.get_segment(node.segment_ids[0])
	return road != null and not road.is_curve


## The far ends of the straight roads at a node, for RoadAngles.
static func anchors(graph: RoadNetwork, node: RoadNode) -> Array:
	var out: Array = []
	for id in node.segment_ids:
		var far := graph.get_road_node(graph.get_segment(id).get_other_node_id(node.id))
		if far == null or graph.get_segment(id).is_curve:
			continue
		var roads: Array = []
		for other in far.segment_ids:
			if other != id:
				var away := _away(graph.get_segment(other), far.id)
				if away != Vector2.ZERO:
					roads.append(away)
		out.append({"pos": far.get_position_2d(), "roads": roads})
	return out


func _init(graph: RoadNetwork, node: RoadNode) -> void:
	network = graph
	node_id = node.id
	revision = graph.get_revision()
	_origin = node.position
	for id in node.segment_ids:
		var segment := graph.get_segment(id)
		_segments.append(segment)
		_far.append(graph.get_road_node(segment.get_other_node_id(node_id)))
		_old_cents += segment.profile.get_cost_cents(segment.get_length())
		if is_needed(segment):
			_needed.append(segment)


## True when a building would stand without a street if this were the only one. The full
## question costs 10 ms a road in a large district, and the answer here holds for a whole move.
static func is_needed(segment: RoadSegment) -> bool:
	var bare := RoadNetwork.new()
	var reason := RoadClearance.removal_problem(bare, segment)
	bare.free()
	return not reason.is_empty()


func close() -> void:
	if _after != null:
		_after.free()
		_after = null


func get_segments() -> Array[RoadSegment]:
	return _segments


## `{ok, reason, rows: [RoadSegment], position, length_m, charge_cents, ...}`. The rows are
## the roads as they would stand, with the ids they have.
func plan(to: Vector3) -> Dictionary:
	var rows: Array[RoadSegment] = []
	var length := 0.0
	var cents := 0
	for i in _segments.size():
		var row := _follow(_segments[i], _far[i], to)
		rows.append(row)
		length += row.get_length()
		cents += row.profile.get_cost_cents(row.get_length())
	var reason := _shape_problem(rows, to)
	if reason.is_empty():
		reason = _corridor_problem(rows)
	if reason.is_empty() and not _needed.is_empty():
		if _after == null:
			_after = network.duplicate_for_dry_run()
		_lay(_after, node_id, to, rows)
		reason = _frontage_problem(_after, _needed)
	return {
		"ok": reason.is_empty(), "reason": reason, "node_move": node_id, "rows": rows,
		"position": to, "end_position": to, "source_revision": revision,
		"profile": rows[0].profile, "length_m": length, "charge_cents": maxi(0, cents - _old_cents),
	}


## The road turned and stretched about its far end, on an even grade like a drawn one.
func _follow(segment: RoadSegment, far: RoadNode, to: Vector3) -> RoadSegment:
	var row := RoadSegment.new()
	for key: String in KEPT:
		row.set(key, segment.get(key))
	var points := segment.control_points.duplicate()
	var base := far.get_position_2d()
	var was := Vector2(_origin.x, _origin.z) - base
	var now := Vector2(to.x, to.z) - base
	var turn := now.angle() - was.angle()
	var grow := now.length() / maxf(was.length(), 0.001)
	var gone := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		gone.append(gone[i - 1] + points[i].distance_to(points[i - 1]))
	var from_far := segment.start_node_id == far.id
	for i in points.size():
		var part := gone[i] / maxf(gone[-1], 0.001)
		var flat := base + (Vector2(points[i].x, points[i].z) - base).rotated(turn) * grow
		points[i] = Vector3(flat.x, lerpf(far.position.y, to.y, part if from_far else 1.0 - part), flat.y)
	points[-1 if from_far else 0] = to
	points[0 if from_far else -1] = far.position
	row.control_points = points
	# An authored curve turns and grows with its knots, so its line stays the one they give.
	var knots := segment.curve_knots.duplicate()
	for i in knots.size():
		var flat := base + (Vector2(knots[i].x, knots[i].z) - base).rotated(turn) * grow
		var near := row.get_curve().get_closest_offset(Vector3(flat.x, knots[i].y, flat.y))
		knots[i] = Vector3(flat.x, row.get_curve().sample_baked(near).y, flat.y)
	if not knots.is_empty():
		knots[0] = points[0]
		knots[-1] = points[-1]
	row.curve_knots = knots
	var tangents := segment.curve_tangents.duplicate()
	for i in tangents.size():
		var way := Vector2(tangents[i].x, tangents[i].z).rotated(turn)
		tangents[i] = Vector3(way.x, tangents[i].y, way.y)
	row.curve_tangents = tangents
	return row


## An added lane is kept in metres along its road; a shorter road would lose the end of it.
static func lane_problem(road: RoadSegment, length: float) -> String:
	for lane in road.lane_edits:
		if float(lane.get("to_m", 0.0)) > length + 0.01:
			return TEXT_LANES
	return ""


func _shape_problem(rows: Array[RoadSegment], to: Vector3) -> String:
	var spot := Vector2(to.x, to.z)
	for row in rows:
		if row.get_length() < RoadNetwork.MIN_SEGMENT_LENGTH_M:
			return RoadTool.player_reason("Road too short")
		var lanes := lane_problem(row, row.get_length())
		if not lanes.is_empty():
			return lanes
		for point in row.get_plan_polyline():
			if not GridManager.is_in_bounds(point):
				return RoadTool.player_reason("Outside the district")
	var moved := {}
	for row in rows:
		moved[row.id] = row
	# Angles, here and at the far ends. A corner that was sharper already may stay as it is.
	if _sharpest(rows, node_id) < minf(RoadNetwork.MIN_JOIN_ANGLE_DEG, _sharpest(_segments, node_id)) - 0.01:
		return RoadTool.player_reason("Angle too acute")
	for far in _far:
		var before: Array[RoadSegment] = []
		var after: Array[RoadSegment] = []
		for id in far.segment_ids:
			before.append(network.get_segment(id))
			after.append(moved.get(id, network.get_segment(id)))
		if _sharpest(after, far.id) < minf(RoadNetwork.MIN_JOIN_ANGLE_DEG, _sharpest(before, far.id)) - 0.01:
			return RoadTool.player_reason("Angle too acute")
	var clear := RoadNetwork.JACKKNIFE_GUARD_M
	for row in rows:
		var line := row.get_plan_polyline() if row.is_curve else PackedVector2Array([_flat(row.control_points[0]), _flat(row.control_points[-1])])
		var box := _box(line).grow(clear)
		for other in network.get_segments():
			if moved.has(other.id):
				continue
			var theirs := other.get_plan_polyline()
			if not box.intersects(_box(theirs), true):
				continue
			var joined := other.has_node(row.start_node_id) or other.has_node(row.end_node_id)
			for i in theirs.size() - 1:
				if Geometry2D.get_closest_point_to_segment(spot, theirs[i], theirs[i + 1]).distance_to(spot) < clear:
					return TEXT_CROSSES
				if joined:
					continue
				for j in line.size() - 1:
					if Geometry2D.segment_intersects_segment(line[j], line[j + 1], theirs[i], theirs[i + 1]) != null:
						return TEXT_CROSSES
		for node in network.get_nodes():
			var at := node.get_position_2d()
			if node.id == row.start_node_id or node.id == row.end_node_id or not box.has_point(at):
				continue
			for j in line.size() - 1:
				if Geometry2D.get_closest_point_to_segment(at, line[j], line[j + 1]).distance_to(at) < clear:
					return RoadTool.player_reason("Too close to an existing junction")
	return ""


static func _corridor_problem(rows: Array) -> String:
	for row: RoadSegment in rows:
		var reason := RoadClearance.corridor_problem(row.get_plan_polyline(), row.get_total_width())
		if not reason.is_empty():
			return reason
	return ""


static func _frontage_problem(after: RoadNetwork, needed: Array[RoadSegment]) -> String:
	for segment in needed:
		var reason := RoadClearance.removal_problem(after, segment)
		if not reason.is_empty():
			return reason
	return ""


## The clearance rules asked again for a finished plan, on the graph it starts from.
static func problem(plan: Dictionary, graph: RoadNetwork) -> String:
	var reason := _corridor_problem(plan["rows"])
	var needed: Array[RoadSegment] = []
	for row: RoadSegment in plan["rows"]:
		var segment := graph.get_segment(row.id)
		if segment == null:
			return RoadTool.player_reason("The road changed")
		if is_needed(segment):
			needed.append(segment)
	if not reason.is_empty() or needed.is_empty():
		return reason
	var after := graph.duplicate_for_dry_run()
	_lay(after, plan["node_move"], plan["position"], plan["rows"])
	reason = _frontage_problem(after, needed)
	after.free()
	return reason


## Carry out a plan on a graph: the counterpart of RoadNetwork.apply_plan().
static func apply(graph: RoadNetwork, plan: Dictionary) -> bool:
	if not bool(plan.get("ok", false)) or graph.get_revision() != int(plan["source_revision"]) or graph.get_road_node(plan["node_move"]) == null:
		return false
	for row: RoadSegment in plan["rows"]:
		if graph.get_segment(row.id) == null:
			return false
	_lay(graph, plan["node_move"], plan["position"], plan["rows"])
	return true


static func _lay(graph: RoadNetwork, id: StringName, to: Vector3, rows: Array) -> void:
	graph.get_road_node(id).position = to
	for row: RoadSegment in rows:
		var segment := graph.get_segment(row.id)
		graph._remove_cells(row.id)
		for key: String in ["control_points", "curve_knots", "curve_tangents"]:
			segment.set(key, row.get(key))
		segment.invalidate()
		graph._insert_cells(segment)
	graph._recompute_uv_origins()
	graph._bump()


static func _sharpest(roads: Array[RoadSegment], at: StringName) -> float:
	var out := 180.0
	for i in roads.size():
		for j in range(i + 1, roads.size()):
			out = minf(out, rad_to_deg(absf(_away(roads[i], at).angle_to(_away(roads[j], at)))))
	return out


## The unit direction in which a road leaves one of its nodes.
static func _away(road: RoadSegment, at: StringName) -> Vector2:
	var points := road.control_points
	if points.size() < 2:
		return Vector2.ZERO
	return _flat(points[1] - points[0]).normalized() if road.start_node_id == at else _flat(points[-2] - points[-1]).normalized()


static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


static func _box(line: PackedVector2Array) -> Rect2:
	var out := Rect2(line[0], Vector2.ZERO)
	for point in line:
		out = out.expand(point)
	return out
