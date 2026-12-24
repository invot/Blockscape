extends TestCase
## BM9.4: small details of a building. What the player kept, moved, removed or added is the
## same after shuffling, resizing, copying, saving and loading, also when an item is missing,
## and a design that is changed later changes no building and no price.

const Rules := preload("res://core/build_mode/bm9_4_c/DetailRules.gd")
const PINNED: Array = ["pot_tall", true, "planter_box", false, "planter_box", true]
const ITEMS: Array = [
	{"id": "pot_round", "roles": ["door_side"], "gen": 1, "cents": 6_000},
	{"id": "pot_tall", "roles": ["door_side", "planter"], "gen": 1, "cents": 8_000},
	{"id": "planter_box", "roles": ["door_side", "planter"], "sets": ["cottage"], "gen": 1, "cents": 9_000},
	{"id": "bench", "roles": ["seat"], "sets": ["cafe"], "gen": 1, "cents": 20_000},
	{"id": "pot_later", "roles": ["door_side"], "gen": 2, "cents": 1},
]


func run_all() -> Dictionary:
	var dir := BlueprintLibrary.user_dir
	var shelf := FinishShelf.path
	var ids := Ids.snapshot()
	var state := GameState.save_state()
	BlueprintLibrary.user_dir = session_dir("bm94_designs")
	DirAccess.make_dir_recursive_absolute(session_dir("bm94"))
	FinishShelf.path = session_dir("bm94") + "/shelf.cfg"
	var result: Dictionary = super()
	BlueprintLibrary.user_dir = dir
	FinishShelf.path = shelf
	GameState.load_state(state)
	SaveService.mark_clean()
	Ids.restore(ids)
	return result


# --- fixtures -----------------------------------------------------------------------


## Everything a front of this length offers: two places at the door, a lamp there, and a
## window box under each window.
func _slots(length: float = 9.6, door_at: float = 4.8, sid: int = 1) -> Array:
	var out: Array = []
	for n: int in [-1, 1]:
		out.append({"slot": Rules.slot("door_side", "door", sid, 0, 0, length, door_at, n), "length_m": length})
	out.append({"slot": Rules.slot("door_light", "door", sid, 0, 0, length, door_at), "length_m": length})
	var bays := roundi(length / BuildDetail.SLOT)
	for i in bays:
		out.append({"slot": Rules.slot("window_box", "bay", sid, 0, 0, length, (i + 0.5) * length / bays), "length_m": length})
	return out


func _slot_of(role: String, at: int = 0, slots: Array = _slots()) -> Dictionary:
	return slots.filter(func(one: Dictionary) -> bool: return one["slot"]["role"] == role)[at]["slot"]


func _wall(along: float = 3.0, sid: int = 1) -> Dictionary:
	return Rules.on_wall(AttachmentRules.wall_host(sid, 0, 0, 9.6, along), 0.4)


## A detached planter, a copied chair, a removed lamp and a locked window box.
func _rows() -> Array:
	return [
		Rules.detached(Rules.make(11, "pot_round", _slot_of("door_side"), Rules.CUSTOM, {"pot": "#aa5533"}), _wall()),
		Rules.place(12, "chair_slat", _wall(7.0), 12_000, {"paint": "paint_teal"}, 45.0),
		Rules.make(13, "", _slot_of("door_light"), Rules.OFF),
		Rules.locked(Rules.make(14, "window_box", _slot_of("window_box", 0)), true),
	]


## What stands on the front: {slot name or number: item}. The generator in small.
func _shown(rows: Array, slots: Array, on: Dictionary, look_seed: int, items: Array = ITEMS) -> Dictionary:
	var out := {}
	var held: Dictionary = Rules.match_slots(rows, slots)["taken"]
	for i in slots.size():
		var of: Dictionary = slots[i]["slot"]
		if held.has(i):
			var row := Rules.find(rows, held[i])
			if row["state"] in [Rules.CUSTOM, Rules.LOCKED]:
				out[int(row["id"])] = row["item"]
		elif Rules.fills(on, look_seed, of):
			var item := Rules.pick(Rules.offered(items, on, of["role"]), on, look_seed, of)
			if not item.is_empty():
				out[Rules.slot_key(of)] = item["id"]
	for row: Variant in rows:
		if Rules.is_usable(row) and row.has("host"):
			out[int(row["id"])] = row["item"]
	return out


