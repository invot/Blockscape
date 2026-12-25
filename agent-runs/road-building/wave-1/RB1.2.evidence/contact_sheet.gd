extends SceneTree
## Contact sheet of final pages. Each row is a set of related keys.
const Recipes := preload("res://assets/road_building/SurfaceRecipes.gd")


func _initialize() -> void:
	var board := Image.create_empty(1120, 1260, false, Image.FORMAT_RGBA8)
	board.fill(Color("244945"))
	var rows := [
		"straight blank dashed curbside",
		"sidewalk shared_path site_path bike",
		"four_way four_way_walk roundabout roundabout_walk",
		"site_corner site_cross site_t site_end",
		"driveway driveway_one_way crossing hatch",
		"stall_90_standard stall_90_ev stall_90_accessible stall_90_accessible_ev",
		"stall_45_left_standard stall_45_left_ev stall_45_left_accessible stall_45_left_accessible_ev",
		"stall_45_right_standard stall_45_right_ev stall_45_right_accessible stall_45_right_accessible_ev",
		"mixed_90 mixed_45_left mixed_45_right aisle",
	]
	for y in rows.size():
		var x := 0
		for key in rows[y].split(" "):
			var texture: Texture2D = Recipes.resolve(key).texture
			var image := texture.get_image()
			image.clear_mipmaps()
			image.convert(Image.FORMAT_RGBA8)
			var ratio := minf(268.0 / image.get_width(), 132.0 / image.get_height())
			image.resize(roundi(image.get_width() * ratio), roundi(image.get_height() * ratio), Image.INTERPOLATE_LANCZOS)
			var offset := Vector2i(x * 280 + 140, y * 140 + 70) - image.get_size() / 2
			board.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), offset)
			x += 1
	quit(board.save_png("res://agent-runs/road-building/wave-1/RB1.2.evidence/pages.png"))
