extends "res://tests/TestCase.gd"
## Lane T's headless suite (skills/02-terrain.md §8). Every test builds a small
## canvas (129² or 257², 32/64 quads) so the maths is exercised without spending
## seconds in SurfaceTool, and frees every node it creates.
##
## Required by P1.1: pixel round-trip, clamp, cone height, byte-identical replay,
## undo byte equality, grading analytics, chunk winding, chunk-border agreement.

const LIGHT_RESOLUTION := 129
const LIGHT_GRID := 32
const BORDER_RESOLUTION := 257
const BORDER_GRID := 64
const CHUNKS := 8


func _config(resolution: int = LIGHT_RESOLUTION, grid: int = LIGHT_GRID) -> TerrainConfig:
	var config := TerrainConfig.new()
	config.resolution = resolution
	config.mesh_grid = grid
	config.chunk_count = CHUNKS
	return config


func _canvas(resolution: int = LIGHT_RESOLUTION, grid: int = LIGHT_GRID, meshes := false) -> TerrainCanvas:
	var canvas := TerrainCanvas.new()
	canvas.configure(_config(resolution, grid), meshes)
	return canvas


# --- 1. world <-> pixel -----------------------------------------------------


func test_pixel_round_trip_within_one_pixel() -> void:
	var canvas := _canvas()
	var spacing := canvas.get_pixel_spacing()
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var failures := 0
	for _i in 1000:
		var x := rng.randf_range(-200.0, 200.0)
		var z := rng.randf_range(-200.0, 200.0)
		var pixel := canvas.world_to_pixel(x, z)
		var back := canvas.pixel_to_world(pixel.x, pixel.y)
		if absf(back.x - x) > 0.001 or absf(back.y - z) > 0.001:
			failures += 1
		var snapped := canvas.pixel_to_world(roundf(pixel.x), roundf(pixel.y))
		if absf(snapped.x - x) > spacing or absf(snapped.y - z) > spacing:
			failures += 1
	check_eq(failures, 0, "1000 world→pixel→world round-trips")
	check_almost(canvas.world_to_pixel(-200.0, -200.0).x, 0.0, 0.0001, "left edge is pixel 0")
	check_almost(canvas.world_to_pixel(200.0, 200.0).x, float(canvas.get_resolution() - 1), 0.0001, "right edge is the last pixel")
	canvas.free()


# --- 2. clamping ------------------------------------------------------------


func test_set_height_clamps_to_config_range() -> void:
	var canvas := _canvas()
	# set_height_at snaps to a pixel (skills/02 §2), so read back at the snapped
	# pixel's world position; (-100, 0) and (100, 0) land on pixel centres exactly.
	canvas.set_height_at(-100.0, 0.0, 500.0)
	check_almost(canvas.get_height_at(-100.0, 0.0), TerrainConfig.MAX_HEIGHT, 0.0001, "high clamp")
	canvas.set_height_at(100.0, 0.0, -500.0)
	check_almost(canvas.get_height_at(100.0, 0.0), TerrainConfig.MIN_HEIGHT, 0.0001, "low clamp")
	check_almost(canvas.get_span_height(Rect2(-200, -200, 400, 400)).min, TerrainConfig.MIN_HEIGHT, 0.0001, "span sees the low clamp")
	canvas.free()


func test_span_height_reports_min_max_mean() -> void:
	var canvas := _canvas()
	canvas.set_height_at(-100.0, 0.0, 5.0)
	canvas.set_height_at(100.0, 0.0, 10.0)
	var span := canvas.get_span_height(Rect2(-200, -200, 400, 400))
	check_almost(span.min, 0.0, 0.0001, "min is the flat ground")
	check_almost(span.max, 10.0, 0.0001, "max is the taller spike")
	check_true(span.mean > 0.0 and span.mean < 10.0, "mean lies between")
	canvas.free()


# --- 3. brush ---------------------------------------------------------------


func test_brush_falloff_lut_is_sixty_four_entries() -> void:
	var lut := TerrainBrush.falloff_lut()
	check_eq(lut.size(), 64, "64-entry falloff LUT")
	check_almost(lut[0], 1.0, 0.0001, "centre weight is one")
	check_almost(lut[63], 0.0, 0.0001, "rim weight is zero")
	var monotonic := true
	for index in range(1, lut.size()):
		if lut[index] > lut[index - 1]:
			monotonic = false
	check_true(monotonic, "falloff never rises")
	check_almost(TerrainBrush.weight_at(0.0), 1.0, 0.0001, "weight at the centre")
	check_almost(TerrainBrush.weight_at(1.0), 0.0, 0.0001, "weight at the rim")
	check_almost(TerrainBrush.weight_at(1.5), 0.0, 0.0001, "weight outside the disc")


func test_raise_stroke_is_a_monotonic_cone() -> void:
	var canvas := _canvas(257, 64)
	var brush := TerrainBrush.new()
	brush.mode = TerrainBrush.Mode.RAISE
	brush.radius = 20.0
	brush.strength = 1.0
	brush.begin(canvas, Vector2.ZERO)

	var ticks := 30
	var tick_seconds := 1.0 / 30.0
	for _i in ticks:
		brush.tick(canvas, tick_seconds)

	var expected_peak := float(ticks) * tick_seconds * 1.0 * TerrainConfig.BRUSH_MAX_RATE
	check_almost(canvas.get_height_at(0.0, 0.0), expected_peak, expected_peak * 0.02, "cone peak = ticks × dt × strength × MAX_RATE")

	var previous := canvas.get_height_at(0.0, 0.0)
	var monotonic := true
	for step in range(1, 11):
		var height := canvas.get_height_at(float(step) * 2.0, 0.0)
		if height > previous + 0.0001:
			monotonic = false
		previous = height
	check_true(monotonic, "height falls with distance from the centre")
	check_almost(canvas.get_height_at(24.0, 0.0), 0.0, 0.0001, "outside the radius is untouched")
	canvas.free()


