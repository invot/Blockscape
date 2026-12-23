class_name SiteGrading
extends RefCounted
## Earthworks for anything that gets built (a community, a hand-drawn road, a lot):
## streets get a smooth graded profile instead of following every bump, and each lot is
## levelled to a pad its driveway can reach. Water is left as it is, and so are roads and
## lots that were already there.
##
## `apply_to_terrain(site)` is the entry point for a command; it returns an undo token for
## `undo()`/`redo()`. `grade()` is pure maths over a height patch. A site is
## `{boundary | areas, nodes, edges, lots}`: `community_site()`, `road_site()` and
## `lot_site()` build one.
##
## Streets. Every junction and dead end sits at the mean ground around it. Between two
## nodes the profile follows the ground smoothed over +/- SMOOTH_WINDOW_M (so it rides
## over hills in long vertical curves rather than every bump), limited to the class's
## grade (local 8 %, collector 6 %, alley 10 %) and to JUNCTION_GRADE near a node so
## intersections are nearly flat. A street that would need more than MAX_DEVIATION_M of
## cut or fill at that grade is allowed steeper, up to STEEPEST_GRADE. Across the street
## the ground is level from one right-of-way edge to the other, and an embankment eases
## back to the natural ground at about 3 m out per metre of cut or fill.
##
## Lots. Each lot is levelled to one pad. The pad starts from the height of the road at
## its access point (where a driveway would meet the street) and may rise or fall from it
## by at most DRIVEWAY_GRADE over the front setback, so every driveway is drivable. The
## front yard ramps from the sidewalk to the pad; neighbouring pads blend over a couple
## of metres. Ground outside the area is only touched by street embankments; existing
## roads, including adopted ones, are never regraded.

const STATION_M := 2.0
const NODE_RADIUS_M := 5.0
const SMOOTH_WINDOW_M := 15.0
const FINISH_WINDOW_M := 6.0
const JUNCTION_GRADE := 0.04
const JUNCTION_REACH_M := 10.0
const CLASS_GRADES := {&"local": 0.08, &"collector": 0.06, &"alley": 0.10}
const DEFAULT_GRADE := 0.08
const STEEPEST_GRADE := 0.15
const MAX_DEVIATION_M := 4.0
## Metres of embankment per metre of cut or fill (a 1:3 slope, gentle enough to mow).
const EMBANKMENT_RATIO := 3.0
const EMBANKMENT_MIN_M := 1.0
const EMBANKMENT_MAX_M := 10.0
const DRIVEWAY_GRADE := 0.12
const DRIVEWAY_MIN_M := 3.0
const DRIVEWAY_MAX_M := 10.0
const DEFAULT_SETBACK_M := 6.0
## How far a hand-laid lot looks for its road, and the ground eased around it.
const LOT_ROAD_REACH_M := 30.0
const LOT_MARGIN_M := 4.0
## Ground at the back of the sidewalk sits this far above the street's graded height.
const DRIVEWAY_LIP_M := 0.05
const BLEND_PX := 2
const BLEND_PASSES := 2
const EDGE_FADE_PX := 4
## Open ground inside the area (gaps between streets, commons) takes the change of the
## graded ground around it, spread over about this radius, and keeps its own relief.
const OPEN_FILL_PX := 8
const OPEN_FILL_PASSES := 3
const SIMPLIFY_TOLERANCE_M := 0.3
## Edge classes that drape over the ground as they are instead of being graded.
const UNGRADED_CLASSES: Array[StringName] = [&"walk", &"bike", &"path", &"walkway"]


## A height patch with bilinear sampling in world space.
class Lattice:
	var origin := Vector2.ZERO
	var spacing := 1.0
	var width := 0
	var height := 0
	var heights := PackedFloat32Array()

	func _init(patch: Dictionary) -> void:
		origin = patch.get("origin", Vector2.ZERO)
		spacing = maxf(float(patch.get("spacing", 1.0)), 0.001)
		width = int(patch.get("width", 0))
		height = int(patch.get("height", 0))
		heights = patch.get("heights", PackedFloat32Array())

	func is_valid() -> bool:
		return width >= 2 and height >= 2 and heights.size() == width * height

	func world(column: int, row: int) -> Vector2:
		return origin + Vector2(float(column), float(row)) * spacing

	func sample(x: float, z: float) -> float:
		var fx := clampf((x - origin.x) / spacing, 0.0, float(width - 1))
		var fz := clampf((z - origin.y) / spacing, 0.0, float(height - 1))
		var x0 := mini(int(fx), width - 2)
		var z0 := mini(int(fz), height - 2)
		var tx := fx - float(x0)
		var tz := fz - float(z0)
		var i := z0 * width + x0
		var top := lerpf(heights[i], heights[i + 1], tx)
		var bottom := lerpf(heights[i + width], heights[i + width + 1], tx)
		return lerpf(top, bottom, tz)


# --- commands ------------------------------------------------------------------

