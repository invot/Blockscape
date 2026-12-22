extends "res://tests/TestCase.gd"
## The planner overlay's fills and lines follow uneven ground (`TerrainDrape`): a lot over a
## bump stays whole and above the rendered terrain instead of tunnelling under it in patches.

const STEP := 1.5625
const ORIGIN := Vector2(-200.0, -200.0)
const LIFT := 0.08


func _bump(x: float, z: float) -> float:
	return 3.0 * exp(-(x * x + z * z) / 40.0) + 0.6 * sin(x * 0.7) * cos(z * 0.5) + LIFT


func _flat(_x: float, _z: float) -> float:
	return 2.0 + LIFT


func _slope(x: float, z: float) -> float:
	return 0.25 * x - 0.1 * z + LIFT


## How far below the ground a draped piece may sit and still draw: `PlanOverlay` pulls these
## layers `DEPTH_PULL_M` toward the camera, which covers a vertical dip of pull * sin(view
## elevation); 30 degrees is the planner camera's shallowest pitch.
func _covered_dip() -> float:
	return PlanOverlay.DEPTH_PULL_M * 0.5


func _square(half: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half),
	])


func _lot_result(polygon: PackedVector2Array) -> Dictionary:
	return {"lots": [{"key": &"lot_a", "kind": &"lot", "zone": 0, "polygon": polygon}]}


func _triangles(surfaces: Array) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for raw in surfaces:
		var surface: Dictionary = raw
		if int(surface.get("primitive", -1)) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var vertices: PackedVector3Array = surface["vertices"]
		var indices: PackedInt32Array = surface["indices"]
		for index in range(0, indices.size() - 2, 3):
			out.append(PackedVector3Array([vertices[indices[index]], vertices[indices[index + 1]], vertices[indices[index + 2]]]))
	return out


## Lowest clearance of the fill above the (unlifted) ground mesh, sampled across each triangle.
func _min_clearance(triangles: Array[PackedVector3Array], ground: TerrainDrape) -> float:
	var worst := INF
	for tri in triangles:
		for wa in 5:
			for wb in 5 - wa:
				var u := (float(wa) + 0.25) / 5.0
				var v := (float(wb) + 0.25) / 5.0
				var w := 1.0 - u - v
				if w < 0.0:
					continue
				var p := tri[0] * u + tri[1] * v + tri[2] * w
				worst = minf(worst, p.y - (ground.height_at(p.x, p.z) - LIFT))
	return worst


func _area(triangles: Array[PackedVector3Array]) -> float:
	var total := 0.0
	for tri in triangles:
		var a := Vector2(tri[0].x, tri[0].z)
		var b := Vector2(tri[1].x, tri[1].z)
		var c := Vector2(tri[2].x, tri[2].z)
		total += absf((b - a).cross(c - a)) * 0.5
	return total


func test_a_lot_over_a_bump_stays_whole_and_above_the_ground() -> void:
	var drape := TerrainDrape.new(Callable(self, "_bump"), STEP, ORIGIN)
	var polygon := _square(15.0)
	var layers := OverlayLayers.build(_lot_result(polygon), {}, drape.callable())
	var triangles := _triangles(layers[&"lots"])
	check_true(triangles.size() > 2, "the bump splits the plate (%d triangles)" % triangles.size())
	check_almost(_area(triangles), 900.0, 0.5, "the draped plate still covers the whole lot")
	var clearance := _min_clearance(triangles, drape)
	check_true(clearance >= -_covered_dip(),
		"the plate never dips further under the ground than the depth pull covers (min %.3f m)" % clearance)
	# Every upward-facing: back-face culling must not drop draped pieces.
	var down := 0
	for tri in triangles:
		if not Geom2D.faces_up(tri[0], tri[1], tri[2]):
			down += 1
	check_eq(down, 0, "every draped triangle faces up")


func test_the_old_corner_lift_tunnels_under_the_same_bump() -> void:
	var drape := TerrainDrape.new(Callable(self, "_bump"), STEP, ORIGIN)
	var plain := OverlayLayers.build(_lot_result(_square(15.0)), {}, Callable(self, "_bump"))
	var clearance := _min_clearance(_triangles(plain[&"lots"]), drape)
	check_true(clearance < -1.0, "corner-lifted flat triangles pass under the bump (%.2f m)" % clearance)


