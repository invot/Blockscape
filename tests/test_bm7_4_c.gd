extends TestCase
## BM7.4: decks, porches and balconies keep their place, their finishes and their price,
## and outlive the wall they stand on.

const LOT := &"lot_bm74"

var _registry: BuildingRegistry = null
var _parcels: ParcelManager = null
var _ground: Slope = null
var _ids: Dictionary = {}


## A slope that stays level where a building was put.
class Slope extends Node:
	var pads: Array[Dictionary] = []

	func get_height_at(x: float, z: float) -> float:
		for pad in pads:
			if (pad["area"] as Rect2).grow(0.5).has_point(Vector2(x, z)):
				return pad["y"]
		return x * 0.05 + z * 0.02

	func apply_grading(footprint: PackedVector2Array, target_y: float) -> Variant:
		pads.append({"area": ZoneGeom.bounds(footprint), "y": target_y})
		return pads.size()

	func undo_grading(_token: Variant) -> void:
		pads.pop_back()


func _porch(length: float = 8.0, along: float = 4.0, id: int = 2) -> Dictionary:
	return AttachmentRules.make(id, "porch", AttachmentRules.wall_host(1, 0, 0, length, along), 4.0, 1.8, 0.0,
		{"rail_sides": "outer"}, {"post": "bx_board_painted:turn:ffffff"})


# --- rows and hosts -----------------------------------------------------------


func test_a_porch_follows_the_end_it_is_nearest_to() -> void:
	var near := _porch(8.0, 2.5)
	var far := _porch(8.0, 5.7)
	var middle := _porch(8.0, 4.1)
	check_eq([near["host"]["from"], far["host"]["from"], middle["host"]["from"]], ["start", "end", "center"], "the end followed")
	for row: Dictionary in [near, far, middle]:
		check_eq(AttachmentRules.fit_on(row, 8.0, 0.9)["status"], AttachmentRules.OK, "fits where it was put")
	check_almost(AttachmentRules.fit_on(near, 12.0, 0.9)["at_m"], 2.5, 0.001, "stays by the start")
	check_almost(AttachmentRules.fit_on(far, 12.0, 0.9)["at_m"], 9.7, 0.001, "stays by the end")
	check_almost(AttachmentRules.fit_on(middle, 12.0, 0.9)["at_m"], 6.1, 0.001, "stays in the middle")


func test_a_short_wall_narrows_it_and_a_long_one_brings_it_back() -> void:
	var row := _porch()
	var before := row.duplicate(true)
	var tight := AttachmentRules.fit_on(row, 3.0, 0.9)
	check_eq([tight["status"], tight["width_m"], tight["at_m"]], [AttachmentRules.MOVED, 3.0, 1.5], "as wide as the wall")
	check_eq(AttachmentRules.fit_on(row, 0.5, 0.9)["status"], AttachmentRules.LOST, "too short for any porch")
	check_eq(row, before, "the wish is not touched")
	check_eq(AttachmentRules.fit_on(row, 8.0, 0.9), {"status": AttachmentRules.OK, "at_m": 4.0, "width_m": 4.0}, "back as it was")
	var wide := _porch()
	wide["width_m"] = 0.0
	check_eq(AttachmentRules.fit_on(wide, 8.0, 0.9, 3.0)["width_m"], 3.0, "no width: the usual one")
	row["host"]["wrap_end_m"] = 2.0
	check_eq(AttachmentRules.fit_on(row, 8.0, 0.9), {"status": AttachmentRules.OK, "at_m": 5.0, "width_m": 6.0}, "a wrap reaches its corner")


func test_damaged_rows_are_kept_and_skipped() -> void:
	var bad: Array = [null, 7, {}, {"id": 3}, _porch(), _porch(), _porch(), _porch()]
	bad[4]["host"]["at_m"] = "two"
	bad[5]["width_m"] = NAN
	bad[6]["host"]["kind"] = "moon"
	bad[7]["host"].erase("storey")
	for row: Variant in bad:
		check_false(AttachmentRules.is_usable(row), "not usable: %s" % str(row).left(40))
	var rows := bad + [_porch(8.0, 4.0, 9)]
	check_eq(AttachmentRules.with_row(rows, _porch(8.0, 2.0, 9)).size(), rows.size(), "replaced, the damaged stay")
	check_eq(AttachmentRules.without(rows, 9).size(), rows.size() - 1, "only the asked one goes")
	check_true(3 in AttachmentRules.ids(rows), "a damaged row keeps its number")
	check_eq(AttachmentRules.hosted_by(rows, 1), [9] as Array[int], "found among damaged rows")


