class_name PathRibbons
extends RefCounted
## The pedestrian paths as sampled ribbons, for everybody who shapes, plants, draws or walks
## on them (CR-096). Rows and rules: BM5.5.interface.md, section 7, and BM5.1.interface.md.
##
## Everything here follows from the road graph, the ground, the streets and the buildings.
## Nothing is saved. A row is replaced, never altered, so a reader may keep it.

## Old and new place together, once per change, inside the commit or undo that caused it.
signal surfaces_changed(area: Rect2)

const SERVICE_KEY := &"path_surfaces"
## A path changes its height by at most this much per metre to meet a sidewalk or another path.
const SLOPE := 0.125
const SHORTEST_RAMP_M := 0.6
## A path dives under a stronger one over this distance.
const CROSSING_RAMP_M := 0.5
## A deck keeps this far off the highest ground under its boards.
const DECK_CLEAR_M := 0.1
## Nobody walks under a floor lower than this, and no path is laid there.
const HEADROOM_M := 2.2
const DECK_SMOOTH := 3 ## samples to each side
## The free end of a boardwalk: one low step, no ledge.
const DECK_END_M := 0.06
const NEAR_M := 1.0
## The ground counts this far beyond a piece: a deck looks along the deck that goes on there.
const GROUND_M := 8.0
const SHORTEST_ROW_M := 0.05
## Earth and gravel are heaped up to a raised sidewalk, this much below its top.
const EARTH_LIP_M := 0.02

var heights: StreetHeights

var _network: RoadNetwork
var _registry: Object
var _revision := 0
## segment id -> {print, rect, arm (counts at junctions), rows, knots, homes, zones, streets}, and `was`: its rows from
## before a change. The last five print what the rows were worked out from.
var _pieces := {}
var _homes := [0, 0] ## the registry and its revision the pieces were last compared with
var _streets := {} ## segment id -> {print, rect}
var _decks := {} ## building id -> the floors of its decks and porches, see _floors_of()
var _heads := {} ## node id -> print: a turning circle changes without its street


func setup(network: RoadNetwork) -> void:
	_network = network
	heights = StreetHeights.new(network)
	EventBus.building_placed.connect(_building_changed)
	EventBus.building_removed.connect(_building_changed)
	EventBus.stack_changed.connect(_stack_changed)
	refresh()


func close() -> void:
	EventBus.building_placed.disconnect(_building_changed)
	EventBus.building_removed.disconnect(_building_changed)
	EventBus.stack_changed.disconnect(_stack_changed)


# --- reading -------------------------------------------------------------------


