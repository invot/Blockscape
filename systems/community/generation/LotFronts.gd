class_name LotFronts
extends RefCounted
## Which street each part of a block faces, and how deep its lots go.
##
## The tiler used to wrap lots round every side of a block, the community boundary included,
## and stop all of them half way across. That gave corner lots of every shape and left the land
## behind the boundary rows unbuilt. Here the block's ring is cut into sides at its corners, the
## sides are ranked by how well they suit the target depth, and at each corner the better side
## keeps the corner: its end lot runs round it and along the neighbouring side. What is left is
## a list of runs. A run is one row of lots along one street, and its lots reach
##   * the middle of the block when another row backs onto them,
##   * the far side (the boundary, a rear alley, a flank) when nothing does.
##
## Pure static functions over a `FrontageLoop` ring. `p` is `LotTiler.resolve_params()`.
##
## Run rows: `{s0, f0, f1, s1}` as unwrapped ring positions. Lots face the street along
## [f0, f1]; [s0, f0] and [f1, s1] are the parts of the neighbouring sides the end lots cover.

const CORNER_DEG := 35.0
const CORNER_WINDOW_M := 4.0
const NORMAL_WINDOW_M := 2.0
const SAMPLE_M := 3.0
const MIN_LOT_DEPTH_M := 10.0
const STRAIGHT_M := 0.005
const PAST_EDGE_M := 0.5
## How far a lot's width may move from the target so that every lot gets the same area.
const MIN_WIDTH_RATIO := 0.85
const MAX_WIDTH_RATIO := 1.35


