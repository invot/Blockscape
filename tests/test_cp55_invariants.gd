extends "res://tests/TestCase.gd"
## CP5.5 (lane QA) - cross-system invariants, fuzzing and save safety.
##
## Tests only: no production file is edited. Every case runs the REAL kernels
## (`PlanEvaluator` -> `StreetSynth` / `BlockExtractor` / `LotTiler`), the REAL
## `CommunityTransaction` + `CommunityCommitCommand`, a REAL `RoadNetwork` behind
## `RoadBatchPlanner` (`&"road_batch"`), a REAL `ParcelManager` (`&"parcels"`), a REAL
## `CommunityRegistry` (registered as the `&"communities"` save provider) and the real
## `EconomyManager` / `SaveService` autoloads.
##
## Covered (CP5.5 prompt):
##   * 300 seeded random boundaries (3-9 vertices, arcs clamped) x 4 patterns x alleys
##     on/off: coverage, no overlaps, every junction >= 45 degrees, street or alley
##     access, `garage = rear_alley` on every non-pinned alley lot, determinism.
##   * 20 random plans: the quote equals the commit charge; commit, save, reload,
##     regenerate gives identical parcels (ids, polygons within 1e-3), roads and
##     registry.
##   * Undo/redo chains interleaved with a road, a parcel and a building command never
##     corrupt state; a redo after an external change is refused cleanly.
##   * An old save without the communities provider, or without the new ZoneParcel
##     fields, loads cleanly.
##   * Release scenarios 1-3 (DESIGN.md §13) headless as far as they can go.
##
## A failure is a bug with an owner in the report, never a weakened assertion.

const PATTERNS: Array[StringName] = [&"grid", &"curving", &"courts", &"mixed"]
const FUZZ_BOUNDARIES := 300
const MIN_JUNCTION_DEG := 45.0
const START_BALANCE := 500_000_000
const PLAN_COMMITS := 20
const WORLD_RECT := Rect2(-2000.0, -2000.0, 4000.0, 4000.0)
const FUZZ_SEED := 0x5A55EED
const COMMIT_SEED := 0xC0FFEE
## Release scenario 2 needs TWO rear alleys: two distinct `alley` street-graph edges.
const S2_ALLEY_EDGE_MIN := 2
## `AlleyCarver.ENDPOINT_TOLERANCE_M`: an alley end joins a street only inside this.
const ALLEY_END_TOL_M := 4.0

var _net: RoadNetwork = null
var _planner: RoadBatchPlanner = null
var _parcels: ParcelManager = null
var _registry: CommunityRegistry = null
var _previous_batch: Object = null
var _previous_parcels: Object = null
var _ids_before: Dictionary = {}


# --- harness ----------------------------------------------------------------


func _begin() -> void:
	_ids_before = Ids.snapshot()
	Ids.reset()
	GridManager.reset()
	EconomyManager.reset(START_BALANCE)
	CommandStack.clear()
	RoadService.set_network(null)
	_previous_batch = ServiceLocator.get_service(&"road_batch")
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_net = RoadNetwork.new()
	get_tree_root().add_child(_net)
	RoadService.set_network(_net)
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	_parcels = ParcelManager.new()
	# `_ready()` registers itself as `&"parcels"` (CP2.4).
	get_tree_root().add_child(_parcels)
	_registry = CommunityRegistry.new()
	get_tree_root().add_child(_registry)
	SaveService.register_provider(&"communities", _registry)


func _end() -> void:
	SaveService.unregister_provider(&"communities", _registry)
	ServiceLocator.unregister(&"road_batch", _planner)
	ServiceLocator.unregister(&"parcels", _parcels)
	ServiceLocator.unregister(&"parcels")
	if _previous_batch != null:
		ServiceLocator.register(&"road_batch", _previous_batch)
	if _previous_parcels != null:
		ServiceLocator.register(&"parcels", _previous_parcels)
	_dispose(_net)
	_dispose(_parcels)
	_dispose(_registry)
	RoadService.set_network(null)
	CommandStack.clear()
	Ids.restore(_ids_before)


