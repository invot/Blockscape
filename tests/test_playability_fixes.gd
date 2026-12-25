extends "res://tests/TestCase.gd"
## Regression tests for bugs B1-B7 of docs/PLAYABILITY-REPORT.md.

var _nodes: Array[Node] = []
var _parcels: ParcelManager
var _network: RoadNetwork
var _registry: BuildingRegistry


## Stands in for a HUD panel under the pointer, which headless input cannot produce.
class Controller extends InteractionController:
	var over_hud := false

	func _gui_owns_pointer() -> bool:
		return over_hud


class RecordingTool extends ToolBase:
	var releases: Array[Vector2] = []
	var presses := 0

	func handle_pointer(event: InputEvent, _ground_hit: Dictionary) -> bool:
		var button := event as InputEventMouseButton
		if button != null and button.pressed:
			presses += 1
		elif button != null:
			releases.append(button.position)
		return true


func run_all() -> Dictionary:
	var ids := Ids.snapshot()
	var result: Dictionary = super()
	Ids.restore(ids)
	EconomyManager.reset()
	CommandStack.clear()
	return result


# --- B1, B2, B3 -------------------------------------------------------------


func test_every_tuned_scenario_starts_with_its_buildings_and_can_grow() -> void:
	var tuned := 0
	_world(true)
	var service := ScenarioService.new()
	_add(service)
	for def in service.get_catalog():
		if def.stub or def.objectives.is_empty():
			continue
		tuned += 1
		check_true(service.start_scenario(def.id), "%s starts" % def.id)
		check_eq(_registry.get_count(), def.buildings.size(), "%s keeps every starting building" % def.id)
		for instance in _registry.get_all():
			var lot := _parcels.get_parcel(instance.parcel_id)
			check_true(lot != null and lot.has_building(instance.id), "%s and its lot name each other" % instance.id)
		check_false(_parcels.get_building_pool().is_empty(), "%s can grow" % def.id)
		check_true(_parcels.is_auto_fill_locked(), "%s fixes which lots fill themselves" % def.id)
		for lot in _parcels.get_parcels():
			var centre := lot.get_centroid()
			var near := _network.nearest_segment(centre, 500.0)
			check_true(float(near.get("distance", INF)) <= 33.0,
				"%s: lot %s is close enough to a road to build on" % [def.id, lot.id])
	check_eq(tuned, 7, "the three original and four road workshop scenarios were checked")
	_end()


func test_self_filling_is_chosen_per_lot_type_in_the_sandbox_only() -> void:
	_world(true)
	var service := ScenarioService.new()
	_add(service)
	var shops := int(ZoneParcel.Zone.COMMERCIAL)
	var homes := int(ZoneParcel.Zone.RESIDENTIAL)

	service.start_sandbox()
	check_false(_parcels.is_auto_fill_locked(), "the sandbox leaves it to the player")
	check_true(CommandStack.commit(AutoFillCommand.new(_parcels, homes, false)), "homes can be turned off")
	check_false(_parcels.is_auto_fill_enabled(homes), "and are")
	check_true(_parcels.is_auto_fill_enabled(shops), "without touching shops")
	var saved := _parcels.save_state()
	CommandStack.undo()
	check_true(_parcels.is_auto_fill_enabled(homes), "undo turns them back on")
	_parcels.load_state(saved)
	check_false(_parcels.is_auto_fill_enabled(homes), "the choice is saved with the district")

	check_true(service.start_scenario(&"high_density_business_core"), "the core starts")
	check_true(_parcels.is_auto_fill_enabled(homes), "a scenario does not inherit the choice")
	check_false(_parcels.is_auto_fill_enabled(shops), "it turns its own lot type off")
	check_false(CommandStack.commit(AutoFillCommand.new(_parcels, shops, true)), "which the player cannot undo")
	var scenario_state := service.save_state()
	_parcels.unlock_auto_fill()
	_parcels.load_state(_parcels.save_state())
	service.load_state(scenario_state)
	check_false(_parcels.is_auto_fill_enabled(shops), "loading the scenario locks it again")

	service.start_sandbox()
	check_true(_parcels.is_auto_fill_enabled(shops), "going back to the sandbox releases it")
	_end()