func test_copies_and_children() -> void:
	var step := AttachmentRules.make(3, "deck", AttachmentRules.attachment_host(2, 0, 4.0, 2.0), 3.0, 1.0)
	var yard := AttachmentRules.make(4, "deck", AttachmentRules.ground_host(Vector2(1, -9)), 3.0, 3.0)
	var rows := [_porch(), step, yard]
	check_eq(AttachmentRules.hosted_by(rows, 1), [2, 3] as Array[int], "the step stands on the porch on the part")
	var made := AttachmentRules.copied(rows, {1: 5}, 6)
	check_eq([made.size(), made[0]["id"], made[0]["host"]["sid"], made[1]["id"], made[1]["host"]["sid"]], [2, 6, 5, 7, 6], "copied as a set")
	check_eq(made[0]["finishes"], rows[0]["finishes"], "with its finishes")
	var moved := AttachmentRules.shifted(rows, Vector2(2, 1))
	check_eq([moved[2]["host"]["x_m"], moved[2]["host"]["z_m"]], [3.0, -8.0], "the free one is shifted")
	check_eq([moved[0], moved[1]], [rows[0], rows[1]], "the others go with their host")
	check_eq(rows[2]["host"]["x_m"], 1.0, "the original is not touched")


# --- lot, ground, price -------------------------------------------------------


func test_what_leaves_the_lot_is_named() -> void:
	var lot := ZoneGeom.rect_polygon(Rect2(0, 0, 20, 20))
	var issues := AttachmentRules.fit_issues({
		7: ZoneGeom.rect_polygon(Rect2(18, 5, 2.8, 3)), 3: ZoneGeom.rect_polygon(Rect2(17, 5, 3, 3)),
	}, lot, {7: "Balcony"})
	check_eq(issues.size(), 1, "touching the line is fine")
	check_eq([issues[0]["target"], issues[0]["severity"], issues[0]["code"]], [7, &"blocking", &"attachment_fit"], "which one")
	check_eq(issues[0]["reason"], "The balcony reaches 0.8 m past the lot line.", "in words")
	# An L-shaped lot: every corner of the deck inside, its middle not.
	var bent := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 20), Vector2(12, 20), Vector2(12, 10), Vector2(8, 10), Vector2(8, 20), Vector2(0, 20)])
	check_true(AttachmentRules.past_lot(ZoneGeom.rect_polygon(Rect2(6, 12, 8, 3)), bent) > 1.0, "over the notch")


func test_the_ground_is_remembered() -> void:
	var fall := func(point: Vector2) -> float: return point.x * 0.1 - point.y * 0.05
	var ground := AttachmentRules.make_ground(Rect2(-3.2, -4, 7, 5), fall)
	for point: Vector2 in [Vector2(-3, -4), Vector2(0.3, 0.2), Vector2(3.8, 1.0)]:
		check_almost(AttachmentRules.ground_at(ground, point), fall.call(point), 0.011, "height at %s" % point)
	check_almost(AttachmentRules.ground_at(ground, Vector2(-90, -4)), fall.call(Vector2(-3.5, -4)), 0.011, "the edge goes on")
	var again: Variant = bytes_to_var(var_to_bytes(ground))
	check_eq(AttachmentRules.ground_at(again, Vector2(1, 1)), AttachmentRules.ground_at(ground, Vector2(1, 1)), "the same after a save")
	for bad: Variant in [null, {}, {"x_m": 0, "z_m": 0, "step_m": 0.0, "columns": 2, "heights": [1.0, 2.0]},
			{"x_m": 0, "z_m": 0, "step_m": 1.0, "columns": 3, "heights": [1.0, 2.0]},
			{"x_m": 0, "z_m": 0, "step_m": 1.0, "columns": 1, "heights": ["a"]}]:
		check_eq(AttachmentRules.ground_at(bad, Vector2.ONE), 0.0, "flat without a usable grid")
	check_true((AttachmentRules.make_ground(Rect2(0, 0, 400, 400), fall)["heights"] as Array).size() <= AttachmentRules.MAX_GROUND_CELLS, "a huge area is coarser")


