class_name PathPlan
extends RefCounted
## Plans and builds pedestrian paths in the road graph (BM5.1). Planning reads only; the
## result goes to RoadCommand, which charges `charge_cents` and calls apply() through the
## network. Preview and command therefore share one plan.
##
## A public path joins streets and splits them, as roads do. A private one, on a lot, ends
## at the sidewalk in a node of its own. Paths that meet always share a node.

const MIN_LENGTH_M := 1.0
## A stub shorter than this past a crossing is left off.
const STUB_M := 0.6
## How near a node a crossing goes through that node instead of cutting beside it.
const STREET_GUARD_M := RoadNetwork.JACKKNIFE_GUARD_M
const PATH_GUARD_M := 0.8
const MIN_STREET_ANGLE_DEG := 30.0
const SAME_PLACE_M := 0.4
## Two cuts of one street need this much of it between them.
const SHORTEST_STREET_M := 2.0
## A public path with less than this beside the streets is drawn on a street, not next to it.
const SHORTEST_OPEN_M := 0.5
## Where the ground lies this far below or above a sidewalk, the way up to it may rise by at
## most STEEPEST metres per metre.
const SIDEWALK_STEP_M := 0.6
const STEEPEST := 0.5


## One stroke or one reshaped piece.
## request: grips (PackedVector2Array), widths (PackedFloat32Array, one per grip) or width,
## curved (bool), surface, edge; for a reshape also piece (segment id).
static func stroke(network: RoadNetwork, request: Dictionary) -> Dictionary:
	var grips: PackedVector2Array = request["grips"].duplicate()
	var widths := PackedFloat32Array()
	for i in grips.size():
		var given: PackedFloat32Array = request.get("widths", PackedFloat32Array())
		widths.append(clampf(given[i] if i < given.size() else float(request.get("width", 1.4)),
			PathSurfaces.WIDTH_MIN_M, PathSurfaces.WIDTH_MAX_M))
	for i in range(grips.size() - 1, 0, -1):
		if grips[i].distance_to(grips[i - 1]) < PathShape.MIN_HANDLE_GAP_M:
			grips.remove_at(i)
			widths.remove_at(i)
	if network == null or grips.size() < 2:
		return _no("Paths need to be at least 1 m long. Drag farther.")
	var edited := network.get_segment(request.get("piece", &""))
	var curved := bool(request.get("curved", true))
	var zones := StreetZones.of(network).near(StreetZones.bounds(grips).grow(40.0))
	var line := PathShape.build(grips, widths, curved)

	# Whose path is it? The part under a street does not count, nor a tip inside a wall.
	line = _leave_buildings(line)
	if line.is_empty():
		return _no("This path would run through a building. Go around it.")
	var porches := PathPorches.near(StreetZones.bounds(line["points"]))
	line = PathPorches.leave(line, porches)
	if line.has("reason"):
		return _no(line["reason"], line)
	var place := PathRules.place(line["points"], line["widths"], zones)
	if not str(place["reason"]).is_empty():
		return _no(place["reason"], line)
	var lot: StringName = place["lot"]

	# Tie the two ends to what they touch.
	var tips: Array[Dictionary] = [{}, {}]
	var open := PathRules.open_runs(line["points"], zones)
	var beside := 0.0
	for run in open:
		beside += run.y - run.x
	if beside < SHORTEST_OPEN_M and PathShape.lengths(line["points"])[-1] >= MIN_LENGTH_M:
		if PathDoors.near(line["points"][0], 1.0).is_empty() and PathDoors.near(line["points"][-1], 1.0).is_empty():
			return _no("Draw the path beside the street, not on it.", line)
		return _no("This door is right at the sidewalk. It needs no path.", line)
	var cut_short := false
	if not lot.is_empty():
		if open.is_empty():
			return _no("Draw the path beside the street, not on it.", line)
		var end := PathShape.lengths(line["points"])[-1]
		if open.size() > 1:
			return _no("A garden path ends at the sidewalk. Draw the part beyond the street as a path of its own.", line)
		if open[0] != Vector2(0.0, end):
			line = PathShape.slice(line["points"], line["widths"], line["handles"], open[0].x, open[0].y)
			cut_short = true
	var points: PackedVector2Array = line["points"]
	var moved := false
	for side in 2:
		var spot := points[0] if side == 0 else points[-1]
		if edited != null:
			var node := network.get_road_node(edited.start_node_id if side == 0 else edited.end_node_id)
			if node != null and node.segment_ids.size() > 1:
				tips[side] = {"node": node.id, "at": node.get_position_2d()}
				moved = moved or node.get_position_2d().distance_to(spot) > 0.001
				continue
		tips[side] = _tip(network, spot, lot.is_empty(), zones, edited)
		if lot.is_empty() and _crosses_from_here(network, line, side, zones):
			tips[side] = {} # drawn from one sidewalk to the other: the crossing ties it
		if tips[side].has("at"):
			moved = moved or (tips[side]["at"] as Vector2).distance_to(spot) > 0.001
	if tips[0].has("node") and tips[0].get("node") == tips[1].get("node"):
		return _no("A path can't end where it starts. Draw a loop as two paths.", line)
	if moved:
		var grabbed: PackedInt32Array = line["handles"]
		grips = PackedVector2Array()
		widths = PackedFloat32Array()
		for index in grabbed:
			grips.append(points[index])
			widths.append(line["widths"][index])
		for side in 2:
			if not tips[side].has("at"):
				continue
			var at: Vector2 = tips[side]["at"]
			var tip := 0 if side == 0 else grips.size() - 1
			# A step onto the street gets a point of its own, so the drawn line keeps its course.
			if grips[tip].distance_to(at) > 1.0 and edited == null:
				grips.insert(0 if side == 0 else grips.size(), at)
				widths.insert(0 if side == 0 else widths.size(), widths[tip])
			else:
				grips[tip] = at
		line = PathShape.build(grips, widths, curved)
		points = line["points"]

	var at := PathShape.lengths(points)
	var length := at[-1]
	if length < MIN_LENGTH_M:
		return _no("The sidewalk is right here. No path is needed." if cut_short else "Paths need to be at least 1 m long. Drag farther.", line)
	if _crosses_itself(points):
		return _no("A path can't cross itself. Draw a loop as two paths.", line)

	var stops := _crossings(network, points, at, tips, edited, lot.is_empty())
	if stops.size() == 1 and stops[0].has("reason"):
		return _no(stops[0]["reason"], line)
	var from := 0.0
	var to := length
	while not stops.is_empty() and float(stops[0]["d"]) < STUB_M:
		tips[0] = stops.pop_front()
		from = tips[0]["d"]
	while not stops.is_empty() and length - float(stops[-1]["d"]) < STUB_M:
		tips[1] = stops.pop_back()
		to = tips[1]["d"]
	tips[0]["d"] = from
	tips[1]["d"] = to
	if to - from < MIN_LENGTH_M:
		return _no("There is a path here already.", line)
	stops.push_front(tips[0])
	stops.append(tips[1])
	for i in range(1, stops.size()):
		if stops[i].has("node") and stops[i].get("node") == stops[i - 1].get("node"):
			return _no("A path can't end where it starts. Draw a loop as two paths.", line)
	if _cuts_too_close(network, stops):
		return _no("This path meets the same road twice in one place. Cross it once, or move the two places apart.", line)
	if moved:
		# The ends went to the middle of a street or path: ask again about the line as it is now.
		var after := PathRules.place(points, line["widths"], zones)
		if not str(after["reason"]).is_empty():
			return _no(after["reason"], line)
		if after["lot"] != lot:
			return _no("This path would cut through a lot. Start or end it on the lot, or go around.", line)

	var surface: StringName = request["surface"]
	var steep := _steep_way_up(network, line, surface, zones)
	if not steep.is_empty():
		return _no(steep, line)
	var profile := profile_for(surface, request.get("edge", &""), line["widths"])
	var price := _price(profile, line, zones)
	if edited != null:
		price = maxi(0, price - _price_of(edited, zones))
	var draft := _on_ground(points)
	return {
		"ok": true, "reason": "", "path": true, "profile": profile, "draft": draft,
		"widths": line["widths"], "handles": line["handles"], "stops": stops, "is_curve": curved,
		"lot_id": lot, "path_id": edited.path_id if edited != null else &"",
		"edited_id": edited.id if edited != null else &"", "source_revision": network.get_revision(),
		"start_position": draft[0], "end_position": draft[-1], "length_m": length, "charge_cents": price,
	}