func test_growth_leaves_the_lot_types_that_are_off() -> void:
	_world()
	var homes := _lot(&"lot_home", Rect2(-40, 12, 30, 30))
	homes.zone = ZoneParcel.Zone.RESIDENTIAL
	var shop := _lot(&"lot_shop", Rect2(10, 12, 30, 30))
	shop.zone = ZoneParcel.Zone.COMMERCIAL
	_parcels.seed_growth_library()
	_parcels.set_auto_fill(int(ZoneParcel.Zone.RESIDENTIAL), false)
	var footprint := PackedVector2Array([Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)])
	var candidates: Array = []
	for row in [["stock_cottage", &"residential"], ["stock_cafe", &"commercial"]]:
		candidates.append({"key": row[0], "template_id": StringName(row[0]), "variant_id": &"v",
			"colorway_id": &"c", "use_tag": row[1], "height_m": 4.0, "footprint": footprint})
	var context := {"candidates": candidates}
	var plan := DistrictBuildingGrowthPolicy.plan_for_district(_parcels, context)
	for step in plan["steps"]:
		if step["parcel_id"] == homes.id:
			check_eq(step["reason"], DistrictBuildingGrowthPolicy.REASON_PROTECTED, "the home lot is left alone")
		else:
			check_true(step["reason"] != DistrictBuildingGrowthPolicy.REASON_PROTECTED, "the shop lot is not")
	check_eq(plan["vacant"], 1, "only the shop lot is up for growth")


func test_no_scenario_can_be_won_by_waiting() -> void:
	_world(true)
	var service := ScenarioService.new()
	_add(service)
	for id in [&"campus_housing_renewal", &"high_density_business_core"]:
		check_true(service.start_scenario(id), "%s starts" % id)
		# One game-day is 240 real seconds at 1x.
		for _day in 6:
			GameClock.advance(240.0)
			service.evaluate_now()
		check_false(service.is_scenario_complete(), "%s still needs the player" % id)
		check_eq(_registry.get_count(), service.get_active_def().buildings.size(), "%s built nothing" % id)
	_end()


func test_a_goal_that_comes_after_another_waits_for_it() -> void:
	var count := ScenarioObjective.from_dict({"id": "shops", "kind": "count",
		"use_tag": "commercial", "count": 2, "label": "Shops"})
	var floor_goal := ScenarioObjective.from_dict({"id": "funds", "kind": "budget",
		"threshold": 100, "required_days": 2, "after": "shops", "label": "Funds"})
	var tracker := ScenarioObjectiveTracker.new()
	tracker.setup([count, floor_goal] as Array[ScenarioObjective])
	for day in 4:
		tracker.evaluate({&"shops": 1.0, &"funds": 500.0}, day)
	check_eq(tracker.days_held(&"funds"), 0, "no days count before the shops exist")
	check_false(tracker.is_complete(&"funds"), "so it is not handed over")
	for day in [4, 5, 6]:
		tracker.evaluate({&"shops": 2.0, &"funds": 500.0}, day)
	check_true(tracker.is_complete(&"funds"), "it completes once held after the shops")
	var backwards := {"id": "x", "name": "X", "brief": "b", "objectives": [floor_goal.to_dict(), count.to_dict()]}
	check_true(ScenarioDef.from_dict(backwards) == null, "waiting on a later goal is refused")


# --- B4 ---------------------------------------------------------------------


func test_a_release_over_the_hud_still_ends_the_stroke() -> void:
	var controller := Controller.new()
	_add(controller)
	controller.ground_hit_provider = func(_screen: Vector2) -> Dictionary:
		return {"hit": true, "position": Vector3.ZERO, "normal": Vector3.UP}
	var tool := RecordingTool.new()
	_add(tool)
	var mode := GameState.play_state
	GameState.play_state = GameState.PlayState.PLAYING
	check_true(ToolService.activate_tool(tool), "the tool arms")

	controller._unhandled_input(_click(Vector2(100, 100), true))
	controller.over_hud = true
	controller._unhandled_input(_click(Vector2(900, 900), false))
	check_eq(tool.releases, [Vector2(100, 100)] as Array[Vector2],
		"the tool is released once, at the last point on the map")

	controller._unhandled_input(_click(Vector2(900, 900), true))
	controller._unhandled_input(_click(Vector2(900, 900), false))
	check_eq(tool.presses, 1, "a press on the HUD never reaches the tool")
	check_eq(tool.releases.size(), 1, "nor does its release")

	ToolService.deactivate()
	GameState.play_state = mode
	_end()


