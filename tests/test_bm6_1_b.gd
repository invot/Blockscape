extends "res://tests/TestCase.gd"
## BM6.1: doors that follow paths, joined windows, garden doors, dormers and decor on
## paving. Paths, contacts and commands are the real ones of BM6.2 and BM6.5.

const Links := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinks.gd")
const Sets := preload("res://systems/building_editor/build_mode/bm6_1_b/WindowSets.gd")
const Service := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd")
const World := preload("res://systems/building_editor/build_mode/bm6_1_b/LinkWorld.gd")
const Choices := preload("res://systems/building_editor/build_mode/bm2_2_b/BlockChoices.gd")
const BUILDING := {"scope": &"building", "part": 1, "surface": {}}

var _network: RoadNetwork
var _ribbons: PathRibbons
var _canvas: TerrainCanvas
var _registry: BuildingRegistry
var _service: Service
var _old: Dictionary = {}


func _begin() -> void:
	_old = {"network": RoadService.get_network(), "district": GridManager.district_settings(), "canvas": TerrainService.get_canvas(),
		"cents": EconomyManager.get_balance_cents(), "services": {}}
	for key: StringName in [&"path_surfaces", &"buildings", &"parcels", &"communities", &"building_links", &"fence_links"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	GridManager.configure_district({})
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	TerrainService.register_canvas(_canvas)
	_network = RoadNetwork.new()
	RoadService.set_network(_network)
	_ribbons = PathRibbons.new()
	_ribbons.setup(_network)
	ServiceLocator.register(&"path_surfaces", _ribbons)
	EventBus.road_network_changed.connect(_ribbons.refresh)
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	ServiceLocator.register(&"buildings", _registry)
	_service = Service.new(_registry)
	ServiceLocator.register(Service.KEY, _service)
	EconomyManager.credit(100000000, "test")
	CommandStack.clear()


func _end() -> void:
	CommandStack.clear()
	EventBus.road_network_changed.disconnect(_ribbons.refresh)
	ServiceLocator.unregister(Service.KEY, _service)
	_service = null
	ServiceLocator.unregister(&"buildings", _registry)
	_registry.shutdown()
	_registry.free()
	ServiceLocator.unregister(&"path_surfaces", _ribbons)
	_ribbons.close()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	RoadService.set_network(_old["network"] if is_instance_valid(_old["network"]) else null)
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	GridManager.configure_district(_old["district"])
	var over: int = EconomyManager.get_balance_cents() - int(_old["cents"])
	if over > 0:
		EconomyManager.deduct(over, "test")
	elif over < 0:
		EconomyManager.credit(-over, "test")


## A styled house of 9.6 x 7.2 m with its front to -z and its plan corner at 0,0.
func _plan(floors: int = 2, size := Vector2(9.6, 7.2), family: StringName = &"suburban") -> BlockPlan:
	var plan := BlockPlan.new()
	var house := BlockMass.make(Rect2(Vector2.ZERO, size), 0, floors)
	house["id"] = 1
	plan.masses.append(house)
	plan.massed = true
	plan.seed_value = 7
	plan.rebuild_cells()
	Choices.set_family(plan, family, BUILDING)
	return plan


func _stand(plan: BlockPlan, at := Vector2(0, 0)) -> BuildingInstance:
	var home := BuildingInstance.new()
	home.id = &"bld_bm61"
	home.blueprint = plan.compile(&"bp_bm61")
	home.blueprint_id = home.blueprint.id
	home.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0, at.y))
	check_true(_registry.add(home), "a house stands")
	EventBus.building_placed.emit(home.id)
	return home


func _now() -> BlockPlan:
	return BlockPlan.from_blueprint(_registry.get_instance(&"bld_bm61").blueprint)


## World point of plan metres of the standing house.
func _spot(home: BuildingInstance, x: float, z: float) -> Vector2:
	var there := World.place(home.transform, home.blueprint.footprint_centroid()) * Vector3(x, 0, z)
	return Vector2(there.x, there.z)


func _path(points: Array, width := 1.6) -> StringName:
	var known := {}
	for segment in _network.get_segments():
		known[segment.path_id] = true
	var plan := PathPlan.stroke(_network, {"grips": PackedVector2Array(points), "surface": PathSurfaces.BRICK, "width": width, "curved": false})
	if not plan["ok"] or not CommandStack.commit(LinkedEdit.wrap(RoadCommand.new(_network, plan))):
		return &""
	for segment in _network.get_segments():
		if not known.has(segment.path_id):
			return segment.path_id
	return &""


