extends "res://tests/TestCase.gd"
## BC2.1 — the Studio integration: draft, structure tool, assembly, save/reopen
## and the clock/HUD lifecycle.
##
## The session tests drive BuildingStudio.StudioSession directly: it is the same
## object the HUD binds and the view drives, so the headless suite exercises the
## real entry point minus the camera. The lifecycle test opens the real scene.
##
## Acceptance covered: two blocks plus a wall make one closed story; a block moves
## and resizes; a fence and a half wall are authoring data that never close the
## exterior; a story duplicates up to 20; save/reopen keeps every component id;
## cancel restores the clock and the district HUD; stock and user shells open.

const STUDIO_SCENE := "res://systems/building_editor/BuildingStudio.tscn"

var _ids_baseline: Dictionary = {}


func run_all() -> Dictionary:
	_ids_baseline = Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(_ids_baseline)
	return result


# --- fixtures ----------------------------------------------------------------


func _new_session(source: BuildingBlueprint = null) -> BuildingStudio.StudioSession:
	Ids.restore(_ids_baseline)
	return BuildingStudio.StudioSession.new(source)


func _draw_block(session: BuildingStudio.StudioSession, a: Vector2, b: Vector2) -> bool:
	session.tool.set_tool(&"block")
	if not session.tool.begin(a, {}):
		return false
	session.tool.update(b)
	return session.tool.end()


func _draw_run(session: BuildingStudio.StudioSession, kind: StringName, a: Vector2, b: Vector2) -> bool:
	session.tool.set_tool(kind)
	if not session.tool.begin(a, {}):
		return false
	session.tool.update(b)
	return session.tool.end()


func _story(session: BuildingStudio.StudioSession) -> Dictionary:
	return session.draft.get_story(session.active_story_id())


func _compile(session: BuildingStudio.StudioSession) -> Dictionary:
	return ExteriorShapeKernel.compile(ExteriorAssembly.story_sources(_story(session)))


func _unique_blueprint_id(tag: String) -> StringName:
	return StringName("bp_%s_%d" % [tag, OS.get_process_id()])


# --- default tool and blank start --------------------------------------------


func test_studio_starts_blank_with_the_block_tool() -> void:
	var session := _new_session()
	check_eq(session.get_tool_id(), StudioStructureTool.TOOL_BLOCK, "the Block tool is selected")
	check_eq(session.draft.get_story_count(), 1, "a blank Studio has one story")
	check_eq(session.draft.get_blocks(session.active_story_id()).size(), 0, "no block is authored")
	check_eq(session.draft.get_components(session.active_story_id()).size(), 0, "no run is authored")
	check_true(session.blueprint != null, "the blank session still has a blueprint")
	check_eq(session.blueprint.floors.size(), 1, "the blank blueprint has one empty floor")
	check_false(session.can_save(), "an empty story is not saveable")
	check_true(session.blocking_reason().contains("closed exterior"), "the reason names the closed exterior")

	var snapshot := session.get_editor_snapshot()
	check_eq(snapshot["session_mode"], &"studio", "the snapshot is a Studio session")
	check_eq(snapshot["tool_id"], &"block", "the snapshot names the Block tool")
	check_true(snapshot.has("stories") and (snapshot["stories"] as Array).size() == 1, "one story row is published")
	check_eq(int(snapshot["estimated_cents"]), 0, "a blank shell costs nothing")
	check_false(snapshot["can_undo"], "a fresh session has no undo")
	var catalog: Dictionary = snapshot["catalog"]
	var tools := CreatorCatalog.entries_for(catalog, &"structure")
	# The snapshot's `catalog` is the integrated catalog: BC2.1's five structure
	# tools stay first and the Wave 3 descriptors follow (BC4.1 fix). The static
	# BC2.1 `catalog()` keeps its five-row shape; test_bc41_tools pins that.
	check_true(tools.size() >= 5, "the structure tab exposes the five BC2.1 tools")
	var ids: Array[StringName] = []
	for row in tools:
		ids.append(StringName(row["id"]))
	for expected in [&"block", &"wall", &"half_wall", &"fence", &"select"]:
		check_true(ids.has(expected), "the catalog lists %s" % expected)
	check_true(CreatorCatalog.entries_for(catalog, &"roofs").size() > 0,
		"the Wave 3 tabs carry their descriptors")


func test_blank_stories_and_a_wall_make_a_closed_shell() -> void:
	var session := _new_session()
	session.tool.set_snap_step(0.25)
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the first block is drawn")
	check_true(_draw_block(session, Vector2(6, 0), Vector2(12, 4)), "the second block is drawn")
	check_true(_draw_run(session, &"wall", Vector2(0, 4), Vector2(12, 4)), "a full wall is drawn on the shared edge")
	check_eq(_story(session)["blocks"].size(), 2, "both blocks are on the story")
	check_eq(_story(session)["components"].size(), 1, "the wall is a standalone run")

	var compiled := _compile(session)
	check_true(compiled["is_closed"], "the two blocks close the story")
	check_eq((compiled["components"] as Array).size(), 1, "the union is one component")
	check_almost(float(compiled["area"]), 48.0, 0.0001, "12 x 4 m is 48 m²")
	var summary: Dictionary = compiled["source_summary"]
	var wall_row: Dictionary = summary.get(StringName(_story(session)["components"][0]["component_id"]), {})
	check_true(bool(wall_row.get("on_envelope", false)), "the coincident wall is attributed to the envelope")
	check_almost(float(wall_row.get("exterior_length", 0.0)), 12.0, 0.0001, "the wall is not buried")

	var result := ExteriorAssembly.assemble(session.value())
	check_false(bool(result["blocking"]), "the assembled shell has no blocking issue")
	check_true(bool(result["can_save"]), "a closed shell can save")
	check_true(int(result["estimated_cents"]) > 0, "a closed shell has a price")
	check_eq((result["blueprint"] as BuildingBlueprint).floors[0].walls.size(), 4, "four exterior walls cover the union")


# --- move and resize ---------------------------------------------------------


