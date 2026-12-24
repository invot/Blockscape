class_name RoadArtInventory
extends SceneTree
## Offline only. Compare paired SVG documents before emitting one row per piece.

const BASE := "res://assets/road_building/proof/"
const SUPPORT := ["Library.svg", "textures.svg"]
const OTHER := ["Bike", "Bus", "Car", "Double Track", "Light Rail Car", "Pedestrian",
	"Pickup Truck", "Signs", "Single Track", "Trees"]


static func inspect(bytes: PackedByteArray) -> Dictionary:
	var parser := XMLParser.new()
	if parser.open_buffer(bytes) != OK:
		return {}
	var info := {}
	var paint: Array[String] = []
	var dependencies: Array[String] = []
	var patterns: Array[String] = []
	var status := parser.read()
	while status == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT:
			var tag := parser.get_node_name()
			if tag == "svg":
				for attr: String in ["width", "height", "viewBox", "data-l", "data-r", "data-t", "data-b"]:
					info[attr] = parser.get_named_attribute_value_safe(attr)
			elif tag == "pattern":
				patterns.append(parser.get_named_attribute_value_safe("id"))
			else:
				for attr: String in ["fill", "stroke"]:
					var value := parser.get_named_attribute_value_safe(attr)
					if not value.begins_with("url("):
						continue
					var ref := value.get_slice(")", 0).trim_prefix("url(")
					var key := ref.get_slice("#", 1)
					if not paint.has(key):
						paint.append(key)
					var dep := ref.get_slice("#", 0)
					if not dep.is_empty() and not dependencies.has(dep):
						dependencies.append(dep)
		status = parser.read()
	if status != ERR_FILE_EOF or info.is_empty():
		return {}
	paint.sort()
	info.paint = ",".join(paint)
	info.external = ",".join(dependencies)
	info.patterns = patterns
	return info


static func _family(title: String) -> String:
	if OTHER.has(title):
		return "unrelated"
	for prefix: String in ["Parking", "Site", "Sidewalk", "Shared Use Path"]:
		if title.begins_with(prefix):
			return prefix.to_snake_case()
	for part: String in ["Intersection", "Roundabout", "Overlay", "Arrows"]:
		if title.contains(part):
			return part.to_lower()
	if title.contains(" to ") or title.contains("Transition"):
		return "transition"
	if title.contains("Lane"):
		return "road"
	return "marking"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not DirAccess.dir_exists_absolute(args[0]):
		printerr("Supply the SVG package directory after --")
		quit(1)
		return
	quit(0 if _inventory(args[0]) else 1)


