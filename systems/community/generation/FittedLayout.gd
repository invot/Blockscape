class_name FittedLayout
extends RefCounted
## Street layout fitted to the community area, so lots come out equal and fill it.
##
## The old generator laid a fixed loop or turning head in the middle of the area and added
## pattern streets on top. Nothing related the streets to the lot depth, so most of the land
## ended up behind the lots. This one starts from the lots instead:
##
##   1. pick a row direction (the boundary's own directions) and a number of rows so that the
##      strips between the rows, and between the outer rows and the boundary, are one lot deep;
##   2. put a row through every road entry that faces along the rows, and a cross street
##      through every entry that faces across them;
##   3. join the row ends with end streets (a loop), or finish them with a turning head;
##   4. score the candidates on lot depth, land reached, road length and dead ends, and build
##      the best one whose graph is connected and has no junction under 45°.
##
## Everything happens in a local frame: x runs along the rows, y across them. Pure and
## deterministic: no scene, no service, no randomness (the seed only picks the bow side).

## A lot may be this much deeper or shallower than the target before it stops counting as one.
const MAX_DEPTH_RATIO := 1.6
const MIN_DEPTH_RATIO := 0.5
## An entry nearer than this to a row moves the row onto it instead of making a second junction.
const SNAP_M := 30.0
## A cross street keeps this far from a row's end, so corners never crowd a junction.
const MIN_BLOCK_M := 30.0
const MIN_ROW_M := 24.0
## Turning head: right-of-way radius, and how far its centre stays from the boundary. The
## 0.3 m overlap separates the land on either side of the street into two clean blocks.
const BULB_ROW_RADIUS_M := BlockExtractor.TURNING_HEAD_RADIUS_M
const BULB_INSET_M := 12.3
## An end street runs along the boundary with lots on one side only.
const JOIN_COST := 0.12
const MIN_BEHIND_HEAD_M := 4.0
## A wide collector is only worth its land in a large community.
const COLLECTOR_MIN_AREA_M2 := 40000.0
const MAX_SHEAR := 0.7
const MIN_RADIUS_M := 70.0
const JOIN_M := 0.5

const ENDS_LOOP := &"loop"
const ENDS_LOW := &"low"
const ENDS_HIGH := &"high"
const ENDS_OPEN := &"open"


## Lay the streets into `graph`, whose entry nodes already exist. Returns false, leaving the
## graph untouched, when no candidate is valid.
static func build(
	graph: StreetGraph, ctx: Dictionary, params: Dictionary, entry_nodes: Dictionary
) -> bool:
	var entries := _road_entries(entry_nodes)
	var unused: Array[Dictionary] = []
	while not entries.is_empty():
		if _build_with(graph, ctx, params, entries):
			for entry in unused:
				graph.nodes.erase(entry["key"])
				graph.add_issue(&"entry_unused", &"advisory",
					"An entrance is too close to another one or to a corner, so no street uses it. Move it or remove it.",
					entry["key"])
			return true
		# Entrances crowding each other leave no clean layout. One fewer beats a tangle of streets.
		var crowded := _most_crowded(entries)
		unused.append(entries[crowded])
		entries.remove_at(crowded)
	return false


static func _most_crowded(entries: Array[Dictionary]) -> int:
	var best := entries.size() - 1
	var best_gap := INF
	for i in entries.size():
		var gap := 0.0
		for j in entries.size():
			if i != j:
				gap += 1.0 / maxf((entries[i]["pos"] as Vector2).distance_to(entries[j]["pos"]), 1.0)
		if -gap < best_gap - 0.0001:
			best_gap = -gap
			best = i
	return best


static func _build_with(
	graph: StreetGraph, ctx: Dictionary, params: Dictionary, entries: Array[Dictionary]
) -> bool:
	# Land behind the turning heads when the area has room for it, heads by the boundary if not.
	for inset in _head_insets(ctx, params):
		if _build_inset(graph, ctx, params, entries, inset):
			return true
	return false


## How far a turning head stays from the boundary. Pulled in, the lots run round it: far enough
## that the end lot, with the head's bite out of it, is as big as the others. In `courts` the
## lots fan out round the head, which takes most of a lot's depth.
static func _head_insets(ctx: Dictionary, params: Dictionary) -> Array[float]:
	var out: Array[float] = []
	if FrontageLoop.wraps_heads(params):
		var width := float(params["lot_width_m"])
		var depth := maxf(float(params["lot_depth_m"]), 12.0)
		var behind := (width * depth + 0.25 * PI * BULB_ROW_RADIUS_M * BULB_ROW_RADIUS_M) \
			/ (depth + float(ctx["local_half_width"])) - BULB_ROW_RADIUS_M
		if StringName(str(params["pattern"])) == &"courts":
			behind = depth * 0.7
		out.append(BULB_ROW_RADIUS_M + clampf(behind, MIN_BEHIND_HEAD_M, depth))
	out.append(BULB_INSET_M)
	return out


