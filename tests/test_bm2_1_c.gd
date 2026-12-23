extends "res://tests/TestCase.gd"
## BM2.1 — generation rules, stored choices and old designs (CR-093), and saves this
## build refuses to open.

## A plan exactly as Wave 1 stored it: five parts in the five old styles, seed 421,
## three hand-set faces, one tree. var_to_bytes, deflated. Never regenerate it.
const WAVE1_PLAN := "eJy9nE1u20YYhimJSmwnLQq0iwLuwkeo2668idxLdKnS1FgiSpMCSUd2Vl70EF1mk12vUEBHyRF6g2SG5FDjT5QtmY/kYDDm38OZ9/3Il7bMnHqe971uvm6vdAvCUCVFtXyi2zyIkmJcqCCu1g11C1Uc57r/Sbf/6t4c2/eqL7fv1ew3DSvMVHBTrjPtOg4K0x/plqXp9ThTk6d4/Y68Hjw+yes6vr7Hjk/yuo5v0OLLJp6plWlwFat6n22ZT835pcyn5r0r0/WcZpJzt0xi7v4efJdMYu6SuY+5D/bA9PfAHIJMsuYlk/R9HzVvmaTvPY/33TIJ34eilgjfJZPwXTIJ3yWT8F0yCd8lk/SdvN4lk/SdvN4lk/SdvN4lk/C97XmbZhK+Sybhe9uzPM0k507W/OsNvh83TH1Avc5cD7NovhOvB/P6MG8A83yIJ2uR4lF+yBqkeJQf8n7blWcb5YdtlB9uI3mUH+7YCJ778z3Jo/ywPMqPgcf6MfBYP3zYD8uj/LA8yg/Lo/zwPcaPI8cHwg/J6+qH5HX1Q/K6+iF5lB9Unkse5QeV55JH+UHlueVReS55lB9Unkse5QeV50fOuEg/qDyXPMoPKs8lj/KDynPJo/yg8lzyKD+oPD92fCD8kLyufkheVz8kr6sfkkf5QeW55FF+UHkueZQfVJ5bHpXnkkf5QeW55FF+UHl+7IyL9IPKc8mj/KDyXPIoP6g8lzzKDyrPJY/yg8rzE8cH14/V7/AXs6hQ5Trzu4FCZVkQqp2Y6581dGf298Bc/3zt5czNn910Z5J6bv7spjuT1FPmKckk9ZTZRTJJPWUekkxST5mLJJPUU+YZyST1lLlGMkk93b8loZmknpZJ6mmZhJ5vHB0pPSWT0FMyCT0lk9STzHfJJPUk810yST3JfJdMUk8y3yWT1JPMd8kk9STzXTJJPcl8l0xSTzLfJZPUk8x3yST1JPNdMgk93zo6UnpKJqGnZBJ6SiapJ5nvkknqSea7ZJJ6kvkumaSeZL5LJqknme+SSepJ5rtkknqS+S6ZpJ5kvksmqSeZ75JJ6knmu2S+VE+/ZkxUmGZe9T5zr+59pxWZUoNS4dGy6r2lq48Z13UQBhO1Ws5UMlFZtTystiv77vSg7t3xy2cL19NyDEEcu8e0va/jHjMs53mbTMS52v7uxj3O6HUVxGGa3JfL3+g2LUHjmYqms6I+VmsxsvtXG3J9nl69baXDTZDnZuJ2DKe6/eBsf+69c78cT67cMZo5T5pxLEdS41NvVWdm/c8X+p/QcrXt/OKXFs0aX+M0zfLHtWvWl+9Y1Ou/6C97bUeTx9fOUamBrsAoaM5ZztE5p7u86Z2OeVSEs2bOP/5u52Jq2e7jvvdxUm8bh2mcZt7G2s9nwdweY9hX6V1TB/k8CKNk2oxBvVfZvTPuvLhvzmf2D9OiCKbKuW6iG1/4tmjm4F3a4xZRMkkXeXNccFukdv+71f4N44Ozjq+n7y7b6sn6WdXMrxfnXvv1Imtm6G1fM7a+2mrmKovCvzbUTNtnktvUjPu55aHrxYy5SBfJLL3N7brna2bZ3HO2rJnLw9TM59Z7kOecw62JVzvUhM22l99HVlm4TU3IvDx0XZSZkeroTLatif93rIk/D1QTH3eqCfdZ4rmasOc/VLb43ur/Bzl0PfglK53v5/6wXK7XwsM7vhYedqqFXZ4zbL7spxZ+O/hzhsmFINbzSPRkNtSEOae29zYvzGy3vU983FwbWThbr42Hd+u1UdWXaUlwo+xY/gjeq7PzsyxdbK91V03L60KpiamBT71q+W2pU5rd14/q7nP6c89rZlkn8VivaMacqTya6Mo3Itt99KWaR2ny6J5lvr+rn/G/XWlV/6z00PzMZO+1Vt/6fjyy2trMrvqzuh9d2vt21f9d9//U/b+Xdgwf6jG89lb39afP9Xlkn/nsOb8C/totmA=="
const WAVE1_BYTES := 19224
## What Wave 1 drew and priced for it.
const WAVE1_MESH := "d49d88f251009362d5c1185530097beec95fb7457f6f46387476e947c844eca7"
const WAVE1_COST := 41088500


