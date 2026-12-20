extends "res://tests/TestCase.gd"
## Finish swatches and paint colours in the Building Creator catalog.
##
## A Finishes tile shows a procedural thumbnail of the material instead of a
## generic droplet icon, so the player sees the finish before using it. The suite
## follows the data from FacadeCatalog through the Studio snapshot and
## CreatorCatalog.normalize() to the tile's FinishSwatch.
##
## The paint palette groups named colours by family (greys white to black, then
## reds, blues, ...). Picking one is a Studio tool option, and every finish
## thumbnail previews it on the finish's paint slot.

const FAMILIES: Array[StringName] = [
	&"greys", &"reds", &"oranges", &"yellows", &"greens", &"blues", &"purples", &"browns",
]

var _host: BuildingCreatorHudHost = null
var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


class FakeSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
		match action:
			&"select_tab":
				snapshot["tab_id"] = payload.get("tab_id", snapshot.get("tab_id", &"structure"))
			&"select_paint_color":
				snapshot["paint_color"] = {"id": payload.get("color_id", &"natural")}
			_:
				return true
		editor_state_changed.emit()
		return true


func test_every_finish_row_carries_a_drawable_swatch() -> void:
	var rows := FacadeCatalog.tool_rows(FacadeCatalog.TAB_FINISHES)
	check_eq(rows.size(), 11, "every finish is a catalog row")
	for row in rows:
		var id := str(row["id"])
		check_true(Color.html_is_valid(str(row.get("swatch", ""))), "%s has a swatch colour" % id)
		check_true(Color.html_is_valid(str(row.get("trim_swatch", ""))), "%s has a trim colour" % id)
		check_true(float(row.get("pattern_scale_m", 0.0)) > 0.0, "%s has a pattern module" % id)
		var pattern := StringName(str(row.get("pattern", "")))
		# Index 0 is the flat fallback: a catalog pattern the shader does not
		# know would silently draw as a plain colour.
		check_true(FinishSwatch.pattern_index(pattern) > 0, "%s draws its %s pattern" % [id, pattern])


func test_normalize_keeps_the_swatch() -> void:
	var rows := CreatorCatalog.normalize([
		{
			"id": &"masonry_brick",
			"label": "Brick",
			"swatch": "#b2705a",
			"trim_swatch": "#e6dccd",
			"pattern": &"running_bond",
			"pattern_scale_m": 0.225,
			"metallic": 0.0,
			"roughness": 0.88,
		},
		{"id": &"wall", "label": "Wall", "icon": &"ti-square"},
		{"id": &"bad", "swatch": "not a colour"},
		{"id": &"plain", "swatch": "#336699"},
	])
	check_eq(rows.size(), 4, "every row normalizes")
	var brick: Dictionary = rows[0]["swatch"]
	check_eq(brick["color"], Color("#b2705a"), "the field colour parses")
	check_eq(brick["trim"], Color("#e6dccd"), "the trim colour parses")
	check_eq(brick["pattern"], &"running_bond", "the pattern id survives")
	check_almost(float(brick["scale_m"]), 0.225, 0.0001, "the module size survives")
	check_almost(float(brick["roughness"]), 0.88, 0.0001, "the roughness survives")
	check_true((rows[1]["swatch"] as Dictionary).is_empty(), "a tool row has no swatch")
	check_true((rows[2]["swatch"] as Dictionary).is_empty(), "an unparseable colour has no swatch")
	var plain: Dictionary = rows[3]["swatch"]
	check_eq(plain["pattern"], &"flat", "no pattern draws flat")
	check_eq(plain["trim"], Color("#336699").lightened(0.35), "no trim derives a lighter joint")


func test_studio_publishes_finishes_as_browse_only() -> void:
	var catalog := BuildingStudio.StudioSession.catalog()
	var raw_rows: Array = catalog[&"finishes"]
	check_eq(raw_rows.size(), 11, "the Studio's static catalog lists every finish")
	for raw in raw_rows:
		var row: Dictionary = raw
		check_false(bool(row.get("available", true)), "%s is browse-only in the legacy catalog" % str(row["id"]))
		check_true(str(row.get("swatch", "")).length() > 0, "%s has a swatch" % str(row["id"]))
	# UX2.5: a disconnected (browse-only) row is hidden from the HUD catalog.
	var rows := CreatorCatalog.entries_for(catalog, &"finishes")
	check_eq(rows.size(), 0, "browse-only finishes are hidden from the HUD")