static func build(loop: Dictionary, p: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := float(loop.get("length", 0.0))
	if length <= 1.0:
		return out
	var sides := _sides(loop)
	var full: bool = bool(p.get("full_depth", false))
	var has_street := false
	for side in sides:
		has_street = has_street or side["kind"] == FrontageLoop.KIND_STREET
	var order: Array[int] = []
	for i in sides.size():
		var side := sides[i]
		side["front"] = side["kind"] == FrontageLoop.KIND_STREET \
			or (not has_street and side["kind"] == FrontageLoop.KIND_ALLEY)
		side["cost"] = INF
		if bool(side["front"]):
			order.append(i)
	if order.is_empty():
		return out
	for i in order.duplicate():
		# Land too shallow to build on stays green instead of becoming a row of slivers.
		if _deepest(loop, sides, i) < MIN_LOT_DEPTH_M:
			sides[i]["front"] = false
			order.erase(i)
	if order.is_empty():
		return out
	for i in order:
		sides[i]["cost"] = _cost(loop, sides, i, p, full)
	order.sort_custom(func(a: int, b: int) -> bool:
		var left := float(sides[a]["cost"])
		var right := float(sides[b]["cost"])
		if absf(left - right) > 0.02:
			return left < right
		var left_len := _length(sides[a])
		var right_len := _length(sides[b])
		if absf(left_len - right_len) > 0.5:
			return left_len > right_len
		return a < b)
	for rank in order.size():
		sides[order[rank]]["rank"] = rank
	var count := sides.size()
	if count == 1:
		out.append({"s0": sides[0]["s0"], "f0": sides[0]["s0"], "f1": sides[0]["s1"], "s1": sides[0]["s1"]})
		return out

	# One claim per corner: how far the winning side's end lot runs along the losing side.
	for side in sides:
		side["claim0"] = 0.0
		side["claim1"] = 0.0
	for i in count:
		var before := sides[(i - 1 + count) % count]
		var after := sides[i]
		if not bool(after["corner"]) or (not bool(before["front"]) and not bool(after["front"])):
			continue
		if bool(before["front"]) and (not bool(after["front"]) or int(before["rank"]) < int(after["rank"])):
			after["claim0"] = _claim(loop, sides, (i - 1 + count) % count, i, p, full)
		else:
			before["claim1"] = _claim(loop, sides, i, (i - 1 + count) % count, p, full)
	var min_width := float(p["min_width_m"])
	for side in sides:
		var span := _length(side)
		var first := minf(float(side["claim0"]), span)
		var second := minf(float(side["claim1"]), span)
		var rest := span - first - second
		side["open"] = bool(side["front"]) and rest >= min_width
		if rest < (min_width if bool(side["front"]) else 1.5):
			if first > 0.0 and second > 0.0:
				first = span * first / (first + second)
				second = span - first
			elif first > 0.0:
				first = span
			elif second > 0.0:
				second = span
			else:
				side["open"] = bool(side["front"])
		side["claim0"] = first
		side["claim1"] = second
	for i in count:
		var side := sides[i]
		if not bool(side["open"]):
			continue
		var f0 := float(side["s0"]) + float(side["claim0"])
		var f1 := float(side["s1"]) - float(side["claim1"])
		var s0 := f0
		var s1 := f1
		if float(side["claim0"]) <= 0.0:
			s0 -= float(sides[(i - 1 + count) % count]["claim1"])
		if float(side["claim1"]) <= 0.0:
			s1 += float(sides[(i + 1) % count]["claim0"])
		out.append({"s0": s0, "f0": f0, "f1": f1, "s1": s1})
	return out


## The part of [s0, s1] that faces a street: `{run, a, b}` with `s0 <= a < b <= s1`, or empty.
static func front_span(loop: Dictionary, runs: Array[Dictionary], s0: float, s1: float) -> Dictionary:
	var length := float(loop.get("length", 0.0))
	var best := {}
	var best_width := 0.01
	for index in runs.size():
		var run := runs[index]
		for turn in [-2, -1, 0, 1, 2]:
			var shift := length * float(turn)
			var a := maxf(s0, float(run["f0"]) + shift)
			var b := minf(s1, float(run["f1"]) + shift)
			if b - a > best_width:
				best_width = b - a
				best = {"run": index, "a": a, "b": b}
	return best


static func front_width(loop: Dictionary, runs: Array[Dictionary], s0: float, s1: float) -> float:
	var end := s1
	if end <= s0:
		end += float(loop.get("length", 0.0))
	var span := front_span(loop, runs, s0, end)
	return 0.0 if span.is_empty() else float(span["b"]) - float(span["a"])


## The ring positions that cut a run into lots of equal area, its two ends included.
static func divide(loop: Dictionary, runs: Array[Dictionary], index: int, p: Dictionary) -> Array[float]:
	var run := runs[index]
	var f0 := float(run["f0"])
	var f1 := float(run["f1"])
	var span := f1 - f0
	var steps := maxi(4, int(ceil(span / 2.0)))
	var total := PackedFloat32Array([_wedge(loop, runs, index, p, true)])
	var previous := _slice(loop, runs, index, f0, p)
	for i in range(1, steps + 1):
		var here := _slice(loop, runs, index, f0 + span * float(i) / float(steps), p)
		total.append(total[i - 1] + (previous + here) * 0.5 * span / float(steps))
		previous = here
	var area := total[steps] + _wedge(loop, runs, index, p, false)
	var width := float(p["lot_width_m"])
	var min_width := float(p["min_width_m"])
	var fewest := maxi(1, int(ceil(span / (width * MAX_WIDTH_RATIO) - 0.001)))
	var most := maxi(1, int(floor(span / maxf(width * MIN_WIDTH_RATIO, min_width) + 0.001)))
	var lots := maxi(1, int(round(span / width)))
	if fewest <= most:
		lots = clampi(int(round(area / (width * float(p["lot_depth_m"])))), fewest, most)
	var cuts: Array[float] = []
	var cursor := 0
	for k in range(1, lots):
		var want := area * float(k) / float(lots)
		while cursor < steps - 1 and total[cursor + 1] < want:
			cursor += 1
		var part := clampf((want - total[cursor]) / maxf(total[cursor + 1] - total[cursor], 0.001), 0.0, 1.0)
		cuts.append(f0 + span * (float(cursor) + part) / float(steps))
	# Equal areas can ask for a sliver of street where the strip is deep; equal widths never do.
	var last := f0
	for k in cuts.size() + 1:
		var next := f1 if k == cuts.size() else cuts[k]
		if next - last < min_width - 0.001:
			for m in cuts.size():
				cuts[m] = f0 + span * float(m + 1) / float(lots)
			break
		last = next
	var out: Array[float] = [float(run["s0"])]
	out.append_array(cuts)
	out.append(float(run["s1"]))
	return out


## The outline of the lot between two ring positions, or empty when it faces no street.
static func strip(
	loop: Dictionary, runs: Array[Dictionary], s0: float, s1: float, p: Dictionary
) -> PackedVector2Array:
	var span := front_span(loop, runs, s0, s1)
	if span.is_empty():
		return PackedVector2Array()
	var index := int(span["run"])
	var a := float(span["a"])
	var b := float(span["b"])
	var front := PackedVector2Array()
	for entry in FrontageLoop.chain(loop, s0, s1, SAMPLE_M):
		front.append(entry["p"])
	var rear := PackedVector2Array()
	var steps := maxi(1, int(ceil((b - a) / SAMPLE_M)))
	for i in range(steps, -1, -1):
		var ray := _reach(loop, runs, index, a + (b - a) * float(i) / float(steps), p)
		if bool(ray["flank"]):
			continue
		# A straight back line keeps its two ends only: rounding in the points between would
		# zigzag along the boundary, and clipping then splits the lot.
		var tip: Vector2 = ray["tip"]
		if bool(ray["edge"]):
			# Run a little past the edge of the land, so the clip to the block is what ends the lot.
			tip += (ray["normal"] as Vector2) * PAST_EDGE_M
		var last := rear.size() - 1
		if last >= 1 and Geometry2D.get_closest_point_to_segment(rear[last], rear[last - 1], tip) \
				.distance_to(rear[last]) < STRAIGHT_M:
			rear[last] = tip
		else:
			rear.append(tip)
	var outline := front.duplicate()
	outline.append_array(rear)
	outline = Geom2D.to_ccw(FrontageLoop.clean_ring(outline))
	if outline.size() >= 3 and Geom2D.is_simple(outline):
		return outline
	# A tight curve can fold the sampled rear line. The hull covers the same lot, and the tiler
	# clips it to the block and to the lots already placed.
	outline = front.duplicate()
	outline.append_array(rear)
	outline = Geometry2D.convex_hull(outline)
	return Geom2D.to_ccw(FrontageLoop.clean_ring(outline))


## Lot area per metre of kerb at `s`: the depth, times how square the kerb is to the divider.
static func _slice(loop: Dictionary, runs: Array[Dictionary], index: int, s: float, p: Dictionary) -> float:
	var ray := _reach(loop, runs, index, s, p)
	# The last position of a run already belongs to the next side's segment.
	var kerb := clampf(s, float(runs[index]["f0"]) + 0.02, float(runs[index]["f1"]) - 0.02)
	return float(ray["depth"]) * absf(FrontageLoop.tangent_at(loop, kerb).cross(ray["normal"]))


static func depth_at(loop: Dictionary, runs: Array[Dictionary], index: int, s: float, p: Dictionary) -> float:
	return float(_reach(loop, runs, index, s, p)["depth"])


## How far the lot at `s` reaches into the block: `{depth, tip, flank}`. `flank` marks a ray that
## leaves through the run's own end wall, which the outline already follows.
static func _reach(
	loop: Dictionary, runs: Array[Dictionary], index: int, s: float, p: Dictionary
) -> Dictionary:
	var run := runs[index]
	var length := float(loop["length"])
	var middle := (float(run["f0"]) + float(run["f1"])) * 0.5
	var at := s + length * roundf((middle - s) / length)
	var normal := _normal(loop, at, float(run["f0"]), float(run["f1"]))
	var origin := FrontageLoop.point_at(loop, at)
	var hit := _hit(loop, origin, normal)
	var depth := float(hit["distance"])
	var flank := _within(float(hit["s"]), float(run["s0"]), float(run["f0"]), length) \
		or _within(float(hit["s"]), float(run["f1"]), float(run["s1"]), length)
	var edge := not flank
	if not flank and not bool(p.get("full_depth", false)):
		for other in runs:
			if _within(float(hit["s"]), float(other["f0"]), float(other["f1"]), length):
				depth *= 0.5
				edge = false
				break
	if depth > float(p["max_depth_m"]):
		depth = float(p["max_depth_m"])
		flank = false
		edge = false
	return {
		"depth": depth, "tip": origin + normal * depth, "flank": flank, "normal": normal, "edge": edge,
	}


## The triangle an end wall leaning outward adds beyond the last square ray.
static func _wedge(
	loop: Dictionary, runs: Array[Dictionary], index: int, p: Dictionary, first: bool
) -> float:
	var run := runs[index]
	var corner := FrontageLoop.point_at(loop, float(run["f0" if first else "f1"]))
	var wall := FrontageLoop.point_at(loop, float(run["s0" if first else "s1"]))
	var tip: Vector2 = _reach(loop, runs, index, float(run["f0" if first else "f1"]), p)["tip"]
	var twice := (tip - corner).cross(wall - corner)
	return maxf(twice if first else -twice, 0.0) * 0.5


static func _within(s: float, from: float, to: float, length: float) -> bool:
	return to - from > 0.01 and fposmod(s - from + 0.01, length) <= to - from + 0.02


## Inward normal smoothed over a few metres, so a curved street gives an even fan of dividers.
static func _normal(loop: Dictionary, s: float, low: float, high: float) -> Vector2:
	# Round a turning head the dividers stay square to the street, so the last lots are the same
	# plain rectangles as the rest with a bite out of the corner, not a fan of wedges.
	for raw in loop.get("heads", []) as Array:
		var head: Dictionary = raw
		var centre: Vector2 = (head["points"] as PackedVector2Array)[0]
		var offset := FrontageLoop.point_at(loop, s) - centre
		if offset.length() <= float(head["half_width"]) + 0.3:
			var along: Vector2 = head["along"]
			var square := Vector2(-along.y, along.x)
			return square if offset.dot(square) >= 0.0 else -square
	var a := maxf(s - NORMAL_WINDOW_M, low + 0.02)
	var b := minf(s + NORMAL_WINDOW_M, high - 0.02)
	var tangent := FrontageLoop.point_at(loop, b) - FrontageLoop.point_at(loop, a)
	if b <= a or tangent.length_squared() < 0.0001:
		return FrontageLoop.inward_normal_at(loop, s)
	return Vector2(-tangent.y, tangent.x).normalized()


static func _hit(loop: Dictionary, origin: Vector2, direction: Vector2) -> Dictionary:
	var ring: PackedVector2Array = loop["perimeter"]
	var s_at: PackedFloat32Array = loop["s_at"]
	var best := FrontageLoop.EXIT_RAY_LENGTH
	var best_s := 0.0
	var far := origin + direction * best
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		# Only a segment the ray leaves through counts; the one it starts on never does.
		if direction.dot(Vector2(-(b - a).y, (b - a).x)) >= 0.0:
			continue
		var point: Variant = Geometry2D.segment_intersects_segment(origin, far, a, b)
		if point is Vector2:
			var distance := origin.distance_to(point)
			if distance < best:
				best = distance
				best_s = s_at[i] + a.distance_to(point)
	return {"distance": best, "s": best_s}


# --- sides -----------------------------------------------------------------------------------


static func _length(side: Dictionary) -> float:
	return float(side["s1"]) - float(side["s0"])


static func _served(kind: StringName) -> bool:
	return kind == FrontageLoop.KIND_STREET or kind == FrontageLoop.KIND_ALLEY


static func _turn(loop: Dictionary, s: float) -> float:
	var here := FrontageLoop.point_at(loop, s)
	var before := here - FrontageLoop.point_at(loop, s - CORNER_WINDOW_M)
	var after := FrontageLoop.point_at(loop, s + CORNER_WINDOW_M) - here
	return rad_to_deg(before.angle_to(after))


## The ring cut into sides: at every corner, and wherever what it faces changes between a
## street, an alley and nothing. `corner` says whether the side starts at a convex corner.
static func _sides(loop: Dictionary) -> Array[Dictionary]:
	var length := float(loop["length"])
	var stretches: Array = loop["stretches"]
	var s_at: PackedFloat32Array = loop["s_at"]
	var cuts: Array[Dictionary] = []
	for i in stretches.size():
		var here: Dictionary = stretches[i]
		var before: Dictionary = stretches[(i - 1 + stretches.size()) % stretches.size()]
		var kind := StringName(here["kind"])
		var other := StringName(before["kind"])
		var s := float(here["s0"])
		var turn := _turn(loop, s)
		var changes := (_served(kind) or _served(other)) and kind != other
		# Where the street ends and the boundary or an alley takes over is always a corner the
		# end lot runs round, whichever way the rounded kerb happens to read.
		if changes:
			cuts.append({"s": s, "turn": 90.0, "hard": true})
		elif _served(kind) and absf(turn) >= CORNER_DEG and not _on_head(loop, s):
			cuts.append({"s": s, "turn": turn, "hard": false})
		if _served(kind):
			continue
		for v in s_at.size() - 1:
			if s_at[v] < s - 0.001 or s_at[v] > float(here["s1"]) - 0.001:
				continue
			var bend := _turn(loop, s_at[v])
			if absf(bend) >= CORNER_DEG:
				cuts.append({"s": s_at[v], "turn": bend, "hard": false})
	cuts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if absf(float(a["s"]) - float(b["s"])) > 0.001:
			return float(a["s"]) < float(b["s"])
		return bool(a["hard"]) and not bool(b["hard"]))
	# A rounded corner reports several cuts; keep the one where the street ends, else the sharpest.
	var kept: Array[Dictionary] = []
	for cut in cuts:
		if not kept.is_empty() and float(cut["s"]) - float(kept[-1]["s"]) < CORNER_WINDOW_M \
				and not (bool(cut["hard"]) and bool(kept[-1]["hard"])):
			var last := kept[-1]
			if bool(cut["hard"]) or (not bool(last["hard"]) and absf(float(cut["turn"])) > absf(float(last["turn"]))):
				kept[-1] = cut
			continue
		kept.append(cut)
	if kept.size() > 1 and float(kept[0]["s"]) + length - float(kept[-1]["s"]) < CORNER_WINDOW_M \
			and not (bool(kept[0]["hard"]) and bool(kept[-1]["hard"])):
		kept.remove_at(0 if bool(kept[-1]["hard"]) else kept.size() - 1)
	var out: Array[Dictionary] = []
	if kept.is_empty():
		kept.append({"s": float((stretches[0] as Dictionary)["s0"]), "turn": 0.0})
	for i in kept.size():
		var s0 := float(kept[i]["s"])
		var s1 := float(kept[(i + 1) % kept.size()]["s"])
		if i == kept.size() - 1:
			s1 += length
		out.append({
			"s0": s0, "s1": s1, "corner": float(kept[i]["turn"]) > 0.0,
			"kind": StringName(FrontageLoop.stretch_at(loop, (s0 + s1) * 0.5).get("kind", &"gap")),
			"rank": 1 << 20,
		})
	return out