func _house(details: bool = true) -> BuildingBlueprint:
	var session := BlockSession.new()
	session.new_building()
	var plan := session.plan
	plan.seed_value = 7
	var data := plan.to_dict()
	for key: String in [Rules.KEY, Rules.KEY_RULES, Rules.KEY_CENTS]:
		data.erase(key)
	if details:
		data[Rules.KEY] = _rows()
		data[Rules.KEY_RULES] = Rules.rules(0.8)
	var out := BlockPlan.from_dict(data).compile(&"bm94_house")
	if details:
		out.blocks[Rules.KEY_CENTS] = Rules.cents(_rows())
	return out


# --- slots and generation -----------------------------------------------------------


func test_nothing_the_player_did_is_undone_by_shuffling() -> void:
	var rows := _rows()
	var slots := _slots()
	var seen := {}
	for look_seed in range(1, 60):
		for density: float in [0.0, 0.5, 1.0]:
			var shown := _shown(rows, slots, Rules.rules(density), look_seed)
			check_eq([shown.get(11), shown.get(12), shown.get(14)], ["pot_round", "chair_slat", "window_box"], "own things stay, seed %d" % look_seed)
			check_true(not shown.has(Rules.slot_key(_slot_of("door_light"))), "the lamp stays away")
			check_true(not shown.has(Rules.slot_key(_slot_of("door_side"))), "no second pot where the detached one stood")
			seen[str(shown)] = true
	check_true(seen.size() > 3, "while the rest does change")


func test_choices_follow_their_slot_when_the_front_grows_and_the_door_moves() -> void:
	var rows := _rows()
	for length: float in [9.6, 10.4, 12.0, 16.8, 9.6]:
		for door: float in [1.2, length * 0.5, length - 1.2]:
			var slots := _slots(length, door)
			var held := Rules.match_slots(rows, slots)
			check_eq(held["dormant"], [] as Array[int], "every slot is found at %.1f m" % length)
			var used := {}
			for i: int in held["taken"]:
				used[held["taken"][i]] = slots[i]["slot"]["role"]
			check_eq(used, {11: "door_side", 13: "door_light", 14: "window_box"}, "each its own, door at %.1f" % door)
	var short := Rules.match_slots(rows, _slots(2.4, 1.2).slice(0, 3))
	check_eq(short["dormant"], [14] as Array[int], "no window: its box waits")
	var other_part := Rules.match_slots(rows, _slots(9.6, 4.8, 2))
	check_eq(other_part["dormant"], [14] as Array[int], "a window belongs to its part, the entrance to the building")


func test_two_rows_never_share_a_slot_and_order_is_nothing() -> void:
	var box := _slot_of("window_box", 1)
	var rows := [Rules.make(3, "a", box), Rules.make(9, "b", box)] + _rows()
	var slots := _slots()
	var held := Rules.match_slots(rows, slots)
	var names := {}
	for i: int in held["taken"]:
		names[Rules.slot_key(slots[i]["slot"])] = held["taken"][i]
	check_eq(names[Rules.slot_key(box)], 9, "the later choice holds it")
	check_eq(names.size(), (held["taken"] as Dictionary).size(), "one row a slot")
	rows.reverse()
	slots.reverse()
	var turned := Rules.match_slots(rows, slots)
	var again := {}
	for i: int in turned["taken"]:
		again[Rules.slot_key(slots[i]["slot"])] = turned["taken"][i]
	check_eq(again, names, "whatever order rows and slots come in")
	check_eq(turned["dormant"], held["dormant"], "and the same ones wait")


func test_another_order_of_items_draws_the_same_and_a_missing_one_moves_no_other() -> void:
	var on := Rules.rules(1.0)
	var turned := ITEMS.duplicate()
	turned.reverse()
	var fewer := ITEMS.filter(func(item: Dictionary) -> bool: return item["id"] != "pot_tall")
	var changed := 0
	for look_seed in range(1, 80):
		var was := _shown([], _slots(), on, look_seed)
		check_eq(_shown([], _slots(), on, look_seed, turned), was, "provider order, seed %d" % look_seed)
		var now := _shown([], _slots(), on, look_seed, fewer)
		for key: Variant in was:
			if was[key] == "pot_tall":
				changed += 1
				check_true(now[key] != "pot_tall", "another item stands in")
			else:
				check_eq(now[key], was[key], "the others stay")
		check_true(not "pot_later" in was.values(), "items of later rules are not offered")
	check_true(changed > 5, "the missing one had been in use")


