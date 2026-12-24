extends TestCase
## BM8.5: climbing plants keep their root, look and pruning whatever happens to the wall,
## trellis or fence they grow on, and come back from a save in any order of loading.

const HEDGE := &"brick"

var _store: ClimberStore = null
var _fences: FenceField = null
var _canvas: TerrainCanvas = null
var _registry: BuildingRegistry = null
var _old := {}
var _notices: Array[Dictionary] = []


## A wall 6 x 3 m along x, facing the viewer at +z, with whatever is in the way.
func _wall(length: float = 6.0, clear: Array = [], key: String = "wall:1:0", host: Dictionary = {"kind": "wall", "sid": 1, "face": 0}) -> Dictionary:
	return {"key": key, "kind": &"wall", "host": host, "origin": Vector3.ZERO, "along": Vector3.RIGHT, "up": Vector3.UP, "out": Vector3.BACK,
		"size": Vector2(length, 3.0), "outline": PackedVector2Array([Vector2.ZERO, Vector2(length, 0), Vector2(length, 3), Vector2(0, 3)]),
		"clear": clear, "supports": PackedVector2Array(), "cling": true, "foot": PackedVector2Array([Vector2(0, -0.2), Vector2(length, -0.4)]), "next": [], "stamp": 1}


func _door(from: float, to: float) -> Dictionary:
	return {"kind": &"door", "points": PackedVector2Array([Vector2(from, -1), Vector2(to, -1), Vector2(to, 2.2), Vector2(from, 2.2)])}


func _ivy(along: float = 1.5, length: float = 6.0) -> Dictionary:
	return ClimberRules.make(4, "ivy", ClimberRules.wall_host(1, 0, length, along), 11, {"coverage": 0.8})


# --- rows ---------------------------------------------------------------------------


func test_a_row_holds_only_what_the_player_chose() -> void:
	var row := _ivy()
	check_eq(row["look"], {"coverage": 0.8}, "the rest stays a default")
	check_eq(ClimberRules.value_of(row, "maturity"), 1.0, "a default is read")
	var set_up := ClimberRules.with_values(row, {"height_m": 99.0, "density": "much", "direction": -3, "bloom": "white", "species": "rose", "nonsense": 1})
	check_eq(set_up["look"], {"coverage": 0.8, "height_m": 20.0, "direction": -1.0, "bloom": "white"}, "held to its range, damage ignored")
	check_eq([set_up["species"], set_up["seed"], set_up["host"]], ["rose", 11, row["host"]], "another species grows in the same place")
	check_eq(row, _ivy(), "the row given is not changed")


func test_damaged_rows_are_kept_and_skipped() -> void:
	var rows: Array = [_ivy(), "ivy", {"id": 9}, {"id": 5, "species": "ivy", "seed": 1, "host": {"kind": "moon", "at_m": 0.0}},
		{"id": 6, "species": "ivy", "seed": 1, "host": {"kind": "wall", "sid": 1, "face": 0, "at_m": NAN}}]
	check_eq(rows.filter(ClimberRules.is_usable).size(), 1, "one can be read")
	check_eq(ClimberRules.ids(rows), [4, 9, 5, 6] as Array[int], "but no number is given out twice")
	check_eq(ClimberRules.with_row(rows, ClimberRules.with_values(rows[0], {"density": 1.0})).slice(1).size(), 4, "a change keeps the others")
	check_eq(ClimberRules.without(rows, 4).size(), 4, "and so does removing one")


# --- places -------------------------------------------------------------------------


func test_a_root_follows_its_end_and_steps_aside() -> void:
	var near := _ivy(1.5)
	var far := _ivy(5.0)
	check_eq(ClimberRules.locate(near, [_wall()])["root_m"].x, 1.5, "where it was planted")
	check_eq(ClimberRules.locate(near, [_wall(9.0)])["root_m"].x, 1.5, "the start stays")
	check_eq(ClimberRules.locate(far, [_wall(9.0)])["root_m"].x, 8.0, "the end moves out")
	check_almost(ClimberRules.locate(near, [_wall()])["root_m"].y, -0.25, 0.001, "on the ground below the floor")
	var aside := ClimberRules.locate(near, [_wall(6.0, [_door(1.0, 2.2)])])
	check_eq(aside["status"], ClimberRules.MOVED, "a door where it stood")
	check_true(aside["root_m"].x <= 1.0 and aside["root_m"].x > 0.9, "it stands beside the door: %s" % aside["root_m"])
	check_eq(ClimberRules.locate(near, [_wall()])["status"], ClimberRules.OK, "and goes back when the door moves on")
	check_eq(ClimberRules.locate(near, [_wall(6.0, [_door(-1.0, 7.0)])])["status"], ClimberRules.LOST, "no ground is free")
	check_eq(ClimberRules.locate(near, [_wall(6.0, [_door(0.0, 5.0)])])["status"], ClimberRules.LOST, "nor within two metres")
	check_eq(ClimberRules.locate(near, [])["status"], ClimberRules.LOST, "the wall is gone")
	check_true(str(ClimberRules.lost_issue(near, "English ivy", "Its wall is gone.")["reason"]).contains("english ivy"), "the player is told")