## Refuses a district without a community, as BuildingRegistry does.
class PickyRegistry extends Node:
	func get_save_version() -> int:
		return 1

	func save_state() -> Dictionary:
		return {"has_community": true}

	func load_state(_state: Dictionary) -> Error:
		return OK

	func district_load_problem(sections: Dictionary) -> String:
		return "" if (sections.get(&"buildings", {}) as Dictionary).has("has_community") else "No community."


func run_all() -> Dictionary:
	var drafts := BuildDraftStore.root_dir
	var state := GameState.save_state()
	var ids := Ids.snapshot()
	BuildDraftStore.root_dir = session_dir("bm21_drafts")
	var result: Dictionary = super()
	BuildDraftStore.root_dir = drafts
	GameState.load_state(state)
	SaveService.mark_clean()
	Ids.restore(ids)
	return result


# --- old designs --------------------------------------------------------------


func test_a_wave_1_plan_is_read_and_written_back_unchanged() -> void:
	var stored := _wave1()
	var plan := BlockPlan.from_dict(stored)
	check_true(plan != null, "the plan opens")
	check_eq(first_difference(stored, plan.to_dict(), "plan"), "", "nothing is added, dropped or upgraded")
	var again := BlockPlan.from_dict(plan.to_dict()).to_dict()
	check_eq(first_difference(stored, again, "plan"), "", "nor by a second save")


func test_a_wave_1_plan_looks_and_costs_the_same() -> void:
	var plan := BlockPlan.from_dict(_wave1())
	check_eq(_mesh_of(plan), WAVE1_MESH, "the same walls, windows and roofs")
	check_eq(plan.compile(&"old").calculate_base_cost(), WAVE1_COST, "the same price")


func test_a_stored_wave_1_draft_opens() -> void:
	var store := BuildDraftStore.new()
	var payload := {"format": 1, "plan": _wave1(), "selected": 2, "mode": "new", "instance_id": "", "lot_id": "", "library_id": ""}
	check_true(store.put(&"blocks", "design:bm21", payload, ""), "the draft is stored")
	var session := BlockSession.new()
	check_true(session.resume(BuildDraftStore.new().fetch(&"blocks", "design:bm21")["payload"]), "and resumed")
	check_eq(first_difference(_wave1(), session.plan.to_dict(), "plan"), "", "with the work as it was")
	check_eq(session.selected, 2, "and its selection")
	store.discard(&"blocks", "design:bm21")


func test_a_standing_wave_1_building_does_not_change_on_load() -> void:
	var blueprint := BlockPlan.from_dict(_wave1()).compile(&"bp_old")
	var digest := BuildDraftStore.digest(blueprint)
	var loaded := BuildingBlueprint.from_dict(blueprint.to_dict())
	check_eq(BuildDraftStore.digest(loaded), digest, "drafts on it stay valid")
	BlockPlan.from_blueprint(loaded)
	BuildingShellBuilder.build_mesh(loaded)
	check_eq(BuildDraftStore.digest(loaded), digest, "drawing and opening it write nothing")


# --- repeatable generation ----------------------------------------------------


func test_reading_a_design_in_any_order_draws_the_same_building() -> void:
	var stored := _wave1()
	var shuffled := {}
	var keys := stored.keys()
	keys.reverse()
	for key: Variant in keys:
		shuffled[key] = stored[key]
	(shuffled["cells"] as Array).reverse()
	(shuffled["faces"] as Array).reverse()
	check_eq(_mesh_of(BlockPlan.from_dict(shuffled)), WAVE1_MESH, "stored order does not matter")
	var plan := BlockPlan.from_dict(stored)
	var cells := plan.cells.keys()
	var door := plan.auto_door()
	var forward := {}
	for cell: Vector3i in cells:
		for dir in 4:
			forward[Vector4i(cell.x, cell.y, cell.z, dir)] = plan.detail_at(cell, dir, door)
	cells.reverse()
	var moved := 0
	for cell: Vector3i in cells:
		for dir in [3, 1, 2, 0]:
			moved += int(plan.detail_at(cell, dir, plan.auto_door()) != forward[Vector4i(cell.x, cell.y, cell.z, dir)])
	check_eq(moved, 0, "nor does the order of asking")