func test_the_price_is_part_of_the_building() -> void:
	var bare := _house(0)
	var with := _house(123_400)
	check_eq(with.calculate_base_cost() - bare.calculate_base_cost(), 123_400, "added once")
	var orphan := bare.duplicate_blueprint()
	orphan.blocks[AttachmentRules.KEY_CENTS] = 99_900
	check_eq(orphan.calculate_base_cost(), bare.calculate_base_cost(), "a price without rows counts for nothing")
	check_eq(AttachmentRules.price_of({"attachments": [], "attachment_cents": "many"}), 0, "a damaged price")
	check_false(bare.blocks.has(AttachmentRules.KEY), "a house without one does not write the key")


# --- the Studio's records -----------------------------------------------------


func test_studio_records_become_rows() -> void:
	var porch := DetailPlacement.create(&"porch", &"s1", &"slab", Vector2(3, -0.2))
	porch.width = 3.0
	porch.depth = 1.8
	porch.elevation_offset = 0.2
	porch.params = {"rail_height": 1.1}
	porch.slots = {"deck": "timber", "columns": "brick", "rail": "trim"}
	var balcony := DetailPlacement.create(&"balcony", &"s2", &"wall", Vector2(8.0, 2.0))
	var patio := DetailPlacement.create(&"deck", &"s1", &"terrain", Vector2(0, 10))
	patio.depth = 3.0
	var astray := DetailPlacement.create(&"balcony", &"s2", &"wall", Vector2(4, 30))
	var walls := [
		{"sid": 1, "face": 0, "storey": 0, "level": 0, "a": Vector2(0, 0), "b": Vector2(8, 0)},
		{"sid": 1, "face": 1, "storey": 0, "level": 0, "a": Vector2(8, 0), "b": Vector2(8, 6)},
		{"sid": 1, "face": 1, "storey": 1, "level": 1, "a": Vector2(8, 0), "b": Vector2(8, 6)},
	]
	var records: Array = []
	for pair: Array in [[0, porch], [1, balcony], [0, patio], [1, astray]]:
		records.append({"storey": pair[0], "record": (pair[1] as DetailPlacement).to_dict()})
	records.append({"storey": 0, "record": {"descriptor_id": "deck", "anchor": {"point": ["x", 1]}}})
	var made := AttachmentRules.from_details(records, walls, 4)
	var rows: Array = made["rows"]
	check_eq(rows.size(), 4, "all but the damaged one")
	for row: Variant in rows:
		check_true(AttachmentRules.is_usable(row), "usable")
	check_eq([rows[0]["id"], rows[0]["type"], rows[0]["width_m"], rows[0]["depth_m"], rows[0]["lift_m"]], [4, "porch", 3.0, 1.8, 0.2], "the porch")
	check_eq(rows[0]["finishes"], {"floor": "timber", "post": "brick", "rail": "trim"}, "its finishes")
	check_eq(rows[0]["params"], {"rail_height": 1.1}, "its choices")
	check_eq([rows[1]["host"]["face"], rows[1]["host"]["storey"], AttachmentRules.fit_on(rows[1], 6.0, 0.9, 2.4)["at_m"]], [1, 1, 2.0], "the balcony on its wall upstairs")
	check_eq([rows[2]["host"]["kind"], rows[2]["host"]["z_m"]], ["ground", 11.5], "the patio on the ground")
	check_eq(made["lost"], [7] as Array[int], "the astray one is reported")
	check_eq(AttachmentRules.lost_issue(rows[3], "Balcony")["reason"], "The balcony has nothing to stand on: its wall is gone or too short.", "in words")


# --- apply, undo, reload ------------------------------------------------------


## A plain house; with cents it has a porch at that price.
func _house(cents: int, along: float = 4.0) -> BuildingBlueprint:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 8.0, "d": 6.0, "floors": 1})
	var out := session.plan.compile(&"bp_bm74")
	if cents > 0:
		out.blocks[AttachmentRules.KEY] = [_porch(8.0, along)]
		out.blocks[AttachmentRules.KEY_CENTS] = cents
	return out