func test_more_density_only_adds_and_a_roll_of_their_own_changes_them() -> void:
	for look_seed in range(1, 30):
		var last := {}
		for density: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var now := _shown([], _slots(), Rules.rules(density), look_seed)
			for key: Variant in last:
				check_eq(now.get(key), last[key], "kept at %.2f" % density)
			last = now
		check_true(_shown([], _slots(), Rules.rules(0.0), look_seed).is_empty(), "none at 0")
	check_true(_shown([], _slots(), {}, 5).is_empty(), "nothing without rules")
	var rolled := 0
	for roll in 12:
		rolled += int(_shown([], _slots(), Rules.with_rules(Rules.rules(), {"roll": roll}), 5) != _shown([], _slots(), Rules.rules(), 5))
	check_true(rolled > 4, "a shuffle of the details alone")
	var alike := {}
	for one: Dictionary in _slots(24.0):
		if one["slot"]["on"] == "bay":
			alike[Rules.pick(ITEMS, Rules.rules(), 5, one["slot"], true)["id"]] = true
	check_eq(alike.size(), 1, "alike: one kind on the whole front")


func test_a_draw_is_fixed_for_good() -> void:
	# Pinned. A change here changes the details of every furnished house.
	var drawn: Array = []
	for look_seed: int in [1, 7, 421]:
		drawn.append(Rules.pick(Rules.offered(ITEMS, Rules.rules(), "door_side"), Rules.rules(), look_seed, _slot_of("door_side"))["id"])
		drawn.append(Rules.fills(Rules.rules(0.5), look_seed, _slot_of("window_box", 2)))
	check_eq(drawn, PINNED, "the same items as when this was written")


# --- what the player does -----------------------------------------------------------


func test_lock_detach_remove_restore() -> void:
	var slot := _slot_of("door_side")
	var auto := Rules.make(5, "pot_round", slot)
	var lock := Rules.locked(auto, true)
	check_eq([lock["state"], Rules.unlocked(lock)], ["locked", {}], "an automatic one goes back to the generator")
	var own := Rules.customized(auto, {"finishes": {"pot": "red"}, "turn_deg": -90.0, "text": "12"})
	check_eq([own["state"], own["finishes"], own["turn_deg"], own["text"]], ["custom", {"pot": "red"}, 270.0, "12"], "chosen")
	check_eq(Rules.unlocked(Rules.locked(own)), own, "a chosen one goes back to the choice")
	check_eq([Rules.may_match({}), Rules.may_match(own), Rules.may_match(lock)], [true, true, false], "Match leaves a locked one alone")
	check_eq(Rules.customized(own, {"item": "pot_tall"})["finishes"], {}, "another item has its own colours")
	check_eq(Rules.customized(Rules.customized(own, {"finishes": {"pot": ""}}), {"text": ""}), Rules.make(5, "pot_round", slot, "custom", {}, 270.0), "taken back")
	var rows := [lock, Rules.place(6, "bench", _wall(), 20_000)]
	check_eq(Rules.removed(rows, 5), rows, "a locked one is not deleted")
	check_eq(Rules.removed(rows, 6), [lock], "an added one goes")
	var free := [Rules.detached(own, _wall())]
	check_eq([free[0]["id"], free[0]["state"], free[0]["slot"]], [5, "detached", slot], "the same thing in a place of its own")
	var gone := Rules.removed(free, 5)
	check_eq([gone[0]["state"], gone[0].has("host")], ["off", false], "deleting it leaves the slot empty")
	check_eq(Rules.restored(gone, 5), [], "Restore brings the automatic one back")
	check_eq(Rules.restored(rows, 6), rows, "an added one has nothing to go back to")
	check_eq(free[0]["state"], "detached", "and nothing given was changed")


func test_copies_have_their_own_number_and_price() -> void:
	var rows := _rows()
	var twin := Rules.copy_of(rows[0], 20, _wall(5.0), 6_000)
	check_eq([twin["state"], twin.has("slot"), twin["finishes"]], ["placed", false, rows[0]["finishes"]], "a copy is an added item")
	twin["finishes"]["pot"] = "blue"
	check_eq(rows[0]["finishes"], {"pot": "#aa5533"}, "independent of the original")
	check_eq(Rules.cents(rows), 12_000, "the detached, locked and removed ones are free")
	check_eq(Rules.cents(rows + [twin], [12]), 6_000, "one without a place is not paid for")
	var made := Rules.copied(rows, {1: 2}, 30, func(_item: String) -> int: return 6_000)
	check_eq(made.map(func(row: Dictionary) -> Array: return [row["id"], row["state"], row["host"]["sid"] if row.has("host") else row["slot"]["sid"]]),
		[[30, "placed", 2], [31, "placed", 2], [32, "locked", 2]], "a copied part: new numbers, its own places, no second entrance")
	check_eq(Rules.cents(made), 18_000, "the copy pays for its own")
	var left := Rules.part_removed(rows, [1])
	check_eq(left.map(func(row: Dictionary) -> int: return row["id"]), [11, 12, 13], "own things wait, the entrance's choices stay")


