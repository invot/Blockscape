extends "res://tests/TestCase.gd"
## Regressions for the 2026-12-09 usability review: the district shortcuts behind
## an open Studio, inside-out generated meshes, made-up vitals, and the Studio's
## editing, story, snapping, history and HUD fixes.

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


func _draw(session: BuildingStudio.StudioSession, tool_id: StringName, a: Vector2, b: Vector2) -> bool:
	session.tool.set_tool(tool_id)
	if not session.tool.begin(a, {}):
		return false
	session.tool.update(b)
	return session.tool.end()


func _story(session: BuildingStudio.StudioSession) -> Dictionary:
	return session.draft.get_story(session.active_story_id())


class FakeParcel:
	extends RefCounted
	var id: StringName = &""
	var centroid := Vector2.ZERO

	func get_centroid() -> Vector2:
		return centroid


class FakeParcels:
	extends RefCounted
	var parcels: Array = []

	func get_parcels() -> Array:
		return parcels

	func get_parcel_index(parcel_id: StringName) -> int:
		for i in parcels.size():
			if parcels[i].id == parcel_id:
				return i
		return -1


class FakeMetrics:
	extends RefCounted
	var sentiment: Dictionary = {}

	func get_sentiment(index: int) -> Dictionary:
		return sentiment.get(index, {"mean": 0.0, "count": 0})

	func sample_safety(_xz: Vector2) -> float:
		return 80.0

	func sample_education(xz: Vector2) -> float:
		return 60.0 if xz.x < 50.0 else 20.0

	func sample_noise(point: Vector2) -> float:
		return 0.0 if point.x < 50 else 100.0

	func sample_pollution(_xz: Vector2) -> float:
		return 30.0


class FakeUtilities:
	extends RefCounted
	var served: Array[StringName] = []

	func is_served(parcel_id: StringName, service_id: StringName) -> bool:
		return service_id == &"water" and served.has(parcel_id)


# --- 1. the district takes no input behind the Studio ---------------------------


func test_the_district_viewport_takes_no_input_while_the_studio_is_open() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var district := SubViewport.new()
	district.name = "DistrictFixture"
	root.add_child(district)
	var buildings := BuildingRoot.new()
	district.add_child(buildings)
	check_false(district.gui_disable_input, "the district takes input before the Studio opens")

	var studio := buildings.open_studio(null)
	check_true(studio != null, "the Studio opens")
	check_true(district.gui_disable_input, "the district viewport takes no input behind the Studio")
	check_true(buildings.is_district_input_blocked(), "BuildingRoot reports the block")

	(studio as BuildingStudio).close()
	check_false(district.gui_disable_input, "closing the Studio gives the district its input back")

	buildings.open_studio(null)
	check_true(district.gui_disable_input, "reopening blocks the district again")
	(studio as BuildingStudio).close()

	var layer := studio.get_parent()
	district.free()
	if layer != null and is_instance_valid(layer):
		layer.free()


# --- 2. generated meshes face outwards ------------------------------------------