## Give every piece of a path another surface. The line, the widths and the ids stay.
static func replace(network: RoadNetwork, path_id: StringName, surface: StringName, edge: StringName) -> Dictionary:
	var pieces := pieces_of(network, path_id)
	if pieces.is_empty():
		return _no("Point at a path to change its surface.")
	edge = PathSurfaces.edge_or_default(surface, edge)
	var new_cents := 0
	var old_cents := 0
	var length := 0.0
	var same := true
	for piece in pieces:
		if piece.is_bridge:
			return _no("A bridge keeps its own deck. Pick a path on the ground.")
		if piece.get_total_width() > PathSurfaces.WIDTH_MAX_M + 0.001:
			return _no("This path is wider than %d m. Narrow it first." % int(PathSurfaces.WIDTH_MAX_M))
		var profile := piece.profile
		same = same and profile.surface == surface and PathSurfaces.edge_or_default(surface, profile.edge) == edge
		var line := _line_of(piece)
		var zones := StreetZones.of(network).near(StreetZones.bounds(line["points"]).grow(1.0))
		new_cents += _price(profile_for(surface, edge, line["widths"]), line, zones)
		old_cents += _price_of(piece, zones)
		length += piece.get_length()
	if same:
		return _no("This path already looks like that. Pick another surface.")
	var middle := pieces[0].sample_point(pieces[0].get_length() * 0.5)
	return {
		"ok": true, "reason": "", "path": true, "replace_surface": true, "path_id": path_id,
		"surface": surface, "edge": edge, "profile": profile_for(surface, edge, PathShape.widths_of(pieces[0])),
		"source_revision": network.get_revision(), "length_m": length, "charge_cents": maxi(0, new_cents - old_cents),
		"start_position": middle, "end_position": middle,
	}