func test_flat_and_evenly_sloping_ground_keep_the_plain_triangle_count() -> void:
	var polygon := _square(15.0)
	var plain := _triangles(OverlayLayers.build(_lot_result(polygon), {}, Callable(self, "_flat"))[&"lots"])
	var flat := TerrainDrape.new(Callable(self, "_flat"), STEP, ORIGIN)
	var on_flat := _triangles(OverlayLayers.build(_lot_result(polygon), {}, flat.callable())[&"lots"])
	check_eq(on_flat.size(), plain.size(), "a flat site adds no triangles")
	var slope := TerrainDrape.new(Callable(self, "_slope"), STEP, ORIGIN)
	var on_slope := _triangles(OverlayLayers.build(_lot_result(polygon), {}, slope.callable())[&"lots"])
	check_eq(on_slope.size(), plain.size(), "an even slope adds no triangles")


func test_lot_outlines_follow_the_bump() -> void:
	var drape := TerrainDrape.new(Callable(self, "_bump"), STEP, ORIGIN)
	var layers := OverlayLayers.build(_lot_result(_square(15.0)), {}, drape.callable())
	var worst := INF
	var pieces := 0
	for raw in layers[&"lines"]:
		var surface: Dictionary = raw
		var vertices: PackedVector3Array = surface["vertices"]
		for index in range(0, vertices.size() - 1, 2):
			pieces += 1
			var a := vertices[index]
			var b := vertices[index + 1]
			for s in 9:
				var p := a.lerp(b, float(s) / 8.0)
				worst = minf(worst, p.y - (drape.height_at(p.x, p.z) - LIFT))
	check_true(pieces > 4, "outline edges are split over the bump (%d pieces)" % pieces)
	check_true(worst >= -_covered_dip(),
		"outlines never dip further than the depth pull covers (min %.3f m)" % worst)


func test_height_is_the_terrain_mesh_plane_split_on_its_diagonal() -> void:
	var drape := TerrainDrape.new(Callable(self, "_bump"), STEP, ORIGIN)
	# Quad (i, j) has corners a=(i,j), b=(i,j+1), c=(i+1,j+1), d=(i+1,j), split on a-c.
	var i := 130
	var j := 127
	var a := ORIGIN + Vector2(i, j) * STEP
	var ha := _bump(a.x, a.y)
	var hb := _bump(a.x, a.y + STEP)
	var hc := _bump(a.x + STEP, a.y + STEP)
	var hd := _bump(a.x + STEP, a.y)
	var below_diag := a + Vector2(0.7, 0.2) * STEP
	check_almost(drape.height_at(below_diag.x, below_diag.y), ha + 0.7 * (hd - ha) + 0.2 * (hc - hd), 0.0001,
		"x-side triangle a,d,c")
	var above_diag := a + Vector2(0.2, 0.7) * STEP
	check_almost(drape.height_at(above_diag.x, above_diag.y), ha + 0.7 * (hb - ha) + 0.2 * (hc - hb), 0.0001,
		"z-side triangle a,b,c")
	check_almost(drape.height_at(a.x, a.y), ha, 0.0001, "a lattice vertex is the sampled height")


func _grid_plan(columns: int, rows: int) -> Dictionary:
	var lots: Array = []
	for row in rows:
		for column in columns:
			var origin := Vector2(-150.0 + float(column) * 15.0, -150.0 + float(row) * 30.0)
			lots.append({
				"key": StringName("lot_%d_%d" % [column, row]), "kind": &"lot", "zone": 0,
				"polygon": PackedVector2Array([
					origin, origin + Vector2(14.0, 0.0), origin + Vector2(14.0, 28.0), origin + Vector2(0.0, 28.0),
				]),
			})
	return {"boundary": _square(160.0), "lots": lots}


var _noise: FastNoiseLite = null


## The `hills` preset's recipe (TerrainPresetGenerator): 9 m of 6-octave fBm.
func _hills(x: float, z: float) -> float:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = 7
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		_noise.fractal_octaves = 6
		_noise.fractal_lacunarity = 2.0
		_noise.fractal_gain = 0.5
		_noise.frequency = 0.012
	return 9.0 * _noise.get_noise_2d(x, z) + LIFT