## Grade the live terrain for `site`, holding every road and lot already on the map.
## Returns the undo token, or null when there is no terrain or nothing needed to move.
static func apply_to_terrain(site: Variant) -> Variant:
	if not (site is Dictionary) or (site as Dictionary).is_empty():
		return null
	if not TerrainService.has_method("read_height_patch"):
		return null
	var data: Dictionary = site
	var rect := bounds(data)
	var patch: Dictionary = TerrainService.read_height_patch(rect)
	if patch.is_empty():
		return null
	var held := existing_roads(rect, data.get("own_segments", []))
	var result := grade(data, patch, held, existing_lots(rect, data))
	if not bool(result.get("changed", false)):
		return null
	return TerrainService.write_height_patch(patch, result["heights"])


## Put back the ground a token replaced, where it has not been edited since.
static func undo(token: Variant) -> void:
	if token != null and TerrainService.has_method("undo_height_patch"):
		TerrainService.undo_height_patch(token)


static func redo(token: Variant) -> void:
	if token != null and TerrainService.has_method("redo_height_patch"):
		TerrainService.redo_height_patch(token)


# --- input -------------------------------------------------------------------

## What grading needs from a community evaluation, as plain rows. Read-only.
static func community_site(evaluation: Dictionary) -> Dictionary:
	var graph: Dictionary = evaluation.get("street_graph", {}) if evaluation.get("street_graph", {}) is Dictionary else {}
	var nodes := {}
	for raw in _rows(graph.get("nodes", [])):
		var key := StringName(str(raw.get("key", &"")))
		var pos: Variant = raw.get("pos", null)
		if key == &"" or not (pos is Vector2):
			continue
		nodes[key] = {
			"pos": pos,
			"fixed": not StringName(str(raw.get("external_node_id", &""))).is_empty(),
		}
	var edges: Array[Dictionary] = []
	for raw in _rows(graph.get("edges", [])):
		var points: Variant = raw.get("points", PackedVector2Array())
		if not (points is PackedVector2Array) or (points as PackedVector2Array).size() < 2:
			continue
		var source := StringName(str(raw.get("source", &"generated")))
		var existing := source == &"existing" \
			or not StringName(str(raw.get("existing_segment_id", &""))).is_empty()
		edges.append({
			"key": StringName(str(raw.get("key", &""))),
			"a": StringName(str(raw.get("a", &""))),
			"b": StringName(str(raw.get("b", &""))),
			"class": StringName(str(raw.get("class", &"local"))),
			"half_width": maxf(float(raw.get("half_width", 6.0)), 0.5),
			"points": points,
			"existing": existing,
		})
	var lots: Array[Dictionary] = []
	for raw in _rows(evaluation.get("lots", [])):
		if StringName(str(raw.get("kind", &"lot"))) != &"lot":
			continue
		var polygon: Variant = raw.get("polygon", PackedVector2Array())
		if not (polygon is PackedVector2Array) or (polygon as PackedVector2Array).size() < 3:
			continue
		var setbacks: Variant = raw.get("setbacks_m", null)
		var access := StringName(str(raw.get("access_edge", &"")))
		if access == &"":
			access = StringName(str(raw.get("frontage_edge", &"")))
		lots.append({
			"key": StringName(str(raw.get("key", &""))),
			"polygon": polygon,
			"access_edge": access,
			"setback_m": (setbacks as Vector3).x if setbacks is Vector3 else DEFAULT_SETBACK_M,
		})
	var boundary: Variant = evaluation.get("boundary", PackedVector2Array())
	return {
		"boundary": boundary if boundary is PackedVector2Array else PackedVector2Array(),
		"nodes": nodes,
		"edges": edges,
		"lots": lots,
	}


## A hand-drawn road: `points` is its centre line. Call before the road is added to the
## network. The line is cut where it meets roads already there, so it arrives at their
## height.
static func road_site(points: PackedVector2Array, half_width: float, edge_class: StringName = &"local") -> Dictionary:
	if points.size() < 2:
		return {}
	var box := Rect2(points[0], Vector2.ZERO)
	for point in points:
		box = box.expand(point)
	var roads := existing_roads(box.grow(half_width + EMBANKMENT_MAX_M))
	var nodes := {}
	var edges: Array[Dictionary] = []
	var run := PackedVector2Array([points[0]])
	var add_node := func(key: StringName, pos: Vector2) -> void:
		nodes[key] = {"pos": pos, "fixed": _on_road(pos, roads)}
	add_node.call(&"n0", points[0])
	var made := 0
	for i in points.size() - 1:
		var cuts: Array[Vector2] = []
		for road in roads:
			var hit: Variant = Geometry2D.segment_intersects_segment(points[i], points[i + 1], road["a"], road["b"])
			if hit is Vector2:
				cuts.append(hit)
		var from := points[i]
		cuts.sort_custom(func(x: Vector2, y: Vector2) -> bool: return from.distance_squared_to(x) < from.distance_squared_to(y))
		for cut in cuts:
			if cut.distance_to(run[0]) < STATION_M * 2.0 or cut.distance_to(points[points.size() - 1]) < STATION_M * 2.0:
				continue
			run.append(cut)
			add_node.call(StringName("n%d" % (made + 1)), cut)
			edges.append(_road_edge(made, run, half_width, edge_class))
			made += 1
			run = PackedVector2Array([cut])
		run.append(points[i + 1])
	add_node.call(StringName("n%d" % (made + 1)), points[points.size() - 1])
	edges.append(_road_edge(made, run, half_width, edge_class))
	return {"nodes": nodes, "edges": edges, "lots": [], "areas": []}