## Openings of kind door on the ground floor of a plan, by face.
func _doors(plan: BlockPlan) -> Array[Vector4i]:
	var out: Array[Vector4i] = []
	var door := plan.auto_door()
	for cell: Vector3i in plan.cells:
		for dir in 4:
			if cell.y == 0 and plan.shows_wall(cell, dir) and plan.detail_at(cell, dir, door) == &"door":
				out.append(Vector4i(cell.x, cell.y, cell.z, dir))
	return out


func _end_at(source: String, point: Vector3, tangent: Vector2, width := 1.2) -> Dictionary:
	return {"source": source, "point": point, "tangent": tangent, "width_m": width}


func _select(session: BlockSession, key: Vector4i) -> void:
	session.select_surface(Vector3i(key.x, key.y, key.z), key.w)


## A front wall bay upstairs or on the ground that shows a plain window.
func _windows(plan: BlockPlan, level: int, dir: int) -> Array[Vector4i]:
	var out: Array[Vector4i] = []
	var door := plan.auto_door()
	for cell: Vector3i in plan.cells:
		if cell.y == level and plan.shows_wall(cell, dir) and plan.detail_at(cell, dir, door) == &"window":
			out.append(Vector4i(cell.x, cell.y, cell.z, dir))
	out.sort()
	return out


## A plan with three plain windows side by side on the garden side, and those three.
func _three() -> Array:
	for roll in range(1, 60):
		var plan := _plan(2, Vector2(14.4, 7.2))
		plan.seed_value = roll
		plan.rebuild_cells()
		var row := _windows(plan, 0, 2)
		for i in row.size() - 2:
			if row[i + 2].x - row[i].x == 2 and _windows(plan, 1, 2).size() > 1:
				return [plan, row.slice(i, i + 3)]
	check_true(false, "a wall with three windows")
	return []


# --- rules --------------------------------------------------------------------


func test_the_width_decides_in_both_directions() -> void:
	var plan := _plan()
	var kinds: Array = []
	for width: float in [1.2, 1.95, 2.0, 2.95, 3.0, 2.95, 2.0, 1.95, 1.2]:
		var found := Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, 0, 7.2), Vector2(0, -1), width)])
		plan.set_links(found["rows"])
		check_eq(plan.links.size(), 1, "one door at %.2f m" % width)
		kinds.append(plan.links[0]["kind"])
		check_eq(_doors(plan).size(), 2, "the front door and this one")
	check_eq(kinds, ["door", "door", "double", "double", "arch", "double", "double", "door", "door"], "single, double, arch and back")


func test_repeating_changes_nothing_and_the_front_door_moves_on_its_wall() -> void:
	var plan := _plan()
	var before := plan.to_dict()
	var ends := [_end_at("path:a", Vector3(1.2, 0, 0), Vector2(0, 1))]
	plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, ends)["rows"])
	check_eq(_doors(plan).size(), 1, "the front wall keeps one door")
	check_eq(_doors(plan)[0].x, plan.cell_at(Vector2(1.2, 0.1)).x, "where the path is")
	var again := Links.resolve(plan, Transform3D.IDENTITY, ends)
	check_false(again["changed"], "nothing to do")
	check_eq(again["rows"], plan.links, "the same rows")
	var other_way := Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(1.2, 0, 0), Vector2(0, -1))])
	check_eq(other_way["rows"], [], "a path that leads away from the wall has no door")
	plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, [])["rows"])
	check_eq(plan.to_dict(), before, "without the path everything is as it was")


func test_order_and_grid_of_contacts_do_not_matter() -> void:
	var a := _end_at("path:a", Vector3(1.2, 0, 7.2), Vector2(0, -1))
	var b := _end_at("path:b", Vector3(8.4, 0, 7.2), Vector2(0, -1), 2.2)
	var c := _end_at("path:c", Vector3(1.4, 0, 7.2), Vector2(0, -1))
	var plan := _plan()
	var one: Array = Links.resolve(plan, Transform3D.IDENTITY, [a, b, c])["rows"]
	var two: Array = Links.resolve(plan, Transform3D.IDENTITY, [c, b, a])["rows"]
	check_eq(one, two, "the same whatever the order")
	check_eq(one.size(), 2, "two paths at one place share a door")
	check_eq(one[0]["sources"], ["path:a", "path:c"], "both are named")


