class_name ProtectionMap
extends RefCounted
## BM4.1: what stands on the ground, as byte masks over the heightmap, kept up to date
## source by source. A source is one building, one built lot, one road or one paved road
## node: a junction, a dead end or a turning circle. After an edit only the pixels under the
## sources that really changed are drawn again.
##
## Sources are compared by their geometry, never by a counter: an undo raises counters
## but brings the old outline back.

## World rectangles in which plants may have to go or return.
signal planting_changed(areas: Array[Rect2])

## Values in the planting mask.
const KEEP_CLEAR := 1 ## nothing grows
const NO_TREES := 2 ## too close to a wall for a crown
const CROWN_GAP := 2.4
## Lot lines run along the edge of the sidewalk. Touching it is not standing on it.
const TOUCH := 0.02
## Above this many changed places one full redraw is cheaper than many small ones.
const MANY := 48

## Where the brush may not move the ground: buildings, their lots, roads.
var brush := PackedByteArray()
## The same for water, which may pass under a bridge.
var water := PackedByteArray()
## Where nothing may be planted. A built lot is free here: only its buildings count.
var planting := PackedByteArray()
## Pixels redrawn by the last update, for tests and the report.
var last_pixels := 0

var _canvas: TerrainCanvas
var _sources: Dictionary = {} ## StringName -> {print, kind, line, rect, polygons, crown, reach, bridge}
var _resolution := 0
var _width := 0.0


func _init(canvas: TerrainCanvas) -> void:
	_canvas = canvas


## Compare the district with what is drawn and redraw the difference. Returns the changed
## world rectangles.
func update() -> Array[Rect2]:
	last_pixels = 0
	var changed: Array[Rect2] = []
	if _resolution != _canvas.get_resolution() or _width != _canvas.config.district_size:
		_resolution = _canvas.get_resolution()
		_width = _canvas.config.district_size
		_sources.clear()
		_empty()
	var found := _collect()
	var plants: Array[Rect2] = []
	for id: StringName in _sources:
		var old: Dictionary = _sources[id]
		if not found.has(id) or found[id]["print"] != old["print"]:
			changed.append(old["rect"])
			if old["kind"] != &"lot":
				plants.append(old["rect"])
	for id: StringName in found:
		var row: Dictionary = found[id]
		if _sources.has(id) and _sources[id]["print"] == row["print"]:
			found[id] = _sources[id]
			continue
		_prepare(row)
		changed.append(row["rect"])
		if row["kind"] != &"lot":
			plants.append(row["rect"])
	_sources = found
	if changed.is_empty():
		return changed
	if _sources.is_empty():
		_empty()
	else:
		var whole := Rect2i(0, 0, _resolution, _resolution)
		if brush.is_empty():
			brush.resize(_resolution * _resolution)
			water.resize(_resolution * _resolution)
			planting.resize(_resolution * _resolution)
			_draw(whole)
		elif changed.size() > MANY:
			brush.fill(0)
			water.fill(0)
			planting.fill(0)
			_draw(whole)
		else:
			for area in changed:
				var pixels := _pixels(area)
				_wipe(pixels)
				_draw(pixels)
	if not plants.is_empty():
		planting_changed.emit(plants)
	return changed


## Outlines and lines for the fine planting, which works in metres rather than pixels.
func get_sources() -> Dictionary:
	return _sources