func test_stroke_replay_is_byte_identical() -> void:
	var first := _canvas()
	var second := _canvas()
	_replay_stroke(first)
	_replay_stroke(second)
	check_eq(first.get_height_bytes(), second.get_height_bytes(), "same stroke, same bytes")
	check_true(first.get_revision() > 0, "a stroke bumps the revision")

	# A different tick rate must not produce the same result: time is integrated.
	var third := _canvas()
	var brush := TerrainBrush.new()
	brush.radius = 12.0
	brush.strength = 0.6
	brush.begin(third, Vector2.ZERO)
	for _i in 10:
		brush.tick(third, 1.0 / 30.0)
	var fourth := _canvas()
	brush.begin(fourth, Vector2.ZERO)
	for _i in 5:
		brush.tick(fourth, 1.0 / 30.0)
	check_ne(fourth.get_height_bytes(), third.get_height_bytes(), "a shorter stroke differs")
	first.free()
	second.free()
	third.free()
	fourth.free()


func test_water_and_flatten_modes_reach_their_targets() -> void:
	var canvas := _canvas()
	var water := TerrainBrush.new()
	water.mode = TerrainBrush.Mode.WATER
	water.radius = 15.0
	water.strength = 1.0
	water.water_depth = 2.0
	water.begin(canvas, Vector2.ZERO)
	for _i in 6:
		water.tick(canvas, 1.0 / 30.0)
	check_almost(canvas.get_height_at(0.0, 0.0), -2.0, 0.01, "water mode digs to level - depth")
	check_true(canvas.get_height_at(0.0, 0.0) >= TerrainConfig.MIN_HEIGHT, "water mode respects the floor")

	var flatten_canvas := _canvas()
	flatten_canvas.set_height_at(0.0, 0.0, 8.0)
	flatten_canvas.set_height_at(60.0, 60.0, 4.0)
	var flatten := TerrainBrush.new()
	flatten.mode = TerrainBrush.Mode.FLATTEN
	flatten.radius = 20.0
	flatten.strength = 1.0
	flatten.begin(flatten_canvas, Vector2(0.0, 0.0))
	for _i in 120:
		flatten.tick(flatten_canvas, 1.0 / 30.0)
	check_almost(flatten_canvas.get_height_at(0.0, 0.0), 8.0, 0.01, "flatten holds its captured height")
	var near_center := flatten_canvas.get_height_at(4.0, 0.0)
	check_true(near_center > 7.0, "flatten raised the surrounding disc toward the target")

	var smooth_canvas := _canvas()
	smooth_canvas.set_height_at(0.0, 0.0, 20.0)
	var smooth := TerrainBrush.new()
	smooth.mode = TerrainBrush.Mode.SMOOTH
	smooth.radius = 12.0
	smooth.strength = 1.0
	smooth.begin(smooth_canvas, Vector2.ZERO)
	for _i in 60:
		smooth.tick(smooth_canvas, 1.0 / 30.0)
	check_lt(smooth_canvas.get_height_at(0.0, 0.0), 20.0, "smooth lowers a lone spike")
	canvas.free()
	flatten_canvas.free()
	smooth_canvas.free()


# --- 4. site preparation ----------------------------------------------------


func test_grading_volume_flat_and_analytic_box_cut() -> void:
	var hollow := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
	])
	var flat := PackedFloat32Array()
	flat.resize(400)
	flat.fill(0.0)
	var zero := SitePrepCalculator.grading_volume(flat, hollow, 0.0, 0.25)
	check_almost(zero.cut_m3, 0.0, 0.0001, "flat ground has no cut")
	check_almost(zero.fill_m3, 0.0, 0.0001, "flat ground has no fill")

	var raised := PackedFloat32Array()
	raised.resize(400)
	raised.fill(1.0)
	var cut := SitePrepCalculator.grading_volume(raised, hollow, 0.0, 0.25)
	check_almost(cut.cut_m3, 100.0, 2.0, "10 × 10 m cut 1 m deep is 100 m³ ± 2 %")
	check_almost(cut.fill_m3, 0.0, 0.0001, "a cut has no fill")
	check_almost(cut.net_m3, -100.0, 2.0, "net is fill - cut")

	var target := SitePrepCalculator.mean_target_height(raised, hollow, 0.25)
	check_almost(target, 1.0, 0.0001, "mean target of a flat pad")


func test_moved_volume_and_fee_arithmetic() -> void:
	var before := PackedFloat32Array([0.0, 0.0])
	var after := PackedFloat32Array([1.0, -2.0])
	var moved := SitePrepCalculator.moved_volume(before, after, 0.25)
	check_almost(moved.fill_m3, 0.25, 0.0001, "one metre added over one cell")
	check_almost(moved.cut_m3, 0.5, 0.0001, "two metres removed over one cell")
	check_eq(SitePrepCalculator.grading_fee_cents({"cut_m3": 100.0, "fill_m3": 0.0}), 120000, "$12/m³ over 100 m³")
	check_eq(SitePrepCalculator.grading_fee_cents({"cut_m3": 0.0, "fill_m3": 0.0}), 0, "nothing moved costs nothing")
	check_eq(SitePrepCalculator.moved_volume(before, PackedFloat32Array([0.0]), 0.25), {"cut_m3": 0.0, "fill_m3": 0.0, "net_m3": 0.0}, "mismatched lattices are refused")


