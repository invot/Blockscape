extends "res://tests/TestCase.gd"
## BM11.1: the drawer is rebuilt once for a load or an edit; both histories hold 100 steps.

const HUD := preload("res://ui/HUDRoot.tscn")
const VIEW := Vector2(1280, 720)


## Counts what the drawer builds. Same script otherwise, so nothing of it is faked.
class CountedHud:
	extends HUDRoot
	var rebuilt := 0

	func _refresh_flyout() -> void:
		rebuilt += 1
		super()


## A sandbox start sets the whole session up; every district start does it anew (Main._ready).
## Later test files build on open land, so all of it goes back.
func run_all() -> Dictionary:
	var ids := Ids.snapshot()
	var state := GameState.save_state()
	var clock := GameClock.save_state()
	var money := EconomyManager.save_state()
	var district := GridManager.district_settings()
	var launch: Array = [LaunchOptions.kind, LaunchOptions.sandbox_settings.duplicate()]
	var result: Dictionary = super()
	LaunchOptions.kind = launch[0]
	LaunchOptions.sandbox_settings = launch[1]
	GridManager.configure_district(district)
	GameState.load_state(state)
	GameClock.load_state(clock)
	EconomyManager.load_state(money)
	CommandStack.clear()
	SaveService.mark_clean()
	Ids.restore(ids)
	return result


func _hud(counted: bool = true) -> HUDRoot:
	var hud := HUD.instantiate() as HUDRoot
	if counted:
		hud.set_script(CountedHud)
	(Engine.get_main_loop() as SceneTree).root.add_child(hud)
	hud.layout_for_size(VIEW)
	return hud


func _done(hud: HUDRoot) -> void:
	hud.free()
	var pool := BuildingPoolHost.find_registered()
	if pool != null and is_instance_valid(pool):
		ServiceLocator.unregister(BuildingPoolHost.SERVICE_KEY, pool)
		if not pool.is_queued_for_deletion():
			pool.free()
	GameState.set_mode(GameState.Mode.COMMUNITY)


# --- the drawer ---------------------------------------------------------------


func test_a_load_and_an_edit_rebuild_the_drawer_once_at_most() -> void:
	var hud := _hud() as CountedHud
	GameState.set_mode(GameState.Mode.BUILD)
	check_true(hud.get_flyout().is_open(), "the drawer is open")
	hud._finish_lot_refresh()
	var was := hud.rebuilt
	for i in 370:
		EventBus.parcel_removed.emit(StringName("lot_%d" % i))
	for i in 370:
		EventBus.parcel_changed.emit(StringName("lot_%d" % i))
	EventBus.road_network_changed.emit()
	check_eq(hud.rebuilt, was, "nothing is rebuilt while the lots of a load come in")
	check_true(hud._change_refresh_pending, "one look is due")
	hud._finish_lot_refresh()
	check_eq(hud.rebuilt, was, "nothing shown has changed: no rebuild")
	# An edit that changes what is shown.
	hud._drawer_facts = [-1, -1]
	for id: StringName in [&"a", &"b"]:
		EventBus.parcel_changed.emit(id)
		EventBus.building_placed.emit(id)
	hud._finish_lot_refresh()
	check_eq(hud.rebuilt, was + 1, "one edit, one rebuild")
	hud._finish_lot_refresh()
	check_eq(hud.rebuilt, was + 1, "and not again")
	_done(hud)


func test_a_rebuild_keeps_tab_search_focus_and_page() -> void:
	var hud := _hud(false)
	GameState.set_mode(GameState.Mode.LANDSCAPE)
	var drawer := hud.get_flyout()
	check_true(drawer.select_tab(&"plants"), "Terrain has plants")
	var row := hud._drawer_tiles()
	check_true(row != null and row.get_row().get_child_count() > 2, "with several tiles")
	row.step(1)
	var page := row.get_snap_index()
	hud._refresh_flyout()
	check_eq(row.get_snap_index(), page, "same page")
	drawer.set_search_query("Tre")
	var field := drawer.get_search_field().get_line_edit()
	field.caret_column = 2
	hud._refresh_flyout()
	check_eq([drawer.get_active_tab_id(), field.text, field.caret_column, drawer.get_search_text()],
		[&"plants", "Tre", 2, "tre"], "tab, search and caret stay")
	# Tiles take no keyboard focus; the lists and switches of the settings do.
	drawer.clear_search()
	GameState.set_mode(GameState.Mode.SETTINGS)
	drawer.select_tab(&"graphics")
	var list := _shown_list(drawer)
	check_true(list != null, "Graphics has a list")
	list.grab_focus()
	hud._refresh_flyout()
	var after := _shown_list(drawer)
	check_true(after != list and after.has_focus(), "the same list, built anew, has the focus")
	_done(hud)


