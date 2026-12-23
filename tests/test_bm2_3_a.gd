extends "res://tests/TestCase.gd"
## BM2.3: the ten material families. Every id resolves to a loadable Material with a
## fallback BuildingMaterials draws, textures have mipmaps and wrap without a seam,
## previews load and the families differ. Looks are judged from the windowed sheets.

const Styles := preload("res://assets/build-mode/styles/style_manifest.gd")


func test_there_are_ten_families_with_every_slot() -> void:
	check_eq(Styles.style_ids().size(), 10, "ten families")
	check_eq(Styles.STYLES.size(), 10, "no unlisted family")
	var used: Dictionary = {}
	for style_id in Styles.style_ids():
		var entry: Dictionary = Styles.style(style_id)
		check_false(str(entry.get("label", "")).is_empty(), "%s has a label" % style_id)
		for slot: StringName in Styles.SLOTS:
			var choices: Array = Styles.slot_choices(style_id, slot)
			check_true(choices.size() >= 2, "%s %s offers a choice" % [style_id, slot])
			check_eq(Styles.default_id(style_id, slot), choices[0], "first choice is the default")
			check_true(BuildingMaterials.IDS.has(Styles.fallback_id(style_id, slot)),
				"%s %s falls back to a known material" % [style_id, slot])
			for material_id: StringName in choices:
				used[material_id] = true
				check_true(Styles.MATERIALS.has(material_id), "%s is in the manifest" % material_id)
	for material_id: StringName in Styles.MATERIALS:
		check_true(used.has(material_id), "%s is offered by some family" % material_id)


func test_every_material_loads_and_matches_the_manifest() -> void:
	check_eq(Styles.materials().size(), Styles.MATERIALS.size(), "all materials load")
	for material_id: StringName in Styles.MATERIALS:
		var info: Dictionary = Styles.material_info(material_id)
		var material: Material = Styles.material(material_id)
		check_ne(material, null, "%s loads" % material_id)
		check_true(BuildingMaterials.IDS.has(Styles.material_fallback(material_id)),
			"%s has a known fallback" % material_id)
		check_false(BuildingMaterials.IDS.has(material_id), "%s does not shadow a palette id" % material_id)
		if material == null:
			continue
		var textured := not str(info["texture_set"]).is_empty()
		var shader := material as ShaderMaterial
		if shader != null:
			check_ne(shader.shader, null, "%s has its shader" % material_id)
			check_ne(shader.get_shader_parameter(&"albedo_map"), null, "%s albedo" % material_id)
			check_ne(shader.get_shader_parameter(&"normal_map"), null, "%s normal" % material_id)
			_same(shader.get_shader_parameter(&"tiles_per_metre"), info["texture_scale"], "%s scale" % material_id)
			continue
		var standard := material as StandardMaterial3D
		_same(standard.roughness, info["roughness"], "%s roughness" % material_id)
		check_eq(standard.albedo_texture != null, textured, "%s texture presence" % material_id)
		if textured:
			check_true(standard.uv1_triplanar, "%s needs no mesh UVs" % material_id)
			_same(standard.uv1_scale.x, info["texture_scale"], "%s scale" % material_id)
			check_ne(standard.normal_texture, null, "%s normal" % material_id)


func _same(got: Variant, want: Variant, message: String) -> void:
	check_true(absf(float(got) - float(want)) < 0.001, "%s (%s, want %s)" % [message, got, want])


func test_own_textures_have_mipmaps_masks_and_wrap() -> void:
	for set_name: String in Styles.OWN_SETS:
		for path: String in Styles.texture_paths(set_name):
			var texture := load(path) as Texture2D
			check_ne(texture, null, "%s loads" % path)
			if texture == null:
				continue
			var image := texture.get_image()
			check_true(image.has_mipmaps(), "%s has mipmaps" % path.get_file())
			check_eq(image.get_width(), 256, "%s is 256 px" % path.get_file())
		# The source picture: the step over the wrap edge is no rougher than inside.
		var source := Image.new()
		source.load_png_from_buffer(FileAccess.get_file_as_bytes(Styles.texture_paths(set_name)[0]))
		check_true(_seam_ok(source, true), "%s wraps left to right" % set_name)
		check_true(_seam_ok(source, false), "%s wraps top to bottom" % set_name)
	for set_name: String in Styles.TEXTURE_SETS:
		check_true(ResourceLoader.exists(Styles.texture_paths(set_name)[2]), "%s mask" % set_name)


