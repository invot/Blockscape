extends "res://tests/TestCase.gd"
## HUD v2 HV2.1: the Sims-style column catalog (PROPOSAL §1, §2, §8.3). Every mode's
## tree against the §2 tables, the collapse rule on synthetic trees, community-first
## gating with its goto, search, item actions and the Settings column shape.

const MODES: Array[StringName] = [&"build", &"community", &"landscape", &"settings"]

var _drawer: FlyoutDrawer = null
var _hud: HUDRoot = null


func _empty_context() -> Dictionary:
	return {"community_count": 0, "parcel_count": 0}


func _full_context() -> Dictionary:
	return {
		"community_count": 2,
		"parcel_count": 14,
		"building_types": [&"house", &"apartment", &"shop", &"school"],
		"planner_presets": [
			{"id": &"grid", "label": "Grid", "description": "A street grid"},
			{"id": &"courts", "label": "Courts", "description": "Courts and loops"},
		],
		"community_overviews": [
			{"id": &"c1", "name": "Maple Court", "summary": "12 lots", "is_draft": false},
			{"id": &"c2", "name": "Draft", "summary": "", "is_draft": true},
		],
		"road_picker": [
			{"id": &"street", "type": "Street", "width_label": "Standard"},
			{"id": &"alley", "type": "Alley", "width_label": "Shared"},
			{"id": &"walkway", "type": "Footpath", "width_label": "Wide"},
		],
		"zones": [{"id": "residential", "count": 4, "area_m2": 2400.0}],
	}