func _shown_list(drawer: Node) -> OptionButton:
	for list: OptionButton in drawer.find_children("*", "OptionButton", true, false):
		if list.is_visible_in_tree() and list.has_meta(&"setting_id"):
			return list
	return null


func test_the_scenario_card_leaves_the_tool_row_free() -> void:
	var hud := _hud(false)
	var card := hud.get_scenario_hud().get_node(^"ScenarioPanel") as Control
	card.show()
	for view: Vector2 in [Vector2(1280, 720), Vector2(1024, 700), Vector2(1920, 1080)]:
		hud.layout_for_size(view)
		var row := hud.get_tool_strip().get_rect()
		check_false(row.intersects(card.get_rect()), "tools %s, card %s at %s" % [row, card.get_rect(), view])
		check_true(row.end.x <= view.x and row.position.x >= 0.0, "the tools stay in the window at %s" % view)
	_done(hud)


func test_a_waiting_rebuild_survives_a_freed_interface() -> void:
	var hud := _hud()
	EventBus.parcel_changed.emit(&"a")
	hud.get_parent().remove_child(hud)
	hud._finish_lot_refresh()
	check_true(not hud._change_refresh_pending, "out of the tree nothing waits")
	_done(hud)


# --- looks and sounds -----------------------------------------------------------


func test_a_look_hides_the_marks_and_brings_back_those_that_were_there() -> void:
	LaunchOptions.sandbox_settings = {"scale": 1, "biome": "meadow", "border": "road", "lot": Vector2(18, 28), "free": true}
	LaunchOptions.request(LaunchOptions.Kind.SANDBOX)
	var before := _listeners()
	var main := (load("res://scenes/Main.tscn") as PackedScene).instantiate() as Main
	(Engine.get_main_loop() as SceneTree).root.add_child(main)
	var stage := ServiceLocator.get_service(&"presentation") as PresentationService
	var lots := main.world.find_children("*", "ZoneOverlayMesh", true, false)[0] as Node3D
	var towns := main.world.find_children("*", "CommunityOverlay", true, false)[0] as Node3D
	towns.visible = false
	for look: StringName in [&"night", &"morning"]:
		stage.show_look(look, true)
		check_eq([lots.visible, main.boundary.visible], [false, false], "%s shows no lot tint and no fence line" % look)
	main.set_view_clean(true)
	stage.show_look(&"live", true)
	check_true(not lots.visible, "still hidden for the picture")
	main.set_view_clean(false)
	check_eq([lots.visible, main.boundary.visible, towns.visible], [true, true, false], "only what was there comes back")
	stage.show_look(&"night", true)
	stage.district_replaced()
	check_true(lots.visible, "a load ends the look and the marks are back")
	main.free()
	var left := _listeners()
	for name: String in left:
		check_eq(left[name], before.get(name, 0), "listeners of %s after the district is gone" % name)
	# The lot size of a sandbox stays until the next start, which always sets its own.
	check_eq(GridManager.lot_size, Vector2(18, 28), "the sandbox had lots")
	LaunchOptions.reset()
	var next := (load("res://scenes/Main.tscn") as PackedScene).instantiate() as Main
	(Engine.get_main_loop() as SceneTree).root.add_child(next)
	check_eq([GridManager.lot_size, next._marks_off], [Vector2.ZERO, false], "another district starts without them")
	next.free()


## How many live callbacks each signal has that a district may listen to.
func _listeners() -> Dictionary:
	var out := {}
	for source: Object in [EventBus, CommandStack, GameState, GridManager, ServiceLocator.get_service(&"presentation"), Engine.get_main_loop()]:
		for row: Dictionary in source.get_signal_list():
			var count := source.get_signal_connection_list(row["name"]).size()
			if count > 0:
				out["%s.%s" % [source.get_class() if source.get_script() == null else (source.get_script() as Script).resource_path.get_file(), row["name"]]] = count
	return out


func test_painted_boards_sound_like_boards() -> void:
	const Audio := preload("res://assets/audio/build-mode/build_audio.gd")
	for row: Array in [[&"bx_board_painted", &"timber"], [&"bx_board_painted:turn", &"timber"],
			[&"bx_metal_painted", &"metal"], [&"paint_brick", &"paint"], [&"paint", &"paint"]]:
		check_eq(Audio.cue_for_material(row[0]), row[1], "cue of %s" % row[0])