static func _build_inset(
	graph: StreetGraph, ctx: Dictionary, params: Dictionary, entries: Array[Dictionary], inset: float
) -> bool:
	var candidates: Array[Dictionary] = []
	for angle in _angles(ctx, params, entries):
		var frame := _frame(ctx, params, entries, angle)
		frame["head_inset"] = inset
		for count in _row_counts(frame):
			for ends in _end_modes(frame, count):
				var candidate := _candidate(frame, count, ends)
				if not candidate.is_empty():
					candidates.append(candidate)
	# Ties resolve by the order candidates were made, so equal input gives equal output.
	for index in candidates.size():
		candidates[index]["order"] = index
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["score"]) - float(b["score"])) > 0.0001:
			return float(a["score"]) < float(b["score"])
		return int(a["order"]) < int(b["order"]))
	for candidate in candidates:
		var scratch := StreetGraph.new()
		for key in graph.nodes.keys():
			scratch.nodes[key] = (graph.nodes[key] as Dictionary).duplicate()
		if not _emit(scratch, candidate):
			continue
		graph.nodes = scratch.nodes
		graph.edges = scratch.edges
		return true
	return false


# --- frame ---------------------------------------------------------------------------------


static func _road_entries(entry_nodes: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in entry_nodes.values():
		var entry: Dictionary = raw
		if entry["mode"] == &"road":
			out.append(entry)
	# Entrances paired across a shared boundary are one street; the near one carries it inside.
	var first_of := {}
	for entry in out:
		var pair := StringName(entry.get("pair_id", &""))
		if pair != &"" and (not first_of.has(pair) or String(entry["key"]) < String(first_of[pair])):
			first_of[pair] = entry["key"]
	out = out.filter(func(entry: Dictionary) -> bool:
		var pair := StringName(entry.get("pair_id", &""))
		return pair == &"" or first_of[pair] == entry["key"])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["key"]) < String(b["key"]))
	return out


## Row directions to try: the player's own angle when set, otherwise the boundary's longest
## edge and the edge each entry sits on, with the perpendicular of each.
static func _angles(ctx: Dictionary, params: Dictionary, entries: Array[Dictionary]) -> Array[float]:
	var raw: Array[float] = []
	if float(params["grid_angle_deg"]) >= 0.0:
		raw.append(float(params["grid_angle_deg"]))
	else:
		raw.append(float(ctx["frame_deg"]))
		var boundary: PackedVector2Array = ctx["boundary"]
		for entry in entries:
			var edge := _edge_at(boundary, entry["pos"])
			raw.append(rad_to_deg((edge[1] - edge[0]).angle()))
	var out: Array[float] = []
	for base in raw:
		for angle in [base, base + 90.0]:
			var value := fposmod(float(angle), 180.0)
			var fresh := true
			for known in out:
				var gap := absf(known - value)
				if minf(gap, 180.0 - gap) < 4.0:
					fresh = false
			if fresh:
				out.append(value)
	return out


static func _edge_at(poly: PackedVector2Array, point: Vector2) -> PackedVector2Array:
	var best := 0
	var best_distance := INF
	for i in poly.size():
		var close := Geometry2D.get_closest_point_to_segment(point, poly[i], poly[(i + 1) % poly.size()])
		if point.distance_to(close) < best_distance - 0.001:
			best_distance = point.distance_to(close)
			best = i
	return PackedVector2Array([poly[best], poly[(best + 1) % poly.size()]])