func test_a_block_moves_and_resizes_through_the_handles() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the block is drawn")
	var story_id := session.active_story_id()
	var block_id := StringName(session.draft.get_blocks(story_id)[0]["block_id"])
	session.draft.select_object(&"block", block_id, story_id)
	var entries := session.history.get_undo_count()
	var before: Rect2 = session.draft.get_block(story_id, block_id)["rect"]

	var centre := before.get_center()
	var move_pick := StudioSelection.pick(_story(session), centre, block_id)
	check_eq(move_pick["kind"], StudioSelection.KIND_BLOCK, "a press in the middle picks the block")
	check_true(session.tool.begin(centre, move_pick), "the move gesture opens")
	session.tool.update(centre + Vector2(2, 1))
	check_true(session.tool.end(), "the move commits")
	check_eq(session.history.get_undo_count(), entries + 1, "one move is one undo entry")
	var moved: Rect2 = session.draft.get_block(story_id, block_id)["rect"]
	check_eq(moved.position, Vector2(2, 1), "the block moved by the drag delta")
	check_eq(moved.size, before.size, "the move keeps the size")

	var east := Vector2(moved.end.x, moved.get_center().y)
	var handle_pick := StudioSelection.pick(_story(session), east, block_id)
	check_eq(handle_pick["kind"], StudioSelection.KIND_HANDLE, "the east edge picks a resize handle")
	check_eq(int(handle_pick["handle"]), StudioSelection.Handle.EAST, "the handle is the east edge")
	check_true(session.tool.begin(east, handle_pick), "the resize gesture opens")
	session.tool.update(Vector2(12, east.y))
	check_true(session.tool.end(), "the resize commits")
	check_eq(session.history.get_undo_count(), entries + 2, "one resize is one undo entry")
	var resized: Rect2 = session.draft.get_block(story_id, block_id)["rect"]
	check_eq(resized.size.x, 10.0, "the east edge moved to x = 12")
	check_eq(resized.position.y, 1.0, "the other edges stayed put")

	check_true(session.history.undo(), "the resize undoes")
	var undone: Rect2 = session.draft.get_block(story_id, block_id)["rect"]
	check_eq(undone.size, before.size, "undo restores the pre-resize size")


func test_a_cancelled_drag_records_nothing() -> void:
	var session := _new_session()
	var story_id := session.active_story_id()
	check_true(session.tool.begin(Vector2(0, 0), {}), "the draw opens")
	session.tool.update(Vector2(5, 5))
	check_true(session.tool.cancel(), "the draw cancels")
	check_eq(session.draft.get_blocks(story_id).size(), 0, "no block was committed")
	check_eq(session.history.get_undo_count(), 0, "cancel records nothing")

	check_true(session.tool.begin(Vector2(0, 0), {}), "a second draw opens")
	session.tool.update(Vector2(0.1, 0.1))
	check_false(session.tool.end(), "a degenerate drag is refused")
	check_eq(session.draft.get_blocks(story_id).size(), 0, "the degenerate block is not stored")


# --- fences and half walls ---------------------------------------------------


func test_fences_and_half_walls_are_kept_but_never_close() -> void:
	var session := _new_session()
	check_true(_draw_run(session, &"fence", Vector2(0, 0), Vector2(6, 0)), "a fence is drawn")
	check_true(_draw_run(session, &"half_wall", Vector2(6, 0), Vector2(6, 4)), "a half wall is drawn")
	var compiled := _compile(session)
	check_eq((compiled["decorations"] as Array).size(), 2, "both runs are decorations")
	check_false(compiled["has_envelope"], "a fence and a half wall never close an exterior")
	check_false(compiled["is_closed"], "the story is still open")

	var result := ExteriorAssembly.assemble(session.value())
	check_true(bool(result["blocking"]), "an open story blocks save")
	check_false(bool(result["can_save"]), "an open story cannot save")
	check_true((result["stories"] as Array).size() == 1, "the open story stays in the preview")
	var authoring: Dictionary = result["authoring"]
	var authored_story: Dictionary = (authoring["stories"] as Array)[0]
	var authored_components: Array = authored_story["components"]
	check_eq(authored_components.size(), 2, "both runs are kept as authoring data")
	check_eq(str(authored_components[0]["kind"]), "fence", "the fence kind is kept")
	check_eq(str(authored_components[1]["kind"]), "half_wall", "the half wall kind is kept")

	# Open runs are priced at the wall rate, so the estimate is not silent about them:
	# 6 m x 1.8 m fence and 4 m x 1.1 m half wall, x0.95 render facade (a blank
	# design starts in plaster since the 2026-12-10 UX pass), to the cent.
	var breakdown: Dictionary = result["breakdown"]
	var items: Array = breakdown["items"]
	check_eq(items.size(), 2, "the open story quotes two run lines and no shell line")
	check_eq(_line_cents(items, &"fences"), 189_800, "the fence line uses the wall rate")
	check_eq(_line_cents(items, &"half_walls"), 77_300, "the half wall line uses the wall rate")
	check_eq(int(breakdown["total_cents"]), 267_100, "the lines sum to the total")
	check_eq(int(result["estimated_cents"]), 267_100, "the estimate is the priced runs")
	check_eq(session.estimated_cents, 267_100, "the session estimate reflects the runs")
	check_false(_has_line(items, &"open_walls"), "a fence and a half wall add no open wall line")

	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "a block is added")
	check_false(bool(ExteriorAssembly.assemble(session.value())["blocking"]), "the closed story now saves")
	check_true(session.can_save(), "the session agrees")


# --- stories -----------------------------------------------------------------


func test_story_duplication_reaches_twenty_and_refuses_twenty_one() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the source story has a block")
	for index in 19:
		check_true(session.duplicate_story(), "duplicate %d records" % (index + 2))
	check_eq(session.draft.get_story_count(), 20, "twenty stories are allowed")
	check_eq(session.blueprint.floors.size(), 20, "the blueprint has twenty floors")
	check_false(session.duplicate_story(), "the 21st story is refused")
	check_eq(session.draft.get_story_count(), 20, "the limit holds")

	var rows := session.story_rows()
	check_eq(rows.size(), 20, "twenty rows are published to the HUD")
	check_eq(rows[0]["label"], "Story 1", "the first row is labelled")
	check_true(float(rows[19]["elevation"]) > 0.0, "the top story reports its elevation")
	var second := session.draft.get_stories()[1]
	check_eq((second["blocks"] as Array).size(), 1, "the duplicate copied the block")
	check_true(session.history.undo(), "the last duplicate undoes")

	check_true(session.add_floor(BuildingStudio.DEFAULT_NEW_FLOOR_HEIGHT), "add floor records")
	var added: Dictionary = session.active_story_row()
	check_almost(float(added["height"]), BuildingStudio.DEFAULT_NEW_FLOOR_HEIGHT, 0.001, "a new story is 3 m")
	check_eq((added["blocks"] as Array).size(), 0, "add floor does not copy massing")
	check_eq(session.blueprint.floors.size(), session.draft.get_story_count(), "floors follow stories")
	check_true(session.remove_story(), "a story can be removed")
	check_eq(session.draft.get_story_count(), 19, "the removal took effect")


# --- save and reopen ---------------------------------------------------------