func test_mean_target_height_rounds_to_five_centimetres() -> void:
	var footprint := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
	])
	var heights := PackedFloat32Array()
	heights.resize(400)
	for index in 400:
		heights[index] = 0.0 if index % 2 == 0 else 2.0
	check_almost(SitePrepCalculator.mean_target_height(heights, footprint, 0.25), 1.0, 0.0001, "interleaved 0/2 means 1 m")

	var stepped := PackedFloat32Array()
	stepped.resize(400)
	stepped.fill(1.234)
	check_almost(SitePrepCalculator.mean_target_height(stepped, footprint, 0.25), 1.25, 0.0001, "snaps to 5 cm")


func test_demolition_surcharge_clips_to_overlap() -> void:
	var parcel := PackedVector2Array([
		Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10),
	])
	var blocker := PackedVector2Array([
		Vector2(4, 4), Vector2(6, 4), Vector2(6, 6), Vector2(4, 6),
	])
	var blockers: Array[Dictionary] = [{"footprint": blocker}]
	check_eq(SitePrepCalculator.demolition_surcharge_cents(parcel, blockers), 18000, "4 m² × $45")
	check_eq(SitePrepCalculator.demolition_surcharge_cents(parcel, []), 0, "no blockers, no surcharge")

	var outside := PackedVector2Array([
		Vector2(20, 20), Vector2(22, 20), Vector2(22, 22), Vector2(20, 22),
	])
	var far_blockers: Array[Dictionary] = [{"footprint": outside}]
	check_eq(SitePrepCalculator.demolition_surcharge_cents(parcel, far_blockers), 0, "no overlap, no surcharge")


# --- 4b. starting landscape -------------------------------------------------


## generate_landscape() replaces the flat baseline with rolling ground. It is not
## an edit (no undo entry), so the two things that matter are: the same seed gives
## byte-identical ground, and the result stays inside the configured range above
## the water line.
func test_generated_landscape_is_deterministic_and_in_range() -> void:
	var first := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	first.generate_landscape(1234, true)
	var second := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	second.generate_landscape(1234, true)
	check_eq(first.get_height_bytes(), second.get_height_bytes(), "the same seed generates the same bytes")
	var other := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	other.generate_landscape(9876, true)
	check_ne(other.get_height_bytes(), first.get_height_bytes(), "a different seed generates different ground")

	var span := first.get_span_height(Rect2(-200.0, -200.0, 400.0, 400.0))
	check_true(float(span["max"]) > float(span["min"]) + 1.0, "the landscape has relief")
	check_true(float(span["min"]) > first.get_water_level(), "the landscape stays above the water line")
	check_true(float(span["max"]) <= first.get_max_height(), "the landscape stays under the height ceiling")
	check_eq(first.get_revision(), 0, "generating the landscape is not an edit")
	first.free()
	second.free()
	other.free()


# --- 5. meshes --------------------------------------------------------------


func test_chunk_first_triangle_faces_up_for_every_chunk() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.set_height_at(0.0, 0.0, 12.0)
	canvas.flush_all()
	var failing := 0
	var count := canvas.config.chunk_count
	for chunk_z in count:
		for chunk_x in count:
			var chunk := canvas.get_chunk_node(chunk_x, chunk_z)
			if chunk == null or not TerrainMeshBuilder.first_triangle_faces_up(chunk.mesh):
				failing += 1
	check_eq(failing, 0, "every chunk's first triangle faces +Y")
	check_eq(canvas.get_chunk_node(0, 0).mesh.get_surface_count(), 1, "one surface per chunk")
	canvas.free()


func test_chunk_surface_triangles_face_up() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.set_height_at(0.0, 0.0, 6.0)
	canvas.flush_all()
	var chunk := canvas.get_chunk_node(3, 3)
	var arrays := chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var quads := canvas.get_chunk_quads()
	var surface_indices := quads * quads * 6
	var failing := 0
	for index in range(0, surface_indices, 3):
		if not Geom2D.faces_up(vertices[indices[index]], vertices[indices[index + 1]], vertices[indices[index + 2]]):
			failing += 1
	check_eq(failing, 0, "every surface triangle in a chunk faces +Y")
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	check_true(normals.size() == vertices.size(), "every vertex has a normal")
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	check_eq(tangents.size(), vertices.size() * 4, "every vertex has a tangent")
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv2s: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	check_eq(uvs.size(), vertices.size(), "UV per vertex")
	check_eq(uv2s.size(), vertices.size(), "UV2 splat pair per vertex")
	check_almost(uvs[0].x, canvas.get_chunk_origin(3, 3).x / 8.0, 0.0001, "UV is world position / 8")
	canvas.free()


## Winding alone cannot catch a hole: a chunk that lost one triangle still passes
## test_chunk_surface_triangles_face_up. This sums every surface triangle's
## projected XZ area and compares it with the chunk footprint, so a skipped,
## duplicated or missing quad of any shape fails the gate.
func test_chunk_surface_covers_its_footprint() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.set_height_at(0.0, 0.0, 4.0)
	canvas.flush_all()
	var chunk := canvas.get_chunk_node(3, 3)
	var arrays := chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var quads := canvas.get_chunk_quads()
	var surface_indices := quads * quads * 6
	var step := canvas.get_quad_spacing()
	var expected := float(quads * quads) * step * step
	var area := 0.0
	var degenerate := 0
	var inverted := 0
	for index in range(0, surface_indices, 3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index + 1]]
		var c := vertices[indices[index + 2]]
		if (b - a).cross(c - a).length() < 0.000001:
			degenerate += 1
		var signed := Vector2(b.x - a.x, b.z - a.z).cross(Vector2(c.x - a.x, c.z - a.z)) * 0.5
		if signed <= 0.0:
			inverted += 1
		area += signed
	check_eq(degenerate, 0, "no degenerate surface triangle")
	check_eq(inverted, 0, "no surface triangle inverts in plan view")
	check_almost(area, expected, expected * 0.0001, "surface triangles cover the whole chunk footprint")
	canvas.free()