func test_a_post_that_is_gone_hands_over_to_its_neighbour() -> void:
	var posts := func(count: int) -> Array:
		return range(count).map(func(n: int) -> Dictionary: return _wall(0.1, [], "post:4:%d" % n, {"kind": "attachment", "sid": 4, "n": n}))
	var row := ClimberRules.make(5, "rose", ClimberRules.attachment_host(4, 0.1, 0.05, 3), 3)
	check_eq(ClimberRules.locate(row, posts.call(4))["key"], "post:4:3", "its own post")
	var spot := ClimberRules.locate(row, posts.call(3))
	check_eq([spot["status"], spot["key"]], [ClimberRules.MOVED, "post:4:2"], "the nearest one left")
	var trellis := ClimberRules.make(5, "rose", ClimberRules.attachment_host(4, 1.8, 0.9), 3)
	check_eq(ClimberRules.locate(trellis, posts.call(4))["status"], ClimberRules.LOST, "a trellis is no post")


func test_places_in_the_world() -> void:
	var wall := _wall()
	check_true(ClimberRules.at_uv(wall, Vector2(2, 1), 0.5).is_equal_approx(Vector3(2, 1, 0.5)), "in front of the wall")
	var hit := ClimberRules.hit([wall], Vector3(2, 1, 5), Vector3.FORWARD)
	check_eq(hit.get("key", ""), "wall:1:0", "a ray from the front meets it")
	check_true(hit["uv"].is_equal_approx(Vector2(2, 1)), "at the place it points to")
	check_eq(ClimberRules.hit([wall], Vector3(2, 1, -5), Vector3.BACK), {}, "from behind it does not")
	check_eq(ClimberRules.host_on(wall, 1.5), _ivy()["host"], "a click makes the same host")


func test_pruning_goes_with_the_root() -> void:
	var row := ClimberRules.pruned(_ivy(5.0), Vector2(0.5, 1.0), 0.3)
	check_eq(row["cuts"], [{"x": 0.5, "y": 1.0, "r": 0.3}], "one mark")
	check_true(is_same(ClimberRules.pruned(row, Vector2(0.52, 1.0), 0.3), row), "the same cut again adds nothing")
	var plant := ClimberRules.plant_of(row, ClimberRules.locate(row, [_wall(9.0)]))
	check_eq([plant["root_m"].x, plant["pruned"]], [8.0, row["cuts"]], "a longer wall moves both")
	check_true(is_same(ClimberRules.regrown(row, Vector2(3, 1), 0.3), row), "nothing to restore elsewhere")
	check_eq(ClimberRules.regrown(row, Vector2(0.4, 1.0), 0.3), _ivy(5.0), "restored where the brush was")
	check_eq(ClimberRules.unpruned(row), _ivy(5.0), "or as a whole")
	var many := _ivy()
	for i in ClimberRules.MAX_CUTS + 20:
		many = ClimberRules.pruned(many, Vector2(i, 0), 0.3)
	check_eq(many["cuts"].size(), ClimberRules.MAX_CUTS, "a save can't grow without end")