func test_save_and_reopen_preserve_component_ids() -> void:
	var session := _new_session()
	session.tool.set_snap_step(0.25)
	check_true(_draw_block(session, Vector2(0, 0), Vector2(8, 6)), "the shell block is drawn")
	check_true(_draw_run(session, &"fence", Vector2(0, 6), Vector2(8, 6)), "a fence is drawn")
	check_true(_draw_run(session, &"half_wall", Vector2(8, 0), Vector2(8, 6)), "a half wall is drawn")
	check_true(session.can_save(), "the block closes the story")
	check_true(session.save_to_library(), "the shell saves to the library")
	var blueprint_id := session.blueprint.id
	check_false(String(blueprint_id).is_empty(), "the saved shell has an id")

	var story_id := session.active_story_id()
	var block_id := StringName(session.draft.get_blocks(story_id)[0]["block_id"])
	var components := session.draft.get_components(story_id)
	check_eq(components.size(), 2, "both runs are authored")
	var fence_id := StringName(components[0]["component_id"])
	var half_id := StringName(components[1]["component_id"])
	check_false(session.history.is_dirty(), "a save marks the session clean")

	var loaded := BlueprintLibrary.load_blueprint(blueprint_id)
	check_true(loaded != null, "the saved shell loads back")
	BlueprintLibrary.delete_user(blueprint_id)
	if loaded == null:
		return
	check_true(loaded.has_authoring(), "the saved shell carries authoring data")
	check_eq(loaded.authoring.get("version", 0), BuildingBlueprint.AUTHORING_VERSION, "the authoring version is explicit")

	var reopened := _new_session(loaded)
	check_eq(reopened.active_story_id(), story_id, "the story id survived")
	check_eq(StringName(reopened.draft.get_blocks(story_id)[0]["block_id"]), block_id, "the block id survived")
	var reopened_components := reopened.draft.get_components(story_id)
	check_eq(reopened_components.size(), 2, "both runs came back")
	var reopened_ids: Array[StringName] = []
	for row in reopened_components:
		reopened_ids.append(StringName(row["component_id"]))
	check_true(reopened_ids.has(fence_id), "the fence id survived")
	check_true(reopened_ids.has(half_id), "the half wall id survived")
	check_false(reopened.history.is_dirty(), "a reopened shell is clean")
	check_true(reopened.estimated_cents > 0, "the reopened shell still prices")
	check_eq(reopened.estimated_cents, loaded.calculate_base_cost(), "the reopened price is the resource price")
	check_true(reopened.estimated_cents > BuildingCosts.calculate(reopened.blueprint),
		"the reopened price includes the fence and the half wall")


## BC4.3 handoff: loose legacy props (awning, HVAC) are pass-through data, not
## Studio controls. A geometry edit reprojects the shell, so the session must
## hand its independent copy of the original rows to every rebuild, undo, redo
## and save. The reopened shell keeps both rows and their price.
func test_loose_props_survive_a_studio_geometry_edit_and_reopen() -> void:
	# Author a shell through the real session, then attach the legacy props and
	# save it: this is the blueprint the Studio receives with props on it.
	var seed := _new_session()
	check_true(_draw_block(seed, Vector2(0, 0), Vector2(8, 6)), "the prop fixture shell is drawn")
	check_true(seed.save_to_library(), "the prop fixture shell saves")
	var blueprint_id := seed.blueprint.id
	# Work on the saved shell in memory. Loading it here would put the file in
	# Godot's resource cache, and the final load would return that stale copy.
	var authored := seed.blueprint.duplicate_blueprint()
	check_true(authored.has_authoring(), "the authored fixture carries authoring data")
	authored.props.append({
		"prop_id": "awning",
		"xform": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 3.0, 2.8, 0.8],
	})
	authored.props.append({
		"prop_id": "hvac",
		"xform": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, -2.0, 3.2, 1.4],
	})
	check_eq(BlueprintLibrary.save_user(authored), OK, "the authored shell saves with both props")
	check_eq(authored.props.size(), 2, "the authored shell carries both props")
	if authored.props.size() != 2:
		BlueprintLibrary.delete_user(blueprint_id)
		return
	var expected_x := float((authored.props[0] as Dictionary)["xform"][9])

	var session := _new_session(authored)
	var session_props: Array = session.value().get("props", [])
	check_eq(session_props.size(), 2, "the reopened session carries both props")
	if session_props.size() != 2:
		BlueprintLibrary.delete_user(blueprint_id)
		return

	# The session owns an independent copy: mutating the opened shell afterwards
	# must not change the rows the next rebuild will use.
	var opened_xform: Array = (authored.props[0] as Dictionary)["xform"]
	opened_xform[9] = 999.0
	session_props = session.value().get("props", [])
	check_almost(float((session_props[0] as Dictionary)["xform"][9]), expected_x, 0.0001,
		"the session props are independent copies")

	# A geometry edit reprojects the whole shell. The rows and their charge stay.
	var entries := session.history.get_undo_count()
	check_true(_draw_block(session, Vector2(20, 20), Vector2(26, 24)), "a geometry edit lands")
	check_eq(session.history.get_undo_count(), entries + 1, "the edit is one undo entry")
	check_eq(session.blueprint.props.size(), 2, "the reprojected shell keeps both props")
	var without_props := session.blueprint.duplicate_blueprint()
	without_props.props.clear()
	var charge := session.estimated_cents - without_props.calculate_base_cost()
	# The prop line follows the facade multiplier; a blank design is render (x0.95).
	check_almost(float(charge), 150_100.0, 100.0,
		"the edit still bills both props once (delta %d)" % charge)

	check_true(session.history.undo(), "the geometry edit undoes")
	check_eq(session.blueprint.props.size(), 2, "undo keeps both props")
	check_true(session.history.redo(), "the geometry edit redoes")
	check_eq(session.blueprint.props.size(), 2, "redo keeps both props")

	check_true(session.save_to_library(), "the edited prop shell saves")
	var saved := BlueprintLibrary.load_blueprint(session.blueprint.id)
	check_true(saved != null, "the edited shell loads")
	if saved != null:
		check_eq(saved.props.size(), 2, "the save keeps both props")
		check_eq(saved.calculate_base_cost(), session.estimated_cents,
			"the saved price includes both props")
		var reopened := _new_session(saved)
		check_eq((reopened.value().get("props", []) as Array).size(), 2,
			"a reopened session keeps both props")
		check_eq(reopened.estimated_cents, saved.calculate_base_cost(),
			"the reopened price includes both props")
	BlueprintLibrary.delete_user(blueprint_id)


