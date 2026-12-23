extends "res://tests/TestCase.gd"
## BM3.5: one Apply, one charge and one undo for a property of several buildings.

const LOT := &"lot_bm35"
const OTHER_LOT := &"lot_bm35_b"
const HOUSE_CENTS := 900_000
const GARAGE_CENTS := 250_000

var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _terrain: PadTerrain = null
var _ids: Dictionary = {}
var _heard: Array[String] = []


## Ground that remembers its pads in order, so an undo out of order shows.
class PadTerrain extends Node:
	var pads: Array[Dictionary] = []

	func get_height_at(x: float, z: float) -> float:
		for index in range(pads.size() - 1, -1, -1):
			if (pads[index]["rect"] as Rect2).has_point(Vector2(x, z)):
				return pads[index]["y"]
		return x * 0.01

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		pads.append({"rect": ZoneGeom.bounds(footprint), "y": target_y})
		return pads.size()

	func undo_grading(token: Variant) -> void:
		if int(token) == pads.size():
			pads.pop_back()


## The smallest real part: grades, places and assigns one building.
class BuildPart extends EditorCommand:
	var property_part := false
	var building: BuildingInstance = null
	var lot: StringName = &""
	var ground: PadTerrain = null
	var fail := false
	var refuse_undo := false
	var token: Variant = null

	func execute() -> bool:
		var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
		token = ground.apply_grading(building.get_footprint_world(), 2.0)
		if fail or not registry.restore(building):
			ground.undo_grading(token)
			return false
		building.parcel_id = lot
		lots.assign_building(lot, building.id, true)
		return true

	func undo() -> bool:
		if refuse_undo:
			return false
		var registry := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		registry.detach(building.id)
		(ServiceLocator.get_service(&"parcels") as ParcelManager).release_building(lot, building.id)
		ground.undo_grading(token)
		return true

	func publish_applied() -> void:
		EventBus.building_placed.emit(building.id)

	func publish_reverted() -> void:
		EventBus.building_removed.emit(building.id)


## Charges by itself and does not know it is a part.
class SelfPayingPart extends EditorCommand:
	func _init() -> void:
		super(&"self_paying", -100)

	func execute() -> bool:
		return EconomyManager.deduct(100, "self")


# --- harness --------------------------------------------------------------------


func _begin() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_terrain = PadTerrain.new()
	get_tree_root().add_child(_terrain)
	for row: Array in [[LOT, -20.0], [OTHER_LOT, 40.0]]:
		var parcel := ZoneParcel.new()
		parcel.id = row[0]
		parcel.assign_polygon(ZoneGeom.rect_polygon(Rect2(row[1], -20.0, 40.0, 40.0)), 0.0)
		_parcels.add_parcel(parcel)
	_heard.clear()
	EventBus.building_placed.connect(_on_placed)
	EventBus.building_removed.connect(_on_removed)
	EventBus.parcel_changed.connect(_on_lot)
	EventBus.transaction_posted.connect(_on_money)


func _end() -> void:
	EventBus.building_placed.disconnect(_on_placed)
	EventBus.building_removed.disconnect(_on_removed)
	EventBus.parcel_changed.disconnect(_on_lot)
	EventBus.transaction_posted.disconnect(_on_money)
	CommandStack.clear()
	EconomyManager.reset()
	for node: Node in [_terrain, _parcels]:
		get_tree_root().remove_child(node)
		node.free()
	_registry.shutdown()
	_registry.free()
	Ids.restore(_ids)


func _on_placed(id: StringName) -> void:
	_heard.append("placed " + id)


func _on_removed(id: StringName) -> void:
	_heard.append("removed " + id)


func _on_lot(id: StringName) -> void:
	_heard.append("lot " + id)


func _on_money(cents: int, _reason: String) -> void:
	_heard.append("money %d" % cents)


func _box(width: float, depth: float) -> BuildingBlueprint:
	var blueprint := BuildingBlueprint.new()
	blueprint.id = &"bm35_box"
	blueprint.name = "Box"
	blueprint.use_tag = &"residential"
	blueprint.facade_material_id = &"brick"
	var floor := FloorData.new()
	floor.ceiling_height = 3.0
	floor.rect_walls(Rect2(0.0, 0.0, width, depth), &"brick", 0.2)
	floor.rebuild_slab()
	blueprint.floors.append(floor)
	blueprint.rebuild_slabs()
	return blueprint


## A stage that builds one box. `tweak` receives the part before it runs.
func _stage(size: Vector2, at: Vector3, tweak := Callable()) -> Callable:
	return func(_parts: Array[EditorCommand]) -> EditorCommand:
		var part := BuildPart.new(&"part", -HOUSE_CENTS)
		part.building = BuildingInstance.new()
		part.building.id = Ids.next(&"bld")
		part.building.blueprint = _box(size.x, size.y)
		part.building.blueprint_id = part.building.blueprint.id
		part.building.transform.origin = at
		part.lot = LOT
		part.ground = _terrain
		if tweak.is_valid():
			tweak.call(part)
		return part


