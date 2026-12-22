extends Node
## BM0.3 measurements. Builds its own canvas in memory; saves and changes nothing
## in the project (the windowed pass writes PNGs into this evidence folder).

const OUT := "res://agent-runs/build-mode/wave-0/BM0.3.evidence/"
const DIP := 0.045


func run() -> void:
	EconomyManager.is_infinite_funds = true
	if OS.get_cmdline_user_args().has("--render"):
		await _render()
		return
	_resolution()
	_cross_sections()
	_dip_feasibility()
	_removal()
	_cost()
	_extra()


func _canvas(build_meshes := false) -> TerrainCanvas:
	var canvas := TerrainCanvas.new()
	canvas.auto_flush = false
	canvas.configure(null, false)
	canvas.generate_landscape(TerrainCanvas.LANDSCAPE_SEED, build_meshes)
	return canvas


## Height of the drawn triangle: 1.56 m quads split on the (x0,z0)-(x1,z1) diagonal.
func _mesh_height(canvas: TerrainCanvas, p: Vector2) -> float:
	var step := canvas.get_quad_spacing()
	var half := canvas.config.district_size * 0.5
	var local := (p + Vector2.ONE * half) / step
	var cell := local.floor()
	var f := local - cell
	var at := func(dx: int, dz: int) -> float:
		var w := (cell + Vector2(dx, dz)) * step - Vector2.ONE * half
		return canvas.get_height_at(w.x, w.y)
	var a: float = at.call(0, 0)
	var c: float = at.call(1, 1)
	if f.y >= f.x:
		var b: float = at.call(0, 1)
		return a + (b - a) * f.y + (c - b) * f.x
	var d: float = at.call(1, 0)
	return a + (d - a) * f.x + (c - d) * f.y


func _stats(values: Array[float]) -> String:
	values.sort()
	var total := 0.0
	for v in values:
		total += v
	return "mean %.4f p50 %.4f p95 %.4f max %.4f" % [total / values.size(),
		values[values.size() / 2], values[int(values.size() * 0.95)], values[-1]]


func _resolution() -> void:
	var canvas := _canvas()
	print("\n== resolution ==")
	print("heightmap %d px, pixel %.4f m, quad %.4f m, chunk %.1f m" % [canvas.get_resolution(),
		canvas.get_pixel_spacing(), canvas.get_quad_spacing(), canvas.get_chunk_size()])
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var gap: Array[float] = []
	for i in 20000:
		var p := Vector2(rng.randf_range(-199, 199), rng.randf_range(-199, 199))
		gap.append(absf(_mesh_height(canvas, p) - canvas.get_height_at(p.x, p.y)))
	print("|drawn triangle - get_height_at| m, generated landscape: ", _stats(gap))
	canvas.free()


func _cross_sections() -> void:
	var canvas := _canvas()
	print("\n== cross sections ==")
	# First point whose gradient is close to 10 %.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var centre := Vector2.ZERO
	var downhill := Vector2.RIGHT
	for i in 20000:
		var p := Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150))
		var n := canvas.get_normal_at(p.x, p.y)
		var slope := Vector2(n.x, n.z).length() / n.y
		if slope > 0.095 and slope < 0.105:
			centre = p
			downhill = Vector2(n.x, n.z).normalized()
			break
	print("centre (%.2f, %.2f) h=%.3f gradient 10%% toward (%.2f, %.2f)" % [centre.x, centre.y,
		canvas.get_height_at(centre.x, centre.y), downhill.x, downhill.y])
	for row: Array in [["A: path runs downhill (section along the contour)", downhill],
			["B: path runs along the contour (section falls with the slope)", downhill.orthogonal()]]:
		var along: Vector2 = row[1]
		var across := along.orthogonal()
		if across.dot(downhill) < 0.0:
			across = -across
		print("\n", row[0])
		print("offset_m | h_data | h_drawn | today_walkway_3.2m | walker_y | dirt-4.5 | gravel+1 | paving+4")
		var width := 3.2
		var positions := PackedVector3Array()
		var rights := PackedVector3Array()
		for k in [-1, 0, 1]:
			var q: Vector2 = centre + along * 0.5 * k
			positions.append(Vector3(q.x, canvas.get_height_at(q.x, q.y), q.y))
			rights.append(Vector3(across.x, 0, across.y))
		RoadMeshBuilder.drape(positions, rights, width, canvas.get_height_at)
		var top := positions[1].y + RoadProfile.CURB_RISE + RoadMeshBuilder.SURFACE_LIFT_M
		for i in range(-5, 6):
			var off := i * 0.4
			var q := centre + across * off
			var h := canvas.get_height_at(q.x, q.y)
			var inside := absf(off) <= width * 0.5 + 0.001
			print("%+.1f | %.3f | %.3f | %s | %.3f | %s | %s | %s" % [off, h, _mesh_height(canvas, q),
				("%.3f" % top) if inside else "-", h,
				("%.3f" % (h - DIP)) if inside else "-",
				("%.3f" % (h + 0.01)) if inside else "-",
				("%.3f" % (h + 0.04)) if inside else "-"])
	canvas.free()