func test_heights_get_steps_a_ramp_or_a_reason() -> void:
	var plan := _plan()
	var level := Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, -0.1, 7.2), Vector2(0, -1))])
	check_eq(level["rows"][0]["value"]["access"], "level", "a doorstep")
	var steps := Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, -0.5, 7.2), Vector2(0, -1))])
	check_eq(steps["rows"][0]["value"]["access"], "steps", "steps")
	plan.set_links(steps["rows"])
	var key := Links.bay_of(plan, plan.links[0])
	check_almost(plan.access_at(Vector3i(key.x, 0, key.z), key.w)["rise_m"], 0.5, 0.001, "as high as the ground is low")
	var drawn := BlockMeshBuilder.build(plan, plan.bounds().get_center()).get_aabb()
	check_true(drawn.position.y < -0.49, "down to the path")
	var done := Links.act(plan, plan.links, 1, LinkRules.VARIANT, "ramp")
	check_true(done["ok"], "a ramp up half a metre")
	plan.set_links(done["rows"])
	check_eq([plan.links[0]["value"]["access"], plan.links[0]["state"], plan.links[0]["kind"]], ["ramp", "custom", "door"], "the player's ramp")
	check_true(BlockMeshBuilder.build(plan, plan.bounds().get_center()).get_aabb().size.z > drawn.size.z + 2.0, "it is long")
	var deep := Links.resolve(_plan(), Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, -2.0, 7.2), Vector2(0, -1))])
	check_eq([deep["rows"], deep["issues"].size(), deep["issues"][0]["severity"]], [[], 1, LinkRules.ADVISORY], "too deep: no door, and a reason")
	check_false(Links.act(_with_rise(1.0), _with_rise(1.0).links, 1, LinkRules.VARIANT, "ramp")["ok"], "no ramp of twelve metres")


func _with_rise(rise: float) -> BlockPlan:
	var plan := _plan()
	plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, -rise, 7.2), Vector2(0, -1))])["rows"])
	return plan


func test_a_hand_made_part_is_only_offered_a_door() -> void:
	var plan := _plan()
	var cell := plan.cell_at(Vector2(2.4, 7.1))
	var key := Vector4i(cell.x, 0, cell.y, 2)
	var place := plan.place_of(Vector3i(key.x, 0, key.z), 2)
	Choices.choose(plan, &"detail", "round", BuildDetail.CUSTOM, {"scope": &"surface", "part": 1, "surface": place})
	var ends := [_end_at("path:a", Vector3(2.4, 0, 7.2), Vector2(0, -1))]
	var found := Links.resolve(plan, Transform3D.IDENTITY, ends)
	check_eq([found["rows"], found["offers"].size()], [[], 1], "a suggestion, no door")
	check_eq(plan.detail_at(Vector3i(key.x, 0, key.z), 2, plan.auto_door()), &"round", "the porthole stays")
	var done := Links.act(plan, plan.links, -1, LinkRules.ACCEPT, found["offers"][0])
	plan.set_links(done["rows"])
	check_eq(plan.detail_at(Vector3i(key.x, 0, key.z), 2, plan.auto_door()), &"door", "accepted, it is a door")
	check_eq(plan.links[0]["state"], "custom", "and the player's own")
	plan.set_links([])
	check_eq(plan.detail_at(Vector3i(key.x, 0, key.z), 2, plan.auto_door()), &"round", "the porthole was never lost")
	# A door of the player's own simply serves the path.
	Choices.choose(plan, &"detail", "door", BuildDetail.CUSTOM, {"scope": &"surface", "part": 1, "surface": place})
	var served := Links.resolve(plan, Transform3D.IDENTITY, ends)
	check_eq([served["rows"], served["offers"], served["served"]], [[], [], ["path:a"]], "no second door")


func test_a_locked_door_stays_when_its_wall_is_resized() -> void:
	var plan := _plan()
	plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(8.4, 0, 7.2), Vector2(0, -1))])["rows"])
	plan.set_links(Links.act(plan, plan.links, 1, LinkRules.LOCK)["rows"])
	plan.masses[0]["w"] = 12.0
	plan.rebuild_cells()
	var found := Links.resolve(plan, Transform3D.IDENTITY, [])
	check_eq(found["rows"].size(), 1, "still there")
	check_almost(Links.along(plan, found["rows"][0]), 10.8, 0.01, "as far from its corner as before")


# --- commits ------------------------------------------------------------------