## Roads and junctions that reach into `area`, for on_paving(). Call update() before if a
## road may just have changed.
func paving_near(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in _sources.values():
		if row["kind"] in [&"road", &"path", &"junction"] and area.intersects(row["rect"], true) and not (row["line"] as PackedVector2Array).is_empty():
			out.append(row)
	return out


## True where asphalt or sidewalk lies within `reach` metres of a point: streets with their
## parking bays, crossings, junctions, dead ends, turning circles and bridges.
func is_paved(point: Vector2, reach := 0.0) -> bool:
	return on_paving(paving_near(Rect2(point, Vector2.ZERO).grow(reach)), point, reach)


static func on_paving(rows: Array[Dictionary], point: Vector2, reach := 0.0) -> bool:
	for row in rows:
		if not (row["rect"] as Rect2).grow(reach).has_point(point):
			continue
		var line: PackedVector2Array = row["line"]
		var junction: bool = row["kind"] == &"junction"
		var away := edge_distance(line, point, junction)
		if junction and away > TOUCH and Geometry2D.is_point_in_polygon(point, line):
			return true
		if away < (0.0 if junction else float(row["half"])) + reach - TOUCH:
			return true
	return false


static func edge_distance(line: PackedVector2Array, point: Vector2, closed: bool) -> float:
	var nearest := INF
	for i in range(0 if closed else 1, line.size()):
		nearest = minf(nearest, point.distance_squared_to(Geometry2D.get_closest_point_to_segment(point, line[i - 1], line[i])))
	return sqrt(nearest)


func _empty() -> void:
	brush = PackedByteArray()
	water = PackedByteArray()
	planting = PackedByteArray()


func _collect() -> Dictionary:
	var found := {}
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry != null:
		for instance in registry.get_all():
			var outline := instance.get_footprint_world()
			if outline.size() >= 3:
				found[StringName("building:%s" % instance.id)] = {"print": hash(outline), "kind": &"building", "line": outline}
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels != null:
			for lot in parcels.get_parcels():
				for id in lot.building_ids:
					if registry.has(id):
						var outline := lot.get_polygon()
						found[StringName("lot:%s" % lot.id)] = {"print": hash(outline), "kind": &"lot", "line": outline}
						break
	var streets := {} ## segment id -> everything that shapes the slab at its ends
	for segment in RoadService.get_segments():
		var line := segment.get_plan_polyline()
		var reach := segment.get_total_width() * 0.5
		if segment.profile != null:
			streets[segment.id] = hash([line, reach, segment.is_bridge, segment.is_curve, segment.start_node_id,
				segment.end_node_id, segment.profile.is_path(), segment.profile.get_asphalt_span(), segment.profile.get_sidewalk_width()])
		# A path with one of the seven surfaces follows the ground and leaves its planting to
		# PathRelief, which knows its real edge.
		var soft := segment.profile != null and not segment.is_bridge and segment.profile.is_surfaced()
		if line.size() >= 2:
			found[StringName("road:%s" % segment.id)] = {"print": hash([segment.control_points, reach, segment.is_bridge, soft, segment.profile != null and segment.profile.is_path()]),
				"kind": &"path" if soft else &"road", "walk": segment.profile != null and segment.profile.is_path(), "line": line, "half": reach, "bridge": segment.is_bridge}
	for node in RoadService.get_nodes():
		var incident: Array[RoadSegment] = []
		var facts := [node.position, node.turnaround_m]
		for id in node.segment_ids:
			var segment := RoadService.get_segment(id)
			if segment != null:
				incident.append(segment)
				facts.append(streets.get(id, 0))
		# The conditions under which RoadRoot builds a slab. At the border the road goes on instead.
		if incident.is_empty() or not RoadIntersectionBuilder.needs_slab(node, incident):
			continue
		if incident.size() == 1 and RoadRoot.approach_direction(incident[0], node.position) != Vector3.ZERO:
			continue
		found[StringName("node:%s" % node.id)] = {"print": hash(facts), "kind": &"junction", "node": node, "incident": incident}
	return found


## Asphalt and sidewalk of a junction, from the plan its mesh is built from.
func _pave(row: Dictionary) -> void:
	var node: RoadNode = row["node"]
	var incident: Array[RoadSegment] = row["incident"]
	var plan := RoadIntersectionBuilder.plan(node, incident)
	var outline: PackedVector2Array = plan["pavement"]
	var sidewalk: float = plan["sidewalk_width"]
	if outline.size() >= 3 and sidewalk > 0.0:
		for grown in Geometry2D.offset_polygon(outline, sidewalk, Geometry2D.JOIN_ROUND):
			if not Geometry2D.is_polygon_clockwise(grown): # not a hole
				outline = grown
				break
	# A junction in the middle of a span has water below it.
	row["bridge"] = incident.all(func(segment: RoadSegment) -> bool: return segment.is_bridge)
	row["line"] = outline if outline.size() >= 3 else PackedVector2Array()
	row["center"] = node.get_position_2d()
	row.erase("node")
	row.erase("incident")


## The derived shapes of a source, worked out once when it appears or changes.
func _prepare(row: Dictionary) -> void:
	var margin := _canvas.get_pixel_spacing()
	var grow := margin
	if row["kind"] == &"junction":
		_pave(row)
	if row["kind"] in [&"road", &"path"]:
		row["line"] = simplify(row["line"])
		row["reach"] = float(row["half"]) + margin
		grow = row["reach"] + margin
	else:
		# A pixel just outside an outline still shapes the ground just inside it.
		row["polygons"] = Geometry2D.offset_polygon(row["line"], margin) if not (row["line"] as PackedVector2Array).is_empty() else []
		if row["kind"] == &"building":
			row["crown"] = Geometry2D.offset_polygon(row["line"], CROWN_GAP)
			grow = CROWN_GAP + margin
	row["rect"] = bounds_of(row["line"]).grow(grow + 0.01)


func _wipe(area: Rect2i) -> void:
	for y in range(area.position.y, area.end.y):
		for i in range(y * _resolution + area.position.x, y * _resolution + area.end.x):
			brush[i] = 0
			water[i] = 0
			planting[i] = 0


func _draw(area: Rect2i) -> void:
	last_pixels += area.get_area()
	var near: Array[Dictionary] = []
	for row: Dictionary in _sources.values():
		if _pixels(row["rect"]).intersects(area):
			near.append(row)
	for row in near:
		for outline: PackedVector2Array in row.get("crown", []):
			_polygon(planting, outline, area, NO_TREES)
	for row in near:
		if row["kind"] in [&"road", &"path"]:
			_road(row, area)
			continue
		for outline: PackedVector2Array in row["polygons"]:
			_polygon(brush, outline, area, 1)
			if row["kind"] != &"junction" or not row["bridge"]:
				_polygon(water, outline, area, 1)
			if row["kind"] != &"lot":
				_polygon(planting, outline, area, KEEP_CLEAR)


func _road(row: Dictionary, area: Rect2i) -> void:
	var line: PackedVector2Array = row["line"]
	var reach: float = row["reach"]
	var span: bool = row["bridge"]
	for i in line.size() - 1:
		_capsule(brush, line[i], line[i + 1], reach, area)
		if row["kind"] == &"road":
			_capsule(planting, line[i], line[i + 1], reach, area)
		if not span:
			_capsule(water, line[i], line[i + 1], reach, area)
	if span:
		# Water can pass under a span, but the bridgeheads must stay on solid land.
		var across := line[0].direction_to(line[-1]).orthogonal() * reach
		for end: Vector2 in [line[0], line[-1]]:
			_capsule(water, end - across, end + across, _canvas.get_pixel_spacing() + 1.0, area)


## Fill the pixels whose centre lies inside the outline, one row at a time.
func _polygon(mask: PackedByteArray, outline: PackedVector2Array, area: Rect2i, value: int) -> void:
	var box := _pixels(bounds_of(outline)).intersection(area)
	for y in range(box.position.y, box.end.y):
		var cuts := crossings(outline, _canvas.pixel_to_world(0, y).y)
		for i in range(0, cuts.size() - 1, 2):
			_run(mask, y, cuts[i], cuts[i + 1], box, value)


func _capsule(mask: PackedByteArray, a: Vector2, b: Vector2, reach: float, area: Rect2i) -> void:
	var box := _pixels(Rect2(a, Vector2.ZERO).expand(b).grow(reach)).intersection(area)
	for y in range(box.position.y, box.end.y):
		var span := capsule_span(a, b, reach, _canvas.pixel_to_world(0, y).y)
		if span.x <= span.y:
			_run(mask, y, span.x, span.y, box, KEEP_CLEAR)


func _run(mask: PackedByteArray, y: int, from: float, to: float, box: Rect2i, value: int) -> void:
	var first := maxi(box.position.x, ceili(_canvas.world_to_pixel(from, 0.0).x - 0.0001))
	var last := mini(box.end.x - 1, floori(_canvas.world_to_pixel(to, 0.0).x + 0.0001))
	var row := y * _resolution
	for i in range(row + first, row + last + 1):
		mask[i] = value


func _pixels(area: Rect2) -> Rect2i:
	var last := Vector2i.ONE * (_resolution - 1)
	var from := Vector2i(_canvas.world_to_pixel(area.position.x, area.position.y).floor()).clamp(Vector2i.ZERO, last)
	var to := Vector2i(_canvas.world_to_pixel(area.end.x, area.end.y).ceil()).clamp(Vector2i.ZERO, last)
	return Rect2i(from, to - from + Vector2i.ONE)


# --- plane geometry, shared with the fine clearance ----------------------------


static func bounds_of(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var low := points[0]
	var high := points[0]
	for point in points:
		low = low.min(point)
		high = high.max(point)
	return Rect2(low, high - low)


## Where the horizontal line at `z` enters and leaves an outline, in order.
static func crossings(outline: PackedVector2Array, z: float) -> PackedFloat32Array:
	var cuts := PackedFloat32Array()
	var a := outline[-1]
	for b in outline:
		if (a.y <= z) != (b.y <= z):
			cuts.append(a.x + (z - a.y) / (b.y - a.y) * (b.x - a.x))
		a = b
	cuts.sort()
	return cuts


## The stretch of the horizontal line at `z` within `reach` of the segment a-b, as
## (first, last). First is greater than last when there is none.
static func capsule_span(a: Vector2, b: Vector2, reach: float, z: float) -> Vector2:
	var low := INF
	var high := -INF
	for end: Vector2 in [a, b]:
		var rise := reach * reach - (z - end.y) * (z - end.y)
		if rise >= 0.0:
			var half := sqrt(rise)
			low = minf(low, end.x - half)
			high = maxf(high, end.x + half)
	if not a.is_equal_approx(b):
		var side := (b - a).normalized().orthogonal() * reach
		var corners := [a + side, b + side, b - side, a - side]
		for i in 4:
			var p: Vector2 = corners[i]
			var q: Vector2 = corners[(i + 1) % 4]
			if (p.y <= z) != (q.y <= z):
				var x := p.x + (z - p.y) / (q.y - p.y) * (q.x - p.x)
				low = minf(low, x)
				high = maxf(high, x)
	return Vector2(low, high)


## Drop the points of a line that lie on the straight between their neighbours. A road is
## sampled every metre, and a straight one needs two points.
static func simplify(line: PackedVector2Array, tolerance := 0.002) -> PackedVector2Array:
	if line.size() < 3:
		return line
	var out := PackedVector2Array([line[0]])
	var from := 0
	for i in range(2, line.size()):
		# Halfway and next to the end is enough to see a bend: roads curve smoothly.
		var straight := true
		for k: int in [i - 1, (from + i) / 2, from + 1]:
			if line[k].distance_to(Geometry2D.get_closest_point_to_segment(line[k], line[from], line[i])) > tolerance:
				straight = false
				break
		if not straight:
			from = i - 1
			out.append(line[from])
	out.append(line[-1])
	return out