func test_legacy_and_stock_blueprints_open_and_keep_their_price() -> void:
	var stock := StockBlueprints.default_blueprint()
	check_true(stock != null, "the stock terrace exists")
	if stock == null:
		return
	var stock_cost := stock.calculate_base_cost()
	var session := _new_session(stock)
	check_true(session.blueprint != null, "a stock shell opens")
	check_eq(session.blueprint.floors.size(), stock.floors.size(), "one floor per storey")
	check_eq(session.estimated_cents, stock_cost, "the opened price is the stock price")
	check_eq(session.draft.get_story_count(), stock.floors.size(), "the draft mirrors every storey")
	check_true(session.draft.get_blocks(session.active_story_id()).size() > 0, "a legacy storey becomes an editable block")
	check_true(session.blueprint != stock, "the edit copy is a duplicate")

	# A legacy blueprint with openings keeps them until a structure edit.
	var legacy := _legacy_box_blueprint()
	var legacy_price := legacy.calculate_base_cost()
	var legacy_session := _new_session(legacy)
	check_eq(legacy_session.estimated_cents, legacy_price, "the legacy price is preserved on open")
	check_eq(legacy_session.blueprint.floors[0].walls[0].openings.size(), 1, "the legacy opening is still there")

	check_true(_draw_block(legacy_session, Vector2(20, 20), Vector2(26, 24)), "a second block is drawn")
	var carried := 0
	for wall in legacy_session.blueprint.floors[0].walls:
		carried += wall.openings.size()
	check_true(carried >= 1, "a rebuild keeps the opening on an unchanged wall")

	var empty_blueprint := BuildingBlueprint.new()
	var empty_floor := FloorData.new()
	empty_blueprint.floors.append(empty_floor)
	empty_blueprint.rebuild_slabs()
	check_eq(empty_blueprint.floors.size(), 1, "the empty fixture has one floor")
	var reopened_blank := _new_session(empty_blueprint)
	check_eq(reopened_blank.draft.get_story_count(), 1, "a blueprint with no authoring opens one story")


func test_blueprint_authoring_survives_dict_and_json() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the block is drawn")
	check_true(_draw_run(session, &"fence", Vector2(0, 4), Vector2(6, 4)), "the fence is drawn")
	var blueprint := ExteriorAssembly.assemble(session.value())["blueprint"] as BuildingBlueprint
	check_true(blueprint.validate(), "the assembled blueprint validates")

	var dict := blueprint.to_dict()
	check_eq(int(dict["save_version"]), BuildingBlueprint.SAVE_VERSION, "the save version is current")
	check_true(dict.has("authoring"), "the dict carries the authoring section")
	var from_dict := BuildingBlueprint.from_dict(dict)
	check_true(from_dict != null, "the dict round-trips")
	if from_dict != null:
		check_true(from_dict.has_authoring(), "the round-trip keeps authoring")
		check_eq(from_dict.authoring["stories"].size(), 1, "one authored story survives")

	var text := blueprint.to_json()
	check_false(text.is_empty(), "a valid shell exports JSON")
	var from_json := BuildingBlueprint.from_json(text)
	check_true(from_json != null, "the JSON round-trips")
	if from_json != null:
		var story: Dictionary = (from_json.authoring["stories"] as Array)[0]
		var component: Dictionary = (story["components"] as Array)[0]
		check_eq(str(component["kind"]), "fence", "the JSON keeps the component kind")
		check_true(str(component["component_id"]).length() > 0, "the JSON keeps the component id")

	var legacy := _legacy_box_blueprint().to_dict()
	legacy.erase("authoring")
	legacy["save_version"] = 1
	var legacy_loaded := BuildingBlueprint.from_dict(legacy)
	check_true(legacy_loaded != null, "a v1 blueprint without authoring still loads")
	if legacy_loaded != null:
		check_false(legacy_loaded.has_authoring(), "a v1 blueprint reports no authoring")


# --- lots, snapping, guides --------------------------------------------------


func test_lot_presets_snap_and_guides() -> void:
	var presets := ExteriorAssembly.lot_presets()
	check_eq(presets.size(), 7, "seven lot presets")
	var ids: Dictionary = {}
	for row in presets:
		ids[StringName(row["id"])] = true
		check_true(float(row["width_m"]) > 0.0, "%s has a metric width" % row["label"])
	check_eq(ids.size(), 7, "every preset id is unique")
	var largest: Dictionary = ExteriorAssembly.lot_preset(&"lot_200x250")
	check_almost(float(largest["width_m"]), 60.96, 0.001, "200 ft is 60.96 m")
	check_almost(float(largest["depth_m"]), 76.2, 0.001, "250 ft is 76.2 m")
	var bounds: Rect2 = largest["bounds"]
	check_almost(bounds.get_center().x, 0.0, 0.0001, "the lot is centred in plan x")
	check_almost(bounds.size.x, 60.96, 0.001, "the bounds carry the physical lot size")

	var session := _new_session()
	check_true(session.set_lot(&"lot_40x100"), "a preset is selectable")
	check_eq(session.lot_id, &"lot_40x100", "the lot id is the session value")
	check_false(session.set_lot(&"lot_missing"), "an unknown lot is refused")

	check_true(session.tool.set_snap_step(0.25), "the structural step is accepted")
	check_false(session.tool.set_snap_step(0.3), "an unpublished step is refused")
	check_eq(session.tool.snap_point(Vector2(1.1, 2.2)), Vector2(1.0, 2.25), "a point snaps to 0.25 m")
	check_true(session.tool.set_snap_step(1.0), "the visible step is accepted")
	check_eq(session.tool.snap_point(Vector2(1.4, 2.6)), Vector2(1.0, 3.0), "a point snaps to 1 m")

	check_true(session.tool.set_snap_step(0.25), "the structural step is set for the run")
	check_true(session.tool.set_tool(&"wall"), "the wall tool is selected")
	check_true(session.tool.begin(Vector2(0, 0), {}), "a wall gesture opens")
	session.tool.update(Vector2(5, 0.4))
	var preview := session.tool.get_preview()
	check_true(bool(preview["valid"]), "the near-axis run is valid")
	var run_end: Vector2 = preview["b"]
	check_almost(run_end.y, 0.0, 0.0001, "a run within 10 degrees locks to the axis")
	check_true(session.tool.get_guides().size() >= 1, "the gesture publishes guides")
	session.tool.cancel()
	check_eq(session.tool.get_guides().size(), 0, "cancel clears the guides")

	check_true(session.tool.begin(Vector2(0, 0), {}), "a diagonal gesture opens")
	session.tool.update(Vector2(4, 4))
	var diagonal: Vector2 = session.tool.get_preview()["b"]
	check_almost(diagonal.x, 4.0, 0.0001, "a 45-degree drag keeps its length")
	session.tool.cancel()