func _house_and_garage(tweak_garage := Callable()) -> PropertyTransaction:
	var stages: Array[Callable] = [
		_stage(Vector2(10, 8), Vector3(-8, 2, 0)),
		_stage(Vector2(5, 6), Vector3(8, 2, 0), tweak_garage),
	]
	return PropertyTransaction.create(
		"Build house and garage", {"charge_cents": HOUSE_CENTS + GARAGE_CENTS}, Callable(), stages
	)


## Everything an Apply may touch, as one comparable value.
func _world() -> Dictionary:
	return {
		"funds": EconomyManager.get_balance_cents(),
		"buildings": _registry.save_state(),
		"lots": _parcels.save_state(),
		"lot_revisions": [_parcels.get_revision(), _parcels.get_parcel_revision(LOT)],
		"standing": _registry.query_aabb(Rect2(-50, -50, 200, 200)).size(),
		"ground": _terrain.pads.duplicate(true),
		"ids": Ids.snapshot(),
		"history": [CommandStack.get_undo_count(), CommandStack.get_redo_count()],
		"group_open": CommandStack.is_group_open(),
		"batching": _parcels.is_batching(),
	}


func _content() -> Dictionary:
	var world := _world()
	return {"funds": world["funds"], "rows": world["buildings"]["instances"], "ground": world["ground"],
		"lot": _parcels.get_parcel(LOT).get_building_ids(), "locked": _parcels.is_parcel_locked(LOT)}


# --- one Apply ------------------------------------------------------------------


func test_a_property_is_one_charge_one_entry_and_one_undo() -> void:
	_begin()
	var empty := _content()
	var command := _house_and_garage()
	check_true(CommandStack.commit(command), "house and garage are built")
	var ids := _parcels.get_buildings_for(LOT)
	check_eq(ids.size(), 2, "both stand on the lot")
	check_eq(CommandStack.get_undo_count(), 1, "one history entry")
	check_eq(EconomyManager.get_balance_cents(), int(empty["funds"]) - HOUSE_CENTS - GARAGE_CENTS, "charged once")
	check_eq(command.cost_cents, -(HOUSE_CENTS + GARAGE_CENTS), "the entry carries the price")
	check_eq(_heard, ["money -1150000", "lot lot_bm35", "placed " + ids[0], "placed " + ids[1]] as Array[String],
		"each thing is announced once, when everything stands")

	var built := _content()
	for round in 2:
		check_true(CommandStack.undo(), "undo")
		check_eq(_content(), empty, "undo takes both back, with the ground and the money")
		check_true(CommandStack.redo(), "redo")
		check_eq(_content(), built, "redo builds the same buildings with the same ids")
	_end()


func test_a_failure_after_a_valid_part_leaves_no_trace() -> void:
	_begin()
	# A building that stands already, so there are counters to keep.
	check_true(CommandStack.commit(PropertyTransaction.create("First", {}, Callable(),
		[_stage(Vector2(4, 4), Vector3(0, 2, 12))] as Array[Callable])), "a first building")
	CommandStack.undo()
	CommandStack.redo()
	var before := _world()
	_heard.clear()
	var switch := [true]
	var command := _house_and_garage(func(part: BuildPart) -> void: part.fail = switch[0])
	check_false(CommandStack.commit(command), "the garage fails after the house was built")
	check_eq(first_difference(before, _world(), "world"), "", "funds, lots, buildings, ground, ids, counters and history")
	check_eq(_heard, [] as Array[String], "nobody was told of a house that never was")
	check_eq(command.get_parts().size(), 0, "no part is left behind")

	switch[0] = false
	check_true(CommandStack.commit(command), "the same command works once the cause is gone")
	check_eq(_parcels.get_buildings_for(LOT).size(), 3, "all buildings stand")
	_end()


func test_a_failed_redo_and_a_refused_undo_change_nothing() -> void:
	_begin()
	var command := _house_and_garage()
	CommandStack.commit(command)
	var garage := command.get_parts()[1] as BuildPart
	var house := command.get_parts()[0] as BuildPart

	house.refuse_undo = true
	var built := _world()
	check_false(CommandStack.undo(), "the house cannot be reversed")
	check_eq(first_difference(built, _world(), "world"), "", "so its garage is put back")
	house.refuse_undo = false
	check_true(CommandStack.undo(), "the entry can still be undone")

	garage.fail = true
	var empty := _world()
	check_false(CommandStack.redo(), "the garage cannot be built again")
	check_eq(first_difference(empty, _world(), "world"), "", "so the house is not either")
	garage.fail = false
	check_true(CommandStack.redo(), "the entry can still be redone")
	_end()