## Carve the dip into the heightmap for straight paths at many lattice phases and
## ask how much of it the gameplay sample and the drawn mesh actually show.
func _dip_feasibility() -> void:
	print("\n== 4.5 cm dip carved into the heightmap (flat ground, 40 phases x 2 headings) ==")
	print("width_m | heading | drawn centre depth / target: mean, min | data centre depth: mean, min | widest drawn spill past edge m")
	for width: float in [0.6, 1.0, 1.6, 2.4, 3.2]:
		for heading: float in [0.0, 30.0]:
			var drawn: Array[float] = []
			var data: Array[float] = []
			var spill := 0.0
			for phase in 40:
				var canvas := TerrainCanvas.new()
				canvas.configure(null, false)
				var along := Vector2.from_angle(deg_to_rad(heading))
				var across := along.orthogonal()
				var origin := across * (phase / 40.0) * canvas.get_quad_spacing()
				var res := canvas.get_resolution()
				for y in range(res / 2 - 20, res / 2 + 21):
					for x in range(res / 2 - 20, res / 2 + 21):
						var w := canvas.pixel_to_world(x, y)
						if absf((w - origin).dot(across)) <= width * 0.5:
							canvas.set_height_at(w.x, w.y, -DIP)
				for s in range(-20, 21):
					var p := origin + along * s * 0.25
					drawn.append(-_mesh_height(canvas, p) / DIP)
					data.append(-canvas.get_height_at(p.x, p.y) / DIP)
					for e in range(1, 40):
						var q := p + across * (width * 0.5 + e * 0.05)
						if -_mesh_height(canvas, q) > 0.005:
							spill = maxf(spill, e * 0.05)
				canvas.free()
			drawn.sort()
			data.sort()
			var sum := func(v: Array[float]) -> float:
				var t := 0.0
				for n in v:
					t += n
				return t / v.size()
			print("%.1f | %d | %.2f, %.2f | %.2f, %.2f | %.2f" % [width, int(heading),
				sum.call(drawn), drawn[0], sum.call(data), data[0], spill])


func _counts(plants: LandscapePlants) -> Dictionary:
	var out := {}
	for key: Vector2i in plants._tiles:
		var batches := plants._scatter(key)
		for species: String in batches:
			out[species] = int(out.get(species, 0)) + (batches[species] as Array).size()
	return out


func _total(counts: Dictionary) -> int:
	var t := 0
	for v: int in counts.values():
		t += v
	return t


func _snapshot(plants: LandscapePlants) -> Array:
	var keys := plants._tiles.keys()
	keys.sort()
	var out := []
	for key: Vector2i in keys:
		out.append([key, plants._scatter(key)])
	return out


func _paint(canvas: TerrainCanvas, area: Rect2, mix_id: int, density := 1.0) -> void:
	var a := Vector2i(canvas.world_to_pixel(area.position.x, area.position.y).round())
	var b := Vector2i(canvas.world_to_pixel(area.end.x, area.end.y).round())
	var color := Color(0, 0, 0, 0)
	color.a8 = mix_id * 32 + roundi(31 * density)
	var rect := Rect2i(a, b - a)
	canvas.cover.fill_rect(rect, color)
	canvas.paint_changed(rect)


func _drain(plants: LandscapePlants) -> Array:
	var frames := 0
	var worst := 0
	var total := 0
	while not plants._dirty.is_empty() or plants._ring == null:
		var t := Time.get_ticks_usec()
		plants._process(0.0)
		var spent := Time.get_ticks_usec() - t
		worst = maxi(worst, spent)
		total += spent
		frames += 1
	return [frames, total / 1000.0, worst / 1000.0]