func test_drawing_and_undo_use_up_no_ids_and_no_variation() -> void:
	var session := BlockSession.new()
	session.load_blueprint(BlockPlan.from_dict(_wave1()).compile(&"bp_old"))
	var stock := BlueprintLibrary.list_all()
	var ids := Ids.snapshot()
	var before := session.plan.to_dict()
	session.get_snapshot()
	for i in mini(4, stock.size()):
		session.preview_mesh(stock[i].id)
		BuildingShellBuilder.build_mesh(stock[i])
	session.trial_add(&"box", Rect2(0, 12, 4, 4))
	session.trial_mass(1, {"w": 9.0})
	check_eq(first_difference(before, session.plan.to_dict(), "plan"), "", "previews leave the plan alone")
	check_true(session.set_mass(1, {"floors": 3}), "an edit")
	check_true(session.undo(), "and its undo")
	check_eq(first_difference(before, session.plan.to_dict(), "plan"), "", "restore the plan, seed included")
	BlockPlan.from_dict(before).compile(&"bp_old")
	check_eq(Ids.snapshot(), ids, "no world id was used")


func test_a_roll_is_fixed_for_good() -> void:
	# Pinned from two separate runs of the game. A change here changes every house.
	check_eq(BuildDetail.roll(1, 1, 0, 0, 0, &"window"), 1639050741, "roll 1")
	check_eq(BuildDetail.roll(421, 3, 2, 5, 7, &"window"), 63414908, "roll 2")
	check_eq(BuildDetail.roll(421, 3, 2, 5, 8, &"window"), 1434784005, "another bay")
	check_eq(BuildDetail.roll(421, 3, 2, 5, 7, &"shutter"), 1164271724, "another decision")
	check_eq(BuildDetail.roll(-5, 0, -1, 0, -2, &""), 567278672, "values below zero")


func test_rolls_are_spread_evenly() -> void:
	var counts := [0, 0, 0, 0, 0]
	for plan_seed in range(1, 21):
		for storey in 5:
			for slot in 10:
				counts[BuildDetail.roll(plan_seed, 1, 0, storey, slot, &"x") % 5] += 1
	for count: int in counts:
		check_true(count > 140 and count < 260, "about a fifth of 1000 each: %d" % count)


func test_a_bay_keeps_its_slot_while_the_wall_grows() -> void:
	for step in range(8, 65):
		var length := step * 0.5
		var bays := maxi(1, roundi(length / BuildDetail.SLOT))
		for i in mini(3, bays):
			check_eq(BuildDetail.slot_at((i + 0.5) * length / bays), i, "bay %d of a %.1f m wall" % [i, length])


# --- anchors ------------------------------------------------------------------


func test_a_choice_follows_the_nearer_end() -> void:
	var near_start := BuildDetail.make(1, 0, 1, BuildDetail.anchor(8.0, 1.25), "detail", "tall")
	var near_end := BuildDetail.make(1, 0, 1, BuildDetail.anchor(8.0, 6.75), "detail", "tall")
	var middle := BuildDetail.make(1, 0, 0, BuildDetail.anchor(8.0, 4.0), "detail", "door", BuildDetail.LOCKED)
	for row: Dictionary in [near_start, near_end, middle]:
		check_true(BuildDetail.is_usable(row), "a made row is usable")
	check_almost(BuildDetail.resolve(near_start, 12.0), 1.25, 0.001, "from the start")
	check_almost(BuildDetail.resolve(near_end, 12.0), 10.75, 0.001, "from the end")
	check_almost(BuildDetail.resolve(middle, 12.0), 6.0, 0.001, "in the middle")


func test_a_choice_without_room_waits() -> void:
	var row := BuildDetail.make(1, 0, 0, {"from": "start", "at_m": 5.0}, "detail", "round")
	var wide: Array[Vector2] = [Vector2(0, 2.5), Vector2(2.5, 5.0), Vector2(5.0, 7.5)]
	var narrow: Array[Vector2] = [Vector2(0, 2)]
	var gap: Array[Vector2] = [Vector2(0, 2.5), Vector2(6, 8)]
	check_eq(BuildDetail.bay_of(row, 7.5, wide), 2, "found")
	check_eq(BuildDetail.bay_of(row, 2.0, narrow), -1, "dormant on a short wall")
	check_eq(BuildDetail.bay_of(row, 8.0, gap), -1, "dormant behind another part")
	check_eq(BuildDetail.bay_of(row, 7.5, wide), 2, "and back")