func test_copies_and_mirrors() -> void:
	var porch := AttachmentRules.make(2, "porch", AttachmentRules.wall_host(1, 0, 0, 8.0, 4.0), 4.0, 1.8)
	var trellis := AttachmentRules.make(3, "trellis", AttachmentRules.attachment_host(2, 0, 4.0, 2.0), 1.8, 0.0)
	var rows: Array = [_ivy(), ClimberRules.make(6, "rose", ClimberRules.attachment_host(3, 1.8, 0.9), 7)]
	var names := {1: 11}
	names.merge(AttachmentRules.renamed([porch, trellis], {1: 11}, 12))
	check_eq(names, {1: 11, 2: 12, 3: 13}, "the names of what is copied")
	check_eq(AttachmentRules.copied([porch, trellis], {1: 11}, 12).map(func(row: Dictionary) -> int: return row["host"]["sid"]), [11, 12], "attachments as before")
	var made := ClimberRules.copied(rows, names, 14)
	check_eq(made.map(func(row: Dictionary) -> Array: return [row["id"], row["host"]["sid"], row["seed"]]), [[14, 11, 11], [15, 13, 7]], "plants go along and look the same")
	var row := ClimberRules.pruned(ClimberRules.with_values(_ivy(), {"direction": 0.5}), Vector2(0.5, 1.0), 0.3)
	var other := ClimberRules.mirrored(row)
	check_eq([other["host"]["from"], other["look"]["direction"], other["cuts"][0]["x"]], ["end", -0.5, -0.5], "mirrored")
	check_eq(ClimberRules.mirrored(other), row, "twice is the original")


# --- plants on fences ---------------------------------------------------------------


func _begin() -> void:
	CommandStack.clear()
	_old = {"canvas": TerrainService.get_canvas(), "ids": Ids.snapshot(), "services": {}}
	for key: StringName in [&"fences", &"fence_links", &"climbers", &"path_surfaces", &"buildings", &"parcels"]:
		_old["services"][key] = ServiceLocator.get_service(key)
		if _old["services"][key] != null:
			ServiceLocator.unregister(key, _old["services"][key])
	EconomyManager.reset()
	EconomyManager.set_balance_cents(1_000_000)
	_canvas = TerrainCanvas.new()
	_canvas.auto_flush = false
	_canvas.configure(null, false)
	TerrainService.register_canvas(_canvas)
	_open()
	_notices.clear()
	EventBus.notice_posted.connect(_hear)


func _open() -> void:
	_fences = FenceField.new()
	get_tree_root().add_child(_fences)
	_fences.setup()
	_store = ClimberStore.new()
	get_tree_root().add_child(_store)


func _close() -> void:
	for node: Node in [_store, _fences]:
		if is_instance_valid(node):
			node.free()


func _end() -> void:
	EventBus.notice_posted.disconnect(_hear)
	CommandStack.clear()
	_close()
	TerrainService.unregister_canvas(_canvas)
	_canvas.free()
	if is_instance_valid(_old["canvas"]):
		TerrainService.register_canvas(_old["canvas"])
	for key: StringName in _old["services"]:
		if is_instance_valid(_old["services"][key]):
			ServiceLocator.register(key, _old["services"][key])
	EconomyManager.reset()
	Ids.restore(_old["ids"])


func _hear(notice: Dictionary) -> void:
	_notices.append(notice)


func _fence(points: Array, kind: StringName = HEDGE) -> StringName:
	var command := _fences.build_fence(kind, 1.6, PackedVector2Array(points))
	check_true(CommandStack.commit(command), "a wall is built")
	_fences.draw_now()
	return command.after[0]["id"]


## A pruned ivy 2 m along the wall.
func _plant(fence: StringName, side: int = 0) -> StringName:
	var surface: Dictionary = _fences.get_climb_surfaces(fence)[side]
	var command := _store.plant("ivy", ClimberRules.host_on(surface, 2.0), {"coverage": 0.9})
	if command == null:
		return &""
	check_true(CommandStack.commit(command), "planted")
	var id := StringName(str(command.after[0]["id"]))
	check_true(CommandStack.commit(_store.change(ClimberRules.pruned(_store.get_plant(id), Vector2(0.4, 0.6), 0.25), "Prune")), "pruned")
	return id


## Everything that decides how a plant is drawn.
func _drawn(id: StringName) -> Array:
	var spot := _store.spot_of(id)
	if spot["status"] == ClimberRules.LOST or spot["status"] == ClimberRules.PENDING:
		return []
	return [ClimberRules.plant_of(_store.get_plant(id), spot), ClimberRules.at_uv(spot["surface"], spot["root_m"]), spot["surface"]["stamp"]]