# --- B5 ---------------------------------------------------------------------


func test_a_road_cannot_be_laid_through_a_lot_or_a_building() -> void:
	_world()
	var lot := _lot(&"lot_b5", Rect2(-20, 12, 40, 30))
	var through := _road_plan(Vector2(-60, 25), Vector2(60, 25))
	check_true(RoadClearance.plan_problem(through, _network).contains("1 lot"), "a vacant lot is in the way")
	var refused := RoadCommand.new(_network, through)
	check_false(CommandStack.commit(refused), "the command refuses it")
	check_eq(_network.get_segment_count(), 0, "and lays nothing")

	_home(&"bld_b5", lot, Vector2(0, 25))
	check_true(RoadClearance.plan_problem(through, _network).contains("1 building"), "the building is named")

	var beside := _road_plan(Vector2(-60, 0), Vector2(60, 0))
	check_eq(RoadClearance.plan_problem(beside, _network), "", "a road along the lot line is fine")
	check_true(CommandStack.commit(RoadCommand.new(_network, beside)), "and is built")
	_end()


# --- B7 ---------------------------------------------------------------------


func test_a_street_with_homes_on_it_cannot_be_bulldozed() -> void:
	_world()
	var front := _road(Vector2(-60, 0), Vector2(60, 0))
	var lot := _lot(&"lot_b7", Rect2(-20, 8, 30, 30))
	check_eq(RoadClearance.removal_problem(_network, front), "", "a vacant lot does not hold a street")
	_home(&"bld_b7", lot, Vector2(-5, 20))
	check_true(RoadClearance.removal_problem(_network, front).contains("1 building"), "an occupied one does")
	check_false(CommandStack.commit(RemoveRoadCommand.new(_network, front.id)), "the command refuses")
	check_eq(_network.get_segment_count(), 1, "the street stays")

	var side := _road(Vector2(18, -5), Vector2(18, 60))
	check_eq(RoadClearance.removal_problem(_network, front), "", "a corner lot keeps its other street")
	check_true(CommandStack.commit(RemoveRoadCommand.new(_network, front.id)), "so this one can go")
	check_true(RoadClearance.removal_problem(_network, side) != "", "but then the last one cannot")
	_end()


func test_the_next_block_of_a_split_street_is_not_frontage() -> void:
	_world()
	var near := _road(Vector2(-60, 0), Vector2(0, 0))
	_road(Vector2(0, 0), Vector2(60, 0))
	var lot := _lot(&"lot_split", Rect2(-32, 8, 30, 30))
	_home(&"bld_split", lot, Vector2(-17, 20))
	check_true(RoadClearance.removal_problem(_network, near) != "", "the block in front of the lot stays")
	_end()


# --- bulldozing, which B5 and B7 ask for ------------------------------------


func test_bulldozing_frees_the_lot_and_undo_takes_it_back() -> void:
	_world()
	var lot := _lot(&"lot_free", Rect2(-20, 8, 30, 30))
	var home := _home(&"bld_old", lot, Vector2(-5, 20))
	var command := DemolishBuildingCommand.new(_registry, home)
	check_true(CommandStack.commit(command), "the building goes")
	check_true(lot.building_ids.is_empty(), "the lot is free")
	_home(&"bld_grown", lot, Vector2(-5, 20))
	check_true(CommandStack.undo(), "undo works even after the lot filled again")
	check_true(_registry.has(&"bld_old") and not _registry.has(&"bld_grown"), "the old building is back")
	check_eq(lot.building_ids, [&"bld_old"] as Array[StringName], "and the lot names only it")
	check_true(CommandStack.redo(), "redo works")
	check_true(lot.building_ids.is_empty(), "and frees the lot again")
	_end()


# --- B6 ---------------------------------------------------------------------