static func pieces_of(network: RoadNetwork, path_id: StringName) -> Array[RoadSegment]:
	var out: Array[RoadSegment] = []
	if network != null and not path_id.is_empty():
		for segment in network.get_segments():
			if segment.path_id == path_id and segment.profile != null and segment.profile.is_path():
				out.append(segment)
	return out


static func profile_for(surface: StringName, edge: StringName, widths: PackedFloat32Array) -> RoadProfile:
	var widest := PathSurfaces.WIDTH_MIN_M
	for width in widths:
		widest = maxf(widest, width)
	var profile := RoadProfile.new()
	profile.profile_id = StringName("path_%s" % surface)
	profile.display_name = "%s path" % PathSurfaces.label(surface) if surface != PathSurfaces.STEPPING_STONES else PathSurfaces.label(surface)
	profile.kind = RoadProfile.Kind.WALKWAY
	profile.sidewalk_l = widest * 0.5
	profile.sidewalk_r = widest * 0.5
	profile.surface = surface
	profile.edge = PathSurfaces.edge_or_default(surface, edge)
	profile.sanitise()
	profile.recompute_cost()
	return profile


# --- carrying it out ------------------------------------------------------------


## False when the graph no longer fits the plan; the caller restores its snapshot.
static func apply(network: RoadNetwork, plan: Dictionary) -> bool:
	if int(plan["source_revision"]) != network.get_revision():
		return false
	if plan.get("replace_surface", false):
		for piece in pieces_of(network, plan["path_id"]):
			piece.profile = profile_for(plan["surface"], plan["edge"], PathShape.widths_of(piece))
			piece.handles = PathShape.handles_of(piece)
		network._bump()
		return true
	var edited := network.get_segment(plan["edited_id"])
	var path_id: StringName = plan["path_id"]
	if path_id.is_empty():
		path_id = Ids.next(&"path")
	var stops: Array = plan["stops"]
	var points := PathShape.flat(plan["draft"])
	var keep := &"" ## a reshaped piece without new crossings keeps its id
	var ends: Array[StringName] = [&"", &""]
	if edited != null:
		ends = [edited.start_node_id, edited.end_node_id]
		if stops.size() == 2:
			keep = edited.id
		network._remove_segment_raw(edited.id, false)
	var made: Array[StringName] = []
	var halves := {} ## segment id -> what it has been cut into so far
	for i in stops.size():
		var stop: Dictionary = stops[i]
		var spot := PathShape.point_at(points, PathShape.lengths(points), stop["d"])
		if stop.has("node"):
			if network.get_road_node(stop["node"]) == null:
				return false
			made.append(stop["node"])
		elif stop.has("host"):
			var node_id := _cut(network, stop["host"], stop["at"], halves)
			if node_id.is_empty():
				return false
			made.append(node_id)
		else:
			var own: RoadNode = network.get_road_node(ends[0 if i == 0 else 1]) if i in [0, stops.size() - 1] else null
			if own != null and own.segment_ids.is_empty():
				own.position = _ground(spot)
				made.append(own.id)
			else:
				made.append(network._add_node_raw(_ground(spot)).id)
	for id in ends:
		var left := network.get_road_node(id)
		if left != null and left.segment_ids.is_empty() and not made.has(id):
			network._nodes.erase(id)
	for i in range(1, stops.size()):
		var part := PathShape.slice(points, plan["widths"], plan["handles"], stops[i - 1]["d"], stops[i]["d"])
		var profile := profile_for(plan["profile"].surface, plan["profile"].edge, part["widths"])
		var piece := network._add_segment_raw(made[i - 1], made[i], profile, _on_ground(part["points"]), keep)
		if piece == null:
			return false
		PathShape.put(piece, part)
		piece.path_id = path_id
		piece.lot_id = plan["lot_id"]
		piece.is_curve = plan["is_curve"]
		piece.speed_limit_kph = 5.0
	network._recompute_uv_origins()
	return true