func test_mesh_surface_set_stores_godot_front_faces() -> void:
	var surfaces := MeshSurfaceSet.new()
	surfaces.add_triangle(Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3.UP, &"wall")
	surfaces.add_quad(
		Vector3(2, 0, 0), Vector3(2, 0, 1), Vector3(2, 1, 1), Vector3(2, 1, 0), Vector3.RIGHT, &"trim"
	)
	var mesh := surfaces.commit()
	check_eq(mesh.get_surface_count(), 2, "two materials, two surfaces")
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in range(0, indices.size() - 2, 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			# Godot's front face normal is the negated right-hand cross (CR-009).
			var front := (c - a).cross(b - a)
			check_true(
				front.dot(normals[indices[i]]) > 0.0,
				"surface %d triangle %d is front-facing along its normal" % [surface, i / 3]
			)
	var up := MeshSurfaceSet.new()
	up.add_triangle(Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3.UP, &"roof")
	var up_mesh := up.commit()
	var up_arrays := up_mesh.surface_get_arrays(0)
	var v: PackedVector3Array = up_arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = up_arrays[Mesh.ARRAY_INDEX]
	check_true(Geom2D.faces_up(v[idx[0]], v[idx[1]], v[idx[2]]), "an UP triangle is seen from above, whatever order it came in")


# --- 3. vitals come from the services, never a stub ------------------------------


func test_vitals_feed_weights_civic_readings_by_residents() -> void:
	var empty := VitalsFeed.compute_from(null, null, null)
	check_false(bool(empty["available"]), "no services, no reading")
	check_eq(int(empty["residents"]), 0, "no services, no residents")

	var parcels := FakeParcels.new()
	var metrics := FakeMetrics.new()
	var utilities := FakeUtilities.new()
	for spec in [[&"p_a", Vector2(10, 0)], [&"p_b", Vector2(90, 0)], [&"p_c", Vector2(10, 40)]]:
		var parcel := FakeParcel.new()
		parcel.id = spec[0]
		parcel.centroid = spec[1]
		parcels.parcels.append(parcel)
	var nobody := VitalsFeed.compute_from(parcels, metrics, utilities)
	check_true(bool(nobody["available"]), "the services answer")
	check_eq(int(nobody["residents"]), 0, "an empty district has no residents")
	for value in nobody["values"]:
		check_almost(float(value), 0.0, 0.0001, "an empty district reads empty, not a made-up value")

	metrics.sentiment = {0: {"mean": 90.0, "count": 3}, 1: {"mean": 50.0, "count": 1}}
	utilities.served = [&"p_a"]
	var reading := VitalsFeed.compute_from(parcels, metrics, utilities)
	var values: Array = reading["values"]
	check_eq(int(reading["residents"]), 4, "residents add up across parcels")
	check_almost(float(values[0]), 0.80, 0.0001, "happy is the resident-weighted sentiment")
	check_almost(float(values[1]), 0.80, 0.0001, "safety samples each inhabited parcel")
	check_almost(float(values[2]), 0.50, 0.0001, "school weights each parcel by its residents")
	check_almost(float(values[3]), 0.70, 0.0001, "green is 100 minus pollution")
	check_almost(float(values[4]), 0.75, 0.0001, "quiet is the inverse of resident-weighted noise")


func test_vitals_module_starts_empty_and_says_why_in_its_tooltips() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var vitals := VitalsModule.new()
	vitals.auto_feed = false
	root.add_child(vitals)
	for meter in vitals.get_meters():
		check_almost(meter.value, 0.0, 0.0001, "a meter starts empty")
	vitals.apply_reading({"values": [0.0, 0.0, 0.0, 0.0, 0.0], "residents": 0, "available": true})
	check_true(vitals.get_tooltip_texts()[0].contains("no residents"), "an empty district says so")
	vitals.apply_reading({"values": [0.72, 0.5, 0.5, 0.5, 1.0], "residents": 12, "available": true})
	check_eq(vitals.get_tooltip_texts()[0].get_slice("\n", 0), "Happy · 72%", "the tooltip names the meter and its reading")
	check_true(vitals.is_animating(), "a new reading animates the meters")
	vitals.free()


# --- 4. Studio editing ------------------------------------------------------------


func test_a_selected_block_or_run_can_be_deleted_as_one_undo_entry() -> void:
	var session := _new_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(6, 4)), "a block is drawn")
	check_true(_draw(session, &"fence", Vector2(8, 0), Vector2(12, 0)), "a fence is drawn")
	var block_id := StringName(session.draft.get_blocks(session.active_story_id())[0]["block_id"])
	check_false(session.delete_selection(), "nothing selected, nothing deleted")

	session.draft.select_object(&"block", block_id, session.active_story_id())
	var before := session.history.get_undo_count()
	check_true(session.request_editor_action(&"delete_selection", {}), "the HUD intent deletes the block")
	check_eq(session.draft.get_blocks(session.active_story_id()).size(), 0, "the block is gone")
	check_eq(session.history.get_undo_count(), before + 1, "one undo entry")
	check_true(session.draft.get_selection().is_empty(), "the selection clears")
	check_true(session.history.undo(), "the delete undoes")
	check_eq(session.draft.get_blocks(session.active_story_id()).size(), 1, "undo brings the block back")

	var fence_id := StringName(session.draft.get_components(session.active_story_id())[0]["component_id"])
	session.draft.select_object(&"component", fence_id, session.active_story_id())
	check_true(session.delete_selection(), "a selected run deletes")
	check_eq(session.draft.get_components(session.active_story_id()).size(), 0, "the fence is gone")