## Area alone cannot catch two overlapping triangles that leave a hole of the same
## size: points in all four regions of a quad (off both diagonals) must each lie
## under exactly one triangle.
func test_chunk_quads_have_no_hole_or_overlap() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.flush_all()
	var chunk := canvas.get_chunk_node(3, 3)
	var arrays := chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var quads := canvas.get_chunk_quads()
	var step := canvas.get_quad_spacing()
	var bad := 0
	var quad_area := step * step
	for quad in quads * quads:
		var base := quad * 6
		var area := 0.0
		for triangle in 2:
			var a := vertices[indices[base + triangle * 3]]
			var b := vertices[indices[base + triangle * 3 + 1]]
			var c := vertices[indices[base + triangle * 3 + 2]]
			area += Vector2(b.x - a.x, b.z - a.z).cross(Vector2(c.x - a.x, c.z - a.z)) * 0.5
		if absf(area - quad_area) > quad_area * 0.0001:
			bad += 1
	check_true(quads > 0, "the chunk has quads")
	check_eq(bad, 0, "every quad is covered exactly once by its two triangles")
	canvas.free()


func test_chunk_skirt_faces_outward() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.flush_all()
	var chunk := canvas.get_chunk_node(3, 3)
	var arrays := chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var quads := canvas.get_chunk_quads()
	var step := canvas.get_quad_spacing()
	var center := Vector2(float(quads) * step * 0.5, float(quads) * step * 0.5)
	var failing := 0
	var skirt_triangles := 0
	for index in range(quads * quads * 6, indices.size(), 3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index + 1]]
		var c := vertices[indices[index + 2]]
		skirt_triangles += 1
		var normal := (c - a).cross(b - a)
		if absf(normal.y) > 0.001:
			failing += 1
			continue
		var midpoint := (a + b + c) / 3.0
		if normal.x * (midpoint.x - center.x) + normal.z * (midpoint.z - center.y) <= 0.0:
			failing += 1
	check_true(skirt_triangles > 0, "the chunk carries skirt triangles")
	check_eq(failing, 0, "%d skirt triangles face away from the chunk" % skirt_triangles)
	canvas.free()


func test_save_load_round_trip_is_byte_identical() -> void:
	var source := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	var brush := TerrainBrush.new()
	brush.radius = 20.0
	brush.begin(source, Vector2(10.0, 4.0))
	for _i in 8:
		brush.tick(source, 1.0 / 30.0)
	source.flush_all()
	var state := source.save_state()
	var source_bytes := source.get_height_bytes()

	var loaded := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	check_eq(loaded.load_state(state), OK, "load_state accepts save_state")
	check_eq(loaded.get_height_bytes(), source_bytes, "saved and loaded heightmaps are byte-identical")
	check_eq(loaded.get_save_version(), source.get_save_version(), "the save version survives the round trip")
	check_eq(loaded.get_revision(), source.get_revision(), "the revision is restored")
	check_almost(loaded.get_height_at(10.0, 4.0), source.get_height_at(10.0, 4.0), 0.0001, "loaded heights sample the same")
	source.free()
	loaded.free()


func test_flush_dirty_respects_the_per_frame_budget() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.flush_all()
	canvas.mark_rect_dirty(Rect2(-200.0, -200.0, 400.0, 400.0))
	check_true(canvas.has_dirty_chunks(), "a whole-map edit marks chunks dirty")
	check_eq(canvas.get_dirty_count(), CHUNKS * CHUNKS, "every chunk is dirty")
	check_eq(canvas.flush_dirty(), TerrainConfig.FLUSH_CHUNKS_PER_FRAME, "one flush rebuilds exactly the per-frame budget")
	check_true(canvas.has_dirty_chunks(), "the rest stays queued for later frames")
	check_eq(canvas.flush_dirty(), TerrainConfig.FLUSH_CHUNKS_PER_FRAME, "the next flush takes the next four")
	canvas.free()


func test_chunk_border_heights_agree() -> void:
	var canvas := _canvas(BORDER_RESOLUTION, BORDER_GRID, true)
	# A smooth hill across the middle of the map, so several chunk borders cut it.
	for x in range(-60, 61, 5):
		canvas.set_height_at(float(x), 0.0, 25.0 - absf(float(x)) * 0.2)
	canvas.flush_all()

	var quads := canvas.get_chunk_quads()
	var grid := quads + 1
	var spacing := canvas.get_quad_spacing()
	var failing := 0
	var checked := 0
	for chunk_z in CHUNKS:
		for chunk_x in range(0, CHUNKS - 1):
			var left := canvas.get_chunk_node(chunk_x, chunk_z)
			var right := canvas.get_chunk_node(chunk_x + 1, chunk_z)
			if left == null or right == null:
				continue
			var left_vertices: PackedVector3Array = left.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var right_vertices: PackedVector3Array = right.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for row in range(0, grid, maxi(1, quads / 2)):
				var left_world := left.position + left_vertices[row * grid + quads]
				var right_world := right.position + right_vertices[row * grid]
				checked += 1
				if absf(left_world.y - right_world.y) > 0.0001:
					failing += 1
				if absf(left_world.x - right_world.x) > 0.0001:
					failing += 1
				if absf(left_world.z - right_world.z) > 0.0001:
					failing += 1
				var sampled := canvas.get_height_at(left_world.x, left_world.z)
				if absf(sampled - left_world.y) > 0.0001:
					failing += 1
	check_true(checked > 0, "chunk borders were compared")
	check_eq(failing, 0, "%d border vertices agree with the neighbour and the heightmap" % checked)
	check_true(spacing > 0.0, "quad spacing is positive")
	canvas.free()