## Cut a street or path at a place and return the new node, "" when it cannot be cut.
static func _cut(network: RoadNetwork, host: StringName, at: Vector2, halves: Dictionary) -> StringName:
	var best: RoadSegment = null
	var nearest := {"distance": 1.0}
	for id: StringName in halves.get(host, [host]):
		var piece := network.get_segment(id)
		if piece != null:
			var found := PathShape.nearest(PathShape.flat(piece.control_points), at)
			if float(found["distance"]) < float(nearest["distance"]):
				nearest = found
				best = piece
	if best == null:
		return &""
	var list: Array = halves.get(host, [host])
	list.erase(best.id)
	var node_id := &""
	if best.profile != null and best.profile.is_surfaced():
		var node := network._add_node_raw(_ground(nearest["point"]))
		node_id = node.id
		network._remove_segment_raw(best.id, false)
		var a := network._add_segment_raw(best.start_node_id, node.id, best.profile)
		var b := network._add_segment_raw(node.id, best.end_node_id, best.profile)
		if a == null or b == null:
			return &""
		PathShape.share(best, nearest["d"], a, b)
		for half: RoadSegment in [a, b]:
			half.is_curve = best.is_curve
			half.speed_limit_kph = best.speed_limit_kph
			half.lane_markings = best.lane_markings
		list.append_array([a.id, b.id])
	else:
		var located := network._closest_on_segment(best, at)
		if best.is_bridge or located.is_empty() or minf(located["d"], best.get_length() - float(located["d"])) < 0.1:
			return &""
		var split := network._split_raw(best, located["d"])
		node_id = split["node_id"]
		list.append_array([split["segment_a"], split["segment_b"]])
	halves[host] = list
	return node_id


# --- planning helpers -------------------------------------------------------------