func test_a_fence_offers_both_sides_bent_and_sloped() -> void:
	_begin()
	var side := _canvas.get_resolution()
	var values := PackedFloat32Array()
	for z in side:
		for x in side:
			values.append(_canvas.pixel_to_world(x, z).x * 0.1 if _canvas.has_method("pixel_to_world") else 1.0)
	_canvas.set_height_region(Rect2i(0, 0, side, side), values)
	var id := _fence([Vector2(0, 0), Vector2(6, 0), Vector2(6, 5)])
	var rows := _fences.get_climb_surfaces(id)
	check_eq(rows.map(func(row: Dictionary) -> String: return row["key"]), ["fence:%s:1" % id, "fence:%s:-1" % id], "two sides")
	check_almost(rows[0]["size"].x, 11.0, 0.001, "as long as the whole line")
	for row: Dictionary in rows:
		for u: float in [1.0, 5.0, 7.0, 10.5]:
			var flat := FenceShape.at(_fences.peek(id)["points"], u if int(row["host"]["side"]) > 0 else 11.0 - u)
			check_true(ClimberRules.frame_at(row, Vector2(u, 0.0)).basis.determinant() > 0.0, "leaves are not turned inside out")
			var foot := ClimberRules.at_uv(row, Vector2(u, 0.0))
			check_true(Vector2(foot.x, foot.z).distance_to(flat) < 0.13, "%s at %.1f m stands beside the line" % [row["key"], u])
			check_almost(foot.y, FenceField.ground_at(flat), 0.03, "on the ground")
			var from := ClimberRules.at_uv(row, Vector2(u, 0.7), 3.0)
			var hit := ClimberRules.hit(rows, from, (ClimberRules.at_uv(row, Vector2(u, 0.7)) - from).normalized())
			check_true(not hit.is_empty() and hit["key"] == row["key"] and hit["uv"].distance_to(Vector2(u, 0.7)) < 0.01, "picked where it is")
	check_true(CommandStack.commit(_fences.place_gate(id, 3.0, &"gate", 1.2)), "a gate")
	rows = _fences.get_climb_surfaces(id)
	for row: Dictionary in rows:
		var at := 3.0 if int(row["host"]["side"]) > 0 else 8.0
		check_eq([ClimberRules.is_clear(row, Vector2(at, 0.5)), ClimberRules.is_clear(row, Vector2(at + 0.7, 0.5)), ClimberRules.is_clear(row, Vector2(at - 0.7, 0.5))],
			[false, true, true], "the gate stays clear on side %d" % row["host"]["side"])
	check_eq(_fences.get_climb_surfaces(&"fence_none"), [] as Array[Dictionary], "no fence, nothing to climb")
	_end()


func test_planting_pays_once_and_undo_takes_all_back() -> void:
	_begin()
	var fence := _fence([Vector2(0, 0), Vector2(8, 0)])
	var before := EconomyManager.get_balance_cents()
	var id := _plant(fence)
	check_eq(before - EconomyManager.get_balance_cents(), ClimberRules.ROOT_CENTS, "pruning is free")
	check_eq(_plant(fence), &"", "no second one in the same place")
	check_true(_plant(fence, 1) != &"", "but one on the other side")
	for i in 4:
		check_true(CommandStack.undo(), "undo")
	check_eq([_store.get_plants().size(), EconomyManager.get_balance_cents()], [0, before], "nothing is left and nothing is lost")
	check_true(CommandStack.redo() and CommandStack.redo(), "redo")
	check_eq(_store.get_plant(id)["cuts"].size(), 1, "pruned again")
	EconomyManager.set_balance_cents(100)
	check_false(CommandStack.commit(_store.plant("ivy", ClimberRules.host_on(_fences.get_climb_surfaces(fence)[0], 6.0))), "not without the money")
	_end()


func test_a_removed_fence_brings_its_plant_back() -> void:
	_begin()
	var fence := _fence([Vector2(0, 0), Vector2(8, 0)])
	var id := _plant(fence)
	var was := _drawn(id)
	var row := _store.get_plant(id)
	var told: Array = []
	_store.plants_changed.connect(func(ids: Array) -> void: told.append_array(ids))
	check_true(CommandStack.commit(_fences.remove_fence(fence)), "the wall goes")
	_fences.draw_now()
	check_eq([_store.spot_of(id)["status"], _drawn(id), told], [ClimberRules.LOST, [], [id]], "nothing floats in the air")
	check_eq([_store.lost().size(), _store.get_plant(id)], [1, row], "it is kept and reported")
	check_eq(_notices.size(), 1, "told once")
	_fences.draw_now()
	check_true(CommandStack.undo(), "undo")
	_fences.draw_now()
	check_eq(_drawn(id), was, "the same plant in the same place")
	check_eq([_store.get_plants().size(), told], [1, [id, id]], "one plant, drawn again")
	# Unrelated fences don't touch it.
	_fence([Vector2(0, 20), Vector2(8, 20)])
	check_eq(told.size(), 2, "another wall is none of its business")
	_end()