## The kerb of a turning head is part of its street, not a side of its own.
static func _on_head(loop: Dictionary, s: float) -> bool:
	for raw in loop.get("heads", []) as Array:
		var head: Dictionary = raw
		var centre: Vector2 = (head["points"] as PackedVector2Array)[0]
		if FrontageLoop.point_at(loop, s).distance_to(centre) <= float(head["half_width"]) + 0.3:
			return true
	return false


static func _side_of(sides: Array[Dictionary], s: float, length: float) -> int:
	for i in sides.size():
		if fposmod(s - float(sides[i]["s0"]), length) < _length(sides[i]):
			return i
	return 0


## `{depth, ratio, side}` of the lots on side `index` at `s`: how deep they could go, what share
## of the block's width that is, and which side they would back onto.
static func _probe(
	loop: Dictionary, sides: Array[Dictionary], index: int, s: float, full: bool
) -> Dictionary:
	var side := sides[index]
	var normal := _normal(loop, s, float(side["s0"]), float(side["s1"]))
	var hit := _hit(loop, FrontageLoop.point_at(loop, s), normal)
	var far := _side_of(sides, float(hit["s"]), float(loop["length"]))
	var ratio := 1.0
	if not full and far != index and bool(sides[far]["front"]):
		ratio = 0.5
	return {"depth": float(hit["distance"]) * ratio, "ratio": ratio, "side": far}


