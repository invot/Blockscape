extends "res://tests/TestCase.gd"
## BM7.2: exterior finishes and kit. Every offered id resolves to a loadable Material, keys
## carry turn and tint, a missing finish falls back, textures have mipmaps and wrap, and the
## kit draws closed pieces at metre scale. Looks are judged from the windowed sheets.

const Finishes := preload("res://assets/build-mode/exteriors/exterior_finishes.gd")
const Kit := preload("res://assets/build-mode/exteriors/exterior_kit.gd")


func test_every_component_offers_loadable_finishes() -> void:
	var offered := {}
	for component: StringName in Finishes.COMPONENTS:
		var choices := Finishes.choices(component)
		check_true(choices.size() >= 4, "%s offers a choice" % component)
		check_false(Finishes.component_label(component).is_empty(), "%s is labelled" % component)
		check_eq(Finishes.parse(Finishes.default_key(component))["id"], choices[0], "%s default" % component)
		for id: StringName in choices:
			offered[id] = true
			check_true(Finishes.MATERIALS.has(id), "%s is in the manifest" % id)
	for id: StringName in Finishes.MATERIALS:
		check_true(offered.has(id), "%s is offered by some component" % id)
		check_true(ResourceLoader.exists(Finishes.material_path(id)), "%s has a resource" % id)
		check_ne(Finishes.material(id), null, "%s loads" % id)
		check_true(BuildingMaterials.IDS.has(Finishes.fallback_id(id)), "%s falls back to a palette id" % id)
		check_false(BuildingMaterials.IDS.has(id), "%s does not shadow a palette id" % id)


func test_keys_carry_turn_and_tint() -> void:
	var blue := Color("3f6ea5")
	var key := Finishes.key(&"bx_board_painted", true, blue)
	check_eq(key, &"bx_board_painted:turn:3f6ea5", "key text")
	var parts := Finishes.parse(key)
	check_eq(parts["id"], &"bx_board_painted", "id")
	check_eq(parts["turn"], true, "turn")
	check_eq((parts["tint"] as Color).to_html(false), "3f6ea5", "tint")
	var tinted := Finishes.material(key) as ShaderMaterial
	var base := Finishes.material(&"bx_board_painted") as ShaderMaterial
	check_eq(tinted.get_shader_parameter("turn"), true, "turned")
	check_eq((tinted.get_shader_parameter("tint") as Color).to_html(false), "3f6ea5", "tinted")
	check_eq(base.get_shader_parameter("turn"), false, "the shared base is untouched")
	check_ne((base.get_shader_parameter("tint") as Color).to_html(false), "3f6ea5", "base colour kept")
	check_eq(Finishes.material(key), tinted, "one instance per key")
	var glass := Finishes.material(&"bx_glass:9a3b32") as StandardMaterial3D
	check_eq(glass.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA, "tinted glass stays see-through")
	check_almost(glass.albedo_color.a, 0.3, 0.01, "tinted glass keeps its alpha")
	check_eq(Finishes.default_key(&"post"), &"bx_board_painted:turn", "posts stand upright")


func test_a_missing_finish_falls_back() -> void:
	var missing := Finishes.material(&"bx_not_there") as StandardMaterial3D
	check_ne(missing, null, "never null")
	check_eq(missing.albedo_color, Finishes.swatch(&"bx_not_there"), "flat colour")
	check_eq(Finishes.fallback_id(&"bx_not_there"), &"timber", "palette fallback")
	check_eq(Finishes.label(&"bx_not_there"), "Plain", "label")
	var tinted := Finishes.material(&"bx_not_there:00ff00") as StandardMaterial3D
	check_eq(tinted.albedo_color.to_html(false), "00ff00", "the tint still shows")
	var found := Finishes.materials_for([&"bx_iron", &"trim"])
	check_eq(found.keys(), [&"bx_iron"], "palette ids are left to BuildingMaterials")


func test_textures_have_mipmaps_and_wrap() -> void:
	for set_name: String in Finishes.TEXTURE_SETS:
		for path: String in Finishes.TEXTURE_SETS[set_name]:
			if path.is_empty():
				continue
			var texture := load(path) as Texture2D
			check_ne(texture, null, "%s loads" % path)
			var image := texture.get_image()
			check_true(image.has_mipmaps(), "%s has mipmaps" % path)
	# Seam: the step across the edge is no bigger than the steps inside.
	for name: String in ["cedar", "oak", "weathered", "painted", "composite", "concrete", "canvas"]:
		var image := (load(Finishes.DIR + "textures/%s_albedo.png" % name) as Texture2D).get_image()
		image.decompress()
		var w := image.get_width()
		var across := 0.0
		var inside := 0.0
		for y in image.get_height():
			across += absf(image.get_pixel(0, y).r - image.get_pixel(w - 1, y).r)
			inside += absf(image.get_pixel(w / 2 + 9, y).r - image.get_pixel(w / 2 + 8, y).r)
		check_true(across <= maxf(inside * 3.0, image.get_height() * 0.08), "%s wraps" % name)


func test_the_lattice_has_holes() -> void:
	var image := (load(Finishes.DIR + "textures/lattice_albedo.png") as Texture2D).get_image()
	image.decompress()
	var open := 0
	for y in image.get_height():
		for x in image.get_width():
			open += 1 if image.get_pixel(x, y).a < 0.5 else 0
	var share := float(open) / (image.get_width() * image.get_height())
	check_true(share > 0.35 and share < 0.65, "about half open, got %.2f" % share)


func _bounds(sink: DetailSurfaceSet) -> AABB:
	return sink.commit().get_aabb()


