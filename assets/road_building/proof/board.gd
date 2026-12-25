class_name RoadArtBoard
extends SceneTree
## Disposable windowed proof. Supply the SVG folder only for the direct-import control.

const BASE := "res://assets/road_building/proof/"
const EVIDENCE := "res://agent-runs/road-building/wave-0/RB0.2.evidence/"
const POSITIONS := {
	"straight": Vector2(24, 123), "sidewalk": Vector2(258, 123),
	"shared_path": Vector2(258, 167), "curbside": Vector2(24, 232),
	"add_left": Vector2(24, 322), "end_left": Vector2(258, 322),
	"add_right": Vector2(24, 430), "end_right": Vector2(258, 430),
	"parking_conversion": Vector2(24, 580), "mixed_90": Vector2(510, 580),
	"mixed_45_left": Vector2(510, 658), "four_way": Vector2(510, 123),
	"roundabout": Vector2(1056, 123)
}


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	if DisplayServer.get_name() == "headless":
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(1650, 960)
	var args := OS.get_cmdline_user_args()
	var board := Node2D.new()
	root.add_child(board)
	var ground := ColorRect.new()
	ground.size = Vector2(1650, 960)
	ground.color = Color("253e43")
	board.add_child(ground)
	_label(board, "Streetcraft    /    Road surfaces", 24, 18, 30)
	_label(board, "01     Straight, sidewalk, path and parking strip", 24, 82)
	_label(board, "02     Add and end a lane    /    left above right", 24, 280)
	_label(board, "03     Convert parking to a travel lane", 24, 540)
	_label(board, "04     Four-way    /    offset crossings", 510, 82)
	_label(board, "05     Mixed stalls    /    90° and 45° left", 510, 540)
	_label(board, "06     Roundabout    /    painted central island", 1056, 82)
	_label(board, "07     Half scale    /    oblique projection", 24, 746)
	_label(board, "Native scale     ·     Teal shows through transparent pixels", 1056, 32)
	var samples := FileAccess.open(BASE + "samples.tsv", FileAccess.READ)
	samples.get_line()
	var files := {}
	while samples.get_position() < samples.get_length():
		var row := samples.get_csv_line("\t")
		files[row[0]] = row[1]
	for mode: String in (["baked", "direct"] if not args.is_empty() else ["baked"]):
		var page := Node2D.new()
		board.add_child(page)
		_label(page, "Godot 4.8    /    " + ("librsvg bake" if mode == "baked" else "direct SVG"), 510, 32)
		var x := 20.0
		for id: String in POSITIONS:
			var image := Image.new()
			var status := image.load(BASE + "swatches/" + id + ".png") if mode == "baked" else \
				image.load_svg_from_buffer(FileAccess.get_file_as_bytes(args[0].path_join("Standalone").path_join(files[id])))
			if status != OK:
				printerr("Cannot display ", id)
				quit(1)
				return
			image.fix_alpha_edges()
			image.generate_mipmaps()
			var tile := Sprite2D.new()
			tile.texture = ImageTexture.create_from_image(image)
			tile.centered = false
			tile.position = POSITIONS[id]
			tile.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			page.add_child(tile)
			if id in ["end_left", "end_right", "sidewalk", "curbside", "mixed_90"]:
				continue
			var far := tile.duplicate() as Sprite2D
			far.transform = Transform2D(Vector2(0.5, 0), Vector2(0.13, 0.25),
				Vector2(x, 860 - image.get_height() * 0.125))
			page.add_child(far)
			x += (image.get_width() * 0.5 + image.get_height() * 0.13) + 21
		await process_frame
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		if shot.get_size() != root.size or shot.save_png(EVIDENCE + mode + ".png") != OK:
			quit(1)
			return
		page.free()
	board.free()
	quit(0)


static func _label(parent: Node, title: String, x: int, y: int, size: int = 18) -> void:
	var label := Label.new()
	label.text = title
	label.position = Vector2(x, y)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color("ecf3eb") if size > 20 else Color("b0d8ce"))
	parent.add_child(label)
