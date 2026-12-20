extends "res://tests/TestCase.gd"
## UX3.1 — Getting-started checklist (PLAN §1 F5).
##
## With a fake world, each step ticks when its state appears and not before;
## Show me sends the right goto and arms the real lane tool; the card hides when
## show_tips is false or `start:done` is seen (and when x / Hide for good is used)
## and shows otherwise in a sandbox, including for the finished state and even
## after all steps are done; a sandbox launch lands in Community mode (Build in
## free-build); the docked card never overlaps the other regions at 1280x720,
## 1920x1080 and 2560x1440.

const SIZES: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]
const HUD_SCENE := "res://ui/HUDRoot.tscn"
const REVIEW_BAND_WIDTH := 310.0
const COMMUNITY_ROOT_SCENE := "res://systems/community/CommunityRoot.tscn"
const PARCEL_ROOT_SCENE := "res://systems/zoning/ParcelRoot.tscn"
const UTILITY_ROOT_SCENE := "res://systems/utilities/UtilityRoot.tscn"
const INTERACTION_ROOT_SCENE := "res://systems/interaction/InteractionRoot.tscn"

var _hud: HUDRoot = null
var _settings: GameSettings = null
var _settings_path := ""
var _fakes: Dictionary = {}
var _previous_services: Dictionary = {}


class FakeParcels:
	extends RefCounted
	var communities := 0
	var parcel_count := 0

	func get_community_count() -> int:
		return communities

	func get_parcel_count() -> int:
		return parcel_count

	func get_parcels() -> Array:
		var rows: Array = []
		for index in parcel_count:
			rows.append({"id": StringName("parcel_%d" % index)})
		return rows


class FakeBuildings:
	extends RefCounted
	var instances: Array = []

	func get_all() -> Array:
		return instances

	func get_count() -> int:
		return instances.size()

	func get_instance_count() -> int:
		return instances.size()


class FakeUtilities:
	extends RefCounted
	var served: Dictionary = {}

	func get_parcel_status(parcel_id: StringName) -> Dictionary:
		var row: Variant = served.get(parcel_id)
		if row is Dictionary:
			return row as Dictionary
		return {&"power": false, &"water": false, &"sewage": false}


class FakeBuilding:
	extends RefCounted
	var parcel_id: StringName = &"parcel_0"
	var id: StringName = &"bld_1"

	func _init(p_lot: StringName = &"parcel_0") -> void:
		parcel_id = p_lot


## Minimal pipeline so arming the real planner in a unit test never boots the
## threaded PreviewPipeline.
class FakePipeline:
	extends RefCounted
	signal result_ready(revision: int, result: Dictionary)

	func submit(snapshot: Dictionary) -> int:
		return int(snapshot.get("revision", 0))

	func evaluate_now(_snapshot: Dictionary) -> Dictionary:
		return {}


## Minimal planner session so the real planner HUD binds and shows its first-run tips.
class FakePlannerSession:
	extends RefCounted
	signal planner_state_changed
	var snapshot: Dictionary = {}

	func get_planner_snapshot() -> Dictionary:
		return snapshot.duplicate(true)

	func request_planner_action(_action: StringName, _payload: Dictionary) -> bool:
		return false


class FakeScenarioDef:
	extends RefCounted
	var id: StringName = &"riverside"


class FakeScenarioService:
	extends RefCounted
	var active := false

	func start_sandbox(_free: bool, _highlands: bool) -> bool:
		active = false
		GameState.set_scenario(&"sandbox")
		return true

	func start_scenario(id: StringName) -> bool:
		active = true
		GameState.set_scenario(id)
		return true

	func ensure_edge_avenue() -> bool:
		return true

	func get_active_def() -> Variant:
		return FakeScenarioDef.new() if active else null

	func is_sandbox() -> bool:
		return not active

	func get_objective_count() -> int:
		return 0

	func get_completed_count() -> int:
		return 0

	func get_objective_rows() -> Array:
		return []

	func is_scenario_complete() -> bool:
		return false


# --- step ticks from world state ---------------------------------------------