func test_a_path_brings_a_door_in_one_step_and_takes_it_back() -> void:
	_begin()
	var home := _stand(_plan())
	var before := home.blueprint.to_dict()
	var cents := EconomyManager.get_balance_cents()
	var to := _spot(home, 2.4, 7.2)
	var change := {}
	var plan := PathPlan.stroke(_network, {"grips": PackedVector2Array([to + Vector2(0, 8), to]), "surface": PathSurfaces.BRICK, "width": 1.6, "curved": false})
	check_true(plan["ok"], "a stroke")
	var command := RoadCommand.new(_network, plan)
	change = command.get_link_change()
	var seen := _service.preview_links(change)
	check_eq([seen["rows"].size(), seen["rows"][0]["change"], seen["rows"][0]["sources"]], [1, &"added", ["path:new"]], "the preview shows the door")
	check_true(int(seen["charge_cents"]) > 0, "and its price")
	check_almost((seen["rows"][0]["position"] as Vector3).distance_to(Vector3(to.x, 0, to.y)), 0.0, 0.25, "where the path ends, inside its bay")
	check_eq(home.blueprint.to_dict(), before, "looking changes nothing")
	check_true(CommandStack.commit(LinkedEdit.wrap(command)), "the path")
	var now := _now()
	check_eq(_doors(now).size(), 2, "front and garden side")
	check_eq(now.links.size(), 1, "one link")
	check_eq(cents - EconomyManager.get_balance_cents(), -command.cost_cents + int(seen["charge_cents"]), "charged what was shown")
	check_true(CommandStack.undo(), "undo")
	check_eq([_registry.get_instance(home.id).blueprint.to_dict(), EconomyManager.get_balance_cents(), _network.get_segments().size()], [before, cents, 0], "house, money and path are back")
	check_true(CommandStack.redo(), "redo")
	check_eq(_now().links, now.links, "the same door")
	# Taking the path away takes the door along.
	var piece: StringName = _network.get_segments()[0].id
	check_true(CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(_network, piece))), "erase the path")
	check_eq(_registry.get_instance(home.id).blueprint.blocks, before["blocks"], "the wall is as it was")
	_end()


func test_locking_the_door_survives_the_path() -> void:
	_begin()
	var home := _stand(_plan())
	var to := _spot(home, 2.4, 7.2)
	_path([to + Vector2(0, 8), to])
	var rows := _service.get_links(home.id)
	check_eq(rows.size(), 1, "one entrance is listed")
	check_true(_service.link_action(home.id, 1, LinkRules.LOCK), "lock it")
	check_eq(_now().links[0]["state"], "locked", "locked")
	check_false(_service.link_action(home.id, 1, LinkRules.VARIANT, "double"), "a locked door refuses")
	var piece: StringName = _network.get_segments()[0].id
	check_true(CommandStack.commit(LinkedEdit.wrap(RemoveRoadCommand.new(_network, piece))), "the path goes")
	check_eq(_doors(_now()).size(), 2, "the door stays")
	check_eq(_service.get_links(home.id)[0]["issue"].get("severity"), LinkRules.ADVISORY, "and says that no path leads here")
	# A new path to another place: that is only a suggestion of nobody else's door.
	var other := _spot(home, 7.4, 7.2)
	_path([other + Vector2(0, 8), other])
	check_eq(_doors(_now()).size(), 3, "its own path gets its own door")
	check_true(CommandStack.undo() and CommandStack.undo() and CommandStack.undo(), "three steps back")
	check_eq(_now().links[0]["state"], "auto", "unlocked again")
	_end()


func _relocate(home: BuildingInstance, to: Vector2) -> ApplyLotEditCommand:
	var command := ApplyLotEditCommand.prepare({"kind": LiveLotQuote.KIND_RELOCATE, "building_id": home.id, "registry": _registry,
		"terrain": TerrainService, "transform": Transform3D(Basis.IDENTITY, Vector3(to.x, 0, to.y))})
	check_true(CommandStack.commit(command), "move the house")
	return command


func test_a_moved_house_leaves_its_automatic_door_behind() -> void:
	_begin()
	var plain := _stand(_plan()).blueprint.to_dict()
	var home := _registry.get_instance(&"bld_bm61")
	var to := _spot(home, 2.4, 7.2)
	_path([to + Vector2(0, 8), to])
	var linked := _registry.get_instance(home.id).blueprint.to_dict()
	check_eq(_now().links.size(), 1, "a door for the path")
	var steps := CommandStack.get_undo_count()
	var cents := EconomyManager.get_balance_cents()
	_relocate(home, Vector2(40, 40))
	check_eq(_registry.get_instance(home.id).blueprint.to_dict(), plain, "the wall is as it was before the path")
	check_eq(_service.get_links(home.id), [] as Array[Dictionary], "no link is left")
	check_eq(CommandStack.get_undo_count(), steps + 1, "one step")
	check_true(CommandStack.undo(), "undo")
	check_eq([_registry.get_instance(home.id).blueprint.to_dict(), EconomyManager.get_balance_cents()], [linked, cents], "door and money are back")
	check_true(CommandStack.redo(), "redo")
	check_eq(_registry.get_instance(home.id).blueprint.to_dict(), plain, "the same wall again")
	check_true(CommandStack.undo(), "undo once more")
	# A little aside, the path still leads to it: the door follows.
	_relocate(home, Vector2(home.transform.origin.x - 2.4, home.transform.origin.z))
	check_eq(_now().links.size(), 1, "the path still has its door")
	check_almost(Links.along(_now(), _now().links[0]), 4.8, 0.7, "where the path is now")
	check_true(CommandStack.undo(), "back")
	# The player's own door goes along.
	check_true(_service.link_action(home.id, 1, LinkRules.LOCK), "lock")
	_relocate(home, Vector2(40, 40))
	check_eq([_now().links.size(), _now().links[0]["state"], _now().links[0]["sources"], _doors(_now()).size()], [1, "locked", [], 2], "a locked door stays with the house")
	check_true(CommandStack.undo(), "back")
	check_eq(_now().links[0]["sources"].size(), 1, "with its path")
	# The older command does the same.
	check_true(CommandStack.undo(), "unlocked")
	var move := RelocateBuildingCommand.new(_registry, _registry.get_instance(home.id), {"transform": Transform3D(Basis.IDENTITY, Vector3(40, 0, 40))})
	check_true(CommandStack.commit(move), "the older move")
	check_eq(_registry.get_instance(home.id).blueprint.to_dict(), plain, "leaves the door behind too")
	check_true(CommandStack.undo(), "undo")
	check_eq(_registry.get_instance(home.id).blueprint.to_dict(), linked, "and brings it back")
	_end()


