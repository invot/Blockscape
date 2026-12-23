class_name PathContacts
extends RefCounted
## Where paths end and where they meet somebody's fence or wall (BM6.2), as they are and as
## they would be after an edit. Reached through PathRibbons (`&"path_surfaces"`). The rows are
## those of BM6.5.interface.md, section 3, with the extra keys of BM6.2.interface.md.
##
## Everything is worked out from the graph and the ribbons on request. Nothing is stored, and
## an edit that is only planned is answered without a write to the graph.

const PORT_START := &"start"
const PORT_END := &"end"
const PORT_CROSS := &"cross"
const OPEN := &"open"
const STREET := &"street"
const WALL := &"wall"
const PATH := &"path"
## A path that stops this near to a line belongs to it.
const REACH_M := 0.3
## Two spans on one line closer than this are one.
const JOIN_M := 0.02
## How far to either side of a meeting the path is followed to see whether it goes through.
const THROUGH_M := 1.0
## Around a changed path, for walls and fences that it only just reaches.
const AROUND_M := 1.5


# --- what an edit changes ----------------------------------------------------------


## The `change` of a RoadCommand plan before it is carried out; {} when it touches no path.
static func planned(network: RoadNetwork, plan: Dictionary) -> Dictionary:
	if network == null or not bool(plan.get("ok", false)):
		return {}
	var hidden: Array[RoadSegment] = []
	var ghosts: Array[Dictionary] = [] # {segment, joined: [bool, bool]}; joined empty: ask the graph
	var profile: RoadProfile = plan.get("profile")
	if plan.get("replace_surface", false):
		for piece in PathPlan.pieces_of(network, plan["path_id"]):
			hidden.append(piece)
			ghosts.append({"segment": _copy(piece, PathPlan.profile_for(plan["surface"], plan["edge"], PathShape.widths_of(piece)))})
	else:
		var edited := network.get_segment(plan.get("edited_id", &""))
		if edited != null and edited.profile != null and edited.profile.is_path():
			hidden.append(edited)
		if profile != null and profile.is_path():
			if edited != null and plan.get("replace_profile", false):
				ghosts.append({"segment": _copy(edited, profile)})
			elif plan.has("draft"):
				ghosts.append(_drawn(network, plan, edited))
	if hidden.is_empty() and ghosts.is_empty():
		return {}
	return _change(network, hidden, ghosts, plan.get("stops", []))


## The `change` of erasing one piece.
static func erased(network: RoadNetwork, piece: RoadSegment) -> Dictionary:
	if network == null or piece == null or piece.profile == null or not piece.profile.is_path():
		return {}
	return _change(network, [piece] as Array[RoadSegment], [] as Array[Dictionary], [])


## The same change once it stands: the graph speaks for itself then. `before`: the path ids
## there were, so that a new path is named by the id it got.
static func done(network: RoadNetwork, change: Dictionary, before: Dictionary) -> Dictionary:
	if change.is_empty():
		return {}
	var paths: Array[StringName] = []
	for id: StringName in change["paths"]:
		if before.has(id):
			paths.append(id)
	for id: StringName in path_ids(network):
		if not before.has(id):
			paths.append(id)
	return {"area": change["area"], "paths": paths, "pending": false}


static func path_ids(network: RoadNetwork) -> Dictionary:
	var out := {}
	for segment in network.get_segments():
		if segment.profile != null and segment.profile.is_path():
			out[segment.path_id] = true
	return out


static func _change(network: RoadNetwork, hidden: Array[RoadSegment], ghosts: Array[Dictionary], stops: Array) -> Dictionary:
	var area := Rect2()
	var paths: Array[StringName] = []
	var gone := {}
	var joined := {} # nodes that this edit ties another path to
	for stop: Dictionary in stops:
		if stop.has("node"):
			joined[stop["node"]] = true
	for piece in hidden:
		gone[piece.id] = true
	for segment: RoadSegment in hidden + ghosts.map(func(ghost: Dictionary) -> RoadSegment: return ghost["segment"]):
		var box := StreetZones.bounds(PathShape.flat(segment.control_points)).grow(PathRibbons.widest_of(segment) * 0.5 + AROUND_M)
		area = box if paths.is_empty() else area.merge(box)
		if not paths.has(segment.path_id):
			paths.append(segment.path_id)
	var ribbons := ServiceLocator.get_service(PathRibbons.SERVICE_KEY) as PathRibbons
	for ghost in ghosts:
		var segment: RoadSegment = ghost["segment"]
		ghost["rows"] = ribbons.rows_now(segment) if ribbons != null else ([] as Array[Dictionary])
		if not ghost.has("joined"):
			ghost["joined"] = [_tie(network, segment, segment.start_node_id, gone, {}) != OPEN,
				_tie(network, segment, segment.end_node_id, gone, {}) != OPEN]
	return {"area": area, "paths": paths, "pending": true, "hidden": gone, "ghosts": ghosts, "nodes": joined}