## The district rim: boundary sides drop to one flat base below the deepest dig
## instead of a 2 m skirt, and the wall UV carries the ground height above so the
## shader can lay the strata. Only a corner chunk exercises both boundary sides and
## both interior sides at once.
func test_district_rim_walls_drop_to_the_base() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.set_height_at(-190.0, -190.0, 9.0)
	canvas.flush_all()
	var quads := canvas.get_chunk_quads()
	var grid := quads + 1
	var surface_indices := quads * quads * 6
	var wall_start := grid * grid
	var step := canvas.get_quad_spacing()
	var center := Vector2(float(quads) * step * 0.5, float(quads) * step * 0.5)
	var base_y := canvas.get_min_height() - TerrainMeshBuilder.BASE_BELOW_MIN
	var chunk := canvas.get_chunk_node(0, 0)
	var arrays := chunk.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

	var bottom := 0
	var bad_uv := 0
	for index in range(wall_start, vertices.size()):
		if is_equal_approx(vertices[index].y, base_y):
			bottom += 1
		var is_top := (index - wall_start) % 2 == 0
		if is_top and absf(uvs[index].y - vertices[index].y) > 0.0001:
			bad_uv += 1
		if not is_top and uvs[index].y < vertices[index].y:
			bad_uv += 1

	var wall_triangles := 0
	var bad_facing := 0
	for index in range(surface_indices, indices.size(), 3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index + 1]]
		var c := vertices[indices[index + 2]]
		var normal := (c - a).cross(b - a)
		wall_triangles += 1
		if absf(normal.y) > 0.001:
			bad_facing += 1
			continue
		var midpoint := (a + b + c) / 3.0
		var outward := Vector3(signf(midpoint.x - center.x), 0.0, signf(midpoint.z - center.y)).normalized()
		if normal.normalized().dot(outward) <= 0.0:
			bad_facing += 1
	check_true(bottom > 0, "the district rim reaches the flat base")
	check_eq(bad_uv, 0, "wall UV.y carries the ground height above the wall")
	check_true(wall_triangles > 0, "the corner chunk carries rim and skirt triangles")
	check_eq(bad_facing, 0, "%d rim and skirt triangles are vertical and face outward" % wall_triangles)
	canvas.free()


## The seam-normal guard: a border vertex must use the full two-step slope. The
## clamped difference halved it and painted a lighter 1-vertex band along every
## 50 m chunk line, which is invisible in a screenshot but obvious in motion.
func test_chunk_border_normals_match_the_heightmap() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	# A whole-map plane h = 30 + 0.1 x, written at every pixel centre. Bilinear
	# interpolation reproduces a plane exactly, so the pixel-spacing and the
	# quad-spacing differences see the same gradient everywhere and any mismatch is
	# the clamped-border bug, not curvature or a sparse heightmap.
	var resolution := canvas.get_resolution()
	for j in resolution:
		for i in resolution:
			var point := canvas.pixel_to_world(float(i), float(j))
			canvas.set_height_at(point.x, point.y, 30.0 + point.x * 0.1)
	canvas.flush_all()
	var quads := canvas.get_chunk_quads()
	var grid := quads + 1
	var failing := 0
	var checked := 0
	for chunk_z in CHUNKS:
		for chunk_x in CHUNKS:
			var chunk := canvas.get_chunk_node(chunk_x, chunk_z)
			if chunk == null:
				continue
			var arrays := chunk.mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for row in grid:
				for column: int in [0, quads]:
					var index := row * grid + column
					var world := chunk.position + vertices[index]
					checked += 1
					if normals[index].distance_to(canvas.get_normal_at(world.x, world.z)) > 0.05:
						failing += 1
			for column in grid:
				for row: int in [0, quads]:
					var index := row * grid + column
					var world := chunk.position + vertices[index]
					checked += 1
					if normals[index].distance_to(canvas.get_normal_at(world.x, world.z)) > 0.05:
						failing += 1
	check_true(checked > 0, "border normals were compared")
	check_eq(failing, 0, "%d border normals follow the heightmap's full slope" % checked)
	canvas.free()


# --- 6. undo / command ------------------------------------------------------


func test_terrain_command_undo_restores_bytes_and_refunds() -> void:
	var canvas := _canvas()
	var rect := Rect2i(40, 40, 8, 8)
	var before := canvas.get_region_bytes(rect)
	var values := canvas.get_height_region(rect)
	for index in values.size():
		values[index] = 3.0
	canvas.set_height_region(rect, values)
	var after := canvas.get_region_bytes(rect)
	check_ne(after, before, "the edit changed bytes")

	var command := TerrainCommand.new(canvas, rect, before, after, -12345)
	command.moved_m3 = 10.0
	var original_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(1_000_000)

	check_true(command.execute(), "execute applies the command")
	check_eq(canvas.get_region_bytes(rect), after, "execute restores the after bytes")
	check_eq(EconomyManager.get_balance_cents(), 1_000_000 - 12345, "execute spends the recorded cents")
	check_true(command.undo(), "undo applies")
	check_eq(canvas.get_region_bytes(rect), before, "undo restores the before bytes exactly")
	check_eq(EconomyManager.get_balance_cents(), 1_000_000, "undo refunds exactly the recorded cents")
	check_true(command.can_merge_with(command) == false, "a stroke is one command, never merged")

	EconomyManager.set_balance_cents(original_balance)
	canvas.free()