static func _road_edge(index: int, run: PackedVector2Array, half_width: float, edge_class: StringName) -> Dictionary:
	return {
		"key": StringName("r%d" % index), "a": StringName("n%d" % index),
		"b": StringName("n%d" % (index + 1)), "class": edge_class,
		"half_width": half_width, "points": run, "existing": false,
	}


static func _on_road(pos: Vector2, roads: Array[Dictionary]) -> bool:
	for road in roads:
		if _segment_distance(pos, road["a"], road["b"]) <= float(road["half_width"]):
			return true
	return false


## Lots laid by hand: each is levelled against the nearest road within reach of it.
static func lot_site(polygons: Array, ids: Array = []) -> Dictionary:
	var lots: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var areas: Array[PackedVector2Array] = []
	for index in polygons.size():
		var polygon: PackedVector2Array = polygons[index]
		if polygon.size() < 3:
			continue
		var box := Rect2(polygon[0], Vector2.ZERO)
		for point in polygon:
			box = box.expand(point)
		var centre := box.get_center()
		var best := {}
		var best_distance := INF
		for road in existing_roads(box.grow(LOT_ROAD_REACH_M)):
			var distance := _segment_distance(centre, road["a"], road["b"])
			if distance < best_distance:
				best_distance = distance
				best = road
		var access := &""
		if not best.is_empty():
			access = StringName("near%d" % index)
			edges.append({
				"key": access, "a": &"", "b": &"", "class": &"local",
				"half_width": best["half_width"], "existing": true,
				"points": PackedVector2Array([best["a"], best["b"]]),
			})
		lots.append({
			"key": StringName("lot%d" % index), "polygon": polygon,
			"access_edge": access, "setback_m": DEFAULT_SETBACK_M,
		})
		for grown in Geometry2D.offset_polygon(polygon, LOT_MARGIN_M):
			areas.append(grown)
	if lots.is_empty():
		return {}
	return {"nodes": {}, "edges": edges, "lots": lots, "areas": areas, "own_parcels": ids}


## Outlines of lots already on the map (not the ones `site` is building), so their ground
## is left alone.
static func existing_lots(rect: Rect2, site: Dictionary) -> Array:
	var out: Array = []
	var manager: Object = ServiceLocator.get_service(&"parcels")
	if manager == null or not manager.has_method("get_parcels"):
		return out
	var own: Array = site.get("own_parcels", [])
	for parcel in manager.call("get_parcels"):
		if not (parcel is ZoneParcel) or own.has((parcel as ZoneParcel).id):
			continue
		var polygon := (parcel as ZoneParcel).get_polygon()
		if polygon.is_empty():
			continue
		var box := Rect2(polygon[0], Vector2.ZERO)
		for point in polygon:
			box = box.expand(point)
		if box.intersects(rect):
			out.append(polygon)
	return out


## The world rect grading may touch: the area and every street, plus embankment room.
static func bounds(site: Dictionary) -> Rect2:
	var box := Rect2()
	var started := false
	var reach := EMBANKMENT_MAX_M
	var polylines: Array = [site.get("boundary", PackedVector2Array())]
	polylines.append_array(site.get("areas", []))
	for edge in site.get("edges", []):
		polylines.append(edge["points"])
		reach = maxf(reach, float(edge["half_width"]) + EMBANKMENT_MAX_M)
	for raw in polylines:
		for point in raw as PackedVector2Array:
			if not started:
				box = Rect2(point, Vector2.ZERO)
				started = true
			else:
				box = box.expand(point)
	if not started:
		return Rect2()
	return box.grow(reach + STATION_M)