## A path removed under a house, a row without its parts from a damaged save, and one that
## is no row: the builder opens and the building can still be moved.
func test_the_builder_opens_a_house_with_damaged_links() -> void:
	_begin()
	var plan := _plan()
	plan.set_links([{"id": 1, "state": "auto", "at_m": 2.0, "width_m": 1.2, "sources": ["path:gone"], "value": {}},
		{"id": 2, "state": "locked", "at_m": 3.0, "width_m": 1.0, "sources": [], "kind": "closed"},
		{"id": 3, "state": "auto", "at_m": 3.0, "width_m": 1.0, "sources": [], "kind": "clear"},
		{"id": 4, "state": "auto", "at_m": 3.0, "width_m": 1.0, "sources": [], "kind": "clear", "value": {"hide": [7, ["tree"]]}},
		{"id": 5, "state": "locked", "at_m": 4.0, "width_m": 1.0, "sources": []}, null, 7])
	var home := _stand(plan)
	var session := _session(home)
	check_eq(session.linking.last.get("offers"), [], "opened to the end")
	check_false(session.dirty, "and unchanged")
	check_true(session.request_action(&"shuffle", {"scope": &"building"}), "an edit goes through")
	check_true(session.plan.links.any(func(row: Variant) -> bool: return row is Dictionary and row["id"] == 5), "a locked row stays, whatever it lacks")
	check_true(session.get_snapshot().has("links"), "and the HUD reads it")
	_relocate(home, Vector2(40, 40))
	check_true(_now() != null and _registry.get_instance(home.id).blueprint.validate(), "it moves")
	_end()


func test_old_houses_stay_as_they_are_until_the_player_says_so() -> void:
	_begin()
	# The path was there before links were.
	ServiceLocator.unregister(Service.KEY, _service)
	var home := _stand(_plan())
	var to := _spot(home, 2.4, 7.2)
	_path([to + Vector2(0, 8), to])
	ServiceLocator.register(Service.KEY, _service)
	var before := home.blueprint.to_dict()
	var rows := _service.get_links(home.id)
	check_eq([rows.size(), rows[0]["state"]], [1, "offer"], "a suggestion")
	check_eq(home.blueprint.to_dict(), before, "nothing changed")
	# Another path at another place leaves the old one alone.
	var other := _spot(home, 7.4, 7.2)
	_path([other + Vector2(0, 8), other])
	check_eq(_now().links.size(), 1, "only the new path brings a door")
	check_true(CommandStack.undo(), "back")
	check_true(_service.link_action(home.id, rows[0]["id"], LinkRules.ACCEPT), "accept")
	check_eq([_now().links.size(), _now().links[0]["state"]], [1, "auto"], "a door that follows the path")
	_end()


# --- the builder --------------------------------------------------------------


func _session(home: BuildingInstance) -> BlockSession:
	var session := BlockSession.new()
	check_true(session.load_blueprint(home.blueprint, true), "opens as blocks")
	session.mode = &"edit"
	session.instance_id = home.id
	session.site = BlockLotSite.for_instance(home)
	session.mark_opened(home.blueprint)
	session.open_links()
	return session