func _ids(tree: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for category in tree:
		out.append(StringName(category["id"]))
	return out


func _labels(rows: Array) -> Array[String]:
	var out: Array[String] = []
	for row in rows:
		out.append(CatalogTree.item_label(row))
	return out


func _category(tree: Array, id: StringName) -> Dictionary:
	for category in tree:
		if StringName(category["id"]) == id:
			return category
	return {}


func _sub_labels(category: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for sub in category.get("subs", []):
		out.append(str(sub["label"]))
	return out


func _actions(rows: Array) -> Array[String]:
	var out: Array[String] = []
	for row in rows:
		out.append(str((row as Dictionary).get("action", "")))
	return out


# --- every mode against the §2 tables ---------------------------------------------

func test_build_tree() -> void:
	var tree := FlyoutContent.tree_for(&"build", _full_context())
	check_eq(_ids(tree), [&"buildings", &"design", &"props", &"fences", &"paths"] as Array[StringName], "Build: Lot designs, Build your own, Props")
	var buildings := _category(tree, &"buildings")
	check_eq(_sub_labels(buildings), ["Residential", "Commercial", "Public"] as Array[String], "Buildings subs; My designs waits for one")
	var design: Array = _category(tree, &"design")["items"]
	check_eq(_actions(design), ["launch:edit_shell", "launch:block_templates"] as Array[String], "New building and Templates open the builder")
	var residential: Array = (buildings["subs"] as Array)[0]["items"]
	check_eq(_labels(residential), ["House", "Apartment"] as Array[String], "residential types")
	check_eq(str((residential[0] as Dictionary).get("action", "")), "tool:place_building:house", "a building arms its placement tool (CR-076)")
	check_true(((residential[0] as Dictionary).get("schema", {}) as Dictionary).is_empty(), "a building tile opens no settings sheet")
	var props := _category(tree, &"props")
	check_false(_labels(props["items"]).has("Tree"), "the tree moved to Terrain > Plants")
	check_true(str((props["items"] as Array)[0]["action"]).begins_with("prop_pick:"), "props keep their action")


func test_community_tree() -> void:
	var tree := FlyoutContent.tree_for(&"community", _full_context())
	check_eq(_ids(tree), [&"plan", &"communities", &"streets", &"lots", &"zones", &"rules"] as Array[StringName], "Community categories")
	var plan := _category(tree, &"plan")
	check_eq(_sub_labels(plan), ["New", "Presets", "Drafts"] as Array[String], "Plan subs")
	var new_items: Array = (plan["subs"] as Array)[0]["items"]
	check_eq(_labels(new_items), ["Polygon", "Rectangle", "Circle"] as Array[String], "the three outline tools")
	check_eq(_actions(new_items), ["planner:new:polygon", "planner:new:rectangle", "planner:new:circle"] as Array[String], "planner:new actions")
	var presets: Array = (plan["subs"] as Array)[1]["items"]
	check_eq(_actions(presets), ["planner:preset:grid", "planner:preset:courts"] as Array[String], "one thumbnail per preset")
	check_eq(_category(tree, &"communities")["items"].size(), 1, "one card per committed community")
	check_eq(_sub_labels(_category(tree, &"streets")), ["Roads", "Alleys", "Paths"] as Array[String], "Streets subs")
	check_eq(_labels(_category(tree, &"lots")["items"]), ["Place lot", "Erase", "Lot rules"] as Array[String], "Lots")
	check_false(_ids(tree).has(&"services"), "no utilities in the catalog")
	var rules := _category(tree, &"rules")
	check_eq(_sub_labels(rules), ["Self-fill", "District"] as Array[String], "Rules subs")
	check_eq(_labels((rules["subs"] as Array)[0]["items"]),
		["Homes: On", "Shops: On", "Civic: On", "Industry: On"] as Array[String], "one switch per lot type")
	check_eq(_labels((rules["subs"] as Array)[1]["items"]),
		["Local laws", "HOA rules", "Allowed pool"] as Array[String], "district rules")


func test_free_build_still_requires_a_community() -> void:
	var context := {"free_build": true, "community_count": 0, "parcel_count": 0}
	var build := FlyoutContent.tree_for(&"build", context)
	var community := FlyoutContent.tree_for(&"community", context)
	check_false(_category(build, &"buildings")["enabled"], "cannot build on open ground")
	check_false(_category(community, &"lots")["enabled"], "lot tools require a community")


func test_terrain_tree() -> void:
	var tree := FlyoutContent.tree_for(&"landscape", _full_context())
	check_eq(_ids(tree), [&"shape", &"roads", &"paths", &"fences", &"water", &"plants"] as Array[StringName], "Terrain: Fences beside Paths")
	check_eq(str((_category(tree, &"shape")["items"] as Array)[0]["action"]), "brush:Raise", "Shape starts with the raise brush")
	check_eq(str((_category(tree, &"water")["items"] as Array)[0]["action"]), "brush:Water", "Water uses a real brush")
	check_eq(str((_category(tree, &"plants")["items"] as Array)[0]["action"]), "prop_pick:tree", "Plants holds the tree")
	var roads: Array = _category(tree, &"roads")["items"]
	check_eq(roads[0]["action"], &"launch:road_move", "move end is discoverable")
	check_eq(roads[1]["action"], &"launch:road_replace", "replace is discoverable")
	check_eq(roads[2]["action"], &"road_pick:street", "the road picker on open land")
	for category in tree:
		check_true(bool(category["enabled"]), "Terrain is never gated: %s" % category["id"])


func test_settings_tree_has_no_sub_column() -> void:
	var tree := FlyoutContent.tree_for(&"settings", _full_context())
	check_eq(_ids(tree), [&"game", &"graphics", &"sound", &"music", &"difficulty", &"controls", &"camera", &"accessibility"] as Array[StringName], "Settings categories")
	for category in tree:
		check_true((category["subs"] as Array).is_empty(), "%s goes straight to its cards" % category["id"])
	check_false((_category(tree, &"controls")["items"] as Array).is_empty(), "a read-only key map")


# --- the collapse rule ------------------------------------------------------------

func test_collapse_single_child() -> void:
	var tree := CatalogTree.normalize([
		{"id": &"a", "label": "Alpha", "subs": [{"id": &"only", "label": "Only", "items": [{"label": "x"}]}]},
		{"id": &"b", "label": "Beta", "items": [{"label": "y"}]},
	])
	check_true((tree[0]["subs"] as Array).is_empty(), "a category with one sub draws no sub column")
	check_eq(_labels(tree[0]["items"]), ["x"] as Array[String], "its items move up")


func test_collapse_repeated_label() -> void:
	var tree := CatalogTree.normalize([
		{"id": &"a", "label": "Streets", "subs": [
			{"id": &"s", "label": "Streets", "items": [{"label": "x"}]},
			{"id": &"p", "label": "Paths", "items": [{"label": "y"}]},
		]},
		{"id": &"b", "label": "Beta", "items": [{"label": "z"}]},
	])
	check_true((tree[0]["subs"] as Array).is_empty(), "a sub repeating its parent's label folds the level")
	check_eq((tree[0]["items"] as Array).size(), 2, "every item is kept")


func test_collapse_empty_category() -> void:
	var tree := CatalogTree.normalize([
		{"id": &"a", "label": "Alpha", "items": []},
		{"id": &"b", "label": "Beta", "subs": [{"id": &"e", "label": "Empty", "items": []}]},
		{"id": &"c", "label": "Gamma", "items": [{"label": "z"}]},
		{"id": &"d", "label": "Delta", "enabled": false, "disabled_reason": "Why"},
	])
	check_eq(_ids(tree), [&"c", &"d"] as Array[StringName], "empty enabled categories go; a disabled one stays")
	var single := CatalogTree.normalize([{"id": &"x", "label": "Build", "items": [{"label": "q"}]}], "Build")
	check_false(CatalogTree.shows_categories(single), "one category draws no category column")
	check_eq(str(single[0]["label"]), "", "and never repeats the mode's label")


func test_no_label_repeats_its_parent_anywhere() -> void:
	for context in [_empty_context(), _full_context()]:
		for mode in MODES:
			var tree := FlyoutContent.tree_for(mode, context)
			for pair in CatalogTree.label_pairs(tree, FlyoutContent.mode_label_for(mode)):
				if str(pair[1]) == "":
					continue
				check_ne(str(pair[1]).to_lower(), str(pair[0]).to_lower(), "%s: %s under %s" % [mode, pair[1], pair[0]])
			for category in tree:
				check_ne((category["subs"] as Array).size(), 1, "%s/%s: no single-child level" % [mode, category["id"]])


# --- gating ---------------------------------------------------------------------------

func test_gating_with_no_community() -> void:
	var community := FlyoutContent.tree_for(&"community", _empty_context())
	for category in community:
		var is_plan := StringName(category["id"]) == &"plan"
		check_eq(bool(category["enabled"]), is_plan, "%s enabled only when Plan" % category["id"])
		if not is_plan:
			check_eq(str(category["disabled_reason"]), FlyoutContent.NEED_COMMUNITY, "%s says why" % category["id"])
			check_eq(StringName(category["cta"]["action"]), FlyoutContent.GOTO_PLAN, "%s offers Plan" % category["id"])
	var build := FlyoutContent.tree_for(&"build", _empty_context())
	for category in build:
		check_false(bool(category["enabled"]), "Build is disabled as a whole")
		check_eq(str(category["disabled_reason"]), FlyoutContent.BUILD_NEEDS_COMMUNITY, "Build's line")


func test_gating_with_a_community_and_no_lots() -> void:
	var context := _full_context()
	context["parcel_count"] = 0
	for category in FlyoutContent.tree_for(&"community", context):
		check_true(bool(category["enabled"]), "community categories open once one exists")
	for category in FlyoutContent.tree_for(&"build", context):
		check_eq(str(category["disabled_reason"]), FlyoutContent.BUILD_NEEDS_LOT, "Make a lot first")
		check_eq(StringName(category["cta"]["action"]), FlyoutContent.GOTO_LOTS, "goto Community > Lots")


func test_gating_with_lots() -> void:
	for category in FlyoutContent.tree_for(&"build", _full_context()):
		check_true(bool(category["enabled"]), "Build opens once a lot exists")


# --- the drawer -------------------------------------------------------------------

func _make_drawer() -> FlyoutDrawer:
	var root := get_tree_root()
	if root == null:
		return null
	_drawer = FlyoutDrawer.new()
	root.add_child(_drawer)
	_drawer.set_panel_rect(Rect2(Vector2(300, 560), Vector2(780, 156)))
	return _drawer


func _free_drawer() -> void:
	if _drawer != null and is_instance_valid(_drawer):
		_drawer.free()
	_drawer = null


func test_the_drawer_draws_columns_and_the_cta() -> void:
	var drawer := _make_drawer()
	if drawer == null:
		return
	drawer.set_tree(FlyoutContent.tree_for(&"community", _empty_context()))
	check_true(drawer.is_category_column_visible(), "the category column shows")
	check_eq(drawer.get_active_category_id(), &"plan", "Plan, the one enabled category, is selected")
	# No presets and no drafts: New is Plan's only sub, so its level is not drawn.
	check_false(drawer.is_sub_column_visible(), "Plan with only New draws no sub column")
	check_eq(drawer.get_active_tab_id(), &"plan", "Plan holds the outline tools itself")
	check_eq(drawer.get_row_ids().size(), 3, "three outline tools")
	check_true(drawer.select_tab(&"streets"), "a disabled category still selects")
	check_true(drawer.is_cta_visible(), "its item area says why")
	check_eq(drawer.get_cta_text(), FlyoutContent.NEED_COMMUNITY, "the one line")
	check_false(drawer.is_sub_column_visible(), "no sub column for a disabled category")
	var sent: Array[StringName] = []
	drawer.action_requested.connect(func(id: StringName) -> void: sent.append(id))
	drawer.get_cta_button().pressed.emit()
	check_eq(drawer.get_active_category_id(), &"plan", "the goto selects Plan")
	check_true(sent.has(FlyoutContent.GOTO_PLAN), "and sends catalog:goto:community/plan")
	check_eq(GameState.get_mode_name(), &"community", "in Community mode")
	_free_drawer()


func test_the_goto_switches_mode() -> void:
	var drawer := _make_drawer()
	if drawer == null:
		return
	GameState.set_mode(GameState.Mode.BUILD)
	drawer.goto(FlyoutContent.GOTO_PLAN)
	check_eq(GameState.get_mode_name(), &"community", "goto switches the mode")
	check_eq(drawer.get_active_category_id(), &"plan", "and selects Plan")
	_free_drawer()


func test_a_tile_can_replace_its_own_page_during_a_click() -> void:
	var drawer := _make_drawer()
	if drawer == null:
		return
	drawer.set_tree(FlyoutContent.tree_for(&"community", _empty_context()))
	var tile := drawer._rows[0]["control"] as ToolTile
	drawer.action_requested.connect(func(_id: StringName) -> void:
		drawer.set_tree(FlyoutContent.tree_for(&"landscape", _full_context()))
	)
	tile.activate()
	check_eq(drawer.get_active_category_id(), &"shape", "the destination opens immediately")
	check_true(drawer.get_row_ids().has(&"terrain_raise"), "the new controls are ready")
	check_true(is_instance_valid(tile) and not tile.is_inside_tree() and tile.is_queued_for_deletion(),
		"the previous tile lives through its own mouse event but takes no more input")
	_free_drawer()


func test_search_filters_and_items_send_actions() -> void:
	var drawer := _make_drawer()
	if drawer == null:
		return
	drawer.set_tree(FlyoutContent.tree_for(&"community", _full_context()))
	drawer.set_search_query("circ")
	check_eq(drawer.get_visible_row_count(), 1, "search filters the item area")
	drawer.set_search_query("")
	var sent: Array[StringName] = []
	drawer.action_requested.connect(func(id: StringName) -> void: sent.append(id))
	drawer.call("_on_tile_pressed", &"new_rectangle")
	check_eq(sent, [&"planner:new:rectangle"] as Array[StringName], "an item sends its action")
	check_true(drawer.is_sub_column_visible(), "with presets, Plan has its New/Presets/Drafts column")
	drawer.select_tab(&"presets")
	check_eq(drawer.get_active_category_id(), &"plan", "a sub selects through its category")
	check_eq(drawer.get_row_ids(), [&"preset_grid", &"preset_courts"] as Array[StringName], "preset thumbnails")
	_free_drawer()


func test_settings_drawer_has_no_sub_column_and_overrides() -> void:
	var drawer := _make_drawer()
	if drawer == null:
		return
	drawer.set_tree(FlyoutContent.tree_for(&"settings", _full_context()))
	for id in [&"game", &"graphics", &"sound", &"music", &"difficulty", &"controls"]:
		drawer.select_tab(id)
		check_false(drawer.is_sub_column_visible(), "%s: no sub-category column" % id)
	var panel := Control.new()
	drawer.set_override(panel)
	check_true(drawer.has_override(), "an override is set")
	check_false(drawer.is_category_column_visible() and drawer.get_category_column().is_visible_in_tree(), "the catalog hides under it")
	drawer.clear_override()
	check_false(drawer.has_override(), "cleared")
	check_true(drawer.get_category_column().is_visible_in_tree() or not drawer.visible, "the catalog returns")
	panel.free()
	_free_drawer()


# --- a Build item arms its tool (CR-076) ------------------------------------------

func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load("res://ui/HUDRoot.tscn") as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	_hud = packed.instantiate() as HUDRoot
	root.add_child(_hud)
	_hud.layout_for_size(Vector2(1280, 720))
	return _hud


func test_sandbox_lot_editing_round_trip_inside_a_community() -> void:
	var previous := GridManager.district_settings()
	var previous_mode := GameState.mode
	GridManager.configure_district({"lot": Vector2(18, 28)})
	GameState.set_mode(GameState.Mode.BUILD)
	var packed := load("res://systems/zoning/ParcelRoot.tscn") as PackedScene
	var lane := packed.instantiate() as ParcelRoot
	get_tree_root().add_child(lane)
	var hud := _make_hud()
	var drawer := hud.get_flyout()
	var categories := drawer.get_category_column()
	check_eq(categories.get_entry_ids(), [&"buildings", &"design", &"props", &"fences", &"paths"] as Array[StringName], "lots only in Community")
	lane.parcels.enforce_communities = true
	lane.parcels.add_community(PackedVector2Array([Vector2(-90,-90), Vector2(90,-90), Vector2(90,90), Vector2(-90,90)]))
	lane.lot_tool.set_option(&"mode", "Erase")
	drawer.goto(FlyoutContent.GOTO_LOTS)
	drawer.call("_on_tile_pressed", &"lots_draw")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "shortcut enters the lot tool's authoring mode")
	check_eq(drawer.get_active_tab_id(), &"lots", "the real lot palette stays open")
	check_eq(ToolService.get_active_tool(), lane.lot_tool, "the parcel tool is armed")
	check_eq(lane.lot_tool.mode, ParcelTool.Mode.STAMP, "shortcut resets a previous destructive mode")
	check_true(drawer._hint.text.contains("drag a row"), "row gesture is discoverable")
	for row in [
		[&"lots_move", ParcelTool.Mode.MOVE], [&"lots_reshape", ParcelTool.Mode.RESHAPE],
		[&"lots_frontage", ParcelTool.Mode.FRONTAGE], [&"lots_box", ParcelTool.Mode.MARQUEE],
		[&"lots_polygon", ParcelTool.Mode.POLYGON], [&"lots_erase", ParcelTool.Mode.ERASE],
		[&"lots_draw", ParcelTool.Mode.STAMP],
	]:
		drawer.call("_on_tile_pressed", row[0])
		check_eq(lane.lot_tool.mode, row[1], "direct mode switch %s" % row[0])
		check_true(drawer.is_open(), "editing keeps the palette open")
	ToolService.set_option(&"mode", "Reshape")
	check_true(drawer._hint.text.contains("midpoint"), "hint follows the tool options dropdown")
	EventBus.parcel_changed.emit(&"parcel_test")
	hud.call("_finish_lot_refresh")
	check_eq(lane.lot_tool.mode, ParcelTool.Mode.RESHAPE, "rebuilding a tab does not reset its active tool")
	ToolService.set_option(&"depth", 35)
	ToolService.set_option(&"max_width", 21)
	drawer.call("_on_tile_pressed", &"lots_reset")
	check_eq(lane.lot_tool.mode, ParcelTool.Mode.STAMP, "reset returns to Stamp")
	check_eq(Vector2(lane.lot_tool.max_width, lane.lot_tool.depth), GridManager.lot_size, "reset restores the sandbox dimensions")
	check_eq(drawer._next_step.text, "Lot designs", "a route back to homes")
	drawer._next_step.pressed.emit()
	check_eq(GameState.mode, GameState.Mode.BUILD, "return to Build")
	check_eq(drawer.get_active_tab_id(), &"residential", "return to homes")
	check_ne(ToolService.get_active_tool(), lane.lot_tool, "lot tool disarmed")
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	drawer.select_tab(&"roads")
	check_true(drawer._next_step.visible, "Roads links directly to Lots")
	drawer._next_step.pressed.emit()
	check_eq(drawer.get_active_tab_id(), &"lots", "the shortcut opens the lot palette")
	check_ne(ToolService.get_active_tool(), lane.lot_tool, "browsing does not arm a destructive tool")
	hud.free()
	_hud = null
	lane.free()
	GridManager.configure_district(previous)
	GameState.set_mode(previous_mode)


## CR-076 (HV4.1 walkthrough step 4): a Build > Buildings item carried only a
## ConfigSchemas sheet, so the drawer asked the HUD for a settings sheet and no lane
## ever heard an action. The item must arm the placement tool for its design, the way
## a Terrain item arms the brush: one active tool, the sheet closed.
func test_a_build_item_arms_the_placement_tool() -> void:
	var hud := _make_hud()
	if hud == null:
		return
	var root := get_tree_root()
	var host := Node3D.new()
	root.add_child(host)
	var lane := BuildingRoot.new()
	host.add_child(lane)
	var drawer := hud.get_flyout()
	var context := _full_context()
	context["building_types"] = [&"stock_terrace", &"stock_corner_shop"]
	drawer.open_with(&"build")
	drawer.set_tree(FlyoutContent.tree_for(&"build", context))
	drawer.select_tab(&"buildings")
	ToolService.deactivate()
	var sent: Array[StringName] = []
	drawer.action_requested.connect(func(id: StringName) -> void: sent.append(id))
	var sheets := [0]
	drawer.config_requested.connect(func(_id: StringName, _title: String, _schema: Dictionary) -> void: sheets[0] += 1)
	check_true(drawer.get_row_ids().has(&"building:stock_terrace"), "the item is drawn")
	drawer.call("_on_tile_pressed", &"building:stock_terrace")
	check_eq(sent, [&"tool:place_building:stock_terrace"] as Array[StringName],
		"the item sends the placement action for its own design")
	check_eq(sheets[0], 0, "the item opens no settings sheet")
	check_false(hud.get_modal_host().is_open(), "no modal is up")
	var armed := ToolService.get_active_tool()
	check_true(armed != null, "the item arms a tool")
	if armed != null:
		check_eq(StringName(str(armed.get(&"tool_id"))), PlaceBuildingTool.TOOL_ID, "the placement tool is armed")
		var blueprint := armed.get(&"blueprint") as BuildingBlueprint
		check_true(blueprint != null and blueprint.id == &"stock_terrace", "armed with the item's design")
	check_eq(hud.get_tool_strip().get_active_tool_id(), PlaceBuildingTool.TOOL_ID,
		"the strip shows the armed tool, as it does in every mode")
	check_true(drawer.is_open(), "the library stays open for comparing lot designs")

	# A type with no blueprint behind it still arms the tool, on the default design.
	drawer.open_with(&"build")
	drawer.set_tree(FlyoutContent.tree_for(&"build", _full_context()))
	drawer.select_tab(&"buildings")
	drawer.call("_on_tile_pressed", &"building:house")
	var fallback := ToolService.get_active_tool()
	check_true(fallback != null and StringName(str(fallback.get(&"tool_id"))) == PlaceBuildingTool.TOOL_ID,
		"an unknown type still arms the placement tool (CR-076 fallback)")
	if fallback != null:
		var fallback_blueprint := fallback.get(&"blueprint") as BuildingBlueprint
		check_true(fallback_blueprint != null and fallback_blueprint.id == StockBlueprints.default_blueprint().id,
			"and falls back to the default design")

	ToolService.deactivate()
	lane.free()
	host.free()
	hud.free()
	_hud = null