func test_selection_describes_a_block_for_the_context_panel() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the block is drawn")
	var story_id := session.active_story_id()
	var block_id := StringName(session.draft.get_blocks(story_id)[0]["block_id"])
	session.draft.select_object(&"block", block_id, story_id)
	var described := StudioSelection.describe(session.draft, session.draft.get_selection())
	check_eq(described["kind"], &"block", "the selection describes a block")
	check_eq(described["label"], "Block", "the label is in words")
	check_eq((described["rows"] as Array).size(), 3, "size, corner and story rows")
	check_eq((described["rows"] as Array)[0]["label"], "Size", "the first row is the size")

	var snapshot := session.get_editor_snapshot()
	var selection: Dictionary = snapshot["selection"]
	check_eq(selection["id"], block_id, "the HUD snapshot carries the selection id")
	check_true((selection["rows"] as Array).size() == 3, "the HUD snapshot carries the rows")


# --- clock and HUD lifecycle -------------------------------------------------


func test_opening_and_closing_restores_the_clock_and_the_district_hud() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var fake_main := Control.new()
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	fake_main.add_child(hud)
	hud.owner = fake_main
	hud.unique_name_in_owner = true
	root.add_child(fake_main)
	var previous_scene := tree.current_scene
	tree.current_scene = fake_main

	var packed := load(STUDIO_SCENE) as PackedScene
	check_true(packed != null, "the Studio scene loads")
	if packed == null:
		tree.current_scene = previous_scene
		fake_main.free()
		return
	var studio := packed.instantiate() as BuildingStudio
	check_true(studio != null, "the scene has the BuildingStudio script")
	if studio == null:
		tree.current_scene = previous_scene
		fake_main.free()
		return
	root.add_child(studio)
	check_false(studio.is_open(), "the studio starts closed")

	var speed_before := GameClock.get_speed_index()
	studio.open(null)
	check_true(studio.is_open(), "a blank Studio opens")
	check_eq(GameClock.get_speed_index(), 0, "the clock pauses")
	check_false(hud.visible, "the district HUD is hidden")
	check_true(studio.get_blueprint() != null, "the blank Studio has a blueprint")
	check_false(studio.get_cost_text().is_empty(), "the cost counter is filled")
	var model := studio.get_node_or_null("ViewportHost/StudioViewport/StudioWorld/ModelRoot")
	check_true(model != null, "the model root exists")
	if model != null:
		check_eq(model.get_child_count(), 1, "one story mesh is shown for a blank story")

	var live := studio.get_session()
	check_true(live != null, "the Studio exposes its session")
	if live != null:
		check_true(live.tool.begin(Vector2(0, 0), {}), "a draw opens in the view session")
		live.tool.update(Vector2(6, 4))
		check_true(live.tool.cancel(), "the draw cancels")
		check_eq(live.draft.get_blocks(live.active_story_id()).size(), 0, "cancel left no block")

	studio.close()
	check_false(studio.is_open(), "close closes the Studio")
	check_true(hud.visible, "the district HUD comes back")
	check_eq(GameClock.get_speed_index(), speed_before, "the clock speed is restored")
	check_eq(studio.get_blueprint(), null, "a closed Studio holds no draft")

	studio.free()
	tree.current_scene = previous_scene
	fake_main.free()
	check_true(true, "the lifecycle test finished without a leaked session")


# --- authoring settings and the discard check --------------------------------


func test_authoring_settings_are_reversible_and_mark_dirty() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(10, 8)), "the shell block is drawn")
	check_true(session.can_save(), "the shell is saveable")
	check_true(session.save_to_library(), "the first save writes the shell")
	BlueprintLibrary.delete_user(session.blueprint.id)
	check_false(session.history.is_dirty(), "a save marks the session clean")

	var saved_cost := session.estimated_cents
	var saved_facade := session.facade
	check_eq(saved_facade, &"render", "a blank design starts in plaster (render)")
	var entries := session.history.get_undo_count()

	check_true(session.set_facade(&"brick"), "the facade changes")
	check_eq(session.facade, &"brick", "the facade value is the accepted one")
	check_true(session.history.is_dirty(), "a facade change marks the session dirty")
	check_eq(session.history.get_undo_count(), entries + 1, "one facade change is one undo entry")
	check_true(session.estimated_cents > saved_cost, "brick costs more than render")
	check_eq(session.estimated_cents, session.blueprint.calculate_base_cost(), "the estimate follows the shell")
	var brick_cost := session.estimated_cents

	check_true(session.history.undo(), "the facade change undoes")
	check_eq(session.facade, saved_facade, "undo restores the exact facade")
	check_eq(session.estimated_cents, saved_cost, "undo restores the exact estimate")
	check_eq(session.options()["facade"], String(saved_facade), "the saved options carry the restored facade")
	check_false(session.history.is_dirty(), "undo back to the saved state is clean")

	check_true(session.history.redo(), "the facade change redoes")
	check_eq(session.facade, &"brick", "redo re-applies the facade")
	check_eq(session.estimated_cents, brick_cost, "redo restores the edited estimate")
	check_true(session.history.is_dirty(), "redo is dirty again")
	check_true(session.history.undo(), "the redo is undone for the next case")

	var thickness := session.wall_thickness
	check_true(session.set_wall_thickness(0.35), "the wall thickness changes")
	check_almost(session.wall_thickness, 0.35, 0.0001, "the thickness value is the accepted one")
	check_true(session.history.is_dirty(), "a thickness change marks the session dirty")
	check_eq(session.history.get_undo_count(), entries + 1, "one thickness change is one undo entry")
	check_true(session.history.undo(), "the thickness change undoes")
	check_almost(session.wall_thickness, thickness, 0.0001, "undo restores the exact thickness")

	check_true(session.set_roof(BuildingBlueprint.RoofType.HIP), "the roof changes")
	check_eq(session.roof_type, BuildingBlueprint.RoofType.HIP, "the roof value is the accepted one")
	check_true(session.history.is_dirty(), "a roof change marks the session dirty")
	check_eq(session.options()["roof"], "HIP", "the saved options carry the new roof")
	check_true(session.history.undo(), "the roof change undoes")
	check_eq(session.roof_type, BuildingBlueprint.RoofType.FLAT, "undo restores the flat roof")
	check_eq(session.options()["roof"], "FLAT", "the saved options carry the flat roof")

	var lot := session.lot_id
	check_true(session.set_lot(&"lot_40x100"), "the lot changes")
	check_eq(session.lot_id, &"lot_40x100", "the lot value is the accepted one")
	check_true(session.history.is_dirty(), "a lot change marks the session dirty")
	check_eq(session.options()["lot_id"], "lot_40x100", "the saved options carry the lot")
	check_true(session.history.undo(), "the lot change undoes")
	check_eq(session.lot_id, lot, "undo restores the exact lot")
	check_false(session.history.is_dirty(), "the session is back to its saved state")