func test_each_step_ticks_when_its_world_state_appears_and_not_before() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	var buildings := FakeBuildings.new()
	var utilities := FakeUtilities.new()
	_register_fakes(parcels, buildings, utilities)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_true(checklist != null, "the checklist mounts")
	if checklist == null:
		_free_hud()
		return
	check_true(checklist.visible, "the checklist shows in a new sandbox")
	check_eq(checklist.get_step_ids().size(), 5, "five steps")
	check_eq(checklist.get_step_done(), [false, false, false, false, false], "nothing is done at start")

	# 1. Plan a community
	parcels.communities = 1
	checklist.refresh()
	check_eq(checklist.get_step_done(), [true, false, false, false, false], "only step 1 ticks with a community")

	# 2. Draw lots: the parcel_changed signal refreshes without a manual call
	parcels.parcel_count = 1
	EventBus.parcel_changed.emit(&"parcel_0")
	check_eq(checklist.get_step_done(), [true, true, false, false, false], "only step 2 ticks with a parcel")

	# 3. Place a building
	buildings.instances.append(FakeBuilding.new(&"parcel_0"))
	EventBus.building_placed.emit(&"bld_1")
	check_eq(checklist.get_step_done(), [true, true, true, false, false], "only step 3 ticks with a building")

	# 4. Connect water and power: power alone is not enough; both are required
	utilities.served[&"parcel_0"] = {&"power": true, &"water": false, &"sewage": false}
	checklist.refresh()
	check_false(checklist.is_step_done(StartChecklist.STEP_UTILITIES), "power alone does not tick the utility step")
	utilities.served[&"parcel_0"] = {&"power": true, &"water": true, &"sewage": false}
	checklist.refresh()
	check_true(checklist.is_step_done(StartChecklist.STEP_UTILITIES), "power and water tick the utility step")
	check_false(checklist.is_step_done(StartChecklist.STEP_PRESS_PLAY), "play is not ticked yet")

	# 5. Press play: people alone or a running clock alone are not enough
	GameState.set_population(12)
	GameClock.set_speed(0)
	checklist.refresh()
	check_false(checklist.is_step_done(StartChecklist.STEP_PRESS_PLAY), "people with a paused clock do not tick play")
	GameState.set_population(0)
	GameClock.set_speed(1)
	checklist.refresh()
	check_false(checklist.is_step_done(StartChecklist.STEP_PRESS_PLAY), "a running clock with no people does not tick play")
	GameState.set_population(12)
	checklist.refresh()
	check_true(checklist.is_step_done(StartChecklist.STEP_PRESS_PLAY), "a running clock with people ticks play")
	check_eq(checklist.get_step_done(), [true, true, true, true, true], "every step is ticked")

	# All done: the finished sentence shows, start:done is stored, fade after 6 s.
	check_true(checklist.is_finish_shown(), "the finished sentence shows when every step is done")
	check_eq(checklist.get_finish_text(), "You're set. Explore the other tools any time.", "the finished sentence text")
	check_true(StartChecklist.tips_seen().has("start:done"), "all done adds start:done to tips_seen")
	checklist.advance_time(5.9)
	check_true(checklist.visible, "the card is still visible before 6 s")
	checklist.advance_time(0.2)
	check_true(checklist.is_finished_fading(), "the card starts fading after 6 s")
	checklist.advance_time(0.5)
	check_false(checklist.visible, "the card is hidden after the fade")
	check_true(checklist.is_finished_hidden(), "the finished state stays hidden")
	_free_hud()


func test_a_loaded_save_ticks_every_step_at_once() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	parcels.communities = 2
	parcels.parcel_count = 9
	var buildings := FakeBuildings.new()
	buildings.instances.append(FakeBuilding.new(&"parcel_0"))
	var utilities := FakeUtilities.new()
	utilities.served[&"parcel_0"] = {&"power": true, &"water": true, &"sewage": true}
	_register_fakes(parcels, buildings, utilities)
	GameState.set_population(40)
	GameClock.set_speed(1)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_eq(checklist.get_step_done(), [true, true, true, true, true], "a loaded world ticks every step at once")
	check_true(checklist.is_finish_shown(), "and shows the finished sentence")
	check_true(StartChecklist.tips_seen().has("start:done"), "and stores start:done")
	_free_hud()


# --- Show me ------------------------------------------------------------------