# --- 100 steps ------------------------------------------------------------------


## Real fence commands of every kind, five more than the history holds. The world and the
## money are compared at every step, back and forward.
func test_the_district_history_holds_100_mixed_edits() -> void:
	CommandStack.clear()
	var rich := EconomyManager.is_infinite_funds
	EconomyManager.is_infinite_funds = false
	EconomyManager.set_balance_cents(900_000_000)
	var fences := FenceField.new()
	get_tree_root().add_child(fences)
	fences.setup()
	var seen: Array[String] = [_district(fences)]
	var kinds := {}
	for i in CommandStack.MAX_DEPTH + 5:
		var command: FenceCommand = null
		var rows := fences.get_fences()
		var first: StringName = &"" if rows.is_empty() else StringName(str(rows[0]["id"]))
		var kind: String = ["build", "build", "change", "gate", "erase", "remove"][i % 6]
		match kind:
			"build":
				command = fences.build_fence(&"picket", 1.0, PackedVector2Array([Vector2(-20, i * 1.5 - 80), Vector2(20, i * 1.5 - 80)]))
			"change":
				command = fences.change_fence(first, &"iron", 1.2 + 0.1 * (i % 5))
			"gate":
				command = fences.place_gate(first, 20.0, &"gate", 1.4)
			"erase":
				command = fences.erase_span(fences.query_at(Vector2(-17.0, float((rows[-1]["points"] as PackedVector2Array)[0].y))))
			"remove":
				command = fences.remove_fence(first)
		check_true(command != null and CommandStack.commit(command), "step %d, %s" % [i, kind])
		kinds[kind] = true
		seen.append(_district(fences))
	check_eq(kinds.size(), 5, "five kinds of edits")
	check_eq(CommandStack.get_undo_count(), 100, "100 steps are kept")
	for round in 2:
		var at := seen.size() - 1
		while CommandStack.undo():
			at -= 1
			check_eq(_district(fences), seen[at], "back to %d" % at)
		check_eq(at, 5, "the five oldest steps stay done")
		while CommandStack.redo():
			at += 1
			check_eq(_district(fences), seen[at], "forward to %d" % at)
		check_eq(at, seen.size() - 1, "and all of them again")
	CommandStack.clear()
	fences.free()
	EconomyManager.is_infinite_funds = rich
	EconomyManager.reset()


func _district(fences: FenceField) -> String:
	return "%d %s" % [EconomyManager.get_balance_cents(), var_to_str(fences.save_state())]


## The builder: walls, roofs, windows, colours, extensions and planting in one history.
func test_the_builder_history_holds_100_mixed_edits() -> void:
	var session := BlockSession.new()
	var plan := BlockPlan.new()
	var mass := BlockMass.make(Rect2(0, 0, 9.6, 7.2), 0, 2)
	mass["id"] = 1
	plan.masses.append(mass)
	plan.massed = true
	plan.rebuild_cells()
	session.plan = plan
	var seen: Array[Dictionary] = [plan.to_dict()]
	var kinds := {}
	var i := 0
	while seen.size() <= 100 and i < 400:
		var was := session.plan.to_dict()
		var kind: String = ["floors", "pitch", "width", "shuffle", "porch", "trim"][i % 6]
		match kind:
			"floors":
				session.set_mass(1, {"floors": 1 + i / 6 % 4})
			"pitch":
				session.set_mass(1, {"pitch": 25.0 + i / 6 % 7 * 4.0})
			"width":
				session.set_mass(1, {"w": 8.4 + i / 6 % 5 * 1.2})
			"shuffle":
				session.request_action(&"shuffle")
			"porch":
				session.request_action(&"add_attachment", {"preset": &"porch_covered"})
			"trim":
				session.request_action(&"remove_attachment", {})
		i += 1
		if session.plan.to_dict() != was:
			kinds[kind] = true
			seen.append(session.plan.to_dict())
	check_true(kinds.size() >= 5 and seen.size() == 101, "100 steps of %s" % [kinds.keys()])
	for round in 2:
		for at in range(99, -1, -1):
			check_true(session.undo() and session.plan.to_dict() == seen[at], "back to %d" % at)
		check_false(session.undo(), "nothing older")
		for at in range(1, 101):
			check_true(session.redo() and session.plan.to_dict() == seen[at], "forward to %d" % at)
		check_false(session.redo(), "nothing newer")
