extends "res://tests/TestCase.gd"
## HV0.1 (HUD v2 Wave 0): the mode order, the 1-4 keys, Community as an authoring
## mode, the P rule against the road tool, the lot tool's Community gate and the
## community-first step gate. Contract: PROPOSAL.md §8.1, skills/11 §8, skills/12 §3.

const COMMUNITY_ROOT := "res://systems/community/CommunityRoot.tscn"
const PARCEL_ROOT := "res://systems/zoning/ParcelRoot.tscn"
const ROAD_TOOL_PATH := "res://systems/roads/RoadTool.gd"
const ENTRY_REFUSAL := "Pick at least one entry point first."


# --- the mode order and the keys --------------------------------------------


func test_mode_order_is_terraform_build_community_settings() -> void:
	check_eq(
		GameState.MODE_ORDER,
		[
			GameState.Mode.LANDSCAPE,
			GameState.Mode.BUILD,
			GameState.Mode.COMMUNITY,
			GameState.Mode.SETTINGS,
		],
		"PROPOSAL.md §8.1 mode order"
	)
	check_eq(GameState.MODE_ORDER.size(), 4, "four modes")
	check_false(GameState.MODE_ORDER.has(GameState.Mode.DATA), "DATA stays in the enum only")
	check_eq(int(GameState.Mode.DATA), 2, "DATA keeps its saved number (append-only enum)")

	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var seen: Array[int] = []
	for _index in 4:
		seen.append(GameState.mode)
		GameState.cycle_mode()
	check_eq(
		seen,
		[
			GameState.Mode.LANDSCAPE,
			GameState.Mode.BUILD,
			GameState.Mode.COMMUNITY,
			GameState.Mode.SETTINGS,
		],
		"Tab cycles Terraform, Build, Community, Settings"
	)
	check_eq(GameState.mode, GameState.Mode.LANDSCAPE, "and wraps back to Terraform")
	check_false(seen.has(GameState.Mode.DATA), "the cycle never lands on Data")
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_keys_one_to_four_select_the_modes_through_the_controller() -> void:
	var controller := InteractionController.new()
	get_tree_root().add_child(controller)
	get_tree_root().gui_release_focus()
	# The map itself: 1 Terraform, 2 Build, 3 Community (internal landscape), 4 Settings.
	check_eq(_physical_key("mode_build"), KEY_2, "mode_build is key 2")
	check_eq(_physical_key("mode_community"), KEY_3, "mode_community is key 3")
	check_eq(_physical_key("mode_landscape"), KEY_1, "mode_landscape is key 1")
	check_eq(_physical_key("mode_settings"), KEY_4, "mode_settings is key 4")
	check_eq(_physical_key("mode_build_last"), KEY_B, "B stays Build mode")
	check_eq(InputMap.action_get_events("mode_data").size(), 0, "mode_data has no events")
	check_eq(_physical_key("mode_cycle"), KEY_TAB, "Tab cycles")

	var cases := [
		{"key": KEY_2, "mode": GameState.Mode.BUILD},
		{"key": KEY_3, "mode": GameState.Mode.COMMUNITY},
		{"key": KEY_1, "mode": GameState.Mode.LANDSCAPE},
		{"key": KEY_4, "mode": GameState.Mode.SETTINGS},
	]
	for row in cases:
		var target := int(row["mode"])
		GameState.set_mode(
			GameState.Mode.BUILD if target != GameState.Mode.BUILD else GameState.Mode.SETTINGS
		)
		controller._unhandled_input(_key_event(int(row["key"])))
		check_eq(GameState.mode, target, "key %s selects its mode" % str(int(row["key"])))

	# A key event for Data cannot arrive (no events) and must not error: the branch is
	# harmless, and GameState lands Data on Community if it ever does.
	GameState.set_mode(GameState.Mode.SETTINGS)
	controller._unhandled_input(_key_event(KEY_5))
	check_eq(GameState.mode, GameState.Mode.SETTINGS, "key 5 no longer selects Data")
	controller.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_data_and_a_saved_data_mode_land_on_community() -> void:
	GameState.set_mode(GameState.Mode.SETTINGS)
	GameState.set_mode(GameState.Mode.DATA)
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "set_mode(DATA) lands on Community")

	check_eq(GameState.save_state()["mode"], GameState.Mode.COMMUNITY, "a save never stores Data")

	GameState.set_mode(GameState.Mode.SETTINGS)
	check_eq(GameState.load_state({"mode": GameState.Mode.DATA}), OK, "an old save loads")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "a saved Data mode opens in Community")

	GameState.set_mode(GameState.Mode.SETTINGS)
	check_eq(GameState.load_state({}), OK, "a save with no mode loads")
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "and opens in Community")
	GameState.set_mode(GameState.Mode.COMMUNITY)