func test_show_me_sends_the_right_goto_mode_and_tool_action() -> void:
	_reset_core()
	_checklist_setup()
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	var drawer := hud.get_flyout()
	# The planner binds its HUD on arm; this test only checks that the real tool is
	# active, so keep the planner HUD out of it (its preset rows build thumbnails).
	ServiceLocator.unregister(&"community_planner_hud")
	var seen: Array[StringName] = []
	var listener := func(id: StringName, _target: Object) -> void: seen.append(id)
	EventBus.action_requested.connect(listener)
	# Real lane roots: every Show me must arm the real tool that owns the action,
	# not only send the action id on the bus.
	var tree_root := get_tree_root()
	var world_host := Node3D.new()
	world_host.name = "UX31ShowMeWorld"
	tree_root.add_child(world_host)
	var community_root := _spawn_root(COMMUNITY_ROOT_SCENE, tree_root) as CommunityRoot
	if community_root != null and community_root.session != null:
		community_root.session.set_pipeline(FakePipeline.new())
	var parcel_root := _spawn_root(PARCEL_ROOT_SCENE, tree_root)
	var utility_root := _spawn_root(UTILITY_ROOT_SCENE, tree_root)
	var interaction_root := _spawn_root(INTERACTION_ROOT_SCENE, world_host)
	var building_root := BuildingRoot.new()
	building_root.name = "BuildingRoot"
	world_host.add_child(building_root)
	check_true(community_root != null, "CommunityRoot mounts for the tool check")
	check_true(parcel_root != null, "ParcelRoot mounts for the tool check")
	check_true(utility_root != null, "UtilityRoot mounts for the tool check")
	check_true(interaction_root != null, "InteractionRoot mounts for the tool check")
	check_eq(checklist.get_show_me_button(StartChecklist.STEP_PLAN).text, "Show me", "step 1 has one Show me button")
	for id in checklist.get_step_ids():
		check_true(checklist.get_show_me_button(id) != null, "%s has a Show me button" % String(id))
		check_eq(checklist.get_show_me_button(id).text, "Show me", "%s reads Show me" % String(id))

	# 1. Plan a community: Community mode, Plan open, planner tool active.
	seen.clear()
	checklist.get_show_me_button(StartChecklist.STEP_PLAN).pressed.emit()
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "step 1 switches to Community")
	check_true(drawer.is_open(), "step 1 keeps the catalog open")
	check_eq(drawer.get_active_category_id(), &"plan", "step 1 opens Community > Plan")
	check_true(seen.has(&"tool:community_planner"), "step 1 asks for the planner tool")
	check_eq(_active_tool_id(), &"community_planner", "step 1 arms the planner tool")

	# 2. Draw lots: Community mode, Lots open, lot tool active.
	seen.clear()
	checklist.get_show_me_button(StartChecklist.STEP_LOTS).pressed.emit()
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "step 2 stays in Community")
	check_eq(drawer.get_active_category_id(), &"lots", "step 2 opens Community > Lots")
	check_true(seen.has(&"tool:parcel"), "step 2 asks for the lot tool")
	check_eq(_active_tool_id(), &"parcel", "step 2 arms the lot tool")

	# 3. Place a building: Build mode, Buildings column, placement tool active.
	seen.clear()
	checklist.get_show_me_button(StartChecklist.STEP_BUILDING).pressed.emit()
	check_eq(GameState.mode, GameState.Mode.BUILD, "step 3 switches to Build")
	check_eq(drawer.get_active_category_id(), &"buildings", "step 3 opens Build > Buildings")
	check_eq(drawer.get_active_tab_id(), &"residential", "step 3 selects the building homes column through GOTO_HOMES")
	check_true(seen.has(&"tool:place_building:stock_cottage"), "step 3 asks for the building placement tool")
	check_eq(_active_tool_id(), &"place_building", "step 3 arms the building placement tool")

	# 4. Connect water and power: Community mode, Services column, utility tool active.
	seen.clear()
	checklist.get_show_me_button(StartChecklist.STEP_UTILITIES).pressed.emit()
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "step 4 switches to Community")
	check_eq(drawer.get_active_category_id(), &"services", "step 4 opens Community > Services")
	check_true(seen.has(&"tool:utility"), "step 4 asks for the utility tool")
	check_eq(_active_tool_id(), &"utility", "step 4 arms the utility tool")

	# 5. Press play: starts the clock, no catalog goto.
	seen.clear()
	GameClock.set_speed(0)
	checklist.get_show_me_button(StartChecklist.STEP_PRESS_PLAY).pressed.emit()
	check_true(GameClock.get_speed_index() > 0, "step 5 presses play")
	check_true(seen.is_empty(), "step 5 sends no tool action")

	ToolService.deactivate()
	EventBus.action_requested.disconnect(listener)
	for node in [community_root, parcel_root, utility_root, interaction_root]:
		if node != null and is_instance_valid(node):
			node.free()
	building_root.free()
	world_host.free()
	_free_hud()


# --- visibility ---------------------------------------------------------------