func test_select_moves_a_run_and_drags_its_end() -> void:
	var session := _new_session()
	check_true(_draw(session, &"wall", Vector2(0, 0), Vector2(6, 0)), "a wall is drawn")
	var wall := session.draft.get_components(session.active_story_id())[0]
	var wall_id := StringName(wall["component_id"])
	session.tool.set_tool(&"select")
	check_false(session.tool.begin(Vector2(20, 20), {}), "select on empty ground opens no gesture")

	var middle := StudioSelection.pick(_story(session), Vector2(3, 0.1))
	check_eq(int(middle.get("endpoint", -2)), -1, "the middle of a run is not an end")
	check_true(session.tool.begin(Vector2(3, 0.1), middle), "select grabs the run")
	session.tool.update(Vector2(3, 2.1))
	check_true(session.tool.end(), "the move commits")
	var moved := session.draft.get_component(session.active_story_id(), wall_id)
	check_eq(moved["a"], Vector2(0, 2), "the run moved with the pointer")
	check_eq(moved["b"], Vector2(6, 2), "both ends moved together")

	var end_pick := StudioSelection.pick(_story(session), Vector2(6.1, 2))
	check_eq(int(end_pick["endpoint"]), 1, "the b end is under the pointer")
	check_true(session.tool.begin(Vector2(6.1, 2), end_pick), "select grabs the end")
	session.tool.update(Vector2(9, 2.3))
	check_true(session.tool.end(), "the reshape commits")
	var reshaped := session.draft.get_component(session.active_story_id(), wall_id)
	check_eq(reshaped["a"], Vector2(0, 2), "the far end stays put")
	check_eq(reshaped["b"], Vector2(9, 2), "the dragged end follows the axis lock")


func test_select_moves_and_resizes_blocks_too() -> void:
	var session := _new_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(6, 4)), "a block is drawn")
	var block_id := StringName(session.draft.get_blocks(session.active_story_id())[0]["block_id"])
	session.tool.set_tool(&"select")
	var pick := StudioSelection.pick(_story(session), Vector2(3, 2), block_id)
	check_true(session.tool.begin(Vector2(3, 2), pick), "select grabs the block")
	session.tool.update(Vector2(5, 2))
	check_true(session.tool.end(), "the move commits")
	var block := session.draft.get_block(session.active_story_id(), block_id)
	check_eq(block["rect"], Rect2(2, 0, 6, 4), "select moved the block")


func test_an_edge_resizes_anywhere_along_it_and_on_an_unselected_block() -> void:
	var rect := Rect2(0, 0, 8, 6)
	check_eq(
		StudioSelection.hit_handle(rect, Vector2(8.2, 1.0)), StudioSelection.Handle.EAST,
		"the east edge is a grip well away from its midpoint"
	)
	check_eq(
		StudioSelection.hit_handle(rect, Vector2(0.1, 0.1)), StudioSelection.Handle.NORTH_WEST,
		"a corner wins over its edges"
	)
	check_eq(StudioSelection.hit_handle(rect, Vector2(4, 3)), StudioSelection.Handle.NONE, "the middle moves")
	var small := Rect2(0, 0, 0.5, 0.5)
	check_eq(
		StudioSelection.hit_handle(small, Vector2(0.25, 0.25)), StudioSelection.Handle.NONE,
		"a small block keeps a middle to move it by"
	)

	var session := _new_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(8, 6)), "a block is drawn")
	session.draft.clear_selection()
	var inner := StudioSelection.pick(_story(session), Vector2(7.8, 3.0), &"")
	check_eq(inner["kind"], StudioSelection.KIND_HANDLE, "an unselected block's border resizes")
	check_eq(int(inner["handle"]), StudioSelection.Handle.EAST, "the east border")
	var outside := StudioSelection.pick(_story(session), Vector2(8.2, 3.0), &"")
	check_eq(outside["kind"], StudioSelection.KIND_NONE, "just outside an unselected block still draws a neighbour")