func test_a_finish_tile_draws_its_swatch_instead_of_an_icon() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	_host = BuildingCreatorHudHost.new()
	_host.name = "BuildingCreatorHud"
	root.add_child(_host)
	_host.get_hud().layout_for_size(Vector2(1280, 720))

	var fake := FakeSession.new()
	fake.snapshot = {
		"session_mode": &"studio",
		"tab_id": &"finishes",
		"tool_id": &"",
		"story_id": &"story_a",
		"stories": [{"id": &"story_a", "label": "1", "height_m": 2.8}],
		"selection": {},
		"catalog": {
			&"finishes": [
				{
					"id": &"masonry_brick",
					"label": "Brick",
					"icon": &"ti-droplet",
					"swatch": "#b2705a",
					"trim_swatch": "#e6dccd",
					"pattern": &"running_bond",
					"pattern_scale_m": 0.225,
				},
				{"id": &"eyedropper", "label": "Eyedropper", "icon": &"ti-droplet"},
			],
		},
		"issues": [],
		"estimated_cents": 0,
	}
	check_true(_host.bind_session(fake), "the session binds")
	var hud := _host.get_hud()
	hud.select_tab(&"finishes")
	var brick := hud.get_tool_tile(&"masonry_brick")
	check_true(brick != null, "the Brick tile exists")
	if brick != null:
		check_true(brick.has_swatch(), "the Brick tile has a swatch")
		check_false(brick.is_icon_visible(), "the droplet icon is hidden")
		var view := brick.get_swatch_view()
		check_true(view != null and view.visible, "the swatch is shown")
		if view != null:
			check_eq(view.get_pattern_index(), FinishSwatch.pattern_index(&"running_bond"), "it draws running bond")
			check_eq(view.get_field_color(), Color("#b2705a"), "in the brick colour")
			check_true(view.size.x > float(Tokens.TOOL_TILE_ICON), "wider than an icon slot")
			check_true(view.position.y + view.size.y < brick.size.y, "the label still fits below it")
	var tool := hud.get_tool_tile(&"eyedropper")
	check_true(tool != null, "the plain tool tile exists")
	if tool != null:
		check_false(tool.has_swatch(), "a tool without a swatch keeps no swatch")
		check_true(tool.is_icon_visible(), "and keeps its icon")
	_free_host()


func _reset() -> void:
	_free_host()
	var leftover := BuildingCreatorHudHost.find_registered()
	if leftover != null and is_instance_valid(leftover):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, leftover)
		leftover.visible = false
		if not leftover.is_queued_for_deletion():
			leftover.free()


func _free_host() -> void:
	if _host != null and is_instance_valid(_host):
		ServiceLocator.unregister(BuildingCreatorHudHost.SERVICE_KEY, _host)
		_host.free()
	_host = null


# --- paint palette -----------------------------------------------------------


func test_the_palette_groups_named_colours_by_family() -> void:
	var categories := PaintPalette.categories()
	var ids: Array[StringName] = []
	for category in categories:
		ids.append(StringName(category["id"]))
	check_eq(ids, FAMILIES, "the families, in reading order")
	var seen_ids: Dictionary = {}
	var seen_names: Dictionary = {}
	for category in categories:
		var family := str(category["id"])
		var colors: Array = category["colors"]
		check_eq(colors.size(), 10 if family == "greys" else 8, "%s has its colour count" % family)
		var previous := 2.0
		for raw in colors:
			var row: Dictionary = raw
			var color_name := str(row["name"])
			check_true(Color.html_is_valid(str(row["hex"])), "%s has a hex" % color_name)
			check_true(color_name.length() > 0 and color_name.length() <= 16, "%s fits a chip" % color_name)
			check_false(seen_names.has(color_name), "%s is a unique name" % color_name)
			check_false(seen_ids.has(row["id"]), "%s is a unique id" % color_name)
			seen_names[color_name] = true
			seen_ids[row["id"]] = true
			var lum := Color(str(row["hex"])).get_luminance()
			check_true(lum < previous, "%s runs light to dark" % color_name)
			previous = lum
	var greys: Array = categories[0]["colors"]
	check_true(Color(str(greys[0]["hex"])).get_luminance() > 0.9, "greys start at a white")
	check_true(Color(str(greys[greys.size() - 1]["hex"])).get_luminance() < 0.2, "and end near black")
	check_eq(PaintPalette.color_count(), 66, "66 named colours")
	check_true(PaintPalette.has_color(PaintPalette.NATURAL), "natural is a valid pick")
	check_false(PaintPalette.has_color(&"no_such_paint"), "an unknown id is not")
	var barn := PaintPalette.color(&"barn_red")
	check_eq(barn["name"], "Barn Red", "a colour has its paint name")
	check_eq(barn["category"], &"reds", "and its family")