func test_a_large_plan_on_hills_rebuilds_in_budget() -> void:
	var plan := _grid_plan(20, 10)
	var started := Time.get_ticks_usec()
	OverlayLayers.build(plan, {}, Callable(self, "_hills"))
	var plain_ms := float(Time.get_ticks_usec() - started) / 1000.0
	var drape := TerrainDrape.new(Callable(self, "_hills"), STEP, ORIGIN, 257)
	started = Time.get_ticks_usec()
	var layers := OverlayLayers.build(plan, {}, drape.callable())
	var draped_ms := float(Time.get_ticks_usec() - started) / 1000.0
	var triangles := _triangles(layers[&"lots"])
	var count := triangles.size() + _triangles(layers[&"boundary"]).size()
	print("PERF drape_200_lots_hills: plain %.1f ms, draped %.1f ms, %d fill triangles, %d samples" % [
		plain_ms, draped_ms, count, drape.get_sample_count(),
	])
	# A lot edit: one polygon changes, the rest come from the drape's cache.
	var edited := plan.duplicate(true)
	var moved: PackedVector2Array = (edited["lots"][0]["polygon"] as PackedVector2Array).duplicate()
	moved[2] += Vector2(0.0, -3.0)
	edited["lots"][0]["polygon"] = moved
	drape.begin_build()
	started = Time.get_ticks_usec()
	OverlayLayers.build(edited, {}, drape.callable())
	var edit_ms := float(Time.get_ticks_usec() - started) / 1000.0
	print("PERF drape_200_lots_hills_lot_edit: %.1f ms" % edit_ms)
	if draped_ms > 600.0:
		push_warning("PERF drape_200_lots_hills: cold %.1f ms" % draped_ms)
	if edit_ms > 40.0:
		push_warning("PERF drape_200_lots_hills_lot_edit: %.1f ms" % edit_ms)
	var clearance := _min_clearance(triangles, drape)
	check_true(clearance >= -_covered_dip(), "hills lots stay within the depth pull (min %.3f m)" % clearance)
	check_almost(_area(triangles), 200.0 * 14.0 * 28.0, 1.0, "every hills lot is drawn whole")


func test_a_rebuild_after_one_lot_edit_redrapes_only_that_lot() -> void:
	var plan := _grid_plan(4, 2)
	var drape := TerrainDrape.new(Callable(self, "_hills"), STEP, ORIGIN, 257)
	drape.begin_build()
	OverlayLayers.build(plan, {}, drape.callable())
	var cold_hits := drape.get_fill_hits()
	var edited := plan.duplicate(true)
	var moved: PackedVector2Array = (edited["lots"][0]["polygon"] as PackedVector2Array).duplicate()
	moved[2] += Vector2(0.0, -3.0)
	edited["lots"][0]["polygon"] = moved
	drape.begin_build()
	var second := OverlayLayers.build(edited, {}, drape.callable())
	var fills: int = 1 + (plan["lots"] as Array).size()
	check_eq(drape.get_fill_hits() - cold_hits, fills - 1, "every unchanged fill comes from the cache")
	drape.begin_build()
	var third := OverlayLayers.build(edited, {}, drape.callable())
	check_eq(_triangles(third[&"lots"]).size(), _triangles(second[&"lots"]).size(), "a cached rebuild is identical")


func test_a_resampled_boundary_does_not_explode_into_slivers() -> void:
	# The evaluator's boundary carries a point per metre along straight sides.
	var dense := PackedVector2Array()
	for x in range(-40, 40):
		dense.append(Vector2(float(x), -30.0))
	for z in range(-30, 30):
		dense.append(Vector2(40.0, float(z)))
	for x in range(40, -40, -1):
		dense.append(Vector2(float(x), 30.0))
	for z in range(30, -30, -1):
		dense.append(Vector2(-40.0, float(z)))
	var drape := TerrainDrape.new(Callable(self, "_hills"), STEP, ORIGIN, 257)
	var rectangle := PackedVector2Array([
		Vector2(-40.0, -30.0), Vector2(40.0, -30.0), Vector2(40.0, 30.0), Vector2(-40.0, 30.0),
	])
	var sparse_count := _triangles(OverlayLayers.build({"boundary": rectangle}, {}, drape.callable())[&"boundary"]).size()
	var dense_triangles := _triangles(OverlayLayers.build({"boundary": dense}, {}, drape.callable())[&"boundary"])
	check_almost(_area(dense_triangles), 80.0 * 60.0, 0.5, "the dense boundary is drawn whole")
	check_eq(dense_triangles.size(), sparse_count, "it drapes exactly like the plain rectangle (%d pieces)" % sparse_count)
	var lattice_triangles := 4800.0 / (STEP * STEP * 0.5)
	check_lt(float(sparse_count), lattice_triangles, "fewer pieces than the terrain has triangles there")


