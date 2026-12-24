extends "res://tests/TestCase.gd"
## Portable proof. No original artwork, desktop folder or local converter required.

const BASE := "res://assets/road_building/proof/"
const Inventory := preload("res://assets/road_building/proof/inventory.gd")


func test_package_formats() -> void:
	var geometry := '<svg width="8" height="5" viewBox="0 0 8 5" data-t="2 3">'
	var body := '<rect fill="url(textures.svg#paving) #ababab"/></svg>'
	var linked := Inventory.inspect((geometry + body).to_utf8_buffer())
	var inline := Inventory.inspect((geometry + '<defs><pattern id="paving"/></defs>'
			+ body.replace("textures.svg#", "#")).to_utf8_buffer())
	check_eq(linked.external, "textures.svg", "shared paint server")
	check_eq(inline.external, "", "self-contained")
	check_eq(inline.patterns, ["paving"], "local paint server")
	check_eq(linked.paint, inline.paint, "same paint")
	check_eq(inline["data-t"], "2 3", "offset and span")
	check_eq(inline["data-b"], "", "absent port is not a zero-width port")
	check_eq(Inventory.inspect("<svg/>".to_utf8_buffer())["data-r"], "", "no inferred road")


func test_inventory_and_samples() -> void:
	var table := FileAccess.open(BASE + "inventory.tsv", FileAccess.READ)
	check_ne(table, null, "paired inventory")
	if table == null:
		return
	var names := {}
	var selected := {}
	var counts := [0, 0, 0, 0, 0]
	var missing := 0
	table.get_line()
	while table.get_position() < table.get_length():
		var row := table.get_csv_line("\t")
		check_eq(row.size(), 16, "complete inventory row")
		if row.size() != 16:
			continue
		var file := row[0]
		check_false(names.has(file), file + " is unique")
		names[file] = true
		check_true(row[14].length() == 64 and row[14].is_valid_hex_number(), file + " root digest")
		if row[2] == "supporting":
			check_true(file in ["Library.svg", "textures.svg"], file)
			continue
		check_true(row[15].length() == 64 and row[15].is_valid_hex_number(), file + " inline digest")
		check_eq(row[11], "textures.svg", file + " linked package")
		check_eq(row[5], "0 0 %s %s" % [row[3], row[4]], file + " viewBox")
		var ports := 0
		for port in row.slice(6, 10):
			if not port.is_empty():
				var tuple := port.split_floats(" ", false)
				check_true(tuple.size() == 2 and tuple[1] > 0, file + " port")
				ports += 1
		counts[ports] += 1
		var patterns := row[12].split(",")
		for paint in row[10].split(",", false):
			check_true(patterns.has(paint), file + " resolves " + paint)
		if not row[13].is_empty():
			missing += 1
		if row[2] == "used":
			selected[file] = row
	check_eq(names.size(), 540, "538 pieces plus both support files")
	check_eq(counts, [139, 2, 349, 16, 32], "pieces with 0 to 4 ports")
	check_eq(missing, 9, "known stale root references")
	check_eq(selected["2×2 Intersection.svg"].slice(6, 10),
		PackedStringArray(["159 88", "159 88", "219 88", "219 88"]), "off-center junction")
	check_eq(selected["Parking - 90 deg - Mixed row.svg"].slice(6, 10),
		PackedStringArray(["", "", "", ""]), "stalls have no connectors")

	var samples := FileAccess.open(BASE + "samples.tsv", FileAccess.READ)
	var ids := {}
	samples.get_line()
	while samples.get_position() < samples.get_length():
		var sample := samples.get_csv_line("\t")
		var id := sample[0]
		check_false(ids.has(id), id + " unique")
		ids[id] = true
		check_true(selected.has(sample[1]), id + " joins to one source")
		if not selected.has(sample[1]):
			continue
		var source: PackedStringArray = selected[sample[1]]
		selected.erase(sample[1])
		var image := _read(id)
		check_eq(image.get_size(), Vector2i(int(source[3]), int(source[4])), id + " native size")
		check_eq(sample[8], "rotate", id + " no mirroring")
		check_eq(int(sample[5]), 220 if id in ["straight", "curbside", "shared_path", "sidewalk"] else 0, id)
	check_eq(ids.size(), 13, "all proof specimens")
	check_true(selected.is_empty(), "no orphaned selections")


func test_paint_and_alpha() -> void:
	var road := _read("straight")
	check_eq(road.get_pixel(4, 8).to_html(), "424143ff", "asphalt")
	for y in [41, 46]:
		check_true(road.get_pixel(10, y).g8 >= 195, "double yellow")
	check_true(road.get_pixel(10, 44).g8 < 80, "gap between strokes")
	check_true(road.get_pixel(10, 1).b8 > 235, "white edge")
	check_true(_read("shared_path").get_pixel(10, 22).g8 > 190, "path centerline")
	var paving := _read("sidewalk")
	check_eq(paving.get_pixel(4, 8).to_html(), "d1baa3ff", "warm paving")
	for scale: float in [1.0, 0.5]:
		for image: Image in [road, paving]:
			if scale < 1:
				image.resize(int(image.get_width() * scale), int(image.get_height() * scale), Image.INTERPOLATE_LANCZOS)
			check_true(Inventory.colors(image, scale) >= 4, "grain survives at scale %s" % scale)
	for id: String in ["add_left", "end_left", "add_right", "end_right"]:
		var tile := _read(id)
		var x := 1 if id.begins_with("add") else 218
		var y := 8 if id.ends_with("left") else 80
		check_eq(tile.get_pixel(x, y).a8, 0, id + " cutaway")
		check_eq(tile.get_pixel(219 - x, y).a8, 255, id + " widened end")
		check_eq(tile.get_pixel(x, 87 - y).a8, 255, id + " fixed edge")
	var conversion := _read("parking_conversion")
	for y in [2, 141]:
		check_eq(conversion.get_pixel(1, y).a8, 255, "parking end covers both sides")
		check_eq(conversion.get_pixel(218, y).a8, 0, "three lanes inset on both sides")
	for x in [55, 165]:
		check_true(_read("curbside").get_pixel(x, 12).r8 > 235, "bay alignment")
	var junction := _read("four_way")
	check_eq(junction.get_pixel(0, 0).a8, 0, "transparent corner")
	check_true(junction.get_pixel(222, 121).r8 > 230, "zebra")
	check_true(junction.get_pixel(234, 121).r8 < 90, "zebra gap")
	var ring := _read("roundabout")
	check_eq(ring.get_pixel(284, 284).to_html(), "5a6541ff", "supplied median is painted")
	check_eq(ring.get_pixel(0, 0).a8, 0, "outside the ring")
	for id: String in ["mixed_90", "mixed_45_left"]:
		var stalls := _read(id)
		var green := 0
		var blue := 0
		for y in stalls.get_height():
			for x in stalls.get_width():
				var color := stalls.get_pixel(x, y)
				green += int(color.g8 > color.r8 + 70 and color.g8 > color.b8)
				blue += int(color.b8 > color.r8 + 100)
		check_true(green > 400 and blue > 300, id + " EV and accessibility marks")


func _read(id: String) -> Image:
	var image := Image.new()
	check_eq(image.load(BASE + "swatches/" + id + ".png"), OK, "load " + id)
	return image