func test_mirroring_twice_is_nothing() -> void:
	for sideways: bool in [true, false]:
		for face in 4:
			var row := Rules.make(4, "x", Rules.slot("door_side", "door", 1, face, 0, 9.0, 2.0, -1), "custom", {}, 30.0)
			row = Rules.detached(row, Rules.on_wall(AttachmentRules.wall_host(1, face, 0, 9.0, 7.0), 0.5))
			var once := Rules.mirrored(row, sideways)
			check_eq(once["slot"]["n"], 1, "left is right")
			check_eq(once["host"]["face"], (face + 2) % 4 if (face % 2 == 1) == sideways else face, "face")
			check_eq(once["host"]["from"] == row["host"]["from"], (face % 2 == 1) == sideways, "end")
			check_eq(Rules.mirrored(once, sideways), row, "there and back")


# --- saving -------------------------------------------------------------------------


func test_damaged_and_unknown_rows_are_kept() -> void:
	var strange: Array = ["pot", {"id": 40}, {"id": 41, "state": "glued", "item": "x"}, Rules.make(42, "from_a_later_version", _slot_of("sofa_corner", 0, [
		{"slot": Rules.slot("sofa_corner", "bay", 1, 0, 0, 9.0, 1.0)}])), {"id": 43, "state": "placed", "item": "x", "host": {"kind": "wall", "sid": 1, "face": 0, "storey": 0, "at_m": NAN}}]
	check_eq(strange.filter(Rules.is_usable).size(), 1, "one can be read")
	check_eq(Rules.ids(strange), [40, 41, 42, 43] as Array[int], "no number is given out twice")
	check_eq(Rules.with_row(strange, Rules.place(44, "pot", _wall(), 1)).size(), 6, "an edit keeps them")
	check_eq(Rules.match_slots(strange, _slots())["dormant"], [42] as Array[int], "an unknown role waits")
	for bad: Variant in [null, 5, {}, {"density": "much"}, {"density": 0.5, "roll": "x"}]:
		check_eq(Rules.rules_of({Rules.KEY_RULES: bad}), {}, "damaged rules mean none")


func test_an_old_design_stays_as_it_is_and_costs_the_same() -> void:
	var plain := _house(false)
	for key: String in [Rules.KEY, Rules.KEY_RULES, Rules.KEY_CENTS]:
		check_true(not plain.blocks.has(key), "%s is not written" % key)
	check_eq(Rules.price_of(plain.blocks), 0, "nothing to pay")
	var again := BlockPlan.from_dict(plain.blocks)
	check_eq(first_difference(plain.blocks, again.to_dict(), "plan"), "", "opening adds nothing")
	var with_rules := plain.duplicate_blueprint()
	with_rules.blocks[Rules.KEY_RULES] = Rules.rules(1.0)
	check_eq(BuildingCosts.calculate(with_rules), BuildingCosts.calculate(plain), "generated details are free")
	with_rules.blocks[Rules.KEY_CENTS] = 5_000
	check_eq(BuildingCosts.calculate(with_rules), BuildingCosts.calculate(plain), "a sum without rows counts for nothing")
	check_eq(BuildingCosts.calculate(_house()) - BuildingCosts.calculate(plain), 12_000, "one added chair, once")


func test_repeated_loads_give_the_same_design() -> void:
	var house := _house()
	var first := house.to_dict()
	var now := house
	for i in 4:
		now = BuildingBlueprint.from_dict(now.to_dict())
		check_eq(first_difference(first, now.to_dict(), "blueprint"), "", "load %d" % (i + 1))
		var plan := BlockPlan.from_dict(now.blocks)
		check_eq(plan.to_dict()[Rules.KEY], _rows(), "rows after opening %d" % (i + 1))
		check_eq(plan.to_dict()[Rules.KEY_RULES], Rules.rules(0.8), "rules")
	check_eq(BuildingCosts.calculate(now), BuildingCosts.calculate(house), "and the price")