func _inventory(folder: String) -> bool:
	var used := {}
	var samples := FileAccess.open(BASE + "samples.tsv", FileAccess.READ)
	samples.get_line()
	while samples.get_position() < samples.get_length():
		var sample := samples.get_csv_line("\t")
		used[sample[1]] = sample[0]
	var definitions := FileAccess.get_file_as_string(folder.path_join("textures.svg"))
	var shared: Array = inspect(definitions.to_utf8_buffer()).patterns
	var lines := PackedStringArray([
		"source\tfamily\tusage\twidth\theight\tviewBox\tleft\tright\ttop\tbottom\tpaint\troot_external\tinline_patterns\tmissing_shared\troot_sha256\tstandalone_sha256"
	])
	var comparisons := PackedStringArray(["id\tscale\tengine_error\tmean_rgb_delta\tmean_alpha_delta\tdirect_crop_colors\treference_crop_colors"])
	var paired := 0
	var standalone := folder.path_join("Standalone")
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".svg"):
			continue
		var primary := folder.path_join(file)
		var source := FileAccess.get_file_as_bytes(primary)
		var root_doc := inspect(source)
		if root_doc.is_empty():
			printerr("Invalid root XML ", file)
			return false
		var family := "support"
		var usage := "supporting"
		var second_hash := "-"
		var patterns: Array = root_doc.patterns
		var missing := PackedStringArray()
		if not SUPPORT.has(file):
			var second := standalone.path_join(file)
			var bytes := FileAccess.get_file_as_bytes(second)
			var embedded := inspect(bytes)
			# Compare bodies separately. The package contains several generations of defs.
			var expected := source.get_string_from_utf8().replace("textures.svg#", "#")
			var actual := bytes.get_string_from_utf8()
			actual = actual.get_slice("<defs>", 0) + actual.get_slice("</defs>", 1)
			if embedded.is_empty() or actual != expected:
				printerr("Package mismatch ", file)
				return false
			if not embedded.external.is_empty() or embedded.paint != root_doc.paint:
				printerr("Unexpected paint dependency ", file)
				return false
			patterns = embedded.patterns
			for key in str(embedded.paint).split(",", false):
				if not shared.has(key):
					missing.append(key)
				if not patterns.has(key):
					printerr("Missing pattern ", file, " ", key)
					return false
			paired += 1
			second_hash = FileAccess.get_sha256(second)
			family = _family(file.get_basename())
			usage = "unrelated" if family == "unrelated" else "alternate"
			if used.has(file):
				usage = "used"
				_compare(used[file], bytes, comparisons)
		var row := PackedStringArray([file, family, usage])
		for key: String in ["width", "height", "viewBox", "data-l", "data-r", "data-t", "data-b", "paint", "external"]:
			row.append(root_doc[key])
		row.append_array([",".join(patterns), ",".join(missing), FileAccess.get_sha256(primary), second_hash])
		lines.append("\t".join(row))
	var count := 0
	for file in DirAccess.get_files_at(standalone):
		if file.ends_with(".svg"):
			count += 1
	if paired != count or paired != 538 or lines.size() != 541 or comparisons.size() != used.size() * 2 + 1:
		printerr("Incomplete package or missing samples")
		return false
	return _write(BASE + "inventory.tsv", lines) and _write(
		"res://agent-runs/road-building/wave-0/RB0.2.evidence/comparison.tsv", comparisons
	)


static func _write(path: String, lines: PackedStringArray) -> bool:
	var output := FileAccess.open(path, FileAccess.WRITE)
	if output == null:
		return false
	output.store_string("\n".join(lines) + "\n")
	return output.get_error() == OK


static func _compare(id: String, svg: PackedByteArray, rows: PackedStringArray) -> void:
	var reference := Image.load_from_file(BASE + "swatches/" + id + ".png")
	for scale: float in [1.0, 0.5]:
		var direct := Image.new()
		var error := direct.load_svg_from_buffer(svg, scale)
		if error != OK:
			rows.append("%s\t%s\t%s\t-\t-\t-\t-" % [id, scale, error_string(error)])
			continue
		if direct.get_size() != reference.get_size():
			reference.resize(direct.get_width(), direct.get_height(), Image.INTERPOLATE_LANCZOS)
		var rgb := 0
		var alpha := 0
		for y in direct.get_height():
			for x in direct.get_width():
				var a := direct.get_pixel(x, y)
				var b := reference.get_pixel(x, y)
				rgb += absi(a.r8 - b.r8) + absi(a.g8 - b.g8) + absi(a.b8 - b.b8)
				alpha += absi(a.a8 - b.a8)
		var area := float(direct.get_width() * direct.get_height())
		var crop := id in ["straight", "sidewalk"]
		rows.append("%s\t%s\tOK\t%.4f\t%.4f\t%s\t%s" % [id, scale, rgb / (3 * area),
			alpha / area, colors(direct, scale) if crop else "-", colors(reference, scale) if crop else "-"])


static func colors(image: Image, scale: float) -> int:
	var seen := {}
	for y in range(int(4 * scale), int(20 * scale)):
		for x in range(int(44 * scale)):
			seen[image.get_pixel(x, y)] = true
	return seen.size()