static func _copy(piece: RoadSegment, profile: RoadProfile) -> RoadSegment:
	var out := RoadSegment.new()
	for key: String in ["id", "start_node_id", "end_node_id", "is_curve", "is_bridge", "path_id", "lot_id", "widths", "handles"]:
		out.set(key, piece.get(key))
	out.control_points = piece.control_points.duplicate()
	out.profile = profile
	return out


## The piece a stroke would lay, with the ids of the piece it replaces.
static func _drawn(network: RoadNetwork, plan: Dictionary, edited: RoadSegment) -> Dictionary:
	var segment := RoadSegment.new()
	segment.profile = plan["profile"]
	segment.control_points = (plan["draft"] as PackedVector3Array).duplicate()
	segment.widths = plan.get("widths", PackedFloat32Array())
	segment.is_curve = bool(plan.get("is_curve", false))
	segment.is_bridge = bool(plan.get("bridge", false))
	segment.lot_id = plan.get("lot_id", &"")
	segment.path_id = StringName(LinkRules.PENDING.trim_prefix("path:"))
	segment.id = &"path:new"
	var joined := [false, false]
	if plan.has("stops"):
		joined = [_joins(network, plan["stops"][0]), _joins(network, plan["stops"][-1])]
	else: # an old footpath from the Roads menu
		joined = [plan.get("start_node_id", &"") != &"" or not plan.get("start_split", {}).is_empty(),
			plan.get("end_node_id", &"") != &"" or not plan.get("end_split", {}).is_empty()]
	if edited != null:
		segment.path_id = edited.path_id
		segment.id = edited.id
		segment.start_node_id = edited.start_node_id
		segment.end_node_id = edited.end_node_id
		if plan.get("moved_node", &"") == edited.start_node_id:
			segment.control_points.reverse()
			joined.reverse()
	return {"segment": segment, "joined": joined}


static func _joins(network: RoadNetwork, stop: Dictionary) -> bool:
	if stop.has("host"):
		return true
	var node := network.get_road_node(stop["node"]) if stop.has("node") else null
	return node != null and node.segment_ids.size() > 1


# --- reading -------------------------------------------------------------------