func test_is_authoring_mode_covers_build_community_and_landscape() -> void:
	check_true(GameState.is_authoring_mode(GameState.Mode.BUILD), "Build authors")
	check_true(GameState.is_authoring_mode(GameState.Mode.COMMUNITY), "Community authors")
	check_true(GameState.is_authoring_mode(GameState.Mode.LANDSCAPE), "Terrain (landscape) authors")
	check_false(GameState.is_authoring_mode(GameState.Mode.SETTINGS), "Settings is not authoring")
	check_false(GameState.is_authoring_mode(GameState.Mode.DATA), "Data is not authoring")


# --- P and the road tool -----------------------------------------------------


func test_p_opens_the_planner_in_community_unless_the_road_tool_is_active() -> void:
	var root := _community_root()
	if root == null:
		return
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameState.play_state = GameState.PlayState.PLAYING
	ToolService.deactivate()

	check_true(root.handle_input(_key_event(KEY_P)), "P with no tool opens the planner")
	check_eq(ToolService.get_active_tool(), root.tool, "the planner tool is active")
	check_true(root.session.is_active(), "the planner session is open")

	root.session.request_close()
	ToolService.deactivate()
	check_false(root.session.is_active(), "the planner closed")

	var road_tool: ToolBase = (load(ROAD_TOOL_PATH) as GDScript).new()
	check_eq(road_tool.tool_id, &"road", "the road tool's id is the one the rule names")
	check_true(ToolService.activate_tool(road_tool), "the road tool is active")
	check_false(root.handle_input(_key_event(KEY_P)), "P is left to the road tool")
	check_false(root.session.is_active(), "the planner did not open")
	check_eq(ToolService.get_active_tool(), road_tool, "the road tool is still active")

	ToolService.deactivate()
	road_tool.free()
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


# --- the lot tool is a Community tool ---------------------------------------


func test_the_lot_tool_arms_in_community_and_is_dropped_on_leaving() -> void:
	var root := _parcel_root()
	if root == null:
		return
	var tool := root.get_node("%ParcelTool") as ParcelTool
	check_true(tool != null, "the scene has a lot tool")
	ToolService.deactivate()

	GameState.set_mode(GameState.Mode.BUILD)
	root._unhandled_input(_key_event(KEY_L))
	check_eq(ToolService.get_active_tool(), null, "L does nothing in Build mode")

	EventBus.action_requested.emit(ParcelRoot.TOOL_ACTION, null)
	check_eq(ToolService.get_active_tool(), null, "the Lots tile refuses in Build mode")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	root._unhandled_input(_key_event(KEY_L))
	check_eq(ToolService.get_active_tool(), tool, "L arms the lot tool in Community")

	GameState.set_mode(GameState.Mode.LANDSCAPE)
	check_eq(ToolService.get_active_tool(), null, "leaving Community drops the lot tool")

	GameState.set_mode(GameState.Mode.COMMUNITY)
	EventBus.action_requested.emit(ParcelRoot.TOOL_ACTION, null)
	check_eq(ToolService.get_active_tool(), tool, "the tile arms the lot tool in Community")

	GameState.set_mode(GameState.Mode.BUILD)
	check_eq(ToolService.get_active_tool(), null, "leaving Community again drops it")
	root.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


# --- the community-first step gate ------------------------------------------