func test_a_slider_drag_merges_into_one_undo_entry() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(10, 8)), "the shell block is drawn")
	check_true(session.save_to_library(), "the shell saves")
	BlueprintLibrary.delete_user(session.blueprint.id)
	var entries := session.history.get_undo_count()

	for step in 5:
		check_true(session.set_wall_thickness(0.22 + float(step) * 0.01), "slider step %d is accepted" % (step + 1))
	check_eq(session.history.get_undo_count(), entries + 1, "a slider drag is one undo entry")
	check_true(session.history.undo(), "the drag undoes")
	check_almost(session.wall_thickness, ExteriorAssembly.DEFAULT_WALL_THICKNESS, 0.0001, "undo restores the pre-drag thickness")
	check_false(session.history.is_dirty(), "the undo is clean again")


func test_a_setting_edit_after_undo_truncates_the_redo_branch() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(10, 8)), "the shell block is drawn")
	check_true(session.set_facade(&"render"), "the facade changes")
	check_true(session.set_wall_thickness(0.3), "the thickness changes")
	check_true(session.history.undo(), "the thickness change undoes")
	check_true(session.history.can_redo(), "a redo is ready")

	check_true(session.set_roof(BuildingBlueprint.RoofType.HIP), "a different setting changes after the undo")
	check_false(session.history.can_redo(), "a different setting truncates the redo branch")
	check_true(session.history.undo(), "the roof change undoes")
	check_true(session.set_facade(&"timber"), "the same setting changes after the undo")
	check_false(session.history.can_redo(), "the same setting truncates the redo branch too")
	check_true(session.history.undo(), "the facade change undoes")
	check_eq(session.facade, &"render", "undo steps back one facade change, not two")


func test_view_controls_stay_out_of_the_draft_history() -> void:
	var session := _new_session()
	check_true(_draw_block(session, Vector2(0, 0), Vector2(6, 4)), "the block is drawn")
	check_true(session.save_to_library(), "the shell saves")
	BlueprintLibrary.delete_user(session.blueprint.id)
	var entries := session.history.get_undo_count()
	var snap := session.tool.get_snap_step()

	session.set_isolated(true)
	check_true(session.isolated, "isolation is on")
	check_true(session.tool.set_snap_step(1.0), "the snap step changes")
	check_eq(session.history.get_undo_count(), entries, "view controls record no undo entry")
	check_false(session.history.is_dirty(), "view controls do not dirty the draft")
	session.set_isolated(false)
	check_true(session.tool.set_snap_step(snap), "the snap step goes back")


func test_the_discard_check_sees_an_authoring_setting() -> void:
	var root := get_tree_root()
	var tree := Engine.get_main_loop() as SceneTree
	if root == null or tree == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var fake_main := Control.new()
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	fake_main.add_child(hud)
	hud.owner = fake_main
	hud.unique_name_in_owner = true
	root.add_child(fake_main)
	var previous_scene := tree.current_scene
	tree.current_scene = fake_main

	var packed := load(STUDIO_SCENE) as PackedScene
	if packed == null:
		check_true(false, "the Studio scene loads")
		tree.current_scene = previous_scene
		fake_main.free()
		return
	var studio := packed.instantiate() as BuildingStudio
	root.add_child(studio)
	studio.open(null)
	var live := studio.get_session()
	check_true(live != null, "the real Studio has a session")
	if live == null:
		studio.free()
		tree.current_scene = previous_scene
		fake_main.free()
		return

	check_true(_draw_block(live, Vector2(0, 0), Vector2(8, 6)), "a block is drawn")
	check_true(live.save_to_library(), "the drawn shell saves")
	BlueprintLibrary.delete_user(live.blueprint.id)
	check_false(live.history.is_dirty(), "the save leaves the session clean")

	check_true(live.set_roof(BuildingBlueprint.RoofType.HIP), "the roof changes after the save")
	studio.request_close()
	check_true(studio.is_open(), "the discard check keeps a changed session open")
	check_true(live.history.is_dirty(), "the setting change is what the check saw")
	studio.close()
	check_false(studio.is_open(), "the session still closes on request")

	studio.free()
	tree.current_scene = previous_scene
	fake_main.free()


# --- legacy shells stay lossless until geometry changes ----------------------


func test_a_clean_legacy_save_keeps_footprint_opening_and_cost() -> void:
	var source := _legacy_l_blueprint()
	check_true(source.validate(), "the L-shaped legacy shell is valid")
	var source_polygon := source.get_floor_slab(0)
	check_eq(source_polygon.size(), 6, "the source slab is the six-point L")
	check_almost(source.footprint_area(), 72.0, 0.001, "the L has 72 m² of floor")
	check_almost(_bounds_of(source_polygon).get_area(), 96.0, 0.001, "its bounding rectangle would be 96 m²")
	check_eq(source.opening_count("window"), 1, "the source has one window")
	var source_cost := source.calculate_base_cost()

	var session := _new_session(source)
	check_eq(session.estimated_cents, source_cost, "the opened shell keeps its exact price")
	check_true(session.save_to_library(), "a clean legacy shell saves")
	var loaded := BlueprintLibrary.load_blueprint(source.id)
	BlueprintLibrary.delete_user(source.id)
	check_true(loaded != null, "the saved shell loads back")
	if loaded == null:
		return
	check_eq(loaded.get_floor_slab(0).size(), 6, "the saved slab keeps all six corners")
	check_almost(loaded.footprint_area(), 72.0, 0.001, "the saved footprint is the L, not its bounding box")
	check_eq(loaded.opening_count("window"), 1, "the saved shell keeps the window")
	check_eq(loaded.calculate_base_cost(), source_cost, "the saved price is the price the Studio showed")
	check_false(session.history.is_dirty(), "a clean save leaves the session clean")

	var placing := _new_session(source)
	var placed: Array[BuildingBlueprint] = []
	placing.place_requested.connect(func(blueprint: BuildingBlueprint) -> void: placed.append(blueprint))
	check_true(placing.save_and_place(), "the clean shell hands off to placement")
	BlueprintLibrary.delete_user(source.id)
	check_eq(placed.size(), 1, "Save & Place emits one shell")
	if placed.size() == 1:
		check_eq(placed[0].get_floor_slab(0).size(), 6, "the placed shell keeps the L")
		check_almost(placed[0].footprint_area(), 72.0, 0.001, "the placed footprint is exact")
		check_eq(placed[0].opening_count("window"), 1, "the placed shell keeps the window")
		check_eq(placed[0].calculate_base_cost(), source_cost, "the placed shell keeps its price")