func test_a_fence_in_the_same_place_takes_the_plant() -> void:
	_begin()
	var fence := _fence([Vector2(0, 0), Vector2(8, 0)])
	var id := _plant(fence)
	var row := _store.get_plant(id)
	CommandStack.commit(_fences.remove_fence(fence))
	_fences.draw_now()
	_fence([Vector2(2, -4), Vector2(2, 4)])
	check_eq(_store.spot_of(id)["status"], ClimberRules.LOST, "a wall across it is not the same")
	var other := _fence([Vector2(9, 0.1), Vector2(-1, 0.1)], &"stone")
	var spot := _store.spot_of(id)
	check_eq([spot["status"], str(spot["surface"]["host"]["fence"])], [ClimberRules.MOVED, String(other)], "drawn the other way round, it still takes it")
	var frame := ClimberRules.frame_at(spot["surface"], spot["root_m"])
	check_true(Vector2(frame.origin.x, frame.origin.z).distance_to(Vector2(row["host"]["x_m"], row["host"]["z_m"])) < ClimberStore.TAKE_OVER_M, "beside the old root")
	check_true(Vector2(frame.basis.z.x, frame.basis.z.z).angle_to(Vector2.from_angle(deg_to_rad(row["host"]["facing_deg"]))) < 0.1, "on the same side")
	check_eq(_store.get_plant(id), row, "the row still names its own wall")
	_end()


func test_the_order_of_loading_does_not_matter() -> void:
	_begin()
	var fence := _fence([Vector2(0, 0), Vector2(5, 0), Vector2(8, 3)])
	var id := _plant(fence)
	var gone := _fence([Vector2(20, 0), Vector2(28, 0)])
	var orphan := _plant(gone)
	CommandStack.commit(_fences.remove_fence(gone))
	var was := _drawn(id)
	var plants: Dictionary = bytes_to_var(var_to_bytes(_store.save_state()))
	var hosts: Dictionary = bytes_to_var(var_to_bytes(_fences.save_state()))
	check_false(str(plants).contains("stamp") or str(plants).contains("panels"), "no geometry is saved")
	for first: String in ["plants", "fences"]:
		_close()
		_open()
		SaveService.set("_restoring", true)
		if first == "plants":
			check_eq(_store.load_state(plants), OK, "plants first")
			check_eq([_store.spot_of(id)["status"], _store.lost(), _drawn(id)], [ClimberRules.PENDING, [] as Array[Dictionary], []], "waiting is not lost")
			_fences.load_state(hosts)
		else:
			_fences.load_state(hosts)
			_store.load_state(plants)
		SaveService.set("_restoring", false)
		_fences.draw_now()
		_store.call("_settle")
		check_eq(_drawn(id), was, "%s first: the same place, pruned as before" % first)
		check_eq(_store.lost().map(func(row: Dictionary) -> StringName: return row["id"]), [orphan], "%s first: only the one without a wall is lost" % first)
		check_eq([_store.save_state(), _fences.save_state()], [plants, hosts], "%s first: saved again without a change" % first)
	check_eq(_notices.size(), 0, "a load says nothing")
	# The host's provider may also be mounted later than the plants.
	_fences.free()
	check_eq(_store.spot_of(id)["status"], ClimberRules.PENDING, "without the provider it waits")
	_fences = FenceField.new()
	get_tree_root().add_child(_fences)
	_fences.setup()
	_fences.load_state(hosts)
	check_eq(_drawn(id), was, "and grows as soon as there is one")
	_end()