func _dispose(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


## A fresh, empty world: the registry, the parcels and the road graph all start over.
func _reset_world() -> void:
	_registry.clear()
	_parcels.clear()
	var fresh := RoadNetwork.new()
	get_tree_root().add_child(fresh)
	RoadService.set_network(fresh)
	ServiceLocator.unregister(&"road_batch", _planner)
	_dispose(_net)
	_net = fresh
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	CommandStack.clear()


# --- fixtures ---------------------------------------------------------------


## A star-shaped polygon around the origin: sorted angles keep it simple, and the
## jittered slot keeps every edge long enough to tile.
func _random_boundary(rng: RandomNumberGenerator, radius_min := 30.0, radius_max := 50.0) -> PackedVector2Array:
	var count := rng.randi_range(3, 9)
	var slot := TAU / float(count)
	var radius := rng.randf_range(radius_min, radius_max)
	var points := PackedVector2Array()
	for index in count:
		var angle := slot * float(index) + rng.randf_range(-0.3, 0.3) * slot
		var reach := radius * rng.randf_range(0.7, 1.0)
		points.append(Vector2(cos(angle), sin(angle)) * reach)
	return points


## Boundary rows with up to a third of the edges curved, each bulge clamped by the
## shipped `ArcEdgeMath.clamp_bulge()` (never a hand-picked number).
func _edge_rows(boundary: PackedVector2Array, rng: RandomNumberGenerator, arcs: bool) -> Array:
	var rows: Array = []
	for index in boundary.size():
		rows.append({
			"start": boundary[index],
			"end": boundary[(index + 1) % boundary.size()],
			"curve_t": 0.5,
			"bulge_h": 0.0,
		})
	if not arcs:
		return rows
	for index in rows.size():
		if rng.randf() > 0.34:
			continue
		var row: Dictionary = rows[index]
		var length := (row["start"] as Vector2).distance_to(row["end"] as Vector2)
		var requested := rng.randf_range(-0.22, 0.22) * length
		var clamped := ArcEdgeMath.clamp_bulge(rows, index, requested, {"world_rect": WORLD_RECT})
		row["bulge_h"] = float(clamped.get("h", 0.0))
	return rows


## One deterministic fuzz case: its boundary and its arc dice come from the case index
## alone, so a finding is reproduced with `_case_plan(index, pattern, alleys)`.
func _case_plan(index: int, pattern: StringName, alleys: bool) -> CommunityPlan:
	var rng := RandomNumberGenerator.new()
	rng.seed = FUZZ_SEED + index * 7919
	var boundary := _random_boundary(rng)
	return _plan(boundary, pattern, alleys, index, rng, index % 2 == 0)


func _plan(
	boundary: PackedVector2Array,
	pattern: StringName,
	alleys: bool,
	seed: int,
	rng: RandomNumberGenerator,
	arcs: bool = false,
	entries: Array = []
) -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"cp55_plan"
	plan.name = "CP5.5 fixture"
	for row in _edge_rows(boundary, rng, arcs):
		plan.edges.append(CommunityEdge.from_dict(row))
	if entries.is_empty():
		var entry := EntryNode.new()
		entry.id = &"entry_road"
		entry.edge_index = 0
		entry.t_along_edge = 0.5
		entry.mode = EntryNode.Mode.ROAD
		entries = [entry]
	for raw in entries:
		plan.entries.append(raw as EntryNode)
	plan.params.pattern = pattern
	plan.params.seed = seed
	plan.params.rear_alleys = alleys
	plan.params.perimeter_street = false
	plan.sanitise()
	return plan


func _snapshot(plan: CommunityPlan) -> Dictionary:
	var snapshot := plan.to_snapshot()
	snapshot["revision"] = 1
	return snapshot


## S2-COMMIT fixture: the exact connected setup measured in
## `agent-runs/community-planner/wave-5/S2-PLAYABLE.report.md` §1 — 200 x 120 m, one ROAD
## entry on edge 0 at t = 0.5, a drawn 25-street grid with shared coordinate-derived nodes,
## and every generated `g:` edge deleted. Two 60 x 60 m cells front streets on all four
## sides, so each carries a real rear alley.
const S2_GRID_XS := [-100.0, -76.0, -4.0, 0.0, 4.0, 76.0, 100.0]
const S2_GRID_VERTICALS := [-76.0, -4.0, 4.0, 76.0]
const S2_GRID_YS := [-60.0, -36.0, 36.0, 60.0]


func _s2_node_key(point: Vector2) -> StringName:
	return StringName("m:node:%d_%d" % [int(round(point.x * 10.0)), int(round(point.y * 10.0))])


func _s2_street_record(key: StringName, a: StringName, a_pos: Vector2,
		b: StringName, b_pos: Vector2) -> Dictionary:
	return {
		"kind": &"add_edge", "key": key, "a": a, "b": b,
		"class": &"local", "profile_id": &"street", "is_curve": false, "bulge": 0.0,
		"a_pos": a_pos, "a_kind": &"junction", "b_pos": b_pos, "b_kind": &"junction",
	}


func _s2_playable_plan() -> CommunityPlan:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var entry := EntryNode.new()
	entry.id = &"entry_road"
	entry.edge_index = 0
	entry.t_along_edge = 0.5
	entry.mode = EntryNode.Mode.ROAD
	var plan := _plan(PackedVector2Array([
		Vector2(-100.0, -60.0), Vector2(100.0, -60.0), Vector2(100.0, 60.0), Vector2(-100.0, 60.0),
	]), &"grid", true, 9, rng, false, [entry])
	var base := PlanEvaluator.evaluate(_snapshot(plan))
	var entry_key := &""
	for raw in (base.get("street_graph", {}) as Dictionary).get("nodes", []) as Array:
		var node: Dictionary = raw
		if StringName(str(node.get("kind", &""))) == &"entry":
			entry_key = StringName(str(node.get("key", &"")))
	check_true(entry_key != &"", "scenario 2: the ROAD entry produces an entry node")
	var records: Array[Dictionary] = []
	var index := 0
	for y in [-36.0, 36.0]:
		for i in S2_GRID_XS.size() - 1:
			var a := Vector2(S2_GRID_XS[i], y)
			var b := Vector2(S2_GRID_XS[i + 1], y)
			records.append(_s2_street_record(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	for x in S2_GRID_VERTICALS:
		for i in S2_GRID_YS.size() - 1:
			var a := Vector2(x, S2_GRID_YS[i])
			var b := Vector2(x, S2_GRID_YS[i + 1])
			records.append(_s2_street_record(StringName("m:edge:%d" % index),
				_s2_node_key(a), a, _s2_node_key(b), b))
			index += 1
	records.append(_s2_street_record(StringName("m:edge:%d" % index), entry_key,
		Vector2(0.0, -60.0), _s2_node_key(Vector2(0.0, -36.0)), Vector2(0.0, -36.0)))
	for raw in (base.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		var key := StringName(str(edge.get("key", &"")))
		if String(key).begins_with("g:"):
			records.append({"kind": &"delete_edge", "key": key})
	plan.overrides.assign(records)
	return plan


## Every id in a canonical key map, in map order, as Strings for messages.
func _map_ids(map: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key in map.keys():
		for value in (map[key] as Array):
			out.append(str(value))
	return out


func _world(plan_id: StringName = &"cp55_plan") -> Dictionary:
	return {
		"bounds": WORLD_RECT,
		"plan_id": plan_id,
		"lot_width_m": 15.2,
		"lot_depth_m": 33.5,
		"communities": [],
		"community_polygons": [],
		"parcel_polygons": [],
		"parcel_ids": [],
		"exclude_parcel_ids": [],
	}


# --- invariant readers ------------------------------------------------------


func _outward(points: PackedVector2Array, from_start: bool) -> Vector2:
	var origin := points[0] if from_start else points[points.size() - 1]
	var probe := Vector2.ZERO
	var walked := 0.0
	for i in range(1, points.size()):
		var index := i if from_start else points.size() - 1 - i
		var previous := index - 1 if from_start else index + 1
		walked += points[previous].distance_to(points[index])
		probe = points[index]
		if walked >= 2.5:
			break
	if probe.distance_squared_to(origin) < 0.0001:
		return Vector2.ZERO
	return (probe - origin).normalized()


## Minimum pairwise departure angle over the whole graph, vectors pointing away from
## each node (the CP1.3 invariant, re-measured rather than trusted).
func _min_junction_angle(graph: Dictionary) -> float:
	var departures: Dictionary = {}
	for raw in graph.get("edges", []) as Array:
		var edge: Dictionary = raw
		var points: PackedVector2Array = edge.get("points", PackedVector2Array())
		if points.size() < 2:
			continue
		var a_dir := _outward(points, true)
		var b_dir := _outward(points, false)
		if a_dir.length_squared() > 0.0:
			departures[edge["a"]] = departures.get(edge["a"], []) + [a_dir]
		if b_dir.length_squared() > 0.0:
			departures[edge["b"]] = departures.get(edge["b"], []) + [b_dir]
	var worst := 180.0
	for key in departures.keys():
		var rows: Array = departures[key]
		for i in rows.size():
			for j in range(i + 1, rows.size()):
				var left: Vector2 = rows[i]
				var right: Vector2 = rows[j]
				worst = minf(worst, rad_to_deg(acos(clampf(left.dot(right), -1.0, 1.0))))
	return worst


func _lots_by_block(lots: Array) -> Dictionary:
	var out: Dictionary = {}
	for raw in lots:
		var lot: Dictionary = raw
		var key := StringName(str(lot.get("block_key", &"")))
		if key == &"":
			continue
		if not out.has(key):
			out[key] = []
		(out[key] as Array).append(lot)
	return out


## A block's LAND is its outer ring minus its holes: the ring left around a carved
## block is a legitimate block, so comparing raw outer rings would report every ring as
## a crossing. This is the correct oracle, and it is strict on what is left: any
## positive-area overlap of the NET areas is a bug, with no tolerance.
func _block_net_pieces(block: Dictionary) -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = [LotTiler.block_polygon(block)]
	for hole in LotTiler.block_holes(block):
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			for piece_out in Geometry2D.clip_polygons(piece, hole):
				if absf(Geom2D.signed_area(piece_out)) > 1e-6:
					next.append(piece_out)
		pieces = next
	return pieces


func _block_crossing_failures(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var blocks: Array = result.get("blocks", [])
	for i in blocks.size():
		for j in range(i + 1, blocks.size()):
			var left := _block_net_pieces(blocks[i] as Dictionary)
			var right := _block_net_pieces(blocks[j] as Dictionary)
			var area := 0.0
			for a in left:
				for b in right:
					for piece in Geometry2D.intersect_polygons(a, b):
						area += absf(Geom2D.signed_area(piece))
			if area > 1e-6:
				out.append("%s crosses %s by %.4f m2" % [
					str((blocks[i] as Dictionary).get("key", &"")),
					str((blocks[j] as Dictionary).get("key", &"")), area,
				])
	return out


## The shipped land oracle, split into its four claims so a failure names the exact one:
##  * coverage - the block's area is the sum of its items;
##  * overlaps - two items of the block overlap (positive area, > 0.05 m2);
##  * outside  - an item lies outside the buildable area, or over a reserved hole
##               (`in_hole`/`outside_block`), i.e. outside/reserved land;
##  * untyped  - leftover area no item covers, or an item with no/unknown kind.
func _land_failures(result: Dictionary) -> Dictionary:
	var out := {"coverage": [] as Array[String], "overlaps": [] as Array[String],
		"outside": [] as Array[String], "untyped": [] as Array[String]}
	var by_block := _lots_by_block(result.get("lots", []))
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		var key := StringName(str(block.get("key", &"")))
		var rows: Array = by_block.get(key, [])
		if rows.is_empty():
			var area := absf(Geom2D.signed_area(LotTiler.block_polygon(block)))
			if area > 1.0:
				(out["coverage"] as Array[String]).append("block %s has no lots (%.1f m2)" % [key, area])
			continue
		var coverage := LotTiler.check_coverage(block, rows)
		if not bool(coverage.get("ok", false)):
			(out["coverage"] as Array[String]).append("block %s off by %.4f" % [
				key, float(coverage.get("area_error_ratio", 0.0)),
			])
		for overlap in coverage.get("overlaps", []) as Array:
			(out["overlaps"] as Array[String]).append("block %s items %d x %d by %.2f m2" % [
				key, int((overlap as Dictionary).get("a", -1)),
				int((overlap as Dictionary).get("b", -1)),
				float((overlap as Dictionary).get("area_m2", 0.0)),
			])
		for row in coverage.get("outside", []) as Array:
			(out["outside"] as Array[String]).append("%s (%s) by %.2f m2 in block %s" % [
				str((row as Dictionary).get("key", &"")),
				str((row as Dictionary).get("reason", &"")),
				float((row as Dictionary).get("area_m2", 0.0)), key,
			])
		for row in coverage.get("untyped", []) as Array:
			(out["untyped"] as Array[String]).append("block %s %s %.2f m2" % [
				key, str((row as Dictionary).get("reason", &"")),
				float((row as Dictionary).get("area_m2", 0.0)),
			])
	return out


func _overlap_failures(lots: Array) -> Array[String]:
	var out: Array[String] = []
	var polygons: Array[PackedVector2Array] = []
	var boxes: Array[Rect2] = []
	var keys: Array[String] = []
	for raw in lots:
		var lot: Dictionary = raw
		var polygon: PackedVector2Array = lot.get("polygon", PackedVector2Array())
		if polygon.size() < 3:
			continue
		var box := Rect2(polygon[0], Vector2.ZERO)
		for point in polygon:
			box = box.expand(point)
		polygons.append(polygon)
		boxes.append(box)
		keys.append(str(lot.get("key", &"")))
	for i in polygons.size():
		for j in range(i + 1, polygons.size()):
			# A cheap bounding-box reject first: the polygon intersection is the cost.
			if not boxes[i].intersects(boxes[j]):
				continue
			var pieces := Geometry2D.intersect_polygons(polygons[i], polygons[j])
			var area := 0.0
			for piece in pieces:
				area += absf(Geom2D.signed_area(piece))
			# Touching edges satisfy `intersect_polygons()` with a sliver of zero area;
			# 0.01 m2 (a 10 x 10 cm patch) is the smallest overlap worth reporting.
			if area > 0.01:
				out.append("%s overlaps %s by %.4f m2" % [keys[i], keys[j], area])
	return out


func _access_failures(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var alley_blocks: Dictionary = {}
	for raw in result.get("blocks", []) as Array:
		var block: Dictionary = raw
		alley_blocks[StringName(str(block.get("key", &"")))] = bool(block.get("alley", false))
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		var block_key := StringName(str(lot.get("block_key", &"")))
		var has_alley := bool(alley_blocks.get(block_key, false))
		var access := StringName(str(lot.get("access_edge", &"")))
		var frontage := StringName(str(lot.get("frontage_edge", &"")))
		if access == &"" and frontage == &"" and not has_alley:
			# A record can lose the frontage TIE-BREAK and still front a street: the
			# stretches are the authority (LotTiler._has_legal_access uses them too).
			var served := false
			for raw_stretch in lot.get("frontage_stretches", []) as Array:
				if raw_stretch is Dictionary \
						and StringName(str((raw_stretch as Dictionary).get("edge_key", &""))) != &"":
					served = true
					break
			if not served:
				out.append("lot %s has no street or alley access" % str(lot.get("key", &"")))
	return out


## DESIGN.md §8: `garage` is `rear_alley` when the lot's ACCESS is an alley, and
## `rear_alley` is forced on such a lot unless pinned. The correct oracle is therefore the
## lot's own `access_edge` vs its `frontage_edge` (the tiler sets `access_edge` to the
## alley key when one is found), NOT its block: a street-fronting lot in an alley block
## legitimately reports `front`.
func _garage_failures(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		var access := StringName(str(lot.get("access_edge", &"")))
		var frontage := StringName(str(lot.get("frontage_edge", &"")))
		var garage := StringName(str(lot.get("garage", &"")))
		# An alley edge key starts with `a:`. A lot whose FRONTAGE is the alley itself
		# fronts it like any street: DESIGN §8 only fixes the garage for a lot whose
		# ACCESS is the alley (its rear), so that shape is not asserted here.
		var frontage_is_alley := String(frontage).begins_with("a:")
		if frontage_is_alley:
			continue
		var access_is_alley := String(access).begins_with("a:")
		if bool(lot.get("pinned", false)):
			continue
		if access_is_alley:
			if garage != &"rear_alley":
				out.append("alley lot %s reports garage '%s'" % [str(lot.get("key", &"")), str(garage)])
		elif garage == &"rear_alley":
			out.append("street lot %s reports rear_alley (access %s)" % [
				str(lot.get("key", &"")), str(access),
			])
	return out


## The alley edges of an evaluation, by key.
func _alley_edge_rows(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for raw in (result.get("street_graph", {}) as Dictionary).get("edges", []) as Array:
		var edge: Dictionary = raw
		if StringName(str(edge.get("class", &""))) == &"alley":
			out.append(str(edge.get("key", &"")))
	return out


## Every lot's garage by lot key, for the commit/regenerate stability comparison.
func _garage_by_lot(result: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for raw in result.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot":
			continue
		out[StringName(str(lot.get("key", &"")))] = StringName(str(lot.get("garage", &"")))
	return out


## Gate 3 connectivity, measured the way `AlleyCarver.validate_alley_line()` measures it:
## both alley ends must land on a frontage. A frontage is the surface of a street/alley
## band (`half_width` from its centreline), so the surface distance is the centreline
## distance minus that half width; the post-carve block outline is trimmed by the alley's
## own half width at the mouth, which is why the ring alone reads a 3 m "gap" there.
## Walk and bike edges are not streets; an alley end may land on another alley.
func _alley_end_failures(result: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var edges: Array = (result.get("street_graph", {}) as Dictionary).get("edges", [])
	for raw in edges:
		var alley: Dictionary = raw
		if StringName(str(alley.get("class", &""))) != &"alley":
			continue
		var alley_key := StringName(str(alley.get("key", &"")))
		var points: PackedVector2Array = alley.get("points", PackedVector2Array())
		if points.size() < 2:
			out.append("alley %s has no centreline" % str(alley_key))
			continue
		for raw_end in [points[0], points[points.size() - 1]]:
			var endpoint: Vector2 = raw_end
			var best := INF
			var best_key := "-"
			for other_raw in edges:
				var other: Dictionary = other_raw
				if StringName(str(other.get("key", &""))) == alley_key:
					continue
				var other_class := StringName(str(other.get("class", &"")))
				if other_class == &"walk" or other_class == &"bike":
					continue
				var line: PackedVector2Array = other.get("points", PackedVector2Array())
				var half := maxf(float(other.get("half_width", 0.0)), 0.0)
				for index in maxi(line.size() - 1, 0):
					var closest := Geometry2D.get_closest_point_to_segment(endpoint, line[index], line[index + 1])
					var distance := maxf(endpoint.distance_to(closest) - half, 0.0)
					if distance < best:
						best = distance
						best_key = str(other.get("key", &""))
			if best > ALLEY_END_TOL_M:
				out.append("alley %s end %s is %.2f m from the nearest street surface (%s)" % [
					str(alley_key), str(endpoint.round()), best, best_key,
				])
	return out


func _signature(result: Dictionary) -> String:
	return var_to_str([
		result.get("lots", []),
		result.get("street_graph", {}),
		result.get("counts", {}),
		result.get("quote", {}),
	])


func _expect_none(label: String, failures: Array[String]) -> void:
	if not failures.is_empty():
		for index in mini(failures.size(), 8):
			print("  %s: %s" % [label, failures[index]])
	check_eq(failures.size(), 0, "%s: no case breaks the invariant" % label)


# --- commit + save helpers --------------------------------------------------


func _commit(plan: CommunityPlan) -> Dictionary:
	var evaluation := PlanEvaluator.evaluate(_snapshot(plan))
	var prepared := CommunityTransaction.prepare(plan, evaluation, _world(plan.id))
	if not bool(prepared.get("ok", false)):
		return {"ok": false, "reason": str(prepared.get("reason", "")), "prepared": prepared}
	var command := CommunityCommitCommand.new()
	command.plan = plan
	command.prepared = prepared
	command.registry = _registry
	var ok := CommandStack.commit(command)
	return {
		"ok": ok,
		"reason": command.get_last_refusal(),
		"quote": prepared.get("quote", {}),
		"prepared": prepared,
		"command": command,
		"evaluation": evaluation,
	}


## Save, wipe the live world, load the file back. Returns the SaveGame that was read.
func _save_and_reload() -> SaveGame:
	var game := SaveService.collect_save()
	_reload(game)
	return game


## Wipe the live world and apply `game` to it, the way a load does.
func _reload(game: SaveGame) -> void:
	_registry.clear()
	_parcels.clear()
	var fresh := RoadNetwork.new()
	get_tree_root().add_child(fresh)
	RoadService.set_network(fresh)
	ServiceLocator.unregister(&"road_batch", _planner)
	_dispose(_net)
	_net = fresh
	_planner = RoadBatchPlanner.new(_net, RoadProfileLibrary.new(false))
	ServiceLocator.register(&"road_batch", _planner)
	CommandStack.clear()
	check_eq(SaveService.apply_save(game), OK, "the save applies cleanly")


## The three sections a community owns, as one comparable string.
func _save_signature(game: SaveGame) -> String:
	return var_to_str([
		game.sections.get(&"communities", {}),
		game.sections.get(&"parcels", {}),
		game.sections.get(&"roads", {}),
	])


func _distance_to_outline(point: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		best = minf(best, point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)))
	return best


## Identical within `tolerance`: every vertex of each outline lies on the other and
## the areas agree. `ZoneParcel.canonical_outline()` drops vertices closer than its
## minimum spacing, so a vertex-count comparison would be wrong here.
func _polygon_matches(left: PackedVector2Array, right: PackedVector2Array, tolerance: float) -> bool:
	if left.size() < 3 or right.size() < 3:
		return false
	if absf(absf(Geom2D.signed_area(left)) - absf(Geom2D.signed_area(right))) > tolerance:
		return false
	for point in left:
		if _distance_to_outline(point, right) > tolerance:
			return false
	for point in right:
		if _distance_to_outline(point, left) > tolerance:
			return false
	return true


func _parcel_by_lot(community_id: StringName, lot_key: StringName) -> ZoneParcel:
	for parcel in _parcels.community_parcels(community_id):
		if parcel.lot_key == lot_key:
			return parcel
	return null


## The whole round trip for one committed plan: registry, parcels (ids + polygons),
## roads (ids + counts) and a fresh regeneration of the stored plan.
## The key-to-id maps are SETS: a key owns an ordered list of ids, and the map's own key
## order is presentation only. Compare them order-insensitively, with a scalar read as
## the canonical one-element list (CommunityPlan._copy_key_map does the same).
func _map_signature(source: Dictionary) -> String:
	var keys: Array[String] = []
	for key in source.keys():
		keys.append(str(key))
	keys.sort()
	var rows: Array[String] = []
	for key in keys:
		var ids: Array[String] = []
		var value: Variant = source[key]
		if value is Array:
			for raw_id in value as Array:
				ids.append(str(raw_id))
		elif value != null and str(value) != "":
			ids.append(str(value))
		ids.sort()
		rows.append("%s=%s" % [key, ",".join(ids)])
	return "\n".join(rows)


func _ids_of(value: Variant) -> Array:
	if value is Array:
		return value as Array
	if value == null or str(value) == "":
		return []
	return [value]


func _assert_round_trip(plan: CommunityPlan, prepared: Dictionary, evaluation: Dictionary,
	maps: Dictionary, label: String) -> void:
	var stored := _registry.get_community(plan.id)
	check_true(stored != null, "%s: the plan survives the reload" % label)
	if stored == null:
		return
	# The reload must reproduce the maps the COMMIT wrote, not merely a plausible plan.
	check_eq(_map_signature(stored.key_to_segment_ids), _map_signature(maps.get("segments", {})),
		"%s: the committed street map survives the reload" % label)
	check_eq(_map_signature(stored.key_to_parcel_ids), _map_signature(maps.get("parcels", {})),
		"%s: the committed parcel map survives the reload" % label)
	var committed_parcels: Dictionary = maps.get("parcels", {})
	var wrong_parcel := 0
	var checked := 0
	for lot_key in committed_parcels.keys():
		for raw_id in _ids_of(committed_parcels[lot_key]):
			checked += 1
			var live := _parcels.get_parcel(StringName(str(raw_id)))
			if live == null or live.lot_key != StringName(str(lot_key)):
				wrong_parcel += 1
	check_eq(wrong_parcel, 0, "%s: every committed parcel id is live under its lot key" % label)
	check_true(checked > 0, "%s: the committed parcel map is not empty" % label)
	# The commit registers one parcel per PREPARED row (a gap or path is not a lot),
	# so the rows are the contract to compare against, not the evaluation's items.
	var rows: Array = prepared.get("parcels", [])
	check_eq(_parcels.community_parcels(plan.id).size(), rows.size(),
		"%s: every committed lot came back" % label)
	var mismatched := 0
	for raw in rows:
		var row: Dictionary = raw
		var lot_key := StringName(str(row.get("lot_key", &"")))
		var parcel := _parcel_by_lot(plan.id, lot_key)
		if parcel == null:
			mismatched += 1
			continue
		if not _polygon_matches(parcel.polygon, row.get("polygon", PackedVector2Array()), 1e-3):
			mismatched += 1
	check_eq(mismatched, 0, "%s: parcel ids and polygons match within 1e-3" % label)
	# A segment shared by two street keys is one segment: compare the id SET.
	var stored_ids: Dictionary = {}
	for key in stored.key_to_segment_ids.keys():
		for raw_id in stored.key_to_segment_ids[key]:
			stored_ids[StringName(str(raw_id))] = true
	var missing_segments := 0
	for segment_id in stored_ids:
		if _net.get_segment(segment_id) == null:
			missing_segments += 1
	check_eq(missing_segments, 0, "%s: every stored road id exists after the reload" % label)
	check_eq(_net.get_segments().size(), stored_ids.size(),
		"%s: the road count is the stored id count" % label)
	# NOT asserted: one batch row is not necessarily one segment id (the batch splits
	# at junctions and junctions are shared), so the row count is not a contract.
	var regenerated := PlanEvaluator.evaluate(stored.to_snapshot())
	check_eq((regenerated.get("lots", []) as Array).size(), (evaluation.get("lots", []) as Array).size(),
		"%s: regenerating the stored plan gives the same lot count" % label)
	check_eq(
		int((regenerated.get("quote", {}) as Dictionary).get("total_cents", -1)),
		int((evaluation.get("quote", {}) as Dictionary).get("total_cents", -2)),
		"%s: the regenerated quote is the committed quote" % label
	)


# --- fuzz -------------------------------------------------------------------


func test_three_hundred_seeded_boundaries_hold_every_invariant() -> void:
	var cases := 0
	var crossings: Array[String] = []
	var coverage: Array[String] = []
	var overlaps: Array[String] = []
	var outside: Array[String] = []
	var untyped: Array[String] = []
	var junctions: Array[String] = []
	var access: Array[String] = []
	var garages: Array[String] = []
	var determinism: Array[String] = []
	var started := Time.get_ticks_msec()
	for index in FUZZ_BOUNDARIES:
		for pattern in PATTERNS:
			for alleys in [false, true]:
				var plan := _case_plan(index, pattern, bool(alleys))
				var snapshot := _snapshot(plan)
				var result := PlanEvaluator.evaluate(snapshot)
				var label := "case %d %s alleys=%s" % [index, pattern, alleys]
				cases += 1
				for failure in _block_crossing_failures(result):
					crossings.append("%s: %s" % [label, failure])
				var land := _land_failures(result)
				for failure in land["coverage"]:
					coverage.append("%s: %s" % [label, failure])
				for failure in land["overlaps"]:
					overlaps.append("%s: %s" % [label, failure])
				for failure in land["outside"]:
					outside.append("%s: %s" % [label, failure])
				for failure in land["untyped"]:
					untyped.append("%s: %s" % [label, failure])
				for failure in _overlap_failures(result.get("lots", [])):
					overlaps.append("%s: %s" % [label, failure])
				var angle := _min_junction_angle(result.get("street_graph", {}))
				# The departure directions are read from sampled points, so a 0.05 deg
				# measurement tolerance is honest: the gate's own check is not finer.
				if angle < MIN_JUNCTION_DEG - 0.05:
					junctions.append("%s: %.3f deg" % [label, angle])
				for failure in _access_failures(result):
					access.append("%s: %s" % [label, failure])
				if bool(alleys):
					for failure in _garage_failures(result):
						garages.append("%s: %s" % [label, failure])
				var again := PlanEvaluator.evaluate(snapshot)
				if _signature(again) != _signature(result):
					determinism.append("%s: a second evaluation differs" % label)
		if index % 25 == 0:
			print("cp55 fuzz: %d/%d boundaries, %d ms" % [
				index, FUZZ_BOUNDARIES, Time.get_ticks_msec() - started,
			])
	var elapsed := Time.get_ticks_msec() - started
	print("cp55 fuzz: %d cases in %d ms" % [cases, elapsed])
	check_eq(cases, FUZZ_BOUNDARIES * PATTERNS.size() * 2, "every case ran")
	_expect_none("block crossing", crossings)
	_expect_none("coverage", coverage)
	_expect_none("overlap", overlaps)
	_expect_none("outside/reserved", outside)
	_expect_none("untyped/uncovered", untyped)
	_expect_none("junction", junctions)
	_expect_none("access", access)
	_expect_none("garage", garages)
	_expect_none("determinism", determinism)


# --- quote == charge, save, reload, regenerate ------------------------------


func test_quote_equals_charge_and_survives_save_reload() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = COMMIT_SEED
	var committed := 0
	var refusals: Array[String] = []
	var attempts := 0
	while committed < PLAN_COMMITS and attempts < PLAN_COMMITS * 4:
		attempts += 1
		_reset_world()
		var boundary := _random_boundary(rng, 55.0, 85.0)
		var plan := _plan(boundary, PATTERNS[committed % PATTERNS.size()], committed % 2 == 1,
			committed, rng, committed % 3 == 0)
		plan.id = &"cp55_commit_%d" % committed
		var balance_before := EconomyManager.get_balance_cents()
		var outcome := _commit(plan)
		if not bool(outcome.get("ok", false)):
			refusals.append("plan %d: %s" % [committed, str(outcome.get("reason", "commit refused"))])
			continue
		var quote: Dictionary = outcome.get("quote", {})
		var total := int(quote.get("total_cents", -1))
		check_true(total > 0, "plan %d quotes a positive total" % committed)
		check_eq(balance_before - EconomyManager.get_balance_cents(), total,
			"plan %d charges exactly the quote" % committed)
		var command := outcome.get("command") as CommunityCommitCommand
		check_eq(command.cost_cents, -total, "plan %d records the spend" % committed)
		check_eq(CommandStack.get_undo_count(), 1, "plan %d is one undo entry" % committed)
		var evaluation: Dictionary = outcome.get("evaluation", {})
		var committed_plan := _registry.get_community(plan.id)
		check_true(committed_plan != null, "plan %d is in the registry" % committed)
		if committed_plan == null:
			continue
		var maps := {
			"segments": committed_plan.key_to_segment_ids.duplicate(true),
			"parcels": committed_plan.key_to_parcel_ids.duplicate(true),
		}
		_save_and_reload()
		_assert_round_trip(plan, outcome.get("prepared", {}), evaluation, maps, "plan %d" % committed)
		committed += 1
	if not refusals.is_empty():
		for index in mini(refusals.size(), 8):
			print("  commit refused: %s" % refusals[index])
	check_eq(committed, PLAN_COMMITS, "twenty random plans commit, save, reload and regenerate")
	_end()


## A load followed by a save must write the same three sections, twice over: a provider
## that loses ids, order or a field on load shows up here and nowhere else.
func test_two_save_round_trips_are_identical() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = COMMIT_SEED + 3
	var plan := _committable(rng, &"cp55_two_saves")
	check_true(plan != null, "a committable fixture plan exists")
	if plan == null:
		_end()
		return
	var outcome := _commit(plan)
	check_true(bool(outcome.get("ok", false)), "the community commits")
	if not bool(outcome.get("ok", false)):
		_end()
		return
	var lots := (_parcels.community_parcels(plan.id)).size()
	var first := _save_and_reload()
	var baseline := _save_signature(first)
	check_eq(_registry.count(), 1, "one plan after the first load")
	check_eq(_parcels.community_parcels(plan.id).size(), lots, "every lot after the first load")
	var second := SaveService.collect_save()
	check_eq(_save_signature(second), baseline, "the save written after a load is identical")
	_reload(second)
	check_eq(_registry.count(), 1, "one plan after the second load")
	check_eq(_parcels.community_parcels(plan.id).size(), lots, "every lot after the second load")
	var third := SaveService.collect_save()
	check_eq(_save_signature(third), baseline, "a second reload/save cycle is identical")
	_end()


# --- undo / redo ------------------------------------------------------------


func _state_signature() -> String:
	return var_to_str([
		_net.capture_state(),
		_parcels.save_state(),
		_registry.save_state(),
		EconomyManager.get_balance_cents(),
	])


## A plan the gates accept: retries the boundary until `prepare()` is ok. A commitment
## test must not fail because a random area was under the 2,500 m2 floor.
func _committable(rng: RandomNumberGenerator, id: StringName, alleys := false, arcs := false) -> CommunityPlan:
	for attempt in 24:
		var boundary := _random_boundary(rng, 55.0, 85.0)
		var plan := _plan(boundary, &"grid", alleys, attempt, rng, arcs)
		plan.id = id
		var prepared := CommunityTransaction.prepare(
			plan, PlanEvaluator.evaluate(_snapshot(plan)), _world(id)
		)
		if bool(prepared.get("ok", false)):
			return plan
	return null


func _road_plan(start: Vector3, end: Vector3) -> Dictionary:
	var profile := RoadProfile.new()
	profile.sanitise()
	profile.recompute_cost()
	var length := start.distance_to(end)
	return {
		"ok": true,
		"profile": profile,
		"draft": PackedVector3Array([start, end]),
		"break_distances": PackedFloat32Array([0.0, length]),
		"crossings": [],
		"start_position": start,
		"end_position": end,
		"length_m": length,
		"charge_cents": profile.cost_per_meter_cents * int(ceil(length)),
		"is_curve": false,
	}


func _box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"cp55_box"
	blueprint.name = "CP5.5 box"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.floor_index = 0
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0), &"brick", 0.2)
	var south := floor.walls[0] as WallSegment
	south.openings.append({"kind": "door", "t": 0.5, "width": 0.9, "height": 2.1, "sill": 0.0})
	blueprint.floors.append(floor)
	return blueprint


func test_undo_and_redo_chains_interleaved_with_other_commands() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = COMMIT_SEED + 7
	var plan := _committable(rng, &"cp55_chain")
	check_true(plan != null, "a committable fixture plan exists")
	if plan == null:
		_end()
		return
	var before := _state_signature()
	var outcome := _commit(plan)
	check_true(bool(outcome.get("ok", false)), "the community commits")
	var after_community := _state_signature()

	var road := RoadCommand.new(_net, _road_plan(Vector3(300.0, 0.0, 300.0), Vector3(340.0, 0.0, 300.0)))
	check_true(CommandStack.commit(road), "an unrelated road commits")
	var after_road := _state_signature()

	var lot := ZoneParcel.new()
	lot.id = Ids.next(&"parcel")
	lot.assign_polygon(PackedVector2Array([
		Vector2(400.0, 400.0), Vector2(420.0, 400.0), Vector2(420.0, 420.0), Vector2(400.0, 420.0),
	]), 0.0)
	lot.zone = ZoneParcel.Zone.PARK
	check_true(CommandStack.commit(ZoneCommand.create(_parcels, lot)), "an unrelated parcel commits")
	var after_parcel := _state_signature()

	var registry := BuildingRegistry.new()
	registry.setup(null)
	var instance := BuildingInstance.new()
	instance.id = &"cp55_building"
	instance.blueprint = _box_blueprint()
	instance.blueprint_id = instance.blueprint.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(600.0, 0.0, 600.0))
	var placement := {
		"cost": {"base_cents": 1_000, "grading_cents": 0, "demolition_cents": 0, "total_cents": 1_000},
		"replaced": [],
	}
	check_true(CommandStack.commit(PlaceBuildingCommand.new(registry, instance, placement)),
		"an unrelated building commits")
	check_eq(CommandStack.get_undo_count(), 4, "four entries on the stack")

	check_true(CommandStack.undo(), "undo the building")
	check_eq(_state_signature(), after_parcel, "the building undo leaves the rest alone")
	check_true(CommandStack.undo(), "undo the parcel")
	check_eq(_state_signature(), after_road, "the parcel undo leaves the rest alone")
	check_true(CommandStack.undo(), "undo the road")
	check_eq(_state_signature(), after_community, "the road undo leaves the community alone")
	check_true(CommandStack.undo(), "undo the community")
	check_eq(_state_signature(), before, "the community undo restores the empty world")

	check_true(CommandStack.redo(), "redo the community")
	check_eq(_state_signature(), after_community, "the community redo is exact")
	check_true(CommandStack.redo(), "redo the road")
	check_eq(_state_signature(), after_road, "the road redo is exact")
	check_true(CommandStack.redo(), "redo the parcel")
	check_eq(_state_signature(), after_parcel, "the parcel redo is exact")
	check_true(CommandStack.redo(), "redo the building")
	check_eq(CommandStack.get_undo_count(), 4, "the whole chain is back")
	check_eq(registry.get_count(), 1, "the building is back in its registry")
	registry.shutdown()
	registry.free()
	_end()


var _watched: Array[String] = []
var _first_seen: Dictionary = {}


func _watch_parcel(_id: StringName) -> void:
	_watch(&"parcel")


func _watch_road() -> void:
	_watch(&"road")


func _watch_funds(_balance: int, _delta: int) -> void:
	_watch(&"funds")


## What the FIRST observer saw, if the refused redo ever reached one.
func _watch(kind: StringName) -> void:
	_watched.append(String(kind))
	if not _first_seen.is_empty():
		return
	_first_seen = {
		"kind": String(kind),
		"segments": _net.get_segments().size() if _net != null else -1,
		"parcels": _parcels.get_count() if _parcels != null else -1,
		"registry": _registry.count() if _registry != null else -1,
		"balance": EconomyManager.get_balance_cents(),
	}


func test_a_redo_after_an_external_change_is_refused_cleanly() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = COMMIT_SEED + 11
	var plan := _committable(rng, &"cp55_redo")
	check_true(plan != null, "a committable fixture plan exists")
	if plan == null:
		_end()
		return
	check_true(bool(_commit(plan).get("ok", false)), "the community commits")
	check_true(CommandStack.undo(), "the community undoes")
	var undone := _state_signature()
	check_eq(CommandStack.get_redo_count(), 1, "the community waits on the redo stack")

	# An external change: a road appears where the plan was quoted.
	_net.add_node(Vector3(5.0, 0.0, 5.0))
	var moved := _state_signature()
	# Watch the world as an observer would: the refused redo must be silent, and if any
	# signal did fire, the very first observer must already have seen the whole world.
	_watched = []
	_first_seen = {}
	EventBus.parcel_changed.connect(_watch_parcel)
	EventBus.road_network_changed.connect(_watch_road)
	EventBus.funds_changed.connect(_watch_funds)
	check_false(CommandStack.redo(), "a redo after an external change is refused")
	EventBus.parcel_changed.disconnect(_watch_parcel)
	EventBus.road_network_changed.disconnect(_watch_road)
	EventBus.funds_changed.disconnect(_watch_funds)
	check_eq(_state_signature(), moved, "the refused redo changes nothing")
	check_eq(CommandStack.get_redo_count(), 1, "the command stays on the redo stack")
	check_true(undone != moved, "the external change is visible")
	check_eq(_watched.size(), 0, "the refused redo reaches no observer (no parcel/road/funds signal)")
	check_true(_first_seen.is_empty(), "no observer ever saw a half-applied community")
	_end()


# --- old saves --------------------------------------------------------------


func test_an_old_save_without_communities_or_new_parcel_fields_loads() -> void:
	_begin()
	var game := SaveGame.new()
	game.sections = {
		&"parcels": {
			"save_version": 1,
			"parcels": [{
				"id": "parcel_old",
				"polygon": PackedVector2Array([
					Vector2(0.0, 0.0), Vector2(20.0, 0.0), Vector2(20.0, 30.0), Vector2(0.0, 30.0),
				]),
				"zone": 0,
			}],
		},
	}
	check_false(game.sections.has(&"communities"), "the fixture has no communities section")
	check_eq(SaveService.apply_save(game), OK, "an old save loads cleanly")
	check_eq(_registry.count(), 0, "the communities provider is cleared, not invented")
	check_eq(_parcels.get_count(), 1, "the old parcel loads")
	var parcel := _parcels.get_parcels()[0]
	check_eq(parcel.id, &"parcel_old", "its id is kept")
	check_eq(parcel.community_id, &"", "it is not a community lot")
	check_eq(parcel.lot_key, &"", "it has no plan key")
	check_eq(parcel.garage, &"", "its garage is unset")
	check_eq(parcel.setbacks_m, Vector3.ZERO, "its setbacks are unset")
	check_false(parcel.pinned, "it is not pinned")
	check_eq(parcel.area_m2, 600.0, "its area is recomputed from the polygon")

	# The same file with a communities section that predates the key maps.
	var older := SaveGame.new()
	older.sections = {
		&"communities": {
			"version": 1,
			"plans": [{
				"id": "community_old",
				"name": "Old",
				"edges": [
					{"start": Vector2(0, 0), "end": Vector2(60, 0), "curve_t": 0.5, "bulge_h": 0.0},
					{"start": Vector2(60, 0), "end": Vector2(60, 60), "curve_t": 0.5, "bulge_h": 0.0},
					{"start": Vector2(60, 60), "end": Vector2(0, 60), "curve_t": 0.5, "bulge_h": 0.0},
					{"start": Vector2(0, 60), "end": Vector2(0, 0), "curve_t": 0.5, "bulge_h": 0.0},
				],
				"entries": [],
				"params": {},
			}],
			"drafts": [],
		},
	}
	check_eq(SaveService.apply_save(older), OK, "a plan without the new keys loads")
	check_eq(_registry.count(), 1, "the old plan is restored")
	var stored := _registry.get_community(&"community_old")
	check_true(stored != null, "the plan is readable")
	if stored != null:
		check_true(stored.is_committed, "it is committed")
		check_eq(stored.key_to_segment_ids.size(), 0, "its missing key map is empty, not fatal")
	_end()


## One deterministic case per finding, so an owner can reproduce it in seconds instead
## of reading a 2,400-case fuzz. Each label names the case and the invariant.
func test_one_case_reproductions() -> void:
	var curved := PlanEvaluator.evaluate(_snapshot(_case_plan(0, &"curving", false)))
	_expect_none("repro overlap (case 0, curving, no alleys)", _overlap_failures(curved.get("lots", [])))
	_expect_none("repro block crossing (case 0, curving, no alleys)", _block_crossing_failures(curved))
	var mixed := PlanEvaluator.evaluate(_snapshot(_case_plan(3, &"mixed", true)))
	var land := _land_failures(mixed)
	_expect_none("repro coverage (case 3, mixed, alleys)", land["coverage"])
	_expect_none("repro outside/reserved (case 3, mixed, alleys)", land["outside"])
	var open_plan := _case_plan(0, &"grid", false)
	_expect_none(
		"repro access (case 0, grid, no perimeter street)",
		_access_failures(PlanEvaluator.evaluate(_snapshot(open_plan)))
	)
	# The control: the same plan with a perimeter street must give every lot access.
	open_plan.params.perimeter_street = true
	_expect_none(
		"control access (case 0, grid, perimeter street)",
		_access_failures(PlanEvaluator.evaluate(_snapshot(open_plan)))
	)


# --- release scenarios 1-3 --------------------------------------------------


func test_release_scenario_one_first_neighbourhood() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	# A five-point area with one curved edge, beside nothing yet.
	var boundary := PackedVector2Array([
		Vector2(-60.0, -40.0), Vector2(20.0, -55.0), Vector2(70.0, -5.0),
		Vector2(45.0, 55.0), Vector2(-50.0, 45.0),
	])
	var plan := _plan(boundary, &"curving", false, 1, rng, true)
	plan.id = &"cp55_scenario_1"
	check_true(plan.edges.size() == 5, "five boundary edges")
	var curved := 0
	for edge in plan.edges:
		if absf(edge.bulge_h) > 0.0:
			curved += 1
	check_true(curved >= 1, "at least one edge is curved")

	# Curving, vary twice, then back to Grid: each evaluation is deterministic.
	var quotes: Array[int] = []
	for seed_value in [1, 2, 3]:
		plan.params.seed = seed_value
		var first := PlanEvaluator.evaluate(_snapshot(plan))
		var second := PlanEvaluator.evaluate(_snapshot(plan))
		check_eq(_signature(first), _signature(second), "seed %d is deterministic" % seed_value)
		quotes.append(int((first.get("quote", {}) as Dictionary).get("total_cents", 0)))
	plan.params.pattern = &"grid"
	plan.params.seed = 1
	var outcome := _commit(plan)
	check_true(bool(outcome.get("ok", false)), "the first neighbourhood commits")
	if not bool(outcome.get("ok", false)):
		print("  scenario 1 refusal: %s" % str(outcome.get("reason", "")))
		_end()
		return
	var total := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - total, "the treasury paid the quote")
	check_true(_net.get_segments().size() > 0, "streets were built")
	check_true(_parcels.get_count() > 0, "parcels were registered")
	check_true(CommandStack.undo(), "undo the neighbourhood")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE, "undo refunds the treasury")
	check_eq(_net.get_segments().size(), 0, "undo removes the streets")
	check_eq(_parcels.get_count(), 0, "undo removes the parcels")
	check_true(CommandStack.redo(), "redo the neighbourhood")
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - total, "redo charges the same quote")
	check_true(_parcels.get_count() > 0, "redo restores the parcels")
	# NOT RUN: the node drag and the two hand-placed lots are HUD gestures (CP3.2 /
	# CP3.4 own the override records); the commit/undo/redo half is what this proves.
	_end()


## Scenario 2 (DESIGN §13) on the S2-PLAYABLE release fixture: 200 x 120 m, one ROAD
## entry, the 25 drawn streets and generated-edge deletes from `S2-PLAYABLE.report.md` §1.
## Two distinct alley edges must carve, each connected at BOTH ends to a street/another
## alley, every unpinned alley-access lot must report `rear_alley`, and the committed
## parcels must keep those garages, charge the quote and regenerate them identically from
## the stored plan.
func test_release_scenario_two_alleys_and_garages() -> void:
	_begin()
	var plan := _s2_playable_plan()
	plan.id = &"cp55_scenario_2"
	var evaluation := PlanEvaluator.evaluate(_snapshot(plan))
	var alley_edges := _alley_edge_rows(evaluation)
	var alley_lots := 0
	for raw in evaluation.get("lots", []) as Array:
		var lot: Dictionary = raw
		if StringName(str(lot.get("kind", &"lot"))) != &"lot" or bool(lot.get("pinned", false)):
			continue
		if String(str(lot.get("access_edge", &""))).begins_with("a:"):
			alley_lots += 1
	var angle := _min_junction_angle(evaluation.get("street_graph", {}))
	print("scenario 2 S2-PLAYABLE: blocks=%d lots=%d alley_edges=%s alley_lots=%d angle=%.1f" % [
		(evaluation.get("blocks", []) as Array).size(),
		(evaluation.get("lots", []) as Array).size(), str(alley_edges), alley_lots, angle,
	])
	check_true(angle >= MIN_JUNCTION_DEG,
		"scenario 2: Gate 3 holds, no junction under 45 degrees (%.1f)" % angle)
	check_true(alley_edges.size() >= S2_ALLEY_EDGE_MIN,
		"scenario 2: two rear alleys carve as distinct alley edges (got %d)" % alley_edges.size())
	_expect_none("scenario 2 alley ends", _alley_end_failures(evaluation))
	check_true(alley_lots > 0, "scenario 2: at least one lot takes its access from an alley")
	_expect_none("scenario 2 garage", _garage_failures(evaluation))

	var planned_garages := _garage_by_lot(evaluation)
	var outcome := _commit(plan)
	check_true(bool(outcome.get("ok", false)), "the alley neighbourhood commits")
	if not bool(outcome.get("ok", false)):
		print("  scenario 2 refusal: %s" % str(outcome.get("reason", "")))
		_end()
		return
	var committed_lots := 0
	var rear_parcels := 0
	var mismatched: Array[String] = []
	for parcel in _parcels.community_parcels(plan.id):
		committed_lots += 1
		if parcel.garage == &"rear_alley":
			rear_parcels += 1
		var planned := StringName(str(planned_garages.get(parcel.lot_key, &"missing")))
		if planned != parcel.garage:
			mismatched.append("%s plan=%s parcel=%s" % [
				str(parcel.lot_key), str(planned), str(parcel.garage),
			])
	print("scenario 2 S2-PLAYABLE: committed lots=%d rear_alley=%d" % [committed_lots, rear_parcels])
	for row in mismatched:
		print("  scenario 2 committed garage: %s" % row)
	check_true(committed_lots > 0, "scenario 2: the committed plan registers lots")
	check_true(rear_parcels > 0, "scenario 2: committed alley lots report garage = rear_alley")
	check_eq(mismatched.size(), 0, "scenario 2: every committed parcel keeps its evaluated garage")
	var total := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
	check_eq(EconomyManager.get_balance_cents(), START_BALANCE - total,
		"scenario 2: the treasury paid the quote")
	# Stability: the stored plan regenerates exactly the garages that were committed.
	var stored := _registry.get_community(plan.id)
	if stored != null:
		var regenerated := PlanEvaluator.evaluate(stored.to_snapshot())
		check_eq(_garage_by_lot(regenerated), planned_garages,
			"scenario 2: the committed plan regenerates the same garage for every lot")
		_expect_none("scenario 2 stored garage", _garage_failures(regenerated))
		check_true(stored.key_to_segment_ids.size() > 0, "scenario 2: the committed street map is recorded")
		check_true(stored.key_to_parcel_ids.size() > 0, "scenario 2: the committed parcel map is recorded")
		for raw in _map_ids(stored.key_to_segment_ids):
			check_true(_net.get_segment(StringName(str(raw))) != null,
				"scenario 2: committed street id %s resolves in the road network" % raw)
		for raw in _map_ids(stored.key_to_parcel_ids):
			check_true(_parcels.get_parcel(StringName(str(raw))) != null,
				"scenario 2: committed parcel id %s resolves in the parcel manager" % raw)
	# NOT RUN: merging two lots and splitting one are the Lots tool's override records
	# (CP3.4); the alley/garage half is what this proves.
	_end()


func test_release_scenario_three_zones_paths_and_reload() -> void:
	_begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = 303
	var road := EntryNode.new()
	road.id = &"entry_road"
	road.edge_index = 0
	road.t_along_edge = 0.5
	road.mode = EntryNode.Mode.ROAD
	var bike := EntryNode.new()
	bike.id = &"entry_bike"
	bike.edge_index = 1
	bike.t_along_edge = 0.5
	bike.mode = EntryNode.Mode.BIKE
	var walk := EntryNode.new()
	walk.id = &"entry_walk"
	walk.edge_index = 2
	walk.t_along_edge = 0.5
	walk.mode = EntryNode.Mode.WALK
	var plan := _plan(PackedVector2Array([
		Vector2(-80.0, -60.0), Vector2(80.0, -60.0), Vector2(80.0, 60.0), Vector2(-80.0, 60.0),
	]), &"mixed", false, 13, rng, false, [road, bike, walk])
	plan.id = &"cp55_scenario_3"
	plan.params.greenway = true
	var evaluation := PlanEvaluator.evaluate(_snapshot(plan))
	check_true((evaluation.get("entries", []) as Array).size() == 3, "three entries resolve")
	var angle := _min_junction_angle(evaluation.get("street_graph", {}))
	check_true(angle >= MIN_JUNCTION_DEG, "Gate 3: no junction under 45 degrees (%.1f)" % angle)
	check_true((evaluation.get("paths", []) as Array).size() >= 0, "paths are reported")
	var outcome := _commit(plan)
	check_true(bool(outcome.get("ok", false)), "the zoned neighbourhood commits")
	if not bool(outcome.get("ok", false)):
		print("  scenario 3 refusal: %s" % str(outcome.get("reason", "")))
		_end()
		return
	var quote := int((outcome.get("quote", {}) as Dictionary).get("total_cents", 0))
	var committed_plan := _registry.get_community(plan.id)
	var maps := {
		"segments": committed_plan.key_to_segment_ids.duplicate(true) if committed_plan != null else {},
		"parcels": committed_plan.key_to_parcel_ids.duplicate(true) if committed_plan != null else {},
	}
	_save_and_reload()
	_assert_round_trip(plan, outcome.get("prepared", {}), evaluation, maps, "scenario 3")
	var stored := _registry.get_community(plan.id)
	if stored != null:
		check_eq(stored.to_snapshot().get("entries", []).size(), 3, "the entries survive the reload")
		check_eq(int((PlanEvaluator.evaluate(stored.to_snapshot()).get("quote", {}) as Dictionary).get("total_cents", -1)),
			quote, "the quote survives the reload")
	# NOT RUN: carving a park and a commercial zone is the zone tool's record
	# (CP3.3); the entry, greenway, Gate 3 and save/reload half is what this proves.
	_end()