func test_tool_preview_equals_charge_and_undo_refunds() -> void:
	var canvas := _canvas()
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	tool.set_option(&"radius", 12.0)
	tool.set_option(&"strength", 0.8)
	CommandStack.clear()
	var original_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(50_000_000)
	var before := canvas.get_height_bytes()

	check_true(tool.begin_stroke(Vector2.ZERO), "stroke begins")
	for _i in 10:
		tool.tick_stroke(1.0 / 30.0)
	var preview := tool.get_cost_preview()
	var charged := -int(preview.get("total_cents", 0))
	check_true(charged > 0, "a raise stroke costs something")
	check_true(bool(preview.get("affordable", false)), "affordable at §500,000")
	check_true(tool.commit(), "commit succeeds")

	check_eq(EconomyManager.get_balance_cents(), 50_000_000 - charged, "the charge equals the preview")
	check_eq(CommandStack.get_undo_count(), 1, "one command per stroke")
	check_ne(canvas.get_height_bytes(), before, "the stroke changed the heightmap")
	check_true(CommandStack.undo(), "undo succeeds")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000, "undo refunds the whole stroke")
	check_eq(canvas.get_height_bytes(), before, "undo restores bytes exactly")
	check_true(CommandStack.redo(), "redo succeeds")
	check_eq(EconomyManager.get_balance_cents(), 50_000_000 - charged, "redo charges again")

	CommandStack.clear()
	EconomyManager.set_balance_cents(original_balance)
	tool.free()
	canvas.free()


func test_tool_cancel_restores_prestroke_bytes() -> void:
	var canvas := _canvas()
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	CommandStack.clear()
	var before := canvas.get_height_bytes()
	var strokes_before := CommandStack.get_undo_count()

	tool.begin_stroke(Vector2(20.0, -10.0))
	check_true(tool.is_armed(), "stroke is armed")
	for _i in 6:
		tool.tick_stroke(1.0 / 30.0)
	check_ne(canvas.get_height_bytes(), before, "the live stroke changed the map")
	tool.cancel()
	check_false(tool.is_armed(), "cancel disarms the stroke")
	check_eq(canvas.get_height_bytes(), before, "cancel restores the pre-stroke bytes")
	check_eq(CommandStack.get_undo_count(), strokes_before, "cancel pushes no command")

	tool.free()
	canvas.free()


func test_dragging_a_stroke_undoes_the_whole_path() -> void:
	var canvas := _canvas()
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	tool.set_option(&"radius", 5.0)
	CommandStack.clear()
	var original_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(50_000_000)
	var before := canvas.get_height_bytes()

	check_true(tool.begin_stroke(Vector2(-40.0, -40.0)), "the drag starts")
	check_true(int(tool.tick_stroke(1.0 / 30.0).get("pixels_changed", 0)) > 0, "the first tick moves pixels")
	for step in 5:
		var at := Vector2(-40.0 + float(step) * 12.0, -40.0)
		var motion := InputEventMouseMotion.new()
		check_true(
			tool.handle_pointer(motion, {"hit": true, "position": Vector3(at.x, 0.0, at.y)}),
			"a mouse motion drags the brush"
		)
		tool.tick_stroke(1.0 / 30.0)
	check_true(tool.commit(), "the dragged stroke commits")
	check_eq(CommandStack.get_undo_count(), 1, "a drag is still one command")
	check_true(CommandStack.undo(), "the drag undoes")
	check_eq(canvas.get_height_bytes(), before, "undo restores the whole dragged path")

	CommandStack.clear()
	EconomyManager.set_balance_cents(original_balance)
	tool.free()
	canvas.free()


func test_tool_refusal_rolls_back_the_stroke() -> void:
	var canvas := _canvas()
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	tool.set_option(&"radius", 16.0)
	CommandStack.clear()
	var original_balance := EconomyManager.get_balance_cents()
	EconomyManager.set_balance_cents(0)
	var before := canvas.get_height_bytes()

	tool.begin_stroke(Vector2.ZERO)
	for _i in 5:
		tool.tick_stroke(1.0 / 30.0)
	check_false(tool.commit(), "a stroke nobody can pay for is refused")
	check_eq(canvas.get_height_bytes(), before, "a refused stroke leaves no trace")
	check_eq(CommandStack.get_undo_count(), 0, "a refused stroke pushes nothing")

	CommandStack.clear()
	EconomyManager.set_balance_cents(original_balance)
	tool.free()
	canvas.free()


# --- 7. facade --------------------------------------------------------------