func _plants(canvas: TerrainCanvas) -> LandscapePlants:
	add_child(canvas)
	var plants := LandscapePlants.new()
	plants.set_process(false)
	canvas.add_child(plants)
	plants.set_process(false)
	return plants


func _removal() -> void:
	print("\n== removal scenario ==")
	var canvas := _canvas()
	var plants := _plants(canvas)
	var area := Rect2(-48, -48, 96, 96)
	_paint(canvas, area, TerrainBrush.Mix.FLOWERS)
	_drain(plants)
	var before := _snapshot(plants)
	var before_counts := _counts(plants)
	print("1 painted wildflowers 96x96 m: %d instances %s" % [_total(before_counts), before_counts])

	var network := RoadNetwork.new()
	var tool := RoadTool.new()
	tool.setup(network, null)
	var previous := RoadService.get_network()
	RoadService.set_network(network)
	var profile := tool.library.get_profile(&"walkway").copy()
	profile.sidewalk_l = 0.5
	profile.sidewalk_r = 0.5
	tool.use_profile(profile)
	tool.handle_pointer(_button(true), _hit(Vector2(-40, 0)))
	tool.handle_pointer(InputEventMouseMotion.new(), _hit(Vector2(40, 0)))
	tool.handle_pointer(_button(false), _hit(Vector2(40, 0)))
	if network.get_segment_count() == 0:
		tool.handle_pointer(_button(true), _hit(Vector2(40, 0)))
	print("2 path segments: %d, width %.2f m" % [network.get_segment_count(),
		network.get_segments()[0].get_total_width() if network.get_segment_count() > 0 else 0.0])
	plants._roads_changed()
	_drain(plants)
	var after_counts := _counts(plants)
	var nearest := INF
	for row: Array in _snapshot(plants):
		for species: String in row[1]:
			for pose: Transform3D in row[1][species]:
				if absf(pose.origin.x) < 35:
					nearest = minf(nearest, absf(pose.origin.z))
	print("3 after path: %d instances (%d hidden), nearest plant %.2f m from the centreline, mask margin %.2f m" % [
		_total(after_counts), _total(before_counts) - _total(after_counts), nearest, canvas.get_pixel_spacing()])
	CommandStack.undo()
	plants._roads_changed()
	_drain(plants)
	print("4 undo path: segments %d, planting identical to step 1: %s" % [network.get_segment_count(), _snapshot(plants) == before])
	var cover := canvas.cover.duplicate() as Image
	_paint(canvas, area, TerrainBrush.Mix.NONE, 0.0)
	_drain(plants)
	print("5 cover cleared: %d instances" % _total(_counts(plants)))
	canvas.cover.copy_from(cover)
	canvas.paint_changed(Rect2i(0, 0, canvas.get_resolution(), canvas.get_resolution()))
	_drain(plants)
	print("6 cover restored: identical to step 1: %s" % (_snapshot(plants) == before))
	RoadService.set_network(previous)
	CommandStack.clear()
	tool.free()
	network.free()
	canvas.free()


func _button(pressed: bool) -> InputEventMouseButton:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	return button


func _hit(p: Vector2) -> Dictionary:
	return {"hit": true, "position": Vector3(p.x, 0, p.y), "normal": Vector3.UP}


func _cost() -> void:
	print("\n== vegetation cost (CPU, headless) ==")
	print("fixture | tiles | instances | multimesh nodes | full replant: frames, total ms, worst frame ms | mask ms")
	for row: Array in [["outskirts only", Rect2(), 0],
			["meadow 80x80", Rect2(-40, -40, 80, 80), TerrainBrush.Mix.FLOWERS],
			["woodland 80x80", Rect2(-40, -40, 80, 80), TerrainBrush.Mix.WOODLAND],
			["woodland 384x384", Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND]]:
		var canvas := _canvas()
		var plants := _plants(canvas)
		if int(row[2]) != 0:
			_paint(canvas, row[1], row[2])
		var first := _drain(plants)
		plants._building_changed(&"")
		var again := _drain(plants)
		var t := Time.get_ticks_usec()
		TerrainProtection.build_mask(canvas)
		var mask_ms := (Time.get_ticks_usec() - t) / 1000.0
		var nodes := plants.find_children("*", "MultiMeshInstance3D", true, false).size()
		print("%s | %d | %d | %d | %d, %.1f, %.1f (first build %.1f) | %.1f" % [row[0], plants._tiles.size(),
			_total(_counts(plants)), nodes, again[0], again[1], again[2], first[1], mask_ms])
		canvas.free()
	print("\ntriangles per instance (near mesh)")
	for species: String in NatureMesh.MODELS:
		var mesh := NatureMesh.mesh(species)
		var tris := 0
		for i in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(i)
			var indices: Variant = arrays[Mesh.ARRAY_INDEX]
			tris += (indices.size() if indices != null else arrays[Mesh.ARRAY_VERTEX].size()) / 3
		print("  %s %d" % [species, tris])