static func _deepest(loop: Dictionary, sides: Array[Dictionary], index: int) -> float:
	var out := 0.0
	for part in [0.1, 0.3, 0.5, 0.7, 0.9]:
		var s := float(sides[index]["s0"]) + _length(sides[index]) * float(part)
		out = maxf(out, float(_probe(loop, sides, index, s, true)["depth"]))
	return out


static func _cost(
	loop: Dictionary, sides: Array[Dictionary], index: int, p: Dictionary, full: bool
) -> float:
	var side := sides[index]
	var depths: Array[float] = []
	for part in [0.25, 0.5, 0.75]:
		var s := float(side["s0"]) + _length(side) * float(part)
		depths.append(float(_probe(loop, sides, index, s, full)["depth"]))
	depths.sort()
	var cost := absf(log(maxf(depths[1], 0.5) / float(p["lot_depth_m"])))
	if _length(side) < float(p["lot_width_m"]) * 1.5:
		cost += 2.0
	return cost


## How far along side `loser` the end lot of side `winner` runs.
static func _claim(
	loop: Dictionary, sides: Array[Dictionary], winner: int, loser: int, p: Dictionary, full: bool
) -> float:
	var side := sides[winner]
	var at_end := (winner + 1) % sides.size() == loser
	var probe := {}
	# Near the corner of a curved or leaning block the ray leaves through the losing side itself,
	# which says nothing about depth: look further along until it reaches the far side.
	for inset in [minf(8.0, _length(side) * 0.5), _length(side) * 0.25, _length(side) * 0.5]:
		probe = _probe(loop, sides, winner,
			float(side["s1"]) - float(inset) if at_end else float(side["s0"]) + float(inset), full)
		if int(probe["side"]) != loser:
			break
	var depth := float(probe["depth"])
	var cap := float(p["max_depth_m"])
	var span := _length(sides[loser])
	if depth > cap:
		return minf(span, cap)
	# The far side meets the losing side, so the rear line crosses it at the same share.
	var count := sides.size()
	var gap := absi(int(probe["side"]) - loser)
	if gap == 1 or gap == count - 1 or int(probe["side"]) == loser:
		return minf(span * float(probe["ratio"]), depth * 1.5)
	return minf(span, depth)