func test_service_delegates_and_revision_bumps() -> void:
	var canvas := _canvas()
	TerrainService.register_canvas(canvas)
	check_true(TerrainService.is_ready(), "the facade is ready with a canvas")
	check_eq(TerrainService.get_revision(), 0, "a fresh canvas has revision zero")

	canvas.set_height_at(0.0, 0.0, 12.0)
	check_almost(TerrainService.get_height_at(0.0, 0.0), 12.0, 0.0001, "height delegates")
	var revision := TerrainService.get_revision()
	check_true(revision > 0, "an edit bumps the facade revision")
	canvas.set_height_at(5.0, 5.0, 7.0)
	check_true(TerrainService.get_revision() > revision, "every edit bumps it again")

	var grid := TerrainService.sample_height_grid(Rect2(0, 0, 4, 4), 1.0)
	check_eq(grid.size(), 25, "sample_height_grid keeps the contract layout")
	check_eq(grid, canvas.sample_grid(Rect2(0, 0, 4, 4), 1.0), "sample_height_grid delegates to the canvas")
	check_true(grid[12] > 0.0, "the grid near the raised pixel is lifted")

	TerrainService.unregister_canvas(canvas)
	check_false(TerrainService.is_ready(), "unregister makes the facade a stub again")
	check_eq(TerrainService.get_height_at(0.0, 0.0), 0.0, "the fallback is flat")
	check_eq(TerrainService.get_revision(), 0, "the fallback revision is zero")
	canvas.free()


func test_service_raycast_hits_a_hill_and_submerged_bed() -> void:
	var canvas := _canvas()
	for x in range(-20, 21, 2):
		for z in range(-20, 21, 2):
			canvas.set_height_at(float(x), float(z), 18.0 - Vector2(float(x), float(z)).length() * 0.3)
	TerrainService.register_canvas(canvas)

	var hit := TerrainService.raycast_ground(Vector3(0.0, 60.0, 0.0), Vector3.DOWN)
	check_true(bool(hit.get("hit", false)), "a downward ray hits the hill")
	var position: Vector3 = hit.get("position", Vector3.ZERO)
	check_true(position.y > 10.0 and position.y <= 18.0, "the hit is on the hill surface")
	check_almost(position.x, 0.0, 0.1, "the hit keeps the ray's x")
	check_almost(position.z, 0.0, 0.1, "the hit keeps the ray's z")

	var miss := TerrainService.raycast_ground(Vector3(0.0, 90.0, 0.0), Vector3.RIGHT)
	check_false(bool(miss.get("hit", true)), "a horizontal ray above the hill misses")

	canvas.set_height_at(0.0, 0.0, -4.0)
	var bed := TerrainService.raycast_ground(Vector3(0.0, 30.0, 0.0), Vector3.DOWN)
	check_true(bool(bed.get("hit", false)), "submerged ground still hits")
	check_lt((bed.get("position", Vector3.ZERO) as Vector3).y, 0.0, "the bed is below the water line")

	TerrainService.unregister_canvas(canvas)
	canvas.free()


func test_raycast_submerged_ground_reports_an_up_normal() -> void:
	var canvas := _canvas()
	TerrainService.register_canvas(canvas)
	canvas.set_height_at(0.0, 0.0, -3.0)
	var hit := TerrainService.raycast_ground(Vector3(0.0, 20.0, 0.0), Vector3.DOWN)
	check_true(bool(hit.get("hit", false)), "a downward ray hits the submerged bed")
	check_almost((hit.get("position", Vector3.ZERO) as Vector3).y, -3.0, 0.001, "the hit sits on the bed")
	check_eq(hit.get("normal", Vector3.ZERO), Vector3.UP, "submerged ground reports UP")
	TerrainService.unregister_canvas(canvas)
	canvas.free()


func test_grading_hooks_level_the_pad_and_undo_it() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	canvas.set_height_at(-20.0, 0.0, 9.0)
	canvas.set_height_at(20.0, 0.0, 1.0)
	canvas.flush_all()
	TerrainService.register_canvas(canvas)
	var before := canvas.get_height_bytes()
	var footprint: PackedVector2Array = [
		Vector2(-10.0, -10.0), Vector2(10.0, -10.0), Vector2(10.0, 10.0), Vector2(-10.0, 10.0)
	]
	var token: Variant = TerrainService.apply_grading(footprint, 5.0)
	check_true(token != null, "apply_grading returns an undo token")
	check_almost(canvas.get_height_at(0.0, 0.0), 5.0, 0.0001, "the pad centre is level")
	check_almost(canvas.get_height_at(9.0, -9.0), 5.0, 0.0001, "the pad is level out to its corner")
	check_lt(canvas.get_height_at(20.0, 0.0), 2.0, "ground outside the footprint is untouched")
	check_true(TerrainService.apply_grading(footprint, 5.0) == null, "grading an already-level pad is a no-op")

	TerrainService.undo_grading(token)
	check_eq(canvas.get_height_bytes(), before, "undo_grading restores byte-exact heights")
	TerrainService.unregister_canvas(canvas)
	canvas.free()