func test_a_nongeometry_edit_keeps_the_legacy_shell_exact() -> void:
	var source := _legacy_l_blueprint()
	var source_cost := source.calculate_base_cost()
	var session := _new_session(source)
	check_true(session.set_facade(&"render"), "the facade changes on the legacy shell")
	check_true(session.history.is_dirty(), "the facade change is an unsaved edit")
	check_true(session.set_wall_thickness(0.35), "the wall thickness changes on the legacy shell")
	check_true(session.save_to_library(), "the edited legacy shell saves")
	var loaded := BlueprintLibrary.load_blueprint(source.id)
	BlueprintLibrary.delete_user(source.id)
	check_true(loaded != null, "the edited shell loads back")
	if loaded == null:
		return
	check_eq(loaded.facade_material_id, &"render", "the facade edit persists")
	check_eq(loaded.get_floor_slab(0).size(), 6, "the edited slab keeps all six corners")
	check_almost(loaded.footprint_area(), 72.0, 0.001, "the edit does not replace the L with its bounding box")
	check_eq(loaded.opening_count("window"), 1, "the edit keeps the window")
	var thickness_kept := true
	for wall in loaded.floors[0].walls:
		thickness_kept = thickness_kept and is_equal_approx(wall.thickness, 0.35)
	check_true(thickness_kept, "the thickness edit reaches every wall")
	check_eq(loaded.calculate_base_cost(), session.estimated_cents, "the saved price is the estimate the Studio showed")
	check_true(loaded.calculate_base_cost() < source_cost, "the render facade is priced lower than brick")


# --- the legacy outline and its window in the preview ------------------------


func test_a_legacy_l_opens_with_its_exact_outline_and_window() -> void:
	var source := _legacy_l_blueprint()
	var session := _new_session(source)
	check_true(session.legacy_exact, "the rectilinear L is projected exactly")
	check_eq(session.geometry_lock_reason(), "", "an exact projection is not locked")
	check_false(session.preview_uses_blueprint(), "the draft drives the preview")
	check_true(session.can_edit_geometry(), "the exact projection is editable")
	var story_id := session.active_story_id()
	check_eq(session.draft.get_blocks(story_id).size(), 2, "the L becomes two rectangles")
	var compiled := _compile(session)
	check_almost(float(compiled["area"]), 72.0, 0.001, "the two blocks union to the L")
	check_eq((compiled["exterior_loops"] as Array).size(), 1, "one exterior loop")
	check_eq((compiled["exterior_loops"][0] as PackedVector2Array).size(), 6, "the loop keeps six corners")
	check_eq(session.blueprint.floors[0].walls.size(), 6, "the projected shell keeps six walls")
	check_eq(session.blueprint.opening_count("window"), 1, "the projected shell keeps the window")

	var preview := ExteriorAssembly.build_story_mesh(
		session.story_values()[0], 0.0, session.options(), session.blueprint_floor(0)
	)
	var plain := ExteriorAssembly.build_story_mesh(session.story_values()[0], 0.0, session.options())
	check_true(_mesh_vertex_count(plain) > 0, "the preview has geometry")
	check_true(_mesh_vertex_count(preview) > _mesh_vertex_count(plain), "the preview cuts the window into the wall")


func test_a_legacy_l_edit_on_another_edge_keeps_the_notch_and_window() -> void:
	var source := _legacy_l_blueprint()
	var session := _new_session(source)
	check_true(_grow_legacy_l(session), "the south edge of the left block resizes")
	var left := _legacy_l_left_block(session)
	check_eq((left["rect"] as Rect2).end.y, 10.0, "the edited edge moved to y = 10")
	var compiled := _compile(session)
	check_almost(float(compiled["area"]), 84.0, 0.001, "the L grew by 12 m²")
	check_eq((compiled["exterior_loops"][0] as PackedVector2Array).size(), 6, "the notch is still there")
	check_eq(session.blueprint.floors[0].walls.size(), 6, "the rebuilt shell keeps six walls")
	check_eq(session.blueprint.opening_count("window"), 1, "the untouched window survives the edit")
	check_true(session.history.is_dirty(), "the edit is unsaved")
	var preview := ExteriorAssembly.build_story_mesh(
		session.story_values()[0], 0.0, session.options(), session.blueprint_floor(0)
	)
	var plain := ExteriorAssembly.build_story_mesh(session.story_values()[0], 0.0, session.options())
	check_true(_mesh_vertex_count(preview) > _mesh_vertex_count(plain), "the preview still cuts the window")

	check_true(session.save_to_library(), "the edited shell saves")
	var loaded := BlueprintLibrary.load_blueprint(source.id)
	BlueprintLibrary.delete_user(source.id)
	check_true(loaded != null, "the edited shell loads back")
	if loaded == null:
		return
	check_eq(loaded.get_floor_slab(0).size(), 6, "the saved slab keeps six corners")
	check_almost(loaded.footprint_area(), 84.0, 0.001, "the saved footprint is the edited L")
	check_eq(loaded.opening_count("window"), 1, "the saved shell keeps the window")
	check_eq(loaded.calculate_base_cost(), session.estimated_cents, "the saved price is the estimate the Studio showed")


func test_legacy_geometry_undo_redo_keeps_the_window() -> void:
	var source := _legacy_l_blueprint()
	var session := _new_session(source)
	var entries := session.history.get_undo_count()
	check_true(_grow_legacy_l(session), "the south edge resizes")
	check_eq(session.history.get_undo_count(), entries + 1, "the resize is one undo entry")
	check_true(session.history.undo(), "the resize undoes")
	var left := _legacy_l_left_block(session)
	check_eq((left["rect"] as Rect2).end.y, 8.0, "undo restores the edge")
	check_almost(float(_compile(session)["area"]), 72.0, 0.001, "undo restores the L")
	check_eq(session.blueprint.floors[0].walls.size(), 6, "undo keeps six walls")
	check_eq(session.blueprint.opening_count("window"), 1, "undo keeps the window")
	check_false(session.history.is_dirty(), "undo returns to the opened state")
	check_true(session.history.redo(), "the resize redoes")
	check_almost(float(_compile(session)["area"]), 84.0, 0.001, "redo restores the edit")
	check_eq(session.blueprint.floors[0].walls.size(), 6, "redo keeps six walls")
	check_eq(session.blueprint.opening_count("window"), 1, "redo keeps the window")