func test_panel_hides_with_tips_off_or_start_done_and_shows_in_a_sandbox() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	var buildings := FakeBuildings.new()
	var utilities := FakeUtilities.new()
	_register_fakes(parcels, buildings, utilities)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_true(checklist.visible, "visible in a new sandbox with tips on and no start:done")

	# game/show_tips false hides it, true shows it again.
	_settings.set_value(GameSettings.KEY_SHOW_TIPS, false)
	check_false(checklist.visible, "hidden when show_tips is false")
	_settings.set_value(GameSettings.KEY_SHOW_TIPS, true)
	check_true(checklist.visible, "shown again when show_tips is true")

	# start:done hides it.
	_settings.set_value(GameSettings.KEY_TIPS_SEEN, PackedStringArray(["start:done"]))
	check_false(checklist.visible, "hidden when start:done is in tips_seen")
	# Settings > Accessibility > Show tips again brings it back.
	_settings.reset_tips()
	check_true(checklist.visible, "Show tips again brings the checklist back")

	# Scenarios get no checklist.
	var scenarios := FakeScenarioService.new()
	scenarios.active = true
	ServiceLocator.register(&"scenarios", scenarios)
	GameState.set_scenario(&"riverside")
	checklist.refresh()
	check_false(checklist.visible, "a scenario gets no checklist")
	scenarios.active = false
	GameState.set_scenario(&"sandbox")
	checklist.refresh()
	check_true(checklist.visible, "the sandbox shows it again")

	# The x button hides it for this session only.
	checklist.get_close_button().pressed.emit()
	check_false(checklist.visible, "the x button hides the card")
	check_true(checklist.is_session_hidden(), "the x button is session-scoped")
	check_false(StartChecklist.tips_seen().has("start:done"), "the x button does not add start:done")
	checklist.hide_for_session()
	StartChecklist.reset_session_memory()
	checklist.refresh()
	check_true(checklist.visible, "a fresh session shows it again")

	# "Hide for good" adds start:done, and a reloaded HUD stays hidden.
	checklist.get_hide_for_good_button().pressed.emit()
	check_false(checklist.visible, "Hide for good hides the card")
	check_true(StartChecklist.tips_seen().has("start:done"), "Hide for good adds start:done")
	check_eq(checklist.hide_for_good_button_text(), "Hide for good", "the footer button reads Hide for good")
	_free_hud()
	# Restart: same settings file, a new HUD and a new world.
	_free_settings()
	StartChecklist.reset_session_memory()
	_make_settings(false)
	hud = _make_hud()
	if hud == null:
		return
	checklist = hud.get_start_checklist()
	check_false(checklist.visible, "the finished checklist does not return after a restart")
	_free_hud()


# --- finished state obeys the visibility rules --------------------------------


func test_the_x_button_keeps_an_all_done_world_hidden() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	var buildings := FakeBuildings.new()
	var utilities := FakeUtilities.new()
	_register_fakes(parcels, buildings, utilities)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_true(checklist.visible, "the checklist starts visible")
	checklist.get_close_button().pressed.emit()
	check_false(checklist.visible, "the x button hides the card")
	# Now the world reaches all five steps done.
	parcels.communities = 1
	parcels.parcel_count = 1
	buildings.instances.append(FakeBuilding.new(&"parcel_0"))
	utilities.served[&"parcel_0"] = {&"power": true, &"water": true, &"sewage": true}
	GameState.set_population(8)
	GameClock.set_speed(1)
	checklist.refresh()
	check_eq(checklist.get_step_done(), [true, true, true, true, true], "every step is done")
	check_false(checklist.visible, "the x button keeps the card hidden when all steps are done")
	check_false(checklist.is_finish_shown(), "the x button blocks the finished state")
	check_eq(checklist.get_finish_text(), "", "no finished sentence shows after the x button")
	check_false(StartChecklist.tips_seen().has("start:done"), "all done after the x button does not store start:done")
	_free_hud()


func test_the_x_button_during_the_finished_pause_ignores_later_world_signals() -> void:
	_reset_core()
	_checklist_setup()
	_register_all_done_world()
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_true(checklist.is_finish_shown(), "an all-done sandbox shows the finished sentence")
	checklist.advance_time(6.2)
	check_true(checklist.is_finished_fading(), "the card is in its fade")
	checklist.get_close_button().pressed.emit()
	check_false(checklist.visible, "the x button hides the card during the fade")
	check_eq(checklist.get_finish_text(), "", "no finished sentence shows after the x button")
	EventBus.parcel_changed.emit(&"parcel_0")
	EventBus.hour_changed.emit(1, 1, 1, 1)
	EventBus.speed_changed.emit(1, false)
	check_false(checklist.visible, "a world signal does not bring the card back after the x button")
	check_eq(checklist.get_finish_text(), "", "the finished sentence stays gone after a world signal")
	_free_hud()