## What a free end touches: {"node", "at"}, {"host", "at"} or {}.
static func _tip(network: RoadNetwork, spot: Vector2, public: bool, zones: Array[Dictionary], edited: RoadSegment) -> Dictionary:
	var best := {}
	var nearest := INF
	var on_street := public and StreetZones.covers(zones, spot)
	for id in network._segments_near(spot, 20.0):
		var other := network.get_segment(id)
		if other == null or other == edited or other.profile == null or other.is_bridge and not other.profile.is_path():
			continue
		var path := other.profile.is_path()
		if path == on_street or (not path and not public):
			continue
		var line := PathShape.flat(other.control_points) if path else other.get_plan_polyline()
		var found := PathShape.nearest(line, spot)
		var reach := other.get_total_width() * 0.5 + (0.3 if path else 1.0)
		if float(found["distance"]) > reach or float(found["distance"]) >= nearest:
			continue
		nearest = found["distance"]
		best = _stop_on(network, other, found["point"], found["d"], PathShape.lengths(line)[-1])
	if best.is_empty() and on_street:
		# On the paving of a junction, beside every arm.
		var node := network.find_node_within(spot, 14.0)
		if node != null and not StreetZones.arms(network, node).is_empty():
			best = {"node": node.id, "at": node.get_position_2d()}
	return best


## Whether the line, on its way out from under the street its end lies on, crosses a street.
static func _crosses_from_here(network: RoadNetwork, drawn: Dictionary, side: int, zones: Array[Dictionary]) -> bool:
	var points: PackedVector2Array = drawn["points"]
	var end := PathShape.lengths(points)[-1]
	var open := PathRules.open_runs(points, zones)
	var from := 0.0 if side == 0 or open.is_empty() else open[-1].y
	var to := end if side == 1 or open.is_empty() else open[0].x
	if to - from < 0.01:
		return false
	var part: PackedVector2Array = PathShape.slice(points, drawn["widths"], PackedInt32Array(), from, to)["points"]
	for id in network._segments_in_rect(StreetZones.bounds(part).grow(1.0)):
		var other := network.get_segment(id)
		if other == null or other.profile == null or other.profile.is_path() or other.is_bridge:
			continue
		var line := other.get_plan_polyline()
		for i in range(1, part.size()):
			for j in range(1, line.size()):
				if Geometry2D.segment_intersects_segment(part[i - 1], part[i], line[j - 1], line[j]) != null:
					return true
	return false


## Why the path can't be walked where it meets a sidewalk far above or below the ground, "" when
## it can. The same way up as PathRibbons lays.
static func _steep_way_up(network: RoadNetwork, line: Dictionary, surface: StringName, zones: Array[Dictionary]) -> String:
	var ribbons := ServiceLocator.get_service(PathRibbons.SERVICE_KEY) as PathRibbons
	if ribbons == null or zones.is_empty() or RoadService.get_network() != network:
		return ""
	var points: PackedVector2Array = line["points"]
	var at := PathShape.lengths(points)
	var rise := float(PathSurfaces.row(surface).get("offset_m", 0.0))
	for run in PathRules.open_runs(points, zones):
		for first: bool in [true, false]:
			var from := run.x if first else run.y
			var inward := 1.0 if first else -1.0
			var tip := PathShape.point_at(points, at, from)
			var ahead := (PathShape.point_at(points, at, from + inward * minf(0.5, run.y - run.x)) - tip).normalized()
			var walk := ribbons.heights.height_at(tip - ahead * 0.1)
			if is_nan(walk):
				continue
			var step := walk - PathRibbons.grade_at(tip) - rise
			var reach := PathRibbons.ramp_length(step, run.y - run.x)
			var before := walk
			var steepest := 0.0
			var farthest := 0.0
			var d := 0.0
			while d < minf(maxf(reach, 3.0), run.y - run.x - 1.0):
				d += 1.0
				var height := PathRibbons.grade_at(PathShape.point_at(points, at, from + inward * d)) + rise + step * maxf(0.0, 1.0 - d / reach)
				steepest = maxf(steepest, absf(height - before))
				if absf(walk - height) > absf(farthest):
					farthest = walk - height
				before = height
			if steepest > STEEPEST and absf(farthest) > SIDEWALK_STEP_M:
				return "The sidewalk is %.1f m %s the ground here, too steep to walk. Level the ground up to it, or draw a longer path." % [
					absf(farthest), "above" if farthest > 0.0 else "below"]
	return ""


