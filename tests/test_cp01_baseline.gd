extends "res://tests/TestCase.gd"
## CP0.1 baseline: the Community Planner reservations exist before any planner code does.
## Contract: skills/01 §9-§10 and §14, skills/10 §1, skills/11 §8-§9, CR-063..068.

const COMMUNITY_ROOT := "res://systems/community/CommunityRoot.tscn"
const ABSENT_ROOT := "res://systems/community/__cp01_absent_root.tscn"
const SCENE_PATH := "res://scenes/Main.tscn"
const ROAD_TOOL_PATH := "res://systems/roads/RoadTool.gd"
const PLANNER_KEYS: Array[StringName] = [
	&"communities", &"community_planner", &"community_planner_hud", &"road_batch",
]


func test_lane_roots_reserve_the_community_root() -> void:
	check_true(Main.LANE_ROOTS.has(COMMUNITY_ROOT), "LANE_ROOTS reserves CommunityRoot.tscn")
	check_eq(
		Main.LANE_ROOTS[Main.LANE_ROOTS.size() - 1],
		COMMUNITY_ROOT,
		"the planner root is appended after the Wave 5 roots"
	)


func test_install_lane_root_skips_a_missing_scene_quietly() -> void:
	var main := _spawn_main()
	if main == null:
		return
	check_false(ResourceLoader.exists(ABSENT_ROOT), "the absent probe path really is missing")
	check_false(main.install_lane_root(ABSENT_ROOT), "a missing scene returns false, not an error")
	check_true(main.get_node_or_null("%World/__cp01_absent_root") == null, "nothing is mounted")
	# CP2.1 lands the reserved scene in Wave 2, so Main mounts it at boot instead of
	# skipping it. Its services are asserted in test_cp21_session.gd.
	check_true(ResourceLoader.exists(COMMUNITY_ROOT), "the reserved planner root exists")
	check_true(
		main.get_node_or_null("%World/CommunityRoot") is CommunityRoot,
		"Main mounted the planner root from the reserved path"
	)
	main.free()


func test_planner_service_keys_resolve_after_boot() -> void:
	# CP2.1 is the wave where LANE_ROOTS[11] boots a real node, so the CP0.1
	# "keys unregistered at boot" probe is replaced by this lane's contract: the two
	# keys it owns resolve, the save provider is registered, and freeing the root
	# unregisters both. &"community_planner_hud" (CP1.5) and &"road_batch" (CP2.3)
	# run in parallel and may legitimately be absent; this test never asserts on them.
	var main := _spawn_main()
	if main == null:
		return
	check_true(main.is_inside_tree(), "Main is mounted while the keys are checked")
	for key in [&"communities", &"community_planner"]:
		check_true(
			ServiceLocator.has_service(key), "%s resolves while Main is mounted" % key
		)
	check_true(SaveService.has_provider(&"communities"), "SaveService has the communities provider")
	main.free()
	for key in [&"communities", &"community_planner"]:
		check_false(
			ServiceLocator.has_service(key), "%s is unregistered when the root is freed" % key
		)
	check_false(SaveService.has_provider(&"communities"), "the save provider is unregistered with the root")


func test_p_is_not_bound_to_anything_else() -> void:
	check_true(
		GameState.is_authoring_mode(GameState.Mode.COMMUNITY),
		"Community is an authoring mode since HUD v2"
	)
	check_true(GameState.is_authoring_mode(GameState.Mode.BUILD), "Build is an authoring mode")
	check_true(
		GameState.is_authoring_mode(GameState.Mode.LANDSCAPE), "Landscape is an authoring mode"
	)

	var bound: Array[String] = []
	for action in InputMap.get_actions():
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key := event as InputEventKey
				if key.keycode == KEY_P or key.physical_keycode == KEY_P:
					bound.append(String(action))
	check_true(bound.is_empty(), "no InputMap action binds P: %s" % ", ".join(bound))

	var road_tool := load(ROAD_TOOL_PATH) as GDScript
	check_true(road_tool != null, "RoadTool loads")
	var allowed: Array[String] = [ROAD_TOOL_PATH]
	if ResourceLoader.exists(COMMUNITY_ROOT):
		allowed.append("res://systems/community/CommunityRoot.gd")
	var regex := RegEx.create_from_string("\\bKEY_P\\b")
	var offenders: Array[String] = []
	for path in _gd_files():
		if regex.search(FileAccess.get_file_as_string(path)) != null and not allowed.has(path):
			offenders.append(path)
	check_true(
		offenders.is_empty(),
		"only the road tool and CommunityRoot read KEY_P: %s" % ", ".join(offenders)
	)