func test_angle_locked_runs_end_on_the_snap_grid() -> void:
	var session := _new_session()
	check_true(session.tool.set_snap_step(0.25), "the structural step")
	session.tool.set_tool(&"wall")
	check_true(session.tool.begin(Vector2(0, 0), {}), "a wall gesture opens")
	session.tool.update(Vector2(5, 0.5))
	check_eq(session.tool.get_preview()["b"], Vector2(5, 0), "a near-axis run ends on the grid, not at 5.025 m")
	session.tool.cancel()

	check_true(session.tool.begin(Vector2(0, 0), {}), "a diagonal gesture opens")
	session.tool.update(Vector2(3, 3.5))
	var diagonal: Vector2 = session.tool.get_preview()["b"]
	check_almost(diagonal.x, diagonal.y, 0.0001, "the diagonal stays at 45 degrees")
	check_almost(fmod(diagonal.x, 0.25), 0.0, 0.0001, "the diagonal end is on the 0.25 m grid")
	session.tool.cancel()


# --- 5. stories, sliders, settings history ---------------------------------------


func test_story_defaults_duplicates_and_isolation() -> void:
	var session := _new_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(6, 4)), "a block is drawn")
	check_true(_draw(session, &"half_wall", Vector2(8, 0), Vector2(12, 0)), "a half wall is drawn")
	var half := session.draft.get_components(session.active_story_id())[0]
	check_true(session.draft.apply_intent(&"set_property", {
		"story_id": session.active_story_id(), "property": "story_height", "value": 4.0,
	}), "the story is 4 m")

	check_true(session.duplicate_story(), "the story duplicates")
	check_almost(session.active_story_height(), 4.0, 0.001, "the duplicate keeps the source height")
	var copied := session.draft.get_components(session.active_story_id())[0]
	check_almost(float(copied["height"]), float(half["height"]), 0.001, "the copied run keeps its height")

	check_true(session.add_floor(), "a floor is added")
	check_almost(session.active_story_height(), 2.8, 0.001, "a new story is 2.8 m (DESIGN.md)")

	session.set_isolated(true)
	check_true(session.select_story_by_index(0), "story 1 becomes active")
	var rows := session.story_rows()
	check_true(bool(rows[0]["isolated"]), "isolation follows the active story")
	check_false(bool(rows[2]["isolated"]), "the old story is no longer reported isolated")


func test_a_slider_drag_is_one_undo_entry_and_separate_picks_stay_apart() -> void:
	var session := _new_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(6, 4)), "a block is drawn")
	var entries := session.history.get_undo_count()
	check_true(session.begin_slider_drag(&"story_height"), "the drag opens a gesture")
	for step in 6:
		check_true(session.set_story_height(2.8 + 0.1 * float(step + 1)), "slider tick %d" % (step + 1))
	check_true(session.end_slider_drag(), "the drag records")
	check_eq(session.history.get_undo_count(), entries + 1, "one drag, one undo entry")
	check_true(session.history.undo(), "the drag undoes")
	check_almost(session.active_story_height(), 2.8, 0.001, "undo restores the pre-drag height")

	check_true(session.set_roof(BuildingBlueprint.RoofType.GABLE), "a first roof pick")
	var after_first := session.history.get_undo_count()
	# Age the first pick past the merge window, as a second visit to the dropdown would.
	session.history._undo.back()["settings_msec"] = Time.get_ticks_msec() - 5000
	check_true(session.set_roof(BuildingBlueprint.RoofType.HIP), "a later roof pick")
	check_eq(session.history.get_undo_count(), after_first + 1, "a later pick is its own undo step")
	check_true(session.history.undo(), "undo the later pick")
	check_eq(session.roof_type, BuildingBlueprint.RoofType.GABLE, "undo steps back one pick, not two")