func test_curtain_walls_take_paint_on_their_frame() -> void:
	for row in FacadeCatalog.tool_rows(FacadeCatalog.TAB_FINISHES):
		var want := &"trim" if str(row["family"]) == "curtain_wall" else &"wall_field"
		check_eq(StringName(row["paint_slot"]), want, "%s paints its %s" % [str(row["id"]), want])


func test_the_studio_keeps_the_paint_pick_as_a_tool_option() -> void:
	Ids.restore(_ids_baseline)
	var session := BuildingStudio.StudioSession.new(null)
	var before := session.get_editor_snapshot()
	check_false((before["paint_palette"] as Dictionary).is_empty(), "the snapshot publishes the palette")
	check_eq(StringName(before["paint_color"]["id"]), &"natural", "a new session paints nothing")
	var undo_before := bool(before["can_undo"])
	var dirty_before := bool(before["dirty"])

	check_true(session.request_editor_action(&"select_paint_color", {"color_id": &"barn_red"}), "a palette colour is taken")
	var after := session.get_editor_snapshot()
	check_eq(StringName(after["paint_color"]["id"]), &"barn_red", "the pick is published")
	check_eq(str(after["paint_color"]["name"]), "Barn Red", "with its paint name")
	check_eq(bool(after["can_undo"]), undo_before, "a paint pick is not an undo step")
	check_eq(bool(after["dirty"]), dirty_before, "and does not dirty the draft")

	check_false(session.request_editor_action(&"select_paint_color", {"color_id": &"neon_glow"}), "an unknown colour is refused")
	check_eq(session.paint_color_id, &"barn_red", "and the pick is kept")
	check_true(session.request_editor_action(&"select_paint_color", {"color_id": &"natural"}), "natural clears the pick")
	check_eq(StringName(session.get_editor_snapshot()["paint_color"]["id"]), &"natural", "back to natural")


func test_the_hud_palette_parser_is_tolerant() -> void:
	check_true(CreatorPalette.normalize(null).is_empty(), "no palette is {}")
	check_true(CreatorPalette.normalize({"categories": "nope"}).is_empty(), "a malformed palette is {}")
	var palette := CreatorPalette.normalize({
		"categories": [
			{"id": &"reds", "label": "Reds", "colors": [
				{"id": &"barn_red", "name": "Barn Red", "hex": "#a94a3f"},
				{"id": &"barn_red", "name": "Duplicate", "hex": "#000000"},
				{"id": &"broken", "name": "Broken", "hex": "zz"},
			]},
			{"id": &"empty", "label": "Empty", "colors": []},
			"not a family",
		],
	})
	var families: Array = palette["categories"]
	check_eq(families.size(), 1, "empty and malformed families are dropped")
	check_eq((families[0]["colors"] as Array).size(), 1, "duplicate and unparseable colours are skipped")
	var pick := CreatorPalette.selection(palette, {"id": &"barn_red"})
	check_eq(pick["color"], Color("#a94a3f"), "a known pick carries its colour")
	check_eq(pick["category"], &"reds", "and its family")
	check_eq(CreatorPalette.selection(palette, {"id": &"gone"})["id"], &"natural", "an unknown pick reads as natural")
	var swatch := {"color": Color.WHITE, "trim": Color.GRAY, "paint_slot": &"wall_field"}
	check_eq(CreatorPalette.painted_swatch(swatch, Color.RED)["color"], Color.RED, "paint lands on the wall field")
	swatch["paint_slot"] = &"trim"
	var framed := CreatorPalette.painted_swatch(swatch, Color.RED)
	check_eq(framed["trim"], Color.RED, "or on the frame for a curtain wall")
	check_eq(framed["color"], Color.WHITE, "leaving the glass alone")