func test_the_builder_opens_unchanged_and_follows_its_paths() -> void:
	_begin()
	var home := _stand(_plan())
	var to := _spot(home, 2.4, 7.2)
	_path([to + Vector2(0, 8), to])
	var session := _session(_registry.get_instance(home.id))
	check_false(session.dirty, "opening is no edit")
	check_eq(session.get_snapshot()["links"].size(), 1, "the HUD lists the door")
	check_true(session.request_action(&"link", {"link_id": 1, "verb": &"lock"}), "lock")
	check_true(session.request_action(&"shuffle", {"scope": &"building"}), "shuffle")
	check_eq(session.plan.links[0]["state"], "locked", "the shuffle leaves the door")
	check_eq(_doors(session.plan).size(), 2, "no door was lost or doubled")
	check_true(session.undo() and session.undo(), "two steps back")
	check_eq(session.plan.links[0]["state"], "auto", "unlocked")
	check_false(session.dirty, "as opened")
	# The design for the library knows no path; the house here does.
	check_false(session.blueprint().blocks.has("links"), "the copy has no foreign path")
	check_true(session.site_blueprint().blocks.has("links"), "the house keeps its door")
	var asked := BlockLotSite.request(session, session.blueprint(), _registry)
	check_true((asked["blueprint"] as BuildingBlueprint).blocks.has("links"), "and is built with it")
	# Another opening chosen over the door.
	var key := _doors(session.plan)[1] if _doors(session.plan)[1].w == 2 else _doors(session.plan)[0]
	_select(session, key)
	check_true(session.request_action(&"choose", {"field": &"detail", "value": &"window", "scope": &"surface"}), "a window instead")
	check_eq([session.plan.links[0]["state"], _doors(session.plan).size()], ["off", 1], "the path is told to leave it")
	_end()


func test_decor_keeps_off_the_paving() -> void:
	_begin()
	var plan := _plan()
	plan.decor.append({"id": &"tree", "x": 2.5, "z": 12.0, "turn": 0})
	var home := _stand(plan)
	var a := _network.add_node(Vector3(-20, 0, _spot(home, 0, 12.0).y))
	var b := _network.add_node(Vector3(20, 0, _spot(home, 0, 12.0).y))
	_network.add_segment(a.id, b.id, RoadProfileLibrary.new().get_profile(&"street"))
	var session := _session(home)
	check_false(session.dirty, "a design keeps its tree")
	check_false(session.plan.is_decor_hidden(session.plan.decor[0]), "it stays where it stood")
	check_false(session.add_decor(Vector2(5.0, 12.0)), "no new one on the street")
	check_true(session.add_decor(Vector2(5.0, 25.0)), "beside it is fine")
	# The same design as a new building beside that street.
	var fresh := BlockSession.new()
	fresh.load_blueprint(home.blueprint)
	fresh.site = BlockLotSite.for_instance(home)
	fresh.open_links()
	check_true(fresh.plan.is_decor_hidden(fresh.plan.decor[0]), "a new house leaves the tree out")
	check_eq(fresh.plan.decor.size(), 1, "but the design still has it")
	check_eq(fresh.blueprint().blocks["decor"], home.blueprint.blocks["decor"], "and saves it")
	_end()


func test_windows_join_split_and_go_down_to_the_floor() -> void:
	var session := BlockSession.new()
	var three := _three()
	session.commit_trial(three[0])
	var before := session.plan.to_dict()
	var cost := session.blueprint().calculate_base_cost()
	var row: Array[Vector4i] = three[1]
	_select(session, row[1])
	var info: Dictionary = session.get_snapshot()["opening"]
	check_eq([info["can"]["join_3"], info["set"]], ["", 1], "three can be joined")
	check_true(session.request_action(&"join_windows", {"count": 3}), "join")
	var joined := session.plan.set_at(Vector3i(row[1].x, 0, row[1].z), 2)
	check_eq((joined.get("keys", []) as Array).size(), 3, "one set of three")
	check_eq(session.blueprint().calculate_base_cost(), cost, "three windows cost what they did")
	check_true(session.blueprint().validate(), "it can be built")
	check_true(BlockMeshBuilder.build(session.plan, Vector2.ZERO) != null, "and drawn")
	check_true(session.request_action(&"shuffle", {"scope": &"building"}), "shuffle")
	check_eq(session.plan.set_at(Vector3i(row[1].x, 0, row[1].z), 2).get("keys", []).size(), 3, "still joined")
	session.undo()
	check_true(session.request_action(&"lower_opening"), "down to the floor")
	for key in row.slice(0, 3):
		check_eq(session.plan.detail_at(Vector3i(key.x, 0, key.z), 2, session.plan.auto_door()), &"garden_door", "a garden door")
	check_eq(_doors(session.plan).size(), 1, "the front door is where it was")
	check_true(session.blueprint().validate(), "it can be built")
	check_true(session.request_action(&"raise_opening"), "and up again")
	check_true(session.request_action(&"split_windows"), "apart")
	check_eq(session.plan.to_dict(), before, "nothing is left behind")
	check_eq(BlockPlan.from_dict(session.plan.to_dict()).to_dict(), before, "nor after a load")