func test_an_edited_stock_design_saves_under_its_own_id() -> void:
	var stock := StockBlueprints.default_blueprint()
	check_true(stock != null, "the stock design exists")
	if stock == null:
		return
	check_true(BlueprintLibrary.is_stock_only(stock.id), "the stock id has no user copy")
	var session := _new_session(stock)
	check_ne(session.source_id, stock.id, "the session forks a fresh id")
	check_true(session.set_facade(&"render"), "an edit")
	check_true(session.save_to_library(), "the edit saves")
	check_ne(session.blueprint.id, stock.id, "the saved design is not the stock id")
	check_true(BlueprintLibrary.is_stock_only(stock.id), "the stock entry is not shadowed")
	BlueprintLibrary.delete_user(session.blueprint.id)


func test_view_intents_reach_the_studio_view() -> void:
	var session := _new_session()
	var seen: Array[StringName] = []
	session.view_requested.connect(func(view_id: StringName) -> void: seen.append(view_id))
	for view_id in [&"frame_view", &"top_view", &"oblique_view"]:
		check_true(session.request_editor_action(view_id, {}), "%s is accepted" % view_id)
	check_eq(seen.size(), 3, "every view intent is forwarded")
	check_eq(session.history.get_undo_count(), 0, "view intents record nothing")


func test_the_studio_draws_the_roof_and_puts_the_grid_on_the_active_story() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var packed := load(STUDIO_SCENE) as PackedScene
	var studio := packed.instantiate() as BuildingStudio
	root.add_child(studio)
	studio.open(null)
	var session := studio.get_session()
	check_true(_draw(session, &"block", Vector2(0, 0), Vector2(6, 4)), "a block is drawn")
	check_true(session.set_roof(BuildingBlueprint.RoofType.GABLE), "a gable roof")
	studio._refresh_model_all()
	var model := studio.get_node("ViewportHost/StudioViewport/StudioWorld/ModelRoot")
	check_true(model.get_node_or_null(BuildingStudio.ROOF_NODE) != null, "the roof is drawn in the Studio")
	check_true(session.add_floor(), "a second story")
	var grid := studio.get_node("%Grid") as Node3D
	check_almost(grid.position.y, session.story_base_y(), 0.001, "the grid rises to the active story")
	check_true(session.story_base_y() > 0.0, "the active story is above the ground")
	studio.close()
	studio.free()


# --- 6. creator HUD ---------------------------------------------------------------


func test_the_creator_hud_fits_its_catalog_and_offers_delete_and_views() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var hud := BuildingCreatorHud.new()
	root.add_child(hud)
	var snapshot := {
		"session_mode": &"studio",
		"tab_id": &"structure",
		"catalog": BuildingStudio.StudioSession.catalog(),
		"stories": [{"id": &"s1", "label": "1", "height_m": 2.8}],
		"story_id": &"s1",
		"selection": {},
	}
	hud.apply_snapshot(snapshot)
	hud.layout_for_size(Vector2(1366, 768))
	var catalog := hud.get_panel_rects()[3]
	check_lt(catalog.size.y, 300.0, "one row of tools no longer takes the full 300 px")
	check_false(hud._delete_button.visible, "no selection, no delete button")
	snapshot["selection"] = {"kind": &"block", "id": &"b1", "label": "Block", "rows": []}
	hud.apply_snapshot(snapshot)
	check_true(hud._delete_button.visible, "a selected block offers Delete")
	var sent: Array[StringName] = []
	hud.intent.connect(func(action: StringName, _payload: Dictionary) -> void: sent.append(action))
	hud._delete_button.pressed.emit()
	check_true(sent.has(&"delete_selection"), "Delete sends the intent")
	check_eq(hud._view_buttons.size(), 3, "frame, top and 3/4 view buttons")
	for button in hud._view_buttons.values():
		(button as IconButton).pressed.emit()
	check_true(sent.has(&"frame_view") and sent.has(&"top_view") and sent.has(&"oblique_view"), "each view button sends its intent")
	hud.free()