## Every map a family material tiles, the reused ones included: without mipmaps it
## shimmers at district distance, and a filter that skips them does the same.
func test_every_tiling_map_is_drawn_with_mipmaps() -> void:
	var paths: Dictionary = {}
	for material_id: StringName in Styles.MATERIALS:
		var material: Material = Styles.material(material_id)
		var standard := material as StandardMaterial3D
		var shader := material as ShaderMaterial
		var maps: Array = []
		if standard != null:
			maps = [standard.albedo_texture, standard.normal_texture, standard.roughness_texture]
			if standard.albedo_texture != null:
				check_true(standard.texture_filter in [
					BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS,
					BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC],
					"%s samples mipmaps" % material_id)
		elif shader != null:
			maps = [shader.get_shader_parameter(&"albedo_map"), shader.get_shader_parameter(&"normal_map")]
		for map: Variant in maps:
			if map is Texture2D:
				paths[(map as Texture2D).resource_path] = true
	# The reused roughness maps reach walls through BuildingMaterials' painted finishes.
	for set_name: String in Styles.TEXTURE_SETS:
		paths[str(Styles.TEXTURE_SETS[set_name][0]).replace("_albedo", "_roughness")] = true
	check_true(paths.size() > 25, "the walk found the maps (%d)" % paths.size())
	for path: String in paths:
		var texture := load(path) as Texture2D
		check_true(texture != null and texture.get_image().has_mipmaps(), "%s has mipmaps" % path)


## Mean step across the wrap edge against the busiest interior line.
func _seam_ok(image: Image, horizontal: bool) -> bool:
	var size := image.get_width()
	var worst := 0.0
	var seam := 0.0
	for line in size:
		var sum := 0.0
		for other in size:
			var a := image.get_pixel(line, other) if horizontal else image.get_pixel(other, line)
			var b_at := (line + 1) % size
			var b := image.get_pixel(b_at, other) if horizontal else image.get_pixel(other, b_at)
			sum += absf(a.r - b.r)
		sum /= size
		if line == size - 1:
			seam = sum
		else:
			worst = maxf(worst, sum)
	return seam <= worst + 0.02


func test_previews_load_and_families_differ() -> void:
	var walls: Array[Color] = []
	var roofs: Array[Color] = []
	for style_id in Styles.style_ids():
		var preview: Texture2D = Styles.preview(style_id)
		check_ne(preview, null, "%s preview" % style_id)
		if preview != null:
			check_eq(preview.get_width(), 192, "%s preview size" % style_id)
		walls.append(Styles.material_info(Styles.default_id(style_id, &"wall"))["colour"])
		roofs.append(Styles.material_info(Styles.default_id(style_id, &"roof"))["colour"])
	for a in walls.size():
		for b in range(a + 1, walls.size()):
			var apart := _distance(walls[a], walls[b]) + _distance(roofs[a], roofs[b])
			check_true(apart > 0.3, "%s and %s differ in wall and roof (%.2f)"
				% [Styles.STYLE_IDS[a], Styles.STYLE_IDS[b], apart])


func _distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func test_old_and_unknown_ids_fall_back() -> void:
	check_eq(Styles.resolve_style(&"modern"), &"contemporary", "modern")
	check_eq(Styles.resolve_style(&"townhouse"), &"brick", "townhouse")
	check_eq(Styles.resolve_style(&"shop"), &"commercial", "shop")
	check_eq(Styles.resolve_style(&"civic"), &"civic", "a family stays itself")
	check_eq(Styles.resolve_style(&"nothing"), &"cottage", "unknown")
	check_true(Styles.style(&"nothing").is_empty(), "unknown style is empty")
	check_eq(Styles.material(&"bm_nothing"), null, "unknown material is null")
	check_eq(Styles.material_fallback(&"bm_nothing"), &"render", "unknown material falls back")
	check_eq(Styles.preview(&"nothing"), null, "unknown preview is null")