func test_the_brush_leaves_built_ground_alone() -> void:
	_world()
	var canvas := TerrainCanvas.new()
	var config := TerrainConfig.new()
	config.resolution = 401
	canvas.configure(config, false)
	var lot := _lot(&"lot_b6", Rect2(-10, -10, 20, 20))
	_home(&"bld_b6", lot, Vector2.ZERO)
	var tool := TerrainTool.new()
	tool.set_canvas(canvas)
	tool.set_option(&"radius", 25.0)
	tool.set_option(&"strength", 1.0)
	EconomyManager.set_balance_cents(50_000_000)
	CommandStack.clear()

	check_true(tool.begin_stroke(Vector2.ZERO), "stroke begins")
	for _i in 10:
		tool.tick_stroke(1.0 / 30.0)
	check_almost(canvas.get_height_at(0.0, 0.0), 0.0, 0.0001, "the ground under the home is untouched")
	check_almost(canvas.get_height_at(8.0, 8.0), 0.0, 0.0001, "so is the rest of its lot")
	check_true(canvas.get_height_at(16.0, 0.0) > 0.5, "open ground beside it still rises")
	check_true(tool.commit(), "the stroke commits")

	tool.set_option(&"radius", 4.0)
	var steps := CommandStack.get_undo_count()
	tool.begin_stroke(Vector2.ZERO)
	tool.tick_stroke(1.0 / 30.0)
	check_false(tool.commit(), "a stroke that could move nothing is not a commit")
	check_eq(CommandStack.get_undo_count(), steps, "and leaves no undo step")

	tool.free()
	canvas.free()
	_end()


# --- fixtures ---------------------------------------------------------------


func _world(enforce := false) -> void:
	CommandStack.clear()
	EconomyManager.reset()
	for key in [&"parcels", &"buildings", &"metrics", &"sim", &"scenarios"]:
		ServiceLocator.unregister(key)
	_parcels = ParcelManager.new()
	_add(_parcels)
	ServiceLocator.register(&"parcels", _parcels)
	_parcels.enforce_communities = enforce
	_network = RoadNetwork.new()
	_add(_network)
	RoadService.set_network(_network)
	_registry = BuildingRegistry.new()
	_add(_registry)
	_registry.setup(null)


func _add(node: Node) -> void:
	get_tree_root().add_child(node)
	_nodes.append(node)


func _end() -> void:
	for node in _nodes:
		node.get_parent().remove_child(node)
		node.free()
	_nodes.clear()
	for key in [&"parcels", &"buildings", &"scenarios"]:
		ServiceLocator.unregister(key)
	RoadService.set_network(null)
	CommandStack.clear()
	EconomyManager.reset()


func _click(at: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	return event


func _street() -> RoadProfile:
	return RoadProfile.from_dict(ScenarioService.PROFILES[&"street"].duplicate(true))


func _road_plan(a: Vector2, b: Vector2) -> Dictionary:
	var profile := _street()
	profile.sanitise()
	profile.recompute_cost()
	return _network.plan_placement(&"", Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), profile, false, 0.0, &"")


func _road(a: Vector2, b: Vector2) -> RoadSegment:
	var start := _network.add_node(Vector3(a.x, 0, a.y))
	var end := _network.add_node(Vector3(b.x, 0, b.y))
	return _network.add_segment(start.id, end.id, _street())


func _lot(id: StringName, rect: Rect2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = ZoneParcel.Zone.RESIDENTIAL
	parcel.assign_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)]), 0.0)
	check_true(_parcels.add_parcel(parcel), "the lot registers: %s" % id)
	return _parcels.get_parcel(id)


func _home(id: StringName, lot: ZoneParcel, at: Vector2) -> BuildingInstance:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = StringName("bp_%s" % id)
	blueprint.name = "Test Home"
	blueprint.roof_type = BuildingBlueprint.RoofType.FLAT
	blueprint.facade_material_id = &"brick"
	blueprint.use_tag = &"residential"
	var floor := FloorData.new()
	floor.ceiling_height = 3.2
	floor.rect_walls(Rect2(-5.0, -4.0, 10.0, 8.0), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	var instance := BuildingInstance.new()
	instance.id = id
	instance.blueprint = blueprint
	instance.blueprint_id = blueprint.id
	instance.parcel_id = lot.id
	instance.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0.0, at.y))
	check_true(_registry.add(instance), "the home places: %s" % id)
	_parcels.assign_building(lot.id, id, false)
	return instance