# --- 7. district HUD at 150 % ------------------------------------------------------


const HUD_SCENE := "res://ui/HUDRoot.tscn"


func test_the_bottom_bar_goes_compact_so_150_percent_applies() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var hud := (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(hud)
	var bar := hud.get_bottom_bar()
	hud.layout_for_size(Vector2(1600, 900))
	check_false(bar.is_compact(), "the full row shows at 100 %")
	check_eq(bar.get_mode_switcher().get_buttons()[0].tooltip_text, "Terrain (1)", "a labelled button still names itself and its key")
	var scaled := GameSettings.design_size() / 1.5
	hud.layout_for_size(scaled)
	# The compact bar (2026-12-10) fits the 150 % layout with its labels; whichever
	# row it picks must fit.
	check_eq(bar.is_compact(), bar.get_full_minimum_width() > scaled.x + 0.5, "150 % picks the row that fits")
	check_true(
		bar.get_combined_minimum_size().x <= scaled.x + 1.0,
		"the bar fits the 150 %% layout (%.0f of %.0f)" % [bar.get_combined_minimum_size().x, scaled.x]
	)
	# Narrower than the labelled row: the buttons drop to icons and still fit.
	var narrow := Vector2(bar.get_full_minimum_width() - 40.0, scaled.y)
	hud.layout_for_size(narrow)
	check_true(bar.is_compact(), "a slot narrower than the labelled row switches to icon-only mode buttons")
	check_true(
		bar.get_combined_minimum_size().x <= narrow.x + 1.0,
		"the compact bar fits the narrow slot (%.0f of %.0f)" % [bar.get_combined_minimum_size().x, narrow.x]
	)
	check_eq(bar.get_mode_switcher().get_buttons()[0].tooltip_text, "Terrain (1)", "an icon-only button names itself")
	check_almost(GameSettings.applied_factor_for(150), 1.5, 0.001, "150 % is no longer capped at 129 %")
	hud.layout_for_size(Vector2(1600, 900))
	check_false(bar.is_compact(), "the labels come back when there is room")
	hud.free()


func test_the_drawer_shows_chevrons_when_tiles_are_hidden() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var hud := (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(hud)
	var drawer := hud.get_flyout()
	var buttons := drawer.get_scroll_buttons()
	check_eq(buttons.size(), 2, "back and forward chevrons exist")
	check_false(buttons[0].visible or buttons[1].visible, "no chevrons until the row overflows")
	var tiles := drawer._tiles
	tiles.scroll_state_changed.emit(false, true)
	check_false(buttons[0].visible, "nothing hidden behind, no back chevron")
	check_true(buttons[1].visible, "tiles hidden ahead show the forward chevron")
	tiles.scroll_state_changed.emit(true, false)
	check_true(buttons[0].visible and not buttons[1].visible, "at the end only the back chevron shows")
	hud.free()


func test_the_minimap_opens_a_larger_popover() -> void:
	var root := get_tree_root()
	if root == null:
		check_true(false, "the test runs inside a SceneTree")
		return
	var hud := (load(HUD_SCENE) as PackedScene).instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(Vector2(1600, 900))
	var module := hud.get_mini_map()
	var width_before := module.get_combined_minimum_size().x
	check_false(module.is_map_popover_open(), "the popover starts closed")
	module.open_map_popover()
	check_true(module.is_map_popover_open(), "the popover opens")
	var big := module.get_popover_view()
	check_true(big.size.x >= MiniMapModule.POPOVER_SIZE - 1.0 or big.custom_minimum_size.x >= MiniMapModule.POPOVER_SIZE,
		"the popover map is %d px, not 52" % int(MiniMapModule.POPOVER_SIZE))
	check_almost(module.get_combined_minimum_size().x, width_before, 0.5, "the popover does not widen the bar")
	var popover := big.get_parent().get_parent() as Control
	check_true(popover.global_position.y < module.get_view().get_global_rect().position.y, "the popover sits above the small map")
	module.close_map_popover()
	check_false(module.is_map_popover_open(), "the popover closes")
	hud.free()