func test_a_scenario_with_an_all_done_world_never_shows_the_finished_card() -> void:
	_reset_core()
	_checklist_setup()
	_register_all_done_world()
	var scenarios := FakeScenarioService.new()
	scenarios.active = true
	_remember_service(&"scenarios")
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.register(&"scenarios", scenarios)
	GameState.set_scenario(&"riverside")
	var hud := _make_hud()
	if hud == null:
		_restore_service(&"scenarios")
		return
	var checklist := hud.get_start_checklist()
	check_eq(checklist.get_step_done(), [true, true, true, true, true], "the scenario world is all done")
	check_false(checklist.visible, "a scenario with an all-done world does not show the card")
	check_false(checklist.is_finish_shown(), "a scenario does not enter the finished state")
	check_eq(checklist.get_finish_text(), "", "no finished sentence in a scenario")
	check_false(StartChecklist.tips_seen().has("start:done"), "a scenario never stores start:done")
	checklist.refresh()
	check_false(checklist.visible, "a refresh keeps the scenario card hidden")
	_free_hud()
	_restore_service(&"scenarios")


func test_show_tips_off_with_an_all_done_world_stays_hidden() -> void:
	_reset_core()
	_checklist_setup()
	_settings.set_value(GameSettings.KEY_SHOW_TIPS, false)
	_register_all_done_world()
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_eq(checklist.get_step_done(), [true, true, true, true, true], "the world is all done")
	check_false(checklist.visible, "show_tips false hides the card even when all steps are done")
	check_false(checklist.is_finish_shown(), "show_tips false keeps the finished state hidden")
	check_eq(checklist.get_finish_text(), "", "show_tips false shows no finished sentence")
	check_false(StartChecklist.tips_seen().has("start:done"), "show_tips false does not store start:done")
	_settings.set_value(GameSettings.KEY_SHOW_TIPS, true)
	check_true(checklist.is_finish_shown(), "turning tips back on shows the finished sentence")
	check_true(StartChecklist.tips_seen().has("start:done"), "and stores start:done then")
	_free_hud()


# --- sandbox launch mode ------------------------------------------------------


func test_free_build_introduces_services_after_first_home() -> void:
	_reset_core()
	_checklist_setup()
	GridManager.configure_district({"lot": Vector2(18, 28)})
	var buildings := FakeBuildings.new()
	_register_fakes(FakeParcels.new(), buildings, FakeUtilities.new())
	var checklist := StartChecklist.new()
	checklist.refresh()
	check_false(checklist.visible, "leave the first street and home to the short guide")
	buildings.instances.append(FakeBuilding.new())
	checklist.refresh()
	check_true(checklist.visible, "offer utility help after the first house")
	check_false(checklist.get_show_me_button(StartChecklist.STEP_PLAN).get_parent().visible, "no required community")
	check_true(checklist.get_show_me_button(StartChecklist.STEP_UTILITIES).get_parent().visible, "services are next")
	checklist.free()
	_reset_core()


func test_sandbox_launch_lands_in_community_or_build_for_free_build() -> void:
	_reset_core()
	var scenarios := FakeScenarioService.new()
	_remember_service(&"scenarios")
	ServiceLocator.unregister(&"scenarios")
	ServiceLocator.register(&"scenarios", scenarios)
	GameState.set_scenario(&"sandbox")

	# A plain sandbox opens in Community mode.
	GridManager.configure_district({})
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var main := Main.new()
	main._apply_launch({"kind": LaunchOptions.Kind.SANDBOX})
	check_eq(GameState.mode, GameState.Mode.COMMUNITY, "a sandbox launch lands in Community mode")
	main.free()

	# A free-build sandbox (fixed house-lot preset) opens in Build mode.
	GridManager.configure_district({"lot": Vector2(18.0, 28.0)})
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var main_free := Main.new()
	main_free._apply_launch({"kind": LaunchOptions.Kind.SANDBOX})
	check_eq(GameState.mode, GameState.Mode.BUILD, "a free-build sandbox launch lands in Build mode")
	main_free.free()

	# The starting catalog column: Community > Plan, or Build > Lots in free-build.
	var hud := _make_hud()
	if hud == null:
		return
	var drawer := hud.get_flyout()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	check_true(hud.open_catalog_tab(&"plan"), "open_catalog_tab selects Plan in Community")
	check_eq(drawer.get_active_category_id(), &"plan", "Community opens Plan")
	GameState.set_mode(GameState.Mode.BUILD)
	check_true(hud.open_catalog_tab(&"lots"), "open_catalog_tab selects Lots in free-build Build")
	check_eq(drawer.get_active_category_id(), &"lots", "free-build Build opens Lots")
	_free_hud()
	_restore_service(&"scenarios")
	GridManager.configure_district({})
	LaunchOptions.reset()


# --- region -------------------------------------------------------------------