func test_picking_a_paint_colour_repaints_every_finish_thumbnail() -> void:
	_reset()
	var root := get_tree_root()
	check_true(root != null, "live tree")
	if root == null:
		return
	_host = BuildingCreatorHudHost.new()
	_host.name = "BuildingCreatorHud"
	root.add_child(_host)
	_host.get_hud().layout_for_size(Vector2(1280, 720))

	var fake := FakeSession.new()
	fake.snapshot = {
		"session_mode": &"studio",
		"tab_id": &"structure",
		"tool_id": &"",
		"story_id": &"story_a",
		"stories": [{"id": &"story_a", "label": "1", "height_m": 2.8}],
		"selection": {},
		"catalog": {&"finishes": FacadeModule.tool_rows(FacadeModule.TAB_FINISHES)},
		"issues": [],
		"estimated_cents": 0,
		"paint_palette": PaintPalette.snapshot(),
		"paint_color": PaintPalette.selection(PaintPalette.NATURAL),
	}
	check_true(_host.bind_session(fake), "the session binds")
	var hud := _host.get_hud()
	var picker := hud.get_paint_picker()
	check_false(picker.visible, "the paint section is hidden off the Finishes tab")
	hud.select_tab(&"finishes")
	check_true(picker.visible, "and shown on it")
	check_eq(picker.get_category_ids(), FAMILIES, "every family has a chip")
	check_eq(picker.get_readout_text(), "Natural finish", "natural reads as such")
	check_true(picker.get_natural_button().button_pressed, "and its chip is marked")
	var natural_brick := hud.get_tool_tile(&"masonry_brick").get_swatch_view().get_field_color()
	check_eq(natural_brick, Color("#b2705a"), "a natural brick is brick red")

	var sent := fake.requests.size()
	picker.get_category_button(&"blues").pressed.emit()
	check_eq(picker.get_category(), &"blues", "a family chip browses that family")
	check_eq(fake.requests.size(), sent, "browsing sends nothing")
	check_true(picker.get_color_button(&"delft_tile") != null, "the family's colours are listed by name")
	check_eq(picker.get_color_button(&"delft_tile").text, "Delft Tile", "with their paint names")

	picker.get_color_button(&"delft_tile").pressed.emit()
	check_eq(fake.requests.back()["action"], &"select_paint_color", "a colour chip sends the paint pick")
	check_eq(fake.requests.back()["payload"]["color_id"], &"delft_tile", "naming the colour")
	var delft := Color(str(PaintPalette.color(&"delft_tile")["hex"]))
	check_eq(picker.get_selected_id(), &"delft_tile", "the session's pick is marked")
	check_eq(picker.get_readout_text(), "Delft Tile · Blues", "and read out with its family")
	check_true(picker.get_color_button(&"delft_tile").button_pressed, "its chip is pressed")
	check_eq(hud.get_tool_tile(&"masonry_brick").get_swatch_view().get_field_color(), delft, "brick previews the paint")
	check_eq(hud.get_tool_tile(&"siding_lap").get_swatch_view().get_field_color(), delft, "so does siding")
	var curtain := hud.get_tool_tile(&"curtain_glass").get_swatch_view()
	check_eq(curtain.get_trim_color(), delft, "a curtain wall previews it on the frame")
	check_eq(curtain.get_field_color(), Color("#9fc3d8"), "and keeps its glass")
	check_eq(curtain.get_pattern_index(), FinishSwatch.pattern_index(&"unitised_grid"), "patterns are untouched")

	picker.get_category_button(&"greys").pressed.emit()
	check_eq(picker.get_selected_id(), &"delft_tile", "browsing another family keeps the pick")
	picker.get_natural_button().pressed.emit()
	check_eq(fake.requests.back()["payload"]["color_id"], &"natural", "natural clears the pick")
	check_eq(hud.get_tool_tile(&"masonry_brick").get_swatch_view().get_field_color(), natural_brick, "brick is brick again")

	hud.select_tab(&"structure")
	check_false(picker.visible, "the paint section leaves with the Finishes tab")
	_free_host()