static func _frame(
	ctx: Dictionary, params: Dictionary, entries: Array[Dictionary], angle_deg: float
) -> Dictionary:
	var along := Vector2.from_angle(deg_to_rad(angle_deg))
	var across := Vector2(-along.y, along.x)
	var poly := PackedVector2Array()
	for point in ctx["boundary"] as PackedVector2Array:
		poly.append(Vector2(point.dot(along), point.dot(across)))
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for point in poly:
		bounds = bounds.expand(point)
	var rows: Array[Dictionary] = []
	for entry in entries:
		var world: Vector2 = entry["pos"]
		var pos := Vector2(world.dot(along), world.dot(across))
		var edge := _edge_at(poly, pos)
		var tangent := (edge[1] - edge[0]).normalized()
		# The polygon is counter-clockwise, so the left normal points into the area.
		var inward := Vector2(-tangent.y, tangent.x)
		var side := &"low" if inward.x > 0.0 else &"high"
		if absf(inward.y) >= absf(inward.x):
			side = &"below" if inward.y > 0.0 else &"above"
		rows.append({"key": entry["key"], "pos": pos, "side": side})
	var samples: Array[Vector2] = []
	for ix in 10:
		for iy in 10:
			var point := bounds.position + bounds.size * Vector2((ix + 0.5) / 10.0, (iy + 0.5) / 10.0)
			if Geom2D.point_in_polygon(point, poly):
				samples.append(point)
	var half := float(ctx["local_half_width"])
	var large := float(ctx["area_m2"]) >= COLLECTOR_MIN_AREA_M2
	return {
		"along": along, "across": across, "poly": poly, "bounds": bounds, "entries": rows,
		"samples": samples, "half": half, "area": float(ctx["area_m2"]),
		"depth": maxf(float(params["lot_depth_m"]), 12.0),
		"lots_first": not str(params.get("land_use", "")).is_empty() and not bool(params["perimeter_street"]),
		"stands_back": FrontageLoop.stands_back(params),
		"block": maxf(float(params["block_length_m"]), 60.0),
		"curviness": clampf(float(params["curviness"]), 0.0, 1.0),
		"seed": int(params["seed"]), "pattern": StringName(str(params["pattern"])),
		"profile": params["local_profile"],
		"main_profile": params["collector_profile"] if large else params["local_profile"],
		"main_half": float(ctx["collector_half_width"]) if large else half,
	}


static func _row_counts(frame: Dictionary) -> Array[int]:
	var across := (frame["bounds"] as Rect2).size.y
	var depth: float = frame["depth"]
	var half: float = frame["half"]
	var ideal := across / (2.0 * (depth + half))
	var out: Array[int] = []
	for count in range(maxi(1, int(floor(ideal)) - 1), int(ceil(ideal)) + 2):
		var lot := (across / float(count) - 2.0 * half) * 0.5
		if lot >= depth * MIN_DEPTH_RATIO:
			out.append(count)
	if out.is_empty():
		out.append(1)
	return out


static func _end_modes(frame: Dictionary, count: int) -> Array[StringName]:
	if count < 2:
		return [ENDS_OPEN]
	if frame["lots_first"]:
		return [ENDS_OPEN, ENDS_LOW, ENDS_HIGH]
	if frame["pattern"] == &"courts":
		return [ENDS_LOW, ENDS_HIGH, ENDS_OPEN]
	return [ENDS_LOOP, ENDS_LOW, ENDS_HIGH, ENDS_OPEN]


# --- one candidate -------------------------------------------------------------------------


static func _candidate(frame: Dictionary, count: int, ends: StringName) -> Dictionary:
	var rows := _place_rows(frame, count, ends)
	if rows.is_empty():
		return {}
	var low_joined := ends == ENDS_LOOP or ends == ENDS_LOW
	var high_joined := ends == ENDS_LOOP or ends == ENDS_HIGH
	var pieces: Array[Dictionary] = []
	for row in rows:
		pieces.append_array(_row_pieces(frame, row, low_joined, high_joined))
	if pieces.is_empty():
		return {}
	var lines: Array[Dictionary] = []
	lines.append_array(pieces)
	var slants := 0.0
	var joins: Array[Dictionary] = []
	if low_joined:
		joins.append_array(_end_streets(frame, pieces, true))
	if high_joined:
		joins.append_array(_end_streets(frame, pieces, false))
	# An end no end street could reach is a dead end after all, so it gets a turning head.
	for piece in pieces:
		for end in ["a", "b"]:
			if piece[end + "_entry"] != &"" or bool(piece[end + "_bulb"]):
				continue
			var joined := false
			for join in joins:
				joined = joined or (piece[end] as Vector2).distance_to(join["a"]) < JOIN_M \
					or (piece[end] as Vector2).distance_to(join["b"]) < JOIN_M
			if not joined:
				piece[end] = piece["head_" + end]
				piece[end + "_bulb"] = true
	var crosses: Array[float] = []
	var taken := {}
	for entry in frame["entries"] as Array:
		var side: StringName = entry["side"]
		if _is_row_end(pieces, entry["key"]):
			continue
		if side == &"low" or side == &"high":
			var stub := _end_stub(entry, joins)
			if stub.is_empty():
				return {}
			lines.append(stub)
		else:
			var cross := _entry_cross(frame, entry, pieces, joins, crosses, taken)
			if cross.is_empty():
				return {}
			slants += float(cross["slant"])
			lines.append(cross)
	lines.append_array(joins)
	if count >= 2 and (not frame["lots_first"] or (crosses.is_empty() and joins.is_empty())):
		lines.append_array(_block_crosses(frame, pieces, crosses))
	for piece in pieces:
		slants += absf((piece["b"] as Vector2).y - (piece["a"] as Vector2).y) \
			/ maxf((piece["a"] as Vector2).distance_to(piece["b"]), 1.0)
	return {
		"frame": frame, "lines": lines,
		"score": _score(frame, rows, pieces, lines, slants),
	}