func test_the_step_gate_waits_for_one_accepted_entry() -> void:
	var session := _session(_closed_plan())
	var snapshot := session.get_planner_snapshot()
	var enabled := _enabled_steps(snapshot)
	check_eq(enabled, [&"area", &"access"], "a closed boundary enables Area and Access only")
	check_true(
		session.request_planner_action(&"select_step", {"step": &"access"}),
		"Access opens on a closed boundary"
	)
	check_false(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets refuses")
	check_eq(session.get_last_refusal(), ENTRY_REFUSAL, "the exact refusal text")
	check_eq(session.get_step(), &"access", "the step did not move")
	check_false(
		session.request_planner_action(&"select_step", {"step": &"review"}),
		"Review refuses the same way"
	)
	check_eq(session.get_last_refusal(), ENTRY_REFUSAL, "Review uses the same text")

	check_true(
		session.apply_edit(
			{
				"kind": &"set_entries",
				"entries": [{"id": "entry_1", "edge_index": 0, "t_along_edge": 0.5, "mode": 0}],
			},
			"Entry"
		),
		"one entry lands through apply_edit"
	)
	check_eq(session.get_plan().entries.size(), 1, "the plan has one entry")
	snapshot = session.get_planner_snapshot()
	check_true(bool(snapshot["entry_accepted"]), "the snapshot reports the accepted entry")
	check_eq(
		_enabled_steps(snapshot),
		[&"area", &"access", &"streets", &"lots", &"gaps_alleys", &"zones"],
		"every step is enabled once an entry is accepted"
	)
	check_true(session.request_planner_action(&"select_step", {"step": &"streets"}), "Streets opens")
	check_eq(session.get_step(), &"streets", "the session moved to Streets")
	check_true(session.request_planner_action(&"select_step", {"step": &"review"}), "Review opens")


func test_an_open_boundary_keeps_every_later_step_shut() -> void:
	var plan := CommunityPlan.new()
	var first := CommunityEdge.new()
	first.start = Vector2(0, 0)
	first.end = Vector2(40, 0)
	var second := CommunityEdge.new()
	second.start = Vector2(40, 0)
	second.end = Vector2(40, 40)
	plan.edges.append(first)
	plan.edges.append(second)
	plan.sanitise()
	var session := _session(plan)
	check_eq(_enabled_steps(session.get_planner_snapshot()), [&"area"], "only Area is enabled")
	check_false(session.request_planner_action(&"select_step", {"step": &"access"}), "Access refuses")
	check_eq(session.get_last_refusal(), "Close the area first.", "the closed-boundary refusal")


func test_the_preset_catalog_matches_preset_library_in_order() -> void:
	var session := CommunityPlannerSession.new()
	var catalog := session.get_preset_catalog()
	var ids := PresetLibrary.ids()
	check_eq(catalog.size(), ids.size(), "one row per preset")
	var got: Array[StringName] = []
	for index in catalog.size():
		var row: Dictionary = catalog[index]
		for key in ["id", "label", "description", "preview"]:
			check_true(row.has(key), "row %d carries %s" % [index, key])
		check_true(row["preview"] is PackedVector2Array, "row %d preview is one polyline" % index)
		check_true(not str(row["label"]).is_empty(), "row %d has a label" % index)
		got.append(StringName(str(row["id"])))
	check_eq(got, ids, "the catalog follows the library order")
	if not ids.is_empty():
		check_eq(StringName(str(catalog[0]["id"])), ids[0], "the first row is the first preset")


# --- helpers ----------------------------------------------------------------


func _physical_key(action: String) -> int:
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return -1
	var event := events[0] as InputEventKey
	return int(event.physical_keycode) if event != null else -1


func _key_event(keycode: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event


func _enabled_steps(snapshot: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw in snapshot.get("steps", []) as Array:
		var row: Dictionary = raw
		if bool(row.get("enabled", false)):
			out.append(StringName(str(row.get("id", &""))))
	return out


## A 40 x 40 m closed boundary, CCW in (x, z), with no entry.
func _closed_plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	var points: Array[Vector2] = [
		Vector2(0, 0), Vector2(40, 0), Vector2(40, 40), Vector2(0, 40),
	]
	for index in points.size():
		var edge := CommunityEdge.new()
		edge.start = points[index]
		edge.end = points[(index + 1) % points.size()]
		plan.edges.append(edge)
	plan.sanitise()
	return plan


func _session(plan: CommunityPlan) -> CommunityPlannerSession:
	var session := CommunityPlannerSession.new()
	session.setup(null, plan)
	session.set_active(true)
	return session


func _community_root() -> CommunityRoot:
	var packed := load(COMMUNITY_ROOT) as PackedScene
	check_true(packed != null, "CommunityRoot.tscn loads")
	if packed == null:
		return null
	var root := packed.instantiate() as CommunityRoot
	var tree_root := get_tree_root()
	if root == null or tree_root == null:
		check_true(false, "CommunityRoot instantiates in a live tree")
		return null
	tree_root.add_child(root)
	return root


func _parcel_root() -> ParcelRoot:
	var packed := load(PARCEL_ROOT) as PackedScene
	check_true(packed != null, "ParcelRoot.tscn loads")
	if packed == null:
		return null
	var root := packed.instantiate() as ParcelRoot
	var tree_root := get_tree_root()
	if root == null or tree_root == null:
		check_true(false, "ParcelRoot instantiates in a live tree")
		return null
	tree_root.add_child(root)
	return root
