extends "res://tests/TestCase.gd"
## BM5.3: the seven path finishes: one table with PathSurfaces, loadable materials and maps,
## ragged edge data, metre-scale geometry that faces up and stays put, and road mipmaps.

const Finishes := preload("res://assets/build-mode/paths/path_finishes.gd")
const Kit := preload("res://assets/build-mode/paths/path_kit.gd")
const MATERIALS := ["dirt", "gravel", "brick", "concrete", "bed", "stone", "paver", "wood", "pebble"]
const MAPS := ["dirt", "gravel", "concrete", "stone", "wood"]


func _straight(from: float, to: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(from, 3.3), Vector2(to, 3.3)])


func _bent() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 25:
		out.append(Vector2(i * 0.4, sin(i * 0.2) * 1.5))
	return out


func _build(id: StringName, line: PackedVector2Array, half := 0.8, options := {}) -> Node3D:
	return Kit.build(id, line, PackedFloat32Array([half]), 0, options)


func _vertices(node: Node3D, child: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	var instance := node.get_node_or_null(child) as MeshInstance3D
	if instance != null:
		for s in instance.mesh.get_surface_count():
			out.append_array(instance.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	return out


func _pebbles(node: Node3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var scatter := node.get_node_or_null("Scatter")
	if scatter != null:
		for instance: MultiMeshInstance3D in scatter.get_children():
			check_eq(instance.multimesh.instance_count, (instance.get_meta(&"stones") as PackedVector3Array).size(), "one instance per stone")
			for place: Vector3 in instance.get_meta(&"stones"):
				out.append(place)
	return out


func test_one_table() -> void:
	check_eq(Finishes.IDS, PathSurfaces.IDS, "the ids are BM5.5's")
	for id in PathSurfaces.IDS:
		var finish := Finishes.finish(id)
		check_eq(finish["offset"], PathSurfaces.row(id)["offset_m"], "%s offset" % id)
		check_eq(Kit.walk_offset(id), finish["offset"], "%s walk offset" % id)
		for lateral: float in [0.0, 0.5, 0.8, 1.0, 1.4]:
			check_almost(Finishes.grade_weight(id, lateral, 0.8), PathSurfaces.cross_weight(id, lateral, 0.8),
				0.0001, "%s weight at %.1f" % [id, lateral])
			# PathRelief reads core and fringe itself: they must describe the same curve.
			if PathSurfaces.is_drawn_by_terrain(id):
				var outer: float = 0.8 + finish["fringe"]
				var share := 1.0 - smoothstep(minf(0.8 * finish["core"], outer - 0.05), outer, lateral)
				check_almost(share, PathSurfaces.cross_weight(id, lateral, 0.8), 0.0001, "%s core/fringe" % id)
	check_eq(Finishes.finish(&"newer")["material"], "gravel", "unknown id draws as gravel")


func test_materials_and_maps() -> void:
	for name: String in MATERIALS:
		check_true(Finishes.material(name) != null, "material %s" % name)
	for name: String in MAPS:
		for kind: String in ["albedo", "normal"]:
			var image := Finishes.texture("%s_%s" % [name, kind]).get_image()
			check_true(image.has_mipmaps(), "%s %s has mipmaps" % [name, kind])
	for name: String in ["asphalt", "sidewalk", "path_brick"]:
		for kind: String in ["albedo", "normal"]:
			var road := load("res://assets/generated/roads/%s_%s.png" % [name, kind]) as Texture2D
			check_true(road.get_image().has_mipmaps(), "road map %s %s has mipmaps" % [name, kind])


## A tile's wrap must be no rougher than any step inside it.
func test_maps_tile() -> void:
	for name: String in MAPS:
		var image := Finishes.texture(name + "_albedo").get_image()
		if image.is_compressed():
			image.decompress()
		var w := image.get_width()
		var h := image.get_height()
		var wrap := 0.0
		var inside := 0.0
		for y in h:
			wrap += absf(image.get_pixel(w - 1, y).get_luminance() - image.get_pixel(0, y).get_luminance())
			inside += absf(image.get_pixel(w / 2 - 1, y).get_luminance() - image.get_pixel(w / 2, y).get_luminance())
		for x in w:
			wrap += absf(image.get_pixel(x, h - 1).get_luminance() - image.get_pixel(x, 0).get_luminance())
			inside += absf(image.get_pixel(x, h / 2 - 1).get_luminance() - image.get_pixel(x, h / 2).get_luminance())
		check_lt(wrap, inside * 1.6 + 1.0, "%s wraps without a seam" % name)


func test_ragged_edge() -> void:
	for id: StringName in [&"dirt", &"gravel"]:
		var edge: Array[float] = []
		for i in 200:
			var plan := Vector2(i * 0.05, 0.8)
			check_true(Finishes.coverage(id, 0.0, 0.8, plan) >= 0.99, "%s centre is solid" % id)
			check_almost(Finishes.coverage(id, 1.6, 0.8, plan), 0.0, 0.001, "%s ends" % id)
			edge.append(Finishes.coverage(id, 0.8, 0.8, plan))
		check_true(edge.max() - edge.min() > 0.4, "%s edge is irregular" % id)
	check_eq(Finishes.coverage(&"brick", 0.81, 0.8, Vector2.ZERO), 0.0, "paving has a hard edge")


func test_every_finish_builds_facing_out() -> void:
	for id in PathSurfaces.IDS:
		for edge: StringName in PathSurfaces.row(id)["edges"]:
			var node := _build(id, _bent(), 0.8, {"edge": edge})
			check_true(not _vertices(node, "Surface").is_empty(), "%s %s has a surface" % [id, edge])
			var wrong := 0
			var total := 0
			for instance: Node in node.get_children():
				if not instance is MeshInstance3D:
					continue
				for s in instance.mesh.get_surface_count():
					var arrays: Array = instance.mesh.surface_get_arrays(s)
					var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var n: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
					for i in range(0, v.size(), 3):
						var face := (v[i + 1] - v[i]).cross(v[i + 2] - v[i])
						if face.length() < 0.00002:
							continue
						total += 1
						# Godot's front face is clockwise: the cross product points away from the normal.
						if face.dot(n[i]) > 0.0:
							wrong += 1
			check_true(total > 0, "%s has triangles" % id)
			check_true(wrong <= total / 200, "%s %s: %d of %d faces are inside out" % [id, edge, wrong, total])
			node.free()


func test_heights_and_thickness() -> void:
	for id in PathSurfaces.IDS:
		var node := _build(id, _straight(0.0, 6.0))
		var top := -INF
		var bottom := INF
		for v in _vertices(node, "Surface"):
			top = maxf(top, v.y)
			bottom = minf(bottom, v.y)
		var offset := Kit.walk_offset(id)
		if PathSurfaces.is_drawn_by_terrain(id):
			# Dug in the middle, flush at the edge, 4 mm above the ground everywhere.
			check_almost(bottom, minf(offset, 0.0) + 0.004, 0.002, "%s lowest" % id)
			check_almost(top, maxf(offset, 0.0) + 0.004, 0.002, "%s highest" % id)
		else:
			check_almost(top, offset, 0.006, "%s walking height" % id)
			check_true(bottom < offset - 0.03, "%s has a visible side" % id)
		node.free()
	var deck := _build(&"boardwalk", _straight(0.0, 6.0))
	var feet := INF
	for v in _vertices(deck, "Supports"):
		feet = minf(feet, v.y)
	check_lt(feet, -0.05, "boardwalk posts reach into the ground")
	deck.free()
	var ramp := _build(&"brick", _straight(0.0, 2.0), 0.8, {"offsets": PackedFloat32Array([0.04, 0.2]),
		"height": func(plan: Vector2) -> float: return plan.x * 0.1})
	var far := -INF
	for v in _vertices(ramp, "Surface"):
		if v.x > 1.99:
			far = maxf(far, v.y)
	check_almost(far, 0.4, 0.002, "offsets and ground add at the far end")
	ramp.free()


func test_loose_stones_stay_put() -> void:
	var whole := _build(&"gravel", _straight(0.0, 12.0))
	var first := _build(&"gravel", _straight(0.0, 6.0))
	var second := _build(&"gravel", _straight(6.0, 12.0))
	var backward := _build(&"gravel", _straight(12.0, 0.0))
	var have := {}
	for p in _pebbles(first) + _pebbles(second):
		have[p.snapped(Vector3.ONE * 0.001)] = true
	var all := _pebbles(whole)
	check_true(all.size() > 300, "a gravel path carries pebbles (%d)" % all.size())
	var moved := 0
	for p in all:
		if absf(p.x - 6.0) > 0.7 and not have.has(p.snapped(Vector3.ONE * 0.001)):
			moved += 1
	check_true(moved <= all.size() / 100, "splitting keeps the stones (%d moved)" % moved)
	check_almost(float(_pebbles(backward).size()), float(all.size()), all.size() * 0.02, "direction does not matter")
	var outliers := 0
	var past := 0.0
	for p in all:
		var side := absf(p.z - 3.3)
		past = maxf(past, side - 0.8)
		outliers += 1 if side > 0.95 else 0
	check_true(outliers > 5, "some stones lie out in the grass (%d)" % outliers)
	check_lt(past, 0.57, "but not far")
	for node: Node3D in [whole, first, second, backward]:
		node.free()
	var clean := _build(&"dirt", _straight(0.0, 6.0), 0.8, {"edge": PathSurfaces.EDGE_CLEAN})
	for p in _pebbles(clean):
		check_true(absf(p.z - 3.3) <= 0.801, "a clean edge has no outliers")
	clean.free()


func test_stepping_stones_are_separate_and_anchored() -> void:
	var whole := _build(&"stepping", _straight(0.0, 8.0), 0.4)
	var part := _build(&"stepping", _straight(2.0, 8.0), 0.4)
	var covered := {}
	for v in _vertices(whole, "Surface"):
		covered[int(v.x / 0.05)] = true
	check_true(covered.size() < 8.0 / 0.05 * 0.93, "gaps between the stones")
	var here := {}
	for v in _vertices(whole, "Surface"):
		here[v.snapped(Vector3.ONE * 0.001)] = true
	var lost := 0
	var points := _vertices(part, "Surface")
	for v in points:
		if v.x > 3.0 and not here.has(v.snapped(Vector3.ONE * 0.001)):
			lost += 1
	check_eq(lost, 0, "the same stones from a later start")
	whole.free()
	part.free()


func test_covering_path_cuts() -> void:
	var covered := func(plan: Vector2) -> bool: return absf(plan.x - 3.0) < 0.6
	for id in PathSurfaces.IDS:
		var node := _build(id, _straight(0.0, 6.0), 0.8, {"covered": covered})
		var inside := 0
		for v in _vertices(node, "Surface"):
			inside += 1 if absf(v.x - 3.0) < 0.2 else 0
		for p in _pebbles(node):
			inside += 1 if absf(p.x - 3.0) < 0.55 else 0
		check_eq(inside, 0, "%s leaves the crossing to the stronger path" % id)
		node.free()


func test_builds_quickly() -> void:
	var line := _straight(0.0, 100.0)
	for id in PathSurfaces.IDS:
		var start := Time.get_ticks_msec()
		var node := _build(id, line)
		var spent := Time.get_ticks_msec() - start
		print("bm5_3: 100 m of %s built in %d ms" % [id, spent])
		check_lt(float(spent), 4000.0, "%s builds" % id)
		node.free()