## The open ends of the paths in `change["area"]`: on the lawn or at a wall, not on a street or
## another path. With `change["cuts"]` also where a house stands across the middle of one.
static func ends(ribbons: PathRibbons, network: RoadNetwork, change: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var area: Rect2 = change.get("area", Rect2())
	var paths := _paths(ribbons, network, change, area)
	for id in _sorted(paths):
		var rows := _ends_of(id, paths[id]).filter(func(row: Dictionary) -> bool:
			return area.has_point(row["at"]) and row["kind"] in [OPEN, WALL] and (row["outer"] or change.get("cuts", false)))
		for port: StringName in [PORT_END, PORT_START]:
			for row: Dictionary in rows:
				if row["port"] == port:
					out.append(_public(row))
	return out


## Every place where a path in `change["area"]` goes through `line` or stops at it.
static func crossings(ribbons: PathRibbons, network: RoadNetwork, change: Dictionary, line: PackedVector2Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if line.size() < 2:
		return out
	var box := StreetZones.bounds(line).grow(REACH_M + 0.05)
	var area: Rect2 = change.get("area", box)
	if not area.intersects(box, true):
		return out
	var paths := _paths(ribbons, network, change, area.intersection(box) if area.intersection(box).has_area() else box)
	for id in _sorted(paths):
		for row in _crossings_of(id, paths[id], line, REACH_M):
			if area.has_point(Vector2(row["point"].x, row["point"].z)):
				out.append(row)
	return out


## The path on top at a point; {} where there is none.
static func surface_at(rows: Array[Dictionary], point: Vector2) -> Dictionary:
	var best: Dictionary = {}
	for row in rows:
		var line: PackedVector2Array = row["points"]
		var near := PathShape.nearest(line, point)
		var half := _along(row["half_widths"], line, near)
		if float(near["distance"]) > half:
			continue
		if not best.is_empty() and not PathSurfaces.covers(row["surface"], row["path_id"], best["surface"], best["path_id"]) \
				and (best["path_id"] != row["path_id"] or float(near["distance"]) >= absf(float(best["lateral_m"]))):
			continue
		var k: int = near["index"]
		var tangent := (line[k + 1] - line[k]).normalized()
		var level: PackedFloat32Array = row["level_y"]
		var height := _along(level, line, near) if not level.is_empty() else PathRibbons.grade_at(point) \
			+ _along(row["offsets"], line, near) * PathSurfaces.cross_weight(row["surface"], near["distance"], half)
		best = {"path_id": row["path_id"], "piece_id": row["piece_id"], "lot_id": row["lot_id"], "surface": row["surface"],
			"edge": row["edge"], "height_m": height,
			"lateral_m": (point - (near["point"] as Vector2)).dot(tangent.orthogonal()), "half_width_m": half, "tangent": tangent}
	return best


# --- pieces and rows in order ------------------------------------------------------


## path id -> its pieces {segment, rows, ties}. Whole paths, wherever one piece of them comes
## near `area`.
static func _paths(ribbons: PathRibbons, network: RoadNetwork, change: Dictionary, area: Rect2) -> Dictionary:
	var out := {}
	if ribbons == null or network == null:
		return out
	var hidden: Dictionary = change.get("hidden", {})
	var joined: Dictionary = change.get("nodes", {})
	var wanted := {}
	for id in network._segments_in_rect(area.grow(1.0)):
		var segment := network.get_segment(id)
		if segment != null and segment.profile != null and segment.profile.is_path():
			wanted[segment.path_id] = true
	var ghosts: Array = change.get("ghosts", [])
	for ghost: Dictionary in ghosts:
		wanted[(ghost["segment"] as RoadSegment).path_id] = true
	if wanted.is_empty():
		return out
	for segment in network.get_segments():
		if not wanted.has(segment.path_id) or hidden.has(segment.id) or segment.profile == null or not segment.profile.is_path():
			continue
		(out.get_or_add(segment.path_id, [] as Array[Dictionary]) as Array[Dictionary]).append({"segment": segment,
			"rows": ribbons.rows_now(segment), "ties": [_tie(network, segment, segment.start_node_id, hidden, joined),
			_tie(network, segment, segment.end_node_id, hidden, joined)]})
	for ghost: Dictionary in ghosts:
		var segment: RoadSegment = ghost["segment"]
		(out.get_or_add(segment.path_id, [] as Array[Dictionary]) as Array[Dictionary]).append({"segment": segment,
			"rows": ghost["rows"], "ties": [PATH if ghost["joined"][0] else OPEN, PATH if ghost["joined"][1] else OPEN]})
	return out


## What an end of a piece is joined to besides its own path. `joined`: nodes that the planned
## edit ties a path to; its own ends are not asked here.
static func _tie(network: RoadNetwork, segment: RoadSegment, node_id: StringName, hidden: Dictionary, joined: Dictionary) -> StringName:
	var node := network.get_road_node(node_id)
	if node == null:
		return OPEN
	var out := PATH if joined.has(node_id) else OPEN
	for id in node.segment_ids:
		var other := network.get_segment(id)
		if other == null or other == segment or hidden.has(id) or other.profile == null or other.path_id == segment.path_id:
			continue
		if not other.profile.is_path():
			return STREET
		out = PATH
	return out


## The parts of a path in walking order: one array of {piece, row} per unbroken part. More
## than one only when a piece in the middle was erased.
static func _chains(pieces: Array[Dictionary]) -> Array[Array]:
	var by_start := {}
	var follows := {}
	for piece in pieces:
		by_start[(piece["segment"] as RoadSegment).start_node_id] = piece
	for piece in pieces:
		var after: Dictionary = by_start.get((piece["segment"] as RoadSegment).end_node_id, {})
		if not after.is_empty() and after != piece:
			follows[(after["segment"] as RoadSegment).id] = true
	var ordered := pieces.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["segment"].id) < String(b["segment"].id))
	var chains: Array[Array] = []
	var used := {}
	for pass_index in 2: # a second pass picks up closed rings, which have no first piece
		for piece: Dictionary in ordered:
			if used.has(piece["segment"].id) or (pass_index == 0 and follows.has(piece["segment"].id)):
				continue
			var chain: Array = []
			var next: Dictionary = piece
			while not next.is_empty() and not used.has(next["segment"].id):
				used[next["segment"].id] = true
				chain.append(next)
				next = by_start.get(next["segment"].end_node_id, {})
			chains.append(chain)
	return chains


