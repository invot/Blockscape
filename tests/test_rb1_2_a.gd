extends "res://tests/TestCase.gd"
## Check the imported pages with no source art or offline tools installed.

const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")


func test_every_recipe() -> void:
	var paths := {}
	check_true(Recipes.keys().size() == 71, "production catalogue")
	for key in Recipes.keys():
		var page := Recipes.resolve(key)
		check_eq(page.key, key, "exact key " + key)
		check_eq(page.sha256.length(), 64, "source hash " + key)
		var texture: Texture2D = page.texture
		check_ne(texture, null, "imported " + key)
		if texture == null:
			continue
		var name := texture.resource_path.get_file().to_lower()
		check_false(paths.has(name), "unique " + name)
		paths[name] = true
		var image := texture.get_image()
		check_true(image.has_mipmaps(), "mipmaps " + key)
		check_true(image.get_used_rect().has_area(), "coverage " + key)
	check_eq(Recipes.resolve("unmatched").key, "asphalt", "fallback substrate")
	check_true(Recipes.resolve("unmatched").components.has("crossing"), "fallback crossing")


func _image(key: String) -> Image:
	var texture: Texture2D = Recipes.resolve(key).texture
	return texture.get_image()


func test_ports_and_taper_sides() -> void:
	check_eq(_image("one_way").get_height(), 132, "single lane without side parking")
	for middle: String in ["_", "_second_", "_two_way_"]:
		for side: String in ["left", "right"]:
			if middle == "_two_way_" and side == "left":
				continue
			var add := Recipes.resolve("add" + middle + side)
			var end := Recipes.resolve("end" + middle + side)
			var span := 44 if middle == "_" else 88
			var port := "%d %d" % [44 if side == "left" else 0, span]
			check_eq(add.left, port, "fixed opposite edge")
			check_eq(add.right, "0 %d" % (span + 44), "full width")
			check_eq(add.right, end.left, "full-width join")
			check_eq(end.right, add.left, "returns to original lane")
			for page: Dictionary in [add, end]:
				var img := _image(page.key)
				var y := 20 if side == "left" else img.get_height() - 20
				var x := 2 if page.key.begins_with("add") else img.get_width() - 3
				check_true(img.get_pixel(x, y).a < 0.01, "taper clipped " + page.key)
				check_true(img.get_pixel(img.get_width() - 1 - x, y).a > 0.99, "wide port " + page.key)
	for side: String in ["left", "right"]:
		var conversion := Recipes.resolve("conversion_" + side)
		check_eq(conversion.left, "0.0 144", "two parking strips")
		check_eq(conversion.right, "6.0 132", "three travel lanes, narrower overall")


func test_layers() -> void:
	for key: String in ["roundabout", "four_way"]:
		var road := _image(key)
		var walk := _image(key + "_walk")
		var overlap := 0
		var count := 0
		for y in range(0, road.get_height(), 8):
			for x in range(0, road.get_width(), 8):
				if walk.get_pixel(x, y).a > 0.5:
					count += 1
					if road.get_pixel(x, y).a > 0.5:
						overlap += 1
		check_eq(overlap, 0, "disjoint masks")
		check_true(count > 100, "pavement retained")
		check_eq(road.get_pixel(0, 0).a, 0.0, "junction corners")
		if key == "roundabout":
			check_eq(road.get_pixel(852, 852).a, 0.0, "open island")
			check_eq(walk.get_pixel(852, 852).a, 0.0, "walk clear of island")
			check_true(road.get_pixel(1152, 852).a > 0.99, "ring retained")
	var path := _image("site_corner")
	check_eq(path.get_pixel(1, 1).a, 0.0, "lawn removed")
	check_true(path.get_pixel(132, 132).a > 0.99, "paving retained")
	var zebra := _image("crossing")
	check_eq(zebra.get_pixel(66, 5).a, 0.0, "no second asphalt sheet")
	check_true(zebra.get_pixel(66, 18).r > 0.8, "white crossing")
	var curb := _image("curbside")
	for x: int in [56, 166]:
		check_true(curb.get_pixel(3 * x, 42).r > 0.8, "bay boundary")
	check_true(curb.get_pixel(330, 42).r < 0.5, "bay open")
	for key: String in ["dash_white", "dash_yellow"]:
		var dash := _image(key)
		for x in range(0, 660, 165):
			check_true(dash.get_pixel(x + 20, 3).a > 0.99, "paint")
			check_eq(dash.get_pixel(x + 100, 3).a, 0.0, "gap")
			check_true(dash.get_pixel(x + 66, 3).r > 0.7, "extruded RGB past alpha")


func _mip(key: String, level: int) -> Image:
	var image := _image(key)
	var start := image.get_mipmap_offset(level)
	var end := image.get_mipmap_offset(level + 1)
	return Image.create_from_data(image.get_width() >> level, image.get_height() >> level,
		false, image.get_format(), image.get_data().slice(start, end))


func test_distant_symbols() -> void:
	for orientation: String in ["90", "45_left", "45_right"]:
		for kind: String in ["standard", "ev", "accessible", "accessible_ev"]:
			var key := "stall_" + orientation + "_" + kind
			var img := _mip(key, 3)
			var green := 0
			var blue := 0
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					if c.g - c.r > 0.16:
						if c.b > c.g:
							blue += 1
						else:
							green += 1
			check_eq(green > 2, kind.contains("ev"), "EV at eighth scale " + key)
			check_eq(blue > 2, kind.contains("accessible"), "access at eighth scale " + key)
	for key in Recipes.keys():
		if key.begins_with("arrow_"):
			var glyph := _mip(key, 2)
			check_true(glyph.get_used_rect().has_area(), "quarter scale " + key)
			check_eq(glyph.get_pixel(0, 0).a, 0.0, "no background " + key)