func test_kit_pieces_fill_their_span() -> void:
	for style: StringName in Kit.INFILLS:
		for length: float in [0.4, 6.0]:
			var sink := DetailSurfaceSet.new()
			Kit.infill(sink, Transform3D.IDENTITY, length, 0.95, style, Kit.default_key(style))
			check_false(sink.is_empty(), "%s draws %.1f m" % [style, length])
			var box := _bounds(sink)
			check_true(box.position.x >= -0.05 and box.end.x <= length + 0.05, "%s stays in its span" % style)
			check_true(box.position.y >= -0.05 and box.end.y <= 1.0, "%s stays under the rail" % style)
		check_true(Kit.materials(style).all(func(id: StringName) -> bool: return Finishes.MATERIALS.has(id)),
			"%s offers known finishes" % style)
	for style: StringName in Kit.SKIRTS:
		var sink := DetailSurfaceSet.new()
		Kit.skirt(sink, Transform3D.IDENTITY, 3.0, 0.8, style, Kit.default_key(style))
		var box := _bounds(sink)
		check_almost(box.position.y, -0.8, 0.01, "%s reaches the ground" % style)
		check_almost(box.end.y, 0.0, 0.01, "%s ends at the floor" % style)
	for style: StringName in Kit.POSTS:
		var sink := DetailSurfaceSet.new()
		Kit.post(sink, Transform3D.IDENTITY, 2.4, style, Kit.default_key(style))
		var box := _bounds(sink)
		check_almost(box.end.y, 2.4, 0.01, "%s post height" % style)
		check_almost(box.position.y, 0.0, 0.01, "%s post foot" % style)
	for style: StringName in Kit.BRACKETS:
		var sink := DetailSurfaceSet.new()
		Kit.bracket(sink, Transform3D.IDENTITY, 0.5, style, Kit.default_key(style))
		var box := _bounds(sink)
		check_true(box.end.x <= 0.56 and box.position.x >= -0.05, "%s bracket reach" % style)
		check_true(box.end.y <= 0.04 and box.position.y >= -0.56, "%s hangs under the beam" % style)


func test_kit_boxes_face_outward() -> void:
	var sink := DetailSurfaceSet.new()
	Kit.rail(sink, Transform3D.IDENTITY, 2.0, &"bx_board_painted")
	var mesh := sink.commit()
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var centre := mesh.get_aabb().get_center()
	check_eq(indices.size(), 36, "six faces")
	for t in indices.size() / 3:
		var a := vertices[indices[t * 3]]
		var b := vertices[indices[t * 3 + 1]]
		var c := vertices[indices[t * 3 + 2]]
		var normal := normals[indices[t * 3]]
		check_true(normal.dot((a + b + c) / 3.0 - centre) > 0.0, "normal points out")
		# Godot's front face is the negated right-hand cross.
		check_true((b - a).cross(c - a).dot(normal) < 0.0, "wound to the front")


func _cliff(p: Vector2) -> float:
	# A 3 m drop over 0.75 m, as River or Lake leave it.
	return clampf((4.0 - p.x) * 4.0, -3.0, 0.0)


## Highest walked face over (x, z), or -INF where the surface is open.
func _covering(triangles: PackedVector3Array, p: Vector2) -> float:
	var best := -INF
	for t in triangles.size() / 3:
		var a := triangles[t * 3]
		var b := triangles[t * 3 + 1]
		var c := triangles[t * 3 + 2]
		if p.x < minf(a.x, minf(b.x, c.x)) - 0.001 or p.x > maxf(a.x, maxf(b.x, c.x)) + 0.001:
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(p.x, 50, p.y), Vector3.DOWN, a, b, c)
		if hit == null:
			hit = Geometry3D.ray_intersects_triangle(Vector3(p.x, 50, p.y), Vector3.DOWN, a, c, b)
		if hit != null:
			best = maxf(best, (hit as Vector3).y)
	return best


func test_paving_closes_over_a_cliff() -> void:
	var paths := preload("res://assets/build-mode/paths/path_kit.gd")
	var line := PackedVector2Array([Vector2(0, 0), Vector2(8, 0.6)])
	var along := (line[1] - line[0]).normalized()
	for id: StringName in [&"flagstone", &"stepping", &"brick", &"concrete", &"boardwalk"]:
		var node: Node3D = paths.build(id, line, PackedFloat32Array([0.9, 0.9]), 7,
			{"height": func(p: Vector2) -> float: return _cliff(p)})
		var triangles := PackedVector3Array()
		var mesh := (node.get_node("Surface") as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if arrays[Mesh.ARRAY_INDEX] == null:
				triangles.append_array(vertices)
			else:
				for index: int in arrays[Mesh.ARRAY_INDEX]:
					triangles.append(vertices[index])
		# Lip and foot, with the flat on either side of them.
		var reach := 0.15 if id == &"stepping" else 0.8
		var open := 0
		var floating := 0.0
		for i in 61:
			var s := lerpf(3.55, 5.2, i / 60.0)
			for k in 9:
				var p := along * s + along.orthogonal() * lerpf(-reach, reach, k / 8.0)
				var y := _covering(triangles, p)
				if y < _cliff(p) - 0.004:
					open += 1
				else:
					floating = maxf(floating, y - _cliff(p) - paths.walk_offset(id))
		check_eq(open, 0, "%s: no gap and no ground showing through, lip to foot" % id)
		check_lt(floating, 0.35, "%s lies on the ground (%.2f m above)" % [id, floating])
		node.free()