func test_checklist_region_never_overlaps_at_three_resolutions() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	var buildings := FakeBuildings.new()
	var utilities := FakeUtilities.new()
	_register_fakes(parcels, buildings, utilities)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	check_true(checklist.visible, "the checklist is visible for the region check")
	hud.get_toast_stack().push_toast(0, "Saved.")
	for viewport in SIZES:
		hud.layout_for_size(viewport)
		var where := str(viewport)
		var rect := Rect2(checklist.position, checklist.size)
		var view := _rect(hud.get_view_panel())
		var catalog := hud.get_catalog_rect()
		var toasts := _rect(hud.get_toast_stack())
		var review_band := Rect2(viewport.x - REVIEW_BAND_WIDTH, 0.0, REVIEW_BAND_WIDTH, viewport.y - Tokens.BOTTOM_PANEL_H)
		var dock_y := maxf(view.end.y, _top_left_panel_bottom(hud))
		check_almost(rect.position.x, 0.0, 0.5, "checklist docks to the left edge at %s" % where)
		check_true(rect.position.y >= view.end.y, "checklist sits under the view panel at %s" % where)
		check_almost(rect.position.y, dock_y + HUDRoot.EDGE, 0.5, "checklist gap under the view panel and top-left panel at %s" % where)
		check_true(rect.size.x > 200.0 and rect.size.y > 0.0, "checklist has a real size at %s" % where)
		check_true(rect.end.x <= viewport.x and rect.end.y <= viewport.y, "checklist stays on screen at %s" % where)
		check_true(rect.end.y <= catalog.position.y + 0.5, "checklist stays above the catalog at %s" % where)
		check_false(rect.grow(-0.5).intersects(catalog.grow(-0.5)), "checklist never covers the catalog at %s" % where)
		check_false(rect.grow(-0.5).intersects(toasts.grow(-0.5)), "checklist never covers toasts at %s" % where)
		check_false(rect.grow(-0.5).intersects(review_band.grow(-0.5)), "checklist never covers the review card band at %s" % where)
		var others := {
			"view": view,
			"strip": _rect(hud.get_tool_strip()),
			"money": _rect(hud.get_money_panel()),
			"bottom": _rect(hud.get_bottom_bar()),
			"status": _rect(hud.get_status_panel()),
		}
		for key in others:
			check_false(rect.grow(-0.5).intersects((others[key] as Rect2).grow(-0.5)),
				"checklist does not overlap %s at %s" % [key, where])
	_free_hud()


## Gate fix: the planner tips (and rail) clear the scenario HUD's top-left panel
## (the sandbox guide or the goals card), and the checklist docks below the tips.
func test_planner_tips_dock_below_the_scenario_panel_and_clear_the_checklist() -> void:
	_reset_core()
	_checklist_setup()
	PlannerTips.reset_session_memory()
	var hud := _make_hud()
	if hud == null:
		return
	var scenario_hud := hud.get_scenario_hud()
	check_true(scenario_hud != null, "the scenario HUD mounts")
	if scenario_hud == null:
		_free_hud()
		return
	scenario_hud.visible = true
	var corner := PanelContainer.new()
	corner.name = "TestGoalsPanel"
	corner.position = Vector2(12.0, 46.0)
	corner.size = Vector2(320.0, 130.0)
	scenario_hud.add_child(corner)
	var host := hud.get_community_planner_host()
	check_true(host != null, "the HUD owns a planner host")
	if host == null:
		corner.queue_free()
		_free_hud()
		return
	var fake := FakePlannerSession.new()
	fake.snapshot = {
		"active": true,
		"step": &"area",
		"steps": [
			{"id": &"area", "label": "Area", "enabled": true, "done": false},
			{"id": &"access", "label": "Access", "enabled": false, "done": false},
			{"id": &"streets", "label": "Streets", "enabled": false, "done": false},
		],
		"quote": {"items": [], "total_cents": 0},
	}
	check_true(host.bind_session(fake), "a planner session binds")
	hud.layout_for_size(Vector2(1280, 720))
	var tips := host.get_hud().get_tips()
	check_true(tips != null and tips.visible, "the planner tips are visible")
	if tips == null:
		host.unbind_session()
		corner.queue_free()
		_free_hud()
		return
	var panel_rect := Rect2(corner.position, corner.size)
	var panel_bottom := panel_rect.end.y
	var tips_rect := Rect2(tips.position, tips.size)
	check_true(tips_rect.size.x > 0.0 and tips_rect.size.y > 0.0, "the planner tips have a size")
	check_true(tips_rect.position.y >= panel_bottom - 0.5, "the planner tips sit below the goals panel")
	check_almost(tips_rect.position.y, panel_bottom + HUDRoot.EDGE, 0.5, "the planner tips keep the edge gap under the panel")
	check_false(tips_rect.grow(-0.5).intersects(panel_rect.grow(-0.5)), "the planner tips do not overlap the goals panel")
	var checklist := hud.get_start_checklist()
	var check_rect := Rect2(checklist.position, checklist.size)
	check_true(check_rect.position.y >= tips_rect.end.y - 0.5, "the checklist sits below the planner tips")
	check_almost(check_rect.position.y, tips_rect.end.y + HUDRoot.EDGE, 0.5, "the checklist keeps the edge gap under the tips")
	check_false(check_rect.grow(-0.5).intersects(tips_rect.grow(-0.5)), "the checklist does not overlap the planner tips")
	check_false(check_rect.grow(-0.5).intersects(panel_rect.grow(-0.5)), "the checklist does not overlap the goals panel")
	check_true(check_rect.end.y <= hud.get_catalog_rect().position.y + 0.5, "the shifted checklist stays above the catalog")
	# Without a scenario panel the inset falls back to the planner's own rail top
	# and must stay stable across relayouts (no inset feedback loop).
	corner.visible = false
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(tips.position.y, CommunityPlannerHud.RAIL_TOP, 0.5, "without a scenario panel the planner tips rest at the rail top")
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(tips.position.y, CommunityPlannerHud.RAIL_TOP, 0.5, "a second relayout keeps the planner tips at the rail top")
	host.unbind_session()
	corner.queue_free()
	PlannerTips.reset_session_memory()
	_free_hud()