func test_a_real_save_file_brings_everything_back() -> void:
	_begin()
	var state := GameState.save_state()
	var others := {}
	for id: StringName in SaveService.get_provider_ids():
		if not id in [&"climbers", &"fences", &"state", &"economy", &"clock"]:
			others[id] = SaveService.get_provider(id)
			SaveService.unregister_provider(id)
	var id := _plant(_fence([Vector2(0, 0), Vector2(8, 0)]))
	var was := _drawn(id)
	var path := session_dir("bm85") + "/plants.res"
	check_eq(SaveService.save_to(path), OK, "saved")
	CommandStack.commit(_store.remove(id))
	var seen: Array = []
	var watch := func(_ids: Array) -> void: seen.append(SaveService.is_restoring())
	_store.plants_changed.connect(watch)
	check_eq(SaveService.load_from(path), OK, "loaded")
	check_eq([seen, SaveService.is_restoring()], [[true], false], "the plants came while others were still to come")
	check_eq(_drawn(id), was, "the same plant")
	DirAccess.remove_absolute(path)
	for key: StringName in others:
		SaveService.register_provider(key, others[key])
	GameState.load_state(state)
	_end()


func test_a_save_from_before_and_a_damaged_one() -> void:
	_begin()
	_plant(_fence([Vector2(0, 0), Vector2(8, 0)]))
	check_eq(_store.load_state({}), OK, "an older save has no such section")
	check_eq(_store.get_plants().size(), 0, "and no plants")
	var strange := {"plants": ["weed", {"id": "climber_zz", "species": "triffid"}, {"id": "climber_9", "species": "ivy", "seed": 1, "host": {"kind": "balloon", "at_m": 1.0}}]}
	check_eq(_store.load_state(strange), OK, "damaged rows don't stop a load")
	check_eq([_store.get_plants().size(), _store.save_state()], [0, strange], "they are not drawn, and written back as they were")
	check_true(ClimberRules.is_usable(ClimberRules.make(String(Ids.next(&"climber")), "ivy", _ivy()["host"], 1)), "new ids go on")
	check_eq(Ids.next(&"climber"), &"climber_101", "after every one in the file")
	_end()


# --- plants on buildings ------------------------------------------------------------


func _house() -> BuildingBlueprint:
	var session := BlockSession.new()
	session.new_building()
	session.plan.seed_value = 7
	session.set_mass(1, {"x": 0.0, "z": 0.0, "w": 8.0, "d": 6.0, "floors": 1})
	var data := session.plan.to_dict()
	data[ClimberRules.KEY] = [ClimberRules.pruned(_ivy(2.0, 8.0), Vector2(0.3, 0.8), 0.3)]
	return BlockPlan.from_dict(data).compile(&"bp_bm85")


func test_plants_go_where_their_building_goes() -> void:
	_begin()
	_registry = BuildingRegistry.new()
	_registry.setup(null)
	var house := BuildingInstance.new()
	house.id = &"building_85"
	house.blueprint = _house()
	house.blueprint_id = house.blueprint.id
	house.transform = Transform3D(Basis.IDENTITY, Vector3(5, 0, 5))
	check_true(_registry.add(house), "a house with ivy")
	var rows: Array = house.blueprint.blocks[ClimberRules.KEY].duplicate(true)
	check_eq(rows.size(), 1, "the plan carries it")
	check_true(_registry.move(house.id, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(20, 0, 5))), "moved and turned")
	check_eq(_registry.get_instance(house.id).blueprint.blocks[ClimberRules.KEY], rows, "nothing to rewrite")
	var command := DemolishBuildingCommand.new(_registry, _registry.get_instance(house.id))
	check_true(CommandStack.commit(command), "demolished")
	check_true(CommandStack.undo(), "undo")
	check_eq(_registry.get_instance(house.id).blueprint.blocks[ClimberRules.KEY], rows, "root, look and pruning are back")
	var saved: Dictionary = bytes_to_var(var_to_bytes(_registry.save_state()))
	check_eq(_registry.load_state(saved), OK, "reloaded")
	check_eq(_registry.get_instance(house.id).blueprint.blocks[ClimberRules.KEY], rows, "the same after a reload")
	_registry.shutdown()
	_registry.free()
	_end()


func test_the_price_is_part_of_the_building() -> void:
	var bare := _house()
	bare.blocks.erase(ClimberRules.KEY_CENTS)
	var with := bare.duplicate_blueprint()
	with.blocks[ClimberRules.KEY_CENTS] = ClimberRules.ROOT_CENTS
	check_eq(with.calculate_base_cost() - bare.calculate_base_cost(), ClimberRules.ROOT_CENTS, "added once")
	with.blocks.erase(ClimberRules.KEY)
	check_eq(with.calculate_base_cost(), bare.calculate_base_cost(), "a price without plants counts for nothing")