func test_replacing_the_design_changes_no_copy() -> void:
	check_eq(BlueprintLibrary.save_user(_house()), OK, "a design")
	var standing := BuildingInstance.new()
	standing.id = &"building_bm94"
	standing.blueprint_id = &"bm94_house"
	standing.blueprint = BlueprintLibrary.load_blueprint(&"bm94_house").duplicate_blueprint()
	var was := standing.to_dict()
	var cost := BuildingCosts.calculate(standing.blueprint)
	var next := BlueprintLibrary.load_blueprint(&"bm94_house")
	next.blocks[Rules.KEY] = [Rules.place(11, "bench", _wall(), 99_000)]
	next.blocks[Rules.KEY_CENTS] = 99_000
	check_eq(BlueprintLibrary.save_user(next), OK, "another version under the same name")
	check_eq(first_difference(was, standing.to_dict(), "instance"), "", "the standing one is its own")
	check_eq(BuildingCosts.calculate(standing.blueprint), cost, "nothing is charged twice")
	standing.blueprint.blocks[Rules.KEY][0]["finishes"]["pot"] = "gold"
	check_eq(BlueprintLibrary.load_blueprint(&"bm94_house").blocks[Rules.KEY].size(), 1, "nor does the copy reach the design")
	check_eq(BlueprintLibrary.delete_user(&"bm94_house"), OK, "deleted")
	check_eq(standing.blueprint.blocks[Rules.KEY].size(), 4, "it stands")


# --- the shelf ----------------------------------------------------------------------


func test_the_shelf_is_kept_apart_from_designs() -> void:
	for i in 15:
		FinishShelf.note_recent(FinishShelf.FINISH, StringName("f%d" % i))
	FinishShelf.note_recent(FinishShelf.FINISH, &"f10")
	var list := FinishShelf.recent(FinishShelf.FINISH)
	check_eq([list.size(), list[0], list[1], list.count(&"f10")], [12, &"f10", &"f14", 1], "newest first, once each")
	FinishShelf.set_favourite(FinishShelf.ITEM, &"bench", true)
	FinishShelf.set_favourite(FinishShelf.ITEM, &"gone", true)
	check_eq(FinishShelf.known(FinishShelf.favourites(FinishShelf.ITEM), func(id: StringName) -> bool: return id != &"gone"), [&"bench"] as Array[StringName], "unknown ones are left out")
	check_true(FinishShelf.is_favourite(FinishShelf.ITEM, &"gone"), "and kept")
	var slots := {"wall": "bm_lap_sky", "trim": &"paint_white", "roof": ""}
	var id := FinishShelf.save_palette("  Seaside ", slots)
	slots["wall"] = "other"
	check_eq(FinishShelf.palettes(), [{"id": id, "name": "Seaside", "slots": {"wall": "bm_lap_sky", "trim": "paint_white"}}] as Array[Dictionary], "values, not a link")
	check_eq(FinishShelf.save_palette("Empty", {}), 0, "nothing to save")
	check_true(FinishShelf.rename_palette(id, "Harbour") and FinishShelf.palettes()[0]["name"] == "Harbour", "renamed")
	check_true(FinishShelf.remove_palette(id) and FinishShelf.palettes().is_empty() and not FinishShelf.remove_palette(id), "removed")


# --- climbing plants (G2) -----------------------------------------------------------


func test_new_climbers_are_fuller_and_saved_ones_stay() -> void:
	var fresh := ClimberRules.make(4, "ivy", ClimberRules.wall_host(1, 0, 6.0, 1.5), 11)
	check_eq([ClimberRules.value_of(fresh, "coverage"), ClimberRules.value_of(fresh, "density")], [0.8, 0.8], "a new one")
	var saved := fresh.duplicate(true)
	saved["gen"] = 1
	check_eq([ClimberRules.value_of(saved, "coverage"), ClimberRules.value_of(saved, "density"), ClimberRules.value_of(saved, "maturity")], [0.6, 0.6, 1.0], "one of Wave 8")
	saved.erase("gen")
	check_eq(ClimberRules.value_of(saved, "coverage"), 0.6, "or without the number")
	saved["gen"] = 1.0
	check_eq(ClimberRules.value_of(ClimberRules.with_values(saved, {"species": "rose"}), "density"), 0.6, "also as another species")
	check_almost(ClimberRules.value_of(ClimberRules.with_values(saved, {"density": 0.3}), "density"), 0.3, 0.001, "the player's own value counts")
	check_eq(ClimberRules.value_of({"look": {}}, "coverage"), 0.8, "a tool shows what it will plant")
	var spot := {"root_m": Vector2(1.5, 0.0)}
	check_eq([ClimberRules.plant_of(saved, spot)["coverage"], ClimberRules.plant_of(saved, spot)["gen"]], [0.6, 1], "drawn as before")
	check_eq(ClimberRules.price_of({"climbers": [saved], "climber_cents": 4_500}), 4_500, "at the same price")