func test_checklist_docks_below_the_visible_top_left_overlay() -> void:
	_reset_core()
	_checklist_setup()
	var parcels := FakeParcels.new()
	var buildings := FakeBuildings.new()
	var utilities := FakeUtilities.new()
	_register_fakes(parcels, buildings, utilities)
	var hud := _make_hud()
	if hud == null:
		return
	var checklist := hud.get_start_checklist()
	var view := _rect(hud.get_view_panel())
	var under_view := view.end.y + HUDRoot.EDGE
	var scenario_hud := hud.get_scenario_hud()
	check_true(scenario_hud != null, "the scenario hud mounts")
	var panel: Control = null
	if scenario_hud != null:
		panel = scenario_hud.get_node_or_null("ScenarioPanel") as Control
	check_true(panel != null, "the top-left scenario panel exists")
	if panel == null:
		_free_hud()
		return
	# Without a top-left panel the checklist sits directly under the view panel.
	panel.visible = false
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(checklist.position.y, under_view, 0.5, "with no overlay the checklist sits under the view panel")
	# A visible top-left panel under the view panel (the sandbox guide or the
	# goals card): the checklist docks below it instead of under its rows. A plain
	# panel stands in for the scenario HUD's card so this does not depend on its
	# headless text wrapping.
	scenario_hud.visible = true
	var corner := PanelContainer.new()
	corner.name = "TestCornerPanel"
	corner.position = Vector2(12.0, 46.0)
	corner.size = Vector2(280.0, 120.0)
	scenario_hud.add_child(corner)
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(checklist.position.y, 46.0 + 120.0 + HUDRoot.EDGE, 0.5, "the checklist docks below a visible top-left panel")
	check_true(checklist.position.y >= 46.0 + 120.0, "no row is under the top-left panel")
	check_true(checklist.position.y + checklist.size.y <= hud.get_catalog_rect().position.y + 0.5,
		"the shifted checklist still stays above the catalog at 1280x720")
	corner.visible = false
	hud.layout_for_size(Vector2(1280, 720))
	check_almost(checklist.position.y, under_view, 0.5, "the checklist returns under the view panel when the panel hides")
	corner.queue_free()
	_free_hud()


# --- helpers ------------------------------------------------------------------


func _rect(control: Control) -> Rect2:
	return Rect2(control.position, control.size)


func _active_tool_id() -> StringName:
	var active := ToolService.get_active_tool()
	return active.tool_id if active != null else &""


func _spawn_root(scene_path: String, parent: Node) -> Node:
	var packed := load(scene_path) as PackedScene
	if packed == null or parent == null:
		return null
	var node := packed.instantiate()
	if node == null:
		return null
	parent.add_child(node)
	return node


func _register_all_done_world() -> void:
	var parcels := FakeParcels.new()
	parcels.communities = 1
	parcels.parcel_count = 1
	var buildings := FakeBuildings.new()
	buildings.instances.append(FakeBuilding.new(&"parcel_0"))
	var utilities := FakeUtilities.new()
	utilities.served[&"parcel_0"] = {&"power": true, &"water": true, &"sewage": true}
	_register_fakes(parcels, buildings, utilities)
	GameState.set_population(8)
	GameClock.set_speed(1)


