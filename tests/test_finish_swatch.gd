extends "res://tests/TestCase.gd"
## Finish swatches in the Building Creator catalog.
##
## A Finishes tile shows a procedural thumbnail of the material instead of a
## generic droplet icon, so the player sees the finish before using it. The suite
## follows the data from FacadeCatalog through the Studio snapshot and
## CreatorCatalog.normalize() to the tile's FinishSwatch.

var _host: BuildingCreatorHudHost = null


class FakeSession:
	extends RefCounted
	signal editor_state_changed

	var snapshot: Dictionary = {}
	var requests: Array[Dictionary] = []

	func get_editor_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_editor_action(action: StringName, payload: Dictionary) -> bool:
		requests.append({"action": action, "payload": payload.duplicate(true)})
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
	var rows := CreatorCatalog.entries_for(catalog, &"finishes")
	check_eq(rows.size(), 11, "the Studio's Finishes tab lists every finish")
	for row in rows:
		check_false(bool(row["available"]), "%s is browse-only until painting lands" % str(row["id"]))
		check_false((row["swatch"] as Dictionary).is_empty(), "%s has a swatch" % str(row["id"]))
		check_true(str(row["hint"]).contains("Painting"), "%s says why it cannot be picked" % str(row["id"]))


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
					"available": false,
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