## Notes the upright boxes, and passes everything on.
class Uprights extends "res://systems/building_editor/blocks/BlockSink.gd":
	var found: Array[Vector3] = []

	func box(frame: Transform3D, center: Vector3, size: Vector3, material: StringName, back: bool = false) -> void:
		super(frame, center, size, material, back)
		if absf(size.x - 0.21) < 0.001 and size.y > 2.0:
			found.append(frame * center)


func test_no_civic_pilaster_stands_in_joined_windows() -> void:
	var made := _three()
	var plan: BlockPlan = made[0]
	Choices.set_family(plan, &"civic", BUILDING)
	var row: Array[Vector4i] = made[1]
	var counts: Array = []
	for join in 2:
		if join == 1:
			var session := BlockSession.new()
			session.commit_trial(plan)
			_select(session, row[1])
			check_true(session.request_action(&"join_windows", {"count": 3}), "join")
			plan = session.plan
		var sink := Uprights.new()
		BlockMeshBuilder.append(plan, sink, Vector2.ZERO)
		var first := plan.rect_of(row[0].x, row[0].z)
		var last := plan.rect_of(row[2].x, row[2].z)
		var span := first.merge(last)
		var inside := 0
		for at in sink.found:
			if at.y < plan.level_base(1) and absf(at.z - span.end.y) < 0.3 and at.x > span.position.x + 0.3 and at.x < span.end.x - 0.3:
				inside += 1
		counts.append([inside, sink.found.size()])
	check_eq([counts[0][0], counts[1][0]], [4, 0], "two pilasters from two bays each, none in the joined windows")
	check_eq(int(counts[0][1]) - int(counts[1][1]), 4, "every other one stays")


## Giving the mesh of every step of a drag back at once made some frames 7 ms longer.
func test_a_drag_keeps_the_last_meshes_until_the_builder_closes() -> void:
	var session := BlockSession.new()
	session.commit_trial(_plan())
	var builder := BlockBuilder.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(builder)
	builder.open(session)
	var seen: Array[WeakRef] = []
	for i in 20:
		var trial := session.trial_mass(1, {"w": 8.0 + 0.5 * (i % 5)}, [])
		builder._show_trial(trial)
		seen.append(weakref(builder._model.mesh))
	var alive := seen.map(func(ref: WeakRef) -> bool: return ref.get_ref() != null)
	check_eq(alive.count(true), BlockBuilder.KEEP_SHOWN, "the last ones stay, older ones go")
	check_true(BlockBuilder.KEEP_SHOWN >= 4 and alive.slice(-BlockBuilder.KEEP_SHOWN).count(false) == 0, "the newest")
	builder.close()
	alive = seen.map(func(ref: WeakRef) -> bool: return ref.get_ref() != null)
	check_true(alive.count(true) <= 1, "closing lets them go")
	builder.free()


func test_what_cannot_be_joined_or_lowered_says_why() -> void:
	var session := BlockSession.new()
	var three := _three()
	session.commit_trial(three[0])
	var row: Array[Vector4i] = three[1]
	_select(session, row[0])
	session.request_action(&"choose", {"field": &"detail", "value": &"tall", "scope": &"surface"})
	_select(session, row[2])
	session.request_action(&"choose", {"field": &"detail", "value": &"tall", "scope": &"surface"})
	_select(session, row[1])
	var before := session.plan.to_dict()
	var can: Dictionary = session.get_snapshot()["opening"]["can"]
	check_true(str(can["join_2"]).contains("match"), "mismatched windows: %s" % can["join_2"])
	check_false(session.request_action(&"join_windows", {"count": 2}), "refused")
	check_eq(session.plan.to_dict(), before, "nothing changed")
	# Upstairs without anything outside.
	var up := _windows(session.plan, 1, 2)
	_select(session, up[1])
	check_eq(session.get_snapshot()["opening"]["can"]["lower"], Sets.NO_FLOOR, "no way out upstairs")
	check_false(session.request_action(&"lower_opening"), "refused")
	check_false(session.request_action(&"choose", {"field": &"detail", "value": &"garden_door", "scope": &"surface"}), "nor through the list")
	check_eq(session.plan.to_dict(), before, "nothing changed")
	# A dormer over it instead.
	check_eq(session.get_snapshot()["opening"]["can"]["dormer"], "", "a dormer fits")
	var plain := BlockMeshBuilder.build(session.plan, Vector2.ZERO).get_surface_count()
	check_true(session.request_action(&"add_dormer"), "add")
	check_true(plain > 0 and session.get_snapshot()["opening"]["can"]["undormer"] == "", "and take away")
	check_true(session.request_action(&"remove_dormer"), "remove")
	check_eq(session.plan.to_dict(), before, "as before")