func test_a_failure_inside_an_open_group_rolls_the_gesture_back() -> void:
	_begin()
	var before := _content()
	CommandStack.begin_group(&"gesture")
	check_true(CommandStack.commit(_house_and_garage()), "a property joins the open group")
	check_false(CommandStack.commit(_house_and_garage(func(part: BuildPart) -> void: part.fail = true)), "a second one fails")
	CommandStack.end_group()
	check_false(CommandStack.is_group_open(), "the group is closed")
	check_eq(CommandStack.get_undo_count(), 0, "and leaves no entry")
	check_eq(_content(), before, "nor any building, pad or charge")
	_end()


func test_a_property_survives_a_reload() -> void:
	_begin()
	var state := GameState.save_state()
	CommandStack.commit(_house_and_garage())
	CommandStack.undo()
	CommandStack.redo()
	var built := _content()
	var saved := bytes_to_var(var_to_bytes(SaveService.collect_save().sections)) as Dictionary
	var game := SaveGame.new()
	game.save_version = SaveService.SAVE_VERSION
	game.sections = saved
	_registry.load_state({})
	_parcels.load_state({})
	check_eq(SaveService.apply_save(game), OK, "the save opens")
	check_eq(first_difference(built, _content(), "content"), "", "same buildings, ids, lot, lock and money")
	check_false(CommandStack.can_undo(), "with no history")
	GameState.load_state(state)
	_end()


# --- price and fit --------------------------------------------------------------


func test_the_price_the_player_saw_is_the_price_charged() -> void:
	_begin()
	var city := {"charge_cents": 500, "revision": 7, "can_apply": true}
	var requote := func() -> Dictionary: return city
	var stages: Array[Callable] = [_stage(Vector2(10, 8), Vector3(0, 2, 0))]
	var before := _world()
	for change: Dictionary in [{"charge_cents": 501}, {"revision": 8}, {"can_apply": false, "reason": "No."}]:
		var seen := city.duplicate()
		city.merge(change, true)
		check_false(CommandStack.commit(PropertyTransaction.create("House", seen, requote, stages)), "refused: %s" % change)
		city.merge(seen, true)
	var poor := PropertyTransaction.create("House", {"charge_cents": EconomyManager.get_balance_cents() + 1}, Callable(), stages)
	check_false(CommandStack.commit(poor), "refused without the money")
	check_eq(first_difference(before, _world(), "world"), "", "nothing moved")
	check_true(CommandStack.commit(PropertyTransaction.create("House", city, requote, stages)), "accepted as quoted")
	check_eq(EconomyManager.get_balance_cents(), int(before["funds"]) - 500, "at the quoted price")
	_end()


func test_a_part_that_charges_by_itself_is_refused() -> void:
	_begin()
	var before := _world()
	var stages: Array[Callable] = [
		_stage(Vector2(10, 8), Vector3(0, 2, 0)),
		func(_parts: Array[EditorCommand]) -> EditorCommand: return SelfPayingPart.new(),
	]
	check_false(CommandStack.commit(PropertyTransaction.create("Twice", {"charge_cents": 900}, Callable(), stages)), "refused")
	check_eq(first_difference(before, _world(), "world"), "", "nothing was charged or built")
	_end()


# --- command groups -------------------------------------------------------------


func test_a_group_whose_undo_stops_halfway_stays_whole() -> void:
	_begin()
	CommandStack.begin_group(&"two")
	for x: float in [-8.0, 8.0]:
		CommandStack.commit(_stage(Vector2(5, 5), Vector3(x, 2, 0)).call([] as Array[EditorCommand]))
	CommandStack.end_group()
	var group := CommandStack._undo.back() as CommandStack.CommandGroup
	var built := _content()
	(group.commands[0] as BuildPart).refuse_undo = true
	check_false(CommandStack.undo(), "the first member refuses")
	check_eq(_parcels.get_buildings_for(LOT).size(), 2, "the second one is back")
	check_eq(_content()["ground"], built["ground"], "with its ground")
	(group.commands[0] as BuildPart).refuse_undo = false
	check_true(CommandStack.undo(), "and the whole group can be undone later")
	check_eq(_registry.get_count(), 0, "leaving nothing")
	_end()


# --- the real parts of the wave --------------------------------------------------


func _design(title: String, width: float, depth: float, floors: int = 1) -> BuildingBlueprint:
	var session := BlockSession.new()
	session.set_mass(1, {"w": width, "d": depth, "floors": floors})
	session.plan.name = title
	return session.plan.compile(StringName("bm35_" + title.to_lower()))