## The visible stretches: rows that go on from one piece to the next are one run.
static func _runs(pieces: Array[Dictionary]) -> Array[Array]:
	var out: Array[Array] = []
	for chain in _chains(pieces):
		var run: Array = []
		for piece: Dictionary in chain:
			for row: Dictionary in piece["rows"]:
				if not run.is_empty() and (run[-1]["row"]["points"][-1] as Vector2).distance_to(row["points"][0]) > JOIN_M:
					out.append(run)
					run = []
				run.append({"piece": piece, "row": row})
		if not run.is_empty():
			out.append(run)
	return out


# --- ends ------------------------------------------------------------------------


## Every end of the visible stretches of one path. `outer`: the path itself ends there, no
## house, street or driveway merely covers it. `run`, `at`, `kind` and `outer` are for this file.
static func _ends_of(id: StringName, pieces: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var number := 0 # of the run in _runs()
	for chain in _chains(pieces):
		var one: Array[Dictionary] = []
		one.assign(chain)
		var runs := _runs(one)
		for r in runs.size():
			var run: Array = runs[r]
			for first: bool in [true, false]:
				var item: Dictionary = run[0 if first else -1]
				var row: Dictionary = item["row"]
				var side := 0 if first else 1
				var outer := r == 0 if first else r == runs.size() - 1
				var points: PackedVector2Array = row["points"]
				var last := 0 if first else points.size() - 1
				var tangent := (points[0] - points[1] if first else points[-1] - points[-2]).normalized()
				var kind: StringName = row["meets"][side]
				var building: StringName = &"" if kind == STREET else _building_at(points[last], tangent)
				if not building.is_empty():
					kind = WALL # also where a second path joins the first at the door
				elif kind != STREET:
					kind = item["piece"]["ties"][side] if outer else OPEN
				out.append({"source": LinkRules.source(&"path", id), "port": PORT_START if first else PORT_END,
					"point": _world(row, points[last], last, 0.0), "tangent": tangent, "width_m": float(row["half_widths"][last]) * 2.0,
					"surface": row["surface"], "edge": row["edge"], "lot_id": row["lot_id"], "path_id": id, "piece_id": row["piece_id"],
					"kind": kind, "building_id": building, "outer": outer, "run": number + r, "at": points[last]})
		number += runs.size()
	return out


static func _public(row: Dictionary) -> Dictionary:
	var out := row.duplicate()
	out["cut"] = not row["outer"]
	for key: String in ["outer", "run", "at"]:
		out.erase(key)
	return out


## Where feet stand on a row, `part` of the way from its point `k` to the next.
static func _world(row: Dictionary, at: Vector2, k: int, part: float) -> Vector3:
	var level: PackedFloat32Array = row["level_y"]
	var offsets: PackedFloat32Array = row["offsets"]
	var next := mini(k + 1, offsets.size() - 1)
	var y := lerpf(level[k], level[next], part) if not level.is_empty() else PathRibbons.grade_at(at) + lerpf(offsets[k], offsets[next], part)
	return Vector3(at.x, y, at.y)


static func _building_at(point: Vector2, tangent: Vector2) -> StringName:
	var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
	if registry == null:
		return &""
	for reach: float in [0.1, 0.02, 0.3]:
		var home: BuildingInstance = registry.query_at(point + tangent * reach)
		if home != null:
			return home.id
	return &""


# --- meeting a line ----------------------------------------------------------------


static func _crossings_of(id: StringName, pieces: Array[Dictionary], line: PackedVector2Array, reach: float) -> Array[Dictionary]:
	var at := PathShape.lengths(line)
	var spans: Array[Vector2] = [] # what the path covers of the line
	var hits: Array[Dictionary] = [] # {run, d (along the path), at_m, row, port}
	var runs := _runs(pieces)
	var tips := _ends_of(id, pieces)
	var box := StreetZones.bounds(line)
	for r in runs.size():
		var travelled := 0.0
		var whole := PackedVector2Array()
		for item: Dictionary in runs[r]:
			whole.append_array(item["row"]["points"])
		for item: Dictionary in runs[r]:
			var row: Dictionary = item["row"]
			if (row["area"] as Rect2).grow(reach + 0.05).intersects(box, true):
				_cover(spans, row, line, at)
				for hit in _meetings(row["points"], line, at):
					var d := travelled + float(hit["d"])
					var known := hits.any(func(other: Dictionary) -> bool: # at the joint of two pieces
						return other["run"] == r and absf(float(other["d"]) - d) < JOIN_M)
					if not known and _goes_through(whole, d, line):
						hits.append({"run": r, "d": d, "at_m": hit["at_m"], "row": row, "port": PORT_CROSS})
			travelled += PathShape.lengths(row["points"])[-1]
		# An end that stops at the line, or reaches barely beyond it.
		for tip in tips:
			if tip["run"] != r:
				continue
			var first: bool = tip["port"] == PORT_START
			var mine := 0.0 if first else travelled
			var row: Dictionary = runs[r][0 if first else -1]["row"]
			var spot: Vector2 = tip["at"]
			var ahead: Vector2 = tip["tangent"]
			var found := _meetings(PackedVector2Array([spot - ahead * minf(reach, travelled), spot + ahead * reach]), line, at)
			if found.is_empty():
				continue
			hits = hits.filter(func(hit: Dictionary) -> bool: return hit["run"] != r or absf(float(hit["d"]) - mine) > reach + 0.001)
			hits.append({"run": r, "d": mine, "at_m": found[0]["at_m"], "row": row, "port": tip["port"]})
			var side: Vector2 = ahead.orthogonal() * float(tip["width_m"]) * 0.5
			var far: Vector2 = ahead * (reach + float(tip["width_m"]))
			_clip(spans, PackedVector2Array([spot + side - ahead * JOIN_M, spot + side + far, spot - side + far, spot - side - ahead * JOIN_M]), line, at)
	return _joined(id, spans, hits, line, at)


## One row for every span of the line that a path goes through or stops at. Where only its
## side touches the line there is none.
static func _joined(id: StringName, spans: Array[Vector2], hits: Array[Dictionary],
	line: PackedVector2Array, at: PackedFloat32Array) -> Array[Dictionary]:
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var merged: Array[Vector2] = []
	for span in spans:
		if not merged.is_empty() and span.x <= merged[-1].y + JOIN_M:
			merged[-1].y = maxf(merged[-1].y, span.y)
		else:
			merged.append(span)
	var out: Array[Dictionary] = []
	for span in merged:
		var best: Dictionary = {}
		for hit in hits:
			if float(hit["at_m"]) < span.x - 0.05 or float(hit["at_m"]) > span.y + 0.05:
				continue
			var through: bool = hit["port"] == PORT_CROSS
			if best.is_empty() or (through and best["port"] != PORT_CROSS) or (through == (best["port"] == PORT_CROSS) and _before(hit, best)):
				best = hit
		if best.is_empty() or span.y - span.x < 0.01:
			continue
		var row: Dictionary = best["row"]
		var points: PackedVector2Array = row["points"]
		var near := PathShape.nearest(points, PathShape.point_at(line, at, best["at_m"]))
		var k: int = near["index"]
		var part := points[k].distance_to(near["point"]) / maxf(points[k].distance_to(points[k + 1]), 0.0001)
		var tangent := (points[k + 1] - points[k]).normalized()
		if best["port"] == PORT_START:
			tangent = -tangent # out of the path, as in ends()
		var place := int(PathShape.place_on(at, best["at_m"]).x)
		var along := (line[place + 1] - line[place]).normalized()
		out.append({"source": LinkRules.source(&"path", id), "port": best["port"], "point": _world(row, near["point"], k, clampf(part, 0.0, 1.0)),
			"tangent": tangent, "width_m": _along(row["half_widths"], points, near) * 2.0, "surface": row["surface"], "edge": row["edge"],
			"lot_id": row["lot_id"], "at_m": (span.x + span.y) * 0.5, "from_m": span.x, "to_m": span.y,
			"path_id": id, "piece_id": row["piece_id"], "angle_deg": rad_to_deg(asin(clampf(absf(tangent.cross(along)), 0.0, 1.0)))})
	return out


static func _before(a: Dictionary, b: Dictionary) -> bool:
	return float(a["d"]) < float(b["d"]) if a["run"] == b["run"] else int(a["run"]) < int(b["run"])


static func _meetings(points: PackedVector2Array, line: PackedVector2Array, at: PackedFloat32Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var travelled := 0.0
	for i in range(1, points.size()):
		for j in range(1, line.size()):
			var hit: Variant = Geometry2D.segment_intersects_segment(points[i - 1], points[i], line[j - 1], line[j])
			if hit == null:
				continue
			var d := travelled + points[i - 1].distance_to(hit)
			if out.is_empty() or d - float(out[-1]["d"]) > JOIN_M:
				out.append({"d": d, "at_m": at[j - 1] + line[j - 1].distance_to(hit)})
		travelled += points[i].distance_to(points[i - 1])
	return out


## Whether the path is on the other side of the line after it has met it.
static func _goes_through(points: PackedVector2Array, d: float, line: PackedVector2Array) -> bool:
	var at := PathShape.lengths(points)
	var before := 0.0
	var after := 0.0
	var step := 0.1
	while step <= THROUGH_M and (before == 0.0 or after == 0.0):
		if before == 0.0:
			before = _side(PathShape.point_at(points, at, maxf(d - step, 0.0)), line)
		if after == 0.0:
			after = _side(PathShape.point_at(points, at, minf(d + step, at[-1])), line)
		step += 0.1
	return before * after < 0.0


static func _side(point: Vector2, line: PackedVector2Array) -> float:
	var near := PathShape.nearest(line, point)
	if float(near["distance"]) < 0.01:
		return 0.0
	var k: int = near["index"]
	var along := line[k + 1] - line[k]
	return signf(along.cross(point - line[k]))


## Add what one row covers of the line. The sides of neighbouring quads fall together, so a
## bend leaves no gap.
static func _cover(spans: Array[Vector2], row: Dictionary, line: PackedVector2Array, at: PackedFloat32Array) -> void:
	var points: PackedVector2Array = row["points"]
	var halves: PackedFloat32Array = row["half_widths"]
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in points.size():
		var along := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized().orthogonal() * halves[i]
		left.append(points[i] + along)
		right.append(points[i] - along)
	for i in range(1, points.size()):
		_clip(spans, PackedVector2Array([left[i - 1], left[i], right[i], right[i - 1]]), line, at)


## A line on the very edge of a quad counts as inside: a path is sampled at round numbers, and
## so are fences.
static func _clip(spans: Array[Vector2], quad: PackedVector2Array, line: PackedVector2Array, at: PackedFloat32Array) -> void:
	var box := StreetZones.bounds(quad).grow(0.001)
	for j in range(1, line.size()):
		if not box.intersects(StreetZones.bounds(PackedVector2Array([line[j - 1], line[j]])), true):
			continue
		var length := line[j].distance_to(line[j - 1])
		for half: PackedVector2Array in [PackedVector2Array([quad[0], quad[1], quad[2]]), PackedVector2Array([quad[0], quad[2], quad[3]])]:
			var part := _within(line[j - 1], line[j], half)
			if part.y > part.x:
				spans.append(Vector2(at[j - 1] + length * part.x, at[j - 1] + length * part.y))


## The part of a-b inside a triangle, as fractions; x > y for none.
static func _within(a: Vector2, b: Vector2, triangle: PackedVector2Array) -> Vector2:
	var turn := signf((triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]))
	var out := Vector2(0.0, 1.0)
	if turn == 0.0:
		return Vector2(1.0, 0.0)
	for i in 3:
		var from: Vector2 = triangle[i]
		var side := (triangle[(i + 1) % 3] - from).normalized() * turn
		var start := side.cross(a - from) + 0.0005
		var end := side.cross(b - from) + 0.0005
		if start < 0.0 and end < 0.0:
			return Vector2(1.0, 0.0)
		if start < 0.0:
			out.x = maxf(out.x, start / (start - end))
		elif end < 0.0:
			out.y = minf(out.y, start / (start - end))
	return out


static func _along(values: PackedFloat32Array, line: PackedVector2Array, near: Dictionary) -> float:
	var k: int = near["index"]
	var part := line[k].distance_to(near["point"]) / maxf(line[k].distance_to(line[k + 1]), 0.0001)
	return lerpf(values[k], values[k + 1], clampf(part, 0.0, 1.0))


static func _sorted(ids: Dictionary) -> Array:
	var out := ids.keys()
	out.sort_custom(func(a: StringName, b: StringName) -> bool:
		return String(a).length() < String(b).length() if String(a).length() != String(b).length() else String(a) < String(b))
	return out