func test_a_legacy_shape_that_cannot_be_projected_is_locked() -> void:
	var source := _legacy_chamfer_blueprint()
	check_true(source.validate(), "the chamfered shell is valid")
	check_eq(source.get_floor_slab(0).size(), 5, "the source slab is a pentagon")
	var source_cost := source.calculate_base_cost()
	var session := _new_session(source)
	check_false(session.legacy_exact, "a diagonal edge is not projected exactly")
	check_false(session.geometry_lock_reason().is_empty(), "the lock has a reason")
	check_true(session.preview_uses_blueprint(), "the real shell drives the preview")
	check_eq(session.estimated_cents, source_cost, "the opened price is exact")
	var snapshot := session.get_editor_snapshot()
	check_true(bool(snapshot["legacy_locked"]), "the HUD snapshot reports the lock")
	check_false(str(snapshot["legacy_reason"]).is_empty(), "the HUD snapshot carries the reason")

	var story_id := session.active_story_id()
	var blocks_before := session.draft.get_blocks(story_id).size()
	var entries := session.history.get_undo_count()
	check_false(session.request_editor_action(&"add_block", {
		"story_id": story_id, "rect": Rect2(20, 20, 4, 4),
	}), "a geometry intent is refused")
	check_eq(session.draft.get_blocks(story_id).size(), blocks_before, "the refused intent changed nothing")
	check_eq(session.history.get_undo_count(), entries, "the refusal recorded nothing")
	check_true(session.history.get_last_refusal().contains("cannot rebuild"), "the refusal carries the reason")

	check_true(session.tool.begin(Vector2(0, 0), {}), "a draw gesture opens")
	session.tool.update(Vector2(4, 4))
	check_false(session.tool.end(), "the draw is refused on release")
	check_eq(session.draft.get_blocks(story_id).size(), blocks_before, "the refused draw left no block")
	check_eq(session.history.get_undo_count(), entries, "the refused draw recorded nothing")

	check_true(session.set_facade(&"render"), "a facade change is allowed")
	check_eq(session.blueprint.get_floor_slab(0).size(), 5, "the real shell keeps its chamfer")
	check_eq(session.blueprint.opening_count("window"), 1, "the real shell keeps its window")
	check_true(session.save_to_library(), "the locked shell still saves")
	var loaded := BlueprintLibrary.load_blueprint(source.id)
	BlueprintLibrary.delete_user(source.id)
	check_true(loaded != null, "the saved shell loads back")
	if loaded == null:
		return
	check_eq(loaded.get_floor_slab(0).size(), 5, "the saved slab is the pentagon")
	check_eq(loaded.opening_count("window"), 1, "the saved shell keeps the window")
	check_eq(loaded.facade_material_id, &"render", "the facade edit persists")


# --- helpers -----------------------------------------------------------------


## Legacy shape: one 10 x 8 m floor with one opening and no authoring data.
func _legacy_box_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bc21_legacy_box"
	blueprint.name = "BC21 Legacy Box"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(0.0, 0.0, 10.0, 8.0), &"brick", 0.2)
	(floor.walls[0] as WallSegment).openings.append({
		"kind": "window", "t": 0.5, "width": 1.2, "height": 1.2, "sill": 1.0,
	})
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## Legacy L: a 12 x 8 m bounding box around 72 m² of floor, with one window on
## the inner run y = 4. A rectangular rebuild cannot keep that run or the floor.
func _legacy_l_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = _unique_blueprint_id("legacy_l")
	blueprint.name = "BC21 Legacy L"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(12, 0), Vector2(12, 4),
		Vector2(6, 4), Vector2(6, 8), Vector2(0, 8),
	]
	for index in corners.size():
		floor.add_wall(corners[index], corners[(index + 1) % corners.size()], &"brick", 0.2)
	(floor.walls[2] as WallSegment).openings.append({
		"kind": "window", "t": 0.5, "width": 1.2, "height": 1.2, "sill": 1.0,
	})
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## Legacy pentagon: a chamfered corner the Studio cannot rebuild from rectangles.
func _legacy_chamfer_blueprint() -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = _unique_blueprint_id("legacy_chamfer")
	blueprint.name = "BC21 Legacy Chamfer"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	var corners: Array[Vector2] = [
		Vector2(0, 0), Vector2(12, 0), Vector2(12, 4), Vector2(8, 8), Vector2(0, 8),
	]
	for index in corners.size():
		floor.add_wall(corners[index], corners[(index + 1) % corners.size()], &"brick", 0.2)
	(floor.walls[0] as WallSegment).openings.append({
		"kind": "window", "t": 0.5, "width": 1.2, "height": 1.2, "sill": 1.0,
	})
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## The L's left block: x 0..6, y 4..8. Its south edge is the outer top edge.
func _legacy_l_left_block(session: BuildingStudio.StudioSession) -> Dictionary:
	for row in session.draft.get_blocks(session.active_story_id()):
		var rect: Rect2 = row["rect"]
		if is_equal_approx(rect.position.x, 0.0) and is_equal_approx(rect.size.x, 6.0):
			return row
	return {}


## Resize the L's left block south edge from y = 8 to y = 10 through the tool.
func _grow_legacy_l(session: BuildingStudio.StudioSession) -> bool:
	var story_id := session.active_story_id()
	var left := _legacy_l_left_block(session)
	if left.is_empty():
		return false
	var left_id := StringName(left["block_id"])
	session.draft.select_object(&"block", left_id, story_id)
	var south := Vector2(3.0, 8.0)
	var pick := StudioSelection.pick(_story(session), south, left_id)
	if StringName(pick["kind"]) != StudioSelection.KIND_HANDLE:
		return false
	if not session.tool.begin(south, pick):
		return false
	session.tool.update(Vector2(3.0, 10.0))
	return session.tool.end()


func _mesh_vertex_count(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for index in mesh.get_surface_count():
		total += mesh.surface_get_array_len(index)
	return total


func _bounds_of(polygon: PackedVector2Array) -> Rect2:
	if polygon.is_empty():
		return Rect2()
	var out := Rect2(polygon[0], Vector2.ZERO)
	for point in polygon:
		out = out.merge(Rect2(point, Vector2.ZERO))
	return out


## Cents on one breakdown line, 0 when the line is absent.
func _line_cents(items: Array, line_id: StringName) -> int:
	for raw in items:
		if raw is Dictionary and StringName((raw as Dictionary).get("id", &"")) == line_id:
			return int((raw as Dictionary).get("cents", 0))
	return 0


func _has_line(items: Array, line_id: StringName) -> bool:
	for raw in items:
		if raw is Dictionary and StringName((raw as Dictionary).get("id", &"")) == line_id:
			return true
	return false