## Existing roads near the site (not part of this plan) as centre-line capsules, so their
## corridors are held at today's ground. Reads the RoadService facade. Paths are left out:
## they lie on whatever ground there is and never hold it (BM6.2). A footbridge does.
static func existing_roads(rect: Rect2, exclude: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rect.size.x <= 0.0 or not RoadService.has_method("query_edges_in_rect"):
		return out
	for raw in RoadService.query_edges_in_rect(rect):
		var row: Dictionary = raw
		if int(row.get("side", 0)) != 1 or exclude.has(StringName(row.get("segment_id", &""))):
			continue
		var road: RoadSegment = RoadService.get_segment(StringName(row.get("segment_id", &"")))
		if road != null and road.profile != null and road.profile.is_path() and not road.is_bridge:
			continue
		var a: Vector2 = row.get("a", Vector2.ZERO)
		var b: Vector2 = row.get("b", Vector2.ZERO)
		var half := float(row.get("half_width", 0.0))
		var span := b - a
		if span.length_squared() <= 0.000001 or half <= 0.0:
			continue
		var tangent := span.normalized()
		var right := Vector2(-tangent.y, tangent.x)
		out.append({"a": a - right * half, "b": b - right * half, "half_width": half})
	return out


# --- grading -----------------------------------------------------------------

## New heights for `patch`, one per pixel, plus what was decided:
## `{heights, profiles: {edge_key: {stations, heights, grade}}, pads: {lot_key: float},
## changed}`. `locked` are extra capsules (`existing_roads()`) held at today's ground.
static func grade(
	site: Dictionary, patch: Dictionary, locked: Array = [], held_lots: Array = []
) -> Dictionary:
	var out := {"heights": PackedFloat32Array(), "profiles": {}, "pads": {}, "changed": false}
	var ground := Lattice.new(patch)
	if not ground.is_valid():
		return out
	var count := ground.width * ground.height
	var natural := ground.heights
	var target := natural.duplicate()

	var node_heights := _node_heights(site.get("nodes", {}), ground)
	var profiles := {}
	for raw in site.get("edges", []):
		var edge: Dictionary = raw
		if bool(edge["existing"]) or UNGRADED_CLASSES.has(edge["class"]):
			continue
		var profile := _edge_profile(edge, node_heights, ground)
		if not profile.is_empty():
			profiles[edge["key"]] = profile
	out["profiles"] = profiles

	# Lots first: the street corridors are laid over them afterwards.
	var edge_rows := {}
	for raw in site.get("edges", []):
		edge_rows[(raw as Dictionary)["key"]] = raw
	var pads := {}
	for raw in site.get("lots", []):
		var lot: Dictionary = raw
		var pad: Variant = _grade_lot(lot, edge_rows, profiles, ground, target)
		if pad != null:
			pads[lot["key"]] = pad
	out["pads"] = pads

	# Streets: the strongest corridor wins each pixel; inside a right-of-way it is exact.
	var road_w := PackedFloat32Array()
	var road_h := PackedFloat32Array()
	var road_d := PackedFloat32Array()
	road_w.resize(count)
	road_h.resize(count)
	road_d.resize(count)
	road_d.fill(INF)
	for key in profiles:
		var edge: Dictionary = edge_rows[key]
		_raster_street(edge, profiles[key], ground, road_w, road_h, road_d)
	var hold := PackedByteArray()
	hold.resize(count)
	for index in count:
		var weight := road_w[index]
		if weight <= 0.0:
			continue
		target[index] = lerpf(target[index], road_h[index], weight)
		if weight >= 1.0:
			hold[index] = 1
	# Roads already on the ground (adopted spans, neighbours) keep today's height.
	for raw in site.get("edges", []):
		var edge: Dictionary = raw
		if not bool(edge["existing"]):
			continue
		var points: PackedVector2Array = edge["points"]
		for i in points.size() - 1:
			_raster_hold(points[i], points[i + 1], float(edge["half_width"]), ground, natural, target, hold)
	for raw in locked:
		var row: Dictionary = raw
		_raster_hold(row["a"], row["b"], float(row["half_width"]), ground, natural, target, hold)

	# Open ground inside the area (gores between streets, commons) would otherwise be left
	# as raw cut slopes between graded neighbours: it takes their change instead, averaged
	# over OPEN_FILL_PX, while keeping its own bumps.
	var inside := _fill_polygon(site.get("boundary", PackedVector2Array()), ground)
	for area in site.get("areas", []):
		for index in _polygon_pixels(area, ground):
			inside[index] = 1.0
	var graded := PackedByteArray()
	graded.resize(count)
	for index in count:
		if road_w[index] > 0.0 or hold[index] == 1:
			graded[index] = 1
	for raw in site.get("lots", []):
		if pads.has((raw as Dictionary)["key"]):
			for index in _polygon_pixels((raw as Dictionary)["polygon"], ground):
				graded[index] = 1
	var known := PackedFloat32Array()
	var known_delta := PackedFloat32Array()
	known.resize(count)
	known_delta.resize(count)
	for index in count:
		if graded[index] == 1 or inside[index] < 0.5:
			known[index] = 1.0
			known_delta[index] = target[index] - natural[index]
	var spread_delta := known_delta
	var spread_known := known
	for _pass in OPEN_FILL_PASSES:
		spread_delta = _box_blur(spread_delta, ground.width, ground.height, OPEN_FILL_PX)
		spread_known = _box_blur(spread_known, ground.width, ground.height, OPEN_FILL_PX)
	for index in count:
		if known[index] == 0.0 and spread_known[index] > 0.0001:
			target[index] = natural[index] + spread_delta[index] / spread_known[index]

	# Soften pad edges and shoulders; held corridors stay exact. Graded pixels blur their
	# heights (a pad stays flat); the rest blur only the change, so ground nothing graded
	# reaches keeps every bump it had.
	for _pass in BLEND_PASSES:
		var delta := PackedFloat32Array()
		delta.resize(count)
		for index in count:
			delta[index] = target[index] - natural[index]
		var soft_target := _box_blur(target, ground.width, ground.height, BLEND_PX)
		var soft_delta := _box_blur(delta, ground.width, ground.height, BLEND_PX)
		for index in count:
			if hold[index] == 1:
				continue
			if graded[index] == 1:
				target[index] = soft_target[index]
			else:
				target[index] = natural[index] + soft_delta[index]

	# Inside the area the grading applies in full, easing to nothing at its edge; outside
	# it only street embankments reach.
	var fade := _box_blur(inside, ground.width, ground.height, EDGE_FADE_PX)
	fade = _box_blur(fade, ground.width, ground.height, EDGE_FADE_PX)
	var heights := PackedFloat32Array()
	heights.resize(count)
	var changed := false
	var water := float(patch.get("water_level", -INF))
	for polygon in held_lots:
		for index in _polygon_pixels(polygon, ground):
			# A street through or beside it still wins; only its own ground is held.
			if road_w[index] < 1.0:
				inside[index] = 0.0
				road_w[index] = 0.0
				hold[index] = 0
				fade[index] = 0.0
	for index in count:
		var amount := clampf(fade[index] * 2.0 - 1.0, 0.0, 1.0) * inside[index]
		amount = maxf(amount, road_w[index])
		if hold[index] == 1:
			amount = 1.0
		var value := lerpf(natural[index], target[index], amount)
		if natural[index] < water:
			value = natural[index]
		heights[index] = value
		if not changed and absf(value - natural[index]) > 0.0001:
			changed = true
	out["heights"] = heights
	out["changed"] = changed
	return out


## Mean ground around every street node.
static func _node_heights(nodes: Dictionary, ground: Lattice) -> Dictionary:
	var out := {}
	for key in nodes:
		var pos: Vector2 = nodes[key]["pos"]
		if bool(nodes[key].get("fixed", false)):
			out[key] = ground.sample(pos.x, pos.y)
			continue
		var total := ground.sample(pos.x, pos.y)
		var samples := 1
		for k in 8:
			var angle := TAU * float(k) / 8.0
			var p := pos + Vector2(cos(angle), sin(angle)) * NODE_RADIUS_M
			total += ground.sample(p.x, p.y)
			samples += 1
		out[key] = total / float(samples)
	return out


## The graded centre-line profile of one street: stations every ~STATION_M along it.
## `{stations: PackedFloat32Array (arc m), heights: PackedFloat32Array, grade: float,
## length: float}` or `{}`.
static func _edge_profile(edge: Dictionary, node_heights: Dictionary, ground: Lattice) -> Dictionary:
	var points: PackedVector2Array = edge["points"]
	var arc := _arc_lengths(points)
	var length := arc[arc.size() - 1]
	if length < 0.5:
		return {}
	var n := maxi(2, int(ceil(length / STATION_M)) + 1)
	var step := length / float(n - 1)
	var half := float(edge["half_width"])
	var stations := PackedFloat32Array()
	var natural := PackedFloat32Array()
	stations.resize(n)
	natural.resize(n)
	for i in n:
		var s := step * float(i)
		stations[i] = s
		var at := _point_at(points, arc, s)
		var normal := Vector2(-at["tangent"].y, at["tangent"].x)
		var total := 0.0
		for k in 5:
			var lateral := (float(k) - 2.0) * 0.4 * half
			var p: Vector2 = at["point"] + normal * lateral
			total += ground.sample(p.x, p.y)
		natural[i] = total / 5.0
	var start_h := float(node_heights.get(edge["a"], natural[0]))
	var end_h := float(node_heights.get(edge["b"], natural[n - 1]))
	var smooth := _moving_average(natural, maxi(1, int(round(SMOOTH_WINDOW_M / step))), false)
	var grade_limit := float(CLASS_GRADES.get(edge["class"], DEFAULT_GRADE))
	var heights := PackedFloat32Array()
	for attempt in 3:
		heights = _solve_profile(smooth, step, length, start_h, end_h, grade_limit)
		var worst := 0.0
		for i in n:
			worst = maxf(worst, absf(heights[i] - natural[i]))
		if worst <= MAX_DEVIATION_M or grade_limit >= STEEPEST_GRADE:
			break
		grade_limit = minf(grade_limit * 1.5, STEEPEST_GRADE)
	return {"stations": stations, "heights": heights, "grade": grade_limit, "length": length}


## A profile through `target` that starts at `start_h`, ends at `end_h` and never climbs
## faster than the grade allows (JUNCTION_GRADE within JUNCTION_REACH_M of either end).
## An impossible pair of ends steepens every step evenly just enough to connect them.
static func _solve_profile(
	target: PackedFloat32Array, step: float, length: float,
	start_h: float, end_h: float, grade_limit: float
) -> PackedFloat32Array:
	var n := target.size()
	var allow := PackedFloat32Array()
	allow.resize(n - 1)
	var total := 0.0
	for i in n - 1:
		var mid := step * (float(i) + 0.5)
		var g := grade_limit
		if mid < JUNCTION_REACH_M or length - mid < JUNCTION_REACH_M:
			g = minf(g, JUNCTION_GRADE)
		allow[i] = g * step
		total += allow[i]
	var need := absf(end_h - start_h)
	if need > total and total > 0.0:
		var scale := need / total * 1.0001
		for i in n - 1:
			allow[i] *= scale
		total *= scale
	var forward := PackedFloat32Array()
	forward.resize(n)
	for i in range(1, n):
		forward[i] = forward[i - 1] + allow[i - 1]
	var p := PackedFloat32Array()
	p.resize(n)
	for i in n:
		var back := total - forward[i]
		var upper := minf(start_h + forward[i], end_h + back)
		var lower := maxf(start_h - forward[i], end_h - back)
		p[i] = clampf(target[i], lower, maxf(lower, upper))
	p[0] = start_h
	p[n - 1] = end_h
	for i in range(1, n):
		p[i] = clampf(p[i], p[i - 1] - allow[i - 1], p[i - 1] + allow[i - 1])
	p[n - 1] = end_h
	for i in range(n - 2, -1, -1):
		p[i] = clampf(p[i], p[i + 1] - allow[i], p[i + 1] + allow[i])
	p[0] = start_h
	# Round off the corners where the profile meets its grade limit (vertical curves). The
	# window shrinks toward the ends, so both ends stay exactly at their nodes.
	return _moving_average(p, maxi(1, int(round(FINISH_WINDOW_M / step))), true)


## Centred moving average with radius `radius` samples. `pin_ends` shrinks the window
## near each end so the first and last values are unchanged.
static func _moving_average(values: PackedFloat32Array, radius: int, pin_ends: bool) -> PackedFloat32Array:
	var n := values.size()
	var prefix := PackedFloat64Array()
	prefix.resize(n + 1)
	for i in n:
		prefix[i + 1] = prefix[i] + values[i]
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var r := radius
		if pin_ends:
			r = mini(r, mini(i, n - 1 - i))
		var lo := maxi(0, i - r)
		var hi := mini(n - 1, i + r)
		out[i] = float((prefix[hi + 1] - prefix[lo]) / float(hi - lo + 1))
	return out


## Height of a graded profile at arc distance `s`.
static func profile_height(profile: Dictionary, s: float) -> float:
	var stations: PackedFloat32Array = profile["stations"]
	var heights: PackedFloat32Array = profile["heights"]
	var n := stations.size()
	if n == 0:
		return 0.0
	var length := float(profile["length"])
	var step := length / float(maxi(1, n - 1))
	var f := clampf(s / maxf(step, 0.0001), 0.0, float(n - 1))
	var i := mini(int(f), n - 2)
	return lerpf(heights[i], heights[i + 1], f - float(i)) if n >= 2 else heights[0]


## Level one lot into `target`. Returns its pad height, or null when it has no street.
static func _grade_lot(
	lot: Dictionary, edge_rows: Dictionary, profiles: Dictionary, ground: Lattice,
	target: PackedFloat32Array
) -> Variant:
	var polygon: PackedVector2Array = lot["polygon"]
	var centre := Vector2.ZERO
	for point in polygon:
		centre += point
	centre /= float(polygon.size())
	var access := _access_point(lot, centre, edge_rows, profiles, ground)
	var pixels := _polygon_pixels(polygon, ground)
	if pixels.is_empty():
		return null
	var natural_total := 0.0
	for index in pixels:
		natural_total += ground.heights[index]
	var natural_mean := natural_total / float(pixels.size())
	if access.is_empty():
		for index in pixels:
			target[index] = natural_mean
		return natural_mean
	var drive := clampf(float(lot["setback_m"]), DRIVEWAY_MIN_M, DRIVEWAY_MAX_M)
	var street_h := float(access["height"]) + DRIVEWAY_LIP_M
	var reach := DRIVEWAY_GRADE * drive
	var pad := street_h + clampf(natural_mean - street_h, -reach, reach)
	var front: Vector2 = access["front"]
	var inward: Vector2 = access["inward"]
	for index in pixels:
		var column := index % ground.width
		var row := index / ground.width
		var p := ground.world(column, row)
		var into := clampf((p - front).dot(inward) / drive, 0.0, 1.0)
		target[index] = lerpf(street_h, pad, into * into * (3.0 - 2.0 * into))
	return pad


## Where the lot's driveway meets its street: the nearest point of its access edge (or,
## failing that, of the nearest graded street) to the lot's centre.
static func _access_point(
	lot: Dictionary, centre: Vector2, edge_rows: Dictionary, profiles: Dictionary, ground: Lattice
) -> Dictionary:
	var candidates: Array = []
	var named := StringName(lot.get("access_edge", &""))
	if edge_rows.has(named):
		candidates.append(named)
	else:
		candidates = profiles.keys()
	var best := {}
	var best_distance := INF
	for key in candidates:
		var edge: Dictionary = edge_rows[key]
		var points: PackedVector2Array = edge["points"]
		var arc := _arc_lengths(points)
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var span := b - a
			var t := 0.0
			if span.length_squared() > 0.000001:
				t = clampf((centre - a).dot(span) / span.length_squared(), 0.0, 1.0)
			var q := a + span * t
			var distance := q.distance_to(centre)
			if distance >= best_distance:
				continue
			best_distance = distance
			var s := lerpf(arc[i], arc[i + 1], t)
			var height := ground.sample(q.x, q.y)
			if profiles.has(key):
				height = profile_height(profiles[key], s)
			var inward := (centre - q).normalized() if distance > 0.001 else Vector2.UP
			best = {
				"point": q,
				"height": height,
				"inward": inward,
				"front": q + inward * float(edge["half_width"]),
			}
	return best


## Write one street's corridor weights: 1 inside its right-of-way, easing to 0 over an
## embankment as wide as the cut or fill needs.
static func _raster_street(
	edge: Dictionary, profile: Dictionary, ground: Lattice,
	road_w: PackedFloat32Array, road_h: PackedFloat32Array, road_d: PackedFloat32Array
) -> void:
	var points: PackedVector2Array = edge["points"]
	var arc := _arc_lengths(points)
	var keep := _simplify(points, SIMPLIFY_TOLERANCE_M)
	var half := float(edge["half_width"])
	var reach := half + EMBANKMENT_MAX_M
	for k in keep.size() - 1:
		var ia: int = keep[k]
		var ib: int = keep[k + 1]
		var a := points[ia]
		var b := points[ib]
		var s0 := arc[ia]
		var s1 := arc[ib]
		var span := b - a
		var span2 := span.length_squared()
		for cell in _capsule_cells(a, b, reach, ground):
			var p := ground.world(cell.x, cell.y)
			var t := 0.0
			if span2 > 0.000001:
				t = clampf((p - a).dot(span) / span2, 0.0, 1.0)
			var distance := p.distance_to(a + span * t)
			if distance > reach:
				continue
			var index := cell.y * ground.width + cell.x
			var height := profile_height(profile, lerpf(s0, s1, t))
			var weight := 1.0
			if distance > half:
				var shoulder := clampf(
					absf(height - ground.heights[index]) * EMBANKMENT_RATIO,
					EMBANKMENT_MIN_M, EMBANKMENT_MAX_M
				)
				var x := (distance - half) / shoulder
				if x >= 1.0:
					continue
				weight = 1.0 - x * x * (3.0 - 2.0 * x)
			if weight > road_w[index] or (weight == road_w[index] and distance < road_d[index]):
				road_w[index] = weight
				road_h[index] = height
				road_d[index] = distance


## Hold a corridor at today's ground.
static func _raster_hold(
	a: Vector2, b: Vector2, half: float, ground: Lattice,
	natural: PackedFloat32Array, target: PackedFloat32Array, hold: PackedByteArray
) -> void:
	var span := b - a
	var span2 := span.length_squared()
	for cell in _capsule_cells(a, b, half, ground):
		var p := ground.world(cell.x, cell.y)
		var t := 0.0
		if span2 > 0.000001:
			t = clampf((p - a).dot(span) / span2, 0.0, 1.0)
		if p.distance_to(a + span * t) > half:
			continue
		var index := cell.y * ground.width + cell.x
		target[index] = natural[index]
		hold[index] = 1


## Lattice cells within `radius` of the segment a-b (a capsule), scanned row by row.
static func _capsule_cells(a: Vector2, b: Vector2, radius: float, ground: Lattice) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var pa := (a - ground.origin) / ground.spacing
	var pb := (b - ground.origin) / ground.spacing
	var r := radius / ground.spacing
	var row0 := maxi(0, int(floor(minf(pa.y, pb.y) - r)))
	var row1 := mini(ground.height - 1, int(ceil(maxf(pa.y, pb.y) + r)))
	var span := pb - pa
	var length := span.length()
	var unit := span / length if length > 0.000001 else Vector2.RIGHT
	var normal := Vector2(-unit.y, unit.x)
	for row in range(row0, row1 + 1):
		var z := float(row)
		var lo := INF
		var hi := -INF
		for c in [pa, pb]:
			var dz: float = z - c.y
			if absf(dz) <= r:
				var w := sqrt(r * r - dz * dz)
				lo = minf(lo, c.x - w)
				hi = maxf(hi, c.x + w)
		if length > 0.000001:
			# Inside the band: 0 <= u <= length and |v| <= r, both linear in x on this row.
			var band_lo := -INF
			var band_hi := INF
			var ok := true
			for constraint in [[unit.x, (z - pa.y) * unit.y, 0.0, length], [normal.x, (z - pa.y) * normal.y, -r, r]]:
				var coef: float = constraint[0]
				var fixed: float = constraint[1]
				var low: float = constraint[2]
				var high: float = constraint[3]
				if absf(coef) < 0.000001:
					if fixed < low or fixed > high:
						ok = false
					continue
				var x_a := (low - fixed) / coef + pa.x
				var x_b := (high - fixed) / coef + pa.x
				band_lo = maxf(band_lo, minf(x_a, x_b))
				band_hi = minf(band_hi, maxf(x_a, x_b))
			if ok and band_lo <= band_hi:
				lo = minf(lo, band_lo)
				hi = maxf(hi, band_hi)
		if lo > hi:
			continue
		var column0 := maxi(0, int(ceil(lo)))
		var column1 := mini(ground.width - 1, int(floor(hi)))
		for column in range(column0, column1 + 1):
			out.append(Vector2i(column, row))
	return out


## Lattice indices inside a polygon (pixel centres, even-odd), scanned row by row.
static func _polygon_pixels(polygon: PackedVector2Array, ground: Lattice) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := polygon.size()
	if n < 3:
		return out
	var local := PackedVector2Array()
	local.resize(n)
	var top := INF
	var bottom := -INF
	for i in n:
		local[i] = (polygon[i] - ground.origin) / ground.spacing
		top = minf(top, local[i].y)
		bottom = maxf(bottom, local[i].y)
	var row0 := maxi(0, int(ceil(top)))
	var row1 := mini(ground.height - 1, int(floor(bottom)))
	for row in range(row0, row1 + 1):
		var z := float(row)
		var crossings: Array[float] = []
		for i in n:
			var p := local[i]
			var q := local[(i + 1) % n]
			if (p.y <= z and q.y > z) or (q.y <= z and p.y > z):
				crossings.append(p.x + (z - p.y) / (q.y - p.y) * (q.x - p.x))
		crossings.sort()
		for k in range(0, crossings.size() - 1, 2):
			var column0 := maxi(0, int(ceil(crossings[k])))
			var column1 := mini(ground.width - 1, int(floor(crossings[k + 1])))
			for column in range(column0, column1 + 1):
				out.append(row * ground.width + column)
	return out


## 1.0 inside the polygon, 0.0 outside, one value per lattice cell.
static func _fill_polygon(polygon: PackedVector2Array, ground: Lattice) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(ground.width * ground.height)
	for index in _polygon_pixels(polygon, ground):
		out[index] = 1.0
	return out


## Separable box blur with radius `radius` cells, clamped at the edges.
static func _box_blur(values: PackedFloat32Array, width: int, height: int, radius: int) -> PackedFloat32Array:
	var temp := PackedFloat32Array()
	temp.resize(values.size())
	var span := float(radius * 2 + 1)
	for row in height:
		var base := row * width
		var sum := 0.0
		for k in range(-radius, radius + 1):
			sum += values[base + clampi(k, 0, width - 1)]
		for column in width:
			temp[base + column] = sum / span
			sum += values[base + clampi(column + radius + 1, 0, width - 1)]
			sum -= values[base + clampi(column - radius, 0, width - 1)]
	var out := PackedFloat32Array()
	out.resize(values.size())
	for column in width:
		var sum := 0.0
		for k in range(-radius, radius + 1):
			sum += temp[clampi(k, 0, height - 1) * width + column]
		for row in height:
			out[row * width + column] = sum / span
			sum += temp[clampi(row + radius + 1, 0, height - 1) * width + column]
			sum -= temp[clampi(row - radius, 0, height - 1) * width + column]
	return out


# --- polyline helpers --------------------------------------------------------

static func _arc_lengths(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	for i in range(1, points.size()):
		out[i] = out[i - 1] + points[i - 1].distance_to(points[i])
	return out


static func _point_at(points: PackedVector2Array, arc: PackedFloat32Array, s: float) -> Dictionary:
	var last := points.size() - 1
	for i in last:
		if s <= arc[i + 1] or i == last - 1:
			var span := arc[i + 1] - arc[i]
			var t := clampf((s - arc[i]) / span, 0.0, 1.0) if span > 0.000001 else 0.0
			var tangent := (points[i + 1] - points[i]).normalized()
			return {"point": points[i].lerp(points[i + 1], t), "tangent": tangent}
	return {"point": points[0], "tangent": Vector2.RIGHT}


## Indices of the vertices kept by a Douglas-Peucker pass (always the two ends).
static func _simplify(points: PackedVector2Array, tolerance: float) -> PackedInt32Array:
	var n := points.size()
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var stack: Array[Vector2i] = [Vector2i(0, n - 1)]
	while not stack.is_empty():
		var run: Vector2i = stack.pop_back()
		var a := points[run.x]
		var b := points[run.y]
		var worst := -1.0
		var at := -1
		for i in range(run.x + 1, run.y):
			var d := _segment_distance(points[i], a, b)
			if d > worst:
				worst = d
				at = i
		if at >= 0 and worst > tolerance:
			keep[at] = 1
			stack.append(Vector2i(run.x, at))
			stack.append(Vector2i(at, run.y))
	var out := PackedInt32Array()
	for i in n:
		if keep[i] == 1:
			out.append(i)
	return out


static func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var span := b - a
	var span2 := span.length_squared()
	if span2 <= 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(span) / span2, 0.0, 1.0)
	return p.distance_to(a + span * t)


static func _rows(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if value is Array:
		for raw in value as Array:
			if raw is Dictionary:
				out.append(raw as Dictionary)
	return out