## The rows that may touch `area`. Do not write into them.
func get_ribbons(area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for piece: Dictionary in _pieces.values():
		if not area.intersects(piece["rect"], true):
			continue
		for row: Dictionary in piece["rows"]:
			if area.intersects(row["area"], true):
				out.append(row)
	return out


## The rows of one graph piece, in order along it.
func rows_of(piece_id: StringName) -> Array[Dictionary]:
	return _pieces[piece_id]["rows"] if _pieces.has(piece_id) else ([] as Array[Dictionary])


## Where paths end, and where they meet a line such as a fence or a wall, for the doors and
## gates that follow them (BM6.5 interface, section 3). `change`: {"area"} for what is built,
## or a command's get_link_change().
func get_path_ends(change: Dictionary) -> Array[Dictionary]:
	return PathContacts.ends(self, _network, change)


func get_path_crossings(change: Dictionary, line: PackedVector2Array) -> Array[Dictionary]:
	return PathContacts.crossings(self, _network, change, line)


## The path on top at a point, its surface and walking height; {} off the paths. For steps,
## sounds and dust (Wave 10); surfaces_changed names the region that changed.
func get_path_surface_at(point: Vector2) -> Dictionary:
	return PathContacts.surface_at(get_ribbons(Rect2(point, Vector2.ZERO).grow(0.01)), point)


func streets() -> StreetZones:
	return StreetZones.of(_network)


func get_revision() -> int:
	return _revision


## The top of a street, sidewalk, junction or road bridge; NAN where none lies.
func surface_height_at(point: Vector2) -> float:
	return heights.height_at(point)


## The ground without any path: every offset counts from here.
static func grade_at(point: Vector2) -> float:
	var canvas := TerrainService.get_canvas()
	return canvas.get_grade_at(point.x, point.y) if canvas != null else TerrainService.get_height_at(point.x, point.y)


# --- following the district ----------------------------------------------------
#
# The rows of a piece follow from its shape, what it is joined to, the streets, the
# buildings and the ground around it, and the rows of the stronger paths across it. Every
# piece remembers prints of these. One that changed, whoever changed it, is worked out again;
# so the rows are always the ones a freshly loaded district has.


func _building_changed(_id: StringName) -> void:
	follow_buildings()


func _stack_changed(_can_undo: bool, _can_redo: bool) -> void:
	follow_buildings()


## A building may move or change its shape without a signal: only the registry's counter
## tells. Asking without a change costs nothing, so PathMeshes does it every frame.
func follow_buildings() -> void:
	if _homes_now() != _homes:
		_update([], false)


func _homes_now() -> Array:
	var registry := ServiceLocator.get_service(&"buildings")
	if registry == null or not registry.has_method(&"get_revision"):
		return [0, 0]
	return [registry.get_instance_id(), registry.call(&"get_revision")]


func ground_changed(area: Rect2) -> void:
	var streets := heights.forget([area.grow(NEAR_M)] as Array[Rect2], false)
	if not _pieces.is_empty():
		_update([area.grow(GROUND_M)] as Array[Rect2], streets)


## The network changed: find out where, and work out the ribbons there again.
func refresh() -> void:
	var under: Array[Rect2] = [] # where streets changed
	var gone: Array[Rect2] = [] # where rows lay that are no more, or no longer the same
	var streets := {}
	var paths := {}
	for segment in _network.get_segments():
		if segment.control_points.size() < 2:
			continue
		var is_path := segment.profile != null and segment.profile.is_path()
		var print := _print_of(segment)
		var store := paths if is_path else streets
		var known: Dictionary = (_pieces if is_path else _streets).get(segment.id, {})
		if known.get("print", 0) == print:
			store[segment.id] = known
			continue
		var rect := StreetZones.bounds(PathShape.flat(segment.control_points)).grow(widest_of(segment) * 0.5 + 0.5)
		var arm := StreetHeights.is_street(segment)
		if is_path:
			# Nobody may take the old rows for a path that lies there now.
			var was: Array[Dictionary] = known.get("rows", [] as Array[Dictionary])
			store[segment.id] = {"print": print, "rect": rect, "rows": [] as Array[Dictionary], "was": was, "arm": arm,
				"knots": 0, "homes": 0, "zones": 0, "streets": 0}
			for row in was:
				gone.append(row["area"])
		else:
			store[segment.id] = {"print": print, "rect": rect, "arm": arm}
		if arm or known.get("arm", false):
			under.append(rect)
			if not known.is_empty():
				under.append(known["rect"])
	var went: Array[Rect2] = []
	for id: StringName in _pieces:
		if not paths.has(id):
			if _pieces[id]["arm"]:
				under.append(_pieces[id]["rect"])
			for row: Dictionary in _pieces[id]["rows"]:
				went.append(row["area"])
	for id: StringName in _streets:
		if not streets.has(id):
			under.append(_streets[id]["rect"])
	var heads := {}
	for node in _network.get_nodes():
		heads[node.id] = hash([node.position, node.turnaround_m])
		if _heads.get(node.id) != heads[node.id]:
			under.append(Rect2(node.get_position_2d(), Vector2.ZERO).grow(NEAR_M))
	var any := not under.is_empty() or not went.is_empty()
	for id: StringName in paths:
		var piece: Dictionary = paths[id]
		var knots := _knots_of(_network.get_segment(id), paths)
		if piece["knots"] != knots:
			piece["knots"] = knots
			if not piece.has("was"):
				piece["was"] = piece["rows"]
		any = any or piece.has("was")
	_pieces = paths
	_streets = streets
	_heads = heads
	if not any:
		return
	if not under.is_empty():
		heights.forget(under, true)
	_update(gone + went, not under.is_empty(), went)


## What an end of a path is worked out from: how many pieces meet there and, for a deck,
## which.
func _knots_of(segment: RoadSegment, paths: Dictionary) -> int:
	var facts := []
	for id: StringName in [segment.start_node_id, segment.end_node_id]:
		var node := _network.get_road_node(id)
		if node == null:
			continue
		facts.append(node.segment_ids.size())
		if _kind(segment) != PathSurfaces.BOARDWALK:
			continue
		for other: StringName in node.segment_ids:
			if other != segment.id and paths.has(other):
				facts.append_array([other, paths[other]["print"]])
	return hash(facts)


static func _print_of(segment: RoadSegment) -> int:
	return hash([segment.control_points, segment.widths, segment.start_node_id, segment.end_node_id,
		segment.path_id, segment.lot_id, segment.is_bridge, segment.is_curve,
		segment.profile.signature() if segment.profile != null else ""])


static func widest_of(segment: RoadSegment) -> float:
	var out := segment.get_total_width()
	for width in segment.widths:
		out = maxf(out, width)
	return out


## Work out again every piece in `areas`, and every one whose streets or buildings changed.
## A stronger path that changes takes the weaker ones it crosses along, so they are visited
## from the strongest down. `went`: where the rows of removed pieces lay.
func _update(areas: Array[Rect2], streets: bool, went: Array[Rect2] = []) -> void:
	_registry = ServiceLocator.get_service(&"buildings")
	var now := _homes_now()
	var buildings := now != _homes
	if _decks.size() > PathDoors.MOST_KNOWN:
		_decks.clear() # houses that are gone
	_homes = now
	var order: Array[RoadSegment] = []
	for id: StringName in _pieces:
		order.append(_network.get_segment(id))
	order.sort_custom(func(a: RoadSegment, b: RoadSegment) -> bool:
		if a.path_id != b.path_id:
			return PathSurfaces.covers(_kind(a), a.path_id, _kind(b), b.path_id)
		return String(a.id) < String(b.id))
	var next := _revision + 1
	var changed := Rect2()
	var any := false
	for area in went:
		changed = changed.merge(area) if any else area
		any = true
	for segment in order:
		var piece: Dictionary = _pieces[segment.id]
		var stale := piece.has("was")
		var redraw := false
		if streets or stale:
			var zones := StreetZones.of(_network).near(piece["rect"])
			var shapes := hash(zones.map(func(zone: Dictionary) -> int: return zone["print"]))
			var tops := _tops_print(segment, zones)
			# Its rows may stay the same while the sidewalk they meet takes another shape.
			redraw = shapes != piece["zones"]
			stale = stale or redraw or tops != piece["streets"]
			piece["zones"] = shapes
			piece["streets"] = tops
		if buildings or stale:
			var homes := _covered_print(piece["rect"])
			stale = stale or homes != piece["homes"]
			piece["homes"] = homes
		if not stale:
			var rect: Rect2 = (piece["rect"] as Rect2).grow(NEAR_M)
			if not areas.any(func(area: Rect2) -> bool: return area.intersects(rect, true)):
				continue
		var old: Array[Dictionary] = piece.get("was", piece["rows"])
		piece.erase("was")
		var rows := _rows_of(segment, next, piece["rect"])
		if _same(old, rows):
			piece["rows"] = old
			if redraw and old.any(func(row: Dictionary) -> bool: return &"street" in row["meets"]):
				changed = changed.merge(piece["rect"]) if any else piece["rect"]
				any = true
			continue
		piece["rows"] = rows
		for row: Dictionary in old + rows:
			changed = changed.merge(row["area"]) if any else row["area"]
			any = true
			areas.append(row["area"])
	if any:
		_revision = next
		surfaces_changed.emit(changed)


## The heights of the streets a piece may meet.
func _tops_print(segment: RoadSegment, zones: Array[Dictionary]) -> int:
	var facts := []
	for zone in zones:
		facts.append(heights.print_of(zone["segment"], false) if zone.has("segment") else heights.print_of(zone["junction"], true))
	if not segment.profile.is_surfaced() or segment.is_bridge:
		facts.append_array([heights.raise_at(segment.start_node_id), heights.raise_at(segment.end_node_id)])
	return hash(facts)


static func _same(old: Array[Dictionary], rows: Array[Dictionary]) -> bool:
	if old.size() != rows.size():
		return false
	for i in rows.size():
		if old[i]["print"] != rows[i]["print"]:
			return false
	return true


## The id of a surface this build knows; everything else is a legacy path.
static func _kind(segment: RoadSegment) -> StringName:
	return segment.profile.surface if segment.profile.is_surfaced() else PathSurfaces.LEGACY


func _covered_print(area: Rect2) -> int:
	var facts := []
	if _registry == null or not is_instance_valid(_registry):
		_registry = ServiceLocator.get_service(&"buildings")
	if _registry != null and _registry.has_method(&"query_aabb"):
		for home: BuildingInstance in _registry.call(&"query_aabb", area):
			facts.append_array([home.id, home.transform, home.revision])
		for home: BuildingInstance in _registry.call(&"query_aabb", area.grow(PathDoors.PORCH_M)):
			if not _floors_of(home, area).is_empty():
				facts.append_array([home.id, home.transform, home.revision])
	return hash(facts)


# --- one piece -----------------------------------------------------------------


## The rows of a piece as the graph has it now, also while a command holds back the news, and
## of a piece that is not in the graph at all (BM6.2).
func rows_now(segment: RoadSegment) -> Array[Dictionary]:
	var known: Dictionary = _pieces.get(segment.id, {})
	if not known.is_empty() and known["print"] == _print_of(segment):
		return known["rows"]
	_registry = ServiceLocator.get_service(&"buildings")
	return _rows_of(segment, 0, StreetZones.bounds(PathShape.flat(segment.control_points)).grow(widest_of(segment) * 0.5 + 0.5))


func _rows_of(segment: RoadSegment, revision: int, area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var surface := _kind(segment)
	if surface.is_empty() or segment.is_bridge:
		var raised := StreetHeights.tops_of(segment, 0.0, 0.0,
			heights.raise_at(segment.start_node_id), heights.raise_at(segment.end_node_id))
		if raised.is_empty():
			return out
		var line: PackedVector2Array = raised["line"]
		var tops: PackedFloat32Array = raised["tops"]
		var halves := PackedFloat32Array()
		var offsets := PackedFloat32Array()
		for i in line.size():
			tops[i] += RoadProfile.CURB_RISE + RoadMeshBuilder.SURFACE_LIFT_M
			halves.append(float(raised["half"]))
			offsets.append(tops[i] - grade_at(line[i]))
		out.append(_row(segment, surface, line, halves, offsets, tops, [&"", &""] as Array[StringName], revision, _ends_here(segment, true), _ends_here(segment, false)))
		return out
	var fine := PathShape.resample(PathShape.flat(segment.control_points), PathShape.widths_of(segment))
	var points: PackedVector2Array = fine["points"]
	var widths: PackedFloat32Array = fine["widths"]
	var length := PathShape.lengths(points)[-1]
	var zones := StreetZones.of(_network).near(area)
	var walls: Array[PackedVector2Array] = []
	var floors: Array[PackedVector2Array] = []
	if _registry != null and _registry.has_method(&"query_aabb"):
		for home: BuildingInstance in _registry.call(&"query_aabb", area):
			walls.append(home.get_footprint_world())
		for home: BuildingInstance in _registry.call(&"query_aabb", area.grow(PathDoors.PORCH_M)):
			floors.append_array(_floors_of(home, area))
	var covered: Array[Vector2] = []
	if not zones.is_empty() or not walls.is_empty() or not floors.is_empty():
		covered = StreetZones.stretches(points, func(point: Vector2) -> bool:
			return StreetZones.covers(zones, point) or _inside(walls, point) or _inside(floors, point))
	if not floors.is_empty():
		# A path that ends at the steps touches them; that is no interruption.
		covered = covered.filter(func(part: Vector2) -> bool: return part.y - part.x > 0.05)
	var others := _others(segment, surface, area)
	for run in PathRules.outside(covered, length, SHORTEST_ROW_M):
		var piece := PathShape.slice(points, widths, PackedInt32Array(), run.x, run.y)
		out.append(_surfaced_row(segment, surface, piece, run, length, others, walls, revision))
	return out


## The floors and steps of a house's decks and porches that lie over `area` close to the ground.
## Built after a path, they interrupt it as the house does; a high balcony does not (BM11.4).
func _floors_of(home: BuildingInstance, area: Rect2) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var porches := PathDoors.porches(home)
	if porches.is_empty():
		return out
	var known: Dictionary = _decks.get(home.id, {})
	if known.is_empty() or not is_same(known["porches"], porches):
		known = {"porches": porches, "area": Rect2(), "floors": []}
		for porch: Dictionary in porches:
			for piece: Dictionary in porch["floors"]:
				var rect := StreetZones.bounds(piece["outline"])
				known["area"] = rect if (known["floors"] as Array).is_empty() else (known["area"] as Rect2).merge(rect)
				# The ground floor's level counts anywhere; above it only what is too low to pass.
				(known["floors"] as Array).append([rect, piece["outline"], -INF if int(porch["level"]) == 0 else float(piece.get("y_end", piece["y"]))])
		_decks[home.id] = known
	if not (known["area"] as Rect2).intersects(area):
		return out
	for floor: Array in known["floors"]:
		if (floor[0] as Rect2).intersects(area) and float(floor[2]) < grade_at((floor[0] as Rect2).get_center()) + HEADROOM_M:
			out.append(floor[1])
	return out


static func _inside(walls: Array[PackedVector2Array], point: Vector2) -> bool:
	for wall in walls:
		if wall.size() >= 3 and Geometry2D.is_point_in_polygon(point, wall):
			return true
	return false


## The rows of the paths that cover this one, the strongest last.
func _others(segment: RoadSegment, surface: StringName, area: Rect2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in get_ribbons(area.grow(NEAR_M)):
		if row["path_id"] != segment.path_id and PathSurfaces.covers(row["surface"], row["path_id"], surface, segment.path_id):
			out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["path_id"] != b["path_id"]:
			return PathSurfaces.covers(b["surface"], b["path_id"], a["surface"], a["path_id"])
		return String(a["piece_id"]) < String(b["piece_id"]))
	return out


## `run`: where the piece lies on its segment, in metres of `length`.
func _surfaced_row(segment: RoadSegment, surface: StringName, piece: Dictionary, run: Vector2,
	length: float, others: Array[Dictionary], walls: Array[PackedVector2Array], revision: int) -> Dictionary:
	var points: PackedVector2Array = piece["points"]
	var widths: PackedFloat32Array = piece["widths"]
	var halves := PackedFloat32Array()
	var offsets := PackedFloat32Array()
	var grades := PackedFloat32Array()
	var facts := PathSurfaces.row(surface)
	for i in points.size():
		halves.append(widths[i] * 0.5)
		offsets.append(float(facts["offset_m"]))
		grades.append(grade_at(points[i]))
	var at := PathShape.lengths(points)
	var level: bool = facts["level"]
	var decks := PackedFloat32Array()
	if level:
		decks = _deck(points, halves, grades)
		for i in points.size():
			offsets[i] = decks[i] - grades[i]
	var meets: Array[StringName] = [&"", &""]
	# The two ends: a sidewalk, another piece of the same kind, or the lawn.
	for first: bool in [true, false]:
		var end := 0 if first else points.size() - 1
		var cut := run.x > 0.001 if first else run.y < length - 0.001
		var inward := points[1] - points[0] if first else points[-2] - points[-1]
		var target := NAN
		if cut or _ends_here(segment, first):
			# A garden path has a node of its own right at the sidewalk or the wall.
			var beyond := points[end] - inward.normalized() * 0.1
			var street := heights.height_at(beyond)
			if not is_nan(street):
				meets[0 if first else 1] = &"street"
			elif cut or _inside(walls, beyond):
				meets[0 if first else 1] = &"wall"
			if not is_nan(street):
				target = street - grades[end]
		if is_nan(target) and level and not cut:
			target = _deck_end(segment, first, decks[end], grades[end])
		if not is_nan(target):
			_ramp(offsets, at, first, target)
	for other in others:
		_dive(points, offsets, other, surface, grades)
	if level:
		for i in points.size():
			decks[i] = grades[i] + offsets[i]
	return _row(segment, surface, points, halves, offsets, decks, meets, revision,
		run.x <= 0.001 and _ends_here(segment, true), run.y >= length - 0.001 and _ends_here(segment, false))


## Bring one end of a row to `target`, gently, over at most half of it.
static func _ramp(offsets: PackedFloat32Array, at: PackedFloat32Array, first: bool, target: float) -> void:
	var end := 0 if first else at.size() - 1
	var step := target - offsets[end]
	var reach := ramp_length(step, at[-1])
	for i in at.size():
		var away := at[i] if first else at[-1] - at[i]
		if away < reach:
			offsets[i] += step * (1.0 - away / reach)


static func ramp_length(step: float, length: float) -> float:
	return minf(maxf(SHORTEST_RAMP_M, absf(step) / SLOPE), length * 0.5)


## Follow a stronger path down (or up) where it runs over this one.
func _dive(points: PackedVector2Array, offsets: PackedFloat32Array, other: Dictionary, surface: StringName, grades: PackedFloat32Array) -> void:
	var line: PackedVector2Array = other["points"]
	var halves: PackedFloat32Array = other["half_widths"]
	var theirs: PackedFloat32Array = other["offsets"]
	var level: PackedFloat32Array = other["level_y"]
	# Earth and gravel end at grade below something built: its sides stand on level ground.
	var under := PathSurfaces.is_drawn_by_terrain(surface) and not PathSurfaces.is_drawn_by_terrain(other["surface"])
	if bool(other["bridge"]) or (under and other["surface"] == PathSurfaces.BOARDWALK):
		return
	var reach := CROSSING_RAMP_M
	var box: Rect2 = other["area"]
	for i in points.size():
		if not box.grow(3.0).has_point(points[i]):
			continue
		var near := PathShape.nearest(line, points[i])
		var k: int = near["index"]
		var part := clampf(line[k].distance_to(near["point"]) / maxf(line[k].distance_to(line[k + 1]), 0.0001), 0.0, 1.0)
		var gap := float(near["distance"]) - lerpf(halves[k], halves[k + 1], part)
		var target := 0.0 if under else lerpf(theirs[k], theirs[k + 1], part)
		if not under and not level.is_empty():
			target = lerpf(level[k], level[k + 1], part) - grades[i]
		if not under:
			reach = maxf(CROSSING_RAMP_M, absf(target - offsets[i]) / SLOPE)
		if gap < reach:
			offsets[i] = lerpf(target, offsets[i], clampf(gap / reach, 0.0, 1.0))


## A path is closed where it really stops: no other piece goes on from there.
func _ends_here(segment: RoadSegment, first: bool) -> bool:
	var node := _network.get_road_node(segment.start_node_id if first else segment.end_node_id)
	return node == null or node.segment_ids.size() < 2


# --- boardwalks ----------------------------------------------------------------


## The deck above every point: flat across, clear of the ground, smooth along.
static func _deck(points: PackedVector2Array, halves: PackedFloat32Array, grades: PackedFloat32Array) -> PackedFloat32Array:
	var count := points.size()
	var need := PackedFloat32Array()
	var rise := float(PathSurfaces.row(PathSurfaces.BOARDWALK)["offset_m"])
	for i in count:
		var along := points[mini(i + 1, count - 1)] - points[maxi(i - 1, 0)]
		var side := along.normalized().orthogonal() * halves[i]
		var top := grades[i]
		var lanes := maxi(1, ceili(halves[i] / 0.5))
		for k in range(-lanes, lanes + 1):
			top = maxf(top, grade_at(points[i] + side * (float(k) / lanes)))
		need.append(maxf(grades[i] + rise, top + DECK_CLEAR_M))
	# The highest of the neighbourhood, then its mean: never below what a point needs.
	var high := PackedFloat32Array()
	for i in count:
		var most := need[i]
		for k in range(maxi(0, i - DECK_SMOOTH), mini(count, i + DECK_SMOOTH + 1)):
			most = maxf(most, need[k])
		high.append(most)
	var out := PackedFloat32Array()
	for i in count:
		var total := 0.0
		var number := 0
		for k in range(maxi(0, i - DECK_SMOOTH), mini(count, i + DECK_SMOOTH + 1)):
			total += high[k]
			number += 1
		out.append(total / number)
	return out


## Where a deck ends: level with the deck that goes on there, on the path it meets, or one
## low step above the lawn. Returns the offset from the grade.
func _deck_end(segment: RoadSegment, first: bool, own: float, grade: float) -> float:
	var node := _network.get_road_node(segment.start_node_id if first else segment.end_node_id)
	if node == null:
		return DECK_END_M
	var decks := own
	var joined := false
	var met := -INF
	for id: StringName in node.segment_ids:
		var other := _network.get_segment(id)
		if other == null or other == segment or other.profile == null or not other.profile.is_path():
			continue
		var kind := _kind(other)
		if kind == PathSurfaces.BOARDWALK:
			joined = true
			decks = maxf(decks, _deck_height_at(other, other.start_node_id == node.id))
		elif kind.is_empty():
			joined = true # it stands above the deck; the crossing rule lifts the deck to it
		else:
			met = maxf(met, float(PathSurfaces.row(kind)["offset_m"]))
	if joined:
		return decks - grade
	return maxf(met, 0.0) + 0.01 if met > -INF else DECK_END_M


## How high another deck would stand at one of its ends if it were alone.
static func _deck_height_at(segment: RoadSegment, first: bool) -> float:
	var fine := PathShape.resample(PathShape.flat(segment.control_points), PathShape.widths_of(segment))
	var points: PackedVector2Array = fine["points"]
	var widths: PackedFloat32Array = fine["widths"]
	if not first:
		points.reverse()
		widths.reverse()
	var take := mini(points.size(), DECK_SMOOTH * 2 + 2)
	points = points.slice(0, take)
	var halves := PackedFloat32Array()
	var grades := PackedFloat32Array()
	for i in take:
		halves.append(widths[i] * 0.5)
		grades.append(grade_at(points[i]))
	return _deck(points, halves, grades)[0]


# --- the row -------------------------------------------------------------------


static func _row(segment: RoadSegment, surface: StringName, points: PackedVector2Array, halves: PackedFloat32Array,
	offsets: PackedFloat32Array, level: PackedFloat32Array, meets: Array[StringName], revision: int, closed_start: bool, closed_end: bool) -> Dictionary:
	var widest := 0.0
	for half in halves:
		widest = maxf(widest, half)
	var row := {"path_id": segment.path_id, "piece_id": segment.id, "lot_id": segment.lot_id,
		"surface": surface, "edge": PathSurfaces.edge_or_default(surface, segment.profile.edge) if not surface.is_empty() else &"",
		"points": points, "half_widths": halves, "offsets": offsets, "level_y": level,
		"area": StreetZones.bounds(points).grow(widest + float(PathSurfaces.row(surface).get("feather_m", 0.0))),
		"closed_start": closed_start, "closed_end": closed_end, "meets": meets, "bridge": segment.is_bridge}
	row["print"] = hash(row)
	row["revision"] = revision
	return row