func test_a_terrace_outside_lets_an_upper_window_down() -> void:
	var plan := _plan(2)
	var low := BlockMass.make(Rect2(0, 7.2, 9.6, 4.8), 0, 1)
	low["id"] = 2
	low["roof"] = "terrace"
	plan.masses.append(low)
	plan.rebuild_cells()
	Choices.set_family(plan, &"contemporary", {"scope": &"part", "part": 2, "surface": {}})
	Choices.choose(plan, &"roof", "terrace", BuildDetail.CUSTOM, {"scope": &"part", "part": 2, "surface": {}})
	var up := _windows(plan, 1, 2)
	check_true(not up.is_empty(), "windows over the terrace")
	check_eq(Sets.why_not_lower(plan, up[0]), "", "one can step out")


func test_windows_behind_a_wall_are_closed_and_come_back() -> void:
	var plan := _plan(1)
	var beside := [{"source": "building:x", "height_m": 6.0,
		"outline": PackedVector2Array([Vector2(-5, -5), Vector2(-0.2, -5), Vector2(-0.2, 15), Vector2(-5, 15)])}]
	var shown := _windows(plan, 0, 3)
	var wanted := Links.wanted_closed(plan, Transform3D.IDENTITY, beside)
	check_true(not shown.is_empty(), "windows on that side")
	check_eq(wanted.size(), plan.cells.keys().filter(func(cell: Vector3i) -> bool: return plan.shows_wall(cell, 3) and plan.detail_at(cell, 3, plan.auto_door()) != &"blank").size(), "each looks at the wall")
	var rows: Array = []
	for i in wanted.size():
		var row := wanted[i].duplicate(true)
		row["id"] = i + 1
		row["state"] = "auto"
		rows.append(row)
	plan.set_links(rows)
	check_eq(_windows(plan, 0, 3), [] as Array[Vector4i], "closed")
	plan.set_links([])
	check_eq(_windows(plan, 0, 3), shown, "and back")
	check_eq(Links.wanted_closed(plan, Transform3D.IDENTITY, []).size(), 0, "nothing in front, nothing closed")


func test_windows_behind_a_lower_roof_are_closed() -> void:
	var plan := _plan(2, Vector2(9.6, 7.2), &"cottage")
	var low := BlockMass.make(Rect2(9.6, 0, 6.0, 7.2), 0, 1)
	low["id"] = 2
	low["roof"] = "gable"
	plan.masses.append(low)
	plan.rebuild_cells()
	Choices.set_family(plan, &"cottage", BUILDING)
	Choices.choose(plan, &"gables", 10, BuildDetail.CUSTOM, {"scope": &"part", "part": 2, "surface": {}})
	var over := _windows(plan, 1, 1)
	var wanted := Links.wanted_closed(plan, Transform3D.IDENTITY, [])
	check_true(not over.is_empty() and not wanted.is_empty(), "the gable of the wing hides windows")
	for want in wanted:
		check_eq([want["sources"], want["track"]], [["part:2"], "1:1:1"], "only on the wall over the wing")
	Choices.choose(plan, &"roof", "flat", BuildDetail.CUSTOM, {"scope": &"part", "part": 2, "surface": {}})
	check_eq(Links.wanted_closed(plan, Transform3D.IDENTITY, []), [] as Array[Dictionary], "a flat roof hides none")


func test_every_family_and_the_old_looks_draw_each_door_shape() -> void:
	for family in BlockSession.Styles.ids():
		var plan := _plan(2, Vector2(9.6, 7.2), family)
		for width: float in [1.2, 2.2, 3.2]:
			for x: float in [1.0, 4.8]:
				plan.set_links(Links.resolve(plan, Transform3D.IDENTITY, [_end_at("path:a", Vector3(x, -0.6, 0), Vector2(0, 1), width)])["rows"])
				check_true(BlockMeshBuilder.build(plan, Vector2.ZERO) != null and plan.compile(&"t").validate(), "%s at %.1f m" % [family, width])
	var old := BlockPlan.new()
	var house := BlockMass.make(Rect2(0, 0, 9.6, 7.2), 0, 1)
	house["id"] = 1
	old.masses.append(house)
	old.massed = true
	old.rebuild_cells()
	check_eq(old.gen, 0, "an old look")
	var before := old.to_dict()
	old.set_links(Links.resolve(old, Transform3D.IDENTITY, [_end_at("path:a", Vector3(2.4, -0.4, 7.2), Vector2(0, -1), 2.2)])["rows"])
	check_eq(old.links.size(), 1, "gets a door too")
	check_true(BlockMeshBuilder.build(old, Vector2.ZERO) != null and old.compile(&"t").validate(), "and is drawn")
	old.set_links([])
	check_eq(old.to_dict(), before, "without a trace")