func test_road_tool_keeps_p_for_profile_cycling() -> void:
	var road_tool := load(ROAD_TOOL_PATH) as GDScript
	if road_tool == null:
		check_true(false, "RoadTool loads")
		return
	var constants: Dictionary = road_tool.get_script_constant_map()
	check_eq(int(constants.get("KEY_PROFILE", 0)), KEY_P, "RoadTool.KEY_PROFILE is still P")


func test_contract_reserves_the_planner_names() -> void:
	var text := FileAccess.get_file_as_string("res://skills/01-architecture-contracts.md")
	# The header version may advance (v5, ...): a later additive bump is not a regression.
	# What this pack depends on is that the contract is frozen and at least v4.
	var header_regex := RegEx.create_from_string("\\(v(\\d+), FROZEN\\)")
	var header := text.get_slice("\n", 0)
	var found := header_regex.search(header)
	check_true(found != null, "the contract header is a frozen version: %s" % header)
	if found != null:
		check_true(int(found.get_string(1)) >= 4, "the contract is at least v4")
	for key in PLANNER_KEYS:
		check_true(text.contains("&\"%s\"" % key), "contract §9 reserves %s" % key)
	check_true(
		text.contains("res://systems/community/CommunityRoot.tscn"),
		"contract §10 names the planner lane root"
	)
	check_true(text.contains("## 14. Community Planner seam"), "contract §14 exists")
	# The seams Wave 2+ call without a mid-wave CR; losing one here re-opens that work.
	for seam in ["func register_batch", "func remove_batch", "func community_parcels"]:
		check_true(text.contains(seam), "contract §14 pre-approves %s" % seam)
	check_true(text.contains("&\"alley\""), "contract §14 pre-approves the alley profile")
	for action in ["tool:community_planner", "edit_community", "delete_community"]:
		check_true(text.contains(action), "contract §14 pre-approves EventBus id %s" % action)
	check_true(
		FileAccess.file_exists("res://skills/12-community-planner.md"),
		"skills/12-community-planner.md exists"
	)
	var lanes := FileAccess.get_file_as_string("res://skills/10-agent-lanes-and-handoffs.md")
	check_true(lanes.contains("| Planner | `P` |"), "skills/10 assigns lane P")
	var tools := FileAccess.get_file_as_string("res://skills/11-tools-and-input.md")
	check_true(tools.contains("&\"community_planner\""), "skills/11 reserves the planner tool id")


func _spawn_main() -> Control:
	var packed := load(SCENE_PATH) as PackedScene
	check_true(packed != null, "Main.tscn loads")
	if packed == null:
		return null
	var main := packed.instantiate() as Control
	if main == null:
		check_true(false, "Main.tscn instantiates a Control")
		return null
	var root := get_tree_root()
	if root == null:
		check_true(false, "scene tree root exists")
		main.free()
		return null
	root.add_child(main)
	return main


func _gd_files() -> Array[String]:
	var out: Array[String] = []
	for root in ["res://core", "res://data", "res://systems", "res://ui", "res://scenes"]:
		_collect_gd(root, out)
	return out


func _collect_gd(root: String, out: Array[String]) -> void:
	var directory := DirAccess.open(root)
	if directory == null:
		return
	for file_name in directory.get_files():
		if file_name.ends_with(".gd"):
			out.append(root.path_join(file_name))
	for subdirectory in directory.get_directories():
		_collect_gd(root.path_join(subdirectory), out)