## The rows as points in the frame. Entries that face along the rows pull the nearest row onto
## themselves; the other rows share what is left.
static func _place_rows(frame: Dictionary, count: int, ends: StringName) -> Array[Dictionary]:
	var refused: Array[Dictionary] = []
	var bounds: Rect2 = frame["bounds"]
	var half: float = frame["half"]
	var pitch := bounds.size.y / float(count)
	var rows: Array[Dictionary] = []
	for i in count:
		var y := bounds.position.y + pitch * (float(i) + 0.5)
		rows.append({
			"index": i, "y": y, "fixed": false, "low_entry": &"", "high_entry": &"",
			"low": Vector2(bounds.position.x, y), "high": Vector2(bounds.end.x, y),
		})
	for entry in frame["entries"] as Array:
		var side := String(entry["side"])
		if side != "low" and side != "high":
			continue
		var pos: Vector2 = entry["pos"]
		var best := 0
		for i in count:
			if absf(float(rows[i]["y"]) - pos.y) < absf(float(rows[best]["y"]) - pos.y):
				best = i
		var row := rows[best]
		var gap := pos.y - float(row["y"])
		var joined := ends == ENDS_LOOP or String(ends) == side
		var outside := (best == 0 and gap < 0.0) or (best == count - 1 and gap > 0.0)
		if count > 1 and joined and not outside and absf(gap) >= SNAP_M:
			continue
		if StringName(row[side + "_entry"]) != &"":
			return refused
		row[side] = pos
		row[side + "_entry"] = entry["key"]
		var other := "high" if side == "low" else "low"
		if StringName(row[other + "_entry"]) == &"":
			row[other] = Vector2((row[other] as Vector2).x, pos.y)
		row["y"] = ((row["low"] as Vector2).y + (row["high"] as Vector2).y) * 0.5
		row["fixed"] = true
		if absf((row["low"] as Vector2).y - (row["high"] as Vector2).y) > bounds.size.x * 0.3:
			return refused
	_share_rows(rows, bounds)
	# A row squeezed against the boundary or its neighbour leaves no room for lots.
	var floor_m := float(frame["depth"]) * MIN_DEPTH_RATIO * 0.8
	var previous := bounds.position.y
	for i in count:
		var y := float(rows[i]["y"])
		var room := (y - previous - half) if i == 0 else (y - previous - 2.0 * half) * 0.5
		if room < floor_m:
			return refused
		previous = y
	if bounds.end.y - previous - half < floor_m:
		return refused
	return rows


## Spread the free rows between the fixed ones. The gap from the boundary to a row holds one
## lot and the gap between two rows holds two, so it counts double.
static func _share_rows(rows: Array[Dictionary], bounds: Rect2) -> void:
	var count := rows.size()
	var start := -1
	while start < count:
		var stop := start + 1
		while stop < count and not bool(rows[stop]["fixed"]):
			stop += 1
		var from := bounds.position.y if start < 0 else float(rows[start]["y"])
		var to := bounds.end.y if stop >= count else float(rows[stop]["y"])
		var units := 0.0
		for i in range(start, stop):
			units += 1.0 if i < 0 or i + 1 >= count else 2.0
		var y := from
		for i in range(start + 1, stop):
			y += (to - from) / units * (1.0 if i == 0 else 2.0)
			rows[i]["y"] = y
			rows[i]["low"] = Vector2((rows[i]["low"] as Vector2).x, y)
			rows[i]["high"] = Vector2((rows[i]["high"] as Vector2).x, y)
		start = stop