## The request with whatever warnings it has accepted, as a second press on Apply does.
func _accepted(request: Dictionary) -> Dictionary:
	request.merge({"registry": _registry, "terrain": _terrain})
	var quote := BuildingProperty.quote(request)
	request["acknowledged"] = quote["codes"]
	request["acknowledged_revision"] = quote["issue_revision"]
	return request


## The registry keeps no order of its own: a building put back stands last in the list.
func _by_id(world: Dictionary) -> Dictionary:
	var rows: Array = world["buildings"]["instances"].duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	world["buildings"]["instances"] = rows
	return world


## What stands, without the edit counters: an undo counts as an edit too.
func _settled() -> Dictionary:
	var rows: Array = _by_id(_world())["buildings"]["instances"].duplicate(true)
	for row: Dictionary in rows:
		row.erase("revision")
	return {"funds": EconomyManager.get_balance_cents(), "rows": rows, "ground": _terrain.pads.duplicate(true),
		"lots": [LOT, OTHER_LOT].map(func(id: StringName) -> Array: return [_parcels.get_buildings_for(id), _parcels.is_parcel_locked(id)])}


## Every part after the first fails once. Then the change is made, undone and redone.
func _survives_late_failures(command: EditorCommand, label: String) -> void:
	var transaction := command as PropertyTransaction
	if transaction == null:
		check_true(false, "%s is a property change" % label)
		return
	var honest := transaction._stages.duplicate()
	for index in range(1, honest.size()):
		var clean := _by_id(_world())
		_heard.clear()
		var stage: Callable = honest[index]
		transaction._stages[index] = func(done: Array[EditorCommand]) -> EditorCommand:
			var part: EditorCommand = stage.call(done)
			if not "fault_injection" in part:
				return null
			part.set("fault_injection", &"parcel")
			return part
		check_false(CommandStack.commit(command), "%s: part %d fails" % [label, index + 1])
		check_eq(first_difference(clean, _by_id(_world()), "world"), "", "%s: no trace of it" % label)
		check_eq(_heard, [] as Array[String], "%s: and not a word" % label)
		transaction._stages[index] = stage
	var before := _settled()
	var steps := CommandStack.get_undo_count()
	_heard.clear()
	check_true(CommandStack.commit(command), "%s works afterwards" % label)
	check_eq(CommandStack.get_undo_count(), steps + 1, "%s: one entry" % label)
	check_true(_heard.filter(func(line: String) -> bool: return line.begins_with("money")).size() <= 1, "%s: at most one charge" % label)
	check_eq(int(before["funds"]) - EconomyManager.get_balance_cents(), -command.cost_cents, "%s: at the price of the entry" % label)
	var after := _settled()
	for round in 2:
		check_true(CommandStack.undo(), "%s: undo" % label)
		check_eq(first_difference(before, _settled(), "undo"), "", "%s: undo is exact" % label)
		check_true(CommandStack.redo(), "%s: redo" % label)
		check_eq(first_difference(after, _settled(), "redo"), "", "%s: redo is exact" % label)


func test_real_parts_leave_no_trace_when_a_later_one_fails() -> void:
	_begin()
	EconomyManager.balance_cents = 500_000_037
	var parts := []
	for row: Array in [["House", 10.0, 8.0, 2, Vector2(-9, 0)], ["Garage", 5.0, 6.0, 1, Vector2(4, 5)], ["Shed", 3.0, 3.0, 1, Vector2(12, -8)]]:
		parts.append({"kind": &"new", "blueprint": _design(row[0], row[1], row[2], row[3]), "anchor": row[4], "rotation": 0.0,
			"snap": false, "parcel_id": LOT, "label": str(row[0]).to_lower()})
	_survives_late_failures(BuildingProperty.command(_accepted({"parts": parts})), "build")
	var house := _registry.get_instance(_parcels.get_buildings_for(LOT)[0])
	check_eq(_registry.get_accessories(house.id).size(), 2, "garage and shed belong to the house")
	var garage := _registry.get_accessories(house.id)[0]
	_survives_late_failures(BuildingProperty.command(_accepted({"parcel_id": LOT, "parts": [
		{"kind": &"revision", "building_id": house.id, "blueprint": _design("House", 10, 8, 3)},
		{"kind": &"revision", "building_id": garage.id, "blueprint": _design("Garage", 5, 7)}]})), "change")
	_survives_late_failures(BuildingProperty.command(_accepted({"kind": &"relocate", "building_id": house.id, "parcel_id": OTHER_LOT,
		"transform": house.transform.translated(Vector3(60, 0, 0))})), "move")
	check_eq(_parcels.get_buildings_for(OTHER_LOT).size(), 3, "all three moved")
	check_eq(_parcels.get_buildings_for(LOT).size(), 0, "nothing stays behind")
	_survives_late_failures(BuildingProperty.demolish(_registry, house), "demolition")
	check_eq(_registry.get_count(), 0, "all gone")
	_end()
