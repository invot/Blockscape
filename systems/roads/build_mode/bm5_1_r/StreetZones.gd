class_name StreetZones
extends RefCounted
## Where streets lie, sidewalks and junctions included (BM5.1). A path ends at the outer edge
## of these places; asphalt and sidewalk win over every path. The junction shapes come from
## the plan their meshes are built from.

const KEEP := 2000
const CELL_M := 32.0

static var _pavements: Dictionary = {} ## print -> junction(); junctions rarely change
static var _last: StreetZones = null

var _network := 0
var _revision := -1
var _rows: Array[Dictionary] = []
var _cells := {} ## Vector2i -> indices into _rows


## The zones of a network as it is now. Asking again without a change costs nothing.
static func of(network: RoadNetwork) -> StreetZones:
	if network == null:
		return StreetZones.new()
	if _last != null and _last._network == network.get_instance_id() and _last._revision == network.get_revision():
		return _last
	var zones := StreetZones.new()
	zones._network = network.get_instance_id()
	zones._revision = network.get_revision()
	zones._collect(network)
	_last = zones
	return zones


func _collect(network: RoadNetwork) -> void:
	for segment in network.get_segments():
		if segment.profile == null or segment.profile.is_path() or segment.control_points.size() < 2:
			continue
		var half := segment.get_total_width() * 0.5
		var line := segment.get_plan_polyline(RoadMeshBuilder.SAMPLE_STEP_M) if segment.is_curve or segment.control_points.size() > 2 \
			else PathShape.flat(segment.control_points)
		_rows.append({"rect": bounds(line).grow(half), "line": line, "half": half, "segment": segment.id,
			"print": hash([line, half])})
	for node in network.get_nodes():
		var incident := arms(network, node)
		if incident.is_empty() or not RoadIntersectionBuilder.needs_slab(node, incident):
			continue
		if incident.size() == 1 and RoadRoot.approach_direction(incident[0], node.position) != Vector3.ZERO:
			continue
		_rows.append({"node": node, "incident": incident, "junction": node.id,
			"rect": Rect2(node.get_position_2d(), Vector2.ZERO).grow(RoadIntersectionBuilder.MAX_APRON_REACH_M + 14.0)})
	for i in _rows.size():
		for cell in _cells_of(_rows[i]["rect"]):
			if not _cells.has(cell):
				_cells[cell] = PackedInt32Array()
			_cells[cell].append(i)


static func _cells_of(area: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var first := Vector2i((area.position / CELL_M).floor())
	var last := Vector2i((area.end / CELL_M).floor())
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			out.append(Vector2i(x, z))
	return out


## The streets that meet at a node; paths are left out.
static func arms(network: RoadNetwork, node: RoadNode) -> Array[RoadSegment]:
	var out: Array[RoadSegment] = []
	for id in node.segment_ids:
		var segment := network.get_segment(id)
		if segment != null and (segment.profile == null or not segment.profile.is_surfaced()):
			out.append(segment)
	return out


## The rows that may touch `area`, for covers(), always in the same order. Junction outlines
## are worked out here.
func near(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var found := {}
	for cell in _cells_of(area):
		for i: int in _cells.get(cell, PackedInt32Array()):
			found[i] = true
	var order := found.keys()
	order.sort()
	for i: int in order:
		var row := _rows[i]
		if not area.intersects(row["rect"], true):
			continue
		if row.has("node"):
			row["outline"] = _outline(row["node"], row["incident"])
			row.erase("node")
			row.erase("incident")
			row["rect"] = bounds(row["outline"])
			row["print"] = hash(row["outline"])
			if not area.intersects(row["rect"], true):
				continue
		if row.has("line") or (row["outline"] as PackedVector2Array).size() >= 3:
			out.append(row)
	return out


static func covers(rows: Array[Dictionary], point: Vector2) -> bool:
	for row in rows:
		if not (row["rect"] as Rect2).grow(0.01).has_point(point):
			continue
		if row.has("outline"):
			if Geometry2D.is_point_in_polygon(point, row["outline"]):
				return true
			continue
		var line: PackedVector2Array = row["line"]
		# Past its last node a street is over; the junction there has a row of its own.
		if float(PathShape.nearest(line, point)["distance"]) <= float(row["half"]) and alongside(line, point):
			return true
	return false


static func alongside(line: PackedVector2Array, point: Vector2) -> bool:
	return (point - line[0]).dot(line[1] - line[0]) >= -0.01 and (point - line[-1]).dot(line[-2] - line[-1]) >= -0.01


static func _outline(node: RoadNode, incident: Array) -> PackedVector2Array:
	return junction(node, incident)["outline"]


## The shape of a junction: {"pavement", "outline" (sidewalk included), "sidewalk": metres}.
static func junction(node: RoadNode, incident: Array) -> Dictionary:
	var facts := [node.position, node.turnaround_m]
	for segment: RoadSegment in incident:
		facts.append_array([segment.control_points, segment.start_node_id == node.id, segment.is_curve,
			segment.profile.signature() if segment.profile != null else ""])
	var key := hash(facts)
	if _pavements.has(key):
		return _pavements[key]
	var plan := RoadIntersectionBuilder.plan(node, incident)
	var outline: PackedVector2Array = plan["pavement"]
	if outline.size() >= 3 and float(plan["sidewalk_width"]) > 0.0:
		for grown in Geometry2D.offset_polygon(outline, plan["sidewalk_width"], Geometry2D.JOIN_ROUND):
			if not Geometry2D.is_polygon_clockwise(grown):
				outline = grown
				break
	if _pavements.size() > KEEP:
		_pavements.clear()
	_pavements[key] = {"pavement": plan["pavement"], "outline": outline, "sidewalk": plan["sidewalk_width"]}
	return _pavements[key]


## The stretches of a line that are covered: [from, to] in metres along it, in order.
## `inside`: Callable(Vector2) -> bool. Edges are found to about a centimetre.
static func stretches(points: PackedVector2Array, inside: Callable) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if points.size() < 2:
		return out
	var at := 0.0
	var was: bool = inside.call(points[0])
	var from := 0.0
	for i in range(1, points.size()):
		var length := points[i].distance_to(points[i - 1])
		var pieces := maxi(1, ceili(length / 0.5))
		for k in range(1, pieces + 1):
			var now: bool = inside.call(points[i - 1].lerp(points[i], float(k) / pieces))
			if now != was:
				var low := float(k - 1) / pieces
				var high := float(k) / pieces
				for step in 6:
					var mid := (low + high) * 0.5
					if bool(inside.call(points[i - 1].lerp(points[i], mid))) == was:
						low = mid
					else:
						high = mid
				var edge := at + length * (low + high) * 0.5
				if was:
					out.append(Vector2(from, edge))
				else:
					from = edge
				was = now
		at += length
	if was:
		out.append(Vector2(from, at))
	return out


static func bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var box := Rect2(points[0], Vector2.ZERO)
	for point in points:
		box = box.expand(point)
	return box
