
extends RefCounted
## What a road may not do to lots and buildings: be laid through them, or be taken
## away from in front of an occupied one. Every answer is a player sentence, empty
## when the edit is allowed, so the preview, the command and the notice say one thing.
##
## Lots and buildings are read through ServiceLocator; with neither there is nothing
## to protect.

## A road may brush a lot line or a wall this closely.
const TOUCH_M := 0.5
## A lot fronts a road when its outline runs this close outside the road's edge...
const FRONTAGE_REACH_M := 6.0
## ...for at least this many metres.
const MIN_FRONTAGE_M := 3.0


## A RoadNetwork plan: a new road, a moved end or a changed road type.
static func plan_problem(plan: Dictionary, network: RoadNetwork) -> String:
	if plan.has("path"):
		return PathRules.problem(plan, network) if network != null else ""
	var profile: RoadProfile = plan.get("profile")
	if profile == null or network == null:
		return ""
	var width := profile.get_total_width()
	var edited := network.get_segment(StringName(str(plan.get("edited_id", ""))))
	if bool(plan.get("replace_profile", false)):
		# The road is already there; only a wider one can reach something new.
		if edited == null or width <= edited.get_total_width():
			return ""
		return corridor_problem(edited.get_plan_polyline(), width)
	var draft: Variant = plan.get("draft")
	if not (draft is PackedVector3Array):
		return ""
	var points := _flat(draft as PackedVector3Array)
	var problem := corridor_problem(points, width)
	if problem.is_empty() and edited != null:
		problem = removal_problem(network, edited, points)
	return problem


static func corridor_problem(points: PackedVector2Array, total_width: float) -> String:
	if points.size() < 2:
		return ""
	var homes := {}
	var lots := {}
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	var half := maxf(total_width * 0.5 - TOUCH_M, 0.25)
	for piece in Geometry2D.offset_polyline(points, half, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT):
		if Geometry2D.is_polygon_clockwise(piece):
			continue
		if registry != null:
			for instance in registry.overlaps_polygon(piece):
				homes[instance.id] = true
		if parcels != null:
			for lot in parcels.parcels_intersecting_polygon(piece):
				lots[lot.id] = true
	if not homes.is_empty():
		return "This road would run through %s. Bulldoze %s first, or route around." % [
			_count(homes.size(), "building"), "it" if homes.size() == 1 else "them"]
	if not lots.is_empty():
		return "This road would cross %s. Remove %s first, or route around." % [
			_count(lots.size(), "lot"), "it" if lots.size() == 1 else "them"]
	return ""


## Refuse to take `segment` away when an occupied lot would be left without a street.
## `replacement` is the line that takes its place, for a moved road. `without` has the ids
## of buildings and roads as keys that count as gone already (a bulldozer marquee).
static func removal_problem(
	network: RoadNetwork, segment: RoadSegment, replacement := PackedVector2Array(), without := {}
) -> String:
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
	if network == null or segment == null or registry == null or parcels == null or segment.is_private():
		return ""
	var gone := segment.get_plan_polyline()
	var half := segment.get_total_width() * 0.5
	# Only lots and streets near the one being taken away can matter. A large district
	# has hundreds of both, and a moved road asks on every mouse movement.
	var reach := maxf(BuildingLotPolicy.DEFAULT_ACCESS_DISTANCE_M, half + FRONTAGE_REACH_M)
	var near := _bounds(gone).grow(reach)
	var wider := near.grow(BuildingLotPolicy.DEFAULT_ACCESS_DISTANCE_M * 2.0)
	var others: Array[Dictionary] = []
	for other in network.get_segments():
		if other != segment and not without.has(other.id) and not other.is_private() and wider.intersects(_bounds(other.get_plan_polyline()).grow(1.0)):
			others.append({"line": other.get_plan_polyline(), "half": other.get_total_width() * 0.5})
	if replacement.size() >= 2:
		others.append({"line": replacement, "half": segment.get_total_width() * 0.5})
	var stranded := 0
	for lot in parcels.get_parcels():
		var homes: Array[BuildingInstance] = []
		for id in lot.building_ids:
			var home := registry.get_instance(id)
			if home != null and not without.has(id):
				homes.append(home)
		if homes.is_empty() or not near.intersects(_bounds(lot.get_polygon())):
			continue
		if _loses_frontage(lot.get_polygon(), gone, half, others) or _loses_access(homes, gone, others):
			stranded += 1
	if stranded == 0:
		return ""
	return "%s would lose %s street. Bulldoze %s first, or build another road beside %s." % [
		_count(stranded, "building"), "its" if stranded == 1 else "their",
		"it" if stranded == 1 else "them", "it" if stranded == 1 else "them"]


static func _loses_frontage(
	lot: PackedVector2Array, gone: PackedVector2Array, half: float, others: Array[Dictionary]
) -> bool:
	if _frontage_m(lot, gone, half, true) < MIN_FRONTAGE_M:
		return false
	for other in others:
		# Past a road's end is not alongside it, or the next block of a split street
		# would count as frontage for the block being removed.
		if _frontage_m(lot, other["line"], other["half"], false) >= MIN_FRONTAGE_M:
			return false
	return true


## The placement rule's access distance, for a building set well back from the lot line.
static func _loses_access(
	homes: Array[BuildingInstance], gone: PackedVector2Array, others: Array[Dictionary]
) -> bool:
	var reach := BuildingLotPolicy.DEFAULT_ACCESS_DISTANCE_M
	for home in homes:
		var outline := home.get_footprint_world()
		if _distance(outline, gone) > reach:
			continue
		var served := false
		for other in others:
			if _distance(outline, other["line"]) <= reach:
				served = true
				break
		if not served:
			return true
	return false


## Metres of the lot outline that run within reach of the road.
static func _frontage_m(
	lot: PackedVector2Array, road: PackedVector2Array, half: float, count_ends: bool
) -> int:
	if road.size() < 2:
		return 0
	var reach := half + FRONTAGE_REACH_M
	var metres := 0
	for index in lot.size():
		var a := lot[index]
		var b := lot[(index + 1) % lot.size()]
		var steps := maxi(1, int(ceil(a.distance_to(b))))
		for step in steps:
			var point := a.lerp(b, (step + 0.5) / float(steps))
			var nearest := _nearest(point, road)
			if point.distance_to(nearest) > reach:
				continue
			if count_ends or (nearest.distance_to(road[0]) > 0.05
					and nearest.distance_to(road[road.size() - 1]) > 0.05):
				metres += 1
	return metres


static func _nearest(point: Vector2, line: PackedVector2Array) -> Vector2:
	var best := line[0]
	for index in line.size() - 1:
		var candidate := Geometry2D.get_closest_point_to_segment(point, line[index], line[index + 1])
		if point.distance_squared_to(candidate) < point.distance_squared_to(best):
			best = candidate
	return best


static func _distance(outline: PackedVector2Array, line: PackedVector2Array) -> float:
	var best := INF
	if line.size() < 2:
		return best
	for point in outline:
		best = minf(best, point.distance_to(_nearest(point, line)))
	return best


static func _bounds(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var area := Rect2(points[0], Vector2.ZERO)
	for point in points:
		area = area.expand(point)
	return area


static func _flat(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point in points:
		out.append(Vector2(point.x, point.z))
	return out


static func _count(number: int, noun: String) -> String:
	return "%d %s%s" % [number, noun, "" if number == 1 else "s"]