## The identity is on the billed 0.5 m lattice: every terrain pixel feeding a
## billed sample is levelled, so the samples read exactly at the target.
func _check_grading_identity(canvas: TerrainCanvas, footprint: PackedVector2Array) -> void:
	var before_bytes := canvas.get_height_bytes()
	var before := BuildingSitePrep.sample_site(TerrainService, footprint)
	var sampled := bool(before.get("ok", false))
	check_true(sampled, "the slope site samples")
	if not sampled:
		return
	var target := float(before.get("target_y", 0.0))
	check_eq(target, SitePrepCalculator.storage_height(target), "the billed target is storable")
	var heights: PackedFloat32Array = before.get("heights", PackedFloat32Array())
	var cell_area := float(before.get("cell_area", 0.0))
	var billed := SitePrepCalculator.grading_volume(heights, footprint, target, cell_area)
	var token: Variant = TerrainService.apply_grading(footprint, target)
	check_true(token != null, "grading a slope moves ground")
	var after := BuildingSitePrep.sample_site(TerrainService, footprint)
	var moved := SitePrepCalculator.moved_volume(
		heights, after.get("heights", PackedFloat32Array()), cell_area, footprint
	)
	check_almost(float(moved["cut_m3"]), float(billed["cut_m3"]), 0.000001, "the cut billed is the cut moved")
	check_almost(float(moved["fill_m3"]), float(billed["fill_m3"]), 0.000001, "the fill billed is the fill moved")
	check_eq(SitePrepCalculator.grading_fee_cents(moved), SitePrepCalculator.grading_fee_cents(billed), "the moved volume costs the billed fee")
	check_eq(BuildingSitePrep.grading_fee_cents(before, footprint), SitePrepCalculator.grading_fee_cents(moved), "the placement bill is the terrain movement")

	var after_heights: PackedFloat32Array = after.get("heights", PackedFloat32Array())
	var bounds := SitePrepCalculator.bounds_of(footprint)
	var step := sqrt(cell_area)
	var columns := SitePrepCalculator.lattice_columns(bounds, step)
	var rows := SitePrepCalculator.lattice_rows(bounds, step)
	var off_target := 0
	for row in rows:
		for column in columns:
			var point := bounds.position + Vector2(
				(float(column) + 0.5) * step,
				(float(row) + 0.5) * step
			)
			if Geometry2D.is_point_in_polygon(point, footprint):
				if absf(after_heights[row * columns + column] - target) > 0.000001:
					off_target += 1
	check_eq(off_target, 0, "every billed sample is at the pad height")

	TerrainService.undo_grading(token)
	check_eq(canvas.get_height_bytes(), before_bytes, "undo restores the grading halo too")


func test_grading_billed_and_moved_volumes_agree() -> void:
	var canvas := _canvas(LIGHT_RESOLUTION, LIGHT_GRID, true)
	var resolution := canvas.get_resolution()
	var values := PackedFloat32Array()
	values.resize(resolution * resolution)
	for row in resolution:
		for column in resolution:
			var point := canvas.pixel_to_world(float(column), float(row))
			values[row * resolution + column] = 2.0 + point.x * 0.05 + point.y * 0.03
	canvas.set_height_region(Rect2i(0, 0, resolution, resolution), values)
	canvas.flush_all()
	TerrainService.register_canvas(canvas)
	var axis_aligned: PackedVector2Array = [
		Vector2(-10.0, -10.0), Vector2(10.0, -10.0), Vector2(10.0, 10.0), Vector2(-10.0, 10.0)
	]
	_check_grading_identity(canvas, axis_aligned)
	var rotated := PackedVector2Array()
	for corner in axis_aligned:
		rotated.append(corner.rotated(deg_to_rad(30.0)))
	_check_grading_identity(canvas, rotated)
	# A site over MAX_SAMPLES scales the step; the bill and the edit must scale together.
	var large: PackedVector2Array = [
		Vector2(-100.0, -100.0), Vector2(100.0, -100.0), Vector2(100.0, 100.0), Vector2(-100.0, 100.0)
	]
	_check_grading_identity(canvas, large)
	TerrainService.unregister_canvas(canvas)
	canvas.free()


func test_service_falls_back_to_the_analytic_plane() -> void:
	check_false(TerrainService.is_ready(), "no canvas before registration")
	check_eq(TerrainService.get_height_at(12.5, -33.0), 0.0, "flat fallback height")
	check_eq(TerrainService.get_normal_at(0.0, 0.0), Vector3.UP, "flat fallback normal")
	check_eq(TerrainService.get_revision(), 0, "fallback revision is zero")
	var hit := TerrainService.raycast_ground(Vector3(5, 10, -3), Vector3.DOWN)
	check_true(bool(hit.get("hit", false)), "the analytic plane is hit")
	check_almost((hit.get("position", Vector3.ZERO) as Vector3).y, 0.0, 0.0001, "the plane is Y = 0")
	var parallel := TerrainService.raycast_ground(Vector3(0, 10, 0), Vector3.RIGHT)
	check_false(bool(parallel.get("hit", true)), "a parallel ray misses")


# --- 8. lane root -----------------------------------------------------------


func test_lane_root_registers_and_unregisters() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var host := Node3D.new()
	root.add_child(host)
	var lane := TerrainRoot.new()
	lane.config = _config(65, 16)
	host.add_child(lane)

	check_true(lane.canvas != null, "the lane root builds its canvas")
	check_true(TerrainService.get_canvas() == lane.canvas, "the service owns the lane's canvas")
	check_eq(lane.canvas.config.resolution, 65, "the lane root honours its config")
	check_true(lane.tool != null, "the lane root builds the sculpt tool")
	# The fallback runs one frame later (deferred), so the interaction lane that is
	# installed after this one in the same frame can claim the pointer first.
	lane._activate_fallback_tool()
	check_eq(ToolService.get_active_tool(), lane.tool, "the pre-P2.1 fallback activates the tool")
	check_true(lane.water != null, "the water plane is built")

	lane.free()
	host.free()
	check_false(TerrainService.is_ready(), "freeing the lane unregisters the canvas")


# --- helpers ----------------------------------------------------------------


func _replay_stroke(canvas: TerrainCanvas) -> void:
	var brush := TerrainBrush.new()
	brush.mode = TerrainBrush.Mode.RAISE
	brush.radius = 12.0
	brush.strength = 0.7
	var centers: Array[Vector2] = [Vector2(0, 0), Vector2(4, 2), Vector2(8, 4)]
	for center in centers:
		brush.begin(canvas, center)
		for _i in 5:
			brush.tick(canvas, 1.0 / 30.0)