## Two cuts in one road that would leave next to nothing between them.
static func _cuts_too_close(network: RoadNetwork, stops: Array[Dictionary]) -> bool:
	var cuts := {} # host -> distances along it
	for stop in stops:
		if not stop.has("host"):
			continue
		var host := network.get_segment(stop["host"])
		var path := host.profile.is_path()
		var d := float(PathShape.nearest(PathShape.flat(host.control_points) if path else host.get_plan_polyline(), stop["at"])["d"])
		for other: float in cuts.get(host.id, []):
			if absf(d - other) < (SAME_PLACE_M if path else SHORTEST_STREET_M):
				return true
		cuts.get_or_add(host.id, []).append(d)
	return false


## A place on another segment: its node when one is near, else a cut.
static func _stop_on(network: RoadNetwork, other: RoadSegment, point: Vector2, along: float, length: float) -> Dictionary:
	var guard := PATH_GUARD_M if other.profile.is_surfaced() else STREET_GUARD_M + 0.05
	if other.is_bridge:
		guard = INF
	if minf(along, length - along) < guard:
		var node := network.get_road_node(other.start_node_id if along < length - along else other.end_node_id)
		return {"node": node.id, "at": node.get_position_2d()}
	return {"host": other.id, "at": point}


## Every place where the line meets another road or path, in order. A refusal comes back
## as a single row with a reason.
static func _crossings(network: RoadNetwork, points: PackedVector2Array, at: PackedFloat32Array,
	tips: Array[Dictionary], edited: RoadSegment, public: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := at[-1]
	var held := {} ## nodes and hosts the ends are tied to
	for side in 2:
		for key: String in ["node", "host"]:
			if tips[side].has(key):
				held[[key, tips[side][key], side]] = true
	for id in network._segments_in_rect(StreetZones.bounds(points).grow(1.0)):
		var other := network.get_segment(id)
		if other == null or other == edited or other.profile == null or other.control_points.size() < 2:
			continue
		var street := not other.profile.is_path()
		var line := other.get_plan_polyline() if street else PathShape.flat(other.control_points)
		var other_at := PathShape.lengths(line)
		if not street and _runs_along(points, line, other):
			return [{"reason": "There is a path here already. Use Replace to change it, or Edit points to widen it."}]
		var box := StreetZones.bounds(line).grow(0.01)
		for i in range(1, points.size()):
			if not box.intersects(StreetZones.bounds(PackedVector2Array([points[i - 1], points[i]])).grow(0.01), true):
				continue
			for j in range(1, line.size()):
				var hit: Variant = Geometry2D.segment_intersects_segment(points[i - 1], points[i], line[j - 1], line[j])
				if hit == null:
					continue
				var d := at[i - 1] + points[i - 1].distance_to(hit)
				if d < 0.3 and (held.has(["host", id, 0]) or held.has(["node", other.start_node_id, 0]) or held.has(["node", other.end_node_id, 0])):
					continue
				if length - d < 0.3 and (held.has(["host", id, 1]) or held.has(["node", other.start_node_id, 1]) or held.has(["node", other.end_node_id, 1])):
					continue
				if other.is_bridge:
					return [{"reason": "Join a bridge at its ends."}]
				if street:
					if not public:
						return [{"reason": "A garden path ends at the sidewalk. Draw the part beyond the street as a path of its own."}]
					var turn := rad_to_deg((points[i] - points[i - 1]).angle_to(line[j] - line[j - 1]))
					if minf(absf(turn), 180.0 - absf(turn)) < MIN_STREET_ANGLE_DEG:
						return [{"reason": "Cross the street more directly, at 30° or wider."}]
				var stop := _stop_on(network, other, hit, other_at[j - 1] + line[j - 1].distance_to(hit), other_at[-1])
				stop["d"] = d
				out.append(stop)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
	# Two roads that meet are crossed once, at their node.
	var clean: Array[Dictionary] = []
	for stop in out:
		if not clean.is_empty():
			var before: Dictionary = clean[-1]
			var near := float(stop["d"]) - float(before["d"])
			if near < SAME_PLACE_M or (stop.has("node") and stop.get("node") == before.get("node") and near < STREET_GUARD_M * 4.0):
				if stop.has("node") and not before.has("node"):
					clean[-1] = stop
				continue
		clean.append(stop)
	for stop: Dictionary in clean + tips:
		if stop.has("host") and _cuts_driveway(network, stop, points):
			return [{"reason": "A driveway crosses the sidewalk here. Move the path beside it."}]
	return clean


## A street may not be cut where a driveway joins it: the driveway would lose its curb.
static func _cuts_driveway(network: RoadNetwork, stop: Dictionary, _points: PackedVector2Array) -> bool:
	var host := network.get_segment(stop["host"])
	if host == null or host.profile == null or host.profile.is_path() or RoadService.get_network() != network:
		return false
	var d := float(PathShape.nearest(host.get_plan_polyline(), stop["at"])["d"])
	for cut in RoadService.get_curb_cuts_for_segment(host.id):
		if d > float(cut["start_m"]) - 0.5 and d < float(cut["end_m"]) + 0.5:
			return true
	return false


## Drawn along another path rather than across it.
static func _runs_along(points: PackedVector2Array, line: PackedVector2Array, other: RoadSegment) -> bool:
	var half := other.get_total_width() * 0.5
	var inside := 0.0
	var box := StreetZones.bounds(line).grow(half)
	for i in range(1, points.size()):
		var length := points[i].distance_to(points[i - 1])
		var pieces := maxi(1, ceili(length / 0.5))
		for k in pieces:
			var p := points[i - 1].lerp(points[i], (k + 0.5) / pieces)
			if box.has_point(p) and float(PathShape.nearest(line, p)["distance"]) < half * 0.7:
				inside += length / pieces
	return inside > 2.0 + half * 5.0


static func _crosses_itself(points: PackedVector2Array) -> bool:
	for i in range(1, points.size()):
		for j in range(i + 2, points.size()):
			var hit: Variant = Geometry2D.segment_intersects_segment(points[i - 1], points[i], points[j - 1], points[j])
			if hit != null:
				return true
	return false


## Cut off a tip that ends inside a house: the path stops at the wall. {} when nothing is left.
static func _leave_buildings(line: Dictionary) -> Dictionary:
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry == null:
		return line
	var points: PackedVector2Array = line["points"]
	if registry.query_at(points[0]) == null and registry.query_at(points[-1]) == null:
		return line
	var end := PathShape.lengths(points)[-1]
	var inside := StreetZones.stretches(points, func(p: Vector2) -> bool: return registry.query_at(p) != null)
	var from := 0.0
	var to := end
	if inside.size() > 0 and inside[0].x <= 0.0:
		from = inside[0].y
	if inside.size() > 0 and inside[-1].y >= end - 0.0001:
		to = inside[-1].x
	if to - from < 0.1:
		return {}
	return PathShape.slice(points, line["widths"], line["handles"], from, to)


static func _line_of(piece: RoadSegment) -> Dictionary:
	return {"points": PathShape.flat(piece.control_points), "widths": PathShape.widths_of(piece)}


## Only what is laid is paid for: the stretch under a street is free.
static func _price(profile: RoadProfile, line: Dictionary, zones: Array[Dictionary]) -> int:
	var total := 0.0
	for run in PathRules.open_runs(line["points"], zones):
		var part := PathShape.slice(line["points"], line["widths"], PackedInt32Array(), run.x, run.y)
		total += PathShape.area(part["points"], part["widths"])
	return PathSurfaces.cost_cents(profile.surface, total)


static func _price_of(piece: RoadSegment, zones: Array[Dictionary]) -> int:
	if piece.profile.is_surfaced():
		return _price(piece.profile, _line_of(piece), zones)
	return piece.profile.get_cost_cents(piece.get_length())


static func _ground(point: Vector2) -> Vector3:
	return Vector3(point.x, TerrainService.get_height_at(point.x, point.y), point.y)


static func _on_ground(points: PackedVector2Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for point in points:
		out.append(_ground(point))
	return out


static func _no(reason: String, line: Dictionary = {}) -> Dictionary:
	var out := {"ok": false, "reason": reason, "path": true, "charge_cents": 0, "length_m": 0.0}
	if line.has("points"):
		out["draft"] = _on_ground(line["points"])
		out["widths"] = line["widths"]
		out["end_position"] = out["draft"][-1]
	return out