## A row clipped to the area. Each free end stops where the end street or turning head fits.
static func _row_pieces(
	frame: Dictionary, row: Dictionary, low_joined: bool, high_joined: bool
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var poly: PackedVector2Array = frame["poly"]
	var half: float = frame["half"]
	var low: Vector2 = row["low"]
	var high: Vector2 = row["high"]
	var along := (high - low).normalized()
	for span in StreetGraph.clip_segment_to_polygon(low - along * 5.0, high + along * 5.0, poly):
		var a := span[0]
		var b := span[span.size() - 1]
		if a.distance_to(b) < MIN_ROW_M:
			continue
		var low_entry: StringName = row["low_entry"] if a.distance_to(low) < JOIN_M else &""
		var high_entry: StringName = row["high_entry"] if b.distance_to(high) < JOIN_M else &""
		var corner_a := _inset_point(poly, a, along, half)
		var corner_b := _inset_point(poly, b, -along, half)
		var bulb_a := low_entry == &"" and not low_joined
		var bulb_b := high_entry == &"" and not high_joined
		var end_a := low if low_entry != &"" else corner_a
		var end_b := high if high_entry != &"" else corner_b
		if bulb_a:
			end_a = _inset_point(poly, a, along, frame["head_inset"])
		if bulb_b:
			end_b = _inset_point(poly, b, -along, frame["head_inset"])
		if (end_b - end_a).dot(along) < MIN_ROW_M * 0.5:
			continue
		out.append({
			"name": "r%d%s" % [int(row["index"]), "" if out.is_empty() else "_%d" % out.size()],
			"row": int(row["index"]), "a": end_a, "b": end_b,
			"corner_a": corner_a, "corner_b": corner_b,
			"head_a": _inset_point(poly, a, along, frame["head_inset"]),
			"head_b": _inset_point(poly, b, -along, frame["head_inset"]),
			"a_entry": low_entry, "b_entry": high_entry,
			"a_bulb": bulb_a, "b_bulb": bulb_b,
			"main": low_entry != &"" or high_entry != &"",
		})
	return out


## The first point along `direction` from a boundary point that is `clear` metres inside.
static func _inset_point(
	poly: PackedVector2Array, start: Vector2, direction: Vector2, clear: float
) -> Vector2:
	var travelled := 0.05
	for step in 32:
		var gap := clear - StreetGraph.polygon_clearance(start + direction * travelled, poly)
		if gap <= 0.005 or travelled >= clear * 4.0:
			break
		travelled += gap
	return start + direction * minf(travelled, clear * 4.0)


static func _is_row_end(pieces: Array[Dictionary], entry_key: StringName) -> bool:
	for piece in pieces:
		if piece["a_entry"] == entry_key or piece["b_entry"] == entry_key:
			return true
	return false


## The streets that join neighbouring rows at one end.
static func _end_streets(frame: Dictionary, pieces: Array[Dictionary], low: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var corner := "corner_a" if low else "corner_b"
	for i in pieces.size():
		for j in pieces.size():
			if int(pieces[j]["row"]) != int(pieces[i]["row"]) + 1:
				continue
			var p: Vector2 = pieces[i][corner]
			var q: Vector2 = pieces[j][corner]
			var overlap := minf((pieces[i]["corner_b"] as Vector2).x, (pieces[j]["corner_b"] as Vector2).x) \
				- maxf((pieces[i]["corner_a"] as Vector2).x, (pieces[j]["corner_a"] as Vector2).x)
			if overlap < MIN_ROW_M:
				continue
			if absf(p.x - q.x) > MAX_SHEAR * absf(p.y - q.y) or not _fits(frame, p, q):
				# The ends do not line up: cross at the shorter row's end instead.
				var x := maxf(p.x, q.x) if low else minf(p.x, q.x)
				p = _row_at(pieces[i], x)
				q = _row_at(pieces[j], x)
				if not _fits(frame, p, q):
					continue
			out.append({
				"name": "%s%d_%d" % ["l" if low else "h", i, j],
				"a": p, "b": q, "end": &"low" if low else &"high", "main": false,
			})
	return out


static func _row_at(piece: Dictionary, x: float) -> Vector2:
	var a: Vector2 = piece["corner_a"]
	var b: Vector2 = piece["corner_b"]
	if absf(b.x - a.x) < 0.001:
		return a
	return a.lerp(b, clampf((x - a.x) / (b.x - a.x), 0.0, 1.0))


## A street may run here: its centreline stays inside the area with most of its width.
static func _fits(frame: Dictionary, p: Vector2, q: Vector2) -> bool:
	var poly: PackedVector2Array = frame["poly"]
	var steps := maxi(2, int(ceil(p.distance_to(q) / 8.0)))
	for i in steps + 1:
		var point := p.lerp(q, float(i) / float(steps))
		if not Geom2D.point_in_polygon(point, poly) \
				or StreetGraph.polygon_clearance(point, poly) < float(frame["half"]) * 0.75:
			return false
	return true


## An entry that faces along the rows but sits between two of them: straight onto the end street.
static func _end_stub(entry: Dictionary, joins: Array[Dictionary]) -> Dictionary:
	var pos: Vector2 = entry["pos"]
	for join in joins:
		if join["end"] != entry["side"]:
			continue
		var a: Vector2 = join["a"]
		var b: Vector2 = join["b"]
		if pos.y <= minf(a.y, b.y) + 12.0 or pos.y >= maxf(a.y, b.y) - 12.0:
			continue
		join["main"] = true
		return {
			"name": "in_%s" % _short(entry["key"]), "a": pos,
			"b": a.lerp(b, (pos.y - a.y) / (b.y - a.y)), "a_entry": entry["key"], "main": true,
		}
	return {}


## An entry that faces across the rows: a street from it to the rows. It carries on through
## every row when there is a full block on both sides, which makes it the spine.
static func _entry_cross(
	frame: Dictionary, entry: Dictionary, pieces: Array[Dictionary],
	joins: Array[Dictionary], crosses: Array[float], taken: Dictionary
) -> Dictionary:
	var pos: Vector2 = entry["pos"]
	var up: bool = entry["side"] == &"below"
	var first: Dictionary = {}
	for piece in pieces:
		var level := _row_at(piece, pos.x).y
		if (level < pos.y) == up:
			continue
		if pos.x < (piece["a"] as Vector2).x - 40.0 or pos.x > (piece["b"] as Vector2).x + 40.0:
			continue
		if first.is_empty() or absf(level - pos.y) < absf(_row_at(first, pos.x).y - pos.y):
			first = piece
	if first.is_empty():
		return {}
	var low := (first["a"] as Vector2).x
	var high := (first["b"] as Vector2).x
	var x := pos.x
	var room_low := low + (BULB_ROW_RADIUS_M + 12.0 if bool(first["a_bulb"]) else 0.0)
	var room_high := high - (BULB_ROW_RADIUS_M + 12.0 if bool(first["b_bulb"]) else 0.0)
	if room_low > room_high:
		return {}
	x = _clear_x(clampf(x, room_low, room_high), room_low, room_high, first, entry["side"], crosses, taken)
	if is_nan(x):
		return {}
	var target := _row_at(first, x)
	var shear := absf(target.x - pos.x) / maxf(absf(target.y - pos.y), 1.0)
	if shear > MAX_SHEAR:
		return {}
	var end := target
	var through := x - low >= MIN_BLOCK_M + 8.0 and high - x >= MIN_BLOCK_M + 8.0
	for known in crosses:
		# One spine is enough for a block; a second entrance close by just meets the first row.
		through = through and (absf(known - x) < JOIN_M or absf(known - x) >= float(frame["block"]) * 0.75)
	if (through and not frame["lots_first"]) or joins.is_empty():
		for piece in pieces:
			if x < (piece["a"] as Vector2).x - 0.1 or x > (piece["b"] as Vector2).x + 0.1:
				continue
			var level := _row_at(piece, x)
			if (level.y > end.y) == up and absf(level.y - end.y) > 1.0 and _fits(frame, target, level):
				end = level
	if not crosses.has(x):
		crosses.append(x)
	taken[[x, entry["side"]]] = true
	return {
		"name": "in_%s" % _short(entry["key"]), "a": pos, "via": target, "b": end,
		"a_entry": entry["key"], "main": true, "slant": shear,
	}


## Where on the row an entrance street lands: the nearest place that is either right on a corner
## or a crossing, or a full junction spacing away from all of them. NAN when there is none.
static func _clear_x(
	want: float, low: float, high: float, row: Dictionary, side: StringName,
	crosses: Array[float], taken: Dictionary
) -> float:
	var stops: Array[float] = crosses.duplicate()
	if not bool(row["a_bulb"]):
		stops.append((row["a"] as Vector2).x)
	if not bool(row["b_bulb"]):
		stops.append((row["b"] as Vector2).x)
	var options: Array[float] = [want]
	for stop in stops:
		options.append_array([stop, stop - MIN_BLOCK_M - 0.5, stop + MIN_BLOCK_M + 0.5])
	var best := NAN
	for x in options:
		if x < low - 0.01 or x > high + 0.01 or taken.has([x, side]):
			continue
		var clear := true
		for stop in stops:
			clear = clear and (absf(stop - x) < 0.01 or absf(stop - x) >= MIN_BLOCK_M)
		if clear and (is_nan(best) or absf(x - want) < absf(best - want) - 0.001):
			best = x
	return best


## Cross streets that keep long rows walkable: one for every `block_length` of row.
static func _block_crosses(
	frame: Dictionary, pieces: Array[Dictionary], crosses: Array[float]
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var low := INF
	var high := -INF
	for piece in pieces:
		low = minf(low, (piece["corner_a"] as Vector2).x)
		high = maxf(high, (piece["corner_b"] as Vector2).x)
	var stops: Array[float] = [low]
	stops.append_array(crosses)
	stops.append(high)
	stops.sort()
	for s in range(1, stops.size()):
		var gap := stops[s] - stops[s - 1]
		var cuts := 1 if frame["lots_first"] else int(round(gap / float(frame["block"]))) - 1
		for k in range(1, cuts + 1):
			var x := stops[s - 1] + gap * float(k) / float(cuts + 1)
			for i in pieces.size():
				for j in pieces.size():
					if int(pieces[j]["row"]) != int(pieces[i]["row"]) + 1:
						continue
					if not _reaches(pieces[i], x) or not _reaches(pieces[j], x):
						continue
					var p := _row_at(pieces[i], x)
					var q := _row_at(pieces[j], x)
					if _fits(frame, p, q):
						out.append({"name": "x%d_%d_%d" % [s * 10 + k, i, j], "a": p, "b": q, "main": false})
	return out


static func _reaches(piece: Dictionary, x: float) -> bool:
	return x > (piece["a"] as Vector2).x + MIN_BLOCK_M and x < (piece["b"] as Vector2).x - MIN_BLOCK_M


static func _short(key: Variant) -> String:
	return String(key).trim_prefix("n:entry:")


# --- score ---------------------------------------------------------------------------------


## Lower is better. Lot depth against the target, land no row reaches, road length, dead ends.
static func _score(
	frame: Dictionary, rows: Array[Dictionary], pieces: Array[Dictionary],
	lines: Array[Dictionary], slants: float
) -> float:
	var depth: float = frame["depth"]
	var half: float = frame["half"]
	var bounds: Rect2 = frame["bounds"]
	var off := 0.0
	var strips := 0.0
	var previous := bounds.position.y
	for i in rows.size() + 1:
		var y := bounds.end.y if i == rows.size() else float(rows[i]["y"])
		var edge := i == 0 or i == rows.size()
		var lot := (y - previous - half) if edge else (y - previous - 2.0 * half) * 0.5
		var weight := 1.0 if edge else 2.0
		var miss := absf(log(maxf(lot, 1.0) / depth))
		off += weight * (miss + maxf(miss - 0.35, 0.0) * 2.0)
		strips += weight
		previous = y
	var missed := 0
	var samples: Array = frame["samples"]
	for raw in samples:
		var point: Vector2 = raw
		var reached := false
		for piece in pieces:
			if point.x < (piece["a"] as Vector2).x - depth or point.x > (piece["b"] as Vector2).x + depth:
				continue
			if absf(_row_at(piece, point.x).y - point.y) <= half + depth * MAX_DEPTH_RATIO:
				reached = true
				break
		if not reached:
			missed += 1
	var road := 0.0
	var dead := 0
	var joined := 0
	for line in lines:
		joined += int(line.has("end"))
		road += (line["a"] as Vector2).distance_to(line["b"])
		dead += int(bool(line.get("a_bulb", false))) + int(bool(line.get("b_bulb", false)))
	var courts: bool = frame["pattern"] == &"courts"
	return 2.0 * off / maxf(strips, 1.0) \
		+ 4.0 * float(missed) / maxf(float(samples.size()), 1.0) \
		+ 2.0 * road * 2.0 * half / maxf(float(frame["area"]), 1.0) \
		+ (0.0 if courts or frame["lots_first"] else 0.06) * float(dead) \
		+ (JOIN_COST * float(joined) if frame["lots_first"] and frame["stands_back"] else 0.0) + 0.5 * slants


# --- graph ---------------------------------------------------------------------------------


## Write the candidate as a planar graph: every place two lines meet is one shared node.
static func _emit(graph: StreetGraph, candidate: Dictionary) -> bool:
	var frame: Dictionary = candidate["frame"]
	var lines: Array[Dictionary] = []
	for raw in candidate["lines"] as Array:
		var line: Dictionary = raw
		if line.has("via") and (line["via"] as Vector2).distance_to(line["b"]) > JOIN_M:
			var head := line.duplicate()
			head["b"] = line["via"]
			lines.append(head)
			lines.append({"name": "%s_on" % line["name"], "a": line["via"], "b": line["b"], "main": true})
		else:
			lines.append(line)
	var stops: Array = []
	for line in lines:
		stops.append([[0.0, line["a"]], [1.0, line["b"]]])
	for i in lines.size():
		for j in range(i + 1, lines.size()):
			for hit in _meetings(lines[i], lines[j]):
				_add_stop(stops[i], lines[i], hit)
				_add_stop(stops[j], lines[j], hit)

	var made: Array[Dictionary] = []
	var links: Array = []
	for i in lines.size():
		var line := lines[i]
		var line_stops: Array = stops[i]
		line_stops.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		var bow := _bow(frame, line)
		var last := line_stops.size() - 1
		var previous: StringName = &""
		var previous_t := 0.0
		for s in line_stops.size():
			var t := float(line_stops[s][0])
			var point: Vector2 = line_stops[s][1]
			var entry: StringName = &""
			if s == 0:
				entry = line.get("a_entry", &"")
			elif s == last:
				entry = line.get("b_entry", &"")
			var bulb := (s == 0 and bool(line.get("a_bulb", false))) \
				or (s == last and bool(line.get("b_bulb", false)))
			var key := _node_for(made, point)
			if key == &"":
				key = entry
				if key == &"":
					# Rows come first, so a node on a row carries the row's bow and every street
					# that meets the row follows it.
					key = graph.add_node(
						_world(frame, point + Vector2(0.0, bow * 4.0 * t * (1.0 - t))),
						&"bulb" if bulb else &"bend",
						StringName("n:%s:%s:%d" % [frame["pattern"], line["name"], s]))
				made.append({"key": key, "pos": point})
			if previous != &"" and previous != key:
				links.append([line, previous, key, bow * pow(t - previous_t, 2.0), s - 1])
			previous = key
			previous_t = t
	for link in links:
		var line: Dictionary = link[0]
		var main := bool(line.get("main", false))
		var wide: bool = main and String(line["name"]).begins_with("in_")
		var sagitta := float(link[3])
		var curved := absf(sagitta) > 0.05
		graph.add_edge(
			StringName("g:%s:%s:%d" % [frame["pattern"], line["name"], int(link[4])]), link[1], link[2],
			&"collector" if main else &"local",
			frame["main_profile"] if wide else frame["profile"],
			float(frame["main_half"]) if wide else float(frame["half"]),
			&"generated", curved, sagitta * RoadDraftMath.SAGITTA_TO_BULGE if curved else 0.0)
	for key in graph.nodes.keys():
		var kind: StringName = graph.nodes[key]["kind"]
		if kind != &"bulb" and kind != &"entry":
			graph.nodes[key]["kind"] = &"junction" if graph.degree(key) >= 3 else &"bend"
	return _valid(graph)


static func _world(frame: Dictionary, point: Vector2) -> Vector2:
	return (frame["along"] as Vector2) * point.x + (frame["across"] as Vector2) * point.y


static func _node_for(made: Array[Dictionary], point: Vector2) -> StringName:
	for row in made:
		if (row["pos"] as Vector2).distance_to(point) < JOIN_M:
			return row["key"]
	return &""


## Where two lines touch: the crossing, or an end of one resting on the other.
static func _meetings(first: Dictionary, second: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var a: Vector2 = first["a"]
	var b: Vector2 = first["b"]
	var c: Vector2 = second["a"]
	var d: Vector2 = second["b"]
	for pair in [[a, c, d], [b, c, d], [c, a, b], [d, a, b]]:
		var point: Vector2 = pair[0]
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, pair[1], pair[2])) < JOIN_M:
			if out.is_empty() or out[0].distance_to(point) > JOIN_M:
				out.append(point)
	if out.is_empty():
		var hit: Variant = Geometry2D.segment_intersects_segment(a, b, c, d)
		if hit is Vector2:
			out.append(hit)
	return out


static func _add_stop(stops: Array, line: Dictionary, point: Vector2) -> void:
	for stop in stops:
		if (stop[1] as Vector2).distance_to(point) < JOIN_M:
			return
	var a: Vector2 = line["a"]
	var b: Vector2 = line["b"]
	stops.append([clampf((point - a).dot(b - a) / maxf((b - a).length_squared(), 0.001), 0.0, 1.0), point])


## How far the middle of a row bows sideways. Grid and courts are straight; curving bows every
## row the same way, so the blocks between them keep one depth; mixed bows every other row.
static func _bow(frame: Dictionary, line: Dictionary) -> float:
	if not line.has("row"):
		return 0.0
	var pattern: StringName = frame["pattern"]
	if pattern != &"curving" and (pattern != &"mixed" or int(line["row"]) % 2 == 1):
		return 0.0
	var length := (line["a"] as Vector2).distance_to(line["b"])
	var bow := float(frame["curviness"]) * float(frame["depth"]) * (0.7 if pattern == &"curving" else 0.4)
	bow = minf(bow, length * length / (8.0 * MIN_RADIUS_M))
	return bow if int(frame["seed"]) % 2 == 1 else -bow


static func _valid(graph: StreetGraph) -> bool:
	if graph.edges.is_empty() or not graph.acute_junctions().is_empty():
		return false
	# Path entries have no street yet; only the nodes streets use have to hang together.
	var start: StringName = &""
	var used := 0
	for key in graph.nodes.keys():
		if graph.degree(key) > 0:
			used += 1
			if start == &"":
				start = key
	return graph.reachable_from([start]).size() == used