## Bottom of the scenario HUD's visible top-left panel, in HUD coordinates; zero
## when it draws none.
func _top_left_panel_bottom(hud: HUDRoot) -> float:
	var scenario_hud := hud.get_scenario_hud()
	if scenario_hud == null or not scenario_hud.visible:
		return 0.0
	var panel := scenario_hud.get_node_or_null("ScenarioPanel") as Control
	if panel == null or not panel.is_visible_in_tree():
		return 0.0
	return panel.position.y + panel.size.y


func _reset_core() -> void:
	_free_hud()
	_free_settings()
	_restore_all_services()
	StartChecklist.reset_session_memory()
	CommandStack.clear()
	GameState.play_state = GameState.PlayState.PLAYING
	GameState.set_scenario(&"sandbox")
	GameState.set_population(0)
	GameState.set_mode(GameState.Mode.COMMUNITY)
	GameClock.reset(1)
	GridManager.configure_district({})
	GridManager.reset()
	EconomyManager.reset()


func _checklist_setup() -> void:
	_make_settings(true)


func _make_settings(fresh: bool) -> void:
	if _settings_path.is_empty():
		_settings_path = session_dir("ux31_settings") + "/settings.cfg"
	var directory := _settings_path.get_base_dir()
	if fresh:
		if not DirAccess.dir_exists_absolute(directory):
			DirAccess.make_dir_recursive_absolute(directory)
		if FileAccess.file_exists(_settings_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(_settings_path))
	_settings = GameSettings.new()
	_settings.settings_path = _settings_path
	var root := get_tree_root()
	if root != null:
		root.add_child(_settings)
	check_eq(_settings.load_settings(), OK, "throwaway settings load")


func _free_settings() -> void:
	if _settings != null and is_instance_valid(_settings):
		_settings.free()
	_settings = null


func _register_fakes(parcels: FakeParcels, buildings: FakeBuildings, utilities: FakeUtilities) -> void:
	_fakes = {"parcels": parcels, "buildings": buildings, "utilities": utilities}
	for key in _fakes:
		_remember_service(StringName(key))
		ServiceLocator.unregister(StringName(key))
		ServiceLocator.register(StringName(key), _fakes[key])


func _remember_service(key: StringName) -> void:
	if not _previous_services.has(key):
		_previous_services[key] = ServiceLocator.get_service(key)


func _restore_service(key: StringName) -> void:
	if not _previous_services.has(key):
		return
	var previous: Variant = _previous_services[key]
	_previous_services.erase(key)
	ServiceLocator.unregister(key)
	if previous != null and is_instance_valid(previous as Object):
		ServiceLocator.register(key, previous as Object)


func _restore_all_services() -> void:
	for key in _fakes.keys():
		ServiceLocator.unregister(StringName(key), _fakes[key])
	_fakes.clear()
	for key in _previous_services.keys():
		_restore_service(StringName(key))


func _make_hud() -> HUDRoot:
	var root := get_tree_root()
	if root == null:
		return null
	var packed := load(HUD_SCENE) as PackedScene
	check_true(packed != null, "HUDRoot.tscn loads")
	if packed == null:
		return null
	var hud := packed.instantiate() as HUDRoot
	root.add_child(hud)
	hud.layout_for_size(Vector2(1280, 720))
	_hud = hud
	return hud


func _free_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		_hud.free()
	_hud = null


func test_a_finished_step_has_no_show_me_and_unfinished_utilities_say_what_to_place() -> void:
	_checklist_setup()
	var checklist := StartChecklist.new()
	get_tree_root().add_child(checklist)
	checklist._step_done[StartChecklist.STEP_PLAN] = true
	checklist._update_ui()
	check_true(checklist.get_show_me_button(StartChecklist.STEP_PLAN).disabled, "a ticked step offers nothing to press")
	check_false(checklist.get_show_me_button(StartChecklist.STEP_LOTS).disabled, "the next step still does")
	var utilities := UtilityService.new()
	get_tree_root().add_child(utilities)
	_remember_service(&"utilities")
	ServiceLocator.register(&"utilities", utilities)
	check_true(checklist.missing_sources().size() >= 2, "an empty district is missing its sources (%s)" % [checklist.missing_sources()])
	check_true(checklist._utilities_detail().begins_with("First place near your lots: "), "and the step says so")
	ServiceLocator.unregister(&"utilities", utilities)
	utilities.get_parent().remove_child(utilities)
	utilities.free()
	_restore_all_services()
	checklist.get_parent().remove_child(checklist)
	checklist.free()
	_free_settings()
	_reset_core()