## Outskirts size, the mask with roads present, and the cost of a live brush drag.
func _extra() -> void:
	print("\n== outskirts, mask with roads, live stroke ==")
	var canvas := _canvas()
	var plants := _plants(canvas)
	_drain(plants)
	var ring := plants._outskirts()
	var n := 0
	for species: String in ring:
		n += (ring[species] as Array).size()
	print("outskirts instances %d (drawn once as detail and once as far mesh for trees)" % n)
	var network := RoadNetwork.new()
	var tool := RoadTool.new()
	tool.setup(network, null)
	var previous := RoadService.get_network()
	RoadService.set_network(network)
	tool.use_profile(tool.library.get_profile(&"walkway"))
	for i in 20:
		var z := -150.0 + i * 15.0
		tool.handle_pointer(_button(true), _hit(Vector2(-150, z)))
		tool.handle_pointer(InputEventMouseMotion.new(), _hit(Vector2(150, z)))
		tool.handle_pointer(_button(false), _hit(Vector2(150, z)))
	var t := Time.get_ticks_usec()
	TerrainProtection.build_mask(canvas)
	print("build_mask with %d straight 300 m segments: %.1f ms" % [network.get_segment_count(),
		(Time.get_ticks_usec() - t) / 1000.0])
	RoadService.set_network(previous)
	CommandStack.clear()
	tool.free()
	network.free()
	plants._roads_changed()
	_drain(plants)
	var brush := TerrainTool.new()
	brush.set_canvas(canvas)
	brush.set_option(&"mode", "Woodland")
	brush.set_option(&"radius", 22)
	brush.begin_stroke(Vector2(-90, 0))
	var frames: Array[float] = []
	for i in 60:
		brush.handle_pointer(InputEventMouseMotion.new(), _hit(Vector2(-90 + i * 3.0, 0)))
		t = Time.get_ticks_usec()
		plants._process(0.0)
		frames.append((Time.get_ticks_usec() - t) / 1000.0)
	print("woodland r22 drag, plant rebuild per frame ms: ", _stats(frames))
	brush.cancel()
	brush.free()
	canvas.free()


func _render() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_window().size = Vector2i(1440, 900)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var camera := Camera3D.new()
	camera.far = 2000
	add_child(camera)
	camera.make_current()
	print("adapter: ", RenderingServer.get_video_adapter_name(), " window ", get_window().size)
	print("fixture | view | draw calls | primitives | frame ms p50 | p95")
	for row: Array in [["bare", Rect2(), 0],
			["meadow 80x80", Rect2(-40, -40, 80, 80), TerrainBrush.Mix.FLOWERS],
			["woodland 384x384", Rect2(-192, -192, 384, 384), TerrainBrush.Mix.WOODLAND]]:
		var canvas := _canvas(true)
		var plants := _plants(canvas)
		if int(row[2]) != 0:
			_paint(canvas, row[1], row[2])
		_drain(plants)
		var h := canvas.get_height_at(0, 0)
		for view: Array in [["grass", Vector3(0, h + 1.7, 14), Vector3(0, h + 0.5, 0)],
				["district", Vector3(0, 190, 230), Vector3.ZERO]]:
			camera.look_at_from_position(view[1], view[2])
			for i in 40:
				await RenderingServer.frame_post_draw
			var frames: Array[float] = []
			var last := Time.get_ticks_usec()
			for i in 180:
				await RenderingServer.frame_post_draw
				var now := Time.get_ticks_usec()
				frames.append((now - last) / 1000.0)
				last = now
			frames.sort()
			print("%s | %s | %d | %d | %.2f | %.2f" % [row[0], view[0],
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
				frames[90], frames[171]])
			get_viewport().get_texture().get_image().save_png(OUT + "%s_%s.png" % [str(row[0]).get_slice(" ", 0), view[0]])
		canvas.free()