func _town() -> void:
	_ids = Ids.snapshot()
	CommandStack.clear()
	EconomyManager.reset()
	GridManager.reset()
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	_parcels = ParcelManager.new()
	get_tree_root().add_child(_parcels)
	_ground = Slope.new()
	get_tree_root().add_child(_ground)
	_parcels.add_community(ZoneGeom.rect_polygon(Rect2(-60, -60, 160, 120)))
	var parcel := ZoneParcel.new()
	parcel.id = LOT
	parcel.assign_polygon(ZoneGeom.rect_polygon(Rect2(-10.0, -10.0, 20.0, 20.0)), 0.0)
	parcel.community_id = _parcels.get_communities()[0]["id"]
	_parcels.add_parcel(parcel)
	_parcels.enforce_communities = true


func _leave_town() -> void:
	CommandStack.clear()
	EconomyManager.reset()
	for node: Node in [_ground, _parcels]:
		get_tree_root().remove_child(node)
		node.free()
	_registry.shutdown()
	_registry.free()
	Ids.restore(_ids)


func _accepted(request: Dictionary) -> Dictionary:
	var quote := LiveLotQuote.compute(request)
	request["acknowledged"] = quote["codes"]
	request["acknowledged_revision"] = quote["issue_revision"]
	return request


func _build(design: BuildingBlueprint) -> BuildingInstance:
	var command := ApplyLotEditCommand.prepare(_accepted({"kind": &"new", "blueprint": design, "anchor": Vector2.ZERO, "rotation": 0.0,
		"snap": false, "parcel_id": LOT, "registry": _registry, "terrain": _ground, "parcels": _parcels}))
	check_true(CommandStack.commit(command), "built: %s" % command.get_reason())
	return _registry.get_all()[0] if _registry.get_count() > 0 else null


func _revision(id: StringName, design: BuildingBlueprint) -> Dictionary:
	return _accepted({"kind": &"revision", "building_id": id, "blueprint": design, "parcel_id": LOT,
		"registry": _registry, "terrain": _ground, "parcels": _parcels})


func test_moving_a_porch_costs_the_difference_and_undo_returns_it() -> void:
	_town()
	var id := _build(_house(100_000)).id
	var start := EconomyManager.get_balance_cents()
	# Further down the slope its posts are longer.
	var command := ApplyLotEditCommand.prepare(_revision(id, _house(130_000, 6.0)))
	check_eq(int(command.get_quote()["charge_cents"]), 30_000, "the difference is quoted")
	check_true(CommandStack.commit(command), "applied: %s" % command.get_reason())
	check_eq(start - EconomyManager.get_balance_cents(), 30_000, "and paid")
	check_eq(_registry.get_instance(id).blueprint.blocks["attachments"][0]["host"]["from"], "end", "it stands there")
	check_true(CommandStack.undo(), "undo")
	check_eq(EconomyManager.get_balance_cents(), start, "paid back exactly")
	check_eq(_registry.get_instance(id).blueprint.blocks["attachments"][0]["host"]["from"], "center", "it stands where it was")
	check_true(CommandStack.redo(), "redo")
	check_eq(start - EconomyManager.get_balance_cents(), 30_000, "the same price again")
	var back := ApplyLotEditCommand.prepare(_revision(id, _house(100_000)))
	check_true(CommandStack.commit(back), "moved back")
	check_eq(start - EconomyManager.get_balance_cents(), 30_000, "moving back is free and refunds nothing")
	_leave_town()


func test_a_blueprint_reloads_with_and_without_attachments() -> void:
	for design: BuildingBlueprint in [_house(0), _house(100_000)]:
		var again := BuildingBlueprint.from_dict(bytes_to_var(var_to_bytes(design.to_dict())))
		check_eq(again.get_signature(), design.get_signature(), "the same after a reload")
		check_eq(again.calculate_base_cost(), design.calculate_base_cost(), "at the same price")
	# A plan written by a game that did not know the key.
	var old := _house(0).blocks
	check_eq(BlockPlan.from_dict(old).to_dict(), old, "an older plan is written back as it was")