func test_a_draped_plate_has_no_cracks_between_its_pieces() -> void:
	# A piece bisected next to an unsplit neighbour must not leave a T-junction: every edge
	# inside the plate is shared by exactly two triangles, and only the outline is used once.
	var drape := TerrainDrape.new(Callable(self, "_hills"), STEP, ORIGIN, 257)
	var polygon := PackedVector2Array([
		Vector2(-30.0, -20.0), Vector2(25.0, -24.0), Vector2(32.0, 18.0), Vector2(-5.0, 30.0), Vector2(-28.0, 12.0),
	])
	var surface: Dictionary = OverlayLayers.build(_lot_result(polygon), {}, drape.callable())[&"lots"][0]
	var vertices: PackedVector3Array = surface["vertices"]
	var indices: PackedInt32Array = surface["indices"]
	var uses: Dictionary = {}
	for index in range(0, indices.size() - 2, 3):
		for corner in 3:
			var p := indices[index + corner]
			var q := indices[index + (corner + 1) % 3]
			var key := Vector2i(mini(p, q), maxi(p, q))
			uses[key] = int(uses.get(key, 0)) + 1
	var outline := 0
	var cracks := 0
	for key in uses:
		var count: int = uses[key]
		if count == 2:
			continue
		var a := Vector2(vertices[key.x].x, vertices[key.x].z)
		var b := Vector2(vertices[key.y].x, vertices[key.y].z)
		var on_outline := false
		for side in polygon.size():
			var s0 := polygon[side]
			var s1 := polygon[(side + 1) % polygon.size()]
			if Geometry2D.get_closest_point_to_segment(a, s0, s1).distance_to(a) < 0.001 \
					and Geometry2D.get_closest_point_to_segment(b, s0, s1).distance_to(b) < 0.001:
				on_outline = true
				break
		if count == 1 and on_outline:
			outline += 1
		else:
			cracks += 1
	check_true(indices.size() / 3 > 20, "the hills split the plate (%d triangles)" % (indices.size() / 3))
	check_true(outline > 0, "the outline edges are open")
	check_eq(cracks, 0, "no interior edge is used once (a crack) or more than twice")


## Regression: two coincident (or one-float-apart) corners made `_edge_points()` recurse into
## itself on both sides, emitting 2^24 points for one edge: the planner froze and ran out of
## memory on ordinary lot outlines.
func test_coincident_corners_do_not_explode_the_mesh() -> void:
	var drape := TerrainDrape.new(Callable(self, "_flat"), STEP, ORIGIN)
	var corner := Vector2(12.0, 4.0)
	var next_float := Vector2(12.000001, 4.0)
	for twin in [corner, next_float]:
		var polygon := PackedVector2Array([corner, twin, Vector2(2.0, 14.0)])
		var draped: Array = drape.drape_fill(polygon, PackedInt32Array([0, 1, 2]))
		var indices: PackedInt32Array = draped[1]
		check_true(indices.size() <= 24, "a sliver stays a handful of triangles (%d indices)" % indices.size())


## Regression (BM0.5): the second-entrance crash. Two entrances on this ordinary area cut a lot
## whose draped outline has two corners one float apart; before the `_edge_points()` guard this
## one preview froze the game for a minute and took over a gigabyte.
func test_a_second_entrance_does_not_explode_the_overlay() -> void:
	var corners: Array[Vector2] = [Vector2(0, 0), Vector2(140, -5), Vector2(135, 130), Vector2(0, 130)]
	var plan := CommunityPlan.new()
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	var snapshot := plan.to_snapshot()
	snapshot["params"]["pattern"] = "curving"
	snapshot["entries"] = [
		{"id": "entry_1", "edge_index": 1, "t_along_edge": 0.3, "mode": 0},
		{"id": "entry_2", "edge_index": 0, "t_along_edge": 0.8, "mode": 0},
	]
	var result := PlanEvaluator.evaluate(snapshot)
	check_true((result["lots"] as Array).size() > 10, "the two entrances give a layout")
	var drape := TerrainDrape.new(
		func(x: float, z: float) -> float: return 3.0 * sin(x * 0.05) * cos(z * 0.06), STEP, ORIGIN
	)
	var layers := OverlayLayers.build(result, {}, drape.callable(), &"")
	var indices := 0
	for id: StringName in layers:
		for surface: Dictionary in layers[id]:
			indices += (surface.get("indices", PackedInt32Array()) as PackedInt32Array).size()
	check_true(indices > 0 and indices < 1_000_000, "the overlay stays small (%d indices)" % indices)