func test_rows_this_build_cannot_use_are_told_apart() -> void:
	var good := BuildDetail.make(1, 0, 0, {"from": "end", "at_m": 1.0}, "detail", "tall")
	for change: Dictionary in [{"state": "pinned"}, {"face": 9}, {"field": ""}, {"from": "door"}, {"sid": "one"}, {"at_m": null}]:
		var bad := good.duplicate()
		bad.merge(change, true)
		check_false(BuildDetail.is_usable(bad), "not usable: %s" % change)
	check_false(BuildDetail.is_usable("text"), "not a row")
	check_eq(BuildDetail.unknown_keys({"a": 1, "b": [2]}, ["a"] as Array[String]), {"b": [2]}, "unknown keys are found")
	check_eq(BuildDetail.rules_for(99), BuildDetail.RULES_LATEST, "newer rules draw as the latest")
	check_eq(BuildDetail.next_part_id(5, [1, 2] as Array[int]), 5, "a deleted id stays used")
	check_eq(BuildDetail.next_part_id(0, [1, 4] as Array[int]), 5, "an old plan counts on from its parts")


# --- the plan keeps what it does not know -------------------------------------


func test_new_and_unknown_keys_survive_two_saves() -> void:
	var stored := _wave1()
	stored["gen"] = 7
	stored["next_id"] = 40
	stored["from_a_later_build"] = {"list": [1, "two"]}
	stored["overrides"] = [
		{"sid": 1, "face": 0, "storey": 1, "from": "end", "at_m": 1.25, "field": "detail", "value": "tall", "state": "locked", "note": "kept"},
		{"sid": 1, "face": 0, "storey": 0, "from": "start", "at_m": 1.25, "field": "hologram", "value": 3, "state": "beamed"},
	]
	(stored["masses"][0] as Dictionary)["later"] = [4]
	var once := BlockPlan.from_dict(stored).to_dict()
	check_eq(first_difference(stored, once, "plan"), "", "every key comes back")
	check_eq(first_difference(stored, BlockPlan.from_dict(once).to_dict(), "plan"), "", "and again")


# --- saves this build refuses -------------------------------------------------


func test_saving_over_a_refused_save_keeps_it() -> void:
	var real := SaveService.get_provider(&"buildings")
	var picky := PickyRegistry.new()
	SaveService.register_provider(&"buildings", picky)
	var path := SaveSlots.path_for(session_slot("bm21_old"))
	var old := SaveGame.new()
	old.district_name = "Old town"
	old.sections = {&"buildings": {"instances": []}}
	old.provider_versions = {&"buildings": 1}
	SaveSlots.ensure_parent(path)
	check_eq(ResourceSaver.save(old, path), OK, "an old save")
	var bytes := FileAccess.get_file_as_bytes(path)
	var kept := SaveSlots.path_for(SaveService.next_free_slot())
	check_ne(SaveService.load_from(path), OK, "is refused")
	check_true(FileAccess.get_file_as_bytes(path) == bytes, "and untouched")
	check_eq(SaveService.save_to(path), OK, "a later save to its slot works")
	check_true(FileAccess.get_file_as_bytes(kept) == bytes, "and the old file is whole in a slot of its own")
	var after := SaveService.next_free_slot()
	check_eq(SaveService.save_to(path), OK, "the next save")
	check_eq(SaveService.next_free_slot(), after, "sets nothing more aside")
	DirAccess.remove_absolute(kept)
	DirAccess.remove_absolute(path)
	SaveService.unregister_provider(&"buildings", picky)
	if real != null:
		SaveService.register_provider(&"buildings", real)
	picky.free()


# --- helpers ------------------------------------------------------------------


func _wave1() -> Dictionary:
	var bytes := Marshalls.base64_to_raw(WAVE1_PLAN)
	return bytes_to_var(bytes.decompress(WAVE1_BYTES, FileAccess.COMPRESSION_DEFLATE))


## Order-free digest of every vertex a plan draws.
func _mesh_of(plan: BlockPlan) -> String:
	var mesh := BlockMeshBuilder.build(plan, Vector2.ZERO)
	var parts := PackedStringArray()
	for i in mesh.get_surface_count():
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update((mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array())
		parts.append(context.finish().hex_encode())
	parts.sort()
	return "".join(parts).sha256_text()
